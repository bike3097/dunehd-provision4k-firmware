package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.LibraryRequest
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlaybackHistoryEntry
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
import com.dunehd.remote.domain.repository.RemoteRepository
import kotlinx.coroutines.flow.Flow

class KodiRemoteRepository(
    private val client: KodiJsonRpcClient,
    private val webSocketClient: KodiWebSocketClient = KodiWebSocketClient(),
    private val tinyPpiClient: TinyPpiClient = TinyPpiClient()
) : RemoteRepository {
    override suspend fun getServerInfo(config: DeviceConfig): ServerInfo = client.getServerInfo(config)

    override suspend fun sendAction(config: DeviceConfig, action: RemoteAction) =
        client.sendAction(config, action)

    override suspend fun shutdown(config: DeviceConfig) = client.shutdown(config)

    override suspend fun takeScreenshot(config: DeviceConfig) = client.takeScreenshot(config)

    override suspend fun fetchPvrChannels(config: DeviceConfig): List<PvrChannel> =
        client.fetchPvrChannels(config)

    override suspend fun fetchPvrBroadcasts(config: DeviceConfig, channelId: Int): List<PvrBroadcast> =
        client.fetchPvrBroadcasts(config, channelId)

    override suspend fun fetchPvrTimers(config: DeviceConfig): List<PvrTimer> =
        client.fetchPvrTimers(config)

    override suspend fun addPvrTimer(config: DeviceConfig, broadcastId: Int) =
        client.addPvrTimer(config, broadcastId)

    override suspend fun deletePvrTimer(config: DeviceConfig, timerId: Int) =
        client.deletePvrTimer(config, timerId)

    override suspend fun fetchPlayerSnapshot(config: DeviceConfig): PlayerSnapshot =
        client.fetchPlayerSnapshot(config)

    override suspend fun fetchMonitorInfo(config: DeviceConfig): MonitorInfo =
        client.fetchMonitorInfo(config)

    override suspend fun fetchTinyPpiState(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiSnapshot =
        tinyPpiClient.fetchState(config, tinyConfig)

    override suspend fun testTinyPpi(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiHello =
        tinyPpiClient.testConnection(config, tinyConfig)

    override fun observePlayerEvents(config: DeviceConfig): Flow<Unit> =
        webSocketClient.playerEvents(config)

    override suspend fun sendText(config: DeviceConfig, text: String) =
        client.sendText(config, text)

    override suspend fun fetchPlaybackTracks(config: DeviceConfig): PlaybackTracks =
        client.fetchPlaybackTracks(config)

    override suspend fun setAudioTrack(config: DeviceConfig, playerId: Int, streamIndex: Int) =
        client.setAudioTrack(config, playerId, streamIndex)

    override suspend fun setSubtitle(config: DeviceConfig, playerId: Int, subtitleIndex: Int?) =
        client.setSubtitle(config, playerId, subtitleIndex)

    override suspend fun fetchPlaylist(config: DeviceConfig): PlaylistSelection =
        client.fetchPlaylist(config)

    override suspend fun playPlaylistItem(config: DeviceConfig, playerId: Int, index: Int) =
        client.playPlaylistItem(config, playerId, index)

    override suspend fun fetchLibraryPage(config: DeviceConfig, request: LibraryRequest): LibraryPage =
        client.fetchLibraryPage(config, request)

    override suspend fun playLibraryItem(config: DeviceConfig, item: LibraryItem) =
        client.playLibraryItem(config, item)

    override suspend fun playStream(config: DeviceConfig, url: String) =
        client.playStream(config, url)

    override suspend fun fetchPlaybackHistory(config: DeviceConfig): List<PlaybackHistoryEntry> =
        client.fetchPlaybackHistory(config)

    override suspend fun seekPlayer(config: DeviceConfig, seconds: Int) =
        client.seekPlayer(config, seconds)
}
