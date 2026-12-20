package com.dunehd.remote

import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.LibraryItem
import com.dunehd.remote.data.model.LibraryItemType
import com.dunehd.remote.data.model.LibraryPage
import com.dunehd.remote.data.model.ThemeMode
import com.dunehd.remote.data.remote.KodiImageUrl
import com.dunehd.remote.data.remote.KodiJsonRpcClient
import com.dunehd.remote.data.remote.KodiLibraryParser
import com.dunehd.remote.ui.theme.isNightHour
import com.dunehd.remote.ui.theme.resolveDarkTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppAuditRegressionTest {

    @Test
    fun `auto theme switches between day film and night cinema by local hour`() {
        assertFalse(isNightHour(6))
        assertFalse(isNightHour(12))
        assertFalse(isNightHour(17))
        assertTrue(isNightHour(18))
        assertTrue(isNightHour(23))
        assertTrue(isNightHour(0))
        assertTrue(isNightHour(5))

        assertFalse(resolveDarkTheme(ThemeMode.AUTO, 9))
        assertTrue(resolveDarkTheme(ThemeMode.AUTO, 21))
        assertFalse(resolveDarkTheme(ThemeMode.LIGHT, 21))
        assertTrue(resolveDarkTheme(ThemeMode.DARK, 9))
    }

    @Test
    fun `theme mode storage values round trip safely`() {
        assertEquals(ThemeMode.AUTO, ThemeMode.fromStorage(null))
        assertEquals(ThemeMode.AUTO, ThemeMode.fromStorage("unknown"))
        assertEquals(ThemeMode.LIGHT, ThemeMode.fromStorage("light"))
        assertEquals(ThemeMode.DARK, ThemeMode.fromStorage("dark"))
    }

    @Test
    fun `artwork auth is attached only to the configured kodi endpoint`() {
        val config = DeviceConfig(host = "192.168.1.13", port = 8080, username = "kodi", password = "secret")
        assertTrue(KodiImageUrl.shouldAttachAuth(config, "http://192.168.1.13:8080/image/abc.jpg"))
        assertFalse(KodiImageUrl.shouldAttachAuth(config, "https://192.168.1.13:8080/image/abc.jpg"))
        assertFalse(KodiImageUrl.shouldAttachAuth(config, "http://192.168.1.13:9090/image/abc.jpg"))
        assertFalse(KodiImageUrl.shouldAttachAuth(config, "https://image.tmdb.org/t/p/w500/poster.jpg"))
    }

    @Test
    fun `combined search pagination does not skip items when movie and show counts differ`() {
        val movies = (0 until 50).map {
            LibraryItem(type = LibraryItemType.MOVIE, id = it, title = "m$it")
        }
        val shows = (0 until 10).map {
            LibraryItem(type = LibraryItemType.TV_SHOW, id = 100 + it, title = "s$it")
        }
        val page1 = KodiLibraryParser.mergeSearchPages(
            LibraryPage(items = movies, total = 50),
            LibraryPage(items = shows, total = 10),
            start = 0,
            limit = 30
        )
        val page2 = KodiLibraryParser.mergeSearchPages(
            LibraryPage(items = movies, total = 50),
            LibraryPage(items = shows, total = 10),
            start = 30,
            limit = 30
        )

        assertEquals(30, page1.items.size)
        assertEquals("m0", page1.items.first().title)
        assertEquals(30, page2.items.size)
        assertEquals(listOf("m30", "m49", "s0", "s9"), listOf(
            page2.items.first().title,
            page2.items[19].title,
            page2.items[20].title,
            page2.items.last().title
        ))
        assertFalse(page2.hasMore)
    }

    @Test
    fun `player open uses extended read timeout for slow remote iso probing`() {
        assertEquals(60_000, KodiJsonRpcClient.PLAYER_OPEN_READ_TIMEOUT_MS)
        assertEquals(5_000, KodiJsonRpcClient.READ_TIMEOUT_MS)
        assertTrue(KodiJsonRpcClient.PLAYER_OPEN_READ_TIMEOUT_MS > KodiJsonRpcClient.READ_TIMEOUT_MS * 10)
    }
}
