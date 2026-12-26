package com.dunehd.remote

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.ui.remote.LocalInputPreferences
import com.dunehd.remote.ui.remote.RemoteScreen
import com.dunehd.remote.ui.remote.RemoteUiEvent
import com.dunehd.remote.ui.remote.RemoteViewModel
import com.dunehd.remote.ui.remote.RemoteViewModelFactory
import com.dunehd.remote.data.model.TrackKind
import com.dunehd.remote.ui.theme.DuneRemoteTheme

class MainActivity : ComponentActivity() {

    private val viewModel: RemoteViewModel by viewModels {
        val container = (application as DuneRemoteApp).container
        RemoteViewModelFactory(
            container.remoteRepository,
            container.settingsStore,
            container.deviceDiscovery,
            container.deviceWaker,
            container.embyRepository
        )
    }

    private val lifecycleObserver = object : DefaultLifecycleObserver {
        override fun onStart(owner: LifecycleOwner) {
            DuneLog.d("UI", "Lifecycle onStart")
            viewModel.onAppForeground()
        }

        override fun onStop(owner: LifecycleOwner) {
            DuneLog.d("UI", "Lifecycle onStop")
            viewModel.onAppBackground()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        DuneLog.i("UI", "MainActivity created")
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        )
        lifecycle.addObserver(lifecycleObserver)
        setContent {
            val state by viewModel.uiState.collectAsStateWithLifecycle()
            DuneRemoteTheme(themeMode = state.themeMode, themeStyle = state.themeStyle) {
                val context = LocalContext.current
                val localNetworkPermissionLauncher = rememberLauncherForActivityResult(
                    contract = ActivityResultContracts.RequestPermission()
                ) { granted ->
                    DuneLog.i("UI", "ACCESS_LOCAL_NETWORK granted=$granted")
                    if (!granted) {
                        Toast.makeText(
                            context,
                            R.string.toast_local_network_denied,
                            Toast.LENGTH_LONG
                        ).show()
                    }
                }

                // Android 17 (API 37) 起访问局域网必须持有 ACCESS_LOCAL_NETWORK 运行时权限，
                // 否则 Kodi HTTP/WebSocket、TinyPPI、Emby 与 SSDP/mDNS 都会被系统拦截。
                LaunchedEffect(Unit) {
                    if (Build.VERSION.SDK_INT >= LOCAL_NETWORK_PERMISSION_SDK &&
                        ContextCompat.checkSelfPermission(
                            context,
                            Manifest.permission.ACCESS_LOCAL_NETWORK
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        DuneLog.i("UI", "Requesting ACCESS_LOCAL_NETWORK")
                        localNetworkPermissionLauncher.launch(Manifest.permission.ACCESS_LOCAL_NETWORK)
                    }
                }

                LaunchedEffect(viewModel) {
                    viewModel.events.collect { event ->
                        when (event) {
                            is RemoteUiEvent.Message -> Toast.makeText(
                                context,
                                event.text.resolve(context),
                                Toast.LENGTH_SHORT
                            ).show()
                        }
                    }
                }

                CompositionLocalProvider(LocalInputPreferences provides state.inputPreferences) {
                RemoteScreen(
                    state = state,
                    onOpenSettings = viewModel::openConnectionDialog,
                    onDismissSettings = viewModel::dismissConnectionDialog,
                    onUpdateDraft = viewModel::updateDraft,
                    onTestConnection = viewModel::testConnection,
                    onSaveAndConnect = viewModel::saveAndConnect,
                    onDisconnect = viewModel::disconnect,
                    onStartDiscovery = viewModel::startDiscovery,
                    onSelectDiscovered = viewModel::selectDiscoveredDevice,
                    onOpenDevices = viewModel::openDeviceManager,
                    onSelectDevice = viewModel::selectDevice,
                    onDeleteDevice = viewModel::deleteDevice,
                    onWakeDevice = viewModel::wakeDevice,
                    onDismissDeviceManager = viewModel::dismissDeviceManager,
                    onWakeActive = viewModel::wakeActiveDevice,
                    onAddDevice = viewModel::openNewDeviceDialog,
                    onOpenText = viewModel::openTextDialog,
                    onDismissText = viewModel::dismissTextDialog,
                    onUpdateText = viewModel::updateTextDraft,
                    onSendText = viewModel::sendText,
                    onOpenSubtitles = { viewModel.openTracks(TrackKind.SUBTITLE) },
                    onOpenAudio = { viewModel.openTracks(TrackKind.AUDIO) },
                    onDismissTracks = viewModel::dismissTracks,
                    onSelectAudioTrack = viewModel::selectAudioTrack,
                    onSelectSubtitleTrack = viewModel::selectSubtitleTrack,
                    onOpenPlaylist = viewModel::openPlaylist,
                    onDismissPlaylist = viewModel::dismissPlaylist,
                    onSelectPlaylistItem = viewModel::playPlaylistItem,
                    onAction = viewModel::sendAction,
                    onRequestPower = viewModel::requestPowerOff,
                    onScreenshot = viewModel::takeScreenshot,
                    onDismissPowerConfirm = viewModel::dismissPowerConfirm,
                    onConfirmPower = viewModel::confirmPowerOff,
                    onTinyPpiAction = viewModel::onTinyPpiAction,
                    onLibraryAction = viewModel::onLibraryAction,
                    onEmbyAction = viewModel::onEmbyAction,
                    onHistoryAction = viewModel::onHistoryAction,
                    onPvrAction = viewModel::onPvrAction,
                    onThemeModeChange = viewModel::setThemeMode,
                    onThemeStyleChange = viewModel::setThemeStyle,
                    onInputPreferencesChange = viewModel::setInputPreferences,
                    onSecurityPreferencesChange = viewModel::setSecurityPreferences,
                    onMonitorVisibleChanged = viewModel::setMonitorPageVisible
                )
                }
            }
        }
    }

    override fun onDestroy() {
        lifecycle.removeObserver(lifecycleObserver)
        super.onDestroy()
    }

    private companion object {
        /** Android 17 = API 37；该版本起 targetSdk 37 应用访问局域网需运行时授权。 */
        const val LOCAL_NETWORK_PERMISSION_SDK = 37
    }
}
