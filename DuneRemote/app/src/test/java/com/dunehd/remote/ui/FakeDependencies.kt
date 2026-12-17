package com.dunehd.remote.ui

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.MediaTrack
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistItem
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiHello
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore
import java.io.IOException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow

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
    val sentTexts = mutableListOf<String>()
    val audioStreamCalls = mutableListOf<Pair<Int, Int>>()
    val subtitleCalls = mutableListOf<Pair<Int, Int?>>()
    val playlistCalls = mutableListOf<Pair<Int, Int>>()
    var shutdownCount = 0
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

    override fun observePlayerEvents(config: DeviceConfig): Flow<Unit> = events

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
