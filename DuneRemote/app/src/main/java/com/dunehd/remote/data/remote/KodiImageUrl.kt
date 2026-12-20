package com.dunehd.remote.data.remote

import com.dunehd.remote.data.model.DeviceConfig
import java.net.URL
import java.net.URLEncoder

/** 把 Kodi 返回的 art 地址转成可由手机直接访问的 /image/ 地址。 */
object KodiImageUrl {
    fun build(config: DeviceConfig, art: String): String {
        val raw = art.trim()
        if (raw.startsWith("http://") || raw.startsWith("https://")) return raw
        val host = config.host.trim()
            .removePrefix("http://")
            .removePrefix("https://")
            .trimEnd('/')
            .substringBefore('/')
        if (host.isBlank()) return ""
        val encoded = URLEncoder.encode(raw, "UTF-8").replace("+", "%20")
        return "${config.scheme}://$host:${config.port}/image/$encoded"
    }

    /**
     * 仅对当前 Kodi 主机同协议、同端口的图片请求附带 Basic Auth，
     * 防止 Kodi 返回的第三方 http(s) 海报地址被顺带发出设备凭据。
     */
    fun shouldAttachAuth(config: DeviceConfig, url: String): Boolean = runCatching {
        val parsed = URL(url)
        val expectedHost = normalizedHost(config)
        val actualHost = parsed.host.orEmpty().trim('[', ']')
        val actualPort = if (parsed.port != -1) parsed.port else if (parsed.protocol == "https") 443 else 80
        parsed.protocol.equals(config.scheme, ignoreCase = true) &&
            actualHost.equals(expectedHost, ignoreCase = true) &&
            actualPort == config.port
    }.getOrDefault(false)

    private fun normalizedHost(config: DeviceConfig): String = config.host.trim()
        .removePrefix("http://")
        .removePrefix("https://")
        .trimEnd('/')
        .substringBefore('/')
        .removePrefix("[")
        .removeSuffix("]")
        .substringBefore(']')
}
