package com.dunehd.remote.ui.remote

import com.dunehd.remote.R
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.TinyPpiConfig
import java.util.Locale
import com.dunehd.remote.data.remote.EmbyException
import com.dunehd.remote.data.remote.KodiRpcException

internal fun validateDeviceConfig(config: DeviceConfig): UiText? = when {
    config.host.isBlank() -> UiText.Resource(R.string.error_host_required)
    !DeviceConfig.isValidPort(config.port) -> UiText.Resource(R.string.error_port_range)
    else -> null
}

internal fun DeviceConfig.normalized(): DeviceConfig {
    var raw = host.trim()
    var https = useHttps
    val lower = raw.lowercase()
    when {
        lower.startsWith("https://") -> {
            https = true
            raw = raw.substring(8)
        }
        lower.startsWith("http://") -> {
            https = false
            raw = raw.substring(7)
        }
    }
    val hostPart = raw.substringBefore('/').trim()
    var parsedPort = port
    var parsedHost = hostPart
    when {
        hostPart.startsWith("[") -> {
            val end = hostPart.indexOf(']')
            if (end > 1) {
                parsedHost = hostPart.substring(0, end + 1)
                val portPart = hostPart.substring(end + 1).removePrefix(":")
                portPart.toIntOrNull()?.takeIf(DeviceConfig::isValidPort)?.let { parsedPort = it }
            }
        }
        hostPart.count { it == ':' } == 1 -> {
            val pieces = hostPart.split(':')
            val possiblePort = pieces[1].toIntOrNull()
            if (possiblePort != null && DeviceConfig.isValidPort(possiblePort)) {
                parsedHost = pieces[0]
                parsedPort = possiblePort
            }
        }
        hostPart.count { it == ':' } > 1 -> parsedHost = "[$hostPart]"
    }
    return copy(
        name = name.trim(),
        host = parsedHost.trim(),
        port = parsedPort,
        username = username.trim(),
        macAddress = macAddress.trim(),
        useHttps = https
    )
}

internal fun Throwable.userMessage(): UiText = when (this) {
    is KodiRpcException -> UiText.Resource(messageRes, formatArgs)
    is EmbyException -> UiText.Resource(messageRes, formatArgs)
    else -> UiText.Resource(R.string.error_generic)
}

internal fun validateTinyPpiConfig(config: TinyPpiConfig, host: String): UiText? = when {
    !config.enabled -> null
    host.isBlank() -> UiText.Resource(R.string.error_host_required)
    !config.isValidPort -> UiText.Resource(R.string.error_tinyppi_port_range)
    else -> null
}

internal fun TinyPpiConfig.normalizedTinyPpi(): TinyPpiConfig = copy(
    port = if (port == 0) TinyPpiConfig.DEFAULT_PORT else port,
    token = token.trim().uppercase(Locale.US)
)
