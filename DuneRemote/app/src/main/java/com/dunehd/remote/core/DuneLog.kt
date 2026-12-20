package com.dunehd.remote.core

import java.io.File
import org.apache.logging.log4j.LogManager
import org.apache.logging.log4j.Logger

/**
 * 全局日志门面：
 * - 控制台输出仍走 Log4j 2（Android 上进入 Logcat，JVM 测试可见）；
 * - 本地落盘走 [LocalLogWriter]，不依赖 Log4j FileAppender 在 Android 上的反射/插件可用性；
 * - 日志中不记录密码、密文、token、完整文本输入等敏感内容。
 */
object DuneLog {
    private const val LOGGER_NAME = "com.dunehd.remote"

    // Log4j 初始化异常不能影响业务与本地落盘
    private val logger: Logger? = try {
        LogManager.getLogger(LOGGER_NAME)
    } catch (_: Throwable) {
        null
    }

    @Volatile
    private var writer: LocalLogWriter? = null

    @Volatile
    private var logDirectory: File? = null

    /** 初始化本地日志目录；必须在首次业务日志前调用。 */
    @Synchronized
    fun init(dir: File) {
        val previous = writer
        previous?.stop()
        val created = LocalLogWriter(dir)
        writer = created
        logDirectory = dir
        created.write(
            "INFO",
            "AppLog",
            "Local log file ready: ${created.logFile.absolutePath}"
        )
        logger?.info("[{}] {}", "AppLog", "Local log file ready: ${created.logFile.absolutePath}")
    }

    fun d(tag: String, message: String) {
        logger?.debug("[{}] {}", tag, message)
        writer?.write("DEBUG", tag, message)
    }

    fun i(tag: String, message: String) {
        logger?.info("[{}] {}", tag, message)
        writer?.write("INFO", tag, message)
    }

    fun w(tag: String, message: String, error: Throwable? = null) {
        if (error == null) {
            logger?.warn("[{}] {}", tag, message)
        } else {
            logger?.warn("[{}] {}", tag, message, error)
        }
        writer?.write("WARN", tag, message, error)
    }

    fun e(tag: String, message: String, error: Throwable? = null) {
        if (error == null) {
            logger?.error("[{}] {}", tag, message)
        } else {
            logger?.error("[{}] {}", tag, message, error)
        }
        writer?.write("ERROR", tag, message, error)
    }

    /** 等待队列内日志写盘完成；崩溃处理或导出前调用。 */
    fun flush(timeoutMs: Long = 1500): Boolean = writer?.flush(timeoutMs) ?: true

    fun logDirectory(): File? = logDirectory

    fun currentLogFile(): File? = writer?.logFile

    /** 分享/导出只使用当前会话日志（非 old 日志）。 */
    fun exportLogFile(): File? = writer?.currentFileForExport()

    fun allLogFiles(): List<File> = writer?.allFiles() ?: emptyList()
}
