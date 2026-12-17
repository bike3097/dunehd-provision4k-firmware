package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DeviceConfig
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
}
