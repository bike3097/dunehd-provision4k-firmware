package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItem
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.model.EmbyMediaSource
import com.dunehd.remote.data.model.EmbyPage
import com.dunehd.remote.data.model.EmbyPerson
import com.dunehd.remote.data.model.EmbyScanState
import com.dunehd.remote.data.model.EmbySession
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** 构造 Emby 图片地址，并限制只在当前服务器同源地址上附带访问令牌。 */
object EmbyImageUrl {
    fun build(baseUrl: String, itemId: String, imageType: String, tag: String, maxWidth: Int): String {
        val base = EmbyConfig.normalizeServerUrl(baseUrl)
        if (base.isBlank() || itemId.isBlank()) return ""
        val encodedId = encodePathSegment(itemId)
        val query = buildString {
            append("maxWidth=").append(maxWidth)
            if (tag.isNotBlank()) append("&tag=").append(encodeQuery(tag))
        }
        return "$base/Items/$encodedId/Images/${encodePathSegment(imageType)}?$query"
    }

    fun shouldAttachToken(baseUrl: String, url: String): Boolean = runCatching {
        val base = URL(EmbyConfig.normalizeServerUrl(baseUrl))
        val target = URL(url)
        val basePort = if (base.port != -1) base.port else if (base.protocol.equals("https", true)) 443 else 80
        val targetPort = if (target.port != -1) target.port else if (target.protocol.equals("https", true)) 443 else 80
        base.protocol.equals(target.protocol, ignoreCase = true) &&
            base.host.equals(target.host, ignoreCase = true) &&
            basePort == targetPort
    }.getOrDefault(false)

    private fun encodePathSegment(value: String): String =
        URLEncoder.encode(value, Charsets.UTF_8.name()).replace("+", "%20")

    private fun encodeQuery(value: String): String =
        URLEncoder.encode(value, Charsets.UTF_8.name()).replace("+", "%20")
}

/** Emby REST API JSON 解析；与网络客户端分离，便于 JVM 回归测试。 */
@Suppress("TooManyFunctions")
object EmbyParser {

    fun parseAuth(json: JSONObject): EmbySession? {
        val token = json.optString("AccessToken").ifBlank { json.optString("accessToken") }
        val user = json.optJSONObject("User") ?: return null
        val userId = user.optString("Id").ifBlank { user.optString("id") }
        if (token.isBlank() || userId.isBlank()) return null
        return EmbySession(
            accessToken = token,
            userId = userId,
            userName = user.optString("Name"),
            serverId = json.optString("ServerId").ifBlank { json.optString("serverId") },
            deviceId = json.optString("DeviceId")
        )
    }

    fun parsePublicServerInfo(json: JSONObject): Pair<String, String> {
        val name = json.optString("ServerName").ifBlank { json.optString("ProductName") }
        val version = json.optString("Version")
        return name to version
    }

    fun parseViews(json: JSONObject, config: EmbyConfig): List<EmbyLibraryView> {
        val rows = json.optJSONArray("Items") ?: return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val id = obj.optString("Id")
            val name = obj.optString("Name")
            if (id.isBlank() || name.isBlank()) return@mapNotNull null
            val primaryTag = obj.optJSONObject("ImageTags")?.optString("Primary").orEmpty()
            val backdropTag = firstBackdropTag(obj)
            EmbyLibraryView(
                id = id,
                name = name,
                collectionType = obj.optString("CollectionType"),
                posterUrl = if (primaryTag.isBlank()) "" else EmbyImageUrl.build(
                    config.baseUrl, id, "Primary", primaryTag, VIEW_IMAGE_WIDTH
                ),
                backdropUrl = if (backdropTag.isBlank()) "" else EmbyImageUrl.build(
                    config.baseUrl, id, "Backdrop", backdropTag, BACKDROP_IMAGE_WIDTH
                )
            )
        }
    }

    fun parseItemsPage(json: JSONObject, config: EmbyConfig, start: Int = 0): EmbyPage {
        val rows = json.optJSONArray("Items") ?: JSONArray()
        val items = (0 until rows.length()).mapNotNull { index ->
            rows.optJSONObject(index)?.let { parseItem(it, config) }
        }
        val total = if (json.has("TotalRecordCount")) {
            json.optInt("TotalRecordCount", items.size)
        } else {
            start + items.size
        }
        return EmbyPage(
            items = items,
            total = total,
            hasMore = total > start + items.size
        )
    }

    fun parseItemDetail(json: JSONObject, config: EmbyConfig): EmbyItemDetail {
        val base = parseItem(json, config) ?: throw JSONException("Emby item has no Id or Name")
        val people = parsePeople(json.optJSONArray("People"), config)
        val cast = people.filter { it.type.equals("Actor", ignoreCase = true) || it.type.isBlank() }
            .ifEmpty { people }
        val directors = people.filter { it.type.equals("Director", ignoreCase = true) }.map { it.name }.distinct()
        val writers = people.filter {
            it.type.equals("Writer", ignoreCase = true) || it.type.equals("Producer", ignoreCase = true)
        }.map { it.name }.distinct()
        val sources = parseMediaSources(json.optJSONArray("MediaSources"))
        val path = base.path.ifBlank { sources.firstOrNull()?.path.orEmpty() }
        val container = base.container.ifBlank { sources.firstOrNull()?.container.orEmpty() }
        return EmbyItemDetail(
            item = base.copy(path = path, container = container),
            taglines = readStringList(json.optJSONArray("Taglines")),
            cast = cast,
            directors = directors,
            writers = writers,
            studios = parseNamedObjects(json.optJSONArray("Studios")),
            countries = readStringList(json.optJSONArray("ProductionLocations")),
            mediaSources = sources
        )
    }

    fun parseScanState(json: JSONArray?): EmbyScanState {
        if (json == null) return EmbyScanState()
        val tasks = (0 until json.length()).mapNotNull { json.optJSONObject(it) }
        val refreshTasks = tasks.filter(::isRefreshTask).map(::parseScanTask)
        return refreshTasks.firstOrNull { it.isRunning } ?: refreshTasks.firstOrNull() ?: EmbyScanState()
    }

    private fun isRefreshTask(task: JSONObject): Boolean {
        val key = task.optString("Key")
        val name = task.optString("Name")
        return key.equals("RefreshLibrary", ignoreCase = true) ||
            key.contains("RefreshLibrary", ignoreCase = true) ||
            name.contains("Scan Media Library", ignoreCase = true)
    }

    private fun parseScanTask(task: JSONObject): EmbyScanState {
        val progress = if (task.has("CurrentProgressPercentage") && !task.isNull("CurrentProgressPercentage")) {
            task.optDouble("CurrentProgressPercentage", 0.0).toInt().coerceIn(0, 100)
        } else {
            null
        }
        return EmbyScanState(
            state = task.optString("State", "Idle"),
            progress = progress,
            lastEndTime = task.optJSONObject("LastExecutionResult")?.optString("EndTimeUtc").orEmpty()
        )
    }

    private fun parseItem(obj: JSONObject, config: EmbyConfig): EmbyItem? {
        val id = obj.optString("Id")
        val title = obj.optString("Name").ifBlank { obj.optString("SortName") }
        if (id.isBlank() || title.isBlank()) return null
        val type = obj.optString("Type")
        val year = obj.optInt("ProductionYear", 0).takeIf { it > 0 }
        val rating = obj.optDouble("CommunityRating", 0.0).takeIf { it > 0.0 }
        val seasonNumber = intOrNull(obj, "ParentIndexNumber")
            ?: if (type.equals("Season", true)) intOrNull(obj, "IndexNumber") else null
        val episodeNumber = if (type.equals("Episode", true)) intOrNull(obj, "IndexNumber") else null
        val seriesName = obj.optString("SeriesName")
        val seriesId = obj.optString("SeriesId")
        val posterUrl = parsePosterUrl(obj, id, seriesId, config)
        val backdropUrl = parseBackdropUrl(obj, id, posterUrl, config)
        val userData = obj.optJSONObject("UserData")
        val firstSource = obj.optJSONArray("MediaSources")?.optJSONObject(0)
        return EmbyItem(
            id = id,
            type = type,
            title = title,
            originalTitle = obj.optString("OriginalTitle"),
            subtitle = parseSubtitle(type, seasonNumber, episodeNumber, seriesName, year),
            year = year,
            overview = obj.optString("Overview"),
            rating = rating,
            officialRating = obj.optString("OfficialRating"),
            runtimeMinutes = ticksToMinutes(obj.optLong("RunTimeTicks", 0L)),
            genres = readStringList(obj.optJSONArray("Genres")),
            posterUrl = posterUrl,
            backdropUrl = backdropUrl,
            played = userData?.optBoolean("Played", false) ?: false,
            favorite = userData?.optBoolean("IsFavorite", false) ?: false,
            playbackPositionTicks = userData?.optLong("PlaybackPositionTicks", 0L) ?: 0L,
            seriesName = seriesName,
            seriesId = seriesId,
            seasonNumber = seasonNumber,
            episodeNumber = episodeNumber,
            path = obj.optString("Path").ifBlank { firstSource?.optString("Path").orEmpty() },
            container = obj.optString("Container").ifBlank { firstSource?.optString("Container").orEmpty() }
        )
    }

    private fun parsePosterUrl(obj: JSONObject, id: String, seriesId: String, config: EmbyConfig): String {
        val primaryTag = obj.optJSONObject("ImageTags")?.optString("Primary").orEmpty()
        if (primaryTag.isNotBlank()) {
            return EmbyImageUrl.build(config.baseUrl, id, "Primary", primaryTag, POSTER_IMAGE_WIDTH)
        }
        val seriesTag = obj.optString("SeriesPrimaryImageTag")
        if (seriesId.isNotBlank() && seriesTag.isNotBlank()) {
            return EmbyImageUrl.build(config.baseUrl, seriesId, "Primary", seriesTag, POSTER_IMAGE_WIDTH)
        }
        return ""
    }

    private fun parseBackdropUrl(obj: JSONObject, id: String, posterUrl: String, config: EmbyConfig): String {
        val backdropTag = firstBackdropTag(obj)
        if (backdropTag.isNotBlank()) {
            return EmbyImageUrl.build(config.baseUrl, id, "Backdrop", backdropTag, BACKDROP_IMAGE_WIDTH)
        }
        val parentId = obj.optString("ParentBackdropItemId")
        val parentTag = obj.optJSONArray("ParentBackdropImageTags")?.optString(0).orEmpty()
        if (parentId.isNotBlank() && parentTag.isNotBlank()) {
            return EmbyImageUrl.build(config.baseUrl, parentId, "Backdrop", parentTag, BACKDROP_IMAGE_WIDTH)
        }
        return posterUrl
    }

    private fun parseSubtitle(
        type: String,
        seasonNumber: Int?,
        episodeNumber: Int?,
        seriesName: String,
        year: Int?
    ): String = when {
        type.equals("Episode", true) && seasonNumber != null && episodeNumber != null ->
            String.format(Locale.US, "S%02dE%02d", seasonNumber, episodeNumber)
        type.equals("Episode", true) ->
            listOfNotNull(seriesName.takeIf(String::isNotBlank), episodeNumber?.let { "E$it" }).joinToString(" · ")
        else -> year?.toString().orEmpty()
    }

    private fun parsePeople(rows: JSONArray?, config: EmbyConfig): List<EmbyPerson> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val name = obj.optString("Name").trim()
            if (name.isBlank()) return@mapNotNull null
            val personId = obj.optString("Id")
            val tag = obj.optString("PrimaryImageTag")
            val imageUrl = if (personId.isNotBlank() && tag.isNotBlank()) {
                EmbyImageUrl.build(config.baseUrl, personId, "Primary", tag, PERSON_IMAGE_WIDTH)
            } else {
                ""
            }
            EmbyPerson(
                id = personId,
                name = name,
                role = obj.optString("Role"),
                type = obj.optString("Type"),
                imageUrl = imageUrl
            )
        }
    }

    private fun parseMediaSources(rows: JSONArray?): List<EmbyMediaSource> {
        if (rows == null) return emptyList()
        return (0 until rows.length()).mapNotNull { index ->
            val obj = rows.optJSONObject(index) ?: return@mapNotNull null
            val streams = obj.optJSONArray("MediaStreams")
            var videoCodec = ""
            var width = 0
            var height = 0
            var audioCodec = ""
            var channels = 0
            if (streams != null) {
                for (i in 0 until streams.length()) {
                    val stream = streams.optJSONObject(i) ?: continue
                    when (stream.optString("Type").lowercase()) {
                        "video" -> if (videoCodec.isBlank()) {
                            videoCodec = stream.optString("Codec")
                            width = stream.optInt("Width", 0)
                            height = stream.optInt("Height", 0)
                        }
                        "audio" -> if (audioCodec.isBlank()) {
                            audioCodec = stream.optString("Codec")
                            channels = stream.optInt("Channels", 0)
                        }
                    }
                }
            }
            EmbyMediaSource(
                id = obj.optString("Id"),
                name = obj.optString("Name"),
                path = obj.optString("Path"),
                container = obj.optString("Container"),
                bitrate = obj.optLong("Bitrate", 0L),
                sizeBytes = obj.optLong("Size", 0L),
                runtimeMinutes = ticksToMinutes(obj.optLong("RunTimeTicks", 0L)),
                videoCodec = videoCodec,
                videoWidth = width,
                videoHeight = height,
                audioCodec = audioCodec,
                audioChannels = channels
            )
        }
    }

    private fun firstBackdropTag(obj: JSONObject): String =
        obj.optJSONArray("BackdropImageTags")?.optString(0).orEmpty()

    private fun intOrNull(obj: JSONObject, key: String): Int? =
        if (obj.has(key) && !obj.isNull(key)) obj.optInt(key).takeIf { obj.optInt(key) >= 0 } else null

    private fun readStringList(array: JSONArray?): List<String> {
        if (array == null) return emptyList()
        return (0 until array.length()).mapNotNull { index ->
            array.optString(index).takeIf(String::isNotBlank)
        }
    }

    private fun parseNamedObjects(array: JSONArray?): List<String> {
        if (array == null) return emptyList()
        return (0 until array.length()).mapNotNull { index ->
            val obj = array.optJSONObject(index) ?: return@mapNotNull null
            obj.optString("Name").takeIf(String::isNotBlank)
        }
    }

    private fun ticksToMinutes(ticks: Long): Int? {
        if (ticks <= 0L) return null
        val minutes = ((ticks + TICKS_PER_MINUTE / 2) / TICKS_PER_MINUTE).toInt()
        return minutes.takeIf { it > 0 }
    }

    private const val TICKS_PER_MINUTE = 600_000_000L
    private const val POSTER_IMAGE_WIDTH = 480
    private const val VIEW_IMAGE_WIDTH = 600
    private const val BACKDROP_IMAGE_WIDTH = 1600
    private const val PERSON_IMAGE_WIDTH = 200
}
