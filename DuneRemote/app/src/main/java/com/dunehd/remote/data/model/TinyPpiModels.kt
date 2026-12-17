package com.dunehd.remote.data.model

/** TinyPPI（script.tinyppi）HTTP 监控接口配置，服务运行在当前播放设备的同一 IP 上。 */
data class TinyPpiConfig(
    val enabled: Boolean = false,
    val port: Int = DEFAULT_PORT,
    val token: String = ""
) {
    val isValidPort: Boolean
        get() = DeviceConfig.isValidPort(port)

    companion object {
        const val DEFAULT_PORT = 8099
    }
}

/** `/api/hello` 返回的最小能力信息。 */
data class TinyPpiHello(
    val version: String = "",
    val authRead: Boolean = false
)

data class TinyPpiMetrics(
    val cpu: String = "",
    val cpuTemp: String = "",
    val memory: String = "",
    val cache: String = "",
    val fpsIn: String = "",
    val fpsDrop: String = "",
    val fpsOut: String = "",
    val aspect: String = ""
)

data class TinyPpiRow(
    val label: String = "",
    val value: String = "",
    val detail: String = ""
)

data class TinyPpiGroup(
    val id: String = "",
    val title: String = "",
    val rows: List<TinyPpiRow> = emptyList()
)

/** `/api/state` 快照的 App 侧裁剪结果，仅保留监控页展示与 [MonitorInfo] 回退合并所需字段。 */
data class TinyPpiSnapshot(
    val playing: Boolean = false,
    val paused: Boolean = false,
    val title: String = "",
    val hdrType: String = "",
    val effectiveHdr: String = "",
    val outputType: String = "",
    val time: String = "",
    val duration: String = "",
    val vs10Output: String = "",
    val metrics: TinyPpiMetrics = TinyPpiMetrics(),
    val groups: List<TinyPpiGroup> = emptyList(),
    val metadata: List<TinyPpiRow> = emptyList()
)

enum class TinyPpiStatus {
    DISABLED,
    CONNECTED,
    UNAVAILABLE
}

/** 设置页 TinyPPI 交互统一入口，避免 ViewModel 方法数量膨胀。 */
sealed interface TinyPpiUiAction {
    data object Open : TinyPpiUiAction
    data object Dismiss : TinyPpiUiAction
    data class UpdateDraft(val config: TinyPpiConfig) : TinyPpiUiAction
    data object Test : TinyPpiUiAction
    data object Save : TinyPpiUiAction
}
