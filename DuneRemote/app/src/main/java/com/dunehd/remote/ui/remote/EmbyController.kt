package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyFolder
import com.dunehd.remote.data.model.EmbyFolderKind
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.remote.EmbyException
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.StreamPlayback
import com.dunehd.remote.domain.repository.SettingsStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

sealed interface EmbyUiAction {
    data object EnsureLoaded : EmbyUiAction
    data object OpenLogin : EmbyUiAction
    data object DismissLogin : EmbyUiAction
    data class UpdateDraft(val draft: EmbyConfig) : EmbyUiAction
    data object Login : EmbyUiAction
    data object Logout : EmbyUiAction
    data object RefreshLibraries : EmbyUiAction
    data object ScanLibrary : EmbyUiAction
    data class OpenLibrary(val library: EmbyLibraryView) : EmbyUiAction
    data class OpenItem(val item: EmbyItem) : EmbyUiAction
    data object Back : EmbyUiAction
    data object Refresh : EmbyUiAction
    data object LoadMore : EmbyUiAction
    data class UpdateSearch(val query: String) : EmbyUiAction
    data object SubmitSearch : EmbyUiAction
    data object LoadMoreSearch : EmbyUiAction
    data object ToggleFavorite : EmbyUiAction
    data object PlayDetail : EmbyUiAction
    data object OpenChildren : EmbyUiAction
}

/** 原生 Emby 登录、媒体库浏览、服务器扫描、详情页与收藏/播放状态机。 */
@Suppress("TooGenericExceptionCaught") // UI 边界统一兜底网络/解析异常并转为用户提示
class EmbyController(
    private val repository: EmbyRepository,
    private val playback: StreamPlayback,
    private val settingsStore: SettingsStore,
    private val scope: CoroutineScope,
    private val host: Host
) {
    data class Host(
        val state: () -> RemoteUiState,
        val update: ((RemoteUiState) -> RemoteUiState) -> Unit,
        val emit: (RemoteUiEvent) -> Unit,
        val ensureKodiConnected: () -> Boolean,
        val refreshSnapshot: suspend () -> Unit,
        val onPlaybackStarted: (EmbyItem) -> Unit = {}
    )

    private var loadSeq = 0
    private var searchSeq = 0
    private var detailSeq = 0
    private var scanJob: Job? = null

    @Suppress("CyclomaticComplexMethod") // 单一 action 分发入口，分支均为一一映射
    fun handle(action: EmbyUiAction) {
        when (action) {
            EmbyUiAction.EnsureLoaded -> ensureLoaded()
            EmbyUiAction.OpenLogin -> openLogin()
            EmbyUiAction.DismissLogin -> dismissLogin()
            is EmbyUiAction.UpdateDraft -> updateDraft(action.draft)
            EmbyUiAction.Login -> login()
            EmbyUiAction.Logout -> logout()
            EmbyUiAction.RefreshLibraries -> loadLibraries()
            EmbyUiAction.ScanLibrary -> scanLibrary()
            is EmbyUiAction.OpenLibrary -> openLibrary(action.library)
            is EmbyUiAction.OpenItem -> openItem(action.item)
            EmbyUiAction.Back -> back()
            EmbyUiAction.Refresh -> refresh()
            EmbyUiAction.LoadMore -> loadMore()
            is EmbyUiAction.UpdateSearch -> updateSearchQuery(action.query)
            EmbyUiAction.SubmitSearch -> submitSearch()
            EmbyUiAction.LoadMoreSearch -> loadMoreSearch()
            EmbyUiAction.ToggleFavorite -> toggleFavorite()
            EmbyUiAction.PlayDetail -> playDetail()
            EmbyUiAction.OpenChildren -> openChildren()
        }
    }

    private fun updateEmby(transform: (EmbyUiState) -> EmbyUiState) {
        host.update { it.copy(emby = transform(it.emby)) }
    }

    private fun ensureLoaded() {
        val emby = host.state().emby
        if (!emby.connected || emby.librariesLoaded || emby.librariesLoading) return
        loadLibraries()
    }

    private fun openLogin() {
        updateEmby { emby ->
            emby.copy(
                showLoginDialog = true,
                draft = if (emby.config.serverUrl.isNotBlank()) emby.config else emby.draft,
                dialogError = null
            )
        }
    }

    private fun dismissLogin() {
        if (host.state().emby.loggingIn) return
        updateEmby { it.copy(showLoginDialog = false, dialogError = null) }
    }

    private fun updateDraft(draft: EmbyConfig) {
        updateEmby { it.copy(draft = draft, dialogError = null) }
    }

    private fun login() {
        val draft = host.state().emby.draft
        val validation = validateLoginDraft(draft)
        if (validation != null) {
            updateEmby { it.copy(dialogError = validation) }
            return
        }
        if (host.state().emby.loggingIn) return
        val normalized = draft.copy(
            serverUrl = EmbyConfig.normalizeServerUrl(draft.serverUrl),
            username = draft.username.trim()
        )
        updateEmby { it.copy(loggingIn = true, dialogError = null) }
        scope.launch {
            try {
                val auth = repository.authenticate(normalized)
                persistConfigSafely(auth.config)
                host.update { current ->
                    current.copy(
                        emby = EmbyUiState(
                            config = auth.config,
                            draft = auth.config,
                            scanMessage = null
                        )
                    )
                }
                val serverName = auth.session.serverName.ifBlank { "Emby" }
                DuneLog.i("Emby", "Logged in: server=$serverName, user=${auth.session.userName}")
                host.emit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.toast_emby_login_success, listOf(serverName, auth.session.userName))
                    )
                )
                loadLibrariesInternal()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("Emby", "Login failed", e)
                updateEmby { it.copy(loggingIn = false, dialogError = e.userMessage()) }
            }
        }
    }

    private fun validateLoginDraft(draft: EmbyConfig): UiText? = when {
        !EmbyConfig.isValidServerUrl(draft.serverUrl) -> UiText.Resource(R.string.error_emby_url_invalid)
        draft.username.trim().isBlank() -> UiText.Resource(R.string.error_emby_username_required)
        else -> null
    }

    private suspend fun persistConfigSafely(config: EmbyConfig) {
        try {
            settingsStore.saveEmbyConfig(config)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.w("Emby", "Persist Emby config failed", e)
        }
    }

    private fun logout() {
        scanJob?.cancel()
        scanJob = null
        loadSeq++
        searchSeq++
        detailSeq++
        val current = host.state().emby.config
        val cleared = EmbyConfig(
            serverUrl = current.serverUrl,
            username = current.username,
            deviceId = current.deviceId
        )
        scope.launch {
            persistConfigSafely(cleared)
            host.update {
                it.copy(emby = EmbyUiState(config = cleared, draft = cleared))
            }
            host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_emby_logged_out)))
        }
    }

    private fun loadLibraries() {
        if (!host.state().emby.connected) return
        if (host.state().emby.librariesLoading) return
        updateEmby { it.copy(librariesLoading = true, librariesError = null) }
        scope.launch { loadLibrariesInternal() }
    }

    private suspend fun loadLibrariesInternal() {
        val config = host.state().emby.config
        if (!config.isLoggedIn) return
        try {
            val views = repository.fetchViews(config)
            updateEmby {
                it.copy(
                    libraries = views,
                    librariesLoaded = true,
                    librariesLoading = false,
                    librariesError = null
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.w("Emby", "Load libraries failed", e)
            updateEmby { it.copy(librariesLoading = false, librariesLoaded = false, librariesError = e.userMessage()) }
        }
    }

    private fun openLibrary(library: EmbyLibraryView) {
        if (!host.state().emby.connected) return
        openPath(
            listOf(
                EmbyFolder(
                    id = library.id,
                    title = library.name,
                    kind = EmbyFolderKind.LIBRARY,
                    collectionType = library.collectionType
                )
            )
        )
    }

    private fun openItem(item: EmbyItem) {
        if (!host.state().emby.connected) return
        if (item.type.equals("Folder", ignoreCase = true) || item.type.equals("BoxSet", ignoreCase = true)) {
            openPath(
                host.state().emby.path + EmbyFolder(
                    id = item.id,
                    title = item.title,
                    kind = EmbyFolderKind.LIBRARY,
                    collectionType = "mixed"
                )
            )
        } else {
            openDetail(item.id)
        }
    }

    private fun openDetail(itemId: String) {
        val config = host.state().emby.config
        if (!config.isLoggedIn || itemId.isBlank()) return
        val seq = ++detailSeq
        updateEmby {
            it.copy(
                detailItemId = itemId,
                detail = null,
                detailLoading = true,
                detailError = null,
                detailFavoriteUpdating = false,
                detailPlaying = false
            )
        }
        scope.launch {
            try {
                val detail = repository.fetchItemDetail(config, itemId)
                if (seq != detailSeq) return@launch
                updateEmby { it.copy(detail = detail, detailLoading = false, detailError = null) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != detailSeq) return@launch
                DuneLog.w("Emby", "Load detail failed: $itemId", e)
                updateEmby { it.copy(detailLoading = false, detailError = e.userMessage()) }
            }
        }
    }

    private fun back(): Boolean {
        val emby = host.state().emby
        if (emby.detail != null || emby.detailLoading || emby.detailError != null) {
            detailSeq++
            updateEmby {
                it.copy(
                    detailItemId = "",
                    detail = null,
                    detailLoading = false,
                    detailError = null,
                    detailFavoriteUpdating = false,
                    detailPlaying = false
                )
            }
            return true
        }
        if (emby.searchActive || emby.searchQuery.isNotBlank()) {
            searchSeq++
            updateEmby {
                it.copy(
                    searchQuery = "",
                    searchActive = false,
                    searchItems = emptyList(),
                    searchTotal = 0,
                    searchHasMore = false,
                    searchLoading = false,
                    searchLoadingMore = false,
                    searchError = null
                )
            }
            return true
        }
        if (emby.path.isEmpty()) return false
        loadSeq++
        val nextPath = emby.path.dropLast(1)
        if (nextPath.isEmpty()) {
            updateEmby {
                it.copy(
                    path = emptyList(),
                    items = emptyList(),
                    total = 0,
                    hasMore = false,
                    loading = false,
                    loadingMore = false,
                    error = null
                )
            }
        } else {
            openPath(nextPath)
        }
        return true
    }

    private fun refresh() {
        val emby = host.state().emby
        if (!emby.connected) return
        when {
            emby.detailItemId.isNotBlank() && (emby.detail != null || emby.detailLoading || emby.detailError != null) ->
                openDetail(emby.detailItemId)
            emby.searchActive && emby.searchQuery.isNotBlank() -> submitSearch()
            emby.path.isNotEmpty() -> openPath(emby.path)
            else -> loadLibraries()
        }
    }

    private fun openPath(path: List<EmbyFolder>) {
        val folder = path.lastOrNull() ?: return
        val config = host.state().emby.config
        if (!config.isLoggedIn) return
        val seq = ++loadSeq
        searchSeq++
        detailSeq++
        updateEmby {
            it.copy(
                path = path,
                items = emptyList(),
                total = 0,
                hasMore = false,
                loading = true,
                loadingMore = false,
                error = null,
                detailItemId = "",
                detail = null,
                detailLoading = false,
                detailError = null,
                searchQuery = "",
                searchActive = false,
                searchItems = emptyList(),
                searchTotal = 0,
                searchHasMore = false,
                searchLoading = false,
                searchLoadingMore = false,
                searchError = null
            )
        }
        loadPage(config, folder, 0, seq, append = false)
    }

    private fun loadMore() {
        val emby = host.state().emby
        val folder = emby.path.lastOrNull() ?: return
        if (emby.loading || emby.loadingMore) return
        if (emby.searchActive || !emby.hasMore) return
        val seq = ++loadSeq
        updateEmby { it.copy(loadingMore = true, error = null) }
        loadPage(emby.config, folder, emby.items.size, seq, append = true)
    }

    private fun loadPage(
        config: EmbyConfig,
        folder: EmbyFolder,
        start: Int,
        seq: Int,
        append: Boolean
    ) {
        scope.launch {
            try {
                val page = repository.fetchItems(
                    config,
                    EmbyItemsRequest(
                        parentId = folder.id,
                        includeItemTypes = folder.includeItemTypes,
                        recursive = folder.recursive,
                        start = start,
                        limit = EmbyItemsRequest.DEFAULT_LIMIT,
                        sortBy = folder.sortBy
                    )
                )
                if (seq != loadSeq) return@launch
                updateEmby { current ->
                    if (current.path.lastOrNull()?.id != folder.id) {
                        current
                    } else {
                        current.copy(
                            items = if (append) current.items + page.items else page.items,
                            total = page.total,
                            hasMore = page.hasMore,
                            loading = false,
                            loadingMore = false,
                            error = null
                        )
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != loadSeq) return@launch
                DuneLog.w("Emby", "Load items failed: ${folder.id}", e)
                updateEmby { current ->
                    if (current.path.lastOrNull()?.id != folder.id) current
                    else current.copy(loading = false, loadingMore = false, error = e.userMessage())
                }
            }
        }
    }

    private fun updateSearchQuery(query: String) {
        val truncated = query.take(MAX_SEARCH_LENGTH)
        if (truncated == host.state().emby.searchQuery) return
        searchSeq++
        if (truncated.isBlank()) {
            updateEmby {
                it.copy(
                    searchQuery = "",
                    searchActive = false,
                    searchItems = emptyList(),
                    searchTotal = 0,
                    searchHasMore = false,
                    searchLoading = false,
                    searchLoadingMore = false,
                    searchError = null
                )
            }
        } else {
            updateEmby {
                it.copy(
                    searchQuery = truncated,
                    searchLoading = false,
                    searchLoadingMore = false,
                    searchError = null
                )
            }
        }
    }

    private fun submitSearch() {
        val emby = host.state().emby
        if (!emby.connected) return
        val query = emby.searchQuery.trim()
        if (query.isBlank()) {
            updateSearchQuery("")
            return
        }
        val seq = ++searchSeq
        val config = emby.config
        updateEmby {
            it.copy(
                searchActive = true,
                searchItems = emptyList(),
                searchTotal = 0,
                searchHasMore = false,
                searchLoading = true,
                searchLoadingMore = false,
                searchError = null,
                detailItemId = "",
                detail = null,
                detailLoading = false,
                detailError = null
            )
        }
        scope.launch {
            try {
                val page = repository.fetchItems(
                    config,
                    EmbyItemsRequest(
                        includeItemTypes = "Movie,Series",
                        recursive = true,
                        searchTerm = query,
                        limit = EmbyItemsRequest.DEFAULT_LIMIT
                    )
                )
                if (seq != searchSeq) return@launch
                updateEmby {
                    it.copy(
                        searchItems = page.items,
                        searchTotal = page.total,
                        searchHasMore = page.hasMore,
                        searchLoading = false
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != searchSeq) return@launch
                DuneLog.w("Emby", "Search failed", e)
                updateEmby { it.copy(searchLoading = false, searchError = e.userMessage()) }
            }
        }
    }

    private fun loadMoreSearch() {
        val emby = host.state().emby
        if (!emby.searchActive) return
        if (emby.searchLoading || emby.searchLoadingMore) return
        if (!emby.searchHasMore) return
        val seq = ++searchSeq
        val query = emby.searchQuery.trim()
        val start = emby.searchItems.size
        val config = emby.config
        updateEmby { it.copy(searchLoadingMore = true, searchError = null) }
        scope.launch {
            try {
                val page = repository.fetchItems(
                    config,
                    EmbyItemsRequest(
                        includeItemTypes = "Movie,Series",
                        recursive = true,
                        searchTerm = query,
                        start = start,
                        limit = EmbyItemsRequest.DEFAULT_LIMIT
                    )
                )
                if (seq != searchSeq) return@launch
                updateEmby {
                    it.copy(
                        searchItems = it.searchItems + page.items,
                        searchTotal = page.total,
                        searchHasMore = page.hasMore,
                        searchLoadingMore = false
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != searchSeq) return@launch
                DuneLog.w("Emby", "Load more search failed", e)
                updateEmby { it.copy(searchLoadingMore = false, searchError = e.userMessage()) }
            }
        }
    }

    private fun openChildren() {
        val emby = host.state().emby
        val item = emby.detail?.item ?: return
        val path = when {
            item.isSeries -> {
                val base = if (emby.path.firstOrNull()?.kind == EmbyFolderKind.LIBRARY) listOf(emby.path.first()) else emptyList()
                base + EmbyFolder(item.id, item.title, EmbyFolderKind.SERIES)
            }
            item.isSeason -> seasonPath(emby.path, item)
            else -> return
        }
        if (path.isEmpty()) return
        openPath(path)
    }

    private fun seasonPath(currentPath: List<EmbyFolder>, item: EmbyItem): List<EmbyFolder> {
        val existingSeries = currentPath.lastOrNull { it.kind == EmbyFolderKind.SERIES }
        val seriesId = item.seriesId.ifBlank { existingSeries?.id.orEmpty() }
        if (seriesId.isBlank()) return emptyList()
        val seriesFolder = existingSeries ?: EmbyFolder(
            id = seriesId,
            title = item.seriesName,
            kind = EmbyFolderKind.SERIES
        )
        val base = when {
            currentPath.lastOrNull()?.kind == EmbyFolderKind.SERIES -> currentPath
            currentPath.firstOrNull()?.kind == EmbyFolderKind.LIBRARY -> currentPath + seriesFolder
            else -> listOf(seriesFolder)
        }
        return base + EmbyFolder(item.id, item.title, EmbyFolderKind.SEASON)
    }

    private fun toggleFavorite() {
        val emby = host.state().emby
        val detail = emby.detail ?: return
        if (emby.detailFavoriteUpdating || !emby.connected) return
        val target = !detail.item.favorite
        val itemId = detail.item.id
        updateEmby { it.copy(detailFavoriteUpdating = true) }
        scope.launch {
            try {
                repository.setFavorite(emby.config, itemId, target)
                updateEmby { current ->
                    val currentDetail = current.detail
                    if (currentDetail?.item?.id == itemId) {
                        current.copy(
                            detail = currentDetail.copy(item = currentDetail.item.copy(favorite = target)),
                            detailFavoriteUpdating = false
                        )
                    } else {
                        current.copy(detailFavoriteUpdating = false)
                    }
                }
                host.emit(
                    RemoteUiEvent.Message(
                        UiText.Resource(if (target) R.string.toast_emby_favorite_added else R.string.toast_emby_favorite_removed)
                    )
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("Emby", "Favorite failed: $itemId", e)
                updateEmby { it.copy(detailFavoriteUpdating = false) }
                host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage()))))
            }
        }
    }

    private fun playDetail() {
        val emby = host.state().emby
        val detail = emby.detail ?: return
        if (emby.detailPlaying) return
        if (!host.ensureKodiConnected()) return
        val embyConfig = emby.config
        updateEmby { it.copy(detailPlaying = true) }
        scope.launch {
            try {
                val target = resolvePlayableItem(embyConfig, detail.item)
                val streamUrl = repository.resolveStreamUrl(embyConfig, target.id)
                playback.playStream(host.state().config, streamUrl)
                host.onPlaybackStarted(target)
                updateEmby { it.copy(detailPlaying = false) }
                host.refreshSnapshot()
                host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_emby_play_sent)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("Emby", "Play detail failed", e)
                updateEmby { it.copy(detailPlaying = false) }
                host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage()))))
            }
        }
    }

    private suspend fun resolvePlayableItem(config: EmbyConfig, item: EmbyItem): EmbyItem {
        if (item.isPlayable) return item
        if (item.isSeason || item.isSeries) {
            val page = repository.fetchItems(
                config,
                EmbyItemsRequest(
                    parentId = item.id,
                    includeItemTypes = "Episode",
                    recursive = item.isSeries,
                    limit = 1,
                    sortBy = "ParentIndexNumber,IndexNumber",
                    sortOrder = "Ascending"
                )
            )
            return page.items.firstOrNull() ?: throw EmbyException(R.string.error_emby_no_episode)
        }
        throw EmbyException(R.string.error_emby_not_playable)
    }

    private fun scanLibrary() {
        val emby = host.state().emby
        if (!emby.connected || emby.scanRunning) return
        val config = emby.config
        updateEmby {
            it.copy(
                scanRunning = true,
                scanProgress = null,
                scanMessage = UiText.Resource(R.string.emby_scan_requesting)
            )
        }
        scanJob?.cancel()
        scanJob = scope.launch {
            try {
                repository.refreshLibrary(config)
                updateEmby { it.copy(scanMessage = UiText.Resource(R.string.emby_scan_running)) }
                var state = repository.fetchScanState(config)
                var attempts = 0
                while (state.isRunning && attempts < MAX_SCAN_POLLS) {
                    val progress = state.progress
                    val message = if (progress != null) {
                        UiText.Resource(R.string.emby_scan_progress, listOf(progress))
                    } else {
                        UiText.Resource(R.string.emby_scan_running)
                    }
                    updateEmby { it.copy(scanProgress = progress, scanMessage = message) }
                    delay(SCAN_POLL_DELAY_MS)
                    attempts++
                    state = repository.fetchScanState(config)
                }
                val finished = !state.isRunning
                if (finished) {
                    updateEmby {
                        it.copy(
                            scanRunning = false,
                            scanProgress = null,
                            scanMessage = UiText.Resource(R.string.emby_scan_done)
                        )
                    }
                    host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_emby_scan_done)))
                } else {
                    updateEmby {
                        it.copy(
                            scanRunning = false,
                            scanProgress = state.progress,
                            scanMessage = UiText.Resource(R.string.emby_scan_still_running)
                        )
                    }
                    host.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_emby_scan_still_running)))
                }
                refreshAfterScan()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("Emby", "Library scan failed", e)
                updateEmby {
                    it.copy(scanRunning = false, scanProgress = null, scanMessage = e.userMessage())
                }
                host.emit(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_emby_scan_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    private suspend fun refreshAfterScan() {
        val emby = host.state().emby
        val config = emby.config
        try {
            val views = repository.fetchViews(config)
            updateEmby { it.copy(libraries = views, librariesLoaded = true, librariesError = null) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.w("Emby", "Refresh views after scan failed", e)
        }
        when {
            emby.detailItemId.isNotBlank() -> openDetail(emby.detailItemId)
            emby.searchActive && emby.searchQuery.isNotBlank() -> submitSearch()
            emby.path.isNotEmpty() -> openPath(emby.path)
        }
    }

    private companion object {
        const val MAX_SEARCH_LENGTH = 48
        const val MAX_SCAN_POLLS = 30
        const val SCAN_POLL_DELAY_MS = 2_000L
    }
}
