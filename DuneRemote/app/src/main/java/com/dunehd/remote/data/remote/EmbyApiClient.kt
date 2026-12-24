package com.dunehd.remote.data.remote

import androidx.annotation.StringRes
import com.dunehd.remote.BuildConfig
import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkPolicyViolation
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.core.singleLineSummary
import com.dunehd.remote.data.model.EmbyAuthResult
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItemDetail
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.model.EmbyLibraryView
import com.dunehd.remote.data.model.EmbyPage
import com.dunehd.remote.data.model.EmbyScanState
import com.dunehd.remote.data.model.EmbySession
import com.dunehd.remote.domain.repository.EmbyRepository
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.URLEncoder
import java.net.UnknownHostException
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

class EmbyException(
    @StringRes val messageRes: Int,
    val formatArgs: List<Any> = emptyList(),
    cause: Throwable? = null
) : Exception(cause)

/**
 * 原生 Emby REST API 客户端。
 * 登录使用 `/Users/AuthenticateByName`，媒体库浏览使用 `/Users/{userId}/Views` 与 `/Users/{userId}/Items`，
 * 令牌通过请求头传递，不写入日志。实现参考 Emby for Kodi Next Gen 使用的接口路径。
 */
@Suppress("TooManyFunctions", "TooGenericExceptionCaught") // 统一处理 HTTP/解析异常并映射为中文错误提示
class EmbyApiClient : EmbyRepository {

    override suspend fun authenticate(config: EmbyConfig): EmbyAuthResult = withContext(Dispatchers.IO) {
        val normalized = normalizedForLogin(config)
        val body = JSONObject()
            .put("username", normalized.username)
            .put("pw", normalized.password)
        val authJson = requestJson(normalized, "POST", "/Users/AuthenticateByName", body = body, token = "")
        val session = EmbyParser.parseAuth(authJson)
            ?: throw EmbyException(R.string.error_emby_invalid_response)
        var serverName = ""
        var serverVersion = ""
        try {
            val info = requestJson(normalized, "GET", "/System/Info/Public", token = "")
            val parsed = EmbyParser.parsePublicServerInfo(info)
            serverName = parsed.first
            serverVersion = parsed.second
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.d("Emby", "Public server info unavailable: ${e.javaClass.simpleName}")
        }
        val updated = normalized.copy(
            serverName = serverName,
            serverVersion = serverVersion,
            accessToken = session.accessToken,
            userId = session.userId
        )
        val fullSession = session.copy(
            userName = session.userName.ifBlank { normalized.username },
            serverName = serverName,
            serverVersion = serverVersion,
            deviceId = normalized.deviceId
        )
        DuneLog.i("Emby", "Login succeeded: server=${serverName.ifBlank { "Emby" }}, version=$serverVersion")
        EmbyAuthResult(session = fullSession, config = updated)
    }

    override suspend fun fetchViews(config: EmbyConfig): List<EmbyLibraryView> = withContext(Dispatchers.IO) {
        val json = requestJson(config, "GET", "/Users/${pathSegment(config.userId)}/Views")
        EmbyParser.parseViews(json, config)
    }

    override suspend fun fetchItems(config: EmbyConfig, request: EmbyItemsRequest): EmbyPage =
        withContext(Dispatchers.IO) {
            val query = linkedMapOf(
                "Recursive" to request.recursive.toString(),
                "IncludeItemTypes" to request.includeItemTypes,
                "StartIndex" to request.start.toString(),
                "Limit" to request.limit.toString(),
                "SortBy" to request.sortBy,
                "SortOrder" to request.sortOrder,
                "EnableTotalRecordCount" to "true",
                "EnableUserData" to "true",
                "ImageTypeLimit" to "1",
                "EnableImageTypes" to "Primary,Backdrop",
                "Fields" to ITEM_FIELDS
            )
            if (request.parentId.isNotBlank()) query["ParentId"] = request.parentId
            if (request.searchTerm.isNotBlank()) query["SearchTerm"] = request.searchTerm
            val json = requestJson(config, "GET", "/Users/${pathSegment(config.userId)}/Items", query = query)
            EmbyParser.parseItemsPage(json, config, request.start)
        }

    override suspend fun fetchItemDetail(config: EmbyConfig, itemId: String): EmbyItemDetail =
        withContext(Dispatchers.IO) {
            val query = linkedMapOf("Fields" to DETAIL_FIELDS)
            val json = requestJson(
                config,
                "GET",
                "/Users/${pathSegment(config.userId)}/Items/${pathSegment(itemId)}",
                query = query
            )
            EmbyParser.parseItemDetail(json, config)
        }

    override suspend fun setFavorite(config: EmbyConfig, itemId: String, favorite: Boolean) =
        withContext(Dispatchers.IO) {
            val method = if (favorite) "POST" else "DELETE"
            execute(
                config,
                method,
                "/Users/${pathSegment(config.userId)}/FavoriteItems/${pathSegment(itemId)}"
            )
            Unit
        }

    override suspend fun refreshLibrary(config: EmbyConfig) = withContext(Dispatchers.IO) {
        execute(config, "POST", "/Library/Refresh")
        Unit
    }

    override suspend fun fetchScanState(config: EmbyConfig): EmbyScanState = withContext(Dispatchers.IO) {
        val body = execute(config, "GET", "/ScheduledTasks")
        val array = try {
            if (body.isBlank()) JSONArray() else JSONArray(body)
        } catch (e: JSONException) {
            DuneLog.w("Emby", "Invalid JSON response for /ScheduledTasks (${e.singleLineSummary()})")
            throw EmbyException(R.string.error_emby_invalid_response, cause = e)
        }
        EmbyParser.parseScanState(array)
    }

    override suspend fun resolveStreamUrl(config: EmbyConfig, itemId: String): String =
        withContext(Dispatchers.IO) {
            val body = JSONObject()
                .put("UserId", config.userId)
                .put("AutoOpenLiveStream", true)
            val payload = requestJson(
                config,
                "POST",
                "/Items/${pathSegment(itemId)}/PlaybackInfo",
                query = mapOf("UserId" to config.userId),
                body = body
            )
            val sources = payload.optJSONArray("MediaSources")
                ?: throw EmbyException(R.string.error_emby_no_media_source)
            if (sources.length() == 0) throw EmbyException(R.string.error_emby_no_media_source)
            val source = pickMediaSource(sources)
            val path = source.optString("Path").trim()
            if (path.startsWith("http://", ignoreCase = true) || path.startsWith("https://", ignoreCase = true)) {
                return@withContext path
            }
            val sourceId = source.optString("Id").ifBlank { itemId }
            val query = linkedMapOf(
                "static" to "true",
                "MediaSourceId" to sourceId,
                "DeviceId" to config.deviceId,
                "api_key" to config.accessToken
            )
            val playSessionId = payload.optString("PlaySessionId")
            if (playSessionId.isNotBlank()) query["PlaySessionId"] = playSessionId
            buildUrl(config.baseUrl, "/Videos/${pathSegment(itemId)}/stream", query)
        }

    private fun pickMediaSource(sources: JSONArray): JSONObject {
        var fallback: JSONObject? = null
        for (index in 0 until sources.length()) {
            val source = sources.optJSONObject(index) ?: continue
            if (fallback == null) fallback = source
            val path = source.optString("Path")
            if (path.startsWith("http://", ignoreCase = true) || path.startsWith("https://", ignoreCase = true)) {
                return source
            }
            if (source.optBoolean("SupportsDirectPlay", false)) return source
        }
        return fallback ?: throw EmbyException(R.string.error_emby_no_media_source)
    }

    private fun normalizedForLogin(config: EmbyConfig): EmbyConfig {
        if (!EmbyConfig.isValidServerUrl(config.serverUrl)) {
            throw EmbyException(R.string.error_emby_url_invalid)
        }
        if (config.username.trim().isBlank()) {
            throw EmbyException(R.string.error_emby_username_required)
        }
        return config.copy(
            serverUrl = EmbyConfig.normalizeServerUrl(config.serverUrl),
            username = config.username.trim(),
            deviceId = config.deviceId.ifBlank { UUID.randomUUID().toString() }
        )
    }

    private fun requestJson(
        config: EmbyConfig,
        method: String,
        path: String,
        query: Map<String, String> = emptyMap(),
        body: JSONObject? = null,
        token: String = config.accessToken
    ): JSONObject {
        val raw = execute(config, method, path, query, body, token)
        if (raw.isBlank()) return JSONObject()
        return try {
            JSONObject(raw)
        } catch (e: JSONException) {
            DuneLog.w("Emby", "Invalid JSON response for $path (${e.singleLineSummary()})")
            throw EmbyException(R.string.error_emby_invalid_response, cause = e)
        }
    }

    private fun execute(
        config: EmbyConfig,
        method: String,
        path: String,
        query: Map<String, String> = emptyMap(),
        body: JSONObject? = null,
        token: String = config.accessToken
    ): String {
        DuneLog.d("Emby", "$method $path")
        var connection: HttpURLConnection? = null
        try {
            connection = openConnection(config, method, path, query, body, token)
            val code = connection.responseCode
            val stream = if (code in HTTP_SUCCESS_RANGE) connection.inputStream else connection.errorStream
            val response = stream?.let { readBodyLimited(it, MAX_RESPONSE_BYTES) }.orEmpty()
            if (code !in HTTP_SUCCESS_RANGE) throw httpError(code)
            return response
        } catch (e: CancellationException) {
            throw e
        } catch (e: EmbyException) {
            throw e
        } catch (e: IOException) {
            throw mapIoException(e, method, path)
        } finally {
            connection?.disconnect()
        }
    }

    private fun openConnection(
        config: EmbyConfig,
        method: String,
        path: String,
        query: Map<String, String>,
        body: JSONObject?,
        token: String
    ): HttpURLConnection {
        val endpoint = buildUrl(config.baseUrl, path, query)
        val parsed = URL(endpoint)
        when (NetworkSecurityPolicy.violation(parsed.protocol, parsed.host)) {
            NetworkPolicyViolation.HTTPS_REQUIRED -> throw EmbyException(R.string.error_security_https_only)
            NetworkPolicyViolation.HOST_NOT_ALLOWED -> throw EmbyException(R.string.error_security_host_blocked)
            null -> Unit
        }
        val connection = (parsed.openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
            useCaches = false
            instanceFollowRedirects = false
            setRequestProperty("Accept", "application/json")
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            val authHeader = clientAuthorization(config.deviceId)
            setRequestProperty("X-Emby-Authorization", authHeader)
            setRequestProperty("Authorization", authHeader)
            if (token.isNotBlank()) {
                setRequestProperty("X-Emby-Token", token)
                setRequestProperty("X-MediaBrowser-Token", token)
            }
        }
        if (body != null) {
            connection.doOutput = true
            connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
        }
        return connection
    }

    private fun mapIoException(e: IOException, method: String, path: String): EmbyException {
        DuneLog.w("Emby", "Network failed: $method $path (${e.singleLineSummary()})")
        return when (e) {
            is SocketTimeoutException -> EmbyException(R.string.error_emby_timeout, cause = e)
            is ConnectException -> EmbyException(R.string.error_emby_connect, cause = e)
            is UnknownHostException -> EmbyException(R.string.error_emby_unknown_host, cause = e)
            else -> {
                val detail = e.message?.takeIf(String::isNotBlank)
                if (detail == null) {
                    EmbyException(R.string.error_emby_network, cause = e)
                } else {
                    EmbyException(R.string.error_emby_network_detail, listOf(detail), e)
                }
            }
        }
    }

    private fun httpError(code: Int): EmbyException = when (code) {
        HTTP_UNAUTHORIZED -> EmbyException(R.string.error_emby_unauthorized)
        HTTP_FORBIDDEN -> EmbyException(R.string.error_emby_forbidden)
        HTTP_NOT_FOUND -> EmbyException(R.string.error_emby_not_found)
        else -> EmbyException(R.string.error_emby_http, listOf(code))
    }

    private fun clientAuthorization(deviceId: String): String =
        "Emby Client=\"DuneRemote\", Device=\"Android\", DeviceId=\"${deviceId.replace("\"", "")}\", " +
            "Version=\"${BuildConfig.VERSION_NAME}\""
    private fun buildUrl(baseUrl: String, path: String, query: Map<String, String>): String {
        val base = EmbyConfig.normalizeServerUrl(baseUrl)
        val normalizedPath = if (path.startsWith("/")) path else "/$path"
        if (query.isEmpty()) return base + normalizedPath
        val queryString = query.entries.joinToString("&") { (key, value) ->
            "${encodeQuery(key)}=${encodeQuery(value)}"
        }
        return "$base$normalizedPath?$queryString"
    }

    private fun pathSegment(value: String): String =
        URLEncoder.encode(value.trim(), Charsets.UTF_8.name()).replace("+", "%20")

    private fun encodeQuery(value: String): String =
        URLEncoder.encode(value, Charsets.UTF_8.name()).replace("+", "%20")

    private fun readBodyLimited(stream: InputStream, maxBytes: Int): String {
        stream.use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                if (output.size() + count > maxBytes) {
                    throw EmbyException(R.string.error_emby_response_too_large)
                }
                output.write(buffer, 0, count)
            }
            return output.toString(Charsets.UTF_8.name())
        }
    }

    private companion object {
        const val CONNECT_TIMEOUT_MS = 4_000
        const val READ_TIMEOUT_MS = 10_000
        const val MAX_RESPONSE_BYTES = 4 * 1024 * 1024
        const val HTTP_UNAUTHORIZED = 401
        const val HTTP_FORBIDDEN = 403
        const val HTTP_NOT_FOUND = 404
        val HTTP_SUCCESS_RANGE = 200..299
        const val ITEM_FIELDS =
            "Overview,Genres,ProductionYear,CommunityRating,OfficialRating,RunTimeTicks," +
                "ImageTags,BackdropImageTags,ParentBackdropItemId,ParentBackdropImageTags," +
                "SeriesName,SeriesId,SeriesPrimaryImageTag,Path,Container,MediaSources"
        const val DETAIL_FIELDS =
            "Overview,Genres,ProductionYear,CommunityRating,OfficialRating,RunTimeTicks,People," +
                "Taglines,Studios,ProductionLocations,Path,MediaSources,MediaStreams,ProviderIds," +
                "ImageTags,BackdropImageTags,ParentBackdropImageTags,ParentBackdropItemId," +
                "SeriesName,SeriesId,SeriesPrimaryImageTag,OriginalTitle,SortName,UserData,ChildCount,RecursiveItemCount"
    }
}
