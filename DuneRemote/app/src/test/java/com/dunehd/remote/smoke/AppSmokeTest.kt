package com.dunehd.remote.smoke

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.TrackKind
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.RemoteViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * 冒烟测试：从首次启动发现设备、连接、按键、工具、唤醒、WebSocket 刷新到断开的完整核心链路。
 * 使用 Fake 依赖在 JVM 验证 ViewModel 编排，不依赖真机。
 */
@OptIn(ExperimentalCoroutinesApi::class)
class AppSmokeTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun `end to end core flow`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val store = FakeSettingsStore(DeviceConfig(host = ""))
        val discovery = FakeDeviceDiscovery(
            results = listOf(DiscoveredDevice("Kodi (CoreELEC)", "192.168.1.50", 8080))
        )
        val waker = FakeDeviceWaker()
        val viewModel = RemoteViewModel(repo, store, discovery, waker)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.showConnectionDialog)

        viewModel.startDiscovery()
        advanceUntilIdle()
        assertEquals(1, viewModel.uiState.value.discoveredDevices.size)

        viewModel.selectDiscoveredDevice(viewModel.uiState.value.discoveredDevices.first())
        viewModel.saveAndConnect()
        advanceUntilIdle()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)

        viewModel.sendAction(RemoteAction.SELECT)
        advanceUntilIdle()
        assertEquals(listOf(RemoteAction.SELECT), repo.actions)

        viewModel.openTextDialog()
        viewModel.updateTextDraft("hello")
        viewModel.sendText()
        advanceUntilIdle()
        assertEquals(listOf("hello"), repo.sentTexts)

        viewModel.openTracks(TrackKind.AUDIO)
        advanceUntilIdle()
        viewModel.selectAudioTrack(2)
        advanceUntilIdle()
        assertEquals(listOf(1 to 2), repo.audioStreamCalls)

        viewModel.openPlaylist()
        advanceUntilIdle()
        viewModel.playPlaylistItem(0)
        advanceUntilIdle()
        assertEquals(listOf(1 to 0), repo.playlistCalls)

        viewModel.updateDraft(viewModel.uiState.value.draft.copy(macAddress = "AA:BB:CC:DD:EE:FF"))
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.wakeActiveDevice()
        advanceUntilIdle()
        assertEquals(listOf("AA:BB:CC:DD:EE:FF"), waker.wokenMacs)

        viewModel.onAppForeground()
        runCurrent()
        val fetchesBeforeEvent = repo.fetchCount
        repo.events.tryEmit(Unit)
        runCurrent()
        assertTrue(repo.fetchCount > fetchesBeforeEvent)

        viewModel.disconnect()
        runCurrent()
        assertEquals(ConnectionStatus.DISCONNECTED, viewModel.uiState.value.connectionStatus)
        assertFalse(viewModel.uiState.value.showConnectionDialog)
        viewModel.onAppBackground()
    }
}
