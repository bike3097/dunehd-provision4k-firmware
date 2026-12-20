package com.dunehd.remote.data.settings

import com.dunehd.remote.data.model.EmbyConfig
import java.net.URLDecoder
import java.net.URLEncoder

/** 将 Emby 配置编码为单行文本；密码/令牌由调用方先加密，字段用 URL 编码避免分隔符冲突。 */
object EmbyConfigCodec {
    private const val SEPARATOR = "|"
    private const val FIELD_COUNT = 8

    fun encode(config: EmbyConfig): String = listOf(
        config.serverUrl,
        config.username,
        config.password,
        config.accessToken,
        config.userId,
        config.serverName,
        config.serverVersion,
        config.deviceId
    ).joinToString(SEPARATOR) { encodeField(it) }

    fun decode(raw: String): EmbyConfig? {
        if (raw.isBlank()) return null
        val parts = raw.split(SEPARATOR)
        if (parts.size != FIELD_COUNT) return null
        val fields = parts.map { decodeField(it) ?: return null }
        return EmbyConfig(
            serverUrl = fields[0],
            username = fields[1],
            password = fields[2],
            accessToken = fields[3],
            userId = fields[4],
            serverName = fields[5],
            serverVersion = fields[6],
            deviceId = fields[7]
        )
    }

    private fun encodeField(value: String): String =
        URLEncoder.encode(value, Charsets.UTF_8.name())

    private fun decodeField(value: String): String? = runCatching {
        URLDecoder.decode(value, Charsets.UTF_8.name())
    }.getOrNull()
}
