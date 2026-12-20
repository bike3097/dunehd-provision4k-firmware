package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.model.TinyPpiConfig

/** 多设备连接参数的持久化接口；实现必须保证读写不阻塞调用线程。 */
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
}
