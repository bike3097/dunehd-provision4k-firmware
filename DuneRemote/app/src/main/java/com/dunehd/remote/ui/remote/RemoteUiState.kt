package com.dunehd.remote.ui.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyFolder
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.LibraryFolder
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryFilter
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.PvrBroadcast
import com.dunehd.remote.data.model.PvrChannel
import com.dunehd.remote.data.model.PvrTimer
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ServerInfo
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.data.model.TrackKind

data class LibraryUiState(
    val path: List<LibraryFolder> = emptyList(),
    val items: List<LibraryItem> = emptyList(),
    val total: Int = 0,
    val hasMore: Boolean = false,
    val loading: Boolean = false,
    val loadingMore: Boolean = false,
    val error: UiText? = null,
    val searchQuery: String = "",
    val searchActive: Boolean = false,
    val searchItems: List<LibraryItem> = emptyList(),
    val searchTotal: Int = 0,
    val searchHasMore: Boolean = false,
    val searchLoading: Boolean = false,
    val searchLoadingMore: Boolean = false,
    val searchError: UiText? = null
) {
    val hasHistory: Boolean
        get() = searchActive || searchQuery.isNotBlank() || path.isNotEmpty()
}

data class HistoryUiState(
    val entries: List<PlaybackHistoryEntry> = emptyList(),
    val filter: PlaybackHistoryFilter = PlaybackHistoryFilter.ALL,
    val syncing: Boolean = false,
    val error: UiText? = null,
    val playingKey: String? = null
) {
    val filteredEntries: List<PlaybackHistoryEntry>
        get() = entries.filter { it.matchesFilter(filter) }

    val hasActiveFilter: Boolean
        get() = filter != PlaybackHistoryFilter.ALL
}

data class EmbyUiState(
    val config: EmbyConfig = EmbyConfig(),
    val showLoginDialog: Boolean = false,
    val draft: EmbyConfig = EmbyConfig(),
    val loggingIn: Boolean = false,
    val dialogError: UiText? = null,
    val libraries: List<EmbyLibraryView> = emptyList(),
    val librariesLoaded: Boolean = false,
    val librariesLoading: Boolean = false,
    val librariesError: UiText? = null,
    val scanRunning: Boolean = false,
    val scanProgress: Int? = null,
    val scanMessage: UiText? = null,
    val path: List<EmbyFolder> = emptyList(),
    val items: List<EmbyItem> = emptyList(),
    val total: Int = 0,
    val hasMore: Boolean = false,
    val loading: Boolean = false,
    val loadingMore: Boolean = false,
    val error: UiText? = null,
    val searchQuery: String = "",
    val searchActive: Boolean = false,
    val searchItems: List<EmbyItem> = emptyList(),
    val searchTotal: Int = 0,
    val searchHasMore: Boolean = false,
    val searchLoading: Boolean = false,
    val searchLoadingMore: Boolean = false,
    val searchError: UiText? = null,
    val detailItemId: String = "",
    val detail: EmbyItemDetail? = null,
    val detailLoading: Boolean = false,
    val detailError: UiText? = null,
    val detailFavoriteUpdating: Boolean = false,
    val detailPlaying: Boolean = false
) {
    val connected: Boolean
        get() = config.isLoggedIn

    val hasHistory: Boolean
        get() = detail != null || detailLoading || searchActive || searchQuery.isNotBlank() || path.isNotEmpty()
}

data class PvrUiState(
    val visible: Boolean = false,
    val loading: Boolean = false,
    val busy: Boolean = false,
    val channels: List<PvrChannel> = emptyList(),
    val selectedChannelId: Int? = null,
    val broadcasts: List<PvrBroadcast> = emptyList(),
    val timers: List<PvrTimer> = emptyList(),
    val error: UiText? = null
)

data class RemoteUiState(
    val config: DeviceConfig = DeviceConfig(),
    val themeMode: ThemeMode = ThemeMode.AUTO,
    val themeStyle: ThemeStyle = ThemeStyle.CLASSIC_GOLD,
    val inputPreferences: InputPreferences = InputPreferences(),
    val securityPreferences: SecurityPreferences = SecurityPreferences(),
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
    val playlistError: UiText? = null,
    val library: LibraryUiState = LibraryUiState(),
    val emby: EmbyUiState = EmbyUiState(),
    val history: HistoryUiState = HistoryUiState(),
    val pvr: PvrUiState = PvrUiState()
)

sealed interface RemoteUiEvent {
    data class Message(val text: UiText) : RemoteUiEvent
}
