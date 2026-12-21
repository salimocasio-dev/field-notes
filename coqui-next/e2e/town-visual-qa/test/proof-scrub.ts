// Failure text that reaches a report must not carry a path from the machine that produced it.
const LOCAL = /(?:file:\/\/)?\/(?:Users|home|private|var|tmp|opt|Volumes|root|workspace|Applications|Library)\/[^\s'"`)\]]+/g;

export function scrubPaths(text: string, extra: readonly string[] = []): string {
  let out = text;
  for (const path of extra) if (path.length > 3) out = out.split(path).join('<local>');
  return out.replace(LOCAL, '<local path>');
}

/** JSON text of a report with every string scrubbed of local paths. */
export function scrubJson(value: unknown, extra: readonly string[] = []): string {
  return JSON.stringify(value, (_key, inner: unknown) => (typeof inner === 'string' ? scrubPaths(inner, extra) : inner), 2);
}
