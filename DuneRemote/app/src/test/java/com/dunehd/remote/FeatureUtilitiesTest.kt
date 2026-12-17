package com.dunehd.remote

import com.dunehd.remote.data.discovery.DiscoveryParsers
import com.dunehd.remote.data.discovery.WakeOnLanPacket
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.DiscoveryMethod
import com.dunehd.remote.data.remote.KodiNotificationFilter
import com.dunehd.remote.data.settings.DeviceCodec
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FeatureUtilitiesTest {

    @Test
    fun `device codec round trips special characters`() {
        val devices = listOf(
            DeviceConfig(
                id = "a1",
                name = "客厅 | Kodi",
                host = "192.168.1.13",
                port = 8080,
                username = "user name",
                password = "enc:v1:abc+/==",
                useHttps = true,
                macAddress = "AA:BB:CC:DD:EE:FF"
            ),
            DeviceConfig(id = "b2", host = "10.0.0.2", port = 8081)
        )

        val encoded = DeviceCodec.encodeAll(devices)
        val decoded = DeviceCodec.decodeAll(encoded)

        assertEquals(devices, decoded)
        assertNull(DeviceCodec.decode("broken|record"))
        assertNull(DeviceCodec.decode("a|b|c|notaport|d|e|0|f"))
    }

    @Test
    fun `mdns kodi services map to http jsonrpc port`() {
        val http = DiscoveryParsers.deviceFromMdns(
            serviceName = "CoreELEC",
            host = "192.168.1.13",
            servicePort = 8080,
            serviceType = "_xbmc-jsonrpc-h._tcp."
        )
        assertEquals(DiscoveredDevice("CoreELEC", "192.168.1.13", 8080, method = DiscoveryMethod.MDNS), http)

        val custom = DiscoveryParsers.deviceFromMdns(
            serviceName = null,
            host = "192.168.1.14",
            servicePort = 18080,
            serviceType = "_xbmc-jsonrpc-h._tcp"
        )
        assertEquals(18080, custom?.port)
        assertEquals("192.168.1.14", custom?.name)

        val tcpWebSocket = DiscoveryParsers.deviceFromMdns(
            serviceName = "Kodi",
            host = "192.168.1.15",
            servicePort = 9090,
            serviceType = "_xbmc-jsonrpc._tcp."
        )
        assertEquals(8080, tcpWebSocket?.port)
        assertEquals(8080, DiscoveryParsers.deviceFromMdns("Kodi", "192.168.1.16", 0, "_xbmc-jsonrpc-h._tcp.")?.port)
        assertNull(DiscoveryParsers.deviceFromMdns("Kodi", " ", 8080, "_xbmc-jsonrpc-h._tcp."))
    }

    @Test
    fun `wake on lan builds valid magic packet and rejects bad mac`() {
        val packet = WakeOnLanPacket.build("AA:BB:CC:DD:EE:FF")
        assertNotNull(packet)
        packet ?: return
        assertEquals(102, packet.size)
        repeat(6) { index -> assertEquals(0xFF.toByte(), packet[index]) }
        val mac = byteArrayOf(0xAA.toByte(), 0xBB.toByte(), 0xCC.toByte(), 0xDD.toByte(), 0xEE.toByte(), 0xFF.toByte())
        repeat(16) { round -> assertArrayEquals(mac, packet.copyOfRange(6 + round * 6, 6 + round * 6 + 6)) }
        assertEquals(102, WakeOnLanPacket.build("aa-bb-cc-dd-ee-ff")?.size)
        assertNull(WakeOnLanPacket.build("AA:BB:CC:DD:EE"))
        assertNull(WakeOnLanPacket.build("GG:BB:CC:DD:EE:FF"))
    }

    @Test
    fun `discovery parsers extract kodi ssdp data`() {
        val response = "HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\n" +
            "Location: http://192.168.1.13:8080/description.xml\r\nST: upnp:rootdevice\r\n"
        assertEquals("http://192.168.1.13:8080/description.xml", DiscoveryParsers.parseSsdpLocation(response))
        val xml = "<root><device><friendlyName>Kodi (CoreELEC)</friendlyName><modelName>Kodi</modelName></device></root>"
        assertTrue(DiscoveryParsers.isKodiDescription(xml))
        assertEquals("Kodi (CoreELEC)", DiscoveryParsers.parseFriendlyName(xml))
        assertEquals("192.168.1.13" to 8080, DiscoveryParsers.parseHttpHostPort("http://192.168.1.13:8080/description.xml"))
        assertFalse(DiscoveryParsers.isKodiDescription("<root><device><friendlyName>Router</friendlyName></device></root>"))

        val devices = listOf(
            DiscoveredDevice("A", "192.168.1.13", 8080, method = DiscoveryMethod.SSDP),
            DiscoveredDevice("B", "192.168.1.13", 8080, method = DiscoveryMethod.MDNS),
            DiscoveredDevice("C", "192.168.1.14", 8080, method = DiscoveryMethod.MDNS)
        )
        assertEquals(listOf("A", "C"), DiscoveryParsers.dedupe(devices).map { it.name })
    }

    @Test
    fun `websocket notification filter keeps player playlist and volume events`() {
        assertTrue(KodiNotificationFilter.isRelevant("Player.OnPlay"))
        assertTrue(KodiNotificationFilter.isRelevant("Player.OnStop"))
        assertTrue(KodiNotificationFilter.isRelevant("Playlist.OnAdd"))
        assertTrue(KodiNotificationFilter.isRelevant("Application.OnVolumeChanged"))
        assertFalse(KodiNotificationFilter.isRelevant("JSONRPC.NotifyAll"))
        assertFalse(KodiNotificationFilter.isRelevant("System.OnQuit"))
    }
}
