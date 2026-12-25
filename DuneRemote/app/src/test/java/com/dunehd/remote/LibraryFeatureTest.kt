package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryCategory
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.LibraryRequest
import com.dunehd.remote.data.remote.KodiImageUrl
import com.dunehd.remote.data.remote.KodiLibraryParser
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.LibraryUiAction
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
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class LibraryFeatureTest {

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
    fun `parses movies with art thumbnail limits and year`() {
        val result = JSONObject()
            .put("limits", JSONObject().put("total", 45).put("end", 30))
            .put(
                "movies",
                JSONArray().put(
                    JSONObject()
                        .put("movieid", 7)
                        .put("label", "流浪地球")
                        .put("year", 2019)
                        .put("art", JSONObject().put("poster", "image://poster7/"))
                        .put("thumbnail", "thumb")
                )
            )
        val page = KodiLibraryParser.parseLibraryPage(result, LibraryCategory.MOVIES)
        assertEquals(1, page.items.size)
        assertEquals(7, page.items[0].id)
        assertEquals("流浪地球", page.items[0].title)
        assertEquals("· 2019", page.items[0].subtitle)
        assertEquals("image://poster7/", page.items[0].poster)
        assertEquals(45, page.total)
        assertTrue(page.hasMore)
    }

    @Test
    fun `parses tv shows seasons and wide episodes`() {
        val shows = KodiLibraryParser.parseLibraryPage(
            JSONObject().put(
                "tvshows",
                JSONArray().put(
                    JSONObject().put("tvshowid", 11).put("label", "三体")
                        .put("art", JSONObject().put("poster", "image://show11/"))
                )
            ),
            LibraryCategory.TV_SHOWS
        )
        assertEquals(LibraryItemType.TV_SHOW, shows.items[0].type)
        assertEquals("image://show11/", shows.items[0].poster)

        val seasons = KodiLibraryParser.parseLibraryPage(
            JSONObject().put(
                "seasons",
                JSONArray().put(JSONObject().put("season", 1).put("label", "第 1 季"))
            ),
            LibraryCategory.SEASONS
        )
        assertEquals(LibraryItemType.SEASON, seasons.items[0].type)
        assertEquals(1, seasons.items[0].seasonNumber)

        val episodes = KodiLibraryParser.parseLibraryPage(
            JSONObject().put(
                "episodes",
                JSONArray().put(
                    JSONObject().put("episodeid", 21).put("label", "S01E01 科学边界")
                        .put("season", 1).put("episode", 1).put("showtitle", "三体")
                        .put("art", JSONObject().put("thumb", "image://ep21/"))
                )
            ),
            LibraryCategory.EPISODES
        )
        assertEquals(LibraryItemType.EPISODE, episodes.items[0].type)
        assertTrue(episodes.items[0].wide)
        assertEquals("image://ep21/", episodes.items[0].poster)
        assertTrue(episodes.items[0].subtitle.contains("S01E01"))
    }

    @Test
    fun `builds kodi image endpoint and direct http passthrough`() {
        val config = DeviceConfig(host = "192.168.1.13", port = 8080)
        val encoded = KodiImageUrl.build(config, "image://http%3a%2f%2fexample%2fposter.jpg/")
        assertEquals(
            "http://192.168.1.13:8080/image/image%3A%2F%2Fhttp%253a%252f%252fexample%252fposter.jpg%2F",
            encoded
        )
        assertEquals("https://cdn.example/p.jpg", KodiImageUrl.build(config, "https://cdn.example/p.jpg"))
    }

    @Test
    fun `play button ignores duplicate requests and applies cooldown`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val movie = LibraryItem(LibraryItemType.MOVIE, 7, "Movie A")
        val viewModel = RemoteViewModel(
            repo,
            FakeSettingsStore(DeviceConfig(host = "192.168.1.13")),
            FakeDeviceDiscovery(),
            FakeDeviceWaker()
        )
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()

        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        runCurrent()
        assertEquals(1, repo.playedLibraryItems.size)

        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        runCurrent()
        assertEquals(1, repo.playedLibraryItems.size)

        advanceTimeBy(1_500L)
        runCurrent()
        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        runCurrent()
        assertEquals(2, repo.playedLibraryItems.size)
    }

    @Test
    fun `library navigation search load more and playback use json rpc requests`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.libraryPages[LibraryCategory.MOVIES] = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.MOVIE, 7, "Movie A")),
            total = 2,
            hasMore = true
        )
        repo.libraryPages[LibraryCategory.SEARCH] = LibraryPage(
            items = listOf(
                LibraryItem(LibraryItemType.MOVIE, 7, "Movie A"),
                LibraryItem(LibraryItemType.TV_SHOW, 11, "Show B")
            ),
            total = 2,
            hasMore = false
        )
        repo.libraryPages[LibraryCategory.SEASONS] = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.SEASON, 1, "第 1 季", tvShowId = 11)),
            total = 1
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

        viewModel.onLibraryAction(LibraryUiAction.OpenCategory(LibraryCategory.MOVIES))
        advanceUntilIdle()
        assertEquals(LibraryCategory.MOVIES, repo.libraryCalls.last().category)
        assertEquals(1, viewModel.uiState.value.library.items.size)
        assertTrue(viewModel.uiState.value.library.hasMore)

        viewModel.onLibraryAction(LibraryUiAction.LoadMore)
        advanceUntilIdle()
        assertEquals(1, repo.libraryCalls.last().start)

        viewModel.onLibraryAction(LibraryUiAction.OpenItem(repo.libraryPages[LibraryCategory.MOVIES]!!.items[0]))
        advanceUntilIdle()
        assertEquals(listOf(7), repo.playedLibraryItems.map { it.id })
        assertEquals(0, repo.monitorFetchCount)

        viewModel.onLibraryAction(LibraryUiAction.UpdateSearch("三体"))
        viewModel.onLibraryAction(LibraryUiAction.SubmitSearch)
        advanceUntilIdle()
        val lastSearch = repo.libraryCalls.last()
        assertEquals(LibraryCategory.SEARCH, lastSearch.category)
        assertEquals("三体", lastSearch.query)
        assertTrue(viewModel.uiState.value.library.searchActive)
        assertEquals(2, viewModel.uiState.value.library.searchItems.size)

        viewModel.onLibraryAction(LibraryUiAction.OpenItem(viewModel.uiState.value.library.searchItems[1]))
        advanceUntilIdle()
        assertEquals(LibraryCategory.SEASONS, repo.libraryCalls.last().category)
        assertEquals(11, repo.libraryCalls.last().tvShowId)
        assertEquals(LibraryCategory.SEASONS, viewModel.uiState.value.library.path.last().category)

        viewModel.onLibraryAction(LibraryUiAction.Back)
        advanceUntilIdle()
        assertEquals(LibraryCategory.TV_SHOWS, viewModel.uiState.value.library.path.last().category)
        assertFalse(viewModel.uiState.value.library.searchActive)
        viewModel.onLibraryAction(LibraryUiAction.Back)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.library.path.isEmpty())
    }

    @Test
    fun `merges all library pages across movies and shows`() {
        val movies = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.MOVIE, 7, "Movie A"), LibraryItem(LibraryItemType.MOVIE, 8, "Movie B")),
            total = 2
        )
        val shows = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.TV_SHOW, 11, "Show C")),
            total = 1
        )
        val first = KodiLibraryParser.mergeLibraryPages(movies, shows, 0, 2)
        assertEquals(listOf("Movie A", "Movie B"), first.items.map { it.title })
        assertEquals(3, first.total)
        assertTrue(first.hasMore)

        val second = KodiLibraryParser.mergeLibraryPages(movies, shows, 2, 2)
        assertEquals(listOf("Show C"), second.items.map { it.title })
        assertFalse(second.hasMore)
    }

    @Test
    fun `auto loads all library and supports filters drilldown and playback`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.libraryPages[LibraryCategory.ALL] = LibraryPage(
            items = listOf(
                LibraryItem(LibraryItemType.MOVIE, 7, "Movie A"),
                LibraryItem(LibraryItemType.TV_SHOW, 11, "Show B")
            ),
            total = 2,
            hasMore = false
        )
        repo.libraryPages[LibraryCategory.MOVIES] = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.MOVIE, 7, "Movie A")),
            total = 1,
            hasMore = false
        )
        repo.libraryPages[LibraryCategory.TV_SHOWS] = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.TV_SHOW, 11, "Show B")),
            total = 1,
            hasMore = false
        )
        repo.libraryPages[LibraryCategory.SEASONS] = LibraryPage(
            items = listOf(LibraryItem(LibraryItemType.SEASON, 1, "Season 1", tvShowId = 11)),
            total = 1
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

        viewModel.onLibraryAction(LibraryUiAction.EnsureLoaded)
        advanceUntilIdle()
        assertEquals(LibraryCategory.ALL, repo.libraryCalls.last().category)
        assertEquals(2, viewModel.uiState.value.library.items.size)
        assertTrue(viewModel.uiState.value.library.path.isEmpty())

        val callsAfterFirstLoad = repo.libraryCalls.size
        viewModel.onLibraryAction(LibraryUiAction.EnsureLoaded)
        advanceUntilIdle()
        assertEquals(callsAfterFirstLoad, repo.libraryCalls.size)

        val show = viewModel.uiState.value.library.items.first { it.type == LibraryItemType.TV_SHOW }
        viewModel.onLibraryAction(LibraryUiAction.OpenItem(show))
        advanceUntilIdle()
        assertEquals(LibraryCategory.SEASONS, repo.libraryCalls.last().category)
        assertEquals(11, repo.libraryCalls.last().tvShowId)

        viewModel.onLibraryAction(LibraryUiAction.Back)
        advanceUntilIdle()
        assertEquals(LibraryCategory.TV_SHOWS, viewModel.uiState.value.library.path.last().category)

        viewModel.onLibraryAction(LibraryUiAction.Back)
        advanceUntilIdle()
        assertEquals(LibraryCategory.ALL, repo.libraryCalls.last().category)
        assertTrue(viewModel.uiState.value.library.path.isEmpty())

        viewModel.onLibraryAction(LibraryUiAction.OpenCategory(LibraryCategory.MOVIES))
        advanceUntilIdle()
        assertEquals(LibraryCategory.MOVIES, repo.libraryCalls.last().category)
        val movie = viewModel.uiState.value.library.items.first()
        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        advanceUntilIdle()
        assertEquals(listOf(7), repo.playedLibraryItems.map { it.id })
    }

    @Test
    fun `opens episode library directly for current playing show`() = runTest(dispatcher) {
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

        viewModel.onLibraryAction(LibraryUiAction.OpenCurrentEpisodes(tvShowId = 42, seasonNumber = 2))
        advanceUntilIdle()

        val request = repo.libraryCalls.last()
        assertEquals(LibraryCategory.EPISODES, request.category)
        assertEquals(42, request.tvShowId)
        assertEquals(2, request.seasonNumber)
        assertEquals(
            listOf(LibraryCategory.TV_SHOWS, LibraryCategory.SEASONS, LibraryCategory.EPISODES),
            viewModel.uiState.value.library.path.map { it.category }
        )
        viewModel.onLibraryAction(LibraryUiAction.Back)
        advanceUntilIdle()
        assertEquals(LibraryCategory.SEASONS, viewModel.uiState.value.library.path.last().category)
        assertEquals(42, repo.libraryCalls.last().tvShowId)

        viewModel.onLibraryAction(LibraryUiAction.OpenCurrentEpisodes(tvShowId = null))
        advanceUntilIdle()
        assertEquals(LibraryCategory.TV_SHOWS, viewModel.uiState.value.library.path.last().category)
    }
}
