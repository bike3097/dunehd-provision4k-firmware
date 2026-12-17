package com.dunehd.remote.domain.repository

import com.dunehd.remote.data.model.DiscoveredDevice

interface DeviceDiscovery {
    suspend fun discover(timeoutMs: Long = DEFAULT_TIMEOUT_MS): List<DiscoveredDevice>

    companion object {
        const val DEFAULT_TIMEOUT_MS = 3000L
    }
}

interface DeviceWaker {
    /** 发送 Wake-on-LAN 魔术包；MAC 地址格式非法时返回 false，网络异常向上抛出。 */
    suspend fun wake(macAddress: String): Boolean
}
