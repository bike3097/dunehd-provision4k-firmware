package com.dunehd.remote.data.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkPolicyViolation
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiHello
import com.dunehd.remote.data.model.TinyPpiSnapshot
import java.io.IOException
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONException
import org.json.JSONObject

/**
 * TinyPPI 内置 Web API 的极简客户端。
 * 仅访问同机 HTTP 端口（默认 8099），令牌通过 `X-TinyPPI-Token` 请求头发送，不写入日志。
 */
class TinyPpiClient {

    suspend fun fetchState(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiSnapshot =
        withContext(Dispatchers.IO) {
            val endpoint = buildEndpoint(config.host, tinyConfig.port, STATE_PATH)
            TinyPpiParser.parseSnapshot(getJson(endpoint, tinyConfig.token))
        }

    suspend fun testConnection(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiHello =
        withContext(Dispatchers.IO) {
            val hello = getJson(buildEndpoint(config.host, tinyConfig.port, HELLO_PATH), token = "")
            if (hello.optString("name", "") != TINYPPI_NAME) {
                throw KodiRpcException(R.string.error_tinyppi_invalid)
            }
            // /api/hello 免鉴权，再读一次 /api/state 才能验证令牌与读取鉴权开关。
            getJson(buildEndpoint(config.host, tinyConfig.port, STATE_PATH), tinyConfig.token)
            TinyPpiHello(
                version = hello.optString("version", ""),
                authRead = hello.optBoolean("auth_read", false)
            )
        }

    private fun getJson(endpoint: String, token: String, allowCaseRetry: Boolean = true): JSONObject {
        var connection: HttpURLConnection? = null
        val normalized = token.trim()
        DuneLog.d("TinyPPI", "GET $endpoint")
        try {
            connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                useCaches = false
                setRequestProperty("Accept", "application/json")
                if (normalized.isNotBlank()) setRequestProperty(TOKEN_HEADER, normalized)
            }
            val code = connection.responseCode
            val stream = if (code in HTTP_SUCCESS_RANGE) connection.inputStream else connection.errorStream
            val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            when {
                code == HTTP_UNAUTHORIZED -> {
                    val upper = normalized.uppercase(Locale.US)
                    if (shouldRetryUpper(allowCaseRetry, normalized, upper)) {
                        connection.disconnect()
                        return getJson(endpoint, upper, allowCaseRetry = false)
                    }
                    throw KodiRpcException(R.string.error_tinyppi_401)
                }
                code !in HTTP_SUCCESS_RANGE -> throw KodiRpcException(R.string.error_tinyppi_http, listOf(code))
            }
            return JSONObject(body)
        } catch (e: SocketTimeoutException) {
            DuneLog.w("TinyPPI", "Timeout: $endpoint (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_tinyppi_timeout, cause = e)
        } catch (e: ConnectException) {
            DuneLog.w("TinyPPI", "Connect failed: $endpoint (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_tinyppi_connect, cause = e)
        } catch (e: UnknownHostException) {
            DuneLog.w("TinyPPI", "Unknown host: $endpoint (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_unknown_host, cause = e)
        } catch (e: JSONException) {
            DuneLog.w("TinyPPI", "Invalid JSON response (${e.singleLineSummary()})")
            throw KodiRpcException(R.string.error_tinyppi_invalid, cause = e)
        } catch (e: IOException) {
            DuneLog.w("TinyPPI", "Network IO failed: $endpoint (${e.singleLineSummary()})")
            val detail = e.message?.takeIf(String::isNotBlank)
            if (detail == null) {
                throw KodiRpcException(R.string.error_tinyppi_network, cause = e)
            }
            throw KodiRpcException(R.string.error_tinyppi_network_detail, listOf(detail), e)
        } finally {
            connection?.disconnect()
        }
    }

    /** 异常只记单行摘要（类名 + 首行消息），不输出堆栈。 */
    private fun Throwable.singleLineSummary(): String {
        val firstLine = message?.lineSequence()?.firstOrNull()?.takeIf(String::isNotBlank)
        return if (firstLine == null) javaClass.simpleName else "${javaClass.simpleName}: $firstLine"
    }

    /** TinyPPI 令牌固定为大写字母+数字；手机输入法常自动小写/首字母大写，401 时按大写重试一次。 */
    private fun shouldRetryUpper(allow: Boolean, token: String, upper: String): Boolean =
        allow && token.isNotBlank() && upper != token

    private fun buildEndpoint(host: String, port: Int, path: String): String {
        val hostOnly = hostOnly(host)
        if (hostOnly.isBlank()) throw KodiRpcException(R.string.error_host_required)
        if (!DeviceConfig.isValidPort(port)) throw KodiRpcException(R.string.error_port_range)
        when (NetworkSecurityPolicy.violation("http", hostOnly)) {
            NetworkPolicyViolation.HTTPS_REQUIRED -> throw KodiRpcException(R.string.error_security_https_only)
            NetworkPolicyViolation.HOST_NOT_ALLOWED -> throw KodiRpcException(R.string.error_security_host_blocked)
            null -> Unit
        }
        return "http://$hostOnly:$port$path"
    }

    companion object {
        /** 取设备主机的纯主机名（去掉 scheme/端口/路径），供 API 与仪表板地址共用。 */
        fun hostOnly(host: String): String {
            val raw = host.trim()
                .removePrefix("http://")
                .removePrefix("https://")
                .trimEnd('/')
                .substringBefore('/')
            return if (raw.count { it == ':' } == 1) raw.substringBefore(':') else raw
        }

        /** TinyPPI 网页仪表板地址；host 为空时返回空串。 */
        fun dashboardUrl(host: String, port: Int): String {
            val hostOnly = hostOnly(host)
            if (hostOnly.isBlank() || !DeviceConfig.isValidPort(port)) return ""
            return "http://$hostOnly:$port/"
        }

        private const val TINYPPI_NAME = "TinyPPI"
        private const val TOKEN_HEADER = "X-TinyPPI-Token"
        private const val HELLO_PATH = "/api/hello"
        private const val STATE_PATH = "/api/state"
        private const val CONNECT_TIMEOUT_MS = 1_500
        private const val READ_TIMEOUT_MS = 2_500
        private const val HTTP_UNAUTHORIZED = 401
        private val HTTP_SUCCESS_RANGE = 200..299
    }
}
