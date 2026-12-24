package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.remote.EmbyException
import com.dunehd.remote.data.remote.EmbyImageUrl
import com.dunehd.remote.data.remote.EmbyParser
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeEmbyRepository
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.EmbyUiAction
import com.dunehd.remote.ui.remote.RemoteViewModel
import com.dunehd.remote.ui.remote.UiText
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class EmbyFeatureTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun embyConfig() = EmbyConfig(
        serverUrl = "http://192.168.1.10:8096/emby/",
        username = "alice",
        accessToken = "token-abc",
        userId = "user-1",
        deviceId = "device-1"
    )

    @Test
    fun `normalizes server urls and validates endpoints`() {
        assertEquals("http://192.168.1.10:8096/emby", embyConfig().baseUrl)
        assertEquals("http://host:8096", EmbyConfig.normalizeServerUrl("host:8096/"))
        assertTrue(EmbyConfig.isValidServerUrl("https://emby.example.com"))
        assertFalse(EmbyConfig.isValidServerUrl(""))
        assertFalse(EmbyConfig.isValidServerUrl("ftp://host"))
        assertTrue(embyConfig().isLoggedIn)
        assertFalse(EmbyConfig(serverUrl = "http://host", username = "alice").isLoggedIn)
    }

    @Test
    fun `parses auth views items and scans state`() {
        val config = embyConfig()
        val auth = EmbyParser.parseAuth(
            JSONObject()
                .put("AccessToken", "tok")
                .put("User", JSONObject().put("Id", "u1").put("Name", "Alice"))
        )
        assertNotNull(auth)
        assertEquals("tok", auth?.accessToken)
        assertEquals("u1", auth?.userId)

        val views = EmbyParser.parseViews(
            JSONObject().put(
                "Items",
                JSONArray().put(
                    JSONObject()
                        .put("Id", "lib1")
                        .put("Name", "电影")
                        .put("CollectionType", "movies")
                        .put("ImageTags", JSONObject().put("Primary", "ptag"))
                        .put("BackdropImageTags", JSONArray().put("btag"))
                )
            ),
            config
        )
        assertEquals(1, views.size)
        assertEquals("电影", views[0].name)
        assertEquals(
            "http://192.168.1.10:8096/emby/Items/lib1/Images/Primary?maxWidth=600&tag=ptag",
            views[0].posterUrl
        )
        assertEquals(
            "http://192.168.1.10:8096/emby/Items/lib1/Images/Backdrop?maxWidth=1600&tag=btag",
            views[0].backdropUrl
        )

        val episodeJson = JSONObject()
            .put("Id", "ep1")
            .put("Type", "Episode")
            .put("Name", "第一集")
            .put("SeriesName", "测试剧集")
            .put("SeriesId", "series1")
            .put("SeriesPrimaryImageTag", "stag")
            .put("ParentIndexNumber", 1)
            .put("IndexNumber", 2)
            .put("RunTimeTicks", 27_000_000_000L)
            .put(
                "UserData",
                JSONObject().put("Played", true).put("PlaybackPositionTicks", 1_200_000_000L)
                    .put("IsFavorite", true)
            )
        val page = EmbyParser.parseItemsPage(
            JSONObject()
                .put("TotalRecordCount", 45)
                .put("Items", JSONArray().put(episodeJson)),
            config,
            start = 30
        )
        assertEquals(45, page.total)
        assertTrue(page.hasMore)
        val episode = page.items.single()
        assertEquals("S01E02", episode.subtitle)
        assertEquals("series1", episode.seriesId)
        assertEquals(45, episode.runtimeMinutes)
        assertTrue(episode.played)
        assertTrue(episode.favorite)
        assertTrue(episode.isEpisode)
        assertEquals(
            "http://192.168.1.10:8096/emby/Items/series1/Images/Primary?maxWidth=480&tag=stag",
            episode.posterUrl
        )

    }

    @Test
    fun `parses item detail cast media streams and scan state`() {
        val config = embyConfig()
        val detail = EmbyParser.parseItemDetail(
            JSONObject()
                .put("Id", "movie1")
                .put("Type", "Movie")
                .put("Name", "测试电影")
                .put("OriginalTitle", "Test Movie")
                .put("ProductionYear", 2026)
                .put("CommunityRating", 7.8)
                .put("OfficialRating", "PG-13")
                .put("RunTimeTicks", 72_000_000_000L)
                .put("Overview", "剧情简介")
                .put("Genres", JSONArray().put("动作").put("剧情"))
                .put("Taglines", JSONArray().put("台词"))
                .put("BackdropImageTags", JSONArray().put("bd1"))
                .put(
                    "People",
                    JSONArray()
                        .put(
                            JSONObject().put("Id", "p1").put("Name", "演员甲").put("Role", "主角")
                                .put("Type", "Actor").put("PrimaryImageTag", "face")
                        )
                        .put(JSONObject().put("Name", "导演乙").put("Type", "Director"))
                )
                .put("Studios", JSONArray().put(JSONObject().put("Name", "测试影业")))
                .put(
                    "MediaSources",
                    JSONArray().put(
                        JSONObject()
                            .put("Id", "src1")
                            .put("Path", "/media/movies/test.mkv")
                            .put("Container", "mkv")
                            .put("Bitrate", 12_000_000L)
                            .put(
                                "MediaStreams",
                                JSONArray()
                                    .put(
                                        JSONObject().put("Type", "Video").put("Codec", "hevc")
                                            .put("Width", 1920).put("Height", 1080)
                                    )
                                    .put(
                                        JSONObject().put("Type", "Audio").put("Codec", "dts")
                                            .put("Channels", 6)
                                    )
                            )
                    )
                ),
            config
        )
        assertEquals("测试电影", detail.item.title)
        assertEquals(120, detail.item.runtimeMinutes)
        assertEquals(7.8, detail.item.rating ?: 0.0, 0.001)
        assertEquals("PG-13", detail.item.officialRating)
        assertEquals(listOf("动作", "剧情"), detail.item.genres)
        assertEquals("/media/movies/test.mkv", detail.displayPath)
        assertEquals("mkv", detail.item.container)
        assertEquals("1080P", detail.primarySource?.resolution)
        assertEquals("hevc", detail.primarySource?.videoCodec)
        assertEquals("dts", detail.primarySource?.audioCodec)
        assertEquals(6, detail.primarySource?.audioChannels)
        assertEquals(listOf("演员甲"), detail.cast.map { it.name })
        assertEquals("http://192.168.1.10:8096/emby/Items/p1/Images/Primary?maxWidth=200&tag=face", detail.cast[0].imageUrl)
        assertEquals(listOf("导演乙"), detail.directors)
        assertEquals(listOf("测试影业"), detail.studios)
        assertEquals(listOf("台词"), detail.taglines)

        val scan = EmbyParser.parseScanState(
            JSONArray().put(
                JSONObject()
                    .put("Key", "RefreshLibrary")
                    .put("State", "Running")
                    .put("CurrentProgressPercentage", 42.6)
            )
        )
        assertTrue(scan.isRunning)
        assertEquals(42, scan.progress)
        assertFalse(EmbyParser.parseScanState(JSONArray()).isRunning)
    }

    @Test
    fun `attaches token only to same emby origin`() {
        assertTrue(
            EmbyImageUrl.shouldAttachToken(
                "http://192.168.1.10:8096/emby",
                "http://192.168.1.10:8096/emby/Items/1/Images/Primary"
            )
        )
        assertFalse(
            EmbyImageUrl.shouldAttachToken(
                "http://192.168.1.10:8096",
                "http://evil.example:8096/Items/1/Images/Primary"
            )
        )
        assertFalse(
            EmbyImageUrl.shouldAttachToken(
                "https://192.168.1.10:8096",
                "http://192.168.1.10:8096/Items/1/Images/Primary"
            )
        )
        assertEquals(
            "http://host:8096/Items/a%20b/Images/Primary?maxWidth=480",
            EmbyImageUrl.build("http://host:8096/", "a b", "Primary", "", 480)
        )
    }

    @Test
    fun `login browse detail favorite play scan and logout flow`() = runTest(dispatcher) {
        val remote = FakeRemoteRepository()
        val emby = FakeEmbyRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = RemoteViewModel(remote, store, FakeDeviceDiscovery(), FakeDeviceWaker(), emby)
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        assertEquals(ConnectionStatus.CONNECTED, viewModel.uiState.value.connectionStatus)

        viewModel.onEmbyAction(EmbyUiAction.OpenLogin)
        viewModel.onEmbyAction(
            EmbyUiAction.UpdateDraft(
                EmbyConfig(serverUrl = "192.168.1.10:8096/", username = "alice", password = "secret")
            )
        )
        viewModel.onEmbyAction(EmbyUiAction.Login)
        advanceUntilIdle()
        val loggedIn = viewModel.uiState.value.emby
        assertTrue(loggedIn.connected)
        assertFalse(loggedIn.showLoginDialog)
        assertEquals(1, emby.authCount)
        assertEquals("测试 Emby", loggedIn.config.serverName)
        assertEquals("token-123", store.embyConfig.accessToken)
        assertEquals("secret", store.embyConfig.password)
        assertEquals("http://192.168.1.10:8096", store.embyConfig.serverUrl)
        assertEquals(listOf("电影"), loggedIn.libraries.map { it.name })

        viewModel.onEmbyAction(EmbyUiAction.OpenLibrary(loggedIn.libraries.single()))
        advanceUntilIdle()
        val folder = viewModel.uiState.value.emby
        assertEquals(listOf("lib1"), folder.path.map { it.id })
        assertEquals(2, folder.items.size)
        val pageCall = emby.itemRequests.last()
        assertEquals("lib1", pageCall.parentId)
        assertEquals("Movie", pageCall.includeItemTypes)
        assertTrue(pageCall.recursive)

        viewModel.onEmbyAction(EmbyUiAction.OpenItem(folder.items[0]))
        advanceUntilIdle()
        val detail = viewModel.uiState.value.emby
        assertEquals("movie1", detail.detail?.item?.id)
        assertEquals("/media/movies/test.mkv", detail.detail?.displayPath)
        assertFalse(detail.detailLoading)

        viewModel.onEmbyAction(EmbyUiAction.ToggleFavorite)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.emby.detail?.item?.favorite == true)
        assertEquals(listOf("movie1" to true), emby.favoriteCalls)

        viewModel.onEmbyAction(EmbyUiAction.PlayDetail)
        viewModel.onEmbyAction(EmbyUiAction.PlayDetail)
        advanceUntilIdle()
        assertEquals(listOf("movie1"), emby.resolvedItems)
        assertEquals(listOf(emby.streamUrl), remote.playedStreams)
        assertFalse(viewModel.uiState.value.emby.detailPlaying)

        viewModel.onEmbyAction(EmbyUiAction.Back)
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.emby.detail)
        val series = folder.items[1]
        viewModel.onEmbyAction(EmbyUiAction.OpenItem(series))
        advanceUntilIdle()
        assertEquals("Series", viewModel.uiState.value.emby.detail?.item?.type)
        viewModel.onEmbyAction(EmbyUiAction.OpenChildren)
        advanceUntilIdle()
        assertEquals(listOf("lib1", "series1"), viewModel.uiState.value.emby.path.map { it.id })
        val season = viewModel.uiState.value.emby.items.single()
        assertEquals("Season", season.type)

        viewModel.onEmbyAction(EmbyUiAction.OpenItem(season))
        advanceUntilIdle()
        viewModel.onEmbyAction(EmbyUiAction.OpenChildren)
        advanceUntilIdle()
        assertEquals(listOf("lib1", "series1", "season1"), viewModel.uiState.value.emby.path.map { it.id })
        val episode = viewModel.uiState.value.emby.items.single()
        assertEquals("Episode", episode.type)
        viewModel.onEmbyAction(EmbyUiAction.OpenItem(episode))
        advanceUntilIdle()
        viewModel.onEmbyAction(EmbyUiAction.PlayDetail)
        advanceUntilIdle()
        assertEquals("ep1", emby.resolvedItems.last())

        repeat(4) {
            viewModel.onEmbyAction(EmbyUiAction.Back)
            advanceUntilIdle()
        }
        assertTrue(viewModel.uiState.value.emby.path.isEmpty())

        viewModel.onEmbyAction(EmbyUiAction.UpdateSearch("测试"))
        viewModel.onEmbyAction(EmbyUiAction.SubmitSearch)
        advanceUntilIdle()
        val search = viewModel.uiState.value.emby
        assertTrue(search.searchActive)
        assertEquals(1, search.searchItems.size)
        assertEquals("测试", emby.itemRequests.last().searchTerm)
        assertEquals(EmbyItemsRequest.DEFAULT_LIMIT, emby.itemRequests.last().limit)

        viewModel.onEmbyAction(EmbyUiAction.OpenItem(search.searchItems.single()))
        advanceUntilIdle()
        assertNotNull(viewModel.uiState.value.emby.detail)
        viewModel.onEmbyAction(EmbyUiAction.Back)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.emby.searchActive)
        viewModel.onEmbyAction(EmbyUiAction.Back)
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.emby.searchActive)

        viewModel.onEmbyAction(EmbyUiAction.ScanLibrary)
        advanceUntilIdle()
        val scanned = viewModel.uiState.value.emby
        assertEquals(1, emby.refreshCount)
        assertTrue(emby.scanStateCalls >= 1)
        assertFalse(scanned.scanRunning)
        assertEquals(UiText.Resource(R.string.emby_scan_done), scanned.scanMessage)

        viewModel.onEmbyAction(EmbyUiAction.OpenLogin)
        viewModel.onEmbyAction(EmbyUiAction.Logout)
        advanceUntilIdle()
        val loggedOut = viewModel.uiState.value.emby
        assertFalse(loggedOut.connected)
        assertEquals("", store.embyConfig.accessToken)
        assertEquals("", store.embyConfig.password)
        assertEquals("http://192.168.1.10:8096", store.embyConfig.serverUrl)
    }

    @Test
    fun `login validates input and keeps dialog open on failure`() = runTest(dispatcher) {
        val emby = FakeEmbyRepository()
        val viewModel = RemoteViewModel(
            FakeRemoteRepository(),
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker(),
            emby
        )
        advanceUntilIdle()
        viewModel.onEmbyAction(EmbyUiAction.OpenLogin)
        viewModel.onEmbyAction(EmbyUiAction.UpdateDraft(EmbyConfig(serverUrl = "bad url", username = "")))
        viewModel.onEmbyAction(EmbyUiAction.Login)
        advanceUntilIdle()
        assertEquals(UiText.Resource(R.string.error_emby_url_invalid), viewModel.uiState.value.emby.dialogError)
        assertEquals(0, emby.authCount)

        emby.failLogin = EmbyException(R.string.error_emby_unauthorized)
        viewModel.onEmbyAction(
            EmbyUiAction.UpdateDraft(EmbyConfig(serverUrl = "http://host:8096", username = "alice", password = "bad"))
        )
        viewModel.onEmbyAction(EmbyUiAction.Login)
        advanceUntilIdle()
        val state = viewModel.uiState.value.emby
        assertTrue(state.showLoginDialog)
        assertFalse(state.loggingIn)
        assertEquals(UiText.Resource(R.string.error_emby_unauthorized), state.dialogError)
        assertFalse(state.connected)
    }

    @Test
    fun `restores saved emby session and loads libraries on demand`() = runTest(dispatcher) {
        val emby = FakeEmbyRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")).apply {
            embyConfig = EmbyConfig(
                serverUrl = "http://emby.local:8096",
                username = "bob",
                password = "pw",
                accessToken = "saved-token",
                userId = "user-9",
                serverName = "Home Emby",
                deviceId = "dev-9"
            )
        }
        val viewModel = RemoteViewModel(FakeRemoteRepository(), store, FakeDeviceDiscovery(), FakeDeviceWaker(), emby)
        advanceUntilIdle()
        val restored = viewModel.uiState.value.emby
        assertTrue(restored.connected)
        assertEquals("Home Emby", restored.config.serverName)
        assertTrue(restored.libraries.isEmpty())

        viewModel.onEmbyAction(EmbyUiAction.EnsureLoaded)
        advanceUntilIdle()
        assertEquals(1, viewModel.uiState.value.emby.libraries.size)
        assertTrue(viewModel.uiState.value.emby.librariesLoaded)

        viewModel.onEmbyAction(EmbyUiAction.EnsureLoaded)
        advanceUntilIdle()
        assertEquals(1, viewModel.uiState.value.emby.libraries.size)
    }
}
