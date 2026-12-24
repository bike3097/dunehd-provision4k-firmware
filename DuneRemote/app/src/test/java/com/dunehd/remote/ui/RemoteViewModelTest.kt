package com.dunehd.remote.ui

import com.dunehd.remote.R
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.HapticStrength
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.ui.remote.RemoteViewModel
import com.dunehd.remote.ui.remote.UiText
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import java.io.IOException
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RemoteViewModelTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
        NetworkSecurityPolicy.update(SecurityPreferences())
    }

    private fun createViewModel(
        repo: FakeRemoteRepository = FakeRemoteRepository(),
        store: FakeSettingsStore = FakeSettingsStore(DeviceConfig(host = "")),
        discovery: FakeDeviceDiscovery = FakeDeviceDiscovery(),
        waker: FakeDeviceWaker = FakeDeviceWaker()
    ): RemoteViewModel = RemoteViewModel(repo, store, discovery, waker)

    @Test
    fun `loads settings asynchronously and asks for host when missing`() = runTest(dispatcher) {
        val store = FakeSettingsStore(DeviceConfig(host = ""))
        val viewModel = createViewModel(FakeRemoteRepository(), store)
        advanceUntilIdle()

        assertEquals(1, store.loadCount)
        assertTrue(viewModel.uiState.value.showConnectionDialog)
        assertEquals("", viewModel.uiState.value.config.host)
    }

    @Test
    fun `saveAndConnect persists config and reports connected`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = createViewModel(repo, store)
        advanceUntilIdle()

        viewModel.updateDraft(DeviceConfig(host = "192.168.1.13", port = 8080, username = "kodi"))
        viewModel.saveAndConnect()
        advanceUntilIdle()

        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertEquals("192.168.1.13", store.saved.host)
        assertEquals("kodi", store.saved.username)
        assertEquals(1, store.saveCount)
        assertFalse(viewModel.uiState.value.showConnectionDialog)
    }

    @Test
    fun `failed connect keeps dialog open with error`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository(failConnect = true)
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()

        viewModel.saveAndConnect()
        advanceUntilIdle()

        assertEquals(ConnectionStatus.ERROR, viewModel.uiState.value.connectionStatus)
        assertTrue(viewModel.uiState.value.showConnectionDialog)
        assertEquals(UiText.Resource(R.string.error_generic), viewModel.uiState.value.dialogError)
    }

    @Test
    fun `rapid actions are serialized in tap order`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository(actionDelaysMs = mapOf(RemoteAction.BACK to 100))
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()

        viewModel.sendAction(RemoteAction.BACK)
        viewModel.sendAction(RemoteAction.SELECT)
        viewModel.sendAction(RemoteAction.HOME)
        advanceUntilIdle()

        assertEquals(listOf(RemoteAction.BACK, RemoteAction.SELECT, RemoteAction.HOME), repo.actions)
    }

    @Test
    fun `sendAction without connection does not hit network and opens settings`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "")))
        advanceUntilIdle()

        viewModel.sendAction(RemoteAction.SELECT)
        advanceUntilIdle()

        assertTrue(repo.actions.isEmpty())
        assertTrue(viewModel.uiState.value.showConnectionDialog)
    }

    @Test
    fun `confirmPowerOff calls shutdown and disconnects`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()

        viewModel.requestPowerOff()
        assertTrue(viewModel.uiState.value.showPowerConfirm)
        viewModel.confirmPowerOff()
        advanceUntilIdle()

        assertEquals(1, repo.shutdownCount)
        assertEquals(ConnectionStatus.DISCONNECTED, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun `theme mode loads from store and persists user selection`() = runTest(dispatcher) {
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")).apply {
            themeMode = ThemeMode.DARK
        }
        val viewModel = createViewModel(FakeRemoteRepository(), store)
        advanceUntilIdle()

        assertEquals(ThemeMode.DARK, viewModel.uiState.value.themeMode)

        viewModel.setThemeMode(ThemeMode.LIGHT)
        advanceUntilIdle()

        assertEquals(ThemeMode.LIGHT, viewModel.uiState.value.themeMode)
        assertEquals(ThemeMode.LIGHT, store.themeMode)
        assertEquals(1, store.themeSaveCount)
    }

    @Test
    fun `background polling skips monitor labels until monitor tab is visible`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository().apply {
            snapshot = PlayerSnapshot(
                active = true,
                mediaType = "video",
                title = "Movie",
                isPlaying = true
            )
        }
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()
        viewModel.onAppForeground()
        runCurrent()
        runCurrent()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertTrue(repo.fetchCount >= 1)
        assertEquals(0, repo.monitorFetchCount)

        viewModel.setMonitorPageVisible(true)
        runCurrent()
        assertTrue(repo.monitorFetchCount >= 1)

        val monitorCallsWhileVisible = repo.monitorFetchCount
        viewModel.setMonitorPageVisible(false)
        advanceTimeBy(1_600L)
        runCurrent()
        assertTrue(repo.fetchCount >= 3)
        assertEquals(monitorCallsWhileVisible, repo.monitorFetchCount)
        viewModel.onAppBackground()
    }

    @Test
    fun `websocket failure backs off exponentially instead of retrying every two seconds`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository().apply { failEvents = IOException("ws refused") }
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()
        viewModel.onAppForeground()
        runCurrent()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertEquals(1, repo.eventAttempts)

        advanceTimeBy(2_000L)
        runCurrent()
        assertEquals(2, repo.eventAttempts)

        advanceTimeBy(3_000L)
        runCurrent()
        assertEquals(2, repo.eventAttempts)

        advanceTimeBy(1_000L)
        runCurrent()
        assertEquals(3, repo.eventAttempts)
        viewModel.onAppBackground()
    }

    @Test
    fun `auto connect failure retries with backoff and closes dialog once recovered`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository(failConnect = true)
        val viewModel = createViewModel(repo, FakeSettingsStore(DeviceConfig(host = "192.168.1.13")))
        advanceUntilIdle()
        viewModel.onAppForeground()
        runCurrent()
        assertEquals(ConnectionStatus.RECONNECTING, viewModel.uiState.value.connectionStatus)
        assertTrue(viewModel.uiState.value.showConnectionDialog)

        repo.failConnect = false
        advanceTimeBy(1_000L)
        runCurrent()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertFalse(viewModel.uiState.value.showConnectionDialog)
        assertEquals(null, viewModel.uiState.value.dialogError)
        viewModel.onAppBackground()
    }

    @Test
    fun `loads and persists theme style input and security preferences`() = runTest(dispatcher) {
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")).apply {
            themeStyle = ThemeStyle.OPPO_BLUE
            inputPreferences = InputPreferences(HapticStrength.STRONG, keySound = false)
            securityPreferences = SecurityPreferences(httpsOnly = true, allowedHosts = listOf("192.168.1.13"))
        }
        val viewModel = createViewModel(store = store)
        advanceUntilIdle()

        assertEquals(ThemeStyle.OPPO_BLUE, viewModel.uiState.value.themeStyle)
        assertEquals(HapticStrength.STRONG, viewModel.uiState.value.inputPreferences.hapticStrength)
        assertFalse(viewModel.uiState.value.inputPreferences.keySound)
        assertTrue(viewModel.uiState.value.securityPreferences.httpsOnly)
        assertTrue(NetworkSecurityPolicy.currentPreferences().httpsOnly)

        viewModel.setThemeStyle(ThemeStyle.CHINA_RED)
        viewModel.setInputPreferences(InputPreferences(HapticStrength.LIGHT, keySound = true))
        viewModel.setSecurityPreferences(SecurityPreferences(httpsOnly = false, allowedHosts = listOf("Kodi.Local")))
        advanceUntilIdle()

        assertEquals(ThemeStyle.CHINA_RED, store.themeStyle)
        assertEquals(1, store.themeStyleSaveCount)
        assertEquals(HapticStrength.LIGHT, store.inputPreferences.hapticStrength)
        assertEquals(1, store.inputPreferencesSaveCount)
        assertFalse(store.securityPreferences.httpsOnly)
        assertEquals(listOf("kodi.local"), store.securityPreferences.allowedHosts)
        assertEquals(1, store.securityPreferencesSaveCount)
        assertFalse(NetworkSecurityPolicy.currentPreferences().httpsOnly)
    }
}
