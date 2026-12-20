package com.dunehd.remote.quality

import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.LocalLogWriter
import java.io.File
import java.nio.file.Files
import java.time.LocalDateTime
import com.dunehd.remote.data.model.ConnectionStatus
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.RemoteAction
import com.dunehd.remote.ui.FakeDeviceDiscovery
import com.dunehd.remote.ui.FakeDeviceWaker
import com.dunehd.remote.ui.FakeRemoteRepository
import com.dunehd.remote.ui.FakeSettingsStore
import com.dunehd.remote.ui.remote.RemoteViewModel
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.BeforeClass
import org.junit.Test
import reactor.blockhound.BlockHound
import reactor.blockhound.BlockingOperationError

/**
 * BlockHound 阻塞检测：把名为 blockhound-test 的线程标记为非阻塞线程，
 * 验证 ViewModel 主线程路径不执行阻塞调用，同时确认 BlockHound 本身生效。
 */
@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class BlockHoundTest {

    private lateinit var dispatcher: SpinDispatcher

    companion object {
        @BeforeClass
        @JvmStatic
        fun installBlockHound() {
            // 先预热 Log4j/JDK 时间类加载，避免首次初始化被 BlockHound 误判为业务线程阻塞
            LocalDateTime.now()
            DuneLog.i("Test", "Prewarm logger before BlockHound install")
            BlockHound.builder()
                .nonBlockingThreadPredicate { predicate ->
                    predicate.or { thread -> thread.name == "blockhound-test" }
                }
                .install()
        }
    }

    @Before
    fun setUp() {
        dispatcher = SpinDispatcher("blockhound-test")
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
        dispatcher.close()
    }

    /**
     * 单线程无锁调度器：避免 JDK 17 下 BlockHound 对 ThreadPoolExecutor 内部锁的误伤，
     * 同时让协程真实运行在被标记为非阻塞的线程上。
     */
    private class SpinDispatcher(private val threadName: String) : CoroutineDispatcher() {
        private val queue = ConcurrentLinkedQueue<Runnable>()

        @Volatile
        private var closed = false

        private val worker: Thread by lazy {
            Thread({
                var idle = 0
                while (!closed) {
                    val task = queue.poll()
                    if (task != null) {
                        task.run()
                        idle = 0
                    } else {
                        idle++
                    }
                }
            }, threadName).apply {
                isDaemon = true
                start()
            }
        }

        override fun dispatch(context: CoroutineContext, block: Runnable) {
            if (!closed) {
                queue.offer(block)
                worker
            }
        }

        fun close() {
            closed = true
            queue.clear()
        }
    }

    @Test
    fun `blocking call on non blocking thread is detected`() {
        var detected: Throwable? = null
        val thread = Thread({
            try {
                Thread.sleep(10)
            } catch (e: Throwable) {
                detected = e
            }
        }, "blockhound-test")
        thread.start()
        thread.join(2_000)

        assertTrue(
            "Expected BlockingOperationError, got $detected",
            detected is BlockingOperationError
        )
    }

    @Test
    fun `view model flow does not block main thread`() {
        val repo = FakeRemoteRepository(actionDelaysMs = mapOf(RemoteAction.BACK to 50))
        val store = FakeSettingsStore(DeviceConfig(host = "192.168.1.13"))
        val viewModel = RemoteViewModel(repo, store, FakeDeviceDiscovery(), FakeDeviceWaker())

        runBlocking(dispatcher) { viewModel.onAppForeground() }
        val deadline = System.currentTimeMillis() + 2_000
        while (viewModel.uiState.value.connectionStatus != ConnectionStatus.CONNECTED &&
            System.currentTimeMillis() < deadline
        ) {
            Thread.sleep(20)
        }

        assertEquals(
            "status=${viewModel.uiState.value.connectionStatus} host=${viewModel.uiState.value.config.host} load=${store.loadCount}",
            ConnectionStatus.CONNECTED,
            viewModel.uiState.value.connectionStatus
        )

        runBlocking(dispatcher) { viewModel.setMonitorPageVisible(true) }
        viewModel.sendAction(RemoteAction.BACK)
        viewModel.sendAction(RemoteAction.SELECT)
        Thread.sleep(300)

        assertEquals(listOf(RemoteAction.BACK, RemoteAction.SELECT), repo.actions)
        runBlocking(dispatcher) { viewModel.onAppBackground() }
    }

    @Test
    fun `local log writer startup and enqueue do not block main thread`() {
        val dir: File = Files.createTempDirectory("blockhound-log").toFile()
        val writer = LocalLogWriter(dir)
        try {
            runBlocking(dispatcher) {
                repeat(20) { index ->
                    writer.write("INFO", "BlockHound", "non-blocking-line-$index")
                }
            }
            assertTrue("log flush timed out", writer.flush(2000))
            assertTrue(writer.readText().contains("non-blocking-line-19"))
        } finally {
            writer.stop()
            dir.deleteRecursively()
        }
    }
}
