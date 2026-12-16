/** True for hostnames that point at the local machine. */
export function isLoopbackHost(hostname: string): boolean {
  const h = hostname.toLowerCase();
  if (h === 'localhost' || h.endsWith('.localhost')) return true;
  if (h === '0.0.0.0') return true;
  if (/^127(?:\.\d{1,3}){3}$/.test(h)) return true;
  return h === '[::1]' || h === '::1';
}
