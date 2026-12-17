/** Find the first free archive slot, or return null when those bytes are already archived. */
export function unreadableCopyKey(
  key: string,
  text: string,
  read: (key: string) => string | null,
  keys?: Iterable<string>,
): string | null {
  const base = `${key}_unreadable`;
  const prefix = `${base}_`;
  if (keys !== undefined) {
    for (const candidate of keys) {
      const suffix = candidate.startsWith(prefix) ? candidate.slice(prefix.length) : '';
      if ((candidate === base || /^(?:[2-9]|[1-9]\d+)$/.test(suffix)) && read(candidate) === text) {
        return null;
      }
    }
  }
  for (let n = 1; ; n += 1) {
    const candidate = n === 1 ? base : `${base}_${String(n)}`;
    const current = read(candidate);
    if (current === null) return candidate;
    if (current === text) return null;
  }
}
