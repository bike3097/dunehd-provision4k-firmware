package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryCategory
import com.dunehd.remote.data.model.LibraryFolder
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.LibraryRequest
import com.dunehd.remote.domain.repository.LibraryRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

sealed interface LibraryUiAction {
    data object EnsureLoaded : LibraryUiAction
    data class OpenCategory(val category: LibraryCategory) : LibraryUiAction
    data class OpenItem(val item: LibraryItem) : LibraryUiAction
    data class OpenCurrentEpisodes(
        val tvShowId: Int?,
        val seasonNumber: Int? = null
    ) : LibraryUiAction
    data object Back : LibraryUiAction
    data object Refresh : LibraryUiAction
    data object LoadMore : LibraryUiAction
    data class UpdateSearch(val query: String) : LibraryUiAction
    data object SubmitSearch : LibraryUiAction
    data object LoadMoreSearch : LibraryUiAction
}

/** 影视库浏览、搜索、分页与点播状态机；独立于 ViewModel 控制类体积。 */
@Suppress("LongParameterList", "TooGenericExceptionCaught") // 构造函数注入 UI 回调；UI 边界统一兜底网络/解析异常
class LibraryController(
    private val repository: LibraryRepository,
    private val scope: CoroutineScope,
    private val getState: () -> RemoteUiState,
    private val updateState: ((RemoteUiState) -> RemoteUiState) -> Unit,
    private val emitEvent: (RemoteUiEvent) -> Unit,
    private val ensureConnected: () -> Boolean,
    private val refreshSnapshot: suspend () -> Unit,
    private val onPlaybackStarted: (LibraryItem) -> Unit = {}
) {
    private var loadSeq = 0
    private var searchSeq = 0
    private var playInFlight = false
    private var recentPlayKey: String? = null
    private var playCooldownJob: Job? = null

    fun handle(action: LibraryUiAction) {
        when (action) {
            LibraryUiAction.EnsureLoaded -> ensureLoaded()
            is LibraryUiAction.OpenCategory -> openRoot(action.category)
            is LibraryUiAction.OpenItem -> openItem(action.item)
            is LibraryUiAction.OpenCurrentEpisodes -> openCurrentEpisodes(action.tvShowId, action.seasonNumber)
            LibraryUiAction.Back -> back()
            LibraryUiAction.Refresh -> refresh()
            LibraryUiAction.LoadMore -> loadMore()
            is LibraryUiAction.UpdateSearch -> updateSearchQuery(action.query)
            LibraryUiAction.SubmitSearch -> submitSearch()
            LibraryUiAction.LoadMoreSearch -> loadMoreSearch()
        }
    }

    private fun openItem(item: LibraryItem) {
        if (!ensureConnected()) return
        when (item.type) {
            LibraryItemType.MOVIE, LibraryItemType.EPISODE -> playItem(item)
            LibraryItemType.TV_SHOW -> openTvShow(item)
            LibraryItemType.SEASON -> openSeason(item)
        }
    }

    private fun ensureLoaded() {
        val lib = getState().library
        if (lib.searchActive || lib.path.isNotEmpty() || lib.loading) return
        if (lib.items.isNotEmpty() || lib.searchQuery.isNotBlank()) return
        if (!ensureConnected()) return
        openRoot(LibraryCategory.ALL)
    }

    private fun openRoot(category: LibraryCategory) {
        if (!ensureConnected()) return
        when (category) {
            LibraryCategory.ALL -> openAllRoot()
            LibraryCategory.MOVIES, LibraryCategory.TV_SHOWS -> openPath(listOf(LibraryFolder(category, "")))
            else -> return
        }
    }

    private fun openAllRoot() {
        val seq = ++loadSeq
        searchSeq++
        val config = getState().config
        updateState { current ->
            current.copy(library = LibraryUiState(path = emptyList(), loading = true))
        }
        loadPage(
            config = config,
            request = LibraryRequest(category = LibraryCategory.ALL, limit = LibraryRequest.DEFAULT_LIMIT),
            path = emptyList(),
            seq = seq,
            append = false
        )
    }

    private fun back(): Boolean {
        val lib = getState().library
        if (lib.searchActive || lib.searchQuery.isNotBlank()) {
            searchSeq++
            updateState { state ->
                state.copy(
                    library = state.library.copy(
                        searchActive = false,
                        searchQuery = "",
                        searchItems = emptyList(),
                        searchTotal = 0,
                        searchHasMore = false,
                        searchLoading = false,
                        searchLoadingMore = false,
                        searchError = null
                    )
                )
            }
            return true
        }
        if (lib.path.isEmpty()) return false
        val nextPath = lib.path.dropLast(1)
        if (nextPath.isEmpty()) {
            openAllRoot()
        } else {
            loadSeq++
            openPath(nextPath)
        }
        return true
    }

    private fun refresh() {
        val lib = getState().library
        if (lib.searchActive && lib.searchQuery.isNotBlank()) {
            submitSearch()
        } else if (lib.path.isNotEmpty()) {
            openPath(lib.path)
        } else {
            openRoot(LibraryCategory.ALL)
        }
    }

    private fun updateSearchQuery(query: String) {
        val truncated = query.take(MAX_SEARCH_LENGTH)
        if (truncated == getState().library.searchQuery) return
        searchSeq++
        updateState { state ->
            if (truncated.isBlank()) {
                state.copy(
                    library = state.library.copy(
                        searchQuery = "",
                        searchActive = false,
                        searchItems = emptyList(),
                        searchTotal = 0,
                        searchHasMore = false,
                        searchLoading = false,
                        searchLoadingMore = false,
                        searchError = null
                    )
                )
            } else {
                state.copy(
                    library = state.library.copy(
                        searchQuery = truncated,
                        searchLoading = false,
                        searchLoadingMore = false,
                        searchError = null
                    )
                )
            }
        }
    }

    private fun submitSearch() {
        if (!ensureConnected()) return
        val state = getState()
        val query = state.library.searchQuery.trim()
        if (query.isBlank()) {
            updateSearchQuery("")
            return
        }
        val seq = ++searchSeq
        val config = state.config
        updateState { current ->
            current.copy(
                library = current.library.copy(
                    searchActive = true,
                    searchItems = emptyList(),
                    searchTotal = 0,
                    searchHasMore = false,
                    searchLoading = true,
                    searchLoadingMore = false,
                    searchError = null
                )
            )
        }
        scope.launch {
            try {
                val page = repository.fetchLibraryPage(
                    config,
                    LibraryRequest(category = LibraryCategory.SEARCH, query = query, limit = LibraryRequest.DEFAULT_LIMIT)
                )
                if (seq != searchSeq) return@launch
                updateState { current ->
                    current.copy(
                        library = current.library.copy(
                            searchItems = page.items,
                            searchTotal = page.total,
                            searchHasMore = page.hasMore,
                            searchLoading = false
                        )
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != searchSeq) return@launch
                updateState { current ->
                    current.copy(library = current.library.copy(searchLoading = false, searchError = e.userMessage()))
                }
            }
        }
    }

    private fun loadMoreSearch() {
        val state = getState()
        val lib = state.library
        if (!canLoadMoreSearch(lib)) return
        val seq = ++searchSeq
        val query = lib.searchQuery.trim()
        val start = lib.searchItems.size
        val config = state.config
        updateState { it.copy(library = it.library.copy(searchLoadingMore = true, searchError = null)) }
        scope.launch {
            try {
                val page = repository.fetchLibraryPage(
                    config,
                    LibraryRequest(
                        category = LibraryCategory.SEARCH,
                        start = start,
                        query = query,
                        limit = LibraryRequest.DEFAULT_LIMIT
                    )
                )
                if (seq != searchSeq) return@launch
                updateState { current ->
                    current.copy(
                        library = current.library.copy(
                            searchItems = current.library.searchItems + page.items,
                            searchTotal = page.total,
                            searchHasMore = page.hasMore,
                            searchLoadingMore = false
                        )
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != searchSeq) return@launch
                updateState { current ->
                    current.copy(library = current.library.copy(searchLoadingMore = false, searchError = e.userMessage()))
                }
            }
        }
    }

    private fun loadMore() {
        val state = getState()
        val lib = state.library
        val last = lib.path.lastOrNull()
        if (!canLoadMoreFolder(lib)) return
        val seq = ++loadSeq
        updateState { it.copy(library = it.library.copy(loadingMore = true, error = null)) }
        loadPage(
            config = state.config,
            request = LibraryRequest(
                category = last?.category ?: LibraryCategory.ALL,
                start = lib.items.size,
                tvShowId = last?.tvShowId,
                seasonNumber = last?.seasonNumber,
                limit = LibraryRequest.DEFAULT_LIMIT
            ),
            path = lib.path,
            seq = seq,
            append = true
        )
    }

    /** P2 剧集库选集：当前播放为剧集时直达其剧集库分集页，否则回到剧集库根目录。 */
    private fun openCurrentEpisodes(tvShowId: Int?, seasonNumber: Int?) {
        if (!ensureConnected()) return
        if (tvShowId == null) {
            openRoot(LibraryCategory.TV_SHOWS)
            return
        }
        openPath(
            listOf(
                LibraryFolder(LibraryCategory.TV_SHOWS, ""),
                LibraryFolder(LibraryCategory.SEASONS, "", tvShowId = tvShowId),
                LibraryFolder(
                    LibraryCategory.EPISODES,
                    "",
                    tvShowId = tvShowId,
                    seasonNumber = seasonNumber
                )
            )
        )
    }

    private fun openTvShow(item: LibraryItem) {
        val lib = getState().library
        val base = if (lib.path.lastOrNull()?.category == LibraryCategory.TV_SHOWS) {
            lib.path
        } else {
            listOf(LibraryFolder(LibraryCategory.TV_SHOWS, ""))
        }
        openPath(base + LibraryFolder(LibraryCategory.SEASONS, item.title, tvShowId = item.id))
    }

    private fun openSeason(item: LibraryItem) {
        val lib = getState().library
        val showId = item.tvShowId ?: return
        openPath(
            lib.path + LibraryFolder(
                LibraryCategory.EPISODES,
                item.title,
                tvShowId = showId,
                seasonNumber = item.seasonNumber ?: item.id
            )
        )
    }

    private fun openPath(path: List<LibraryFolder>) {
        val last = path.lastOrNull() ?: return
        val seq = ++loadSeq
        searchSeq++
        val config = getState().config
        updateState { current ->
            current.copy(
                library = LibraryUiState(
                    path = path,
                    loading = true
                )
            )
        }
        loadPage(
            config = config,
            request = LibraryRequest(
                category = last.category,
                tvShowId = last.tvShowId,
                seasonNumber = last.seasonNumber,
                limit = LibraryRequest.DEFAULT_LIMIT
            ),
            path = path,
            seq = seq,
            append = false
        )
    }

    private fun loadPage(
        config: DeviceConfig,
        request: LibraryRequest,
        path: List<LibraryFolder>,
        seq: Int,
        append: Boolean
    ) {
        scope.launch {
            try {
                val page = repository.fetchLibraryPage(config, request)
                if (seq != loadSeq) return@launch
                updateState { current ->
                    val lib = current.library
                    if (!sameFolder(lib, path)) {
                        current
                    } else {
                        current.copy(
                            library = lib.copy(
                                items = if (append) lib.items + page.items else page.items,
                                total = page.total,
                                hasMore = page.hasMore,
                                loading = false,
                                loadingMore = false,
                                error = null
                            )
                        )
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (seq != loadSeq) return@launch
                updateState { current ->
                    val lib = current.library
                    if (!sameFolder(lib, path)) {
                        current
                    } else {
                        current.copy(
                            library = lib.copy(loading = false, loadingMore = false, error = e.userMessage())
                        )
                    }
                }
            }
        }
    }

    private fun playItem(item: LibraryItem) {
        val state = getState()
        val config = state.config
        val playKey = "${item.type}:${item.id}"
        if (playInFlight || recentPlayKey == playKey) {
            DuneLog.d("ViewModel", "Ignore duplicate play request: type=${item.type}, id=${item.id}")
            return
        }
        playInFlight = true
        playCooldownJob?.cancel()
        recentPlayKey = null
        DuneLog.i("ViewModel", "Play library item: type=${item.type}, id=${item.id}, title=${item.title}")
        scope.launch {
            try {
                repository.playLibraryItem(config, item)
                DuneLog.i("ViewModel", "Library play command accepted: id=${item.id}")
                onPlaybackStarted(item)
                startPlayCooldown(playKey)
                refreshSnapshot()
                emitEvent(RemoteUiEvent.Message(UiText.Resource(R.string.toast_library_play_sent)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.w("ViewModel", "Play library item failed: id=${item.id}", e)
                emitEvent(
                    RemoteUiEvent.Message(UiText.Resource(R.string.toast_tool_failed, listOf(e.userMessage())))
                )
            } finally {
                playInFlight = false
            }
        }
    }

    private fun startPlayCooldown(playKey: String) {
        recentPlayKey = playKey
        playCooldownJob?.cancel()
        playCooldownJob = scope.launch {
            delay(PLAY_DUPLICATE_COOLDOWN_MS)
            if (recentPlayKey == playKey) recentPlayKey = null
        }
    }

    private fun sameFolder(lib: LibraryUiState, path: List<LibraryFolder>): Boolean =
        lib.path == path && !lib.searchActive

    private fun canLoadMoreSearch(lib: LibraryUiState): Boolean {
        if (!lib.searchActive) return false
        if (lib.searchLoading || lib.searchLoadingMore) return false
        return lib.searchHasMore
    }

    private fun canLoadMoreFolder(lib: LibraryUiState): Boolean {
        if (lib.loading || lib.loadingMore || lib.searchActive) return false
        return lib.hasMore
    }

    private companion object {
        const val MAX_SEARCH_LENGTH = 48
        const val PLAY_DUPLICATE_COOLDOWN_MS = 1_500L
    }
}
