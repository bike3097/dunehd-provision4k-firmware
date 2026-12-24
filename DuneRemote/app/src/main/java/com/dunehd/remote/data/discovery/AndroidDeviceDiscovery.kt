package com.dunehd.remote.data.discovery

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.core.security.NetworkSecurityPolicy
import com.dunehd.remote.data.model.DeviceConfig
import com.dunehd.remote.data.model.DiscoveredDevice
import com.dunehd.remote.data.model.DiscoveryMethod
import com.dunehd.remote.domain.repository.DeviceDiscovery
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.SocketTimeoutException
import java.net.URL
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * 局域网 Kodi/CoreELEC 设备发现：SSDP（UPnP MediaServer）+ mDNS（`_xbmc-jsonrpc._tcp`）。
 * 两个通道互相兜底，任意通道失败只丢弃该通道结果，不阻塞另一个通道。
 */
class AndroidDeviceDiscovery(context: Context) : DeviceDiscovery {

    private val appContext = context.applicationContext

    override suspend fun discover(timeoutMs: Long): List<DiscoveredDevice> = withContext(Dispatchers.IO) {
        DuneLog.i("Discovery", "Start discovery, timeoutMs=$timeoutMs")
        val multicastLock = acquireMulticastLock()
        try {
            val ssdp = runCatching { discoverSsdp(timeoutMs) }
                .onFailure { DuneLog.w("Discovery", "SSDP channel failed", it) }
                .getOrDefault(emptyList())
            val mdns = runCatching { discoverMdns(timeoutMs) }
                .onFailure { DuneLog.w("Discovery", "mDNS channel failed", it) }
                .getOrDefault(emptyList())
            val merged = DiscoveryParsers.dedupe(ssdp + mdns)
            DuneLog.i("Discovery", "Finished: ssdp=${ssdp.size}, mdns=${mdns.size}, total=${merged.size}")
            merged
        } finally {
            runCatching { multicastLock?.release() }
                .exceptionOrNull()
                ?.let { error -> DuneLog.w("Discovery", "Multicast lock release failed", error) }
        }
    }

    private fun acquireMulticastLock(): WifiManager.MulticastLock? = runCatching {
        val wifi = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return null
        wifi.createMulticastLock("dune_remote_discovery").apply {
            setReferenceCounted(false)
            acquire()
        }
    }.getOrNull()

    private fun discoverSsdp(timeoutMs: Long): List<DiscoveredDevice> {
        val locations = LinkedHashSet<String>()
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        DatagramSocket().use { socket ->
            socket.soTimeout = SOCKET_TIMEOUT_MS
            val request = buildSearchRequest().toByteArray(Charsets.UTF_8)
            val target = InetAddress.getByName(SSDP_MULTICAST_ADDRESS)
            socket.send(DatagramPacket(request, request.size, target, SSDP_PORT))
            val buffer = ByteArray(SSDP_BUFFER_SIZE)
            while (System.nanoTime() < deadline) {
                val packet = DatagramPacket(buffer, buffer.size)
                try {
                    socket.receive(packet)
                } catch (_: SocketTimeoutException) {
                    continue
                }
                val response = String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
                DiscoveryParsers.parseSsdpLocation(response)?.let(locations::add)
            }
        }
        return locations.take(MAX_LOCATIONS).mapNotNull { location ->
            runCatching { fetchKodiDescription(location) }
                .onFailure { DuneLog.d("Discovery", "Ignored SSDP location: ${it.javaClass.simpleName}") }
                .getOrNull()
        }
    }

    private fun fetchKodiDescription(location: String): DiscoveredDevice? {
        val parsed = DiscoveryParsers.parseHttpHostPort(location) ?: return null
        val scheme = location.substringBefore("://", "").lowercase()
        if (scheme != "http" && scheme != "https") return null
        val host = parsed.first
        if (NetworkSecurityPolicy.violation(scheme, host) != null) return null
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(location).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = DESCRIPTION_TIMEOUT_MS
                readTimeout = DESCRIPTION_TIMEOUT_MS
                useCaches = false
            }
            if (connection.responseCode !in HTTP_OK_RANGE) {
                null
            } else {
                val xml = connection.inputStream.bufferedReader(Charsets.UTF_8)
                    .use { readLimited(it, MAX_DESCRIPTION_CHARS) }
                if (!DiscoveryParsers.isKodiDescription(xml)) {
                    null
                } else {
                    val name = DiscoveryParsers.parseFriendlyName(xml) ?: "Kodi"
                    val https = location.startsWith("https", ignoreCase = true)
                    DiscoveredDevice(name, host, DeviceConfig.DEFAULT_PORT, https, DiscoveryMethod.SSDP)
                }
            }
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    @Suppress("DEPRECATION")
    private fun discoverMdns(timeoutMs: Long): List<DiscoveredDevice> {
        val nsdManager = appContext.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return emptyList()
        val found = LinkedBlockingQueue<DiscoveredDevice>()
        val started = mutableListOf<NsdManager.DiscoveryListener>()
        MDNS_SERVICE_TYPES.forEach { type ->
            val listener = createDiscoveryListener(nsdManager, found, type)
            val ok = runCatching {
                nsdManager.discoverServices(type, NsdManager.PROTOCOL_DNS_SD, listener)
            }.onFailure { DuneLog.w("Discovery", "mDNS start failed: $type", it) }.isSuccess
            if (ok) started += listener
        }
        if (started.isEmpty()) return emptyList()
        return try {
            val results = mutableListOf<DiscoveredDevice>()
            val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
            while (true) {
                val remaining = deadline - System.nanoTime()
                val device = if (remaining > 0) found.poll(remaining, TimeUnit.NANOSECONDS) else null
                if (device == null) break
                results += device
            }
            DiscoveryParsers.dedupe(results)
        } finally {
            started.forEach { listener ->
                runCatching { nsdManager.stopServiceDiscovery(listener) }
                    .exceptionOrNull()
                    ?.let { error -> DuneLog.w("Discovery", "mDNS stop failed", error) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun createDiscoveryListener(
        nsdManager: NsdManager,
        found: LinkedBlockingQueue<DiscoveredDevice>,
        serviceType: String
    ): NsdManager.DiscoveryListener = object : NsdManager.DiscoveryListener {
        override fun onDiscoveryStarted(regType: String) = Unit

        override fun onServiceFound(service: NsdServiceInfo) {
            runCatching {
                nsdManager.resolveService(service, resolveListener(found, serviceType))
            }.onFailure {
                DuneLog.w("Discovery", "mDNS resolve start failed: ${service.serviceName} ($serviceType)", it)
            }
        }

        override fun onServiceLost(service: NsdServiceInfo) {
            DuneLog.d("Discovery", "mDNS service lost: ${service.serviceName} ($serviceType)")
        }

        override fun onDiscoveryStopped(serviceType: String) = Unit

        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
            DuneLog.w("Discovery", "mDNS start failed: $serviceType, errorCode=$errorCode")
        }

        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
            DuneLog.w("Discovery", "mDNS stop failed: $serviceType, errorCode=$errorCode")
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveListener(
        found: LinkedBlockingQueue<DiscoveredDevice>,
        serviceType: String
    ): NsdManager.ResolveListener = object : NsdManager.ResolveListener {
        override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
            DuneLog.d("Discovery", "mDNS resolve failed: ${serviceInfo.serviceName}, errorCode=$errorCode")
        }

        override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
            val device = DiscoveryParsers.deviceFromMdns(
                serviceName = serviceInfo.serviceName,
                host = resolveHost(serviceInfo),
                servicePort = serviceInfo.port,
                serviceType = serviceType
            ) ?: return
            found.offer(device)
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveHost(serviceInfo: NsdServiceInfo): String {
        val address = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            serviceInfo.hostAddresses.firstOrNull()
        } else {
            serviceInfo.host
        }
        return address?.hostAddress?.substringBefore('%').orEmpty()
    }

    private fun buildSearchRequest(): String = buildString {
        append("M-SEARCH * HTTP/1.1\r\n")
        append("HOST: ").append(SSDP_MULTICAST_ADDRESS).append(':').append(SSDP_PORT).append("\r\n")
        append("MAN: \"ssdp:discover\"\r\n")
        append("MX: 1\r\n")
        append("ST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n")
    }

    private fun readLimited(reader: java.io.Reader, maxChars: Int): String {
        val builder = StringBuilder()
        val buffer = CharArray(1024)
        while (builder.length < maxChars) {
            val count = reader.read(buffer)
            if (count < 0) break
            val allowed = (maxChars - builder.length).coerceAtMost(count)
            builder.append(buffer, 0, allowed)
        }
        return builder.toString()
    }

    private companion object {
        const val SSDP_MULTICAST_ADDRESS = "239.255.255.250"
        const val SSDP_PORT = 1900
        const val SSDP_BUFFER_SIZE = 2048
        const val SOCKET_TIMEOUT_MS = 300
        const val DESCRIPTION_TIMEOUT_MS = 1200
        const val MAX_DESCRIPTION_CHARS = 32_768
        const val MAX_LOCATIONS = 6
        val HTTP_OK_RANGE = 200..299
        val MDNS_SERVICE_TYPES = listOf("_xbmc-jsonrpc-h._tcp.", "_xbmc-jsonrpc._tcp.")
    }
}
