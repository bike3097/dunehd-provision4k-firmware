package com.dunehd.remote.concurrency

import com.dunehd.remote.data.remote.RequestIdGenerator
import org.jetbrains.kotlinx.lincheck.LinChecker
import org.jetbrains.kotlinx.lincheck.annotations.Operation
import org.jetbrains.kotlinx.lincheck.strategy.managed.modelchecking.ModelCheckingOptions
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
}
