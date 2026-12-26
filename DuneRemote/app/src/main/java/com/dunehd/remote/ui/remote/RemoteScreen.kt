package com.dunehd.remote.ui.remote

import android.app.Activity
import android.os.SystemClock
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.PvrUiAction
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.ui.theme.DuneColors
import com.dunehd.remote.ui.theme.LocalDuneColors

private enum class MediaSection(val labelRes: Int) {
    PLAYBACK(R.string.media_section_playback),
    LIBRARY(R.string.media_section_library),
    EMBY(R.string.media_section_emby),
    HISTORY(R.string.media_section_history)
}

private enum class RemoteTab(val labelRes: Int, val icon: ImageVector) {
    REMOTE(R.string.tab_remote, Icons.Default.Home),
    MEDIA(R.string.tab_media, Icons.Default.PlayArrow),
    MONITOR(R.string.tab_monitor, Icons.Default.Info),
    SETTINGS(R.string.tab_settings, Icons.Default.Settings)
}

@Composable
@Suppress("LongParameterList")
fun RemoteScreen(
    state: RemoteUiState,
    onOpenSettings: () -> Unit,
    onDismissSettings: () -> Unit,
    onUpdateDraft: (DeviceConfig) -> Unit,
    onTestConnection: () -> Unit,
    onSaveAndConnect: () -> Unit,
    onDisconnect: () -> Unit,
    onStartDiscovery: () -> Unit,
    onSelectDiscovered: (DiscoveredDevice) -> Unit,
    onOpenDevices: () -> Unit,
    onSelectDevice: (String) -> Unit,
    onDeleteDevice: (String) -> Unit,
    onWakeDevice: (String) -> Unit,
    onDismissDeviceManager: () -> Unit,
    onWakeActive: () -> Unit,
    onAddDevice: () -> Unit,
    onOpenText: () -> Unit,
    onDismissText: () -> Unit,
    onUpdateText: (String) -> Unit,
    onSendText: () -> Unit,
    onOpenSubtitles: () -> Unit,
    onOpenAudio: () -> Unit,
    onDismissTracks: () -> Unit,
    onSelectAudioTrack: (Int) -> Unit,
    onSelectSubtitleTrack: (Int?) -> Unit,
    onOpenPlaylist: () -> Unit,
    onDismissPlaylist: () -> Unit,
    onSelectPlaylistItem: (Int) -> Unit,
    onAction: (RemoteAction) -> Unit,
    onRequestPower: () -> Unit,
    onScreenshot: () -> Unit,
    onDismissPowerConfirm: () -> Unit,
    onConfirmPower: () -> Unit,
    onTinyPpiAction: (TinyPpiUiAction) -> Unit,
    onLibraryAction: (LibraryUiAction) -> Unit,
    onEmbyAction: (EmbyUiAction) -> Unit,
    onHistoryAction: (HistoryUiAction) -> Unit,
    onPvrAction: (PvrUiAction) -> Unit,
    onThemeModeChange: (ThemeMode) -> Unit,
    onThemeStyleChange: (ThemeStyle) -> Unit,
    onInputPreferencesChange: (InputPreferences) -> Unit,
    onSecurityPreferencesChange: (SecurityPreferences) -> Unit,
    onMonitorVisibleChanged: (Boolean) -> Unit
) {
    var selectedTab by rememberSaveable { mutableStateOf(RemoteTab.REMOTE) }
    var mediaSection by rememberSaveable { mutableStateOf(MediaSection.PLAYBACK) }
    val context = LocalContext.current
    val backPressHint = stringResource(R.string.toast_back_press_again)
    var lastBackPress by remember { mutableLongStateOf(0L) }
    val scrollState = rememberScrollState()

    LaunchedEffect(selectedTab) {
        scrollState.scrollTo(0)
        onMonitorVisibleChanged(selectedTab == RemoteTab.MONITOR)
    }
    DisposableEffect(Unit) {
        onDispose { onMonitorVisibleChanged(false) }
    }

    BackHandler {
        if (selectedTab == RemoteTab.MEDIA && mediaSection == MediaSection.HISTORY && state.history.hasActiveFilter) {
            onHistoryAction(HistoryUiAction.Back)
        } else if (selectedTab == RemoteTab.MEDIA && mediaSection == MediaSection.LIBRARY && state.library.hasHistory) {
            onLibraryAction(LibraryUiAction.Back)
        } else if (selectedTab == RemoteTab.MEDIA && mediaSection == MediaSection.EMBY && state.emby.hasHistory) {
            onEmbyAction(EmbyUiAction.Back)
        } else {
            val now = SystemClock.elapsedRealtime()
            if (now - lastBackPress <= DOUBLE_BACK_EXIT_WINDOW_MS) {
                (context as? Activity)?.finish()
            } else {
                lastBackPress = now
                Toast.makeText(context, backPressHint, Toast.LENGTH_SHORT).show()
            }
        }
    }

    val colors = LocalDuneColors.current
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val wide = isDualPaneLayout(maxWidth.value, maxHeight.value)
        val compact = wide || maxHeight.value < 480f
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(
                            colors.backdropTop,
                            colors.backdropMid,
                            colors.backdropBottom
                        )
                    )
                )
        ) {
            DuneGridBackground(modifier = Modifier.matchParentSize())

            Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
                if (wide) {
                    val leftScroll = rememberScrollState()
                    val rightScroll = rememberScrollState()
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(horizontal = 18.dp)
                            .padding(top = 4.dp, bottom = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(16.dp)
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(0.85f)
                                .fillMaxHeight()
                                .verticalScroll(leftScroll),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .widthIn(max = 520.dp)
                            ) {
                                CompactPageHeader(
                                    title = stringResource(R.string.tab_remote),
                                    state = state,
                                    onOpenSettings = { selectedTab = RemoteTab.SETTINGS }
                                )
                                Spacer(Modifier.height(10.dp))
                                RemoteConsole(
                                    connected = state.connectionStatus == ConnectionStatus.CONNECTED,
                                    onAction = onAction,
                                    onPower = onRequestPower
                                )
                            }
                        }
                        Column(
                            modifier = Modifier
                                .weight(1.15f)
                                .fillMaxHeight()
                                .verticalScroll(rightScroll)
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .widthIn(max = 680.dp)
                            ) {
                                if (selectedTab != RemoteTab.REMOTE) {
                                    val pageTitleRes = when (selectedTab) {
                                        RemoteTab.MEDIA -> R.string.tab_media
                                        RemoteTab.MONITOR -> R.string.page_monitor_title
                                        RemoteTab.SETTINGS -> R.string.tab_settings
                                        RemoteTab.REMOTE -> R.string.tab_remote
                                    }
                                    CompactPageHeader(
                                        title = stringResource(pageTitleRes),
                                        state = state,
                                        onOpenSettings = { selectedTab = RemoteTab.SETTINGS }
                                    )
                                    Spacer(Modifier.height(12.dp))
                                }
                                val showTopNowPlaying = selectedTab != RemoteTab.MEDIA ||
                                    mediaSection != MediaSection.PLAYBACK
                                if (showTopNowPlaying) {
                                    NowPlayingCard(
                                        state = state,
                                        onOpenSettings = { selectedTab = RemoteTab.SETTINGS },
                                        onWake = onWakeActive,
                                        showConnectAction = false
                                    )
                                    Spacer(Modifier.height(12.dp))
                                }
                                if (selectedTab == RemoteTab.REMOTE) {
                                    WideDeviceListCard(
                                        state = state,
                                        onOpenDevices = onOpenDevices
                                    )
                                } else {
                                    when (selectedTab) {
                                        RemoteTab.MEDIA -> MediaTabBody(
                                            state = state,
                                            mediaSection = mediaSection,
                                            onMediaSectionChange = { mediaSection = it },
                                            onOpenSettings = { selectedTab = RemoteTab.SETTINGS },
                                            onWakeActive = onWakeActive,
                                            onOpenText = onOpenText,
                                            onOpenSubtitles = onOpenSubtitles,
                                            onOpenAudio = onOpenAudio,
                                            onOpenPlaylist = onOpenPlaylist,
                                            onOpenEpisodeLibrary = {
                                                mediaSection = MediaSection.LIBRARY
                                                onLibraryAction(
                                                    LibraryUiAction.OpenCurrentEpisodes(
                                                        state.player.tvShowId,
                                                        state.player.seasonNumber
                                                    )
                                                )
                                            },
                                            onLibraryAction = onLibraryAction,
                                            onEmbyAction = onEmbyAction,
                                            onHistoryAction = onHistoryAction
                                        )

                                        RemoteTab.MONITOR -> PlaybackMonitorPage(
                                            state = state,
                                            onScreenshot = onScreenshot
                                        )

                                        RemoteTab.SETTINGS -> SettingsPage(
                                            state = state,
                                            onOpenConnection = onOpenSettings,
                                            onOpenDevices = onOpenDevices,
                                            onStartDiscovery = {
                                                onOpenSettings()
                                                onStartDiscovery()
                                            },
                                            onDisconnect = onDisconnect,
                                            onOpenTinyPpi = { onTinyPpiAction(TinyPpiUiAction.Open) },
                                            onEmbyAction = onEmbyAction,
                                            onPvrAction = onPvrAction,
                                            onThemeModeChange = onThemeModeChange,
                                            onThemeStyleChange = onThemeStyleChange,
                                            onInputPreferencesChange = onInputPreferencesChange,
                                            onSecurityPreferencesChange = onSecurityPreferencesChange
                                        )

                                        RemoteTab.REMOTE -> Unit
                                    }
                                }
                                Spacer(Modifier.height(10.dp))
                                RemoteFooterText(state = state)
                            }
                        }
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .verticalScroll(scrollState)
                            .padding(horizontal = 18.dp)
                            .padding(top = 4.dp, bottom = 12.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .widthIn(max = 560.dp)
                        ) {
                            if (selectedTab == RemoteTab.REMOTE) {
                                RemoteHeader(
                                    state = state,
                                    onOpenSettings = { selectedTab = RemoteTab.SETTINGS }
                                )
                            } else {
                                val pageTitleRes = when (selectedTab) {
                                    RemoteTab.MEDIA -> R.string.tab_media
                                    RemoteTab.MONITOR -> R.string.page_monitor_title
                                    RemoteTab.SETTINGS -> R.string.tab_settings
                                    RemoteTab.REMOTE -> R.string.tab_remote
                                }
                                CompactPageHeader(
                                    title = stringResource(pageTitleRes),
                                    state = state,
                                    onOpenSettings = { selectedTab = RemoteTab.SETTINGS }
                                )
                            }
                            Spacer(Modifier.height(12.dp))
                            when (selectedTab) {
                                RemoteTab.REMOTE -> RemoteConsole(
                                    connected = state.connectionStatus == ConnectionStatus.CONNECTED,
                                    onAction = onAction,
                                    onPower = onRequestPower
                                )

                                RemoteTab.MEDIA -> MediaTabBody(
                                    state = state,
                                    mediaSection = mediaSection,
                                    onMediaSectionChange = { mediaSection = it },
                                    onOpenSettings = { selectedTab = RemoteTab.SETTINGS },
                                    onWakeActive = onWakeActive,
                                    onOpenText = onOpenText,
                                    onOpenSubtitles = onOpenSubtitles,
                                    onOpenAudio = onOpenAudio,
                                    onOpenPlaylist = onOpenPlaylist,
                                    onOpenEpisodeLibrary = {
                                        mediaSection = MediaSection.LIBRARY
                                        onLibraryAction(
                                            LibraryUiAction.OpenCurrentEpisodes(
                                                state.player.tvShowId,
                                                state.player.seasonNumber
                                            )
                                        )
                                    },
                                    onLibraryAction = onLibraryAction,
                                    onEmbyAction = onEmbyAction,
                                    onHistoryAction = onHistoryAction
                                )

                                RemoteTab.MONITOR -> PlaybackMonitorPage(
                                    state = state,
                                    onScreenshot = onScreenshot
                                )

                                RemoteTab.SETTINGS -> SettingsPage(
                                    state = state,
                                    onOpenConnection = onOpenSettings,
                                    onOpenDevices = onOpenDevices,
                                    onStartDiscovery = {
                                        onOpenSettings()
                                        onStartDiscovery()
                                    },
                                    onDisconnect = onDisconnect,
                                    onOpenTinyPpi = { onTinyPpiAction(TinyPpiUiAction.Open) },
                                    onEmbyAction = onEmbyAction,
                                    onPvrAction = onPvrAction,
                                    onThemeModeChange = onThemeModeChange,
                                    onThemeStyleChange = onThemeStyleChange,
                                    onInputPreferencesChange = onInputPreferencesChange,
                                    onSecurityPreferencesChange = onSecurityPreferencesChange
                                )
                            }
                            Spacer(Modifier.height(10.dp))
                            RemoteFooterText(state = state)
                        }
                    }
                }
                RemoteBottomBar(
                    selected = selectedTab,
                    onSelect = { tab -> selectedTab = tab },
                    compact = compact
                )
            }
        }

        if (state.showConnectionDialog) {
            ConnectionDialog(
                state = state,
                onDismiss = onDismissSettings,
                onUpdateDraft = onUpdateDraft,
                onTest = onTestConnection,
                onSaveAndConnect = onSaveAndConnect,
                onDisconnect = onDisconnect,
                onStartDiscovery = onStartDiscovery,
                onSelectDiscovered = onSelectDiscovered
            )
        }

        if (state.showDeviceManager) {
            DeviceManagerDialog(
                devices = state.savedDevices,
                activeId = state.config.id,
                connected = state.connectionStatus == ConnectionStatus.CONNECTED,
                onSelect = onSelectDevice,
                onDelete = onDeleteDevice,
                onWake = onWakeDevice,
                onAdd = onAddDevice,
                onDismiss = onDismissDeviceManager
            )
        }

        if (state.showTinyPpiDialog) {
            TinyPpiConfigDialog(state = state, onAction = onTinyPpiAction)
        }

        if (state.emby.showLoginDialog) {
            EmbyLoginDialog(state = state.emby, onAction = onEmbyAction)
        }

        PvrGuideDialog(state = state.pvr, onAction = onPvrAction)

        if (state.showTextDialog) {
            TextInputDialog(
                text = state.textDraft,
                error = state.textError,
                isSending = state.isSendingText,
                onTextChange = onUpdateText,
                onSend = onSendText,
                onDismiss = onDismissText
            )
        }

        state.trackKind?.let { kind ->
            TrackDialog(
                kind = kind,
                tracks = state.playbackTracks,
                loading = state.trackLoading,
                error = state.trackError,
                onSelectAudio = onSelectAudioTrack,
                onSelectSubtitle = onSelectSubtitleTrack,
                onDismiss = onDismissTracks
            )
        }

        if (state.showPlaylistDialog) {
            PlaylistDialog(
                playlist = state.playlist,
                loading = state.playlistLoading,
                error = state.playlistError,
                onSelect = onSelectPlaylistItem,
                onDismiss = onDismissPlaylist
            )
        }

        if (state.showPowerConfirm) {
            PowerConfirmDialog(
                onDismiss = onDismissPowerConfirm,
                onConfirm = onConfirmPower
            )
        }
    }
}

/** 平板/横屏双栏判定：宽度 >= 600dp 且横向更宽时启用左侧紧凑遥控栏 + 右侧内容双栏。 */
fun isDualPaneLayout(widthDp: Float, heightDp: Float): Boolean =
    widthDp >= 600f && widthDp > heightDp

@Composable
private fun MediaTabBody(
    state: RemoteUiState,
    mediaSection: MediaSection,
    onMediaSectionChange: (MediaSection) -> Unit,
    onOpenSettings: () -> Unit,
    onWakeActive: () -> Unit,
    onOpenText: () -> Unit,
    onOpenSubtitles: () -> Unit,
    onOpenAudio: () -> Unit,
    onOpenPlaylist: () -> Unit,
    onOpenEpisodeLibrary: () -> Unit,
    onLibraryAction: (LibraryUiAction) -> Unit,
    onEmbyAction: (EmbyUiAction) -> Unit,
    onHistoryAction: (HistoryUiAction) -> Unit
) {
    Column {
        MediaSectionTabs(
            selected = mediaSection,
            onSelect = onMediaSectionChange
        )
        Spacer(Modifier.height(12.dp))
        when (mediaSection) {
            MediaSection.PLAYBACK -> {
                if (state.connectionStatus == ConnectionStatus.CONNECTED) {
                    NowPlayingCard(
                        state = state,
                        onOpenSettings = onOpenSettings,
                        onWake = onWakeActive,
                        showConnectAction = false
                    )
                    Spacer(Modifier.height(14.dp))
                }
                MediaToolsPanel(
                    connected = state.connectionStatus == ConnectionStatus.CONNECTED,
                    onOpenText = onOpenText,
                    onOpenSubtitles = onOpenSubtitles,
                    onOpenAudio = onOpenAudio,
                    onOpenPlaylist = onOpenPlaylist,
                    onOpenEpisodeLibrary = onOpenEpisodeLibrary
                )
            }
            MediaSection.LIBRARY -> LibraryBrowser(
                state = state,
                onEnsureLoaded = { onLibraryAction(LibraryUiAction.EnsureLoaded) },
                onOpenCategory = { onLibraryAction(LibraryUiAction.OpenCategory(it)) },
                onOpenItem = { onLibraryAction(LibraryUiAction.OpenItem(it)) },
                onBack = { onLibraryAction(LibraryUiAction.Back) },
                onRefresh = { onLibraryAction(LibraryUiAction.Refresh) },
                onLoadMore = { onLibraryAction(LibraryUiAction.LoadMore) },
                onUpdateSearch = { onLibraryAction(LibraryUiAction.UpdateSearch(it)) },
                onSubmitSearch = { onLibraryAction(LibraryUiAction.SubmitSearch) },
                onLoadMoreSearch = { onLibraryAction(LibraryUiAction.LoadMoreSearch) },
                onOpenSettings = onOpenSettings
            )
            MediaSection.EMBY -> EmbyPage(
                state = state,
                onAction = onEmbyAction
            )
            MediaSection.HISTORY -> HistoryPage(
                state = state,
                onAction = onHistoryAction,
                onOpenSettings = onOpenSettings
            )
        }
    }
}

@Composable
private fun WideDeviceListCard(
    state: RemoteUiState,
    onOpenDevices: () -> Unit
) {
    MonitorCard {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = stringResource(R.string.settings_devices_title),
                color = DuneColors.GoldLight,
                fontWeight = FontWeight.SemiBold,
                fontSize = 14.sp,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = stringResource(R.string.settings_devices_manage),
                color = DuneColors.Gold,
                fontSize = 12.sp,
                modifier = Modifier.clickable(role = Role.Button, onClick = onOpenDevices)
            )
        }
        Spacer(Modifier.height(8.dp))
        if (state.savedDevices.isEmpty()) {
            Text(
                text = stringResource(R.string.settings_devices_empty),
                color = DuneColors.TextSecondary,
                fontSize = 12.sp
            )
        } else {
            state.savedDevices.forEach { device ->
                val active = device.id == state.config.id
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = device.displayName,
                        color = if (active) DuneColors.GoldLight else DuneColors.TextPrimary,
                        fontSize = 13.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        text = device.displayAddress,
                        color = DuneColors.TextSecondary,
                        fontSize = 11.sp
                    )
                }
            }
        }
    }
}

@Composable
private fun RemoteFooterText(state: RemoteUiState) {
    val footer = if (
        state.connectionStatus == ConnectionStatus.CONNECTED &&
        state.serverInfo != null
    ) {
        val info = state.serverInfo
        val serverLabel = listOf(info.name, info.version)
            .filter(String::isNotBlank)
            .joinToString(" ")
        stringResource(R.string.remote_footer_connected, serverLabel, state.config.displayAddress)
    } else {
        stringResource(R.string.remote_footer_lan_hint)
    }
    Text(
        text = footer,
        color = DuneColors.TextMuted,
        fontSize = 10.sp,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth()
    )
}

@Composable
private fun MediaSectionTabs(
    selected: MediaSection,
    onSelect: (MediaSection) -> Unit
) {
    val shape = RoundedCornerShape(14.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.Panel.copy(alpha = 0.86f))
            .border(0.8.dp, DuneColors.Gold.copy(alpha = 0.28f), shape)
            .padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        MediaSection.entries.forEach { section ->
            val active = section == selected
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (active) DuneColors.Gold.copy(alpha = 0.18f) else Color.Transparent)
                    .clickable(role = Role.Tab) { onSelect(section) }
                    .padding(vertical = 9.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = stringResource(section.labelRes),
                    color = if (active) DuneColors.GoldLight else DuneColors.TextSecondary,
                    fontSize = 11.sp,
                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
private fun RemoteBottomBar(
    selected: RemoteTab,
    onSelect: (RemoteTab) -> Unit,
    compact: Boolean = false
) {
    val shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)
    val colors = LocalDuneColors.current
    val barVerticalPadding = if (compact) 2.dp else 6.dp
    val itemVerticalPadding = if (compact) 4.dp else 8.dp
    val indicatorSpacing = if (compact) 2.dp else 4.dp
    val iconSize = if (compact) 18.dp else 24.dp
    val labelFontSize = if (compact) 9.sp else 10.sp
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.navBackground.copy(alpha = 0.98f))
            .border(1.dp, colors.gold.copy(alpha = 0.28f), shape)
            .navigationBarsPadding()
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(
                    Brush.horizontalGradient(
                        listOf(
                            Color.Transparent,
                            colors.gold.copy(alpha = 0.55f),
                            Color.Transparent
                        )
                    )
                )
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = if (compact) 4.dp else 8.dp, vertical = barVerticalPadding),
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            RemoteTab.entries.forEach { tab ->
                val isSelected = tab == selected
                val tint = if (isSelected) colors.goldLight else colors.textMuted
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (isSelected) colors.gold.copy(alpha = 0.14f) else Color.Transparent)
                        .clickable(role = Role.Tab) { onSelect(tab) }
                        .padding(vertical = itemVerticalPadding),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .height(2.dp)
                            .fillMaxWidth(if (isSelected) 0.35f else 0f)
                            .clip(RoundedCornerShape(2.dp))
                            .background(if (isSelected) colors.gold else Color.Transparent)
                    )
                    Spacer(Modifier.height(indicatorSpacing))
                    Icon(
                        imageVector = tab.icon,
                        contentDescription = stringResource(tab.labelRes),
                        tint = tint,
                        modifier = Modifier.size(iconSize)
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = stringResource(tab.labelRes),
                        color = tint,
                        fontSize = labelFontSize,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
    }
}

private const val DOUBLE_BACK_EXIT_WINDOW_MS = 2_000L
