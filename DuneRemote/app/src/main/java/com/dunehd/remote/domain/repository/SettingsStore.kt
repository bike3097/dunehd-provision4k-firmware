package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.InputPreferences
import com.dunehd.remote.data.model.PlaybackHistoryEntry
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.ThemeStyle
import com.dunehd.remote.data.model.TinyPpiConfig

/** 多设备连接参数的持久化接口；实现必须保证读写不阻塞调用线程。 */
@Suppress("TooManyFunctions")
interface SettingsStore {
    suspend fun loadDevices(): List<DeviceConfig>
    suspend fun loadActiveDevice(): DeviceConfig?
    suspend fun saveDevice(config: DeviceConfig): DeviceConfig
    suspend fun deleteDevice(id: String)
    suspend fun setActiveDevice(id: String)
    suspend fun loadTinyPpiConfig(): TinyPpiConfig
    suspend fun saveTinyPpiConfig(config: TinyPpiConfig)

    /** 原生 Emby 连接配置（密码与令牌由存储层加密保存）。 */
    suspend fun loadEmbyConfig(): EmbyConfig = EmbyConfig()
    suspend fun saveEmbyConfig(config: EmbyConfig) {}

    /** 外观主题模式；默认 AUTO（按本地时间自动切换日/夜间主题）。 */
    suspend fun loadThemeMode(): ThemeMode = ThemeMode.AUTO
    suspend fun saveThemeMode(mode: ThemeMode) {}

    /** P2 主题风格：经典黑金 / OPPO 蓝光机 / 典雅银 / 中国红。 */
    suspend fun loadThemeStyle(): ThemeStyle = ThemeStyle.CLASSIC_GOLD
    suspend fun saveThemeStyle(style: ThemeStyle) {}

    /** P2 按键布局、触感强度与按键音。 */
    suspend fun loadInputPreferences(): InputPreferences = InputPreferences()
    suspend fun saveInputPreferences(preferences: InputPreferences) {}

    /** P3 仅 HTTPS 与主机白名单。 */
    suspend fun loadSecurityPreferences(): SecurityPreferences = SecurityPreferences()
    suspend fun saveSecurityPreferences(preferences: SecurityPreferences) {}

    /** 遥控器历史播放记录（按类型与最近播放时间持久化）。 */
    suspend fun loadPlaybackHistory(): List<PlaybackHistoryEntry> = emptyList()
    suspend fun savePlaybackHistory(entries: List<PlaybackHistoryEntry>) {}
}
