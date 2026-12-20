package com.dunehd.remote.concurrency

import com.dunehd.remote.data.remote.RequestIdGenerator
import org.jetbrains.kotlinx.lincheck.LinChecker
import org.jetbrains.kotlinx.lincheck.annotations.Operation
import org.jetbrains.kotlinx.lincheck.strategy.managed.modelchecking.ModelCheckingOptions
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Lincheck 并发验证：多个并发请求同时获取 JSON-RPC 请求 ID 时，
 * 生成结果必须等价于某个串行执行顺序（不重号、不丢号）。
 */
class RequestIdGeneratorTest {
    private val generator = RequestIdGenerator()

    @Operation
    fun next(): Int = generator.next()

    @Test
    fun `concurrent next ids are linearizable`() {
        LinChecker.check(
            RequestIdGeneratorTest::class.java,
            ModelCheckingOptions()
                .iterations(10)
                .threads(2)
                .actorsPerThread(3)
        )
    }

    @Test
    fun `concurrent next ids remain unique and contiguous under stress`() {
        val threads = 8
        val perThread = 500
        val generator = RequestIdGenerator(start = 1)
        val start = CountDownLatch(1)
        val done = CountDownLatch(threads)
        val ids = Array(threads) { IntArray(perThread) }
        val pool = Executors.newFixedThreadPool(threads)
        try {
            repeat(threads) { t ->
                pool.execute {
                    try {
                        start.await()
                        repeat(perThread) { i -> ids[t][i] = generator.next() }
                    } finally {
                        done.countDown()
                    }
                }
            }
            start.countDown()
            assertTrue(done.await(10, TimeUnit.SECONDS))
        } finally {
            pool.shutdownNow()
        }
        val all = ids.flatMap { it.toList() }
        assertEquals(threads * perThread, all.toSet().size)
        assertEquals((1..threads * perThread).toList(), all.sorted())
    }
}
