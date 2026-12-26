package com.dunehd.remote.ui.remote

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.core.singleLineSummary
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PvrUiAction
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.data.model.TrackKind
import com.dunehd.remote.domain.repository.DeviceDiscovery
import com.dunehd.remote.domain.repository.DeviceWaker
import com.dunehd.remote.domain.repository.EmbyRepository
import com.dunehd.remote.domain.repository.RemoteRepository
import com.dunehd.remote.domain.repository.SettingsStore
import com.dunehd.remote.data.remote.EmbyApiClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

@Suppress("TooGenericExceptionCaught", "LargeClass", "TooManyFunctions") // UI 边界统一兜底异常；RemoteViewModel 是单一状态入口
class RemoteViewModel(
    private val repository: RemoteRepository,
    private val settingsStore: SettingsStore,
    private val discovery: DeviceDiscovery,
    private val waker: DeviceWaker,
    private val embyRepository: EmbyRepository = EmbyApiClient()
) : ViewModel() {

    private val _uiState = MutableStateFlow(RemoteUiState())
    val uiState: StateFlow<RemoteUiState> = _uiState.asStateFlow()

    private val _events = MutableSharedFlow<RemoteUiEvent>(extraBufferCapacity = 4)
    val events: SharedFlow<RemoteUiEvent> = _events.asSharedFlow()

    private val actionMutex = Mutex()
    private val refreshMutex = Mutex()
    private var connectJob: Job? = null
    private var pollJob: Job? = null
    private var realtimeJob: Job? = null
    private var reconnectJob: Job? = null
    private var foreground = false
    private var configLoaded = false
    private var autoConnectAttempted = false
    private var failureCount = 0
    private var shouldAutoReconnect = false
    private var realtimeFailureLogged = false
    private var realtimeRetryDelayMs = WS_RETRY_DELAY_MS
    private var realtimeNextAttemptAtMs = 0L
    private var monitorPageVisible = false
    private var playlistPlayInFlight = false
    private val monitorProbe = RemoteMonitorProbe(repository)
    private val tinyPpiProbe = TinyPpiMonitorProbe(repository)
    private val discoveryController = RemoteDiscoveryController(
        discovery = discovery,
        waker = waker,
        scope = viewModelScope,
        getState = { _uiState.value },
        updateState = { _uiState.update(it) },
        emitEvent = { _events.tryEmit(it) }
    )
    private val tinyPpiSettings = TinyPpiSettingsController(
        repository = repository,
        settingsStore = settingsStore,
        probe = tinyPpiProbe,
        scope = viewModelScope,
        getState = { _uiState.value },
        updateState = { _uiState.update(it) },
        emitEvent = { _events.tryEmit(it) },
        refresh = { refreshSnapshotForCurrentPage() }
    )
    private val historyController = HistoryController(
        repository = repository,
        embyRepository = embyRepository,
        settingsStore = settingsStore,
        scope = viewModelScope,
        host = HistoryController.Host(
            state = { _uiState.value },
            update = { transform -> _uiState.update(transform) },
            emit = { _events.tryEmit(it) },
            ensureKodiConnected = { isConnectedOrPrompt() }
        )
    )
    private val embyController = EmbyController(
        repository = embyRepository,
        playback = repository,
        settingsStore = settingsStore,
        scope = viewModelScope,
        host = EmbyController.Host(
            state = { _uiState.value },
            update = { transform -> _uiState.update(transform) },
            emit = { _events.tryEmit(it) },
            ensureKodiConnected = { isConnectedOrPrompt() },
            refreshSnapshot = { refreshSnapshotForCurrentPage() },
            onPlaybackStarted = { historyController.recordEmbyPlayback(it) }
        )
    )
    private val libraryController = LibraryController(
        repository = repository,
        scope = viewModelScope,
        getState = { _uiState.value },
        updateState = { transform -> _uiState.update(transform) },
        emitEvent = { _events.tryEmit(it) },
        ensureConnected = { isConnectedOrPrompt() },
        refreshSnapshot = { refreshSnapshotForCurrentPage() },
        onPlaybackStarted = { historyController.recordLibraryPlayback(it) }
    )

    init {
        viewModelScope.launch {
            val devices = try {
                settingsStore.loadDevices()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load devices failed", e)
                emptyList()
            }
            val active = try {
                settingsStore.loadActiveDevice()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load active device failed", e)
                null
            }
            val tinyConfig = try {
                settingsStore.loadTinyPpiConfig()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load TinyPPI config failed", e)
                TinyPpiConfig()
            }
            val themeMode = loadThemeModeSafely(settingsStore)
            val themeStyle = loadThemeStyleSafely(settingsStore)
            val inputPreferences = loadInputPreferencesSafely(settingsStore)
            val securityPreferences = loadSecurityPreferencesSafely(settingsStore)
            NetworkSecurityPolicy.update(securityPreferences)
            val embyConfig = loadEmbyConfigSafely(settingsStore)
            val playbackHistory = loadPlaybackHistorySafely(settingsStore)
            val saved = active ?: devices.firstOrNull() ?: DeviceConfig()
            configLoaded = true
            DuneLog.i(
                "ViewModel",
                "Config loaded: devices=${devices.size}, valid=${saved.isValid}, theme=${themeMode.storageValue}, " +
                    "style=${themeStyle.storageValue}, httpsOnly=${securityPreferences.httpsOnly}"
            )
            _uiState.value = RemoteUiState(
                config = saved,
                themeMode = themeMode,
                themeStyle = themeStyle,
                inputPreferences = inputPreferences,
                securityPreferences = securityPreferences,
                savedDevices = devices,
                draft = saved,
                tinyPpiConfig = tinyConfig,
                tinyPpiStatus = if (tinyConfig.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED,
                tinyPpiDraft = tinyConfig,
                emby = EmbyUiState(config = embyConfig, draft = embyConfig),
                history = HistoryUiState(entries = playbackHistory),
                showConnectionDialog = !saved.isValid
            )
            if (foreground && !autoConnectAttempted) {
                autoConnectAttempted = true
                if (saved.isValid) connect(saved, showSuccessToast = false, persist = false)
            }
        }
    }

    fun onAppForeground() {
        foreground = true
        DuneLog.d("ViewModel", "App foreground, configLoaded=$configLoaded")
        if (!configLoaded) return
        val state = _uiState.value
        if (!autoConnectAttempted) {
            autoConnectAttempted = true
            if (state.config.isValid) connect(state.config, showSuccessToast = false, persist = false)
        } else if (state.connectionStatus == ConnectionStatus.CONNECTED) {
            startPolling()
            startRealtime(state.config)
        } else if (shouldAutoReconnect && state.config.isValid) {
            scheduleReconnect()
        }
    }

    fun onAppBackground() {
        foreground = false
        DuneLog.d("ViewModel", "App background, stop polling and realtime")
        historyController.flush()
        stopPolling()
        stopRealtime()
        cancelReconnect()
    }

    /**
     * 监控页可见时才在后台轮询 XBMC.GetInfoLabels / TinyPPI，避免遥控主页每 1.5 秒
     * 追加 36 个 InfoLabels 请求把 Kodi 主线程和 HTTP 通道拖慢；切回监控页立即刷新一次。
     */
    fun setMonitorPageVisible(visible: Boolean) {
        if (monitorPageVisible == visible) return
        monitorPageVisible = visible
        if (visible && foreground && _uiState.value.connectionStatus == ConnectionStatus.CONNECTED) {
            viewModelScope.launch { refreshSnapshotOnce(includeMonitor = true) }
        }
    }

    fun setThemeMode(mode: ThemeMode) {
        if (_uiState.value.themeMode == mode) return
        DuneLog.i("ViewModel", "Set theme mode: ${mode.storageValue}")
        _uiState.update { it.copy(themeMode = mode) }
        viewModelScope.launch { persistThemeModeSafely(settingsStore, mode) }
    }

    fun setThemeStyle(style: ThemeStyle) {
        if (_uiState.value.themeStyle == style) return
        DuneLog.i("ViewModel", "Set theme style: ${style.storageValue}")
        _uiState.update { it.copy(themeStyle = style) }
        viewModelScope.launch { persistThemeStyleSafely(settingsStore, style) }
    }

    fun setInputPreferences(preferences: InputPreferences) {
        val safe = preferences.sanitized()
        if (_uiState.value.inputPreferences == safe) return
        DuneLog.i(
            "ViewModel",
            "Set input preferences: haptic=${safe.hapticStrength.storageValue}, sound=${safe.keySound}, " +
                "quick=${safe.quickActions.joinToString(",") { it.name }}"
        )
        _uiState.update { it.copy(inputPreferences = safe) }
        viewModelScope.launch { persistInputPreferencesSafely(settingsStore, safe) }
    }

    fun setSecurityPreferences(preferences: SecurityPreferences) {
        val safe = preferences.normalized()
        if (_uiState.value.securityPreferences == safe) return
        DuneLog.i(
            "ViewModel",
            "Set security preferences: httpsOnly=${safe.httpsOnly}, allowlist=${safe.allowedHosts.size}"
        )
        NetworkSecurityPolicy.update(safe)
        _uiState.update { it.copy(securityPreferences = safe) }
        viewModelScope.launch { persistSecurityPreferencesSafely(settingsStore, safe) }
    }

    fun openConnectionDialog() {
        discoveryController.cancelDiscovery()
        _uiState.update {
            it.copy(showConnectionDialog = true, draft = it.config, dialogError = null, discoveredDevices = emptyList())
        }
    }

    fun openNewDeviceDialog() {
        discoveryController.cancelDiscovery()
        _uiState.update {
            it.copy(
                showDeviceManager = false,
                showConnectionDialog = true,
                draft = DeviceConfig(),
                dialogError = null,
                discoveredDevices = emptyList()
            )
        }
    }

    fun dismissConnectionDialog() {
        discoveryController.cancelDiscovery()
        if (_uiState.value.isTesting) return
        _uiState.update { it.copy(showConnectionDialog = false, dialogError = null) }
    }

    fun updateDraft(config: DeviceConfig) {
        _uiState.update { it.copy(draft = config, dialogError = null) }
    }

    fun testConnection() {
        val draft = _uiState.value.draft.normalized()
        val error = validateDeviceConfig(draft)
        if (error != null) {
            _uiState.update { it.copy(dialogError = error) }
            return
        }
        _uiState.update { it.copy(isTesting = true, dialogError = null) }
        DuneLog.i("ViewModel", "Test connection: ${draft.displayAddress}")
        viewModelScope.launch {
            try {
                val info = repository.getServerInfo(draft)
                DuneLog.i("ViewModel", "Test connection OK: ${info.name} ${info.version}")
                _uiState.update { it.copy(isTesting = false, draft = draft) }
                _events.emit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.toast_connection_success, listOf(info.name, info.version))
                    )
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Test connection failed: ${draft.displayAddress}", e)
                _uiState.update { it.copy(isTesting = false, dialogError = e.userMessage()) }
            }
        }
    }

    fun saveAndConnect() {
        if (_uiState.value.isTesting) return
        val draft = _uiState.value.draft.normalized()
        val error = validateDeviceConfig(draft)
        if (error != null) {
            _uiState.update { it.copy(dialogError = error) }
            return
        }
        connect(draft, showSuccessToast = true, persist = true)
    }

    fun disconnect() {
        DuneLog.i("ViewModel", "Manual disconnect")
        shouldAutoReconnect = false
        historyController.finishActivePlayback()
        connectJob?.cancel()
        connectJob = null
        stopPolling()
        stopRealtime()
        cancelReconnect()
        _uiState.update {
            it.copy(
                connectionStatus = ConnectionStatus.DISCONNECTED,
                serverInfo = null,
                player = PlayerSnapshot.idle(),
                monitorInfo = MonitorInfo(),
                tinyPpiInfo = null,
                tinyPpiStatus = if (it.tinyPpiConfig.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED,
                showConnectionDialog = false,
                dialogError = null,
                isTesting = false
            )
        }
        _events.tryEmit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_disconnected)))
    }

    private fun connect(config: DeviceConfig, showSuccessToast: Boolean, persist: Boolean) {
        DuneLog.i("ViewModel", "Connecting: ${config.displayAddress}, persist=$persist")
        shouldAutoReconnect = false
        connectJob?.cancel()
        stopPolling()
        stopRealtime()
        cancelReconnect()
        _uiState.update {
            it.copy(
                connectionStatus = ConnectionStatus.CONNECTING,
                isTesting = true,
                dialogError = null,
                showConnectionDialog = true,
                draft = config
            )
        }
        connectJob = viewModelScope.launch {
            try {
                val info = repository.getServerInfo(config)
                val saved = if (persist) persistActive(config) else config
                DuneLog.i("ViewModel", "Connected: ${saved.displayAddress}, server=${info.name} ${info.version}")
                _uiState.update {
                    it.copy(
                        config = saved,
                        draft = saved,
                        connectionStatus = ConnectionStatus.CONNECTED,
                        serverInfo = info,
                        isTesting = false,
                        dialogError = null,
                        showConnectionDialog = false,
                        player = PlayerSnapshot.idle(),
                        monitorInfo = MonitorInfo(),
                        tinyPpiInfo = null,
                        tinyPpiStatus = if (it.tinyPpiConfig.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED,
                        library = LibraryUiState()
                    )
                }
                failureCount = 0
                monitorProbe.reset()
                tinyPpiProbe.reset()
                realtimeFailureLogged = false
                realtimeRetryDelayMs = WS_RETRY_DELAY_MS
                realtimeNextAttemptAtMs = 0L
                if (foreground) {
                    startPolling()
                    startRealtime(saved)
                }
                if (showSuccessToast) {
                    _events.emit(
                        RemoteUiEvent.Message(
                            UiText.Resource(R.string.toast_connected, listOf(info.name, info.version))
                        )
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Connect failed: ${config.displayAddress}", e)
                _uiState.update {
                    it.copy(
                        connectionStatus = ConnectionStatus.ERROR,
                        serverInfo = null,
                        player = PlayerSnapshot.idle(),
                        monitorInfo = MonitorInfo(),
                        tinyPpiInfo = null,
                        tinyPpiStatus = if (it.tinyPpiConfig.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED,
                        isTesting = false,
                        dialogError = e.userMessage(),
                        showConnectionDialog = true,
                        draft = config
                    )
                }
                // 冷启动自动重连（persist=false）时盒子可能还在开机/重连 Wi-Fi；
                // 不能停在错误框等用户手动点，进入现有退避重连，恢复后自动收起对话框。
                if (!persist && foreground) {
                    scheduleReconnect()
                }
            }
        }
    }

    fun sendAction(action: RemoteAction) {
        val state = _uiState.value
        if (!isConnectedOrPrompt()) return
        val config = state.config
        DuneLog.d("ViewModel", "Send action: ${action.action}")
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.sendAction(config, action) }
                failureCount = 0
                if (action == RemoteAction.STOP) {
                    _uiState.update { it.copy(player = PlayerSnapshot.idle()) }
                    historyController.finishActivePlayback()
                }
                if (action in SNAPSHOT_REFRESH_ACTIONS) {
                    refreshSnapshotForCurrentPage()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Send action failed: ${action.action}", e)
                _events.tryEmit(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_send_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    fun takeScreenshot() {
        if (!isConnectedOrPrompt()) return
        val config = _uiState.value.config
        DuneLog.i("ViewModel", "Screenshot requested: ${config.displayAddress}")
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.takeScreenshot(config) }
                failureCount = 0
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_screenshot_sent)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Screenshot failed", e)
                _events.tryEmit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.toast_send_failed, listOf(e.userMessage()))
                    )
                )
            }
        }
    }

    fun requestPowerOff() {
        if (!isConnectedOrPrompt()) return
        _uiState.update { it.copy(showPowerConfirm = true) }
    }

    fun dismissPowerConfirm() {
        _uiState.update { it.copy(showPowerConfirm = false) }
    }

    fun confirmPowerOff() {
        val config = _uiState.value.config
        DuneLog.i("ViewModel", "Shutdown requested: ${config.displayAddress}")
        _uiState.update { it.copy(showPowerConfirm = false) }
        viewModelScope.launch {
            try {
                repository.shutdown(config)
                DuneLog.i("ViewModel", "Shutdown command accepted")
                historyController.finishActivePlayback()
                shouldAutoReconnect = false
                connectJob?.cancel()
                connectJob = null
                stopPolling()
                stopRealtime()
                cancelReconnect()
                _uiState.update {
                    it.copy(
                        connectionStatus = ConnectionStatus.DISCONNECTED,
                        serverInfo = null,
                        player = PlayerSnapshot.idle(),
                        monitorInfo = MonitorInfo(),
                        tinyPpiInfo = null,
                        tinyPpiStatus = if (it.tinyPpiConfig.enabled) TinyPpiStatus.UNAVAILABLE else TinyPpiStatus.DISABLED
                    )
                }
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_shutdown_sent)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Shutdown failed", e)
                _events.emit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.toast_shutdown_failed, listOf(e.userMessage()))
                    )
                )
            }
        }
    }

    fun openDeviceManager() {
        _uiState.update { it.copy(showDeviceManager = true) }
        viewModelScope.launch { reloadDevices() }
    }

    fun dismissDeviceManager() {
        _uiState.update { it.copy(showDeviceManager = false) }
    }

    fun selectDevice(id: String) {
        val device = _uiState.value.savedDevices.firstOrNull { it.id == id } ?: return
        DuneLog.i("ViewModel", "Switch device: ${device.displayName} (${device.displayAddress})")
        _uiState.update { it.copy(showDeviceManager = false) }
        connect(device, showSuccessToast = true, persist = true)
    }

    fun deleteDevice(id: String) {
        DuneLog.i("ViewModel", "Delete device: id=$id")
        viewModelScope.launch {
            try {
                settingsStore.deleteDevice(id)
                val wasActive = _uiState.value.config.id == id
                if (wasActive) {
                    shouldAutoReconnect = false
                    connectJob?.cancel()
                    connectJob = null
                    stopPolling()
                    stopRealtime()
                    cancelReconnect()
                }
                val devices = settingsStore.loadDevices()
                val newActive = if (wasActive) settingsStore.loadActiveDevice() ?: DeviceConfig() else _uiState.value.config
                _uiState.update { current ->
                    current.copy(
                        savedDevices = devices,
                        config = if (wasActive) newActive else current.config,
                        draft = if (wasActive) newActive else current.draft,
                        connectionStatus = if (wasActive) ConnectionStatus.DISCONNECTED else current.connectionStatus,
                        serverInfo = if (wasActive) null else current.serverInfo,
                        player = if (wasActive) PlayerSnapshot.idle() else current.player,
                        monitorInfo = if (wasActive) MonitorInfo() else current.monitorInfo,
                        showConnectionDialog = if (wasActive && !newActive.isValid) true else current.showConnectionDialog
                    )
                }
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_device_deleted)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Delete device failed: id=$id", e)
                _events.emit(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_device_delete_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    fun wakeDevice(id: String) = discoveryController.wakeDevice(id)

    fun wakeActiveDevice() = discoveryController.wakeActiveDevice()

    fun startDiscovery() = discoveryController.startDiscovery()

    fun selectDiscoveredDevice(device: DiscoveredDevice) = discoveryController.selectDiscoveredDevice(device)

    fun openTextDialog() {
        if (!isConnectedOrPrompt()) return
        _uiState.update { it.copy(showTextDialog = true, textDraft = "", textError = null) }
    }

    fun dismissTextDialog() {
        if (_uiState.value.isSendingText) return
        _uiState.update { it.copy(showTextDialog = false, textDraft = "", textError = null) }
    }

    fun updateTextDraft(text: String) {
        _uiState.update { it.copy(textDraft = text, textError = null) }
    }

    fun sendText() {
        val state = _uiState.value
        if (!isConnectedOrPrompt()) return
        val text = state.textDraft.trim()
        if (text.isBlank()) {
            _uiState.update { it.copy(textError = UiText.Resource(R.string.error_text_required)) }
            return
        }
        if (state.isSendingText) return
        DuneLog.d("ViewModel", "Send text: length=${text.length}")
        _uiState.update { it.copy(isSendingText = true, textError = null) }
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.sendText(state.config, text) }
                DuneLog.i("ViewModel", "Text sent: length=${text.length}")
                _uiState.update { it.copy(showTextDialog = false, textDraft = "", isSendingText = false) }
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_text_sent)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Send text failed", e)
                _uiState.update { it.copy(isSendingText = false, textError = e.userMessage()) }
            }
        }
    }

    fun openTracks(kind: TrackKind) {
        if (!isConnectedOrPrompt()) return
        val config = _uiState.value.config
        DuneLog.i("ViewModel", "Load tracks: $kind")
        _uiState.update {
            it.copy(trackKind = kind, playbackTracks = null, trackLoading = true, trackError = null)
        }
        viewModelScope.launch {
            try {
                val tracks = repository.fetchPlaybackTracks(config)
                DuneLog.i("ViewModel", "Tracks loaded: $kind, audio=${tracks.audioTracks.size}, subtitle=${tracks.subtitleTracks.size}")
                _uiState.update { current ->
                    if (current.trackKind == kind) current.copy(playbackTracks = tracks, trackLoading = false) else current
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load tracks failed: $kind", e)
                _uiState.update { current ->
                    if (current.trackKind == kind) current.copy(trackLoading = false, trackError = e.userMessage()) else current
                }
            }
        }
    }

    fun dismissTracks() {
        _uiState.update {
            it.copy(trackKind = null, playbackTracks = null, trackLoading = false, trackError = null)
        }
    }

    fun selectAudioTrack(index: Int) {
        applyTrackSelection(TrackKind.AUDIO, index)
    }

    fun selectSubtitleTrack(index: Int?) {
        applyTrackSelection(TrackKind.SUBTITLE, index)
    }

    private fun applyTrackSelection(kind: TrackKind, index: Int?) {
        val state = _uiState.value
        val data = state.playbackTracks ?: return
        val config = state.config
        DuneLog.i("ViewModel", "Select track: kind=$kind, index=$index, playerId=${data.playerId}")
        viewModelScope.launch {
            try {
                actionMutex.withLock {
                    when (kind) {
                        TrackKind.AUDIO -> if (index != null) repository.setAudioTrack(config, data.playerId, index)
                        TrackKind.SUBTITLE -> repository.setSubtitle(config, data.playerId, index)
                    }
                }
                DuneLog.i("ViewModel", "Track selected: kind=$kind, index=$index")
                _uiState.update {
                    it.copy(trackKind = null, playbackTracks = null, trackLoading = false, trackError = null)
                }
                refreshSnapshotForCurrentPage()
                val toastRes = if (kind == TrackKind.AUDIO) R.string.toast_audio_changed else R.string.toast_subtitle_changed
                _events.tryEmit(RemoteUiEvent.Message(UiText.Resource(toastRes)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Select track failed: kind=$kind, index=$index", e)
                _uiState.update { it.copy(trackError = e.userMessage()) }
                _events.tryEmit(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage())))
                )
            }
        }
    }

    fun openPlaylist() {
        if (!isConnectedOrPrompt()) return
        val config = _uiState.value.config
        DuneLog.i("ViewModel", "Load playlist: ${config.displayAddress}")
        _uiState.update {
            it.copy(showPlaylistDialog = true, playlist = null, playlistLoading = true, playlistError = null)
        }
        viewModelScope.launch {
            try {
                val playlist = repository.fetchPlaylist(config)
                DuneLog.i("ViewModel", "Playlist loaded: ${playlist.items.size} item(s)")
                _uiState.update { current ->
                    if (current.showPlaylistDialog) current.copy(playlist = playlist, playlistLoading = false) else current
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load playlist failed", e)
                _uiState.update { current ->
                    if (current.showPlaylistDialog) current.copy(playlistLoading = false, playlistError = e.userMessage()) else current
                }
            }
        }
    }

    fun dismissPlaylist() {
        _uiState.update {
            it.copy(showPlaylistDialog = false, playlist = null, playlistLoading = false, playlistError = null)
        }
    }

    fun playPlaylistItem(index: Int) {
        if (playlistPlayInFlight) return
        val state = _uiState.value
        val playlist = state.playlist ?: return
        val config = state.config
        playlistPlayInFlight = true
        DuneLog.i("ViewModel", "Play playlist item: index=$index, playerId=${playlist.playerId}")
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.playPlaylistItem(config, playlist.playerId, index) }
                DuneLog.i("ViewModel", "Playlist item started: index=$index")
                _uiState.update {
                    it.copy(showPlaylistDialog = false, playlist = null, playlistLoading = false, playlistError = null)
                }
                refreshSnapshotForCurrentPage()
                _events.tryEmit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_playlist_switched)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Play playlist item failed: index=$index", e)
                _uiState.update { it.copy(playlistError = e.userMessage()) }
                _events.tryEmit(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage())))
                )
            } finally {
                playlistPlayInFlight = false
            }
        }
    }

    fun onPvrAction(action: PvrUiAction) {
        when (action) {
            PvrUiAction.Open -> openPvrGuide()
            PvrUiAction.Dismiss -> _uiState.update { it.copy(pvr = PvrUiState()) }
            PvrUiAction.Refresh -> refreshPvrGuide()
            is PvrUiAction.SelectChannel -> selectPvrChannel(action.channelId)
            is PvrUiAction.AddTimer -> addPvrTimer(action.broadcastId)
            is PvrUiAction.DeleteTimer -> deletePvrTimer(action.timerId)
        }
    }

    private fun openPvrGuide() {
        if (!isConnectedOrPrompt()) return
        _uiState.update { it.copy(pvr = PvrUiState(visible = true, loading = true)) }
        viewModelScope.launch {
            try {
                val config = _uiState.value.config
                val channels = repository.fetchPvrChannels(config)
                val timers = repository.fetchPvrTimers(config)
                val firstId = channels.firstOrNull()?.channelId
                val broadcasts = if (firstId != null) {
                    repository.fetchPvrBroadcasts(config, firstId)
                } else {
                    emptyList()
                }
                _uiState.update {
                    it.copy(
                        pvr = it.pvr.copy(
                            loading = false,
                            channels = channels,
                            selectedChannelId = firstId,
                            broadcasts = broadcasts,
                            timers = timers,
                            error = null
                        )
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load PVR guide failed", e)
                _uiState.update {
                    it.copy(pvr = it.pvr.copy(loading = false, error = e.userMessage()))
                }
            }
        }
    }

    private fun selectPvrChannel(channelId: Int) {
        _uiState.update {
            it.copy(
                pvr = it.pvr.copy(
                    selectedChannelId = channelId,
                    loading = true,
                    broadcasts = emptyList(),
                    error = null
                )
            )
        }
        viewModelScope.launch {
            try {
                val broadcasts = repository.fetchPvrBroadcasts(_uiState.value.config, channelId)
                _uiState.update {
                    if (it.pvr.selectedChannelId == channelId) {
                        it.copy(pvr = it.pvr.copy(loading = false, broadcasts = broadcasts))
                    } else {
                        it
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Load PVR broadcasts failed: channel=$channelId", e)
                _uiState.update {
                    it.copy(pvr = it.pvr.copy(loading = false, error = e.userMessage()))
                }
            }
        }
    }

    private fun refreshPvrGuide() {
        val current = _uiState.value.pvr
        if (!current.visible) return
        _uiState.update { it.copy(pvr = it.pvr.copy(loading = true, error = null)) }
        viewModelScope.launch {
            try {
                val config = _uiState.value.config
                val timers = repository.fetchPvrTimers(config)
                val channelId = current.selectedChannelId
                val broadcasts = if (channelId != null) {
                    repository.fetchPvrBroadcasts(config, channelId)
                } else {
                    current.broadcasts
                }
                _uiState.update {
                    it.copy(pvr = it.pvr.copy(loading = false, timers = timers, broadcasts = broadcasts))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Refresh PVR guide failed", e)
                _uiState.update {
                    it.copy(pvr = it.pvr.copy(loading = false, error = e.userMessage()))
                }
            }
        }
    }

    private suspend fun refreshPvrDataAfterChange() {
        val pvr = _uiState.value.pvr
        val config = _uiState.value.config
        val timers = repository.fetchPvrTimers(config)
        val channelId = pvr.selectedChannelId
        val broadcasts = if (channelId != null) {
            repository.fetchPvrBroadcasts(config, channelId)
        } else {
            pvr.broadcasts
        }
        _uiState.update {
            it.copy(
                pvr = it.pvr.copy(
                    busy = false,
                    loading = false,
                    timers = timers,
                    broadcasts = broadcasts,
                    error = null
                )
            )
        }
    }

    private fun addPvrTimer(broadcastId: Int) {
        if (!isConnectedOrPrompt()) return
        val config = _uiState.value.config
        _uiState.update { it.copy(pvr = it.pvr.copy(busy = true, error = null)) }
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.addPvrTimer(config, broadcastId) }
                refreshPvrDataAfterChange()
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_pvr_timer_added)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Add PVR timer failed: broadcast=$broadcastId", e)
                _uiState.update { it.copy(pvr = it.pvr.copy(busy = false, error = e.userMessage())) }
                _events.tryEmit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.pvr_error, listOf(e.userMessage()))
                    )
                )
            }
        }
    }

    private fun deletePvrTimer(timerId: Int) {
        if (!isConnectedOrPrompt()) return
        val config = _uiState.value.config
        _uiState.update { it.copy(pvr = it.pvr.copy(busy = true, error = null)) }
        viewModelScope.launch {
            try {
                actionMutex.withLock { repository.deletePvrTimer(config, timerId) }
                refreshPvrDataAfterChange()
                _events.emit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_pvr_timer_deleted)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Delete PVR timer failed: timer=$timerId", e)
                _uiState.update { it.copy(pvr = it.pvr.copy(busy = false, error = e.userMessage())) }
                _events.tryEmit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.pvr_error, listOf(e.userMessage()))
                    )
                )
            }
        }
    }

    fun onLibraryAction(action: LibraryUiAction) = libraryController.handle(action)

    fun onEmbyAction(action: EmbyUiAction) = embyController.handle(action)

    fun onHistoryAction(action: HistoryUiAction) = historyController.handle(action)

    private suspend fun persistActive(config: DeviceConfig): DeviceConfig {
        val saved = settingsStore.saveDevice(config)
        settingsStore.setActiveDevice(saved.id)
        reloadDevices()
        return saved
    }

    private suspend fun reloadDevices() {
        try {
            val devices = settingsStore.loadDevices()
            _uiState.update { it.copy(savedDevices = devices) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.w("ViewModel", "Reload devices failed", e)
        }
    }

    private fun startPolling() {
        pollJob?.cancel()
        pollJob = viewModelScope.launch {
            while (isActive) {
                if (foreground && _uiState.value.connectionStatus == ConnectionStatus.CONNECTED) {
                    refreshSnapshotOnce(includeMonitor = monitorPageVisible)
                }
                val fastPolling = _uiState.value.player.active || monitorPageVisible
                delay(if (fastPolling) POLL_INTERVAL_MS else POLL_IDLE_INTERVAL_MS)
            }
        }
    }

    private fun stopPolling() {
        pollJob?.cancel()
        pollJob = null
    }

    private fun startRealtime(config: DeviceConfig) {
        realtimeJob?.cancel()
        realtimeJob = viewModelScope.launch {
            // 退避状态跨前后台/重进页面保留，避免每次恢复都从 2s 重试并重复输出失败日志。
            val initialWait = realtimeNextAttemptAtMs - System.nanoTime() / 1_000_000L
            if (initialWait > 0) delay(initialWait)
            while (isActive && foreground && _uiState.value.connectionStatus == ConnectionStatus.CONNECTED) {
                try {
                    repository.observePlayerEvents(config).collect {
                        if (realtimeFailureLogged) {
                            DuneLog.i("ViewModel", "Realtime WebSocket connected")
                        }
                        realtimeFailureLogged = false
                        realtimeRetryDelayMs = WS_RETRY_DELAY_MS
                        realtimeNextAttemptAtMs = 0L
                        refreshSnapshotOnce(includeMonitor = monitorPageVisible)
                    }
                    val now = System.nanoTime() / 1_000_000L
                    realtimeNextAttemptAtMs = now + realtimeRetryDelayMs
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    val now = System.nanoTime() / 1_000_000L
                    val retryDelay = realtimeRetryDelayMs
                    realtimeNextAttemptAtMs = now + retryDelay
                    realtimeRetryDelayMs = (retryDelay * WS_RETRY_BACKOFF_FACTOR)
                        .coerceAtMost(WS_RETRY_MAX_DELAY_MS)
                    if (!realtimeFailureLogged) {
                        DuneLog.w(
                            "ViewModel",
                            "Realtime WebSocket unavailable, HTTP polling continues: ${e.javaClass.simpleName}"
                        )
                        realtimeFailureLogged = true
                    }
                }
                if (isActive && foreground && _uiState.value.connectionStatus == ConnectionStatus.CONNECTED) {
                    val remaining = realtimeNextAttemptAtMs - System.nanoTime() / 1_000_000L
                    if (remaining > 0) delay(remaining)
                }
            }
        }
    }

    private fun stopRealtime() {
        realtimeJob?.cancel()
        realtimeJob = null
    }

    private suspend fun refreshSnapshotForCurrentPage() {
        refreshSnapshotOnce(includeMonitor = monitorPageVisible)
    }

    private suspend fun refreshSnapshotOnce(includeMonitor: Boolean) {
        val state = _uiState.value
        if (state.connectionStatus != ConnectionStatus.CONNECTED) return
        try {
            refreshMutex.withLock {
                val snapshot = repository.fetchPlayerSnapshot(state.config)
                val (monitorInfo, tinyResult) = if (includeMonitor) {
                    coroutineScope {
                        val labelsTask = async { monitorProbe.fetch(state.config) }
                        val tinyTask = async { tinyPpiProbe.fetch(state.config, state.tinyPpiConfig) }
                        labelsTask.await() to tinyTask.await()
                    }
                } else {
                    null to TinyPpiProbeResult()
                }
                failureCount = 0
                _uiState.update { current ->
                    if (current.connectionStatus != ConnectionStatus.CONNECTED) {
                        current
                    } else if (!includeMonitor) {
                        current.copy(player = snapshot)
                    } else if (!current.tinyPpiConfig.enabled) {
                        current.copy(
                            player = snapshot,
                            monitorInfo = monitorInfo ?: current.monitorInfo,
                            tinyPpiInfo = null,
                            tinyPpiStatus = TinyPpiStatus.DISABLED
                        )
                    } else {
                        current.copy(
                            player = snapshot,
                            monitorInfo = monitorInfo ?: current.monitorInfo,
                            tinyPpiInfo = if (tinyResult.available) tinyResult.snapshot else null,
                            tinyPpiStatus = if (tinyResult.available) TinyPpiStatus.CONNECTED else TinyPpiStatus.UNAVAILABLE
                        )
                    }
                }
                historyController.observeSnapshot(snapshot)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failureCount += 1
            DuneLog.w(
                "ViewModel",
                "Snapshot refresh failed: failure=$failureCount/$MAX_POLL_FAILURES (${e.singleLineSummary()})"
            )
            if (failureCount >= MAX_POLL_FAILURES) {
                failureCount = 0
                DuneLog.e("ViewModel", "Connection lost after $MAX_POLL_FAILURES poll failures, scheduling reconnect")
                historyController.finishActivePlayback()
                stopPolling()
                stopRealtime()
                _uiState.update {
                    it.copy(
                        connectionStatus = ConnectionStatus.RECONNECTING,
                        player = PlayerSnapshot.idle(),
                        monitorInfo = MonitorInfo()
                    )
                }
                _events.tryEmit(
                    RemoteUiEvent.Message(
                        UiText.Resource(R.string.toast_poll_disconnected, listOf(e.userMessage()))
                    )
                )
                scheduleReconnect()
            }
        }
    }

    private fun scheduleReconnect() {
        shouldAutoReconnect = true
        if (!foreground || reconnectJob?.isActive == true) return
        reconnectJob = viewModelScope.launch {
            var delayMs = RECONNECT_BASE_DELAY_MS
            while (isActive && foreground && shouldAutoReconnect) {
                val config = _uiState.value.config
                if (!config.isValid) {
                    shouldAutoReconnect = false
                    break
                }
                _uiState.update { it.copy(connectionStatus = ConnectionStatus.RECONNECTING) }
                delay(delayMs)
                DuneLog.d("ViewModel", "Reconnect attempt: ${config.displayAddress}, delay=${delayMs}ms")
                try {
                    val info = repository.getServerInfo(config)
                    DuneLog.i("ViewModel", "Reconnected: ${info.name} ${info.version}")
                    failureCount = 0
                    shouldAutoReconnect = false
                    _uiState.update { current ->
                        val sameDraft = current.draft.normalized() == config.normalized()
                        current.copy(
                            connectionStatus = ConnectionStatus.CONNECTED,
                            serverInfo = info,
                            showConnectionDialog = if (sameDraft) false else current.showConnectionDialog,
                            dialogError = if (sameDraft) null else current.dialogError,
                            isTesting = false
                        )
                    }
                    startPolling()
                    startRealtime(config)
                    _events.tryEmit(
                        RemoteUiEvent.Message(
                            UiText.Resource(R.string.toast_reconnected, listOf(info.name, info.version))
                        )
                    )
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    DuneLog.d("ViewModel", "Reconnect failed: ${e.javaClass.simpleName}, next delay=${delayMs}ms")
                    delayMs = (delayMs * RECONNECT_BACKOFF_FACTOR).coerceAtMost(RECONNECT_MAX_DELAY_MS)
                }
            }
        }
    }

    private fun cancelReconnect() {
        reconnectJob?.cancel()
        reconnectJob = null
    }

    fun onTinyPpiAction(action: TinyPpiUiAction) = tinyPpiSettings.handle(action)

    private fun isConnectedOrPrompt(): Boolean {
        if (_uiState.value.connectionStatus == ConnectionStatus.CONNECTED) return true
        emitConnectFirst()
        return false
    }

    private fun emitConnectFirst() {
        _events.tryEmit(RemoteUiEvent.Message(UiText.Resource(R.string.toast_connect_first)))
        _uiState.update {
            it.copy(showConnectionDialog = true, draft = it.config, dialogError = null)
        }
    }

}

private const val POLL_INTERVAL_MS = 1_500L
private const val POLL_IDLE_INTERVAL_MS = 3_000L
private const val WS_RETRY_DELAY_MS = 2_000L
private const val WS_RETRY_BACKOFF_FACTOR = 2L
private const val WS_RETRY_MAX_DELAY_MS = 60_000L
private const val MAX_POLL_FAILURES = 2
private const val RECONNECT_BASE_DELAY_MS = 1_000L
private const val RECONNECT_MAX_DELAY_MS = 30_000L
private const val RECONNECT_BACKOFF_FACTOR = 2L
private val SNAPSHOT_REFRESH_ACTIONS = setOf(
    RemoteAction.PLAY_PAUSE,
    RemoteAction.STOP,
    RemoteAction.REWIND,
    RemoteAction.FAST_FORWARD,
    RemoteAction.PREVIOUS,
    RemoteAction.NEXT,
    RemoteAction.INFO,
    RemoteAction.CODEC_INFO
)

@Suppress("TooGenericExceptionCaught")
private suspend fun loadPlaybackHistorySafely(store: SettingsStore): List<PlaybackHistoryEntry> =
    try {
        store.loadPlaybackHistory()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load playback history failed", e)
        emptyList()
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun loadEmbyConfigSafely(store: SettingsStore): EmbyConfig =
    try {
        store.loadEmbyConfig()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load Emby config failed", e)
        EmbyConfig()
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun loadThemeModeSafely(store: SettingsStore): ThemeMode =
    try {
        store.loadThemeMode()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load theme mode failed", e)
        ThemeMode.AUTO
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun persistThemeModeSafely(store: SettingsStore, mode: ThemeMode) {
    try {
        store.saveThemeMode(mode)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Save theme mode failed", e)
    }
}

@Suppress("TooGenericExceptionCaught")
private suspend fun loadThemeStyleSafely(store: SettingsStore): ThemeStyle =
    try {
        store.loadThemeStyle()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load theme style failed", e)
        ThemeStyle.CLASSIC_GOLD
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun persistThemeStyleSafely(store: SettingsStore, style: ThemeStyle) {
    try {
        store.saveThemeStyle(style)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Save theme style failed", e)
    }
}

@Suppress("TooGenericExceptionCaught")
private suspend fun loadInputPreferencesSafely(store: SettingsStore): InputPreferences =
    try {
        store.loadInputPreferences()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load input preferences failed", e)
        InputPreferences()
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun persistInputPreferencesSafely(store: SettingsStore, preferences: InputPreferences) {
    try {
        store.saveInputPreferences(preferences)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Save input preferences failed", e)
    }
}

@Suppress("TooGenericExceptionCaught")
private suspend fun loadSecurityPreferencesSafely(store: SettingsStore): SecurityPreferences =
    try {
        store.loadSecurityPreferences()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Load security preferences failed", e)
        SecurityPreferences()
    }

@Suppress("TooGenericExceptionCaught")
private suspend fun persistSecurityPreferencesSafely(store: SettingsStore, preferences: SecurityPreferences) {
    try {
        store.saveSecurityPreferences(preferences)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        DuneLog.w("ViewModel", "Save security preferences failed", e)
    }
}
