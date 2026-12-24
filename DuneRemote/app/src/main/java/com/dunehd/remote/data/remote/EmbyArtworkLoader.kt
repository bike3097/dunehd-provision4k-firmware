package com.dunehd.remote.data.remote

import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.EmbyConfig
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 通过 Emby REST 接口加载海报/背景/演员头像；仅向当前 Emby 同源地址附带访问令牌。 */
@Suppress("TooGenericExceptionCaught") // 图片加载失败由界面占位图兜底，不影响媒体库浏览
object EmbyArtworkLoader {
    private const val CONNECT_TIMEOUT_MS = 4_000
    private const val READ_TIMEOUT_MS = 8_000
    private const val MAX_ARTWORK_BYTES = 8 * 1024 * 1024

    suspend fun load(config: EmbyConfig, url: String, maxDimension: Int = 720): ImageBitmap? =
        withContext(Dispatchers.IO) {
            if (url.isBlank()) return@withContext null
            val parsed = parseAllowedUrl(url) ?: return@withContext null
            val cacheKey = ArtworkCache.embyKey(config, url, maxDimension)
            ArtworkCache.get(cacheKey)?.let { return@withContext it }
            var connection: HttpURLConnection? = null
            try {
                connection = (parsed.openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    requestMethod = "GET"
                    connectTimeout = CONNECT_TIMEOUT_MS
                    readTimeout = READ_TIMEOUT_MS
                    useCaches = true
                    setRequestProperty("Accept", "image/*")
                    if (config.accessToken.isNotBlank() && EmbyImageUrl.shouldAttachToken(config.baseUrl, url)) {
                        setRequestProperty("X-Emby-Token", config.accessToken)
                        setRequestProperty("X-MediaBrowser-Token", config.accessToken)
                    }
                }
                if (connection.responseCode !in 200..299) {
                    DuneLog.d("Art", "Emby image HTTP ${connection.responseCode}")
                    return@withContext null
                }
                val bytes = connection.inputStream.use { readLimited(it, MAX_ARTWORK_BYTES) }
                    ?: return@withContext null
                if (bytes.isEmpty()) return@withContext null
                decodeSampled(bytes, maxDimension)?.also { ArtworkCache.put(cacheKey, it) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DuneLog.d("Art", "Emby image load failed: ${e.javaClass.simpleName}")
                null
            } finally {
                connection?.disconnect()
            }
        }

    private fun parseAllowedUrl(raw: String): URL? {
        val parsed = runCatching { URL(raw) }.getOrNull() ?: return null
        if (parsed.host.isNullOrBlank()) return null
        return parsed.takeIf { NetworkSecurityPolicy.violation(it.protocol, it.host) == null }
    }

    private fun readLimited(stream: InputStream, maxBytes: Int): ByteArray? {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8 * 1024)
        while (true) {
            val count = stream.read(buffer)
            if (count < 0) break
            if (output.size() + count > maxBytes) {
                DuneLog.d("Art", "Emby image exceeds ${maxBytes}B, skipped")
                return null
            }
            output.write(buffer, 0, count)
        }
        return output.toByteArray()
    }

    private fun decodeSampled(bytes: ByteArray, maxDimension: Int): ImageBitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        var width = bounds.outWidth
        var height = bounds.outHeight
        while (width > maxDimension || height > maxDimension) {
            if (width <= 0 || height <= 0) break
            sample *= 2
            width /= 2
            height /= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.asImageBitmap()
    }
}
