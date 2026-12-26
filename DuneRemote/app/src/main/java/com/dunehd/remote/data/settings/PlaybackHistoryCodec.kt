package com.dunehd.remote.data.settings

import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
import java.util.Locale
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** 历史播放的 SharedPreferences JSON 编解码；损坏条目跳过，重复 key 取最近播放。 */
object PlaybackHistoryCodec {
    const val MAX_ENTRIES = 300

    fun encode(entries: List<PlaybackHistoryEntry>): String {
        val array = JSONArray()
        sanitize(entries).forEach { entry ->
            array.put(
                JSONObject()
                    .put("key", entry.key)
                    .put("source", entry.source.name)
                    .put("kind", entry.kind.name)
                    .put("kodiId", entry.kodiId ?: JSONObject.NULL)
                    .put("embyId", entry.embyId)
                    .put("filePath", entry.filePath)
                    .put("title", entry.title)
                    .put("subtitle", entry.subtitle)
                    .put("poster", entry.poster)
                    .put("wide", entry.wide)
                    .put("tvShowId", entry.tvShowId ?: JSONObject.NULL)
                    .put("seasonNumber", entry.seasonNumber ?: JSONObject.NULL)
                    .put("resumeSeconds", entry.resumeSeconds)
                    .put("totalSeconds", entry.totalSeconds)
                    .put("lastPlayedAtMs", entry.lastPlayedAtMs)
            )
        }
        return array.toString()
    }

    fun decode(raw: String?): List<PlaybackHistoryEntry> {
        if (raw.isNullOrBlank()) return emptyList()
        val array = try {
            JSONArray(raw)
        } catch (_: JSONException) {
            return emptyList()
        }
        val entries = mutableListOf<PlaybackHistoryEntry>()
        for (index in 0 until array.length()) {
            val obj = array.optJSONObject(index) ?: continue
            parseEntry(obj)?.let { entries += it }
        }
        return sanitize(entries)
    }

    /**
     * [R262] 去重、按最近播放倒序并截断上限。
     * R262: 同一部影片/同一集可能同时出现 Kodi 电影库条目、Emby 条目、流式播放快照
     * (kodi:file:...) 或文件名条目（.bluray.iso）；仅按 key 去重会留下重复卡片和
     * 「其他」分类。这里按规范化内容身份合并，优先保留资源库/Emby 元数据。
     */
    @Suppress("CyclomaticComplexMethod")
    fun sanitize(entries: List<PlaybackHistoryEntry>): List<PlaybackHistoryEntry> {
        val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
        entries.forEach { entry ->
            val normalized = normalize(entry)
            val existing = byKey[normalized.key]
            if (existing == null || normalized.lastPlayedAtMs >= existing.lastPlayedAtMs) {
                byKey[normalized.key] = normalized
            }
        }
        val byIdentity = LinkedHashMap<String, PlaybackHistoryEntry>()
        byKey.values.forEach { normalized ->
            val identity = canonicalIdentity(normalized)
            val existing = byIdentity[identity]
            byIdentity[identity] = if (existing == null) normalized else merge(existing, normalized)
        }
        return byIdentity.values
            .sortedWith(compareByDescending<PlaybackHistoryEntry> { it.lastPlayedAtMs }.thenBy { it.title })
            .take(MAX_ENTRIES)
    }

    /** 供历史控制器在合并去重后找回当前播放条目对应的规范 key。 */
    fun sameIdentity(a: PlaybackHistoryEntry, b: PlaybackHistoryEntry): Boolean =
        canonicalIdentity(normalize(a)) == canonicalIdentity(normalize(b))

    internal fun canonicalIdentity(entry: PlaybackHistoryEntry): String {
        val title = stripVideoExtension(entry.title)
        val subtitle = entry.subtitle.trim()
        val episode = EPISODE_RE.find(subtitle) ?: EPISODE_RE.find(title)
        if (entry.kind == PlaybackHistoryKind.EPISODE ||
            (entry.kind != PlaybackHistoryKind.MOVIE && episode != null && hasEpisodeMarker(title, subtitle))
        ) {
            if (episode != null) {
                val groups = episode.groups
                val season = (groups[1] ?: groups[3])?.value?.toIntOrNull()
                val number = (groups[2] ?: groups[4])?.value?.toIntOrNull()
                val show = subtitle.substringBefore("·").ifBlank { title }
                val showKey = normalizeText(show)
                if (season != null && number != null) {
                    return "episode|${showKey.ifBlank { "unknown" }}|s${season}e$number"
                }
            }
            val show = subtitle.substringBefore("·").ifBlank { title }
            return "episode|${normalizeText(show)}|${normalizeText(title)}"
        }
        val year = extractYear(subtitle).ifBlank { extractYear(title) }
        val base = normalizeText(stripYearTokens(stripTechnicalTags(title))).ifBlank {
            normalizeText(stripExtension(entry.filePath.substringAfterLast('/')))
        }
        return "movie|$base|$year"
    }

    private fun normalize(entry: PlaybackHistoryEntry): PlaybackHistoryEntry {
        val cleanedTitle = stripVideoExtension(entry.title).ifBlank { entry.title.trim() }
        val combined = "${entry.title} ${entry.subtitle}"
        val looksEpisode = EPISODE_RE.containsMatchIn(combined) &&
            hasEpisodeMarker(entry.title, entry.subtitle)
        val looksMovieFile = isMovieDiscFile(entry.title) || isMovieDiscFile(entry.filePath)
        val kind = when {
            entry.kind == PlaybackHistoryKind.EPISODE -> PlaybackHistoryKind.EPISODE
            entry.kind == PlaybackHistoryKind.MOVIE -> PlaybackHistoryKind.MOVIE
            looksEpisode && entry.kind == PlaybackHistoryKind.OTHER -> PlaybackHistoryKind.EPISODE
            looksMovieFile -> PlaybackHistoryKind.MOVIE
            else -> entry.kind
        }
        val year = extractYear(entry.subtitle).ifBlank { extractYear(entry.title) }
        var subtitle = entry.subtitle.trim()
        if (kind == PlaybackHistoryKind.MOVIE && subtitle.isBlank() && year.isNotBlank()) {
            subtitle = year
        }
        return entry.copy(
            key = entry.key.trim(),
            embyId = entry.embyId.trim(),
            filePath = entry.filePath.trim(),
            title = cleanedTitle,
            subtitle = subtitle,
            poster = entry.poster.trim(),
            resumeSeconds = entry.resumeSeconds.coerceAtLeast(0),
            totalSeconds = entry.totalSeconds.coerceAtLeast(0),
            lastPlayedAtMs = entry.lastPlayedAtMs.coerceAtLeast(0L),
            kind = kind
        )
    }

    private fun merge(a: PlaybackHistoryEntry, b: PlaybackHistoryEntry): PlaybackHistoryEntry {
        val primary = when {
            score(b) > score(a) -> b
            score(a) > score(b) -> a
            b.lastPlayedAtMs > a.lastPlayedAtMs -> b
            else -> a
        }
        val secondary = if (primary === a) b else a
        val newest = if (b.lastPlayedAtMs > a.lastPlayedAtMs) b else a
        val progress = if (newest.resumeSeconds > 0 || newest.totalSeconds > 0) newest else primary
        val kind = listOf(primary.kind, secondary.kind).let { kinds ->
            if (PlaybackHistoryKind.MOVIE in kinds) PlaybackHistoryKind.MOVIE
            else if (PlaybackHistoryKind.EPISODE in kinds) PlaybackHistoryKind.EPISODE
            else PlaybackHistoryKind.OTHER
        }
        val kodiId = primary.kodiId ?: secondary.kodiId
        val embyId = primary.embyId.ifBlank { secondary.embyId }
        val source = when {
            kodiId != null && kind != PlaybackHistoryKind.OTHER -> PlaybackHistorySource.KODI
            embyId.isNotBlank() && (primary.source == PlaybackHistorySource.EMBY ||
                secondary.source == PlaybackHistorySource.EMBY) -> PlaybackHistorySource.EMBY
            else -> primary.source
        }
        val key = when {
            source == PlaybackHistorySource.KODI && kodiId != null && kind == PlaybackHistoryKind.MOVIE &&
                primary.key.startsWith("kodi:file:") && secondary.key.startsWith("kodi:movie:") -> secondary.key
            source == PlaybackHistorySource.KODI && kodiId != null && kind == PlaybackHistoryKind.EPISODE &&
                primary.key.startsWith("kodi:file:") && secondary.key.startsWith("kodi:episode:") -> secondary.key
            else -> primary.key
        }
        val subtitle = mergeSubtitle(primary, secondary, kind)
        val title = listOf(primary.title, secondary.title)
            .map { stripVideoExtension(it) }
            .firstOrNull { it.isNotBlank() && !isMovieDiscFile(it) }
            ?: primary.title
        return primary.copy(
            key = key,
            source = source,
            kind = kind,
            kodiId = kodiId,
            embyId = embyId,
            filePath = primary.filePath.ifBlank { secondary.filePath },
            title = title,
            subtitle = subtitle,
            poster = primary.poster.ifBlank { secondary.poster },
            wide = primary.wide || secondary.wide,
            tvShowId = primary.tvShowId ?: secondary.tvShowId,
            seasonNumber = primary.seasonNumber ?: secondary.seasonNumber,
            resumeSeconds = if (progress.resumeSeconds > 0) progress.resumeSeconds else maxOf(a.resumeSeconds, b.resumeSeconds),
            totalSeconds = if (progress.totalSeconds > 0) progress.totalSeconds else maxOf(a.totalSeconds, b.totalSeconds),
            lastPlayedAtMs = maxOf(a.lastPlayedAtMs, b.lastPlayedAtMs)
        )
    }

    private fun mergeSubtitle(
        primary: PlaybackHistoryEntry,
        secondary: PlaybackHistoryEntry,
        kind: PlaybackHistoryKind
    ): String {
        if (kind == PlaybackHistoryKind.MOVIE) {
            val year = extractYear(primary.subtitle).ifBlank {
                extractYear(secondary.subtitle).ifBlank { extractYear(primary.title) }
            }
            if (year.isNotBlank()) return year
        }
        return primary.subtitle.ifBlank { secondary.subtitle }
    }

    private fun score(entry: PlaybackHistoryEntry): Int = when {
        entry.kodiId != null && entry.kind != PlaybackHistoryKind.OTHER -> 4
        entry.embyId.isNotBlank() -> 3
        entry.kodiId != null -> 2
        entry.filePath.isNotBlank() -> 1
        else -> 0
    }

    private fun hasEpisodeMarker(title: String, subtitle: String): Boolean =
        EPISODE_RE.containsMatchIn(title) || EPISODE_RE.containsMatchIn(subtitle) ||
            subtitle.contains("·") || title.contains("x", ignoreCase = true) && EPISODE_RE.containsMatchIn(title)

    private fun isMovieDiscFile(value: String): Boolean =
        DISC_EXT_RE.containsMatchIn(value.trim())

    private fun stripVideoExtension(value: String): String {
        var result = value.trim()
        repeat(2) { result = result.replace(VIDEO_EXT_RE, "").trim() }
        return result
    }

    private fun stripExtension(value: String): String =
        value.trim().substringBefore('?').replace(VIDEO_EXT_RE, "").trim()

    private fun extractYear(value: String): String = YEAR_RE.find(value)?.value.orEmpty()

    private fun stripYearTokens(value: String): String =
        value.replace(YEAR_PAREN_RE, " ").replace(TRAILING_YEAR_RE, " ").trim()

    private fun stripTechnicalTags(value: String): String =
        value.replace(TECHNICAL_TAG_RE, " ").replace(Regex("\\s+"), " ").trim()

    private fun normalizeText(value: String): String =
        value.lowercase(Locale.US)
            .replace(Regex("[^a-z0-9\\u4e00-\\u9fff]+"), "")

    private val VIDEO_EXT_RE = Regex(
        """\.(?:bluray\.iso|iso|mkv|mp4|m4v|ts|m2ts|mts|avi|mov|wmv|flv|rmvb|webm|mpg|mpeg|vob|strm)$""",
        RegexOption.IGNORE_CASE
    )
    private val DISC_EXT_RE = Regex("""\.(?:bluray\.iso|iso)$""", RegexOption.IGNORE_CASE)
    private val YEAR_RE = Regex("""(?<!\d)(19\d{2}|20\d{2})(?!\d)""")
    private val YEAR_PAREN_RE = Regex("""[（(]\s*(?:19|20)\d{2}\s*[）)]""")
    private val TRAILING_YEAR_RE = Regex("""\s+(?:19|20)\d{2}\s*$""")
    private val TECHNICAL_TAG_RE = Regex(
        """(?i)\b(?:bluray|blu-ray|remux|uhd|4k|2160p|1080p|720p|hdr10?|dolby[ .]?vision|dv|atmos|truehd|dts(?:-hd)?|imax|10bit|hevc|x265|h265|avc)\b"""
    )
    private val EPISODE_RE = Regex("""(?i)S(\d{1,2})\s*E(\d{1,2})|(?<!\d)(\d{1,2})x(\d{1,2})(?!\d)""")

    private fun parseEntry(obj: JSONObject): PlaybackHistoryEntry? {
        val key = obj.optString("key", "").trim()
        val title = obj.optString("title", "").trim()
        if (key.isBlank() || title.isBlank()) return null
        val source = enumOrNull<PlaybackHistorySource>(obj.optString("source", "")) ?: return null
        val kind = enumOrNull<PlaybackHistoryKind>(obj.optString("kind", "")) ?: return null
        return PlaybackHistoryEntry(
            key = key,
            source = source,
            kind = kind,
            kodiId = obj.optInt("kodiId", -1).takeIf { it > 0 },
            embyId = obj.optString("embyId", ""),
            filePath = obj.optString("filePath", ""),
            title = title,
            subtitle = obj.optString("subtitle", ""),
            poster = obj.optString("poster", ""),
            wide = obj.optBoolean("wide", false),
            tvShowId = obj.optInt("tvShowId", -1).takeIf { it > 0 },
            seasonNumber = obj.optInt("seasonNumber", -1).takeIf { it >= 0 },
            resumeSeconds = obj.optInt("resumeSeconds", 0),
            totalSeconds = obj.optInt("totalSeconds", 0),
            lastPlayedAtMs = obj.optLong("lastPlayedAtMs", 0L)
        )
    }

    private inline fun <reified T : Enum<T>> enumOrNull(raw: String): T? =
        enumValues<T>().firstOrNull { it.name == raw }
}
