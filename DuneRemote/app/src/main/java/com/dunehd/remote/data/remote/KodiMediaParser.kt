package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.MediaTrack
import com.dunehd.remote.data.model.MediaType
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlaybackStreamInfo
import com.dunehd.remote.data.model.PlaylistItem
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/** Kodi JSON-RPC 媒体字段解析；与网络调用分离，便于维护和复用。 */
object KodiMediaParser {
    private const val SECONDS_PER_MINUTE = 60
    private const val SECONDS_PER_HOUR = 3600

    fun sanitizePercentage(raw: Float): Float =
        if (raw.isFinite()) raw.coerceIn(0f, 100f) else 0f

    fun buildSubtitle(item: JSONObject?): String {
        val showTitle = item?.optString("showtitle", "").orEmpty()
        val season = item?.optInt("season", -1) ?: -1
        val episode = item?.optInt("episode", -1) ?: -1
        if (showTitle.isNotBlank() && season >= 0 && episode >= 0) {
            return String.format(Locale.US, "%s · S%02dE%02d", showTitle, season, episode)
        }
        if (showTitle.isNotBlank()) return showTitle
        val album = item?.optString("album", "").orEmpty()
        val artistSubtitle = buildArtistSubtitle(item?.optJSONArray("artist"), album)
        if (artistSubtitle.isNotBlank()) return artistSubtitle
        return album
    }

    private fun buildArtistSubtitle(artists: JSONArray?, album: String): String {
        if (artists == null || artists.length() == 0) return ""
        val names = (0 until artists.length())
            .mapNotNull { artists.optString(it, "").takeIf(String::isNotBlank) }
        return if (album.isNotBlank()) "${names.joinToString(" / ")} · $album" else names.joinToString(" / ")
    }

    fun parseKodiTime(obj: JSONObject?): Int {
        if (obj == null) return 0
        val hours = obj.optInt("hours", 0)
        val minutes = obj.optInt("minutes", 0)
        val seconds = obj.optInt("seconds", 0)
        return (hours * SECONDS_PER_HOUR + minutes * SECONDS_PER_MINUTE + seconds).coerceAtLeast(0)
    }

    fun parseTracks(array: JSONArray?): List<MediaTrack> {
        if (array == null) return emptyList()
        return (0 until array.length()).map { position ->
            val obj = array.optJSONObject(position) ?: JSONObject()
            val index = obj.optInt("index", position)
            val parts = listOf(
                obj.optString("language", ""),
                obj.optString("name", ""),
                obj.optString("codec", "")
            )
                .map(String::trim)
                .filter(String::isNotBlank)
                .distinctBy(String::lowercase)
            MediaTrack(index, parts.joinToString(" · "))
        }
    }

    fun parsePlaylistItems(array: JSONArray?): List<PlaylistItem> {
        if (array == null) return emptyList()
        return (0 until array.length()).mapNotNull { position ->
            val obj = array.optJSONObject(position)
            if (obj == null) {
                null
            } else {
                val title = obj.optString("title", "").ifBlank { obj.optString("label", "") }
                val subtitle = buildSubtitle(obj)
                PlaylistItem(index = position, title = title, subtitle = subtitle)
            }
        }
    }


    fun parseStreamInfo(item: JSONObject?, props: JSONObject?): PlaybackStreamInfo {
        val details = item?.optJSONObject("streamdetails")
        val video = details?.optJSONArray("video")?.optJSONObject(0)
        val audio = details?.optJSONArray("audio")?.optJSONObject(0)
        val currentAudio = props?.optJSONObject("currentaudiostream")
        val currentSubtitle = props?.optJSONObject("currentsubtitle")
        val subtitleEnabled = props?.optBoolean("subtitleenabled", false) == true

        val audioCodec = currentAudio?.optString("codec", "").orEmpty()
            .ifBlank { audio?.optString("codec", "").orEmpty() }
        val audioChannels = currentAudio?.optInt("channels", 0) ?: 0
        val resolvedAudioChannels = if (audioChannels > 0) audioChannels else audio?.optInt("channels", 0) ?: 0
        val audioLanguage = currentAudio?.optString("language", "").orEmpty()
            .ifBlank { audio?.optString("language", "").orEmpty() }
        val subtitleLanguage = if (!subtitleEnabled) {
            ""
        } else {
            currentSubtitle?.optString("language", "").orEmpty()
                .ifBlank { currentSubtitle?.optString("name", "").orEmpty() }
        }
        val rawFps = video?.optDouble("fps", 0.0) ?: 0.0
        return PlaybackStreamInfo(
            videoCodec = video?.optString("codec", "").orEmpty().uppercase(Locale.US),
            videoWidth = video?.optInt("width", 0) ?: 0,
            videoHeight = video?.optInt("height", 0) ?: 0,
            videoFps = if (rawFps.isFinite() && rawFps > 0.0) rawFps else 0.0,
            audioCodec = audioCodec.uppercase(Locale.US),
            audioChannels = resolvedAudioChannels,
            audioLanguage = audioLanguage,
            audioTitle = currentAudio?.optString("name", "").orEmpty(),
            subtitleLanguage = subtitleLanguage,
            subtitleEnabled = subtitleEnabled
        )
    }

    fun parseMonitorInfo(labels: Map<String, String>): MonitorInfo {
        fun value(label: String): String = labels[label].orEmpty().trim()
        fun first(vararg candidates: String): String = candidates
            .map(::value)
            .firstOrNull(String::isNotBlank)
            .orEmpty()
        val doviMajor = value(CoreElecInfoLabels.DOVI_VERSION_MAJOR)
        val doviMinor = value(CoreElecInfoLabels.DOVI_VERSION_MINOR)
        val doviVersion = when {
            doviMajor.isNotBlank() && doviMinor.isNotBlank() -> "$doviMajor.$doviMinor"
            doviMajor.isNotBlank() -> doviMajor
            else -> doviMinor
        }
        val hwDecoder = value(CoreElecInfoLabels.VIDEO_HW_DECODER)
            .let { it.equals("true", ignoreCase = true) || it == "1" }
        return MonitorInfo(
            cpuUsage = value(CoreElecInfoLabels.CPU_USAGE),
            cpuTemperature = value(CoreElecInfoLabels.CPU_TEMPERATURE),
            cpuFrequency = value(CoreElecInfoLabels.CPU_FREQUENCY),
            memoryUsed = value(CoreElecInfoLabels.MEMORY_USED),
            memoryTotal = value(CoreElecInfoLabels.MEMORY_TOTAL),
            memoryUsedPercent = value(CoreElecInfoLabels.MEMORY_USED_PERCENT),
            systemFps = value(CoreElecInfoLabels.SYSTEM_FPS),
            cacheLevel = value(CoreElecInfoLabels.CACHE_LEVEL),
            videoDecoder = value(CoreElecInfoLabels.VIDEO_DECODER),
            videoHardwareDecoder = hwDecoder,
            pixelFormat = first(CoreElecInfoLabels.AML_PIXEL_FORMAT, CoreElecInfoLabels.PIXEL_FORMAT),
            deinterlaceMethod = value(CoreElecInfoLabels.DEINTERLACE_METHOD),
            videoWidth = value(CoreElecInfoLabels.VIDEO_WIDTH),
            videoHeight = value(CoreElecInfoLabels.VIDEO_HEIGHT),
            videoScanType = value(CoreElecInfoLabels.VIDEO_SCAN_TYPE),
            videoFps = value(CoreElecInfoLabels.VIDEO_FPS),
            videoBitrate = value(CoreElecInfoLabels.VIDEO_BITRATE),
            videoDar = value(CoreElecInfoLabels.VIDEO_DAR),
            eoftGamut = value(CoreElecInfoLabels.EOFT_GAMUT),
            videoHdrType = value(CoreElecInfoLabels.VIDEO_HDR_TYPE),
            videoSourceHdrType = value(CoreElecInfoLabels.VIDEO_SOURCE_HDR_TYPE),
            doviVersion = doviVersion,
            doviProfile = value(CoreElecInfoLabels.DOVI_PROFILE),
            doviLevel = value(CoreElecInfoLabels.DOVI_LEVEL),
            audioDecoder = value(CoreElecInfoLabels.AUDIO_DECODER),
            audioBitsPerSample = value(CoreElecInfoLabels.AUDIO_BITS_PER_SAMPLE),
            audioSampleRate = value(CoreElecInfoLabels.AUDIO_SAMPLE_RATE),
            audioBitrate = first(CoreElecInfoLabels.AUDIO_BITRATE, CoreElecInfoLabels.AUDIO_LIVE_BITRATE),
            videoQueueLevel = value(CoreElecInfoLabels.VIDEO_QUEUE_LEVEL),
            audioQueueLevel = value(CoreElecInfoLabels.AUDIO_QUEUE_LEVEL),
            audioLanguage = value(CoreElecInfoLabels.AUDIO_LANGUAGE),
            subtitleLanguage = value(CoreElecInfoLabels.SUBTITLE_LANGUAGE),
            subtitleEnabled = value(CoreElecInfoLabels.SUBTITLE_ENABLED)
                .let { it.equals("true", ignoreCase = true) || it == "1" }
        )
    }


    fun playlistIdFor(mediaType: String): Int = when (mediaType) {
        MediaType.VIDEO -> 1
        MediaType.AUDIO -> 0
        MediaType.PICTURE -> 2
        else -> 0
    }
}
