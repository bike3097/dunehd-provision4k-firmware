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
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.dunehd.remote.R
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.ui.theme.DuneColors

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
    onDismissPowerConfirm: () -> Unit,
    onConfirmPower: () -> Unit,
    onTinyPpiAction: (TinyPpiUiAction) -> Unit
) {
    var selectedTab by rememberSaveable { mutableStateOf(RemoteTab.REMOTE) }
    val context = LocalContext.current
    val backPressHint = stringResource(R.string.toast_back_press_again)
    var lastBackPress by remember { mutableLongStateOf(0L) }
    val scrollState = rememberScrollState()

    LaunchedEffect(selectedTab) {
        scrollState.scrollTo(0)
    }

    BackHandler {
        val now = SystemClock.elapsedRealtime()
        if (now - lastBackPress <= DOUBLE_BACK_EXIT_WINDOW_MS) {
            (context as? Activity)?.finish()
        } else {
            lastBackPress = now
            Toast.makeText(context, backPressHint, Toast.LENGTH_SHORT).show()
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    listOf(
                        DuneColors.NightDeep,
                        DuneColors.NightMid,
                        DuneColors.NightDeep
                    )
                )
            )
    ) {
        DuneGridBackground(modifier = Modifier.matchParentSize())

        Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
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
                        .widthIn(max = 460.dp)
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

                        RemoteTab.MEDIA -> Column {
                            if (state.connectionStatus == ConnectionStatus.CONNECTED) {
                                NowPlayingCard(
                                    state = state,
                                    onOpenSettings = { selectedTab = RemoteTab.SETTINGS },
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
                                onOpenPlaylist = onOpenPlaylist
                            )
                        }

                        RemoteTab.MONITOR -> PlaybackMonitorPage(state = state)

                        RemoteTab.SETTINGS -> SettingsPage(
                            state = state,
                            onOpenConnection = onOpenSettings,
                            onOpenDevices = onOpenDevices,
                            onStartDiscovery = {
                                onOpenSettings()
                                onStartDiscovery()
                            },
                            onDisconnect = onDisconnect,
                            onOpenTinyPpi = { onTinyPpiAction(TinyPpiUiAction.Open) }
                        )
                    }
                    Spacer(Modifier.height(10.dp))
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
            }
            RemoteBottomBar(
                selected = selectedTab,
                onSelect = { tab -> selectedTab = tab }
            )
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

@Composable
private fun RemoteBottomBar(
    selected: RemoteTab,
    onSelect: (RemoteTab) -> Unit
) {
    val shape = RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(DuneColors.NightMid.copy(alpha = 0.98f))
            .border(1.dp, DuneColors.Gold.copy(alpha = 0.25f), shape)
            .navigationBarsPadding()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            RemoteTab.entries.forEach { tab ->
                val isSelected = tab == selected
                val tint = if (isSelected) DuneColors.GoldLight else DuneColors.TextMuted
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (isSelected) DuneColors.Gold.copy(alpha = 0.12f) else DuneColors.NightDeep.copy(alpha = 0f))
                        .clickable(role = Role.Tab) { onSelect(tab) }
                        .padding(vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .height(2.dp)
                            .fillMaxWidth(if (isSelected) 0.35f else 0f)
                            .clip(RoundedCornerShape(2.dp))
                            .background(if (isSelected) DuneColors.Gold else DuneColors.NightDeep.copy(alpha = 0f))
                    )
                    Spacer(Modifier.height(4.dp))
                    Icon(
                        imageVector = tab.icon,
                        contentDescription = stringResource(tab.labelRes),
                        tint = tint
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = stringResource(tab.labelRes),
                        color = tint,
                        fontSize = 10.sp,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
    }
}

private const val DOUBLE_BACK_EXIT_WINDOW_MS = 2_000L
