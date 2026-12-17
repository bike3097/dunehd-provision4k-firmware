package com.dunehd.remote.data.remote

import android.util.Base64
import androidx.annotation.StringRes
import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.PlayerSnapshot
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
                            "title", "showtitle", "season", "episode",
                            "artist", "album", "thumbnail", "streamdetails"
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
                            "currentaudiostream", "subtitleenabled", "currentsubtitle"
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
            streamInfo = KodiMediaParser.parseStreamInfo(item, props)
        )
    }

    private fun call(config: DeviceConfig, method: String, params: JSONObject? = null): JSONObject {
        val endpoint = buildEndpoint(config)
        val payload = JSONObject()
            .put("jsonrpc", JSON_RPC_VERSION)
            .put("method", method)
            .put("id", requestIdGenerator.next())
        if (params != null) payload.put("params", params)

        var connection: HttpURLConnection? = null
        DuneLog.d("RPC", "Request $method -> ${config.displayAddress}")
        try {
            connection = openConnection(config, endpoint)
            val body = writeAndRead(connection, payload)
            ensureHttpSuccess(connection.responseCode, body)
            val parsed = parseRpcResponse(body)
            DuneLog.d("RPC", "Response $method OK")
            return parsed
        } catch (e: KodiRpcException) {
            DuneLog.w("RPC", "Kodi RPC failed: $method", e)
            throw e
        } catch (e: SocketTimeoutException) {
            DuneLog.w("RPC", "Timeout: $method @ ${config.displayAddress}", e)
            throw KodiRpcException(R.string.error_timeout, cause = e)
        } catch (e: ConnectException) {
            DuneLog.w("RPC", "Connect failed: $method @ ${config.displayAddress}", e)
            throw KodiRpcException(R.string.error_connect_failed, cause = e)
        } catch (e: UnknownHostException) {
            DuneLog.w("RPC", "Unknown host: $method @ ${config.displayAddress}", e)
            throw KodiRpcException(R.string.error_unknown_host, cause = e)
        } catch (e: IOException) {
            DuneLog.w("RPC", "Network IO failed: $method @ ${config.displayAddress}", e)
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
        return "${config.scheme}://$host:${config.port}$JSONRPC_PATH"
    }

    private fun openConnection(config: DeviceConfig, endpoint: String): HttpURLConnection {
        return (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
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
            DuneLog.w("RPC", "Invalid JSON response", e)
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

    private companion object {
        const val JSON_RPC_VERSION = "2.0"
        const val JSONRPC_PATH = "/jsonrpc"
        const val CONNECT_TIMEOUT_MS = 3_000
        const val READ_TIMEOUT_MS = 5_000
        const val HTTP_UNAUTHORIZED = 401
        const val HTTP_FORBIDDEN = 403
        const val MAX_ERROR_BODY_LENGTH = 120
        const val SUBTITLE_OFF = "off"
        val HTTP_SUCCESS_RANGE = 200..299
        val WHITESPACE_REGEX = Regex("\\s+")
    }
}
