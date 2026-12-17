package com.dunehd.remote.data.settings

import com.dunehd.remote.data.model.DeviceConfig
import java.net.URLDecoder
import java.net.URLEncoder

/** 将设备配置编码为单行文本，字段经 URL 编码后用 `|` 分隔，避免依赖 org.json 便于 JVM 单测。 */
object DeviceCodec {
    private const val SEPARATOR = "|"
    private const val FIELD_COUNT = 8
    private const val HTTPS_TRUE = "1"

    fun encode(device: DeviceConfig): String = listOf(
        device.id,
        device.name,
        device.host,
        device.port.toString(),
        device.username,
        device.password,
        if (device.useHttps) HTTPS_TRUE else "0",
        device.macAddress
    ).joinToString(SEPARATOR) { encodeField(it) }

    fun decode(raw: String): DeviceConfig? {
        val parts = raw.split(SEPARATOR)
        if (parts.size != FIELD_COUNT) return null
        val fields = parts.map { decodeField(it) ?: return null }
        val port = fields[3].toIntOrNull()?.takeIf(DeviceConfig::isValidPort) ?: return null
        val host = fields[2].trim()
        if (host.isBlank()) return null
        return DeviceConfig(
            id = fields[0],
            name = fields[1],
            host = host,
            port = port,
            username = fields[4],
            password = fields[5],
            useHttps = fields[6] == HTTPS_TRUE,
            macAddress = fields[7]
        )
    }

    fun encodeAll(devices: List<DeviceConfig>): String =
        devices.joinToString("\n") { encode(it) }

    fun decodeAll(raw: String): List<DeviceConfig> =
        raw.lineSequence().mapNotNull { line -> if (line.isBlank()) null else decode(line) }.toList()

    private fun encodeField(value: String): String =
        URLEncoder.encode(value, Charsets.UTF_8.name())

    private fun decodeField(value: String): String? = runCatching {
        URLDecoder.decode(value, Charsets.UTF_8.name())
    }.getOrNull()
}
