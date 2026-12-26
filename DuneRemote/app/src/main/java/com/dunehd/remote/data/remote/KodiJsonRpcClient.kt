package com.dunehd.remote.data.remote

import android.util.Base64
import androidx.annotation.StringRes
import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkPolicyViolation
import com.dunehd.remote.core.singleLineSummary
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryCategory
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.LibraryRequest
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
import com.dunehd.remote.data.model.PvrBroadcast
import com.dunehd.remote.data.model.PvrChannel
import com.dunehd.remote.data.model.PvrParser
import com.dunehd.remote.data.model.PvrTimer
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.PlaybackTracks
import com.dunehd.remote.data.model.PlaylistSelection
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.ServerInfo
import java.io.IOException
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

class KodiRpcException(
    @StringRes val messageRes: Int,
    val formatArgs: List<Any> = emptyList(),
    cause: Throwable? = null
) : Exception(cause)

/**
 * 极简 Kodi JSON-RPC 2.0 HTTP 客户端。
 * 使用 HttpURLConnection 以避免引入额外网络依赖，所有请求在 IO 线程执行。
 */
class KodiJsonRpcClient {

    private val requestIdGenerator = RequestIdGenerator()

    suspend fun getServerInfo(config: DeviceConfig): ServerInfo = withContext(Dispatchers.IO) {
        val root = call(
            config,
            method = "Application.GetProperties",
            params = JSONObject().put(
                "properties",
                JSONArray(listOf("name", "version"))
            )
        )
        val result = root.optJSONObject("result") ?: JSONObject()
        val versionObj = result.optJSONObject("version")
        val major = versionObj?.optInt("major", 0) ?: 0
        val minor = versionObj?.optInt("minor", 0) ?: 0
        val revision = versionObj?.optString("revision", "").orEmpty()
        val version = buildString {
            append(major).append('.').append(minor)
            if (revision.isNotBlank() && revision != "0") append('.').append(revision)
        }
        ServerInfo(
            name = result.optString("name", "Kodi"),
            version = version
        )
    }

    suspend fun sendAction(config: DeviceConfig, action: RemoteAction) = withContext(Dispatchers.IO) {
        if (action == RemoteAction.HOME) {
            // Kodi 21 ActionTranslator 没有 home 动作，通过 GUI.ActivateWindow 打开 home 窗口。
            call(
                config,
                method = "GUI.ActivateWindow",
                params = JSONObject().put("window", "home")
            )
        } else {
            call(
                config,
                method = "Input.ExecuteAction",
                params = JSONObject().put("action", action.action)
            )
        }
        Unit
    }

    suspend fun fetchMonitorInfo(config: DeviceConfig): MonitorInfo = withContext(Dispatchers.IO) {
        val root = call(
            config,
            method = "XBMC.GetInfoLabels",
            params = JSONObject().put(
                "labels",
                JSONArray(CoreElecInfoLabels.ALL_LABELS)
            )
        )
        val result = root.optJSONObject("result")
        val labels = CoreElecInfoLabels.ALL_LABELS.associateWith { label ->
            result?.optString(label, "").orEmpty()
        }
        KodiMediaParser.parseMonitorInfo(labels)
    }

    suspend fun shutdown(config: DeviceConfig) = withContext(Dispatchers.IO) {
        call(config, method = "System.Shutdown")
        Unit
    }

    suspend fun takeScreenshot(config: DeviceConfig) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "Input.ExecuteAction",
            params = JSONObject().put("action", "screenshot")
        )
        Unit
    }

    suspend fun fetchPvrChannels(config: DeviceConfig): List<PvrChannel> = withContext(Dispatchers.IO) {
        val root = call(
            config,
            method = "PVR.GetChannels",
            params = JSONObject()
                .put("channelgroupid", "alltv")
                .put("properties", JSONArray().put("channelnumber"))
        )
        PvrParser.parseChannels(root)
    }

    suspend fun fetchPvrBroadcasts(config: DeviceConfig, channelId: Int): List<PvrBroadcast> =
        withContext(Dispatchers.IO) {
            val root = call(
                config,
                method = "PVR.GetBroadcasts",
                params = JSONObject()
                    .put("channelid", channelId)
                    .put(
                        "properties",
                        JSONArray(listOf("title", "starttime", "endtime", "hastimer", "isactive"))
                    )
            )
            PvrParser.parseBroadcasts(root, channelId)
        }

    suspend fun fetchPvrTimers(config: DeviceConfig): List<PvrTimer> = withContext(Dispatchers.IO) {
        val root = call(
            config,
            method = "PVR.GetTimers",
            params = JSONObject().put(
                "properties",
                JSONArray(listOf("title", "starttime", "endtime", "state"))
            )
        )
        PvrParser.parseTimers(root)
    }

    suspend fun addPvrTimer(config: DeviceConfig, broadcastId: Int) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "PVR.AddTimer",
            params = JSONObject().put("broadcastid", broadcastId)
        )
        Unit
    }

    suspend fun deletePvrTimer(config: DeviceConfig, timerId: Int) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "PVR.DeleteTimer",
            params = JSONObject().put("timerid", timerId)
        )
        Unit
    }

    suspend fun sendText(config: DeviceConfig, text: String) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "Input.SendText",
            params = JSONObject().put("text", text).put("done", true)
        )
        Unit
    }

    suspend fun fetchPlaybackTracks(config: DeviceConfig): PlaybackTracks = withContext(Dispatchers.IO) {
        val player = requireActivePlayer(config)
        val root = call(
            config,
            method = "Player.GetProperties",
            params = JSONObject()
                .put("playerid", player.first)
                .put(
                    "properties",
                    JSONArray(
                        listOf(
                            "currentaudiostream", "audiostreams",
                            "subtitleenabled", "currentsubtitle", "subtitles"
                        )
                    )
                )
        )
        val result = root.optJSONObject("result") ?: JSONObject()
        val currentAudio = result.optJSONObject("currentaudiostream")?.optInt("index", -1) ?: -1
        val subtitleEnabled = result.optBoolean("subtitleenabled", false)
        val currentSubtitle = result.optJSONObject("currentsubtitle")
        val currentSubtitleIndex = if (subtitleEnabled && currentSubtitle != null) {
            currentSubtitle.optInt("index", -1).takeIf { it >= 0 }
        } else {
            null
        }
        PlaybackTracks(
            playerId = player.first,
            audioTracks = KodiMediaParser.parseTracks(result.optJSONArray("audiostreams")),
            currentAudioIndex = currentAudio,
            subtitleTracks = KodiMediaParser.parseTracks(result.optJSONArray("subtitles")),
            currentSubtitleIndex = currentSubtitleIndex,
            subtitleEnabled = subtitleEnabled
        )
    }

    suspend fun setAudioTrack(config: DeviceConfig, playerId: Int, streamIndex: Int) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "Player.SetAudioStream",
            params = JSONObject().put("playerid", playerId).put("stream", streamIndex)
        )
        Unit
    }

    suspend fun setSubtitle(config: DeviceConfig, playerId: Int, subtitleIndex: Int?) = withContext(Dispatchers.IO) {
        val subtitleValue: Any = subtitleIndex ?: SUBTITLE_OFF
        call(
            config,
            method = "Player.SetSubtitle",
            params = JSONObject()
                .put("playerid", playerId)
                .put("subtitle", subtitleValue)
                .put("enable", subtitleIndex != null)
        )
        Unit
    }

    suspend fun fetchPlaylist(config: DeviceConfig): PlaylistSelection = withContext(Dispatchers.IO) {
        val player = requireActivePlayer(config)
        val root = call(
            config,
            method = "Playlist.GetItems",
            params = JSONObject()
                .put("playlistid", KodiMediaParser.playlistIdFor(player.second))
                .put("properties", JSONArray(listOf("title", "showtitle", "season", "episode")))
        )
        val items = root.optJSONObject("result")?.optJSONArray("items")
        PlaylistSelection(
            playerId = player.first,
            items = KodiMediaParser.parsePlaylistItems(items)
        )
    }

    suspend fun playPlaylistItem(config: DeviceConfig, playerId: Int, index: Int) = withContext(Dispatchers.IO) {
        call(
            config,
            method = "Player.GoTo",
            params = JSONObject().put("playerid", playerId).put("to", index)
        )
        Unit
    }

    suspend fun fetchLibraryPage(config: DeviceConfig, request: LibraryRequest): LibraryPage = withContext(Dispatchers.IO) {
        when (request.category) {
            LibraryCategory.ALL -> fetchAllLibraryPage(config, request)
            LibraryCategory.MOVIES -> fetchScopedLibraryPage(config, request, "Movies")
            LibraryCategory.TV_SHOWS -> fetchScopedLibraryPage(config, request, "TVShows")
            LibraryCategory.SEASONS -> fetchSeasons(config, request)
            LibraryCategory.EPISODES -> fetchEpisodes(config, request)
            LibraryCategory.SEARCH -> searchLibrary(config, request)
        }
    }

    private fun fetchAllLibraryPage(config: DeviceConfig, request: LibraryRequest): LibraryPage {
        val fetchLimit = (request.start + request.limit).coerceAtLeast(request.limit)
        val movies = fetchScopedLibraryPage(
            config,
            LibraryRequest(category = LibraryCategory.MOVIES, limit = fetchLimit, query = request.query),
            "Movies"
        )
        val shows = fetchScopedLibraryPage(
            config,
            LibraryRequest(category = LibraryCategory.TV_SHOWS, limit = fetchLimit, query = request.query),
            "TVShows"
        )
        return KodiLibraryParser.mergeLibraryPages(movies, shows, request.start, request.limit)
    }

    private fun fetchScopedLibraryPage(
        config: DeviceConfig,
        request: LibraryRequest,
        method: String
    ): LibraryPage {
        val args = JSONObject()
            .put("sort", JSONObject().put("method", "title").put("order", "ascending"))
            .put("limits", JSONObject().put("start", request.start).put("end", request.start + request.limit))
            .put("properties", JSONArray(listOf("art", "thumbnail", "file", "year")))
        if (request.query.isNotBlank()) {
            args.put("filter", buildLibraryFilter(request.query))
        }
        val root = call(config, "VideoLibrary.Get$method", args)
        val result = root.optJSONObject("result") ?: JSONObject()
        return KodiLibraryParser.parseLibraryPage(result, request.category, request.start)
    }

    private fun fetchSeasons(config: DeviceConfig, request: LibraryRequest): LibraryPage {
        val tvShowId = request.tvShowId ?: return LibraryPage()
        val args = JSONObject()
            .put("tvshowid", tvShowId)
            .put("properties", JSONArray(listOf("season", "art", "thumbnail")))
        val root = call(config, "VideoLibrary.GetSeasons", args)
        val result = root.optJSONObject("result") ?: JSONObject()
        val page = KodiLibraryParser.parseLibraryPage(result, LibraryCategory.SEASONS)
        return page.copy(items = page.items.map { it.copy(tvShowId = tvShowId) })
    }

    private fun fetchEpisodes(config: DeviceConfig, request: LibraryRequest): LibraryPage {
        val tvShowId = request.tvShowId ?: return LibraryPage()
        val args = JSONObject()
            .put("tvshowid", tvShowId)
            .put("sort", JSONObject().put("method", "episode").put("order", "ascending"))
            .put("limits", JSONObject().put("start", request.start).put("end", request.start + request.limit))
            .put("properties", JSONArray(listOf("art", "thumbnail", "file", "episode", "season", "showtitle")))
        request.seasonNumber?.let { args.put("season", it) }
        val root = call(config, "VideoLibrary.GetEpisodes", args)
        val result = root.optJSONObject("result") ?: JSONObject()
        val page = KodiLibraryParser.parseLibraryPage(result, LibraryCategory.EPISODES, request.start)
        return page.copy(items = page.items.map {
            it.copy(tvShowId = tvShowId, seasonNumber = it.seasonNumber ?: request.seasonNumber)
        })
    }

    private fun searchLibrary(config: DeviceConfig, request: LibraryRequest): LibraryPage {
        val query = request.query.trim()
        if (query.isBlank()) return LibraryPage()
        val filter = buildLibraryFilter(query)
        val fetchEnd = request.start + request.limit
        val limits = JSONObject().put("start", 0).put("end", fetchEnd)
        val properties = JSONArray(listOf("art", "thumbnail", "file", "year"))
        val moviesArgs = JSONObject()
            .put("sort", JSONObject().put("method", "title").put("order", "ascending"))
            .put("limits", limits)
            .put("properties", properties)
            .put("filter", filter)
        val showsArgs = JSONObject()
            .put("sort", JSONObject().put("method", "title").put("order", "ascending"))
            .put("limits", limits)
            .put("properties", properties)
            .put("filter", filter)
        val movies = KodiLibraryParser.parseLibraryPage(
            call(config, "VideoLibrary.GetMovies", moviesArgs).optJSONObject("result") ?: JSONObject(),
            LibraryCategory.MOVIES,
            0
        )
        val shows = KodiLibraryParser.parseLibraryPage(
            call(config, "VideoLibrary.GetTVShows", showsArgs).optJSONObject("result") ?: JSONObject(),
            LibraryCategory.TV_SHOWS,
            0
        )
        return KodiLibraryParser.mergeSearchPages(movies, shows, request.start, request.limit)
    }

    private fun buildLibraryFilter(query: String): JSONObject {
        val terms = JSONArray()
            .put(JSONObject().put("field", "title").put("operator", "contains").put("value", query))
            .put(JSONObject().put("field", "actor").put("operator", "contains").put("value", query))
        if (YEAR_REGEX.matches(query)) {
            terms.put(JSONObject().put("field", "year").put("operator", "is").put("value", query))
        }
        return JSONObject().put("or", terms)
    }

    suspend fun fetchPlaybackHistory(config: DeviceConfig): List<PlaybackHistoryEntry> =
        withContext(Dispatchers.IO) {
            val limits = JSONObject().put("start", 0).put("end", HISTORY_FETCH_LIMIT)
            val sort = JSONObject().put("method", "lastplayed").put("order", "descending")
            val movieArgs = JSONObject()
                .put("sort", sort)
                .put("limits", limits)
                .put(
                    "properties",
                    JSONArray(
                        listOf(
                            "title", "year", "art", "thumbnail", "file",
                            "resume", "runtime", "lastplayed", "playcount"
                        )
                    )
                )
            val episodeArgs = JSONObject()
                .put("sort", JSONObject().put("method", "lastplayed").put("order", "descending"))
                .put("limits", JSONObject().put("start", 0).put("end", HISTORY_FETCH_LIMIT))
                .put(
                    "properties",
                    JSONArray(
                        listOf(
                            "title", "showtitle", "season", "episode", "tvshowid", "art",
                            "thumbnail", "file", "resume", "runtime", "lastplayed", "playcount"
                        )
                    )
                )
            val movies = call(config, "VideoLibrary.GetMovies", movieArgs).optJSONObject("result")
            val episodes = call(config, "VideoLibrary.GetEpisodes", episodeArgs).optJSONObject("result")
            KodiHistoryParser.parsePlaybackHistory(movies, episodes)
        }

    suspend fun playLibraryItem(config: DeviceConfig, item: LibraryItem) = withContext(Dispatchers.IO) {
        val idKey = when (item.type) {
            LibraryItemType.MOVIE -> "movieid"
            LibraryItemType.EPISODE -> "episodeid"
            else -> throw KodiRpcException(R.string.error_library_item_not_playable)
        }
        call(
            config,
            method = "Player.Open",
            params = JSONObject()
                .put("item", JSONObject().put(idKey, item.id))
                .put("options", JSONObject().put("resume", true)),
            readTimeoutMs = PLAYER_OPEN_READ_TIMEOUT_MS
        )
        Unit
    }

    suspend fun playStream(config: DeviceConfig, url: String) = withContext(Dispatchers.IO) {
        if (url.isBlank()) throw KodiRpcException(R.string.error_library_item_not_playable)
        call(
            config,
            method = "Player.Open",
            params = JSONObject().put("item", JSONObject().put("file", url)),
            readTimeoutMs = PLAYER_OPEN_READ_TIMEOUT_MS
        )
        Unit
    }

    suspend fun seekPlayer(config: DeviceConfig, seconds: Int) = withContext(Dispatchers.IO) {
        if (seconds <= 0) return@withContext
        val player = requireActivePlayer(config)
        val safeSeconds = seconds.coerceAtLeast(0)
        val hours = safeSeconds / 3600
        val minutes = (safeSeconds % 3600) / 60
        val secs = safeSeconds % 60
        val time = JSONObject()
            .put("hours", hours)
            .put("minutes", minutes)
            .put("seconds", secs)
            .put("milliseconds", 0)
        call(
            config,
            method = "Player.Seek",
            params = JSONObject()
                .put("playerid", player.first)
                .put("value", JSONObject().put("time", time))
        )
        Unit
    }

    private suspend fun requireActivePlayer(config: DeviceConfig): Pair<Int, String> {
        val players = call(config, method = "Player.GetActivePlayers").optJSONArray("result")
        val player = players?.optJSONObject(0)
        val playerId = player?.optInt("playerid", -1) ?: -1
        if (player == null || playerId < 0) throw KodiRpcException(R.string.error_no_active_player)
        return playerId to player.optString("type", "")
    }

    suspend fun fetchPlayerSnapshot(config: DeviceConfig): PlayerSnapshot = withContext(Dispatchers.IO) {
        val players = call(config, method = "Player.GetActivePlayers").optJSONArray("result")
        val player = players?.optJSONObject(0) ?: return@withContext PlayerSnapshot.idle()
        val playerId = player.optInt("playerid", -1)
        if (playerId < 0) return@withContext PlayerSnapshot.idle()
        val mediaType = player.optString("type", "")

        val itemRoot = call(
            config,
            method = "Player.GetItem",
            params = JSONObject()
                .put("playerid", playerId)
                .put(
                    "properties",
                    JSONArray(
                        listOf(
                            "title", "showtitle", "season", "episode", "tvshowid",
                            "artist", "album", "thumbnail", "file", "streamdetails", "art"
                        )
                    )
                )
        )
        val item = itemRoot.optJSONObject("result")?.optJSONObject("item")

        val propsRoot = call(
            config,
            method = "Player.GetProperties",
            params = JSONObject()
                .put("playerid", playerId)
                .put(
                    "properties",
                    JSONArray(
                        listOf(
                            "percentage", "time", "totaltime", "speed",
                            "currentvideostream", "currentaudiostream", "subtitleenabled", "currentsubtitle"
                        )
                    )
                )
        )
        val props = propsRoot.optJSONObject("result") ?: JSONObject()
        val rawTitle = item?.optString("title", "").orEmpty()
        val title = rawTitle.ifBlank { item?.optString("label", "").orEmpty() }

        PlayerSnapshot(
            active = true,
            mediaType = mediaType,
            title = title,
            subtitle = KodiMediaParser.buildSubtitle(item),
            percentage = KodiMediaParser.sanitizePercentage(props.optDouble("percentage", 0.0).toFloat()),
            elapsedSeconds = KodiMediaParser.parseKodiTime(props.optJSONObject("time")),
            totalSeconds = KodiMediaParser.parseKodiTime(props.optJSONObject("totaltime")),
            isPlaying = props.optDouble("speed", 1.0) > 0.0,
            filePath = item?.optString("file", "").orEmpty(),
            streamInfo = KodiMediaParser.parseStreamInfo(item, props),
            tvShowId = item?.optInt("tvshowid", -1)?.takeIf { it > 0 },
            seasonNumber = item?.optInt("season", -1)?.takeIf { it >= 0 },
            dbType = item?.optString("type", "").orEmpty(),
            dbId = item?.optInt("id", -1)?.takeIf { it > 0 } ?: 0,
            poster = itemPoster(item)
        )
    }

    private fun itemPoster(item: JSONObject?): String {
        val art = item?.optJSONObject("art")
        return art?.optString("poster", "").orEmpty().ifBlank {
            art?.optString("thumb", "").orEmpty().ifBlank {
                item?.optString("thumbnail", "").orEmpty()
            }
        }
    }

    private fun call(
        config: DeviceConfig,
        method: String,
        params: JSONObject? = null,
        readTimeoutMs: Int = READ_TIMEOUT_MS
    ): JSONObject {
        val endpoint = buildEndpoint(config)
        val payload = JSONObject()
            .put("jsonrpc", JSON_RPC_VERSION)
            .put("method", method)
            .put("id", requestIdGenerator.next())
        if (params != null) payload.put("params", params)

        var connection: HttpURLConnection? = null
        DuneLog.d("RPC", "Request $method -> ${config.displayAddress}")
        try {
            connection = openConnection(config, endpoint, readTimeoutMs)
            val body = writeAndRead(connection, payload)
            ensureHttpSuccess(connection.responseCode, body)
            val parsed = parseRpcResponse(body)
            DuneLog.d("RPC", "Response $method OK")
            return parsed
        } catch (e: KodiRpcException) {
            DuneLog.w("RPC", "Kodi RPC failed: $method (${e.singleLineSummary()})")
            throw e
        } catch (e: SocketTimeoutException) {
            DuneLog.w(
                "RPC",
                "Timeout: $method @ ${config.displayAddress} (readTimeout=${readTimeoutMs}ms, ${e.singleLineSummary()})"
            )
            throw KodiRpcException(R.string.error_timeout, cause = e)
        } catch (e: ConnectException) {
            DuneLog.w("RPC", "Connect failed: $method @ ${config.displayAddress} (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_connect_failed, cause = e)
        } catch (e: UnknownHostException) {
            DuneLog.w("RPC", "Unknown host: $method @ ${config.displayAddress} (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_unknown_host, cause = e)
        } catch (e: IOException) {
            DuneLog.w("RPC", "Network IO failed: $method @ ${config.displayAddress} (${e.singleLineSummary()})")
            val detail = e.message?.takeIf(String::isNotBlank)
            if (detail == null) {
                throw KodiRpcException(R.string.error_network_hint, cause = e)
            }
            throw KodiRpcException(R.string.error_network, listOf(detail), e)
        } finally {
            connection?.disconnect()
        }
    }

    private fun buildEndpoint(config: DeviceConfig): String {
        val host = config.host.trim()
            .removePrefix("http://")
            .removePrefix("https://")
            .trimEnd('/')
            .substringBefore('/')
        if (host.isBlank()) throw KodiRpcException(R.string.error_host_required)
        if (!DeviceConfig.isValidPort(config.port)) throw KodiRpcException(R.string.error_port_range)
        when (NetworkSecurityPolicy.violation(config.scheme, host)) {
            NetworkPolicyViolation.HTTPS_REQUIRED -> throw KodiRpcException(R.string.error_security_https_only)
            NetworkPolicyViolation.HOST_NOT_ALLOWED -> throw KodiRpcException(R.string.error_security_host_blocked)
            null -> Unit
        }
        return "${config.scheme}://$host:${config.port}$JSONRPC_PATH"
    }

    private fun openConnection(config: DeviceConfig, endpoint: String, readTimeoutMs: Int): HttpURLConnection {
        return (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = readTimeoutMs
            doOutput = true
            useCaches = false
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("Accept", "application/json")
            if (config.username.isNotBlank() || config.password.isNotBlank()) {
                val token = Base64.encodeToString(
                    "${config.username}:${config.password}".toByteArray(Charsets.UTF_8),
                    Base64.NO_WRAP
                )
                setRequestProperty("Authorization", "Basic $token")
            }
        }
    }

    private fun writeAndRead(connection: HttpURLConnection, payload: JSONObject): String {
        connection.outputStream.use { out ->
            out.write(payload.toString().toByteArray(Charsets.UTF_8))
        }
        val code = connection.responseCode
        val stream = if (code in HTTP_SUCCESS_RANGE) connection.inputStream else connection.errorStream
        return stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
    }

    private fun ensureHttpSuccess(code: Int, body: String) {
        if (code !in HTTP_SUCCESS_RANGE) {
            DuneLog.w("RPC", "HTTP error status=$code")
        }
        when {
            code == HTTP_UNAUTHORIZED -> throw KodiRpcException(R.string.error_http_401)
            code == HTTP_FORBIDDEN -> throw KodiRpcException(R.string.error_http_403)
            code !in HTTP_SUCCESS_RANGE -> {
                val brief = body.replace(WHITESPACE_REGEX, " ").take(MAX_ERROR_BODY_LENGTH).trim()
                val exception = if (brief.isBlank()) {
                    KodiRpcException(R.string.error_http_failed, listOf(code))
                } else {
                    KodiRpcException(R.string.error_http_detail, listOf(code, brief))
                }
                throw exception
            }
        }
    }

    private fun parseRpcResponse(body: String): JSONObject {
        val json = try {
            JSONObject(body)
        } catch (e: JSONException) {
            DuneLog.w("RPC", "Invalid JSON response (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_invalid_response, cause = e)
        }
        val error = json.optJSONObject("error")
        if (error != null) {
            val message = error.optString("message", "").trim()
            val detail = error.optString("data", "").trim()
            DuneLog.w("RPC", "JSON-RPC error code=${error.optInt("code", -1)} message=${message.ifBlank { "unknown" }}")
            val exception = when {
                message.isBlank() && detail.isBlank() -> KodiRpcException(R.string.error_rpc_failed)
                message.isBlank() -> KodiRpcException(R.string.error_rpc_message, listOf(detail))
                detail.isBlank() -> KodiRpcException(R.string.error_rpc_message, listOf(message))
                else -> KodiRpcException(R.string.error_rpc_detail, listOf(message, detail))
            }
            throw exception
        }
        return json
    }

    internal companion object {
        val YEAR_REGEX = Regex("""[0-9]{4}""")
        const val JSON_RPC_VERSION = "2.0"
        const val JSONRPC_PATH = "/jsonrpc"
        const val CONNECT_TIMEOUT_MS = 3_000
        const val READ_TIMEOUT_MS = 5_000
        // Player.Open 在 Kodi 主线程同步探测/打开远程片源，44GB 蓝光 ISO 实测可超过 20 秒才返回；
        // 5 秒读超时会把已受理并成功起播的请求误报为失败。
        const val PLAYER_OPEN_READ_TIMEOUT_MS = 60_000
        const val HTTP_UNAUTHORIZED = 401
        const val HTTP_FORBIDDEN = 403
        const val MAX_ERROR_BODY_LENGTH = 120
        const val SUBTITLE_OFF = "off"
        const val HISTORY_FETCH_LIMIT = 200
        val HTTP_SUCCESS_RANGE = 200..299
        val WHITESPACE_REGEX = Regex("\\s+")
    }
}
