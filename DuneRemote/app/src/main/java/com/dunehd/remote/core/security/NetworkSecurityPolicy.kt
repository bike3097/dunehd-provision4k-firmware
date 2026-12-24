package com.dunehd.remote.core.security

import com.dunehd.remote.data.model.SecurityPreferences

enum class NetworkPolicyViolation {
    HTTPS_REQUIRED,
    HOST_NOT_ALLOWED
}

/**
 * 运行时网络安全策略（P3）。
 * 静态 network_security_config.xml 负责系统+用户 CA 信任；这里统一执行可配置的仅 HTTPS 与主机白名单，
 * 覆盖 Kodi HTTP/WebSocket、TinyPPI 与 Emby 全部出站请求。
 */
object NetworkSecurityPolicy {
    @Volatile
    private var current: SecurityPreferences = SecurityPreferences()

    fun update(preferences: SecurityPreferences) {
        current = preferences.normalized()
    }

    fun currentPreferences(): SecurityPreferences = current

    fun normalizeHost(raw: String): String {
        val withoutScheme = raw.trim()
            .removePrefix("http://")
            .removePrefix("https://")
            .removePrefix("ws://")
            .removePrefix("wss://")
            .substringBefore('/')
        val host = if (withoutScheme.startsWith("[")) {
            withoutScheme.substringBefore(']').removePrefix("[")
        } else if (withoutScheme.count { it == ':' } == 1) {
            withoutScheme.substringBefore(':')
        } else {
            withoutScheme
        }
        return host.trim().lowercase()
    }

    fun violation(scheme: String, rawHost: String, preferences: SecurityPreferences = current): NetworkPolicyViolation? {
        val host = normalizeHost(rawHost)
        if (host.isEmpty()) return null
        if (preferences.httpsOnly && !scheme.equals("https", ignoreCase = true) &&
            !scheme.equals("wss", ignoreCase = true)
        ) {
            return NetworkPolicyViolation.HTTPS_REQUIRED
        }
        if (preferences.allowedHosts.isNotEmpty() && host !in preferences.allowedHosts) {
            return NetworkPolicyViolation.HOST_NOT_ALLOWED
        }
        return null
    }
}
