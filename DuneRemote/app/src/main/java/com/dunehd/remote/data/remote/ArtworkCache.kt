package com.dunehd.remote.data.remote

import androidx.compose.ui.graphics.ImageBitmap
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.EmbyConfig

/** 海报/背景/演员头像的轻量 LRU 内存缓存，避免列表重组或返回页面时重复下载。 */
internal object ArtworkCache {
    private const val MAX_ENTRIES = 16

    private val entries = object : LinkedHashMap<String, ImageBitmap>(MAX_ENTRIES, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, ImageBitmap>?): Boolean =
            size > MAX_ENTRIES
    }

    @Synchronized
    fun get(key: String): ImageBitmap? = entries[key]

    @Synchronized
    fun put(key: String, bitmap: ImageBitmap) {
        entries[key] = bitmap
    }

    fun embyKey(config: EmbyConfig, url: String, maxDimension: Int): String =
        "${config.baseUrl}|${config.accessToken.hashCode()}|$maxDimension|$url"

    fun kodiKey(config: DeviceConfig, art: String): String =
        "${config.displayAddress}|${config.username.hashCode()}|${config.password.hashCode()}|$art"
}
