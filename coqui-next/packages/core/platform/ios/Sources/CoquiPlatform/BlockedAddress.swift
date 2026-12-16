import Foundation

// The same table as src/blocked-address.ts (and BlockedAddress.kt). Change all three
// together, with the vectors in test/fixtures/blocked-addresses.json.
enum BlockedAddress {
    private typealias Range = (bytes: [UInt8], bits: Int)

    private static let ipv4: [Range] = [
        range("0.0.0.0", 8),
        range("10.0.0.0", 8),
        range("100.64.0.0", 10),
        range("127.0.0.0", 8),
        range("169.254.0.0", 16),
        range("172.16.0.0", 12),
        range("192.0.0.0", 24),
        range("192.0.2.0", 24),
        range("192.88.99.0", 24),
        range("192.168.0.0", 16),
        range("198.18.0.0", 15),
        range("198.51.100.0", 24),
        range("203.0.113.0", 24),
        range("224.0.0.0", 4),
        range("240.0.0.0", 4)
    ]

    private static let ipv6: [Range] = [
        range("::", 128),
        range("::1", 128),
        range("100::", 64),
        range("2001::", 32),
        range("2001:db8::", 32),
        range("fc00::", 7),
        range("fe80::", 10),
        range("fec0::", 10),
        range("ff00::", 8),
        range("64:ff9b:1::", 48)
    ]

    /// Whether a page must not be fetched from this address (4 or 16 bytes). Anything
    /// else is blocked.
    static func isBlocked(_ address: [UInt8]) -> Bool {
        if address.count == 4 { return ipv4.contains { inRange(address, $0) } }
        if address.count != 16 { return true }
        if ipv6.contains(where: { inRange(address, $0) }) { return true }
        guard let start = embeddedIpv4Start(address) else { return false }
        return isBlocked(Array(address[start..<start + 4]))
    }

    /// The bytes of an address literal, or nil. A zone (`%en0`) is ignored.
    static func parse(_ text: String) -> [UInt8]? {
        let literal = String(text.prefix { $0 != "%" })
        var v4 = in_addr()
        if inet_pton(AF_INET, literal, &v4) == 1 {
            return withUnsafeBytes(of: &v4) { Array($0) }
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, literal, &v6) == 1 {
            return withUnsafeBytes(of: &v6) { Array($0) }
        }
        return nil
    }

    // Where an IPv4 address sits inside an IPv6 one, which the IPv4 table then judges.
    private static func embeddedIpv4Start(_ b: [UInt8]) -> Int? {
        let zero = { (from: Int, to: Int) in b[from..<to].allSatisfy { $0 == 0 } }
        if zero(0, 10) && b[10] == 0xff && b[11] == 0xff { return 12 }  // ::ffff:0:0/96 mapped
        if zero(0, 12) { return 12 }  // ::/96 compatible
        if b[0] == 0 && b[1] == 0x64 && b[2] == 0xff && b[3] == 0x9b && zero(4, 12) { return 12 }  // NAT64
        if b[0] == 0x20 && b[1] == 0x02 { return 2 }  // 2002::/16 6to4
        return nil
    }

    private static func range(_ text: String, _ bits: Int) -> Range {
        (parse(text)!, bits)
    }

    private static func inRange(_ address: [UInt8], _ range: Range) -> Bool {
        for index in 0..<(range.bits + 7) / 8 {
            let left = range.bits - index * 8
            let mask: UInt8 = left >= 8 ? 0xff : 0xff << (8 - left)
            if address[index] & mask != range.bytes[index] & mask { return false }
        }
        return true
    }
}
