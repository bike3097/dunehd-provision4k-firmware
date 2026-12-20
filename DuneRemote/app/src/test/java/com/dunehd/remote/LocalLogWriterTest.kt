package com.dunehd.remote

import com.dunehd.remote.core.LocalLogWriter
import java.io.File
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class LocalLogWriterTest {

    private lateinit var dir: File

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("dune-log-test").toFile()
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    @Test
    fun `writes formatted lines and stack trace to local file`() {
        val writer = LocalLogWriter(dir)
        writer.write("INFO", "Test", "hello 世界")
        writer.write("ERROR", "Test", "boom", IllegalStateException("bad"))
        assertTrue(writer.flush(2000))
        val text = writer.readText()
        assertTrue(Regex("INFO\\s+\\[[^]]+] Test - hello 世界").containsMatchIn(text))
        assertTrue(text.contains("IllegalStateException: bad"))
        assertTrue(writer.logFile.exists())
        writer.stop()
    }

    @Test
    fun `rotates log files and keeps configured backups`() {
        val writer = LocalLogWriter(dir, maxBytes = 180, maxBackups = 2)
        repeat(20) { index ->
            writer.write("DEBUG", "Rotate", "line-$index 012345678901234567890123456789")
        }
        assertTrue(writer.flush(2000))
        writer.stop()
        val files = dir.listFiles().orEmpty().map { it.name }.toSet()
        assertTrue(files.contains("dune-remote.log"))
        assertTrue(files.contains("dune-remote.log.1"))
        assertTrue(files.contains("dune-remote.log.2"))
        assertFalse(files.contains("dune-remote.log.3"))
        assertTrue(writer.logFile.length() <= 180)
        assertEquals(3, writer.allFiles().size)
        assertTrue(writer.sizeBytes() > 0)
    }

    @Test
    fun `concurrent writes are all flushed with accurate pending accounting`() {
        val writer = LocalLogWriter(dir, maxBytes = 8L * 1024 * 1024, maxBackups = 1)
        val threads = 8
        val perThread = 150
        val start = CountDownLatch(1)
        val done = CountDownLatch(threads)
        val failures = AtomicInteger(0)
        val pool = Executors.newFixedThreadPool(threads)
        try {
            repeat(threads) { t ->
                pool.execute {
                    try {
                        start.await()
                        repeat(perThread) { i ->
                            writer.write("INFO", "Concurrent", "t$t-line$i")
                        }
                    } catch (_: Throwable) {
                        failures.incrementAndGet()
                    } finally {
                        done.countDown()
                    }
                }
            }
            start.countDown()
            assertTrue("workers did not finish", done.await(10, TimeUnit.SECONDS))
            assertEquals(0, failures.get())
            assertTrue("flush timed out: pending logs were not drained", writer.flush(5000))
            val lines = writer.readText().lineSequence().filter { it.isNotBlank() }.toList()
            assertEquals(threads * perThread, lines.size)
            val payloads = lines.map { it.substringAfter("Concurrent - ") }.toSet()
            val expected = buildSet {
                for (t in 0 until threads) {
                    for (i in 0 until perThread) add("t$t-line$i")
                }
            }
            assertEquals(expected, payloads)
        } finally {
            pool.shutdownNow()
            writer.stop()
        }
    }
}
