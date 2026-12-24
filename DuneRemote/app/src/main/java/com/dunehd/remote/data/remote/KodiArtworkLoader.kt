package com.dunehd.remote.data.remote

import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 通过 Kodi Web 服务加载影视库海报；不引入额外图片库，失败时由界面显示占位图。 */
@Suppress("TooGenericExceptionCaught") // 海报加载失败由占位图兜底，不能影响影视库列表
object KodiArtworkLoader {
    private const val CONNECT_TIMEOUT_MS = 4_000
    private const val READ_TIMEOUT_MS = 8_000
    private const val MAX_DIMENSION = 640
    private const val MAX_ARTWORK_BYTES = 5 * 1024 * 1024

    suspend fun load(config: DeviceConfig, art: String): ImageBitmap? = withContext(Dispatchers.IO) {
        val url = KodiImageUrl.build(config, art)
        if (url.isBlank()) return@withContext null
        val parsed = parseAllowedUrl(url) ?: return@withContext null
        val cacheKey = ArtworkCache.kodiKey(config, art)
        ArtworkCache.get(cacheKey)?.let { return@withContext it }
        fetchBitmap(parsed, config, url, cacheKey)
    }

    private fun fetchBitmap(
        parsed: URL,
        config: DeviceConfig,
        url: String,
        cacheKey: String
    ): ImageBitmap? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (parsed.openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                useCaches = false
                instanceFollowRedirects = false
                if ((config.username.isNotBlank() || config.password.isNotBlank()) &&
                    KodiImageUrl.shouldAttachAuth(config, url)
                ) {
                    val token = Base64.encodeToString(
                        "${config.username}:${config.password}".toByteArray(Charsets.UTF_8),
                        Base64.NO_WRAP
                    )
                    setRequestProperty("Authorization", "Basic $token")
                }
            }
            if (connection.responseCode !in 200..299) {
                DuneLog.d("Art", "Poster HTTP ${connection.responseCode}")
                null
            } else {
                val bytes = connection.inputStream.use { readLimited(it, MAX_ARTWORK_BYTES) }
                if (bytes == null || bytes.isEmpty()) {
                    null
                } else {
                    decodeSampled(bytes)?.also { ArtworkCache.put(cacheKey, it) }
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            DuneLog.d("Art", "Poster load failed: ${e.javaClass.simpleName}")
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
                DuneLog.d("Art", "Poster payload exceeds ${maxBytes}B, skipped")
                return null
            }
            output.write(buffer, 0, count)
        }
        return output.toByteArray()
    }

    private fun decodeSampled(bytes: ByteArray): ImageBitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        var width = bounds.outWidth
        var height = bounds.outHeight
        while (width > MAX_DIMENSION || height > MAX_DIMENSION) {
            if (width <= 0 || height <= 0) break
            sample *= 2
            width /= 2
            height /= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.asImageBitmap()
    }
}
