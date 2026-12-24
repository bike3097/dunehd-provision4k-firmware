package com.dunehd.remote

import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.SecurityPreferences
import com.dunehd.remote.data.remote.KodiJsonRpcClient
import com.dunehd.remote.data.remote.KodiRpcException
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** P3 测试基建：用 MockWebServer 验证真实 HttpURLConnection 请求与网络安全策略。 */
class KodiJsonRpcClientMockWebServerTest {
    private lateinit var server: MockWebServer
    private val client = KodiJsonRpcClient()

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
        NetworkSecurityPolicy.update(SecurityPreferences())
    }

    @After
    fun tearDown() {
        NetworkSecurityPolicy.update(SecurityPreferences())
        server.shutdown()
    }

    private fun device() = DeviceConfig(
        id = "test",
        name = "Mock Kodi",
        host = server.hostName,
        port = server.port,
        useHttps = false
    )

    @Test
    fun getServerInfoParsesJsonRpcResponse() = runBlocking {
        server.enqueue(
            MockResponse().setResponseCode(200).setBody(
                """{"jsonrpc":"2.0","id":1,"result":{"name":"Kodi","version":{"major":21,"minor":3,"revision":"0"}}}"""
            )
        )
        val info = client.getServerInfo(device())
        assertEquals("Kodi", info.name)
        assertEquals("21.3", info.version)
        val request = server.takeRequest()
        assertEquals("/jsonrpc", request.path)
        assertTrue(request.body.readUtf8().contains("Application.GetProperties"))
    }

    @Test
    fun httpsOnlyPolicyRejectsCleartextBeforeOpeningSocket() = runBlocking {
        NetworkSecurityPolicy.update(SecurityPreferences(httpsOnly = true))
        val error = runCatching { client.getServerInfo(device()) }.exceptionOrNull()
        assertTrue(error is KodiRpcException)
        assertEquals(R.string.error_security_https_only, (error as KodiRpcException).messageRes)
        assertEquals(0, server.requestCount)
    }

    @Test
    fun hostAllowlistRejectsUnlistedHostAndAllowsListedHost() = runBlocking {
        NetworkSecurityPolicy.update(
            SecurityPreferences(allowedHosts = listOf("only.example.invalid"))
        )
        val blocked = runCatching { client.getServerInfo(device()) }.exceptionOrNull()
        assertTrue(blocked is KodiRpcException)
        assertEquals(R.string.error_security_host_blocked, (blocked as KodiRpcException).messageRes)
        assertEquals(0, server.requestCount)

        NetworkSecurityPolicy.update(
            SecurityPreferences(allowedHosts = listOf(NetworkSecurityPolicy.normalizeHost(server.hostName)))
        )
        server.enqueue(
            MockResponse().setResponseCode(200).setBody(
                """{"jsonrpc":"2.0","id":2,"result":{"name":"Allowed","version":{"major":21,"minor":3}}}"""
            )
        )
        val info = client.getServerInfo(device())
        assertEquals("Allowed", info.name)
        assertEquals(1, server.requestCount)
    }
}
