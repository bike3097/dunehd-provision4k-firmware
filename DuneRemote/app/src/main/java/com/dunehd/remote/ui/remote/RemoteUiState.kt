package com.dunehd.remote.ui.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.data.model.TrackKind

data class RemoteUiState(
    val config: DeviceConfig = DeviceConfig(),
    val savedDevices: List<DeviceConfig> = emptyList(),
    val connectionStatus: ConnectionStatus = ConnectionStatus.DISCONNECTED,
    val serverInfo: ServerInfo? = null,
    val player: PlayerSnapshot = PlayerSnapshot.idle(),
    val monitorInfo: MonitorInfo = MonitorInfo(),
    val tinyPpiConfig: TinyPpiConfig = TinyPpiConfig(),
    val tinyPpiInfo: TinyPpiSnapshot? = null,
    val tinyPpiStatus: TinyPpiStatus = TinyPpiStatus.DISABLED,
    val showTinyPpiDialog: Boolean = false,
    val tinyPpiDraft: TinyPpiConfig = TinyPpiConfig(),
    val isTestingTinyPpi: Boolean = false,
    val tinyPpiDialogError: UiText? = null,
    val tinyPpiTestMessage: UiText? = null,
    val showConnectionDialog: Boolean = false,
    val draft: DeviceConfig = DeviceConfig(),
    val isTesting: Boolean = false,
    val dialogError: UiText? = null,
    val showPowerConfirm: Boolean = false,
    val showDeviceManager: Boolean = false,
    val discoveredDevices: List<DiscoveredDevice> = emptyList(),
    val isDiscovering: Boolean = false,
    val showTextDialog: Boolean = false,
    val textDraft: String = "",
    val isSendingText: Boolean = false,
    val textError: UiText? = null,
    val trackKind: TrackKind? = null,
    val playbackTracks: PlaybackTracks? = null,
    val trackLoading: Boolean = false,
    val trackError: UiText? = null,
    val showPlaylistDialog: Boolean = false,
    val playlist: PlaylistSelection? = null,
    val playlistLoading: Boolean = false,
    val playlistError: UiText? = null
)

sealed interface RemoteUiEvent {
    data class Message(val text: UiText) : RemoteUiEvent
}
