package com.dunehd.remote.core

/** 日志单行摘要：异常类名 + 消息首行，避免重复打印完整堆栈。 */
internal fun Throwable.singleLineSummary(): String {
    val firstLine = message?.lineSequence()?.firstOrNull()?.takeIf(String::isNotBlank)
    return if (firstLine == null) javaClass.simpleName else "${javaClass.simpleName}: $firstLine"
}
