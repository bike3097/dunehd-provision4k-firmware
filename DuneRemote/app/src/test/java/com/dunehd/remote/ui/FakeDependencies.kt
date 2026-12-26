package com.dunehd.remote.ui

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyAuthResult
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.model.EmbyMediaSource
import com.dunehd.remote.data.model.EmbyPage
import com.dunehd.remote.data.model.EmbyScanState
import com.dunehd.remote.data.model.EmbySession
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.LibraryRequest
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.MediaTrack
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistItem
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.PvrBroadcast
import com.dunehd.remote.data.model.PvrChannel
import com.dunehd.remote.data.model.PvrTimer
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiHello
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore
import java.io.IOException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.flow

class FakeSettingsStore(
    var saved: DeviceConfig = DeviceConfig(),
    initialDevices: List<DeviceConfig>? = null
) : SettingsStore {
    val devices: MutableList<DeviceConfig> = when {
        initialDevices != null -> initialDevices.toMutableList()
        saved.host.isNotBlank() || saved.id.isNotBlank() -> mutableListOf(
            saved.copy(id = saved.id.ifBlank { DEFAULT_DEVICE_ID })
        )
        else -> mutableListOf()
    }
    var loadCount = 0
    var saveCount = 0
    var tinyPpiConfig = TinyPpiConfig()
    var tinyPpiSaveCount = 0
    var themeMode = ThemeMode.AUTO
    var themeSaveCount = 0
    var themeStyle = ThemeStyle.CLASSIC_GOLD
    var themeStyleSaveCount = 0
    var inputPreferences = InputPreferences()
    var inputPreferencesSaveCount = 0
    var securityPreferences = SecurityPreferences()
    var securityPreferencesSaveCount = 0
    var embyConfig = EmbyConfig()
    var embySaveCount = 0
    var playbackHistory: List<PlaybackHistoryEntry> = emptyList()
    var playbackHistorySaveCount = 0

    init {
        if (devices.isNotEmpty()) saved = devices.first()
    }

    override suspend fun loadDevices(): List<DeviceConfig> = devices.toList()

    override suspend fun loadActiveDevice(): DeviceConfig? {
        loadCount++
        return devices.firstOrNull { it.id == saved.id } ?: saved.takeIf { it.isValid }
    }

    override suspend fun saveDevice(config: DeviceConfig): DeviceConfig {
        saveCount++
        val stored = config.copy(id = config.id.ifBlank { "device-${devices.size + 1}" })
        val index = devices.indexOfFirst { it.id == stored.id }
        if (index >= 0) devices[index] = stored else devices.add(stored)
        saved = stored
        return stored
    }

    override suspend fun deleteDevice(id: String) {
        devices.removeAll { it.id == id }
        if (saved.id == id) saved = devices.firstOrNull() ?: DeviceConfig()
    }

    override suspend fun setActiveDevice(id: String) {
        val device = devices.firstOrNull { it.id == id } ?: return
        saved = device
    }

    override suspend fun loadTinyPpiConfig(): TinyPpiConfig = tinyPpiConfig

    override suspend fun saveTinyPpiConfig(config: TinyPpiConfig) {
        tinyPpiSaveCount++
        tinyPpiConfig = config
    }

    override suspend fun loadThemeMode(): ThemeMode = themeMode

    override suspend fun saveThemeMode(mode: ThemeMode) {
        themeSaveCount++
        themeMode = mode
    }

    override suspend fun loadThemeStyle(): ThemeStyle = themeStyle

    override suspend fun saveThemeStyle(style: ThemeStyle) {
        themeStyleSaveCount++
        themeStyle = style
    }

    override suspend fun loadInputPreferences(): InputPreferences = inputPreferences

    override suspend fun saveInputPreferences(preferences: InputPreferences) {
        inputPreferencesSaveCount++
        inputPreferences = preferences
    }

    override suspend fun loadSecurityPreferences(): SecurityPreferences = securityPreferences

    override suspend fun saveSecurityPreferences(preferences: SecurityPreferences) {
        securityPreferencesSaveCount++
        securityPreferences = preferences
    }

    override suspend fun loadEmbyConfig(): EmbyConfig = embyConfig

    override suspend fun saveEmbyConfig(config: EmbyConfig) {
        embySaveCount++
        embyConfig = config
    }

    override suspend fun loadPlaybackHistory(): List<PlaybackHistoryEntry> = playbackHistory

    override suspend fun savePlaybackHistory(entries: List<PlaybackHistoryEntry>) {
        playbackHistorySaveCount++
        playbackHistory = entries
    }

    private companion object {
        const val DEFAULT_DEVICE_ID = "device-1"
    }
}

class FakeRemoteRepository(
    var failConnect: Boolean = false,
    private val actionDelaysMs: Map<RemoteAction, Long> = emptyMap()
) : RemoteRepository {
    val actions = mutableListOf<RemoteAction>()
    val events = MutableSharedFlow<Unit>(extraBufferCapacity = 8)
    var eventAttempts = 0
    var failEvents: Exception? = null
    val sentTexts = mutableListOf<String>()
    val audioStreamCalls = mutableListOf<Pair<Int, Int>>()
    val subtitleCalls = mutableListOf<Pair<Int, Int?>>()
    val playlistCalls = mutableListOf<Pair<Int, Int>>()
    var shutdownCount = 0
    var screenshotCount = 0
    var fetchCount = 0
    var monitorFetchCount = 0
    var tinyPpiFetchCount = 0
    var tinyPpiTestCount = 0
    var failPoll = false
    var failMonitorInfo = false
    var failTinyPpi = false
    var tinyPpiHello = TinyPpiHello(version = "2.7.6", authRead = true)
    var tinyPpiSnapshot = TinyPpiSnapshot(playing = true, title = "Movie")
    var snapshot = PlayerSnapshot.idle()
    var monitorInfo = MonitorInfo(
        cpuUsage = "23%",
        cpuFrequency = "1800 MHz",
        memoryUsed = "1024 MB",
        memoryTotal = "4096 MB",
        memoryUsedPercent = "25%",
        videoDecoder = "hevc",
        videoHardwareDecoder = true,
        pixelFormat = "NV12",
        deinterlaceMethod = "none",
        videoBitrate = "42.5",
        systemFps = "60.00",
        videoHdrType = "HDR10",
        audioDecoder = "truehd",
        audioBitsPerSample = "24",
        audioSampleRate = "48000",
        audioBitrate = "3840"
    )
    var tracks = PlaybackTracks(
        playerId = 1,
        audioTracks = listOf(MediaTrack(1, "eng · AC3"), MediaTrack(2, "chi · AAC")),
        currentAudioIndex = 1,
        subtitleTracks = listOf(MediaTrack(1, "chi · SRT")),
        currentSubtitleIndex = 1,
        subtitleEnabled = true
    )
    var playlist = PlaylistSelection(
        playerId = 1,
        items = listOf(PlaylistItem(0, "Episode 1", "Show · S01E01"))
    )
    val libraryCalls = mutableListOf<LibraryRequest>()
    val playedLibraryItems = mutableListOf<LibraryItem>()
    var libraryPage = LibraryPage(
        items = listOf(LibraryItem(com.dunehd.remote.data.model.LibraryItemType.MOVIE, 7, "Movie A")),
        total = 1,
        hasMore = false
    )
    var failLibrary = false
    val playedStreams = mutableListOf<String>()
    val seekCalls = mutableListOf<Int>()
    var failSeek = false
    var playbackHistory: List<PlaybackHistoryEntry> = emptyList()
    var failPlaybackHistory = false
    var playbackHistoryFetchCount = 0
    var libraryPages: MutableMap<com.dunehd.remote.data.model.LibraryCategory, LibraryPage> = mutableMapOf()

    override suspend fun getServerInfo(config: DeviceConfig): ServerInfo {
        if (failConnect) throw IOException("连接被拒绝")
        return ServerInfo(name = "Kodi", version = "21.3")
    }

    override suspend fun sendAction(config: DeviceConfig, action: RemoteAction) {
        actionDelaysMs[action]?.let { delay(it) }
        actions += action
    }

    override suspend fun shutdown(config: DeviceConfig) {
        shutdownCount++
    }

    override suspend fun takeScreenshot(config: DeviceConfig) {
        screenshotCount++
    }

    var pvrChannels = listOf(PvrChannel(1, "CCTV-1", "1"), PvrChannel(2, "CCTV-2", "2"))
    var pvrBroadcasts = listOf(
        PvrBroadcast(10, 1, "新闻联播", "2026-12-22T19:00:00", "2026-12-22T19:30:00", false)
    )
    val pvrTimers = mutableListOf<PvrTimer>()
    val pvrTimerAdds = mutableListOf<Int>()
    val pvrTimerDeletes = mutableListOf<Int>()
    var failPvr = false

    override suspend fun fetchPvrChannels(config: DeviceConfig): List<PvrChannel> {
        if (failPvr) throw IOException("PVR 不可用")
        return pvrChannels
    }

    override suspend fun fetchPvrBroadcasts(config: DeviceConfig, channelId: Int): List<PvrBroadcast> {
        if (failPvr) throw IOException("PVR 不可用")
        return pvrBroadcasts.map { if (it.channelId == channelId) it else it.copy(channelId = channelId) }
    }

    override suspend fun fetchPvrTimers(config: DeviceConfig): List<PvrTimer> {
        if (failPvr) throw IOException("PVR 不可用")
        return pvrTimers.toList()
    }

    override suspend fun addPvrTimer(config: DeviceConfig, broadcastId: Int) {
        if (failPvr) throw IOException("PVR 不可用")
        pvrTimerAdds += broadcastId
        pvrTimers += PvrTimer(100 + broadcastId, "录制的节目", "2026-12-22T19:00:00", "2026-12-22T19:30:00")
    }

    override suspend fun deletePvrTimer(config: DeviceConfig, timerId: Int) {
        if (failPvr) throw IOException("PVR 不可用")
        pvrTimerDeletes += timerId
        pvrTimers.removeAll { it.timerId == timerId }
    }

    override suspend fun fetchPlayerSnapshot(config: DeviceConfig): PlayerSnapshot {
        fetchCount++
        if (failPoll) throw IOException("轮询失败")
        return snapshot
    }

    override suspend fun fetchMonitorInfo(config: DeviceConfig): MonitorInfo {
        monitorFetchCount++
        if (failMonitorInfo) throw IOException("InfoLabels 失败")
        return monitorInfo
    }

    override suspend fun fetchTinyPpiState(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiSnapshot {
        tinyPpiFetchCount++
        if (failTinyPpi) throw IOException("TinyPPI 不可用")
        return tinyPpiSnapshot
    }

    override suspend fun testTinyPpi(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiHello {
        tinyPpiTestCount++
        if (failTinyPpi) throw IOException("TinyPPI 不可用")
        return tinyPpiHello
    }

    override fun observePlayerEvents(config: DeviceConfig): Flow<Unit> = flow {
        eventAttempts++
        failEvents?.let { throw it }
        events.collect { emit(it) }
    }

    override suspend fun sendText(config: DeviceConfig, text: String) {
        sentTexts += text
    }

    override suspend fun fetchPlaybackTracks(config: DeviceConfig): PlaybackTracks = tracks

    override suspend fun setAudioTrack(config: DeviceConfig, playerId: Int, streamIndex: Int) {
        audioStreamCalls += playerId to streamIndex
    }

    override suspend fun setSubtitle(config: DeviceConfig, playerId: Int, subtitleIndex: Int?) {
        subtitleCalls += playerId to subtitleIndex
    }

    override suspend fun fetchPlaylist(config: DeviceConfig): PlaylistSelection = playlist

    override suspend fun playPlaylistItem(config: DeviceConfig, playerId: Int, index: Int) {
        playlistCalls += playerId to index
    }

    override suspend fun fetchLibraryPage(config: DeviceConfig, request: LibraryRequest): LibraryPage {
        libraryCalls += request
        if (failLibrary) throw IOException("影视库加载失败")
        return libraryPages[request.category] ?: libraryPage
    }

    override suspend fun playLibraryItem(config: DeviceConfig, item: LibraryItem) {
        playedLibraryItems += item
    }

    override suspend fun playStream(config: DeviceConfig, url: String) {
        playedStreams += url
    }

    override suspend fun fetchPlaybackHistory(config: DeviceConfig): List<PlaybackHistoryEntry> {
        playbackHistoryFetchCount++
        if (failPlaybackHistory) throw IOException("历史播放加载失败")
        return playbackHistory
    }

    override suspend fun seekPlayer(config: DeviceConfig, seconds: Int) {
        if (failSeek) throw IOException("跳转失败")
        seekCalls += seconds
    }
}

class FakeEmbyRepository : EmbyRepository {
    var authCount = 0
    var failLogin: Exception? = null
    var failViews: Exception? = null
    var failItems: Exception? = null
    var failDetail: Exception? = null
    var failFavorite: Exception? = null
    var failRefresh: Exception? = null
    var refreshCount = 0
    var scanState = EmbyScanState(state = "Idle")
    var scanStateCalls = 0
    var views = listOf(EmbyLibraryView(id = "lib1", name = "电影", collectionType = "movies"))
    val itemRequests = mutableListOf<EmbyItemsRequest>()
    val detailCalls = mutableListOf<String>()
    val favoriteCalls = mutableListOf<Pair<String, Boolean>>()
    val resolvedItems = mutableListOf<String>()
    var streamUrl = "http://emby.test/Videos/movie1/stream?static=true"
    var detail = EmbyItemDetail(
        item = EmbyItem(
            id = "movie1",
            type = "Movie",
            title = "测试电影",
            originalTitle = "Test Movie",
            year = 2026,
            overview = "剧情简介",
            rating = 7.8,
            runtimeMinutes = 122,
            genres = listOf("动作", "剧情"),
            posterUrl = "http://emby.test/Items/movie1/Images/Primary",
            backdropUrl = "http://emby.test/Items/movie1/Images/Backdrop",
            favorite = false
        ),
        cast = listOf(com.dunehd.remote.data.model.EmbyPerson(id = "p1", name = "演员甲", role = "主角", type = "Actor")),
        mediaSources = listOf(
            EmbyMediaSource(
                id = "src1",
                name = "1080P",
                path = "/media/movies/test.mkv",
                container = "mkv",
                videoCodec = "hevc",
                videoWidth = 1920,
                videoHeight = 1080
            )
        )
    )
    var pages: (EmbyItemsRequest) -> EmbyPage = { request ->
        when {
            request.searchTerm.isNotBlank() -> EmbyPage(
                items = listOf(detail.item),
                total = 1,
                hasMore = false
            )
            request.parentId == "lib1" -> EmbyPage(
                items = listOf(
                    detail.item,
                    EmbyItem(id = "series1", type = "Series", title = "测试剧集", year = 2025)
                ),
                total = 2,
                hasMore = false
            )
            request.parentId == "series1" -> EmbyPage(
                items = listOf(EmbyItem(id = "season1", type = "Season", title = "第 1 季", seasonNumber = 1)),
                total = 1
            )
            request.parentId == "season1" || request.includeItemTypes == "Episode" -> EmbyPage(
                items = listOf(EmbyItem(id = "ep1", type = "Episode", title = "第 1 集", episodeNumber = 1)),
                total = 1
            )
            else -> EmbyPage()
        }
    }

    override suspend fun authenticate(config: EmbyConfig): EmbyAuthResult {
        authCount++
        failLogin?.let { throw it }
        val session = EmbySession(
            accessToken = "token-123",
            userId = "user1",
            userName = config.username,
            serverName = "测试 Emby",
            serverVersion = "4.8.0",
            deviceId = config.deviceId.ifBlank { "dev-1" }
        )
        return EmbyAuthResult(
            session = session,
            config = config.copy(
                accessToken = session.accessToken,
                userId = session.userId,
                serverName = session.serverName,
                serverVersion = session.serverVersion,
                deviceId = session.deviceId
            )
        )
    }

    override suspend fun fetchViews(config: EmbyConfig): List<EmbyLibraryView> {
        failViews?.let { throw it }
        return views
    }

    override suspend fun fetchItems(config: EmbyConfig, request: EmbyItemsRequest): EmbyPage {
        itemRequests += request
        failItems?.let { throw it }
        return pages(request)
    }

    override suspend fun fetchItemDetail(config: EmbyConfig, itemId: String): EmbyItemDetail {
        detailCalls += itemId
        failDetail?.let { throw it }
        val typedItem = when (itemId) {
            "series1" -> detail.item.copy(id = itemId, type = "Series", title = "测试剧集")
            "season1" -> detail.item.copy(id = itemId, type = "Season", title = "第 1 季", seriesId = "series1", seriesName = "测试剧集")
            "ep1" -> detail.item.copy(id = itemId, type = "Episode", title = "第 1 集", seriesId = "series1", seriesName = "测试剧集")
            else -> detail.item.copy(id = itemId)
        }
        return detail.copy(item = typedItem)
    }

    override suspend fun setFavorite(config: EmbyConfig, itemId: String, favorite: Boolean) {
        failFavorite?.let { throw it }
        favoriteCalls += itemId to favorite
    }

    override suspend fun refreshLibrary(config: EmbyConfig) {
        refreshCount++
        failRefresh?.let { throw it }
    }

    override suspend fun fetchScanState(config: EmbyConfig): EmbyScanState {
        scanStateCalls++
        return scanState
    }

    override suspend fun resolveStreamUrl(config: EmbyConfig, itemId: String): String {
        resolvedItems += itemId
        return streamUrl
    }
}

class FakeDeviceDiscovery(var results: List<DiscoveredDevice> = emptyList()) : DeviceDiscovery {
    var discoverCount = 0
    override suspend fun discover(timeoutMs: Long): List<DiscoveredDevice> {
        discoverCount++
        return results
    }
}

class FakeDeviceWaker(var result: Boolean = true) : DeviceWaker {
    val wokenMacs = mutableListOf<String>()
    override suspend fun wake(macAddress: String): Boolean {
        wokenMacs += macAddress
        return result
    }
}
