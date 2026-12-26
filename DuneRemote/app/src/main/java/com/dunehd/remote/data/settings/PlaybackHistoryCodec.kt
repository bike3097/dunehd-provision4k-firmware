package com.dunehd.remote.data.settings

import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackHistoryKind
import com.dunehd.remote.data.model.PlaybackHistorySource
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

    /** 去重、按最近播放倒序并截断上限。 */
    fun sanitize(entries: List<PlaybackHistoryEntry>): List<PlaybackHistoryEntry> {
        val byKey = LinkedHashMap<String, PlaybackHistoryEntry>()
        entries.forEach { entry ->
            val normalized = normalize(entry)
            val existing = byKey[normalized.key]
            if (existing == null || normalized.lastPlayedAtMs >= existing.lastPlayedAtMs) {
                byKey[normalized.key] = normalized
            }
        }
        return byKey.values
            .sortedWith(compareByDescending<PlaybackHistoryEntry> { it.lastPlayedAtMs }.thenBy { it.title })
            .take(MAX_ENTRIES)
    }

    private fun normalize(entry: PlaybackHistoryEntry): PlaybackHistoryEntry = entry.copy(
        key = entry.key.trim(),
        embyId = entry.embyId.trim(),
        filePath = entry.filePath.trim(),
        title = entry.title.trim(),
        subtitle = entry.subtitle.trim(),
        poster = entry.poster.trim(),
        resumeSeconds = entry.resumeSeconds.coerceAtLeast(0),
        totalSeconds = entry.totalSeconds.coerceAtLeast(0),
        lastPlayedAtMs = entry.lastPlayedAtMs.coerceAtLeast(0L)
    )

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
