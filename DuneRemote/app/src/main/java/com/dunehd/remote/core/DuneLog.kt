package com.dunehd.remote.core

import org.apache.logging.log4j.LogManager
import org.apache.logging.log4j.Logger

/**
 * 全局日志门面：统一走 Log4j 2（Android 兼容），由 log4j2.xml 输出到控制台/Logcat。
 * 约定：tag 用模块名，日志中不记录密码、密文、完整文本输入等敏感内容。
 */
object DuneLog {
    private const val LOGGER_NAME = "com.dunehd.remote"
    private val logger: Logger = LogManager.getLogger(LOGGER_NAME)

    fun d(tag: String, message: String) {
        logger.debug("[{}] {}", tag, message)
    }

    fun i(tag: String, message: String) {
        logger.info("[{}] {}", tag, message)
    }

    fun w(tag: String, message: String, error: Throwable? = null) {
        if (error == null) {
            logger.warn("[{}] {}", tag, message)
        } else {
            logger.warn("[{}] {}", tag, message, error)
        }
    }

    fun e(tag: String, message: String, error: Throwable? = null) {
        if (error == null) {
            logger.error("[{}] {}", tag, message)
        } else {
            logger.error("[{}] {}", tag, message, error)
        }
    }
}
