package com.dunehd.remote.data.remote

/**
 * CoreELEC 播放过程信息使用的 Kodi InfoLabels。
 * 标签名逐项对照 CoreELEC 皮肤 `DialogPlayerProcessInfo.xml` 与 `Variables.xml`，
 * 通过 JSON-RPC `XBMC.GetInfoLabels` 获取，供 App 监控页展示。
 */
object CoreElecInfoLabels {
    const val CPU_USAGE = "System.CpuUsage"
    const val CPU_TEMPERATURE = "System.CpuTemperature"
    const val CPU_FREQUENCY = "System.CpuFrequency"
    const val MEMORY_USED = "System.Memory(used)"
    const val MEMORY_TOTAL = "System.Memory(total)"
    const val MEMORY_USED_PERCENT = "System.Memory(used.percent)"
    const val SYSTEM_FPS = "System.FPS"
    const val CACHE_LEVEL = "Player.CacheLevel"

    const val VIDEO_DECODER = "Player.Process(videodecoder)"
    const val VIDEO_HW_DECODER = "Player.Process(videohwdecoder)"
    const val AML_PIXEL_FORMAT = "Player.Process(amlogic.pixformat)"
    const val PIXEL_FORMAT = "Player.Process(pixformat)"
    const val DEINTERLACE_METHOD = "Player.Process(deintmethod)"
    const val VIDEO_WIDTH = "Player.Process(videowidth)"
    const val VIDEO_HEIGHT = "Player.Process(videoheight)"
    const val VIDEO_SCAN_TYPE = "Player.Process(videoscantype)"
    const val VIDEO_FPS = "Player.Process(videofps)"
    const val VIDEO_BITRATE = "Player.Process(video.live.mibit.rate)"
    const val VIDEO_DAR = "Player.Process(videodar)"
    const val EOFT_GAMUT = "Player.Process(amlogic.eoft_gamut)"
    const val VIDEO_HDR_TYPE = "Player.Process(video.hdr.type)"
    const val VIDEO_SOURCE_HDR_TYPE = "Player.Process(video.source.hdr.type)"
    const val DOVI_VERSION_MAJOR = "Player.Process(video.dovi.version.major)"
    const val DOVI_VERSION_MINOR = "Player.Process(video.dovi.version.minor)"
    const val DOVI_PROFILE = "Player.Process(video.dovi.profile)"
    const val DOVI_LEVEL = "Player.Process(video.dovi.level)"

    const val VIDEO_CODEC = "VideoPlayer.VideoCodec"

    const val AUDIO_DECODER = "Player.Process(audiodecoder)"
    const val AUDIO_BITS_PER_SAMPLE = "Player.Process(audiobitspersample)"
    const val AUDIO_SAMPLE_RATE = "Player.Process(audiosamplerate)"
    const val AUDIO_LIVE_BITRATE = "Player.Process(audio.live.kibit.rate)"
    const val AUDIO_BITRATE = "VideoPlayer.AudioBitrate"
    const val AUDIO_LANGUAGE = "VideoPlayer.AudioLanguage"
    const val SUBTITLE_LANGUAGE = "VideoPlayer.SubtitlesLanguage"
    const val SUBTITLE_ENABLED = "VideoPlayer.SubtitlesEnabled"

    const val VIDEO_QUEUE_LEVEL = "Player.Process(video.queue.level)"
    const val AUDIO_QUEUE_LEVEL = "Player.Process(audio.queue.level)"

    val SYSTEM_LABELS = listOf(
        CPU_USAGE,
        CPU_TEMPERATURE,
        CPU_FREQUENCY,
        MEMORY_USED,
        MEMORY_TOTAL,
        MEMORY_USED_PERCENT,
        SYSTEM_FPS,
        CACHE_LEVEL
    )

    val PLAYER_LABELS = listOf(
        VIDEO_DECODER,
        VIDEO_HW_DECODER,
        AML_PIXEL_FORMAT,
        PIXEL_FORMAT,
        DEINTERLACE_METHOD,
        VIDEO_WIDTH,
        VIDEO_HEIGHT,
        VIDEO_SCAN_TYPE,
        VIDEO_FPS,
        VIDEO_BITRATE,
        VIDEO_DAR,
        EOFT_GAMUT,
        VIDEO_HDR_TYPE,
        VIDEO_SOURCE_HDR_TYPE,
        DOVI_VERSION_MAJOR,
        DOVI_VERSION_MINOR,
        DOVI_PROFILE,
        DOVI_LEVEL,
        VIDEO_CODEC,
        AUDIO_DECODER,
        AUDIO_BITS_PER_SAMPLE,
        AUDIO_SAMPLE_RATE,
        AUDIO_LIVE_BITRATE,
        AUDIO_BITRATE,
        AUDIO_LANGUAGE,
        SUBTITLE_LANGUAGE,
        SUBTITLE_ENABLED,
        VIDEO_QUEUE_LEVEL,
        AUDIO_QUEUE_LEVEL
    )

    val ALL_LABELS: List<String> = SYSTEM_LABELS + PLAYER_LABELS
}
