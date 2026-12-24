package com.dunehd.remote.data.model

/** P2 主题扩展：经典黑金 / OPPO 蓝光机 / 典雅银 / 中国红。 */
enum class ThemeStyle(val storageValue: String) {
    CLASSIC_GOLD("classic_gold"),
    OPPO_BLUE("oppo_blue"),
    ELEGANT_SILVER("elegant_silver"),
    CHINA_RED("china_red");

    companion object {
        fun fromStorage(value: String?): ThemeStyle =
            entries.firstOrNull { it.storageValue == value } ?: CLASSIC_GOLD
    }
}

/** 触感强度；映射到 Android 系统 HapticFeedbackConstants，不依赖机型私有接口。 */
enum class HapticStrength(val storageValue: String) {
    LIGHT("light"),
    MEDIUM("medium"),
    STRONG("strong");

    companion object {
        fun fromStorage(value: String?): HapticStrength =
            entries.firstOrNull { it.storageValue == value } ?: MEDIUM
    }
}

/**
 * P2 按键与反馈设置：触感强度、按键音开关、底部四个快捷按键的可自定义布局。
 * quickActions 固定 4 个槽位，允许从 [QUICK_ACTION_CHOICES] 中选择且互不重复。
 */
data class InputPreferences(
    val hapticStrength: HapticStrength = HapticStrength.MEDIUM,
    val keySound: Boolean = true,
    val quickActions: List<RemoteAction> = DEFAULT_QUICK_ACTIONS
) {
    fun sanitized(): InputPreferences {
        val cleaned = quickActions
            .filter { it in QUICK_ACTION_CHOICES }
            .distinct()
            .toMutableList()
        DEFAULT_QUICK_ACTIONS.forEach { action ->
            if (cleaned.size < QUICK_SLOT_COUNT && action !in cleaned) cleaned.add(action)
        }
        QUICK_ACTION_CHOICES.forEach { action ->
            if (cleaned.size < QUICK_SLOT_COUNT && action !in cleaned) cleaned.add(action)
        }
        return copy(quickActions = cleaned.take(QUICK_SLOT_COUNT))
    }

    /** 切换某个槽位的动作，自动跳过其它槽位已经占用的动作。 */
    fun cycleQuickAction(slot: Int, forward: Boolean = true): InputPreferences {
        val current = sanitized()
        if (slot !in 0 until QUICK_SLOT_COUNT) return current
        val used = current.quickActions.toMutableSet()
        val active = current.quickActions[slot]
        used.remove(active)
        val start = QUICK_ACTION_CHOICES.indexOf(active).let { if (it < 0) 0 else it }
        val step = if (forward) 1 else -1
        var candidate = active
        for (offset in 1..QUICK_ACTION_CHOICES.size) {
            val index = ((start + step * offset) % QUICK_ACTION_CHOICES.size + QUICK_ACTION_CHOICES.size) %
                QUICK_ACTION_CHOICES.size
            val next = QUICK_ACTION_CHOICES[index]
            if (next !in used) {
                candidate = next
                break
            }
        }
        val updated = current.quickActions.toMutableList()
        updated[slot] = candidate
        return current.copy(quickActions = updated)
    }

    companion object {
        const val QUICK_SLOT_COUNT = 4
        val DEFAULT_QUICK_ACTIONS: List<RemoteAction> = listOf(
            RemoteAction.REWIND,
            RemoteAction.FAST_FORWARD,
            RemoteAction.VOLUME_DOWN,
            RemoteAction.VOLUME_UP
        )
        val QUICK_ACTION_CHOICES: List<RemoteAction> = listOf(
            RemoteAction.REWIND,
            RemoteAction.FAST_FORWARD,
            RemoteAction.VOLUME_DOWN,
            RemoteAction.VOLUME_UP,
            RemoteAction.PREVIOUS,
            RemoteAction.NEXT,
            RemoteAction.STOP,
            RemoteAction.INFO,
            RemoteAction.CODEC_INFO
        )
    }
}

/** P3 网络安全策略：仅 HTTPS、可选主机白名单（空表示不限制主机）。 */
data class SecurityPreferences(
    val httpsOnly: Boolean = false,
    val allowedHosts: List<String> = emptyList()
) {
    fun normalized(): SecurityPreferences = copy(
        allowedHosts = allowedHosts
            .map(::normalizeHost)
            .filter { it.isNotEmpty() }
            .distinct()
    )

    companion object {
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

        fun parseHosts(raw: String): List<String> = raw
            .split(',', '\n', ';', ' ')
            .map(::normalizeHost)
            .filter { it.isNotEmpty() }
            .distinct()
    }
}
