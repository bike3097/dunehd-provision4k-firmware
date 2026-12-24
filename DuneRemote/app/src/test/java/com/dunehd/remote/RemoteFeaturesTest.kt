package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.TrackKind
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.RemoteViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RemoteFeaturesTest {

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
        store: FakeSettingsStore = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
        discovery: FakeDeviceDiscovery = FakeDeviceDiscovery(),
        waker: FakeDeviceWaker = FakeDeviceWaker()
    ): RemoteViewModel = RemoteViewModel(repo, store, discovery, waker)

    @Test
    fun `multi device select and delete updates active device`() = runTest(dispatcher) {
        val store = FakeSettingsStore(
            initialDevices = listOf(
                DeviceConfig(id = "a", name = "Living", host = "192.168.1.10"),
                DeviceConfig(id = "b", name = "Bedroom", host = "192.168.1.11")
            )
        )
        val viewModel = createViewModel(store = store)
        advanceUntilIdle()
        assertEquals(2, viewModel.uiState.value.savedDevices.size)
        assertEquals("a", viewModel.uiState.value.config.id)

        viewModel.selectDevice("b")
        advanceUntilIdle()
        assertEquals("b", viewModel.uiState.value.config.id)
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertEquals("b", store.saved.id)

        viewModel.deleteDevice("b")
        advanceUntilIdle()
        assertEquals("a", viewModel.uiState.value.config.id)
        assertEquals(1, viewModel.uiState.value.savedDevices.size)
        assertEquals(ConnectionStatus.DISCONNECTED, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun `discovery lists devices and fills draft`() = runTest(dispatcher) {
        val discovery = FakeDeviceDiscovery(
            results = listOf(DiscoveredDevice("Kodi (CoreELEC)", "192.168.1.50", 8080))
        )
        val store = FakeSettingsStore(DeviceConfig(host = ""))
        val viewModel = createViewModel(store = store, discovery = discovery)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.showConnectionDialog)

        viewModel.startDiscovery()
        advanceUntilIdle()
        assertEquals(1, viewModel.uiState.value.discoveredDevices.size)
        assertFalse(viewModel.uiState.value.isDiscovering)

        viewModel.selectDiscoveredDevice(viewModel.uiState.value.discoveredDevices.first())
        assertEquals("192.168.1.50", viewModel.uiState.value.draft.host)
        assertEquals("Kodi (CoreELEC)", viewModel.uiState.value.draft.name)
    }

    @Test
    fun `wake device sends stored mac`() = runTest(dispatcher) {
        val waker = FakeDeviceWaker()
        val store = FakeSettingsStore(DeviceConfig(id = "a", host = "192.168.1.13", macAddress = "AA:BB:CC:DD:EE:FF"))
        val viewModel = createViewModel(store = store, waker = waker)
        advanceUntilIdle()

        viewModel.wakeDevice("a")
        advanceUntilIdle()
        assertEquals(listOf("AA:BB:CC:DD:EE:FF"), waker.wokenMacs)
    }

    @Test
    fun `text input and tool dialogs call kodi rpc`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = createViewModel(repo = repo)
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)

        viewModel.openTextDialog()
        viewModel.updateTextDraft("hello kodi")
        viewModel.sendText()
        advanceUntilIdle()
        assertEquals(listOf("hello kodi"), repo.sentTexts)
        assertFalse(viewModel.uiState.value.showTextDialog)

        viewModel.openTracks(TrackKind.AUDIO)
        advanceUntilIdle()
        assertEquals(TrackKind.AUDIO, viewModel.uiState.value.trackKind)
        viewModel.selectAudioTrack(2)
        advanceUntilIdle()
        assertEquals(listOf(1 to 2), repo.audioStreamCalls)
        assertNull(viewModel.uiState.value.trackKind)

        viewModel.openTracks(TrackKind.SUBTITLE)
        advanceUntilIdle()
        viewModel.selectSubtitleTrack(null)
        advanceUntilIdle()
        assertEquals(listOf(1 to null), repo.subtitleCalls)

        viewModel.openPlaylist()
        advanceUntilIdle()
        assertEquals(1, viewModel.uiState.value.playlist?.items?.size)
        viewModel.playPlaylistItem(0)
        viewModel.playPlaylistItem(0)
        advanceUntilIdle()
        assertEquals(listOf(1 to 0), repo.playlistCalls)
        assertFalse(viewModel.uiState.value.showPlaylistDialog)
    }

    @Test
    fun `poll failure triggers reconnect and restores connection`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = createViewModel(repo = repo)
        try {
            advanceUntilIdle()
            viewModel.saveAndConnect()
            advanceUntilIdle()

            viewModel.onAppForeground()
            runCurrent()
            repo.failPoll = true
            // 空闲态轮询间隔为 3s；连续两次失败后才进入重连。
            advanceTimeBy(3_000L)
            runCurrent()
            advanceTimeBy(3_000L)
            runCurrent()
            assertEquals(ConnectionStatus.RECONNECTING, viewModel.uiState.value.connectionStatus)
            assertTrue(repo.fetchCount >= 3)

            repo.failPoll = false
            advanceTimeBy(1_000L)
            runCurrent()
            assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        } finally {
            viewModel.onAppBackground()
        }
    }
}
