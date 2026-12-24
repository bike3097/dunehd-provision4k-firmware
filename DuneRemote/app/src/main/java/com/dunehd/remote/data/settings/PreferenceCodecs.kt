package com.dunehd.remote.data.settings

import com.dunehd.remote.data.model.HapticStrength
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.data.model.SecurityPreferences

/** 按键与反馈设置的轻量文本编码，便于 SharedPreferences 存储和 JVM 单测。 */
object InputPreferencesCodec {
    private const val SEPARATOR = "|"
    private const val PART_COUNT = 3

    fun encode(prefs: InputPreferences): String {
        val safe = prefs.sanitized()
        return listOf(
            safe.hapticStrength.storageValue,
            if (safe.keySound) "1" else "0",
            safe.quickActions.joinToString(",") { it.name }
        ).joinToString(SEPARATOR)
    }

    fun decode(raw: String?): InputPreferences {
        if (raw.isNullOrBlank()) return InputPreferences()
        val parts = raw.split(SEPARATOR)
        if (parts.size != PART_COUNT) return InputPreferences()
        val actions = parts[2].split(',').mapNotNull { name ->
            RemoteAction.entries.firstOrNull { it.name == name }
        }
        return InputPreferences(
            hapticStrength = HapticStrength.fromStorage(parts[0]),
            keySound = parts[1] != "0",
            quickActions = actions
        ).sanitized()
    }
}

/** 网络安全策略编码：`httpsOnly|host1,host2`。 */
object SecurityPreferencesCodec {
    private const val SEPARATOR = "|"

    fun encode(prefs: SecurityPreferences): String {
        val safe = prefs.normalized()
        return "${if (safe.httpsOnly) "1" else "0"}$SEPARATOR${safe.allowedHosts.joinToString(",")}"
    }

    fun decode(raw: String?): SecurityPreferences {
        if (raw.isNullOrBlank()) return SecurityPreferences()
        val parts = raw.split(SEPARATOR)
        return SecurityPreferences(
            httpsOnly = parts.firstOrNull() == "1",
            allowedHosts = SecurityPreferences.parseHosts(parts.getOrElse(1) { "" })
        ).normalized()
    }
}
