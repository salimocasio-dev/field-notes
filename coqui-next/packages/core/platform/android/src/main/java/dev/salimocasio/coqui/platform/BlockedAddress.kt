package dev.salimocasio.coqui.platform

import java.net.InetAddress

// The same table as src/blocked-address.ts (and BlockedAddress.swift). Change all three
// together, with the vectors in test/fixtures/blocked-addresses.json.
internal object BlockedAddress {
    private class Range(address: String, val bits: Int) {
        // A literal: getByName does no lookup.
        val bytes: ByteArray = InetAddress.getByName(address).address
    }

    private val ipv4 = listOf(
        Range("0.0.0.0", 8),
        Range("10.0.0.0", 8),
        Range("100.64.0.0", 10),
        Range("127.0.0.0", 8),
        Range("169.254.0.0", 16),
        Range("172.16.0.0", 12),
        Range("192.0.0.0", 24),
        Range("192.0.2.0", 24),
        Range("192.88.99.0", 24),
        Range("192.168.0.0", 16),
        Range("198.18.0.0", 15),
        Range("198.51.100.0", 24),
        Range("203.0.113.0", 24),
        Range("224.0.0.0", 4),
        Range("240.0.0.0", 4),
    )

    private val ipv6 = listOf(
        Range("::", 128),
        Range("::1", 128),
        Range("100::", 64),
        Range("2001::", 32),
        Range("2001:db8::", 32),
        Range("fc00::", 7),
        Range("fe80::", 10),
        Range("fec0::", 10),
        Range("ff00::", 8),
        Range("64:ff9b:1::", 48),
    )

    fun isBlocked(address: InetAddress): Boolean = isBlocked(address.address)

    private fun isBlocked(bytes: ByteArray): Boolean {
        if (bytes.size == 4) return ipv4.any { inRange(bytes, it.bytes, it.bits) }
        if (bytes.size != 16) return true
        if (ipv6.any { inRange(bytes, it.bytes, it.bits) }) return true
        val start = embeddedIpv4Start(bytes) ?: return false
        return isBlocked(bytes.copyOfRange(start, start + 4))
    }

    // Where an IPv4 address sits inside an IPv6 one, which the IPv4 table then judges.
    private fun embeddedIpv4Start(b: ByteArray): Int? {
        fun zero(from: Int, to: Int) = (from until to).all { b[it] == 0.toByte() }
        fun at(index: Int, value: Int) = b[index] == value.toByte()
        return when {
            zero(0, 10) && at(10, 0xff) && at(11, 0xff) -> 12 // ::ffff:0:0/96 mapped
            zero(0, 12) -> 12 // ::/96 compatible
            at(0, 0) && at(1, 0x64) && at(2, 0xff) && at(3, 0x9b) && zero(4, 12) -> 12 // NAT64
            at(0, 0x20) && at(1, 0x02) -> 2 // 2002::/16 6to4
            else -> null
        }
    }

    private fun inRange(address: ByteArray, range: ByteArray, bits: Int): Boolean {
        // Java reads a mapped literal as IPv4; such a range is never in the tables.
        if (address.size != range.size) return false
        for (index in 0 until (bits + 7) / 8) {
            val left = bits - index * 8
            val mask = if (left >= 8) 0xff else (0xff shl (8 - left)) and 0xff
            if ((address[index].toInt() and mask) != (range[index].toInt() and mask)) return false
        }
        return true
    }
}
