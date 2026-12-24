package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiMetrics
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.data.model.TinyPpiStatus
import com.dunehd.remote.data.model.TinyPpiUiAction
import com.dunehd.remote.data.remote.TinyPpiClient
import com.dunehd.remote.data.remote.withTinyPpiFallback
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.RemoteViewModel
import com.dunehd.remote.ui.remote.UiText
import com.dunehd.remote.ui.remote.normalizedTinyPpi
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class TinyPpiAdaptationTest {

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
        repo: FakeRemoteRepository,
        store: FakeSettingsStore
    ): RemoteViewModel = RemoteViewModel(repo, store, FakeDeviceDiscovery(), FakeDeviceWaker())

    @Test
    fun `tinyppi metrics override info labels and keep fallback fields`() {
        val labels = MonitorInfo(
            cpuUsage = "20%",
            cpuTemperature = "42°C",
            memoryUsedPercent = "30%",
            cacheLevel = "90",
            systemFps = "24.00",
            videoDecoder = "hevc"
        )
        val tiny = TinyPpiSnapshot(
            playing = true,
            metrics = TinyPpiMetrics(cpu = "37.5", cpuTemp = "48.5", memory = "41", cache = "98", fpsOut = "23.976")
        )

        val merged = labels.withTinyPpiFallback(tiny)

        assertEquals("37.5", merged.cpuUsage)
        assertEquals("48.5°C", merged.cpuTemperature)
        assertEquals("41", merged.memoryUsedPercent)
        assertEquals("98", merged.cacheLevel)
        assertEquals("23.976", merged.systemFps)
        assertEquals("hevc", merged.videoDecoder)
    }

    @Test
    fun `tinyppi failure keeps info labels and marks fallback status`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.snapshot = PlayerSnapshot(active = true, mediaType = "video", title = "Movie", isPlaying = true)
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")).apply {
            tinyPpiConfig = TinyPpiConfig(enabled = true, port = 8099, token = "abcd1234")
        }
        val viewModel = createViewModel(repo, store)
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.setMonitorPageVisible(true)
        advanceUntilIdle()

        viewModel.sendAction(RemoteAction.CODEC_INFO)
        advanceUntilIdle()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertEquals(TinyPpiStatus.CONNECTED, viewModel.uiState.value.tinyPpiStatus)
        assertTrue(viewModel.uiState.value.tinyPpiInfo != null)
        assertEquals("23%", viewModel.uiState.value.monitorInfo.cpuUsage)

        repo.failTinyPpi = true
        viewModel.sendAction(RemoteAction.PLAY_PAUSE)
        advanceUntilIdle()

        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertEquals(TinyPpiStatus.UNAVAILABLE, viewModel.uiState.value.tinyPpiStatus)
        assertNull(viewModel.uiState.value.tinyPpiInfo)
        assertEquals("23%", viewModel.uiState.value.monitorInfo.cpuUsage)
        assertEquals("hevc", viewModel.uiState.value.monitorInfo.videoDecoder)
    }

    @Test
    fun `tinyppi settings action tests and persists config`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = createViewModel(repo, store)
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()

        viewModel.onTinyPpiAction(TinyPpiUiAction.Open)
        assertTrue(viewModel.uiState.value.showTinyPpiDialog)
        viewModel.onTinyPpiAction(
            TinyPpiUiAction.UpdateDraft(TinyPpiConfig(enabled = true, port = 8099, token = "abcd1234"))
        )
        viewModel.onTinyPpiAction(TinyPpiUiAction.Test)
        advanceUntilIdle()
        assertEquals(1, repo.tinyPpiTestCount)
        assertEquals(
            UiText.Resource(R.string.toast_tinyppi_connected, listOf("2.7.6")),
            viewModel.uiState.value.tinyPpiTestMessage
        )

        viewModel.onTinyPpiAction(TinyPpiUiAction.Save)
        advanceUntilIdle()
        assertEquals(1, store.tinyPpiSaveCount)
        assertTrue(store.tinyPpiConfig.enabled)
        assertEquals(8099, store.tinyPpiConfig.port)
        assertEquals("ABCD1234", store.tinyPpiConfig.token)
        assertFalse(viewModel.uiState.value.showTinyPpiDialog)
        viewModel.setMonitorPageVisible(true)
        viewModel.sendAction(RemoteAction.INFO)
        advanceUntilIdle()
        assertEquals(TinyPpiStatus.CONNECTED, viewModel.uiState.value.tinyPpiStatus)
    }


    @Test
    fun `tinyppi token normalize uppercase and dashboard url use device host`() {
        val normalized = TinyPpiConfig(enabled = true, port = 0, token = " abcd1234 ").normalizedTinyPpi()
        assertEquals(8099, normalized.port)
        assertEquals("ABCD1234", normalized.token)
        assertEquals("http://192.168.1.13:8099/", TinyPpiClient.dashboardUrl("http://192.168.1.13:8080/foo", 8099))
        assertEquals("", TinyPpiClient.dashboardUrl("", 8099))
    }

    @Test
    fun `tinyppi rejects invalid port before saving`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = createViewModel(repo, store)
        advanceUntilIdle()

        viewModel.onTinyPpiAction(TinyPpiUiAction.Open)
        viewModel.onTinyPpiAction(TinyPpiUiAction.UpdateDraft(TinyPpiConfig(enabled = true, port = 70000)))
        viewModel.onTinyPpiAction(TinyPpiUiAction.Save)
        advanceUntilIdle()

        assertEquals(0, store.tinyPpiSaveCount)
        assertEquals(UiText.Resource(R.string.error_tinyppi_port_range), viewModel.uiState.value.tinyPpiDialogError)
        assertTrue(viewModel.uiState.value.showTinyPpiDialog)
    }
}
