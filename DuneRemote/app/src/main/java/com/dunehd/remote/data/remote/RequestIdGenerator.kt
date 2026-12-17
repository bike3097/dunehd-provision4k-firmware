package com.dunehd.remote.data.remote

import java.util.concurrent.atomic.AtomicInteger

/** 线程安全的 JSON-RPC 请求 ID 生成器。 */
class RequestIdGenerator(start: Int = 1) {
    private val nextId = AtomicInteger(start)
    fun next(): Int = nextId.getAndIncrement()
}
