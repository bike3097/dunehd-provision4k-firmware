package com.dunehd.remote.core

import java.io.BufferedWriter
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStreamWriter
import java.io.PrintWriter
import java.io.StringWriter
import java.nio.charset.StandardCharsets
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * 本地日志落盘器：不依赖 Log4j2 的 FileAppender 在 Android 上的可用性，
 * 直接以单一守护线程顺序追加到 `dir/dune-remote.log`。
 *
 * 日志策略类似 Kodi：
 * - 每次进程启动（[DuneLog.init] 创建本 writer）时，写线程先把上一次的 `dune-remote.log`
 *   归档为 `dune-remote.old.log`，再重新生成空的 `dune-remote.log`；
 * - 本次运行日志超过 2 MB 时同样把当前日志滚动为 `dune-remote.old.log`（只保留一份 old）；
 * - 启动时清理旧版本遗留的 `dune-remote.log.1`~`.N` 编号备份；
 * - 主线程只入队，不做磁盘 IO；队列满时丢弃新日志，绝不阻塞业务线程；
 * - flush() 会等待队列写完，用于进程退出/导出日志/崩溃记录。
 */
class LocalLogWriter(
    private val dir: File,
    private val maxBytes: Long = MAX_BYTES,
    private val rotateOnStart: Boolean = true
) {
    init {
        require(maxBytes > 0) { "maxBytes must be positive" }
        // 目录创建/旧日志归档均延迟到写线程，避免主线程启动时执行磁盘 IO
    }

    val logFile: File = File(dir, LOG_NAME)
    val oldLogFile: File = File(dir, OLD_LOG_NAME)

    private val queue = LinkedBlockingQueue<LogRecord>(QUEUE_CAPACITY)
    private val pending = AtomicInteger(0)
    private val running = AtomicBoolean(true)
    private var output: BufferedWriter? = null
    private val worker = Thread(::runLoop, "DuneLogWriter").apply {
        isDaemon = true
        start()
    }

    /** 入队一条日志；不阻塞调用线程，时间格式化/堆栈展开/落盘全部在写线程完成。 */
    fun write(level: String, tag: String, message: String, throwable: Throwable? = null) {
        if (!running.get()) return
        val record = LogRecord(System.currentTimeMillis(), level, tag, message, throwable)
        // 必须先计数再入队：否则写线程可能在 increment 之前完成写出并扣减计数，
        // 导致 pending 瞬时为负、flush()/stop() 提前返回而丢日志。
        pending.incrementAndGet()
        if (!running.get() || !queue.offer(record)) {
            pending.decrementAndGet()
        }
    }

    /** 阻塞等待当前队列写盘完成；超时返回 false。 */
    fun flush(timeoutMs: Long = 1500): Boolean {
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        while (pending.get() > 0) {
            if (System.nanoTime() >= deadline) return false
            try {
                Thread.sleep(5)
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
                return false
            }
        }
        return true
    }

    fun stop() {
        if (!running.compareAndSet(true, false)) return
        flush(1000)
        worker.interrupt()
        try {
            worker.join(STOP_JOIN_TIMEOUT_MS)
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        closeQuietly()
    }

    /** 读取顺序：上一次会话 old 在前，当前会话 log 在后（由旧到新）。 */
    fun allFiles(): List<File> {
        val files = ArrayList<File>(2)
        if (oldLogFile.exists()) files.add(oldLogFile)
        if (logFile.exists()) files.add(logFile)
        return files
    }

    /**
     * 分享/导出只返回当前会话日志，避免分享面板把排在前面的 old 日志当主文件。
     * 上一次会话仍保留在本地 `.old.log` 中供排查，不随分享发送。
     */
    fun currentFileForExport(): File? = logFile.takeIf { it.exists() && it.length() > 0 }

    fun sizeBytes(): Long = allFiles().sumOf { it.length() }

    fun readText(): String = allFiles().joinToString(separator = "\n") { file ->
        if (file.exists()) file.readText(StandardCharsets.UTF_8) else ""
    }

    private fun runLoop() {
        if (rotateOnStart) {
            try {
                prepareSession()
            } catch (_: Exception) {
                // 归档失败不能影响本次继续写日志；后续 appendBatch 会再次尝试创建目录
            }
        }
        while (running.get()) {
            val first = try {
                queue.poll(500, TimeUnit.MILLISECONDS)
            } catch (e: InterruptedException) {
                null
            }
            if (first == null) continue
            val batch = ArrayList<LogRecord>()
            batch.add(first)
            queue.drainTo(batch)
            try {
                appendBatch(batch)
            } catch (_: IOException) {
                closeQuietly()
            } finally {
                pending.addAndGet(-batch.size)
            }
        }
        // 停机前尽量写完剩余日志
        val remaining = ArrayList<LogRecord>()
        queue.drainTo(remaining)
        if (remaining.isNotEmpty()) {
            try {
                appendBatch(remaining)
            } catch (_: IOException) {
                closeQuietly()
            }
        }
    }

    /** 写线程启动时执行：建目录、清理旧版 `.1`~`.N` 备份、把上一次日志归档为 `.old.log`。 */
    private fun prepareSession() {
        if (!dir.exists()) dir.mkdirs()
        dir.listFiles()?.forEach { file ->
            if (isLegacyNumberedBackup(file)) file.delete()
        }
        rotateToOld()
    }

    private fun isLegacyNumberedBackup(file: File): Boolean {
        val name = file.name
        if (!name.startsWith("$LOG_NAME.")) return false
        return name.removePrefix("$LOG_NAME.").toIntOrNull() != null
    }

    /** 把当前 `dune-remote.log` 滚动为 `dune-remote.old.log`（覆盖上一份 old），随后新日志重新开始。 */
    private fun rotateToOld() {
        if (oldLogFile.exists()) oldLogFile.delete()
        if (!logFile.exists()) return
        if (!logFile.renameTo(oldLogFile)) {
            // 极端文件系统不支持 rename 时尽力复制保留现场，再清空当前日志
            try {
                logFile.copyTo(oldLogFile, overwrite = true)
            } catch (_: IOException) {
                // 保留当前日志，下一次写入继续追加，至少不丢当前会话日志
                return
            }
            logFile.delete()
        }
    }

    private fun appendBatch(records: List<LogRecord>) {
        if (!dir.exists()) dir.mkdirs()
        for (record in records) {
            val line = format(record)
            val bytes = line.toByteArray(StandardCharsets.UTF_8).size + 1
            if (logFile.length() > 0 && logFile.length() + bytes > maxBytes) {
                rotate()
            }
            val writer = ensureWriter()
            writer.write(line)
            writer.newLine()
            // 每行立即刷盘：保证进程被杀/崩溃后日志仍在，同时让 File.length() 准确参与滚动判断
            writer.flush()
        }
    }

    private fun ensureWriter(): BufferedWriter {
        val existing = output
        if (existing != null) return existing
        val created = BufferedWriter(
            OutputStreamWriter(FileOutputStream(logFile, true), StandardCharsets.UTF_8),
            BUFFER_SIZE
        )
        output = created
        return created
    }

    private fun rotate() {
        closeQuietly()
        rotateToOld()
    }

    private fun closeQuietly() {
        try {
            output?.close()
        } catch (_: IOException) {
            // 忽略关闭失败，下次写入会重新打开
        }
        output = null
    }

    private fun format(record: LogRecord): String {
        val time = LocalDateTime.ofInstant(
            Instant.ofEpochMilli(record.epochMs),
            ZoneId.systemDefault()
        ).format(TIME_FORMAT)
        val head = "$time ${record.level.padEnd(5)} [${record.threadName}] ${record.tag} - ${record.message}"
        val throwable = record.throwable ?: return head
        val buffer = StringWriter()
        throwable.printStackTrace(PrintWriter(buffer))
        return head + "\n" + buffer.toString().trimEnd()
    }

    private class LogRecord(
        val epochMs: Long,
        val level: String,
        val tag: String,
        val message: String,
        val throwable: Throwable?
    ) {
        val threadName: String = Thread.currentThread().name
    }

    companion object {
        const val LOG_NAME = "dune-remote.log"
        const val OLD_LOG_NAME = "dune-remote.old.log"
        const val MAX_BYTES = 2L * 1024 * 1024
        private const val QUEUE_CAPACITY = 2048
        private const val BUFFER_SIZE = 8192
        private const val STOP_JOIN_TIMEOUT_MS = 1500L
        private val TIME_FORMAT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss.SSS")
    }
}
