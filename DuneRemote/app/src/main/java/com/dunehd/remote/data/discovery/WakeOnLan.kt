package com.dunehd.remote.data.discovery

import com.dunehd.remote.core.DuneLog
import com.dunehd.remote.domain.repository.DeviceWaker
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

object WakeOnLanPacket {
    private const val MAC_BYTES = 6
    private const val REPEAT_COUNT = 16
    private const val HEX_RADIX = 16

    fun parseMac(macAddress: String): ByteArray? {
        val hex = macAddress.trim()
            .replace(":", "")
            .replace("-", "")
            .replace(".", "")
            .replace(" ", "")
        if (hex.length != MAC_BYTES * 2) return null
        val validChars = hex.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' }
        if (!validChars) return null
        return ByteArray(MAC_BYTES) { index ->
            hex.substring(index * 2, index * 2 + 2).toInt(HEX_RADIX).toByte()
        }
    }

    /** 魔术包：6 字节 0xFF + MAC 重复 16 次，共 102 字节。 */
    fun build(macAddress: String): ByteArray? {
        val mac = parseMac(macAddress) ?: return null
        val packet = ByteArray(MAC_BYTES + REPEAT_COUNT * MAC_BYTES)
        for (index in 0 until MAC_BYTES) packet[index] = 0xFF.toByte()
        for (round in 0 until REPEAT_COUNT) {
            System.arraycopy(mac, 0, packet, MAC_BYTES + round * MAC_BYTES, MAC_BYTES)
        }
        return packet
    }
}

class WakeOnLanSender : DeviceWaker {
    override suspend fun wake(macAddress: String): Boolean = withContext(Dispatchers.IO) {
        val packet = WakeOnLanPacket.build(macAddress)
        if (packet == null) {
            DuneLog.w("WOL", "Invalid MAC address format")
            return@withContext false
        }
        val address = InetAddress.getByName(BROADCAST_ADDRESS)
        DatagramSocket().use { socket ->
            socket.broadcast = true
            socket.send(DatagramPacket(packet, packet.size, address, WOL_PORT))
        }
        DuneLog.i("WOL", "Magic packet broadcast to $BROADCAST_ADDRESS:$WOL_PORT")
        true
    }

    private companion object {
        const val BROADCAST_ADDRESS = "255.255.255.255"
        const val WOL_PORT = 9
    }
}
