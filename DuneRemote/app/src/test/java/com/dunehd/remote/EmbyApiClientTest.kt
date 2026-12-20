package com.dunehd.remote

import com.dunehd.remote.data.model.EmbyConfig
import com.dunehd.remote.data.model.EmbyItemsRequest
import com.dunehd.remote.data.remote.EmbyApiClient
import com.dunehd.remote.data.remote.EmbyException
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class EmbyApiClientTest {

    @Test
    fun `authenticates and uses emby rest endpoints with token headers`() = runBlocking {
        val requests = CopyOnWriteArrayList<String>()
        val queries = CopyOnWriteArrayList<String>()
        val tokensByPath = ConcurrentHashMap<String, String>()
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/") { exchange ->
            val path = exchange.requestURI.path
            val query = exchange.requestURI.rawQuery.orEmpty()
            val body = exchange.requestBody.bufferedReader(Charsets.UTF_8).use { it.readText() }
            requests += "${exchange.requestMethod} $path"
            queries += query
            tokensByPath[path] = exchange.requestHeaders.getFirst("X-Emby-Token").orEmpty()
            handle(exchange, path, body)
        }
        server.start()
        try {
            val port = server.address.port
            val client = EmbyApiClient()
            val base = EmbyConfig(
                serverUrl = "http://127.0.0.1:$port/",
                username = "alice",
                password = "secret",
                deviceId = "dev-1"
            )
            val auth = client.authenticate(base)
            val config = auth.config
            assertEquals("tok", config.accessToken)
            assertEquals("u1", config.userId)
            assertEquals("Test Emby", config.serverName)
            assertEquals("4.8.0", config.serverVersion)
            assertEquals("alice", auth.session.userName)
            assertEquals("http://127.0.0.1:$port", config.serverUrl)

            val views = client.fetchViews(config)
            assertEquals(1, views.size)
            assertEquals("lib1", views[0].id)

            val page = client.fetchItems(
                config,
                EmbyItemsRequest(parentId = "lib1", includeItemTypes = "Movie", recursive = true, limit = 30)
            )
            assertEquals(1, page.items.size)
            assertEquals("movie1", page.items[0].id)
            assertTrue(queries.any {
                it.contains("ParentId=lib1") && it.contains("IncludeItemTypes=Movie") && it.contains("EnableTotalRecordCount=true")
            })

            val detail = client.fetchItemDetail(config, "movie1")
            assertEquals("测试电影", detail.item.title)
            assertEquals("/media/movies/movie1.mkv", detail.displayPath)

            client.setFavorite(config, "movie1", true)
            client.setFavorite(config, "movie1", false)
            assertEquals(2, requests.count { it == "POST /Users/u1/FavoriteItems/movie1" || it == "DELETE /Users/u1/FavoriteItems/movie1" })

            client.refreshLibrary(config)
            assertTrue(requests.contains("POST /Library/Refresh"))
            val scan = client.fetchScanState(config)
            assertTrue(scan.isRunning)
            assertEquals(50, scan.progress)

            val direct = client.resolveStreamUrl(config, "movie1")
            assertEquals("http://origin.example/movie1.mkv", direct)
            val local = client.resolveStreamUrl(config, "movie2")
            assertTrue(local.startsWith("http://127.0.0.1:$port/Videos/movie2/stream?"))
            assertTrue(local.contains("static=true"))
            assertTrue(local.contains("MediaSourceId=src2"))
            assertTrue(local.contains("DeviceId=dev-1"))
            assertTrue(local.contains("api_key=tok"))

            assertEquals("tok", tokensByPath["/Users/u1/Views"])
            assertEquals("tok", tokensByPath["/Users/u1/Items"])
            assertEquals("tok", tokensByPath["/Users/u1/Items/movie1"])
            assertEquals("tok", tokensByPath["/Library/Refresh"])
            assertEquals("tok", tokensByPath["/ScheduledTasks"])
            assertEquals("tok", tokensByPath["/Items/movie1/PlaybackInfo"])
            assertFalse(tokensByPath["/Users/AuthenticateByName"].orEmpty().isNotBlank())

            try {
                client.fetchItemDetail(config, "forbidden")
                fail("Expected EmbyException for 401")
            } catch (e: EmbyException) {
                assertEquals(R.string.error_emby_unauthorized, e.messageRes)
            }
            try {
                client.authenticate(base.copy(username = "bad"))
                fail("Expected EmbyException for bad login")
            } catch (e: EmbyException) {
                assertEquals(R.string.error_emby_unauthorized, e.messageRes)
            }
        } finally {
            server.stop(0)
        }
    }

    private fun handle(exchange: HttpExchange, path: String, body: String) {
        when (path) {
            "/System/Info/Public" -> respond(
                exchange,
                200,
                """{"ServerName":"Test Emby","Version":"4.8.0"}"""
            )
            "/Users/AuthenticateByName" -> handleAuth(exchange, body)
            "/Users/u1/Views" -> respond(
                exchange,
                200,
                """{"Items":[{"Id":"lib1","Name":"电影","CollectionType":"movies"}]}"""
            )
            "/Users/u1/Items" -> respond(
                exchange,
                200,
                """{"TotalRecordCount":1,"Items":[{"Id":"movie1","Type":"Movie","Name":"测试电影","ProductionYear":2026}]}"""
            )
            "/Users/u1/Items/movie1" -> respond(
                exchange,
                200,
                """{"Id":"movie1","Type":"Movie","Name":"测试电影","MediaSources":[{"Id":"s1","Path":"/media/movies/movie1.mkv"}]}"""
            )
            "/Users/u1/Items/forbidden" -> respond(exchange, 401, "{}")
            "/Users/u1/FavoriteItems/movie1" -> respond(exchange, 204, "")
            "/Library/Refresh" -> respond(exchange, 204, "")
            "/ScheduledTasks" -> respond(
                exchange,
                200,
                """[{"Key":"RefreshLibrary","Name":"Scan Media Library","State":"Running","CurrentProgressPercentage":50.0}]"""
            )
            "/Items/movie1/PlaybackInfo" -> respond(
                exchange,
                200,
                """{"PlaySessionId":"ps1","MediaSources":[""" +
                    """{"Id":"src1","Path":"http://origin.example/movie1.mkv","SupportsDirectPlay":true}]}"""
            )
            "/Items/movie2/PlaybackInfo" -> respond(
                exchange,
                200,
                """{"PlaySessionId":"ps2","MediaSources":[""" +
                    """{"Id":"src2","Path":"/media/movies/movie2.mkv","Container":"mkv","SupportsDirectPlay":true}]}"""
            )
            else -> respond(exchange, 404, "{}")
        }
    }

    private fun handleAuth(exchange: HttpExchange, body: String) {
        val parsed = JSONObject(body)
        val authorization = exchange.requestHeaders.getFirst("X-Emby-Authorization").orEmpty()
        val clientHeaderOk = authorization.startsWith("Emby ") && authorization.contains("Client=\"DuneRemote\"") &&
            authorization.contains("DeviceId=\"dev-1\"")
        if (parsed.optString("username") == "alice" && parsed.optString("pw") == "secret" && clientHeaderOk) {
            respond(
                exchange,
                200,
                """{"AccessToken":"tok","ServerId":"srv1","User":{"Id":"u1","Name":"alice"}}"""
            )
        } else {
            respond(exchange, 401, "{}")
        }
    }

    private fun respond(exchange: HttpExchange, code: Int, body: String) {
        exchange.responseHeaders.add("Content-Type", "application/json; charset=utf-8")
        val bytes = body.toByteArray(Charsets.UTF_8)
        if (bytes.isEmpty()) {
            exchange.sendResponseHeaders(code, -1)
        } else {
            exchange.sendResponseHeaders(code, bytes.size.toLong())
            exchange.responseBody.use { it.write(bytes) }
        }
        exchange.close()
    }
}
