package com.dunehd.remote

import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryFilter
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.remote.KodiHistoryParser
import com.dunehd.remote.data.settings.PlaybackHistoryCodec
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeEmbyRepository
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.EmbyUiAction
import com.dunehd.remote.ui.remote.EmbyUiState
import com.dunehd.remote.ui.remote.HistoryController
import com.dunehd.remote.ui.remote.HistoryUiState
import com.dunehd.remote.ui.remote.HistoryUiAction
import com.dunehd.remote.ui.remote.LibraryUiAction
import com.dunehd.remote.ui.remote.RemoteUiState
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class HistoryFeatureTest {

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
    fun `codec round trips typed history and drops corrupt or duplicate entries`() {
        val entries = listOf(
            PlaybackHistoryEntry(
                key = "kodi:movie:7",
                source = PlaybackHistorySource.KODI,
                kind = PlaybackHistoryKind.MOVIE,
                kodiId = 7,
                title = "流浪地球",
                subtitle = "2019",
                poster = "image://poster7/",
                resumeSeconds = 600,
                totalSeconds = 7200,
                lastPlayedAtMs = 1_000L
            ),
            PlaybackHistoryEntry(
                key = "emby:episode:ep1",
                source = PlaybackHistorySource.EMBY,
                kind = PlaybackHistoryKind.EPISODE,
                embyId = "ep1",
                title = "第一集",
                subtitle = "三体 · S01E01",
                poster = "http://emby/Items/ep1/Images/Primary",
                wide = true,
                seasonNumber = 1,
                resumeSeconds = 120,
                totalSeconds = 2700,
                lastPlayedAtMs = 2_000L
            )
        )
        val encoded = PlaybackHistoryCodec.encode(entries)
        val decoded = PlaybackHistoryCodec.decode(encoded)
        assertEquals(2, decoded.size)
        assertEquals("emby:episode:ep1", decoded.first().key)
        assertEquals(PlaybackHistoryKind.EPISODE, decoded.first().kind)
        assertEquals(120, decoded.first().resumeSeconds)
        assertTrue(decoded.first().hasResume)
        assertFalse(encoded.contains("token"))
        assertFalse(encoded.contains("api_key"))

        assertTrue(PlaybackHistoryCodec.decode("not-json").isEmpty())
        assertTrue(PlaybackHistoryCodec.decode("[null, {\"key\":\"\"}]").isEmpty())
    }

    @Test
    fun `codec dedupes by newest timestamp and caps entries`() {
        val older = PlaybackHistoryEntry(
            key = "kodi:movie:1",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.MOVIE,
            kodiId = 1,
            title = "旧标题",
            lastPlayedAtMs = 10L
        )
        val newer = older.copy(title = "新标题", resumeSeconds = 30, totalSeconds = 100, lastPlayedAtMs = 20L)
        val sanitized = PlaybackHistoryCodec.sanitize(listOf(older, newer))
        assertEquals(1, sanitized.size)
        assertEquals("新标题", sanitized.first().title)
        assertEquals(30, sanitized.first().resumeSeconds)

        val many = (0 until PlaybackHistoryCodec.MAX_ENTRIES + 5).map { index ->
            older.copy(
                key = "kodi:movie:$index",
                kodiId = index,
                title = "旧标题$index",
                lastPlayedAtMs = index.toLong()
            )
        }
        val capped = PlaybackHistoryCodec.sanitize(many)
        assertEquals(PlaybackHistoryCodec.MAX_ENTRIES, capped.size)
        assertEquals(PlaybackHistoryCodec.MAX_ENTRIES + 4, capped.first().kodiId)
    }

    @Test
    fun `parses played movies and episodes from kodi library results`() {
        val movies = JSONObject().put(
            "movies",
            JSONArray()
                .put(
                    JSONObject()
                        .put("movieid", 7)
                        .put("label", "流浪地球")
                        .put("year", 2019)
                        .put("lastplayed", "2026-12-25 21:00:00")
                        .put("playcount", 1)
                        .put("runtime", 7200)
                        .put("file", "/media/movies/7.mkv")
                        .put("resume", JSONObject().put("position", 600).put("total", 7200))
                        .put("art", JSONObject().put("poster", "image://poster7/"))
                )
                .put(JSONObject().put("movieid", 8).put("label", "未播放").put("lastplayed", ""))
                .put(
                    JSONObject()
                        .put("movieid", 9)
                        .put("label", "看完的电影")
                        .put("lastplayed", "2026-12-24 20:00:00")
                        .put("playcount", 1)
                        .put("resume", JSONObject().put("position", 0).put("total", 0))
                )
        )
        val episodes = JSONObject().put(
            "episodes",
            JSONArray().put(
                JSONObject()
                    .put("episodeid", 21)
                    .put("label", "科学边界")
                    .put("showtitle", "三体")
                    .put("season", 1)
                    .put("episode", 2)
                    .put("tvshowid", 11)
                    .put("lastplayed", "2026-12-25 22:00:00")
                    .put("playcount", 0)
                    .put("resume", JSONObject().put("position", 120).put("total", 2700))
                    .put("art", JSONObject().put("thumb", "image://ep21/"))
            )
        )
        val entries = KodiHistoryParser.parsePlaybackHistory(movies, episodes)
        assertEquals(3, entries.size)
        assertEquals("kodi:episode:21", entries[0].key)
        assertEquals(PlaybackHistoryKind.EPISODE, entries[0].kind)
        assertEquals("三体 · S01E02", entries[0].subtitle)
        assertTrue(entries[0].wide)
        assertEquals(11, entries[0].tvShowId)
        assertEquals(120, entries[0].resumeSeconds)

        val movie = entries.first { it.key == "kodi:movie:7" }
        assertEquals(PlaybackHistoryKind.MOVIE, movie.kind)
        assertEquals("2019", movie.subtitle)
        assertEquals(600, movie.resumeSeconds)
        assertEquals(7200, movie.totalSeconds)
        assertTrue(movie.hasResume)
        assertFalse(entries.any { it.key == "kodi:movie:8" })

        val finished = entries.first { it.key == "kodi:movie:9" }
        assertEquals(0, finished.resumeSeconds)
        assertFalse(finished.hasResume)
    }

    @Test
    fun `codec merges duplicate movie from library and file snapshot`() {
        val library = PlaybackHistoryEntry(
            key = "kodi:movie:42",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.MOVIE,
            kodiId = 42,
            title = "谍网追凶",
            subtitle = "2025",
            poster = "image://poster42/",
            resumeSeconds = 27,
            totalSeconds = 7200,
            lastPlayedAtMs = 1_000L
        )
        val fileSnapshot = library.copy(
            key = "kodi:file:emby://play/42",
            kodiId = null,
            filePath = "emby://play/42",
            poster = "",
            wide = true,
            lastPlayedAtMs = 2_000L
        )
        val merged = PlaybackHistoryCodec.sanitize(listOf(library, fileSnapshot))
        assertEquals(1, merged.size)
        assertEquals("kodi:movie:42", merged.first().key)
        assertEquals(PlaybackHistoryKind.MOVIE, merged.first().kind)
        assertEquals(42, merged.first().kodiId)
        assertEquals(27, merged.first().resumeSeconds)
        assertEquals("image://poster42/", merged.first().poster)
    }

    @Test
    fun `codec merges emby movie with bluray iso other entry and upgrades to movie`() {
        val emby = PlaybackHistoryEntry(
            key = "emby:movie:m1",
            source = PlaybackHistorySource.EMBY,
            kind = PlaybackHistoryKind.MOVIE,
            embyId = "m1",
            title = "大闹天宫",
            subtitle = "2012",
            poster = "http://emby/poster.jpg",
            lastPlayedAtMs = 1_000L
        )
        val iso = PlaybackHistoryEntry(
            key = "kodi:file:http://gateway/大闹天宫 (2012).bluray.iso",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.OTHER,
            filePath = "http://gateway/大闹天宫 (2012).bluray.iso",
            title = "大闹天宫 (2012).bluray.iso",
            resumeSeconds = 7,
            totalSeconds = 3600,
            lastPlayedAtMs = 2_000L
        )
        val onlyIso = PlaybackHistoryCodec.sanitize(listOf(iso))
        assertEquals(1, onlyIso.size)
        assertEquals(PlaybackHistoryKind.MOVIE, onlyIso.first().kind)
        assertEquals("大闹天宫 (2012)", onlyIso.first().title)

        val merged = PlaybackHistoryCodec.sanitize(listOf(emby, iso))
        assertEquals(1, merged.size)
        assertEquals("emby:movie:m1", merged.first().key)
        assertEquals(PlaybackHistorySource.EMBY, merged.first().source)
        assertEquals(PlaybackHistoryKind.MOVIE, merged.first().kind)
        assertEquals("大闹天宫", merged.first().title)
        assertEquals("2012", merged.first().subtitle)
        assertEquals(7, merged.first().resumeSeconds)
        assertEquals("http://emby/poster.jpg", merged.first().poster)
    }

    @Test
    fun `last played timestamp parses kodi local datetime and tolerates invalid values`() {
        assertTrue(KodiHistoryParser.parseLastPlayedMillis("2026-12-25 21:00:00") > 0L)
        assertTrue(
            KodiHistoryParser.parseLastPlayedMillis("2026-12-25T21:00:00") ==
                KodiHistoryParser.parseLastPlayedMillis("2026-12-25 21:00:00")
        )
        assertEquals(0L, KodiHistoryParser.parseLastPlayedMillis(""))
        assertEquals(0L, KodiHistoryParser.parseLastPlayedMillis("invalid"))
    }

    @Test
    fun `history controller records library playback progress and resumes from history`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val emby = FakeEmbyRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        var now = 10_000L
        var state = RemoteUiState(
            config = DeviceConfig(host = "192.168.1.13"),
            connectionStatus = ConnectionStatus.CONNECTED,
            history = HistoryUiState(store.playbackHistory)
        )
        val events = mutableListOf<Any>()
        val controller = HistoryController(
            repository = repo,
            embyRepository = emby,
            settingsStore = store,
            scope = this,
            host = HistoryController.Host(
                state = { state },
                update = { transform -> state = transform(state) },
                emit = { events += it },
                ensureKodiConnected = { true }
            ),
            nowMillis = { now }
        )

        val movie = LibraryItem(
            type = LibraryItemType.MOVIE,
            id = 7,
            title = "流浪地球",
            subtitle = "2019",
            poster = "image://poster7/"
        )
        controller.recordLibraryPlayback(movie)
        assertEquals(1, state.history.entries.size)
        assertEquals("kodi:movie:7", state.history.entries.first().key)
        assertEquals(PlaybackHistoryKind.MOVIE, state.history.entries.first().kind)

        now += 2_000L
        controller.observeSnapshot(
            PlayerSnapshot(
                active = true,
                mediaType = "video",
                title = "流浪地球",
                subtitle = "2019",
                elapsedSeconds = 600,
                totalSeconds = 7200,
                isPlaying = true,
                dbType = "movie",
                dbId = 7,
                poster = "image://poster7/"
            )
        )
        assertEquals(600, state.history.entries.first().resumeSeconds)

        now += 10_000L
        controller.finishActivePlayback()
        advanceUntilIdle()
        assertEquals(600, state.history.entries.first().resumeSeconds)
        assertEquals(1, store.playbackHistory.size)
        assertTrue(store.playbackHistorySaveCount >= 1)

        controller.handle(HistoryUiAction.Play("kodi:movie:7"))
        advanceUntilIdle()
        assertEquals(1, repo.playedLibraryItems.size)
        assertEquals(7, repo.playedLibraryItems.first().id)
        assertEquals("kodi:movie:7", state.history.entries.first().key)
        assertNull(state.history.playingKey)
        assertTrue(events.isNotEmpty())
    }

    @Test
    fun `history controller captures playback started outside app and filters by kind`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val store = FakeSettingsStore()
        var now = 1_000L
        var state = RemoteUiState(
            config = DeviceConfig(host = "192.168.1.13"),
            connectionStatus = ConnectionStatus.CONNECTED
        )
        val controller = HistoryController(
            repository = repo,
            embyRepository = FakeEmbyRepository(),
            settingsStore = store,
            scope = this,
            host = HistoryController.Host(
                state = { state },
                update = { transform -> state = transform(state) },
                emit = {},
                ensureKodiConnected = { true }
            ),
            nowMillis = { now }
        )
        controller.observeSnapshot(
            PlayerSnapshot(
                active = true,
                mediaType = "video",
                title = "S01E01",
                subtitle = "三体 · S01E01",
                elapsedSeconds = 100,
                totalSeconds = 2700,
                dbType = "episode",
                dbId = 21,
                tvShowId = 11,
                seasonNumber = 1
            )
        )
        assertEquals(1, state.history.entries.size)
        assertEquals("kodi:episode:21", state.history.entries.first().key)
        assertEquals(PlaybackHistoryKind.EPISODE, state.history.entries.first().kind)
        assertEquals(100, state.history.entries.first().resumeSeconds)

        now += 10_000L
        controller.observeSnapshot(PlayerSnapshot.idle())
        advanceUntilIdle()
        assertEquals(100, state.history.entries.first().resumeSeconds)
        assertTrue(store.playbackHistory.any { it.key == "kodi:episode:21" })

        controller.recordLibraryPlayback(LibraryItem(LibraryItemType.MOVIE, 3, "电影"))
        controller.handle(HistoryUiAction.SelectFilter(PlaybackHistoryFilter.MOVIE))
        assertEquals(listOf("kodi:movie:3"), state.history.filteredEntries.map { it.key })
        controller.handle(HistoryUiAction.SelectFilter(PlaybackHistoryFilter.EPISODE))
        assertEquals(listOf("kodi:episode:21"), state.history.filteredEntries.map { it.key })
        controller.handle(HistoryUiAction.Back)
        assertEquals(PlaybackHistoryFilter.ALL, state.history.filter)
    }

    @Test
    fun `history controller syncs kodi library and keeps newer local active progress`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        repo.playbackHistory = listOf(
            PlaybackHistoryEntry(
                key = "kodi:movie:7",
                source = PlaybackHistorySource.KODI,
                kind = PlaybackHistoryKind.MOVIE,
                kodiId = 7,
                title = "Kodi 标题",
                subtitle = "2019",
                resumeSeconds = 100,
                totalSeconds = 7200,
                lastPlayedAtMs = 500L
            ),
            PlaybackHistoryEntry(
                key = "kodi:movie:8",
                source = PlaybackHistorySource.KODI,
                kind = PlaybackHistoryKind.MOVIE,
                kodiId = 8,
                title = "新片",
                lastPlayedAtMs = 2_000L
            )
        )
        val local = PlaybackHistoryEntry(
            key = "kodi:movie:7",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.MOVIE,
            kodiId = 7,
            title = "本地标题",
            resumeSeconds = 600,
            totalSeconds = 7200,
            lastPlayedAtMs = 1_000L
        )
        val store = FakeSettingsStore().apply { playbackHistory = listOf(local) }
        var state = RemoteUiState(
            config = DeviceConfig(host = "192.168.1.13"),
            connectionStatus = ConnectionStatus.CONNECTED,
            history = HistoryUiState(entries = listOf(local))
        )
        val controller = HistoryController(
            repository = repo,
            embyRepository = FakeEmbyRepository(),
            settingsStore = store,
            scope = this,
            host = HistoryController.Host(
                state = { state },
                update = { transform -> state = transform(state) },
                emit = {},
                ensureKodiConnected = { true }
            ),
            nowMillis = { 2_000L }
        )
        controller.handle(HistoryUiAction.EnsureLoaded)
        advanceUntilIdle()
        assertEquals(2, state.history.entries.size)
        val merged = state.history.entries.first { it.key == "kodi:movie:7" }
        assertEquals("本地标题", merged.title)
        assertEquals(600, merged.resumeSeconds)
        assertTrue(state.history.entries.any { it.key == "kodi:movie:8" })
        assertEquals(1, repo.playbackHistoryFetchCount)
    }

    @Test
    fun `history controller replays emby entry from stored resume without persisting token`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val emby = FakeEmbyRepository()
        val entry = PlaybackHistoryEntry(
            key = "emby:movie:movie1",
            source = PlaybackHistorySource.EMBY,
            kind = PlaybackHistoryKind.MOVIE,
            embyId = "movie1",
            title = "测试电影",
            resumeSeconds = 300,
            totalSeconds = 7200,
            lastPlayedAtMs = 100L
        )
        val store = FakeSettingsStore().apply { playbackHistory = listOf(entry) }
        var state = RemoteUiState(
            config = DeviceConfig(host = "192.168.1.13"),
            connectionStatus = ConnectionStatus.CONNECTED,
            emby = EmbyUiState(
                config = EmbyConfig(
                    serverUrl = "http://192.168.1.10:8096",
                    username = "alice",
                    accessToken = "secret-token",
                    userId = "user-1"
                )
            ),
            history = HistoryUiState(entries = listOf(entry))
        )
        val controller = HistoryController(
            repository = repo,
            embyRepository = emby,
            settingsStore = store,
            scope = this,
            host = HistoryController.Host(
                state = { state },
                update = { transform -> state = transform(state) },
                emit = {},
                ensureKodiConnected = { true }
            ),
            nowMillis = { 1_000L }
        )
        controller.handle(HistoryUiAction.Play(entry.key))
        advanceUntilIdle()
        assertEquals(listOf("movie1"), emby.resolvedItems)
        assertEquals(listOf(emby.streamUrl), repo.playedStreams)
        assertEquals(listOf(300), repo.seekCalls)
        assertNull(state.history.playingKey)
    }

    @Test
    fun `viewmodel loads persisted history and records library playback`() = runTest(dispatcher) {
        val saved = PlaybackHistoryEntry(
            key = "kodi:movie:9",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.MOVIE,
            kodiId = 9,
            title = "已有历史",
            resumeSeconds = 60,
            totalSeconds = 1000,
            lastPlayedAtMs = 5L
        )
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13")).apply {
            playbackHistory = listOf(saved)
        }
        val repo = FakeRemoteRepository()
        val viewModel = RemoteViewModel(repo, store, FakeDeviceDiscovery(), FakeDeviceWaker())
        advanceUntilIdle()
        assertEquals(listOf(saved), viewModel.uiState.value.history.entries)

        viewModel.saveAndConnect()
        advanceUntilIdle()
        val movie = LibraryItem(LibraryItemType.MOVIE, 7, "Movie A")
        viewModel.onLibraryAction(LibraryUiAction.OpenItem(movie))
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.history.entries.any { it.key == "kodi:movie:7" })
        assertEquals(2, viewModel.uiState.value.history.entries.size)
        assertTrue(store.playbackHistorySaveCount >= 1)
    }

    @Test
    fun `viewmodel records emby detail playback in typed history`() = runTest(dispatcher) {
        val remote = FakeRemoteRepository()
        val emby = FakeEmbyRepository()
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = RemoteViewModel(remote, store, FakeDeviceDiscovery(), FakeDeviceWaker(), emby)
        advanceUntilIdle()
        viewModel.saveAndConnect()
        advanceUntilIdle()
        viewModel.onEmbyAction(EmbyUiAction.OpenLogin)
        viewModel.onEmbyAction(
            EmbyUiAction.UpdateDraft(
                EmbyConfig(serverUrl = "http://192.168.1.10:8096", username = "alice", password = "secret")
            )
        )
        viewModel.onEmbyAction(EmbyUiAction.Login)
        advanceUntilIdle()
        val library = viewModel.uiState.value.emby.libraries.single()
        viewModel.onEmbyAction(EmbyUiAction.OpenLibrary(library))
        advanceUntilIdle()
        val movie = viewModel.uiState.value.emby.items.first()
        viewModel.onEmbyAction(EmbyUiAction.OpenItem(movie))
        advanceUntilIdle()
        viewModel.onEmbyAction(EmbyUiAction.PlayDetail)
        advanceUntilIdle()

        val entry = viewModel.uiState.value.history.entries.firstOrNull { it.source == PlaybackHistorySource.EMBY }
        assertNotNull(entry)
        assertEquals("emby:movie:movie1", entry?.key)
        assertEquals(PlaybackHistoryKind.MOVIE, entry?.kind)
        assertEquals("测试电影", entry?.title)
        assertTrue(store.playbackHistory.any { it.key == "emby:movie:movie1" })
        assertFalse(store.playbackHistory.any { it.embyId == "movie1" && it.filePath.contains("token") })
    }

    @Test
    fun `history controller falls back to stream replay when library id missing`() = runTest(dispatcher) {
        val repo = FakeRemoteRepository()
        val entry = PlaybackHistoryEntry(
            key = "kodi:file:http://stream.local/movie.mkv",
            source = PlaybackHistorySource.KODI,
            kind = PlaybackHistoryKind.OTHER,
            filePath = "http://stream.local/movie.mkv",
            title = "直链视频",
            resumeSeconds = 45,
            totalSeconds = 900,
            lastPlayedAtMs = 10L
        )
        val store = FakeSettingsStore().apply { playbackHistory = listOf(entry) }
        var state = RemoteUiState(
            config = DeviceConfig(host = "192.168.1.13"),
            connectionStatus = ConnectionStatus.CONNECTED,
            history = HistoryUiState(entries = listOf(entry))
        )
        val controller = HistoryController(
            repository = repo,
            embyRepository = FakeEmbyRepository(),
            settingsStore = store,
            scope = this,
            host = HistoryController.Host(
                state = { state },
                update = { transform -> state = transform(state) },
                emit = {},
                ensureKodiConnected = { true }
            ),
            nowMillis = { 100L }
        )
        controller.handle(HistoryUiAction.Play(entry.key))
        advanceUntilIdle()
        assertEquals(listOf("http://stream.local/movie.mkv"), repo.playedStreams)
        assertEquals(listOf(45), repo.seekCalls)
    }
}
