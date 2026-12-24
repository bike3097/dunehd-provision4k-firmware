package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlaybackStreamInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.resolveVideoCodec
import com.dunehd.remote.data.model.resolveVideoFps
import com.dunehd.remote.data.model.resolveVideoResolution
import com.dunehd.remote.data.remote.CoreElecInfoLabels
import com.dunehd.remote.data.remote.KodiMediaParser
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
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CoreElecAdaptationTest {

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
    fun `remote action keys match kodi action translator and coreelec kodi-remote`() {
        assertEquals("up", RemoteAction.UP.action)
        assertEquals("select", RemoteAction.SELECT.action)
        assertEquals("back", RemoteAction.BACK.action)
        assertEquals("contextmenu", RemoteAction.MENU.action)
        assertEquals("info", RemoteAction.INFO.action)
        assertEquals("codecinfo", RemoteAction.CODEC_INFO.action)
        assertEquals("playpause", RemoteAction.PLAY_PAUSE.action)
        assertEquals("skipprevious", RemoteAction.PREVIOUS.action)
        assertEquals("skipnext", RemoteAction.NEXT.action)
        assertEquals("volumeup", RemoteAction.VOLUME_UP.action)
        assertEquals("volumedown", RemoteAction.VOLUME_DOWN.action)
    }

    @Test
    fun `parses coreelec dialog player process info labels`() {
        val labels = CoreElecInfoLabels.ALL_LABELS.associateWith { "" }.toMutableMap()
        labels.putAll(
            mapOf(
                CoreElecInfoLabels.CPU_USAGE to "37%",
                CoreElecInfoLabels.CPU_TEMPERATURE to "48.5°C",
                CoreElecInfoLabels.CPU_FREQUENCY to "1800 MHz",
                CoreElecInfoLabels.MEMORY_USED to "1536 MB",
                CoreElecInfoLabels.MEMORY_TOTAL to "4096 MB",
                CoreElecInfoLabels.MEMORY_USED_PERCENT to "37.5",
                CoreElecInfoLabels.SYSTEM_FPS to "23.976",
                CoreElecInfoLabels.CACHE_LEVEL to "98",
                CoreElecInfoLabels.VIDEO_DECODER to "hevc",
                CoreElecInfoLabels.VIDEO_HW_DECODER to "true",
                CoreElecInfoLabels.AML_PIXEL_FORMAT to "NV12",
                CoreElecInfoLabels.PIXEL_FORMAT to "YUV420P",
                CoreElecInfoLabels.DEINTERLACE_METHOD to "hardware",
                CoreElecInfoLabels.VIDEO_WIDTH to "3840",
                CoreElecInfoLabels.VIDEO_HEIGHT to "2160",
                CoreElecInfoLabels.VIDEO_SCAN_TYPE to "p",
                CoreElecInfoLabels.VIDEO_FPS to "23.976",
                CoreElecInfoLabels.VIDEO_BITRATE to "62.5",
                CoreElecInfoLabels.VIDEO_DAR to "16:9",
                CoreElecInfoLabels.EOFT_GAMUT to "DV",
                CoreElecInfoLabels.VIDEO_HDR_TYPE to "dolby vision",
                CoreElecInfoLabels.VIDEO_SOURCE_HDR_TYPE to "HDR10",
                CoreElecInfoLabels.DOVI_VERSION_MAJOR to "1",
                CoreElecInfoLabels.DOVI_VERSION_MINOR to "0",
                CoreElecInfoLabels.DOVI_PROFILE to "8",
                CoreElecInfoLabels.DOVI_LEVEL to "6",
                CoreElecInfoLabels.AUDIO_DECODER to "truehd",
                CoreElecInfoLabels.AUDIO_BITS_PER_SAMPLE to "24",
                CoreElecInfoLabels.AUDIO_SAMPLE_RATE to "48000",
                CoreElecInfoLabels.AUDIO_BITRATE to "3840",
                CoreElecInfoLabels.AUDIO_LIVE_BITRATE to "3200",
                CoreElecInfoLabels.AUDIO_LANGUAGE to "chi",
                CoreElecInfoLabels.SUBTITLE_LANGUAGE to "eng",
                CoreElecInfoLabels.SUBTITLE_ENABLED to "true",
                CoreElecInfoLabels.VIDEO_QUEUE_LEVEL to "85",
                CoreElecInfoLabels.AUDIO_QUEUE_LEVEL to "91"
            )
        )

        val info = KodiMediaParser.parseMonitorInfo(labels)

        assertEquals("37%", info.cpuUsage)
        assertEquals("48.5°C", info.cpuTemperature)
        assertEquals("1800 MHz", info.cpuFrequency)
        assertEquals("1536 MB", info.memoryUsed)
        assertEquals("4096 MB", info.memoryTotal)
        assertEquals("37.5", info.memoryUsedPercent)
        assertEquals("23.976", info.systemFps)
        assertEquals("98", info.cacheLevel)
        assertEquals("hevc", info.videoDecoder)
        assertTrue(info.videoHardwareDecoder)
        assertEquals("NV12", info.pixelFormat)
        assertEquals("hardware", info.deinterlaceMethod)
        assertEquals("3840×2160p", info.resolution)
        assertEquals("62.5", info.videoBitrate)
        assertEquals("DV", info.eoftGamut)
        assertEquals("dolby vision", info.videoHdrType)
        assertEquals("HDR10", info.videoSourceHdrType)
        assertEquals("1.0", info.doviVersion)
        assertEquals("8", info.doviProfile)
        assertEquals("6", info.doviLevel)
        assertEquals("truehd", info.audioDecoder)
        assertEquals("24", info.audioBitsPerSample)
        assertEquals("48000", info.audioSampleRate)
        assertEquals("3840", info.audioBitrate)
        assertEquals("chi", info.audioLanguage)
        assertEquals("eng", info.subtitleLanguage)
        assertTrue(info.subtitleEnabled)
        assertEquals("85", info.videoQueueLevel)
        assertEquals("91", info.audioQueueLevel)
        assertTrue(info.hasProcessData)
        assertTrue(info.hasSystemData)
    }

    @Test
    fun `non dolby vision zero placeholders are normalized to empty`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(
                CoreElecInfoLabels.DOVI_VERSION_MAJOR to "0",
                CoreElecInfoLabels.DOVI_VERSION_MINOR to "0",
                CoreElecInfoLabels.DOVI_PROFILE to "0",
                CoreElecInfoLabels.DOVI_LEVEL to "0"
            )
        )

        assertEquals("", info.doviVersion)
        assertEquals("", info.doviProfile)
        assertEquals("", info.doviLevel)
        assertFalse(info.hasDoviData)
    }

    @Test
    fun `dolby vision metadata keeps real profile and hides partial zero fields`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(
                CoreElecInfoLabels.DOVI_VERSION_MAJOR to "1",
                CoreElecInfoLabels.DOVI_VERSION_MINOR to "0",
                CoreElecInfoLabels.DOVI_PROFILE to "7",
                CoreElecInfoLabels.DOVI_LEVEL to "0"
            )
        )

        assertEquals("1.0", info.doviVersion)
        assertEquals("7", info.doviProfile)
        assertEquals("", info.doviLevel)
        assertTrue(info.hasDoviData)
    }

    @Test
    fun `amlogic decoder name is treated as hardware when hw flag is empty`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(
                CoreElecInfoLabels.VIDEO_DECODER to "am-h265",
                CoreElecInfoLabels.VIDEO_HW_DECODER to ""
            )
        )

        assertEquals("am-h265", info.videoDecoder)
        assertTrue(info.videoHardwareDecoder)
    }

    @Test
    fun `ffmpeg decoder names remain software without hardware flag`() {
        val ff = KodiMediaParser.parseMonitorInfo(
            mapOf(CoreElecInfoLabels.VIDEO_DECODER to "ff-h265")
        )
        val generic = KodiMediaParser.parseMonitorInfo(
            mapOf(CoreElecInfoLabels.VIDEO_DECODER to "hevc", CoreElecInfoLabels.VIDEO_HW_DECODER to "false")
        )

        assertFalse(ff.videoHardwareDecoder)
        assertFalse(generic.videoHardwareDecoder)
    }

    @Test
    fun `hardware decoder flag true keeps generic decoder as hardware`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(CoreElecInfoLabels.VIDEO_DECODER to "hevc", CoreElecInfoLabels.VIDEO_HW_DECODER to "true")
        )

        assertTrue(info.videoHardwareDecoder)
    }

    @Test
    fun `monitor info falls back to standard pixel format and live audio bitrate`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(
                CoreElecInfoLabels.PIXEL_FORMAT to "YUV420P",
                CoreElecInfoLabels.AUDIO_LIVE_BITRATE to "1536",
                CoreElecInfoLabels.VIDEO_HW_DECODER to "false",
                CoreElecInfoLabels.SUBTITLE_ENABLED to "false"
            )
        )

        assertEquals("YUV420P", info.pixelFormat)
        assertEquals("1536", info.audioBitrate)
        assertFalse(info.videoHardwareDecoder)
        assertFalse(info.subtitleEnabled)
        assertTrue(info.hasProcessData)
    }

    @Test
    fun `parses stream info fallback from current video stream when streamdetails missing`() {
        val item = JSONObject().put(
            "streamdetails",
            JSONObject().put("video", JSONArray())
        )
        val props = JSONObject().put(
            "currentvideostream",
            JSONObject().put("codec", "h264").put("width", 1920).put("height", 1080)
        )

        val info = KodiMediaParser.parseStreamInfo(item, props)

        assertEquals("H264", info.videoCodec)
        assertEquals("1920×1080", info.resolution)
    }

    @Test
    fun `streamdetails video still takes priority over current video stream`() {
        val item = JSONObject().put(
            "streamdetails",
            JSONObject().put(
                "video",
                JSONArray().put(
                    JSONObject().put("codec", "hevc").put("width", 3840)
                        .put("height", 2160).put("fps", 23.976)
                )
            )
        )
        val props = JSONObject().put(
            "currentvideostream",
            JSONObject().put("codec", "h264").put("width", 1920).put("height", 1080)
        )

        val info = KodiMediaParser.parseStreamInfo(item, props)

        assertEquals("HEVC", info.videoCodec)
        assertEquals("3840×2160", info.resolution)
        assertEquals(23.976, info.videoFps, 0.0001)
    }

    @Test
    fun `monitor info parses video codec label and normalizes coreelec dimensions`() {
        val info = KodiMediaParser.parseMonitorInfo(
            mapOf(
                CoreElecInfoLabels.VIDEO_CODEC to "h264",
                CoreElecInfoLabels.VIDEO_WIDTH to "1,920",
                CoreElecInfoLabels.VIDEO_HEIGHT to "1,080",
                CoreElecInfoLabels.VIDEO_SCAN_TYPE to "p",
                CoreElecInfoLabels.VIDEO_FPS to "23.976"
            )
        )

        assertEquals("h264", info.videoCodec)
        assertEquals("1920×1080p", info.resolution)
        assertTrue(CoreElecInfoLabels.ALL_LABELS.contains(CoreElecInfoLabels.VIDEO_CODEC))
    }

    @Test
    fun `media info resolves missing stream fields from monitor labels`() {
        val emptyStream = PlaybackStreamInfo()
        val monitor = MonitorInfo(
            videoCodec = "h264",
            videoDecoder = "AM-H264",
            videoWidth = "1,920",
            videoHeight = "1,080",
            videoScanType = "p",
            videoFps = "23.976"
        )

        assertEquals("H264", resolveVideoCodec(emptyStream, monitor))
        assertEquals("1920×1080p", resolveVideoResolution(emptyStream, monitor))
        assertEquals(23.976, resolveVideoFps(emptyStream, monitor), 0.0001)

        val fullStream = PlaybackStreamInfo(
            videoCodec = "hevc",
            videoWidth = 3840,
            videoHeight = 2160,
            videoFps = 60.0
        )
        assertEquals("HEVC", resolveVideoCodec(fullStream, monitor))
        assertEquals("3840×2160", resolveVideoResolution(fullStream, monitor))
        assertEquals(60.0, resolveVideoFps(fullStream, monitor), 0.0001)
        assertEquals("DTSHD_MA", MonitorInfo(audioDecoder = "dtshd_ma").audioDecoder.uppercase())
    }

    @Test
    fun `codec info key refreshes monitor info from coreelec labels`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.snapshot = PlayerSnapshot(
            active = true,
            mediaType = "video",
            title = "Movie",
            isPlaying = true
        )
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        viewModel.setMonitorPageVisible(true)
        advanceUntilIdle()

        viewModel.sendAction(RemoteAction.CODEC_INFO)
        advanceUntilIdle()

        assertEquals(listOf(RemoteAction.CODEC_INFO), repo.actions)
        assertTrue(repo.monitorFetchCount >= 1)
        assertTrue(viewModel.uiState.value.player.active)
        assertEquals("23%", viewModel.uiState.value.monitorInfo.cpuUsage)
        assertEquals("hevc", viewModel.uiState.value.monitorInfo.videoDecoder)
    }

    @Test
    fun `monitor info failure keeps playback snapshot and previous labels`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.snapshot = PlayerSnapshot(active = true, mediaType = "video", title = "Movie", isPlaying = true)
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.setMonitorPageVisible(true)
        advanceUntilIdle()

        viewModel.sendAction(RemoteAction.CODEC_INFO)
        advanceUntilIdle()
        val previous = viewModel.uiState.value.monitorInfo

        repo.failMonitorInfo = true
        repo.monitorInfo = previous.copy(cpuUsage = "99%")
        viewModel.sendAction(RemoteAction.PLAY_PAUSE)
        advanceUntilIdle()

        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)
        assertTrue(viewModel.uiState.value.player.active)
        assertEquals("23%", viewModel.uiState.value.monitorInfo.cpuUsage)
    }
}
