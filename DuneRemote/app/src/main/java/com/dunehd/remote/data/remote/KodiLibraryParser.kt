package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.LibraryCategory
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.LibraryPage
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/** Kodi VideoLibrary 返回的 movies/tvshows/seasons/episodes 解析。 */
object KodiLibraryParser {
    fun parseLibraryPage(result: JSONObject, category: LibraryCategory, fallbackStart: Int = 0): LibraryPage {
        if (category == LibraryCategory.ALL || category == LibraryCategory.SEARCH) return LibraryPage()
        val arrayKey = when (category) {
            LibraryCategory.MOVIES -> "movies"
            LibraryCategory.TV_SHOWS -> "tvshows"
            LibraryCategory.SEASONS -> "seasons"
            LibraryCategory.EPISODES -> "episodes"
            else -> return LibraryPage()
        }
        val rows = result.optJSONArray(arrayKey)
        val items = parseItems(category, rows)
        val limits = result.optJSONObject("limits")
        val total = limits?.optInt("total", items.size) ?: items.size
        val end = limits?.optInt("end", fallbackStart + items.size) ?: (fallbackStart + items.size)
        return LibraryPage(items = items, total = total, hasMore = end < total)
    }

    private fun parseItems(category: LibraryCategory, rows: JSONArray?): List<LibraryItem> = when (category) {
        LibraryCategory.MOVIES -> parseMovies(rows)
        LibraryCategory.TV_SHOWS -> parseTvShows(rows)
        LibraryCategory.SEASONS -> parseSeasons(rows)
        LibraryCategory.EPISODES -> parseEpisodes(rows)
        else -> emptyList()
    }

    /** 合并电影/剧集搜索结果并按统一偏移分页，避免两类目命中数不一致时漏项。 */
    fun mergeSearchPages(
        movies: LibraryPage,
        shows: LibraryPage,
        start: Int,
        limit: Int
    ): LibraryPage = mergePages(movies, shows, start, limit)

    /** 合并影视库全部电影与剧集，按统一偏移分页，作为“全部影视”动态列表数据源。 */
    fun mergeLibraryPages(
        movies: LibraryPage,
        shows: LibraryPage,
        start: Int,
        limit: Int
    ): LibraryPage = mergePages(movies, shows, start, limit)

    private fun mergePages(
        movies: LibraryPage,
        shows: LibraryPage,
        start: Int,
        limit: Int
    ): LibraryPage {
        val combined = movies.items + shows.items
        val safeStart = start.coerceAtLeast(0)
        val safeLimit = limit.coerceAtLeast(0)
        val pageItems = combined.drop(safeStart).take(safeLimit)
        val total = movies.total + shows.total
        return LibraryPage(
            items = pageItems,
            total = total,
            hasMore = safeStart + pageItems.size < total
        )
    }

    private fun parseMovies(rows: JSONArray?): List<LibraryItem> = parseVideoRows(rows) { obj, title, art, index ->
        LibraryItem(
            type = LibraryItemType.MOVIE,
            id = obj.optInt("movieid", -1),
            title = title,
            subtitle = obj.optString("year", "").trim().let { if (it.isBlank()) "" else "· $it" },
            poster = art.optString("poster", "").ifBlank {
                art.optString("thumb", "").ifBlank { obj.optString("thumbnail", "") }
            },
            wide = false
        )
    }

    private fun parseTvShows(rows: JSONArray?): List<LibraryItem> = parseVideoRows(rows) { obj, title, art, _ ->
        LibraryItem(
            type = LibraryItemType.TV_SHOW,
            id = obj.optInt("tvshowid", -1),
            title = title,
            subtitle = obj.optString("year", "").trim().let { if (it.isBlank()) "" else "· $it" },
            poster = art.optString("poster", "").ifBlank {
                art.optString("tvshow.poster", "").ifBlank { obj.optString("thumbnail", "") }
            },
            wide = false
        )
    }

    private fun parseSeasons(rows: JSONArray?): List<LibraryItem> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val seasonNumber = obj.optInt("season", index)
            val art = obj.optJSONObject("art") ?: JSONObject()
            val title = obj.optString("label", "").trim()
            LibraryItem(
                type = LibraryItemType.SEASON,
                id = seasonNumber,
                title = title,
                poster = art.optString("poster", "").ifBlank {
                    art.optString("season.poster", "").ifBlank { obj.optString("thumbnail", "") }
                },
                wide = false,
                seasonNumber = seasonNumber
            )
        }
    }

    private fun parseEpisodes(rows: JSONArray?): List<LibraryItem> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val season = obj.optInt("season", -1)
            val episode = obj.optInt("episode", -1)
            val art = obj.optJSONObject("art") ?: JSONObject()
            val title = obj.optString("label", "").ifBlank { obj.optString("title", "") }
            val subtitle = KodiMediaParser.buildSubtitle(obj).ifBlank {
                if (season >= 0 && episode >= 0) String.format(Locale.US, "S%02dE%02d", season, episode) else ""
            }
            LibraryItem(
                type = LibraryItemType.EPISODE,
                id = obj.optInt("episodeid", -1),
                title = title,
                subtitle = subtitle,
                poster = art.optString("thumb", "").ifBlank {
                    art.optString("still", "").ifBlank {
                        obj.optString("thumbnail", "").ifBlank { art.optString("tvshow.poster", "") }
                    }
                },
                wide = true,
                seasonNumber = season.takeIf { it >= 0 }
            )
        }
    }

    private inline fun parseVideoRows(
        rows: JSONArray?,
        build: (JSONObject, String, JSONObject, Int) -> LibraryItem
    ): List<LibraryItem> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val title = obj.optString("label", "").ifBlank { obj.optString("title", "") }
            if (title.isBlank()) return@mapNotNull null
            val art = obj.optJSONObject("art") ?: JSONObject()
            build(obj, title, art, index)
        }
    }
}
