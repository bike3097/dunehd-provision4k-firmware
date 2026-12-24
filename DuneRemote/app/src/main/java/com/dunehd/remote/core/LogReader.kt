package com.dunehd.remote.core

import java.io.File
import java.io.RandomAccessFile
import java.nio.charset.StandardCharsets

/** 应用内日志查看：按时间顺序读取 old + 当前日志末尾，限制内存占用。 */
object LogReader {
    const val DEFAULT_MAX_BYTES = 128 * 1024

    fun readTail(
        maxBytes: Int = DEFAULT_MAX_BYTES,
        files: List<File> = DuneLog.allLogFiles()
    ): String {
        if (maxBytes <= 0) return ""
        val recentFirst = ArrayList<ByteArray>()
        var remaining = maxBytes
        for (file in files.asReversed()) {
            if (remaining <= 0) break
            val chunk = readChunk(file, remaining)
            if (chunk != null) {
                recentFirst.add(chunk)
                remaining -= chunk.size
            }
        }
        if (recentFirst.isEmpty()) return ""
        val total = recentFirst.sumOf { it.size }
        val merged = ByteArray(total)
        var offset = 0
        for (chunk in recentFirst.asReversed()) {
            System.arraycopy(chunk, 0, merged, offset, chunk.size)
            offset += chunk.size
        }
        return String(merged, StandardCharsets.UTF_8).replace("\r\n", "\n")
    }

    private fun readChunk(file: File, maxBytes: Int): ByteArray? {
        if (!file.isFile || file.length() <= 0L) return null
        val length = file.length()
        val take = minOf(maxBytes, length.coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
        val bytes = ByteArray(take)
        return try {
            RandomAccessFile(file, "r").use { raf ->
                raf.seek(length - take)
                raf.readFully(bytes)
            }
            bytes
        } catch (_: Exception) {
            null
        }
    }
}
