package com.dunehd.remote

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.PvrParser
import com.dunehd.remote.data.model.PvrUiAction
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
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class PvrAndScreenshotTest {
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
    fun `pvr parsers read channels broadcasts and timers`() {
        val channelsRoot = JSONObject().put(
            "result",
            JSONObject().put(
                "channels",
                JSONArray().put(JSONObject().put("channelid", 7).put("label", "CCTV-1").put("channelnumber", "1"))
            )
        )
        val channels = PvrParser.parseChannels(channelsRoot)
        assertEquals(1, channels.size)
        assertEquals("CCTV-1", channels.first().label)

        val broadcastsRoot = JSONObject().put(
            "result",
            JSONObject().put(
                "broadcasts",
                JSONArray().put(
                    JSONObject()
                        .put("broadcastid", 99)
                        .put("title", "新闻联播")
                        .put("starttime", "2026-12-22T19:00:00")
                        .put("endtime", "2026-12-22T19:30:00")
                        .put("hastimer", true)
                )
            )
        )
        val broadcasts = PvrParser.parseBroadcasts(broadcastsRoot, 7)
        assertEquals(99, broadcasts.first().broadcastId)
        assertTrue(broadcasts.first().hasTimer)
        assertEquals("12-22 19:00", PvrParser.formatTime(broadcasts.first().startTime))

        val timersRoot = JSONObject().put(
            "result",
            JSONObject().put(
                "timers",
                JSONArray().put(
                    JSONObject().put("timerid", 5).put("title", "新闻联播").put("starttime", "2026-12-22T19:00:00")
                )
            )
        )
        assertEquals(5, PvrParser.parseTimers(timersRoot).first().timerId)
    }

    @Test
    fun `screenshot sends action when connected`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.takeScreenshot()
        advanceUntilIdle()
        assertEquals(1, repo.screenshotCount)
    }

    @Test
    fun `pvr guide loads channels schedules and deletes timer`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()

        viewModel.onPvrAction(PvrUiAction.Open)
        advanceUntilIdle()
        val opened = viewModel.uiState.value.pvr
        assertTrue(opened.visible)
        assertFalse(opened.loading)
        assertEquals(2, opened.channels.size)
        assertEquals(1, opened.selectedChannelId)
        assertEquals(1, opened.broadcasts.size)

        viewModel.onPvrAction(PvrUiAction.SelectChannel(2))
        advanceUntilIdle()
        assertEquals(2, viewModel.uiState.value.pvr.selectedChannelId)
        assertEquals(2, viewModel.uiState.value.pvr.broadcasts.first().channelId)

        viewModel.onPvrAction(PvrUiAction.AddTimer(10))
        advanceUntilIdle()
        assertEquals(listOf(10), repo.pvrTimerAdds)
        assertEquals(1, viewModel.uiState.value.pvr.timers.size)
        assertFalse(viewModel.uiState.value.pvr.busy)

        viewModel.onPvrAction(PvrUiAction.DeleteTimer(110))
        advanceUntilIdle()
        assertEquals(listOf(110), repo.pvrTimerDeletes)
        assertTrue(viewModel.uiState.value.pvr.timers.isEmpty())

        viewModel.onPvrAction(PvrUiAction.Dismiss)
        assertFalse(viewModel.uiState.value.pvr.visible)
    }

    @Test
    fun `pvr failure surfaces error and closes cleanly`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.failPvr = true
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.onPvrAction(PvrUiAction.Open)
        advanceUntilIdle()
        assertNotNull(viewModel.uiState.value.pvr.error)
        assertFalse(viewModel.uiState.value.pvr.loading)
        viewModel.onPvrAction(PvrUiAction.Dismiss)
        assertFalse(viewModel.uiState.value.pvr.visible)
    }
}
