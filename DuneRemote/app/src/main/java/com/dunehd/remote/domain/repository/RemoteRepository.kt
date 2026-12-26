package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.PvrBroadcast
import com.dunehd.remote.data.model.PvrChannel
import com.dunehd.remote.data.model.PvrTimer
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiHello
import com.dunehd.remote.data.model.TinyPpiSnapshot
import kotlinx.coroutines.flow.Flow

/** 向 Kodi 发送流地址播放指令；由原生 Emby 详情页复用。 */
interface StreamPlayback {
    suspend fun playStream(config: DeviceConfig, url: String)
}

@Suppress("TooManyFunctions")
interface RemoteRepository : LibraryRepository, StreamPlayback {
    suspend fun getServerInfo(config: DeviceConfig): ServerInfo
    suspend fun sendAction(config: DeviceConfig, action: RemoteAction)
    suspend fun shutdown(config: DeviceConfig)
    suspend fun takeScreenshot(config: DeviceConfig)
    suspend fun fetchPvrChannels(config: DeviceConfig): List<PvrChannel>
    suspend fun fetchPvrBroadcasts(config: DeviceConfig, channelId: Int): List<PvrBroadcast>
    suspend fun fetchPvrTimers(config: DeviceConfig): List<PvrTimer>
    suspend fun addPvrTimer(config: DeviceConfig, broadcastId: Int)
    suspend fun deletePvrTimer(config: DeviceConfig, timerId: Int)
    suspend fun fetchPlayerSnapshot(config: DeviceConfig): PlayerSnapshot
    suspend fun fetchMonitorInfo(config: DeviceConfig): MonitorInfo
    suspend fun fetchTinyPpiState(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiSnapshot
    suspend fun testTinyPpi(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiHello
    fun observePlayerEvents(config: DeviceConfig): Flow<Unit>
    suspend fun sendText(config: DeviceConfig, text: String)
    suspend fun fetchPlaybackTracks(config: DeviceConfig): PlaybackTracks
    suspend fun setAudioTrack(config: DeviceConfig, playerId: Int, streamIndex: Int)
    suspend fun setSubtitle(config: DeviceConfig, playerId: Int, subtitleIndex: Int?)
    suspend fun fetchPlaylist(config: DeviceConfig): PlaylistSelection
    suspend fun playPlaylistItem(config: DeviceConfig, playerId: Int, index: Int)
    /** 当前播放器跳转到指定秒数；历史播放对直链流恢复上次进度时使用。 */
    suspend fun seekPlayer(config: DeviceConfig, seconds: Int)
}
