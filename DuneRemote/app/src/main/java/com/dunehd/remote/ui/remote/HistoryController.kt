package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.singleLineSummary
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.MediaType
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryFilter
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.remote.KodiRpcException
import com.dunehd.remote.data.settings.PlaybackHistoryCodec
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

sealed interface HistoryUiAction {
    data object EnsureLoaded : HistoryUiAction
    data object Refresh : HistoryUiAction
    data class SelectFilter(val filter: PlaybackHistoryFilter) : HistoryUiAction
    data class Play(val key: String) : HistoryUiAction
    data object Back : HistoryUiAction
}

/** 历史播放记录：本地持久化、Kodi 视频库回补、播放快照跟踪与点击续播。 */
@Suppress("TooGenericExceptionCaught", "CyclomaticComplexMethod") // UI 边界统一兜底网络/存储异常
class HistoryController(
    private val repository: RemoteRepository,
    private val embyRepository: EmbyRepository,
    private val settingsStore: SettingsStore,
    private val scope: CoroutineScope,
    private val host: Host,
    private val nowMillis: () -> Long = System::currentTimeMillis
) {
    data class Host(
        val state: () -> RemoteUiState,
        val update: ((RemoteUiState) -> RemoteUiState) -> Unit,
        val emit: (RemoteUiEvent) -> Unit,
        val ensureKodiConnected: () -> Boolean
    )

    private val persistMutex = Mutex()
    private var activeKey: String? = null
    private var activeStartedAtMs = 0L
    private var lastProgressPersistAtMs = 0L
    private var syncJob: Job? = null
    private var playInFlight = false

    fun handle(action: HistoryUiAction) {
        when (action) {
            HistoryUiAction.EnsureLoaded -> ensureLoaded()
            HistoryUiAction.Refresh -> refresh()
            is HistoryUiAction.SelectFilter -> selectFilter(action.filter)
            is HistoryUiAction.Play -> playEntry(action.key)
            HistoryUiAction.Back -> resetFilter()
        }
    }

    private fun ensureLoaded() {
        if (host.state().connectionStatus == ConnectionStatus.CONNECTED) {
            syncWithKodi(showErrorToast = false)
        }
    }

    private fun refresh() {
        if (!host.ensureKodiConnected()) return
        syncWithKodi(showErrorToast = true)
    }

    private fun selectFilter(filter: PlaybackHistoryFilter) {
        updateHistory { it.copy(filter = filter) }
    }

    private fun resetFilter() {
        if (host.state().history.filter != PlaybackHistoryFilter.ALL) {
            updateHistory { it.copy(filter = PlaybackHistoryFilter.ALL) }
        }
    }

    /** 影视库点击播放成功后立即入库；即使播放仅开始数秒，也会出现在历史记录顶部。 */
    fun recordLibraryPlayback(item: LibraryItem) {
        val kind = when (item.type) {
            LibraryItemType.MOVIE -> PlaybackHistoryKind.MOVIE
            LibraryItemType.EPISODE -> PlaybackHistoryKind.EPISODE
            else -> return
        }
        val key = when (item.type) {
            LibraryItemType.MOVIE -> "kodi:movie:${item.id}"
            LibraryItemType.EPISODE -> "kodi:episode:${item.id}"
            else -> return
        }
        val existing = findEntry(key)
        val entry = PlaybackHistoryEntry(
            key = key,
            source = PlaybackHistorySource.KODI,
            kind = kind,
            kodiId = item.id,
            title = item.title,
            subtitle = item.subtitle,
            poster = item.poster,
            wide = item.wide,
            tvShowId = item.tvShowId,
            seasonNumber = item.seasonNumber,
            resumeSeconds = existing?.resumeSeconds ?: 0,
            totalSeconds = existing?.totalSeconds ?: 0,
            lastPlayedAtMs = nowMillis()
        )
        recordStarted(entry)
    }

    /** Emby 详情页 / 历史页解析出实际可播分集后入库；点击历史时重新向 Emby 申请直链，不保存令牌。 */
    fun recordEmbyPlayback(item: EmbyItem) {
        val key = "emby:${item.type.lowercase(Locale.US)}:${item.id}"
        val existing = findEntry(key)
        val kind = when {
            item.isMovie -> PlaybackHistoryKind.MOVIE
            item.isEpisode -> PlaybackHistoryKind.EPISODE
            else -> PlaybackHistoryKind.OTHER
        }
        val durationSeconds = (item.runtimeMinutes ?: 0).coerceAtLeast(0) * SECONDS_PER_MINUTE
        val embyResume = (item.playbackPositionTicks / TICKS_PER_SECOND).toInt().coerceAtLeast(0)
        val subtitle = when {
            item.isEpisode && item.seriesName.isNotBlank() && item.subtitle.isNotBlank() ->
                "${item.seriesName} · ${item.subtitle}"
            item.isEpisode -> item.subtitle.ifBlank { item.seriesName }
            else -> item.subtitle
        }
        val poster = if (item.isEpisode) {
            item.backdropUrl.ifBlank { item.posterUrl }
        } else {
            item.posterUrl.ifBlank { item.backdropUrl }
        }
        val entry = PlaybackHistoryEntry(
            key = key,
            source = PlaybackHistorySource.EMBY,
            kind = kind,
            embyId = item.id,
            title = item.title,
            subtitle = subtitle,
            poster = poster,
            wide = item.isEpisode,
            seasonNumber = item.seasonNumber,
            resumeSeconds = existing?.resumeSeconds ?: normalizeResume(embyResume, durationSeconds),
            totalSeconds = existing?.totalSeconds?.takeIf { it > 0 } ?: durationSeconds,
            lastPlayedAtMs = nowMillis()
        )
        recordStarted(entry)
    }

    private fun recordStarted(entry: PlaybackHistoryEntry) {
        activeStartedAtMs = nowMillis()
        activeKey = upsertEntry(entry)
        persistAsync()
    }

    /** 每次轮询播放器快照时同步当前播放进度；无论从 App、遥控器还是电视端起播都会记录。 */
    fun observeSnapshot(snapshot: PlayerSnapshot) {
        val now = nowMillis()
        val isVideo = snapshot.active && (
            snapshot.mediaType.isNullOrBlank() ||
                snapshot.mediaType.equals(MediaType.VIDEO, ignoreCase = true)
            )
        if (!isVideo) {
            if (activeKey != null && now - activeStartedAtMs >= ACTIVE_START_GRACE_MS) {
                finalizeActive(now)
            }
            return
        }
        val key = resolveSnapshotKey(snapshot) ?: return
        val previousActiveKey = activeKey
        if (previousActiveKey != null && previousActiveKey != key) {
            finalizeActive(now)
        }
        val existing = findEntry(key)
        val kind = existing?.kind ?: resolveSnapshotKind(snapshot)
        val title = snapshot.title.trim().ifBlank { existing?.title.orEmpty() }
        if (title.isBlank()) return
        val resume = snapshot.elapsedSeconds.coerceAtLeast(0)
        val total = snapshot.totalSeconds.coerceAtLeast(0).takeIf { it > 0 } ?: existing?.totalSeconds ?: 0
        val entry = if (existing != null) {
            existing.copy(
                title = title,
                subtitle = snapshot.subtitle.trim().ifBlank { existing.subtitle },
                poster = snapshot.poster.trim().ifBlank { existing.poster },
                wide = existing.wide || kind == PlaybackHistoryKind.EPISODE,
                kodiId = existing.kodiId ?: snapshot.dbId.takeIf { it > 0 && key.startsWith(KODI_PREFIX) },
                filePath = snapshot.filePath.trim().takeIf {
                    it.isNotBlank() && existing.source == PlaybackHistorySource.KODI &&
                        existing.filePath.isBlank()
                } ?: existing.filePath,
                tvShowId = existing.tvShowId ?: snapshot.tvShowId,
                seasonNumber = existing.seasonNumber ?: snapshot.seasonNumber,
                resumeSeconds = resume,
                totalSeconds = total,
                lastPlayedAtMs = now
            )
        } else {
            PlaybackHistoryEntry(
                key = key,
                source = PlaybackHistorySource.KODI,
                kind = kind,
                kodiId = snapshot.dbId.takeIf { it > 0 && key.startsWith(KODI_PREFIX) },
                filePath = snapshot.filePath.trim().takeIf { key.startsWith(KODI_FILE_PREFIX) }.orEmpty(),
                title = title,
                subtitle = snapshot.subtitle.trim(),
                poster = snapshot.poster.trim(),
                wide = kind == PlaybackHistoryKind.EPISODE,
                tvShowId = snapshot.tvShowId,
                seasonNumber = snapshot.seasonNumber,
                resumeSeconds = resume,
                totalSeconds = total,
                lastPlayedAtMs = now
            )
        }
        val targetKey = upsertEntry(entry)
        if (previousActiveKey != targetKey) activeStartedAtMs = now
        activeKey = targetKey
        val needPersist = previousActiveKey != targetKey || existing == null ||
            now - lastProgressPersistAtMs >= PROGRESS_PERSIST_INTERVAL_MS
        if (needPersist) {
            lastProgressPersistAtMs = now
            persistAsync()
        }
    }

    /** 停止 / 断开连接 / 应用退出时落盘当前进度；看完（≥95%）时清理续播点。 */
    fun finishActivePlayback() {
        if (activeKey != null) finalizeActive(nowMillis())
    }

    fun flush() {
        persistAsync()
    }

    private fun finalizeActive(now: Long) {
        val key = activeKey ?: return
        activeKey = null
        val entry = findEntry(key) ?: return
        val total = entry.totalSeconds
        val finished = total > 0 && entry.resumeSeconds >= total * PlaybackHistoryEntry.COMPLETE_RATIO
        val resume = if (finished) 0 else entry.resumeSeconds.coerceAtLeast(0)
        updateEntryInternal(entry.copy(resumeSeconds = resume, lastPlayedAtMs = maxOf(entry.lastPlayedAtMs, now)))
        persistAsync()
    }

    private fun resolveSnapshotKey(snapshot: PlayerSnapshot): String? {
        val active = activeKey?.let(::findEntry)
        val file = snapshot.filePath.trim()
        val kodiKey = kodiKeyForSnapshot(snapshot)
        // R262: 播放中的条目若已由 App 入库（Emby 详情/影视库点击），优先沿用 activeKey，
        // 避免 Player.GetItem 缺少 id 时又生成 kodi:file:/kodi:title: 重复条目。
        val activeMatch = active?.takeIf { entry ->
            (entry.filePath.isNotBlank() && file == entry.filePath) ||
                titleMatches(snapshot, entry) ||
                (entry.source == PlaybackHistorySource.EMBY && snapshot.dbId <= 0 &&
                    (file.isBlank() || file.startsWith("http", ignoreCase = true) ||
                        file.startsWith("emby://", ignoreCase = true)))
        }?.key
        return activeMatch ?: kodiKey ?: when {
            file.isNotBlank() -> "$KODI_FILE_PREFIX$file"
            snapshot.title.isNotBlank() -> "kodi:title:${snapshot.title}|${snapshot.subtitle}"
            else -> null
        }
    }

    private fun titleMatches(snapshot: PlayerSnapshot, entry: PlaybackHistoryEntry): Boolean {
        val title = snapshot.title.trim()
        if (title.isBlank()) return true
        if (entry.title.isBlank()) return false
        return title.contains(entry.title, ignoreCase = true) || entry.title.contains(title, ignoreCase = true)
    }

    private fun kodiKeyForSnapshot(snapshot: PlayerSnapshot): String? {
        val id = snapshot.dbId
        if (id <= 0) return null
        return when (snapshot.dbType.lowercase(Locale.US)) {
            "movie" -> "kodi:movie:$id"
            "episode" -> "kodi:episode:$id"
            else -> null
        }
    }

    private fun resolveSnapshotKind(snapshot: PlayerSnapshot): PlaybackHistoryKind =
        when (snapshot.dbType.lowercase(Locale.US)) {
            "movie" -> PlaybackHistoryKind.MOVIE
            "episode" -> PlaybackHistoryKind.EPISODE
            else -> PlaybackHistoryKind.OTHER
        }

    private fun playEntry(key: String) {
        val entry = findEntry(key) ?: return
        if (playInFlight) return
        if (!host.ensureKodiConnected()) return
        val state = host.state()
        val kodiConfig = state.config
        playInFlight = true
        updateHistory { it.copy(playingKey = key, error = null) }
        DuneLog.i("History", "Play history item: key=$key, source=${entry.source}, kind=${entry.kind}")
        scope.launch {
            try {
                when {
                    entry.source == PlaybackHistorySource.EMBY -> playEmbyEntry(state, entry, kodiConfig)
                    entry.kodiId != null && entry.kind != PlaybackHistoryKind.OTHER -> {
                        val itemType = if (entry.kind == PlaybackHistoryKind.EPISODE) {
                            LibraryItemType.EPISODE
                        } else {
                            LibraryItemType.MOVIE
                        }
                        val item = LibraryItem(
                            type = itemType,
                            id = entry.kodiId,
                            title = entry.title,
                            subtitle = entry.subtitle,
                            poster = entry.poster,
                            wide = entry.wide,
                            tvShowId = entry.tvShowId,
                            seasonNumber = entry.seasonNumber
                        )
                        repository.playLibraryItem(kodiConfig, item)
                        // R262: 即使 Kodi 书签缺失（例如历史由 App 流式播放记录），也按历史进度补跳；
                        // 静默失败，避免 Kodi 原生 resume 已成功时误报续播失败。
                        seekIfNeeded(kodiConfig, entry.resumeSeconds, key, warnOnFailure = false)
                    }
                    entry.filePath.isNotBlank() -> {
                        repository.playStream(kodiConfig, entry.filePath)
                        seekIfNeeded(kodiConfig, entry.resumeSeconds, key)
                    }
                    else -> throw KodiRpcException(R.string.error_library_item_not_playable)
                }
                activeKey = upsertEntry(entry.copy(lastPlayedAtMs = nowMillis()))
                persistAsync()
                host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_history_play_sent)))
                DuneLog.i("History", "History play command accepted: key=$key")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("History", "Play history item failed: key=$key (${e.singleLineSummary()})")
                host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage()))))
            } finally {
                playInFlight = false
                updateHistory { it.copy(playingKey = null) }
            }
        }
    }

    private suspend fun playEmbyEntry(
        state: RemoteUiState,
        entry: PlaybackHistoryEntry,
        kodiConfig: DeviceConfig
    ) {
        val embyConfig = state.emby.config
        if (!embyConfig.isLoggedIn || entry.embyId.isBlank()) {
            throw KodiRpcException(R.string.emby_not_configured)
        }
        val streamUrl = embyRepository.resolveStreamUrl(embyConfig, entry.embyId)
        repository.playStream(kodiConfig, streamUrl)
        seekIfNeeded(kodiConfig, entry.resumeSeconds, entry.key)
    }

    private suspend fun seekIfNeeded(
        config: DeviceConfig,
        resumeSeconds: Int,
        key: String,
        warnOnFailure: Boolean = true
    ) {
        if (resumeSeconds <= 0) return
        var lastError: Exception? = null
        for (attempt in 0 until MAX_SEEK_ATTEMPTS) {
            try {
                repository.seekPlayer(config, resumeSeconds)
                return
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                lastError = e
                if (attempt < MAX_SEEK_ATTEMPTS - 1) delay(SEEK_RETRY_DELAY_MS)
            }
        }
        DuneLog.w(
            "History",
            "Resume seek failed after $MAX_SEEK_ATTEMPTS attempts: key=$key (${lastError?.singleLineSummary()})"
        )
        if (warnOnFailure) {
            host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_history_resume_failed)))
        }
    }

    private fun syncWithKodi(showErrorToast: Boolean) {
        if (syncJob?.isActive == true) return
        val state = host.state()
        if (state.connectionStatus != ConnectionStatus.CONNECTED) return
        val config = state.config
        updateHistory { it.copy(syncing = true, error = null) }
        syncJob = scope.launch {
            try {
                val live = repository.fetchPlaybackHistory(config)
                val before = host.state().history.entries
                val activeEntry = activeKey?.let(::findEntry)
                val merged = mergeEntries(before, live, activeKey)
                if (activeEntry != null && merged.none { it.key == activeKey }) {
                    activeKey = merged.firstOrNull { PlaybackHistoryCodec.sameIdentity(it, activeEntry) }?.key
                }
                updateHistory { it.copy(entries = merged, syncing = false, error = null) }
                if (merged != before) persistAsync()
                DuneLog.i("History", "Synced playback history: live=${live.size}, total=${merged.size}")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("History", "Sync playback history failed (${e.singleLineSummary()})")
                updateHistory { it.copy(syncing = false, error = e.userMessage()) }
                if (showErrorToast) {
                    host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage()))))
                }
            }
        }
    }

    private fun mergeEntries(
        local: List<PlaybackHistoryEntry>,
        live: List<PlaybackHistoryEntry>,
        active: String?
    ): List<PlaybackHistoryEntry> {
        val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
        local.forEach { byKey[it.key] = it }
        live.forEach { incoming ->
            val existing = byKey[incoming.key]
            val replace = existing == null ||
                (incoming.key != active && incoming.lastPlayedAtMs >= existing.lastPlayedAtMs)
            if (replace) {
                byKey[incoming.key] = incoming
            } else if (existing != null) {
                val filled = existing.copy(
                    poster = existing.poster.ifBlank { incoming.poster },
                    subtitle = existing.subtitle.ifBlank { incoming.subtitle },
                    filePath = existing.filePath.ifBlank { incoming.filePath },
                    totalSeconds = existing.totalSeconds.takeIf { it > 0 } ?: incoming.totalSeconds,
                    tvShowId = existing.tvShowId ?: incoming.tvShowId,
                    seasonNumber = existing.seasonNumber ?: incoming.seasonNumber,
                    wide = existing.wide || incoming.wide
                )
                if (filled != existing) byKey[incoming.key] = filled
            }
        }
        return PlaybackHistoryCodec.sanitize(byKey.values.toList())
    }

    private fun normalizeResume(resumeSeconds: Int, totalSeconds: Int): Int {
        if (resumeSeconds <= 0) return 0
        if (totalSeconds > 0 && resumeSeconds >= totalSeconds * PlaybackHistoryEntry.COMPLETE_RATIO) return 0
        return resumeSeconds
    }

    private fun findEntry(key: String): PlaybackHistoryEntry? =
        host.state().history.entries.firstOrNull { it.key == key }

    private fun upsertEntry(entry: PlaybackHistoryEntry): String {
        var canonicalKey = entry.key
        updateHistory { history ->
            val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
            history.entries.forEach { byKey[it.key] = it }
            byKey[entry.key] = entry
            val merged = PlaybackHistoryCodec.sanitize(byKey.values.toList())
            canonicalKey = merged.firstOrNull { it.key == entry.key }?.key
                ?: merged.firstOrNull { PlaybackHistoryCodec.sameIdentity(it, entry) }?.key
                ?: entry.key
            history.copy(entries = merged)
        }
        return canonicalKey
    }

    private fun updateEntryInternal(entry: PlaybackHistoryEntry) {
        updateHistory { history ->
            val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
            history.entries.forEach { byKey[it.key] = it }
            byKey[entry.key] = entry
            val merged = PlaybackHistoryCodec.sanitize(byKey.values.toList())
            history.copy(entries = merged)
        }
    }

    private fun updateHistory(transform: (HistoryUiState) -> HistoryUiState) {
        host.update { it.copy(history = transform(it.history)) }
    }

    private fun persistAsync() {
        scope.launch {
            persistMutex.withLock {
                val entries = host.state().history.entries
                try {
                    settingsStore.savePlaybackHistory(entries)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    DuneLog.w("History", "Save playback history failed (${e.singleLineSummary()})")
                }
            }
        }
    }

    private companion object {
        const val KODI_PREFIX = "kodi:"
        const val KODI_FILE_PREFIX = "kodi:file:"
        const val SECONDS_PER_MINUTE = 60
        const val TICKS_PER_SECOND = 10_000_000L
        const val PROGRESS_PERSIST_INTERVAL_MS = 5_000L
        const val ACTIVE_START_GRACE_MS = 1_500L
        const val SEEK_RETRY_DELAY_MS = 400L
        const val MAX_SEEK_ATTEMPTS = 10
    }
}
