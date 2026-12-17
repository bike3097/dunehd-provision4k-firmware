package com.dunehd.remote.ui

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.ui.remote.RemoteViewModel
import com.dunehd.remote.ui.remote.UiText
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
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
        assertEquals(UiText.Raw("连接被拒绝"), viewModel.uiState.value.dialogError)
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
}
