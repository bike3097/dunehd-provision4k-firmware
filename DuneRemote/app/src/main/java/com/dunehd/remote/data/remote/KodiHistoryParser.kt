package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/** Kodi 视频库播放历史解析：电影与分集按最近播放倒序，独立于列表分页解析器。 */
object KodiHistoryParser {
    /** 解析 Kodi 视频库中播放过的电影/分集，生成历史播放条目。 */
    fun parsePlaybackHistory(
        moviesResult: JSONObject?,
        episodesResult: JSONObject?
    ): List<PlaybackHistoryEntry> {
        val rows = mutableListOf<PlaybackHistoryEntry>()
        parsePlayedMovies(moviesResult?.optJSONArray("movies")).forEach { rows += it }
        parsePlayedEpisodes(episodesResult?.optJSONArray("episodes")).forEach { rows += it }
        val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
        rows.forEach { entry ->
            val existing = byKey[entry.key]
            if (existing == null || entry.lastPlayedAtMs >= existing.lastPlayedAtMs) {
                byKey[entry.key] = entry
            }
        }
        return byKey.values.sortedWith(
            compareByDescending<PlaybackHistoryEntry> { it.lastPlayedAtMs }.thenBy { it.title }
        )
    }

    /** Kodi 视频库 lastplayed 为本地时间 `yyyy-MM-dd HH:mm:ss`，解析失败返回 0。 */
    fun parseLastPlayedMillis(raw: String): Long {
        val value = raw.trim()
        if (value.isBlank()) return 0L
        val normalized = value.replace('T', ' ').substringBefore('.')
        return try {
            val dateTime = LocalDateTime.parse(normalized, LAST_PLAYED_FORMAT)
            dateTime.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        } catch (_: DateTimeParseException) {
            0L
        }
    }

    private fun parsePlayedMovies(rows: JSONArray?): List<PlaybackHistoryEntry> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val id = obj.optInt("movieid", -1)
            if (id <= 0) return@mapNotNull null
            val lastPlayed = obj.optString("lastplayed", "")
            val playCount = obj.optInt("playcount", 0)
            val (resume, total) = parseResume(obj)
            if (lastPlayed.isBlank() && playCount <= 0 && resume <= 0) return@mapNotNull null
            val title = obj.optString("label", "").ifBlank { obj.optString("title", "") }.trim()
            if (title.isBlank()) return@mapNotNull null
            val art = obj.optJSONObject("art") ?: JSONObject()
            val poster = art.optString("poster", "").ifBlank {
                art.optString("thumb", "").ifBlank { obj.optString("thumbnail", "") }
            }
            val year = obj.optInt("year", 0).takeIf { it > 0 }?.toString().orEmpty()
            PlaybackHistoryEntry(
                key = "kodi:movie:$id",
                source = PlaybackHistorySource.KODI,
                kind = PlaybackHistoryKind.MOVIE,
                kodiId = id,
                filePath = obj.optString("file", ""),
                title = title,
                subtitle = year,
                poster = poster,
                wide = false,
                resumeSeconds = normalizeResume(resume, total, playCount),
                totalSeconds = total,
                lastPlayedAtMs = parseLastPlayedMillis(lastPlayed)
            )
        }
    }

    private fun parsePlayedEpisodes(rows: JSONArray?): List<PlaybackHistoryEntry> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val id = obj.optInt("episodeid", -1)
            if (id <= 0) return@mapNotNull null
            val lastPlayed = obj.optString("lastplayed", "")
            val playCount = obj.optInt("playcount", 0)
            val (resume, total) = parseResume(obj)
            if (lastPlayed.isBlank() && playCount <= 0 && resume <= 0) return@mapNotNull null
            val title = obj.optString("label", "").ifBlank { obj.optString("title", "") }.trim()
            if (title.isBlank()) return@mapNotNull null
            val art = obj.optJSONObject("art") ?: JSONObject()
            val poster = art.optString("thumb", "").ifBlank {
                art.optString("still", "").ifBlank {
                    art.optString("tvshow.poster", "").ifBlank { obj.optString("thumbnail", "") }
                }
            }
            val showTitle = obj.optString("showtitle", "").trim()
            val season = obj.optInt("season", -1)
            val episode = obj.optInt("episode", -1)
            val subtitle = if (showTitle.isNotBlank() && season >= 0 && episode >= 0) {
                String.format(Locale.US, "%s · S%02dE%02d", showTitle, season, episode)
            } else if (showTitle.isNotBlank()) {
                showTitle
            } else {
                ""
            }
            val tvShowId = obj.optInt("tvshowid", -1).takeIf { it > 0 }
            PlaybackHistoryEntry(
                key = "kodi:episode:$id",
                source = PlaybackHistorySource.KODI,
                kind = PlaybackHistoryKind.EPISODE,
                kodiId = id,
                filePath = obj.optString("file", ""),
                title = title,
                subtitle = subtitle,
                poster = poster,
                wide = true,
                tvShowId = tvShowId,
                seasonNumber = season.takeIf { it >= 0 },
                resumeSeconds = normalizeResume(resume, total, playCount),
                totalSeconds = total,
                lastPlayedAtMs = parseLastPlayedMillis(lastPlayed)
            )
        }
    }

    private fun parseResume(obj: JSONObject): Pair<Int, Int> {
        val resumeObj = obj.optJSONObject("resume")
        val position = resumeObj?.optInt("position", 0) ?: 0
        val resumeTotal = resumeObj?.optInt("total", 0) ?: 0
        val runtime = obj.optInt("runtime", 0)
        val total = if (resumeTotal > 0) resumeTotal else runtime.coerceAtLeast(0)
        return position.coerceAtLeast(0) to total
    }

    private fun normalizeResume(resumeSeconds: Int, totalSeconds: Int, playCount: Int): Int {
        if (resumeSeconds <= 0) return 0
        if (playCount > 0 && totalSeconds > 0 && resumeSeconds >= totalSeconds) return 0
        if (totalSeconds > 0 && resumeSeconds >= totalSeconds * PlaybackHistoryEntry.COMPLETE_RATIO) return 0
        return resumeSeconds
    }

    private val LAST_PLAYED_FORMAT: DateTimeFormatter =
        DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss", Locale.US)
}
