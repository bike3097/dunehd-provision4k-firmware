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
 * 直接以单一守护线程顺序追加到 `dir/dune-remote.log`，单文件 2 MB 滚动，保留 3 份历史。
 *
 * - 主线程只入队，不做磁盘 IO；队列满时丢弃新日志，绝不阻塞业务线程。
 * - flush() 会等待队列写完，用于进程退出/导出日志/崩溃记录。
 */
class LocalLogWriter(
    private val dir: File,
    private val maxBytes: Long = MAX_BYTES,
    private val maxBackups: Int = MAX_BACKUPS
) {
    init {
        require(maxBytes > 0) { "maxBytes must be positive" }
        require(maxBackups >= 0) { "maxBackups must not be negative" }
        // 目录创建延迟到写线程 appendBatch 中，避免主线程启动时执行磁盘 IO
    }

    val logFile: File = File(dir, LOG_NAME)

    private val queue = LinkedBlockingQueue<LogRecord>(QUEUE_CAPACITY)
    private val pending = AtomicInteger(0)
    private val running = AtomicBoolean(true)
    private val worker = Thread(::runLoop, "DuneLogWriter").apply {
        isDaemon = true
        start()
    }

    private var output: BufferedWriter? = null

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
        closeQuietly()
    }

    fun allFiles(): List<File> {
        val files = ArrayList<File>()
        for (index in maxBackups downTo 1) {
            val backup = File(dir, "$LOG_NAME.$index")
            if (backup.exists()) files.add(backup)
        }
        if (logFile.exists()) files.add(logFile)
        return files
    }

    fun sizeBytes(): Long = allFiles().sumOf { it.length() }

    fun readText(): String = allFiles().joinToString(separator = "\n") { file ->
        if (file.exists()) file.readText(StandardCharsets.UTF_8) else ""
    }

    private fun runLoop() {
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
        if (maxBackups > 0) {
            File(dir, "$LOG_NAME.$maxBackups").delete()
            for (index in maxBackups - 1 downTo 1) {
                val source = File(dir, "$LOG_NAME.$index")
                if (source.exists()) source.renameTo(File(dir, "$LOG_NAME.${index + 1}"))
            }
            if (logFile.exists()) logFile.renameTo(File(dir, "$LOG_NAME.1"))
        } else {
            logFile.delete()
        }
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
        const val MAX_BYTES = 2L * 1024 * 1024
        const val MAX_BACKUPS = 3
        private const val QUEUE_CAPACITY = 2048
        private const val BUFFER_SIZE = 8192
        private val TIME_FORMAT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss.SSS")
    }
}
