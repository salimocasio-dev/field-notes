/** True for hostnames that point at the local machine. */
export function isLoopbackHost(hostname: string): boolean {
  let h = hostname.toLowerCase();
  if (h.startsWith('[') && h.endsWith(']')) h = h.slice(1, -1);
  h = h.replace(/\.+$/, '');
  if (h === 'localhost' || h.endsWith('.localhost')) return true;
  if (h === '0.0.0.0' || isIpv4Loopback(h)) return true;
  if (h === '::1' || h === '::') return true;
  return isMappedLoopback(h);
}

function isIpv4Loopback(h: string): boolean {
  return /^127(?:\.\d{1,3}){3}$/.test(h);
}

function isMappedLoopback(h: string): boolean {
  const dotted = /^::ffff:(\d{1,3}(?:\.\d{1,3}){3})$/.exec(h);
  if (dotted?.[1] !== undefined) {
    return dotted[1] === '0.0.0.0' || isIpv4Loopback(dotted[1]);
  }
  const hex = /^::ffff:([0-9a-f]{1,4}):([0-9a-f]{1,4})$/.exec(h);
  if (hex?.[1] === undefined || hex[2] === undefined) return false;
  const g1 = parseInt(hex[1], 16);
  const g2 = parseInt(hex[2], 16);
  return g1 >> 8 === 127 || (g1 === 0 && g2 === 0);
}
