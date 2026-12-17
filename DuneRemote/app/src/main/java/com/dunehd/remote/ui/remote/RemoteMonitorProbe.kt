package com.dunehd.remote.ui.remote

import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.MonitorInfo
import com.dunehd.remote.data.model.TinyPpiConfig
import com.dunehd.remote.data.model.TinyPpiSnapshot
import com.dunehd.remote.domain.repository.RemoteRepository
import kotlinx.coroutines.CancellationException

/** 读取 CoreELEC 播放过程信息；失败时返回 null 并节流日志，不影响主播放轮询。 */
@Suppress("TooGenericExceptionCaught") // 监控信息为附加数据，任何网络/解析异常都不应中断主播放轮询
class RemoteMonitorProbe(private val repository: RemoteRepository) {
    private var failureLogged = false

    suspend fun fetch(config: DeviceConfig): MonitorInfo? {
        return try {
            val info = repository.fetchMonitorInfo(config)
            if (failureLogged) {
                DuneLog.i("ViewModel", "CoreELEC process info labels available again")
                failureLogged = false
            }
            info
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!failureLogged) {
                DuneLog.w("ViewModel", "XBMC.GetInfoLabels unavailable, keeping previous monitor info", e)
                failureLogged = true
            } else {
                DuneLog.d("ViewModel", "XBMC.GetInfoLabels refresh failed: ${e.javaClass.simpleName}")
            }
            null
        }
    }
}

data class TinyPpiProbeResult(
    val available: Boolean = false,
    val snapshot: TinyPpiSnapshot? = null
)

/** 读取 TinyPPI HTTP 快照；未启用或请求失败时返回不可用，由监控页自动回退 InfoLabels。 */
@Suppress("TooGenericExceptionCaught") // 增强数据源失败不得影响主播放轮询
class TinyPpiMonitorProbe(private val repository: RemoteRepository) {
    private var failureLogged = false

    fun reset() {
        failureLogged = false
    }

    suspend fun fetch(config: DeviceConfig, tinyConfig: TinyPpiConfig): TinyPpiProbeResult {
        if (!tinyConfig.enabled) return TinyPpiProbeResult()
        return try {
            val snapshot = repository.fetchTinyPpiState(config, tinyConfig)
            if (failureLogged) {
                DuneLog.i("ViewModel", "TinyPPI monitor API available again")
                failureLogged = false
            }
            TinyPpiProbeResult(available = true, snapshot = snapshot)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!failureLogged) {
                DuneLog.w("ViewModel", "TinyPPI unavailable, falling back to InfoLabels", e)
                failureLogged = true
            } else {
                DuneLog.d("ViewModel", "TinyPPI refresh failed: ${e.javaClass.simpleName}")
            }
            TinyPpiProbeResult()
        }
    }
}
