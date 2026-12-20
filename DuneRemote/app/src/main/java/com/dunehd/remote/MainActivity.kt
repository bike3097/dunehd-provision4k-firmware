package com.dunehd.remote

import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.dunehd.remote.core.DuneLog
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
            DuneRemoteTheme(themeMode = state.themeMode) {
                val context = LocalContext.current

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
                    onDismissPowerConfirm = viewModel::dismissPowerConfirm,
                    onConfirmPower = viewModel::confirmPowerOff,
                    onTinyPpiAction = viewModel::onTinyPpiAction,
                    onLibraryAction = viewModel::onLibraryAction,
                    onEmbyAction = viewModel::onEmbyAction,
                    onThemeModeChange = viewModel::setThemeMode,
                    onMonitorVisibleChanged = viewModel::setMonitorPageVisible
                )
            }
        }
    }

    override fun onDestroy() {
        lifecycle.removeObserver(lifecycleObserver)
        super.onDestroy()
    }
}
