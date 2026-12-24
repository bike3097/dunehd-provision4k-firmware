package com.dunehd.remote.data.remote

import com.dunehd.remote.R
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkPolicyViolation
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.isActive
import org.json.JSONException
import org.json.JSONObject

/** 判断 Kodi WebSocket 通知是否会改变遥控器界面状态。 */
object KodiNotificationFilter {
    fun isRelevant(method: String): Boolean =
        method.startsWith("Player.") ||
            method.startsWith("Playlist.") ||
            method == "Application.OnVolumeChanged"
}

/**
 * 极简 Kodi WebSocket 客户端（RFC 6455），无额外依赖。
 * 连接 `ws://host:9090/jsonrpc`，接收 Player/Playlist/Volume 通知并向上游发送刷新信号；
 * 断线或握手失败时 Flow 以异常结束，由 ViewModel 按退避策略重连，HTTP 轮询继续兜底。
 */
class KodiWebSocketClient {

    fun playerEvents(config: DeviceConfig): Flow<Unit> = flow {
        // 连接失败由 ViewModel 统一按退避策略记一条摘要日志，这里不再逐次刷 DEBUG/堆栈。
        val socket = openSocket(config)
        try {
            socket.soTimeout = HANDSHAKE_TIMEOUT_MS
            val input = DataInputStream(BufferedInputStream(socket.getInputStream()))
            val output = socket.getOutputStream()
            performHandshake(input, output, config)
            socket.soTimeout = READ_POLL_TIMEOUT_MS
            DuneLog.i("WebSocket", "Connected: ${sanitizeHost(config.host)}:${config.webSocketPort}")
            emit(Unit)
            readLoop(socket, input, output) { emit(Unit) }
        } finally {
            runCatching { socket.close() }
                .exceptionOrNull()
                ?.let { error -> DuneLog.d("WebSocket", "Close socket failed: ${error.javaClass.simpleName}") }
        }
    }.flowOn(Dispatchers.IO)

    private suspend fun readLoop(
        socket: Socket,
        input: DataInputStream,
        output: OutputStream,
        onNotification: suspend () -> Unit
    ) {
        while (currentCoroutineContext().isActive) {
            val firstByte = try {
                input.readUnsignedByte()
            } catch (_: SocketTimeoutException) {
                continue
            }
            socket.soTimeout = FRAME_BODY_TIMEOUT_MS
            val frame = readFrameBody(input, firstByte)
            socket.soTimeout = READ_POLL_TIMEOUT_MS
            when (frame.opcode) {
                OPCODE_TEXT -> handleTextFrame(frame.payload, onNotification)
                OPCODE_PING -> writeMaskedFrame(output, OPCODE_PONG, frame.payload)
                OPCODE_CLOSE -> {
                    DuneLog.i("WebSocket", "Server sent close frame")
                    return
                }
                else -> Unit
            }
        }
    }

    private suspend fun handleTextFrame(payload: ByteArray, onNotification: suspend () -> Unit) {
        val method = parseNotificationMethod(payload) ?: return
        DuneLog.d("WebSocket", "Notification: $method")
        if (KodiNotificationFilter.isRelevant(method)) onNotification()
    }

    private fun openSocket(config: DeviceConfig): Socket {
        val host = sanitizeHost(config.host)
        if (host.isBlank() || !DeviceConfig.isValidPort(config.webSocketPort)) {
            throw IOException("Invalid WebSocket endpoint")
        }
        when (NetworkSecurityPolicy.violation(config.scheme, host)) {
            NetworkPolicyViolation.HTTPS_REQUIRED -> throw KodiRpcException(R.string.error_security_https_only)
            NetworkPolicyViolation.HOST_NOT_ALLOWED -> throw KodiRpcException(R.string.error_security_host_blocked)
            null -> Unit
        }
        val socket = if (config.useHttps) {
            (SSLSocketFactory.getDefault() as SSLSocketFactory).createSocket()
        } else {
            Socket()
        }
        socket.tcpNoDelay = true
        socket.connect(InetSocketAddress(host, config.webSocketPort), CONNECT_TIMEOUT_MS)
        if (socket is SSLSocket) {
            val parameters = socket.sslParameters
            parameters.endpointIdentificationAlgorithm = "HTTPS"
            socket.sslParameters = parameters
            socket.soTimeout = CONNECT_TIMEOUT_MS
            socket.startHandshake()
        }
        return socket
    }

    private fun performHandshake(input: DataInputStream, output: OutputStream, config: DeviceConfig) {
        val keyBytes = ByteArray(WEBSOCKET_KEY_BYTES)
        SecureRandom().nextBytes(keyBytes)
        val key = Base64.getEncoder().encodeToString(keyBytes)
        val host = sanitizeHost(config.host)
        val request = buildString {
            append("GET /jsonrpc HTTP/1.1\r\n")
            append("Host: ").append(host).append(':').append(config.webSocketPort).append("\r\n")
            append("Upgrade: websocket\r\n")
            append("Connection: Upgrade\r\n")
            append("Sec-WebSocket-Key: ").append(key).append("\r\n")
            append("Sec-WebSocket-Version: 13\r\n")
            if (config.username.isNotBlank() || config.password.isNotBlank()) {
                val token = Base64.getEncoder().encodeToString(
                    "${config.username}:${config.password}".toByteArray(Charsets.UTF_8)
                )
                append("Authorization: Basic ").append(token).append("\r\n")
            }
            append("\r\n")
        }
        output.write(request.toByteArray(Charsets.UTF_8))
        output.flush()
        val headers = readHttpHeaders(input)
        val lines = headers.lineSequence().toList()
        val statusLine = lines.firstOrNull().orEmpty()
        if (!statusLine.contains(" 101 ")) throw IOException("WebSocket upgrade rejected")
        val accept = lines.drop(1)
            .firstOrNull { it.substringBefore(':').trim().equals("Sec-WebSocket-Accept", ignoreCase = true) }
            ?.substringAfter(':')
            ?.trim()
        if (accept != expectedAccept(key)) throw IOException("WebSocket accept mismatch")
    }

    private fun expectedAccept(key: String): String {
        val digest = MessageDigest.getInstance("SHA-1")
            .digest((key + WEBSOCKET_GUID).toByteArray(Charsets.UTF_8))
        return Base64.getEncoder().encodeToString(digest)
    }

    private fun readHttpHeaders(input: InputStream): String {
        val output = ByteArrayOutputStream()
        var matched = 0
        while (output.size() < MAX_HANDSHAKE_BYTES) {
            val value = input.read()
            if (value < 0) throw IOException("WebSocket handshake closed")
            output.write(value)
            matched = if (value.toByte() == HEADER_TERMINATOR[matched]) {
                matched + 1
            } else {
                if (value.toByte() == HEADER_TERMINATOR[0]) 1 else 0
            }
            if (matched == HEADER_TERMINATOR.size) return output.toString(Charsets.UTF_8.name())
        }
        throw IOException("WebSocket handshake too large")
    }

    private fun readFrameBody(input: DataInputStream, firstByte: Int): WsFrame {
        val secondByte = input.readUnsignedByte()
        val opcode = firstByte and OPCODE_MASK
        val masked = secondByte and MASK_BIT != 0
        val lengthCode = (secondByte and LENGTH_MASK).toLong()
        val payloadLength = when (lengthCode.toInt()) {
            EXTENDED_LENGTH_16 -> input.readUnsignedShort().toLong()
            EXTENDED_LENGTH_64 -> input.readLong()
            else -> lengthCode
        }
        if (payloadLength < 0 || payloadLength > MAX_FRAME_BYTES) {
            throw IOException("WebSocket frame too large")
        }
        val maskKey = if (masked) ByteArray(MASK_BYTES).also { input.readFully(it) } else null
        val payload = ByteArray(payloadLength.toInt())
        input.readFully(payload)
        if (maskKey != null) {
            for (index in payload.indices) {
                payload[index] = (payload[index].toInt() xor maskKey[index % MASK_BYTES].toInt()).toByte()
            }
        }
        return WsFrame(opcode, payload)
    }

    private fun writeMaskedFrame(output: OutputStream, opcode: Int, payload: ByteArray) {
        val maskKey = ByteArray(MASK_BYTES)
        SecureRandom().nextBytes(maskKey)
        val frame = ByteArrayOutputStream()
        frame.write(FIN_BIT or opcode)
        if (payload.size <= SHORT_FRAME_LIMIT) {
            frame.write(MASK_BIT or payload.size)
        } else {
            frame.write(MASK_BIT or EXTENDED_LENGTH_16)
            frame.write((payload.size shr 8) and 0xFF)
            frame.write(payload.size and 0xFF)
        }
        frame.write(maskKey)
        val maskedPayload = ByteArray(payload.size) { index ->
            (payload[index].toInt() xor maskKey[index % MASK_BYTES].toInt()).toByte()
        }
        frame.write(maskedPayload)
        output.write(frame.toByteArray())
        output.flush()
    }

    private fun parseNotificationMethod(payload: ByteArray): String? {
        val json = try {
            JSONObject(String(payload, Charsets.UTF_8))
        } catch (_: JSONException) {
            DuneLog.w("WebSocket", "Ignored malformed notification JSON")
            return null
        }
        if (!json.has("method")) return null
        return json.optString("method", "").takeIf { it.isNotBlank() }
    }

    private fun sanitizeHost(raw: String): String {
        val cleaned = raw.trim()
            .removePrefix("http://")
            .removePrefix("https://")
            .removePrefix("ws://")
            .removePrefix("wss://")
            .trimEnd('/')
            .substringBefore('/')
        if (cleaned.startsWith("[")) return cleaned.substringAfter('[').substringBefore(']')
        val isHostWithPort = cleaned.count { it == ':' } == 1 && cleaned.substringAfter(':').toIntOrNull() != null
        return if (isHostWithPort) cleaned.substringBefore(':') else cleaned
    }

    private data class WsFrame(val opcode: Int, val payload: ByteArray)

    private companion object {
        const val CONNECT_TIMEOUT_MS = 3_000
        const val HANDSHAKE_TIMEOUT_MS = 3_000
        const val READ_POLL_TIMEOUT_MS = 1_000
        const val FRAME_BODY_TIMEOUT_MS = 5_000
        const val MAX_HANDSHAKE_BYTES = 8_192
        const val MAX_FRAME_BYTES = 65_536L
        const val WEBSOCKET_KEY_BYTES = 16
        const val WEBSOCKET_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        const val MASK_BYTES = 4
        const val SHORT_FRAME_LIMIT = 125
        const val OPCODE_MASK = 0x0F
        const val MASK_BIT = 0x80
        const val FIN_BIT = 0x80
        const val LENGTH_MASK = 0x7F
        const val OPCODE_TEXT = 0x1
        const val OPCODE_CLOSE = 0x8
        const val OPCODE_PING = 0x9
        const val OPCODE_PONG = 0xA
        const val EXTENDED_LENGTH_16 = 126
        const val EXTENDED_LENGTH_64 = 127
        val HEADER_TERMINATOR = byteArrayOf(13, 10, 13, 10)
    }
}
