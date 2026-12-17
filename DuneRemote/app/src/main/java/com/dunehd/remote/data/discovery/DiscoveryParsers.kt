package com.dunehd.remote.data.discovery

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.DiscoveryMethod
import java.net.URI

/** 纯函数解析器，便于 JVM 单元测试。 */
object DiscoveryParsers {
    private val FRIENDLY_NAME = Regex("<friendlyName>(.*?)</friendlyName>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
    private val LOCATION_HEADER = Regex("^location\\s*:\\s*(\\S+)\\s*$", RegexOption.IGNORE_CASE)

    fun parseSsdpLocation(response: String): String? =
        response.lineSequence().mapNotNull { LOCATION_HEADER.find(it.trim())?.groupValues?.get(1) }.firstOrNull()

    fun parseFriendlyName(xml: String): String? =
        FRIENDLY_NAME.find(xml)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotBlank() }?.let(::unescapeXml)

    fun isKodiDescription(xml: String): Boolean =
        xml.contains("kodi", ignoreCase = true) || xml.contains("xbmc", ignoreCase = true)

    fun parseHttpHostPort(url: String): Pair<String, Int>? = runCatching {
        val uri = URI(url)
        val host = uri.host?.takeIf { it.isNotBlank() } ?: return null
        val port = if (uri.port > 0) uri.port else 80
        host to port
    }.getOrNull()

    /**
     * 将 Kodi Zeroconf 服务映射为 HTTP JSON-RPC 设备：
     * - `_xbmc-jsonrpc-h._tcp` 是 HTTP Web 服务，直接使用其端口（默认 8080）；
     * - `_xbmc-jsonrpc._tcp` 是 TCP/WebSocket 服务（默认 9090），不能当 HTTP 端口用，
     *   这里仅借用它发现主机，HTTP 端口回退到 Kodi 默认 8080。
     */
    fun deviceFromMdns(
        serviceName: String?,
        host: String,
        servicePort: Int,
        serviceType: String
    ): DiscoveredDevice? {
        val cleanHost = host.trim().substringBefore('%')
        if (cleanHost.isBlank()) return null
        val isHttpService = serviceType.trimStart().startsWith("_xbmc-jsonrpc-h._tcp", ignoreCase = true)
        val httpPort = if (isHttpService) {
            servicePort.takeIf(DeviceConfig::isValidPort) ?: DeviceConfig.DEFAULT_PORT
        } else {
            DeviceConfig.DEFAULT_PORT
        }
        val name = serviceName?.trim()?.takeIf { it.isNotBlank() } ?: cleanHost
        return DiscoveredDevice(name, cleanHost, httpPort, useHttps = false, method = DiscoveryMethod.MDNS)
    }

    fun dedupe(devices: List<DiscoveredDevice>): List<DiscoveredDevice> {
        val seen = LinkedHashMap<String, DiscoveredDevice>()
        devices.forEach { device -> seen.putIfAbsent(device.key, device) }
        return seen.values.toList()
    }

    private fun unescapeXml(value: String): String = value
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
}
