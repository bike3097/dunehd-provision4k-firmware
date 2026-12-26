package com.dunehd.remote.data.model

import java.util.Locale

data class DeviceConfig(
    val id: String = "",
    val name: String = "",
    val host: String = "",
    val port: Int = DEFAULT_PORT,
    val username: String = "",
    val password: String = "",
    val useHttps: Boolean = false,
    val macAddress: String = ""
) {
    val isValid: Boolean
        get() = host.trim().isNotEmpty() && isValidPort(port)

    val displayName: String
        get() = name.trim().ifBlank { host.trim() }

    val scheme: String
        get() = if (useHttps) "https" else "http"

    val webSocketScheme: String
        get() = if (useHttps) "wss" else "ws"

    val webSocketPort: Int
        get() = if (useHttps) DEFAULT_WSS_PORT else DEFAULT_WS_PORT

    val displayAddress: String
        get() = "$scheme://${host.trim()}:$port"

    companion object {
        const val DEFAULT_PORT = 8080
        const val DEFAULT_WS_PORT = 9090
        const val DEFAULT_WSS_PORT = 9091
        const val MIN_PORT = 1
        const val MAX_PORT = 65535

        fun isValidPort(port: Int): Boolean = port in MIN_PORT..MAX_PORT
    }
}

data class ServerInfo(
    val name: String,
    val version: String
)

data class PlaybackStreamInfo(
    val videoCodec: String = "",
    val videoWidth: Int = 0,
    val videoHeight: Int = 0,
    val videoFps: Double = 0.0,
    val audioCodec: String = "",
    val audioChannels: Int = 0,
    val audioLanguage: String = "",
    val audioTitle: String = "",
    val subtitleLanguage: String = "",
    val subtitleEnabled: Boolean = false
) {
    val resolution: String
        get() = if (videoWidth > 0 && videoHeight > 0) "${videoWidth}×${videoHeight}" else ""
}

data class PlayerSnapshot(
    val active: Boolean = false,
    val mediaType: String? = null,
    val title: String = "",
    val subtitle: String = "",
    val percentage: Float = 0f,
    val elapsedSeconds: Int = 0,
    val totalSeconds: Int = 0,
    val isPlaying: Boolean = false,
    val filePath: String = "",
    val streamInfo: PlaybackStreamInfo = PlaybackStreamInfo(),
    /** 当前播放条目所属剧集库 ID；非剧集或信息缺失时为 null，用于“剧集库选集”直达分集。 */
    val tvShowId: Int? = null,
    val seasonNumber: Int? = null,
    /** Player.GetItem 返回的媒体类型（movie / episode 等）与视频库 DBID，用于历史播放归类。 */
    val dbType: String = "",
    val dbId: Int = 0,
    /** 当前条目海报（art.poster / art.thumb / thumbnail），历史记录离线展示用。 */
    val poster: String = ""
) {
    companion object {
        fun idle(): PlayerSnapshot = PlayerSnapshot()
    }
}

/**
 * CoreELEC `DialogPlayerProcessInfo` 播放过程信息。
 * 数据来自 Kodi JSON-RPC `XBMC.GetInfoLabels`，标签名与 CoreELEC 皮肤
 * `packages/mediacenter/kodi-theme-modv2/files/xml/DialogPlayerProcessInfo.xml` 对齐。
 */
data class MonitorInfo(
    val cpuUsage: String = "",
    val cpuTemperature: String = "",
    val cpuFrequency: String = "",
    val memoryUsed: String = "",
    val memoryTotal: String = "",
    val memoryUsedPercent: String = "",
    val systemFps: String = "",
    val cacheLevel: String = "",
    val videoDecoder: String = "",
    val videoCodec: String = "",
    val videoHardwareDecoder: Boolean = false,
    val pixelFormat: String = "",
    val deinterlaceMethod: String = "",
    val videoWidth: String = "",
    val videoHeight: String = "",
    val videoScanType: String = "",
    val videoFps: String = "",
    val videoBitrate: String = "",
    val videoDar: String = "",
    val eoftGamut: String = "",
    val videoHdrType: String = "",
    val videoSourceHdrType: String = "",
    val doviVersion: String = "",
    val doviProfile: String = "",
    val doviLevel: String = "",
    val audioDecoder: String = "",
    val audioBitsPerSample: String = "",
    val audioSampleRate: String = "",
    val audioBitrate: String = "",
    val videoQueueLevel: String = "",
    val audioQueueLevel: String = "",
    val audioLanguage: String = "",
    val subtitleLanguage: String = "",
    val subtitleEnabled: Boolean = false
) {
    val hasDoviData: Boolean
        get() = doviVersion.isNotBlank() || doviProfile.isNotBlank() || doviLevel.isNotBlank()

    val hasProcessData: Boolean
        get() = listOf(
            videoDecoder, pixelFormat, deinterlaceMethod, videoBitrate, systemFps,
            eoftGamut, videoHdrType, videoSourceHdrType, doviVersion, doviProfile, doviLevel, audioDecoder,
            audioBitsPerSample, audioSampleRate, audioBitrate
        ).any(String::isNotBlank)

    val hasSystemData: Boolean
        get() = listOf(
            cpuUsage, cpuTemperature, cpuFrequency, memoryUsed, memoryTotal, memoryUsedPercent
        ).any(String::isNotBlank)

    val resolution: String
        get() = if (videoWidth.isNotBlank() && videoHeight.isNotBlank()) {
            "${videoWidth.replace(",", "")}×${videoHeight.replace(",", "")}$videoScanType"
        } else {
            ""
        }
}

/** 监控页媒体信息：优先 Kodi streamdetails，缺失时（如 ISO/VFS 起播）回退 CoreELEC InfoLabels。 */
fun resolveVideoCodec(info: PlaybackStreamInfo, monitor: MonitorInfo): String =
    info.videoCodec
        .ifBlank { monitor.videoCodec }
        .ifBlank { monitor.videoDecoder }
        .uppercase(Locale.US)

fun resolveVideoResolution(info: PlaybackStreamInfo, monitor: MonitorInfo): String =
    info.resolution.ifBlank { monitor.resolution }

fun resolveVideoFps(info: PlaybackStreamInfo, monitor: MonitorInfo): Double {
    if (info.videoFps.isFinite() && info.videoFps > 0.0) return info.videoFps
    return monitor.videoFps.replace(",", "").trim().toDoubleOrNull()
        ?.takeIf { it.isFinite() && it > 0.0 } ?: 0.0
}


/** 外观主题模式：AUTO 按本地时间自动切换日间胶片 / 夜间放映厅。 */
enum class ThemeMode(val storageValue: String) {
    AUTO("auto"),
    LIGHT("light"),
    DARK("dark");

    companion object {
        fun fromStorage(raw: String?): ThemeMode =
            entries.firstOrNull { it.storageValue == raw } ?: AUTO
    }
}

enum class ConnectionStatus {
    DISCONNECTED,
    CONNECTING,
    CONNECTED,
    RECONNECTING,
    ERROR
}

enum class DiscoveryMethod {
    SSDP,
    MDNS
}

data class DiscoveredDevice(
    val name: String,
    val host: String,
    val port: Int = DeviceConfig.DEFAULT_PORT,
    val useHttps: Boolean = false,
    val method: DiscoveryMethod = DiscoveryMethod.SSDP
) {
    val key: String
        get() = "$host:$port"
}

data class MediaTrack(
    val index: Int,
    val label: String
)

data class PlaybackTracks(
    val playerId: Int,
    val audioTracks: List<MediaTrack>,
    val currentAudioIndex: Int,
    val subtitleTracks: List<MediaTrack>,
    val currentSubtitleIndex: Int?,
    val subtitleEnabled: Boolean
)

data class PlaylistItem(
    val index: Int,
    val title: String,
    val subtitle: String = ""
)

data class PlaylistSelection(
    val playerId: Int,
    val items: List<PlaylistItem>
)

enum class TrackKind {
    AUDIO,
    SUBTITLE
}

object MediaType {
    const val VIDEO = "video"
    const val AUDIO = "audio"
    const val PICTURE = "picture"
}

/**
 * Kodi Input.ExecuteAction 动作名映射。
 * 动作名对齐 Kodi 21.2-Omega `CActionTranslator::ActionMappings` 与 CoreELEC
 * `packages/mediacenter/kodi/scripts/kodi-remote`：
 * - 上一首/下一首为 `skipprevious` / `skipnext`（`previous` / `next` 不存在）
 * - `home` 不在 action 映射中，客户端改为调用 `GUI.ActivateWindow(window=home)`
 * - `codecinfo` 对应 CoreELEC `kodi-remote` 的 `o` 键，打开 DialogPlayerProcessInfo
 */
enum class RemoteAction(val action: String) {
    UP("up"),
    DOWN("down"),
    LEFT("left"),
    RIGHT("right"),
    SELECT("select"),
    BACK("back"),
    HOME("home"),
    MENU("contextmenu"),
    INFO("info"),
    CODEC_INFO("codecinfo"),
    PLAY_PAUSE("playpause"),
    STOP("stop"),
    REWIND("rewind"),
    FAST_FORWARD("fastforward"),
    PREVIOUS("skipprevious"),
    NEXT("skipnext"),
    MUTE("mute"),
    VOLUME_UP("volumeup"),
    VOLUME_DOWN("volumedown")
}
