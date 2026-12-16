// The SSRF address policy. The native fetchers enforce the same table:
// android/.../BlockedAddress.kt and ios/Sources/CoquiPlatform/BlockedAddress.swift.
// Change all three together, with the vectors in test/fixtures/blocked-addresses.json.

type Range = readonly [address: string, bits: number];

const BLOCKED_IPV4: readonly Range[] = [
  ['0.0.0.0', 8],
  ['10.0.0.0', 8],
  ['100.64.0.0', 10],
  ['127.0.0.0', 8],
  ['169.254.0.0', 16],
  ['172.16.0.0', 12],
  ['192.0.0.0', 24],
  ['192.0.2.0', 24],
  ['192.88.99.0', 24],
  ['192.168.0.0', 16],
  ['198.18.0.0', 15],
  ['198.51.100.0', 24],
  ['203.0.113.0', 24],
  ['224.0.0.0', 4],
  ['240.0.0.0', 4],
];

const BLOCKED_IPV6: readonly Range[] = [
  ['::', 128],
  ['::1', 128],
  ['100::', 64],
  ['2001::', 32],
  ['2001:db8::', 32],
  ['fc00::', 7],
  ['fe80::', 10],
  ['fec0::', 10],
  ['ff00::', 8],
  ['64:ff9b:1::', 48],
];

// Ranges that carry an IPv4 address, judged by the IPv4 table: [range, bits, first byte].
const EMBEDDED_IPV4: readonly (readonly [string, number, number])[] = [
  ['::ffff:0:0', 96, 12], // mapped
  ['::', 96, 12], // compatible
  ['64:ff9b::', 96, 12], // NAT64: iOS IPv6-only carriers use it
  ['2002::', 16, 2], // 6to4
];

function parseIpv4(text: string): number[] | null {
  const parts = text.split('.');
  if (parts.length !== 4) return null;
  // A leading zero is octal to some resolvers, so it is not accepted.
  if (!parts.every((part) => /^(0|[1-9]\d{0,2})$/.test(part))) return null;
  const bytes = parts.map(Number);
  return bytes.every((byte) => byte <= 255) ? bytes : null;
}

function parseGroups(text: string): number[] | null {
  if (text === '') return [];
  const bytes: number[] = [];
  const parts = text.split(':');
  for (const [index, part] of parts.entries()) {
    if (index === parts.length - 1 && part.includes('.')) {
      const tail = parseIpv4(part);
      if (tail === null) return null;
      bytes.push(...tail);
    } else {
      if (!/^[0-9a-fA-F]{1,4}$/.test(part)) return null;
      const group = Number.parseInt(part, 16);
      bytes.push(group >> 8, group & 0xff);
    }
  }
  return bytes;
}

function parseIpv6(text: string): number[] | null {
  const halves = (text.split('%')[0] ?? '').split('::');
  if (halves.length > 2) return null;
  const head = parseGroups(halves[0] ?? '');
  if (head === null) return null;
  if (halves.length === 1) return head.length === 16 ? head : null;
  const tail = parseGroups(halves[1] ?? '');
  if (tail === null || head.length + tail.length > 14) return null;
  const zeros = new Array<number>(16 - head.length - tail.length).fill(0);
  return [...head, ...zeros, ...tail];
}

function inRange(bytes: readonly number[], range: readonly number[], bits: number): boolean {
  for (let bit = 0; bit < bits; bit += 8) {
    const mask = bits - bit >= 8 ? 0xff : (0xff << (8 - (bits - bit))) & 0xff;
    const index = bit / 8;
    if (((bytes[index] ?? 0) & mask) !== ((range[index] ?? 0) & mask)) return false;
  }
  return true;
}

function ipv4Blocked(bytes: readonly number[]): boolean {
  return BLOCKED_IPV4.some(([address, bits]) => inRange(bytes, parseIpv4(address) ?? [], bits));
}

/** Whether a page must not be fetched from `ip`. Anything that is not an address is blocked. */
export function isBlockedAddress(ip: string): boolean {
  if (!ip.includes(':')) {
    const v4 = parseIpv4(ip);
    return v4 === null || ipv4Blocked(v4);
  }
  const v6 = parseIpv6(ip);
  if (v6 === null) return true;
  const listed = BLOCKED_IPV6.some(([address, bits]) =>
    inRange(v6, parseIpv6(address) ?? [], bits),
  );
  if (listed) return true;
  for (const [range, bits, start] of EMBEDDED_IPV4) {
    if (inRange(v6, parseIpv6(range) ?? [], bits)) return ipv4Blocked(v6.slice(start, start + 4));
  }
  return false;
}
