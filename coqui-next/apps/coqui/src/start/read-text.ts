import type { ReadText } from '@coqui/content';

/**
 * Reads the app's own files by repository path. Rejects a status outside 2xx, and the HTML page a
 * server may send in place of a missing file.
 */
export function fetchingReadText(
  base: string,
  fetcher: (url: string) => Promise<Response> = (url) => fetch(url),
): ReadText {
  return async (path) => {
    const response = await fetcher(new URL(path, base).href);
    if (!response.ok) {
      throw new Error(`${path}: ${String(response.status)}`);
    }
    const text = await response.text();
    const type = response.headers.get('content-type') ?? '';
    const page = /^\s*<(?:!doctype\s+html|html)[\s>]/iu.test(text);
    if (type.startsWith('text/html') || page) throw new Error(`${path}: not found (a page came back)`);
    return text;
  };
}

/**
 * Reads a file's text exactly as it is stored: unlike `Response.text()`, a leading byte-order mark
 * is kept, and so are the line endings. For files that are handed on as they are.
 */
export function fetchingReadExactText(
  base: string,
  fetcher: (url: string) => Promise<Response> = (url) => fetch(url),
): ReadText {
  return async (path) => {
    const response = await fetcher(new URL(path, base).href);
    if (!response.ok) {
      throw new Error(`${path}: ${String(response.status)}`);
    }
    const text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(
      await response.arrayBuffer(),
    );
    const type = response.headers.get('content-type') ?? '';
    const page = /^\s*<(?:!doctype\s+html|html)[\s>]/iu.test(text);
    if (type.startsWith('text/html') || page) throw new Error(`${path}: not found (a page came back)`);
    return text;
  };
}

const AUDIO_INDEX = /^historia\/audio\/(?:[^/]+\/)?(?:ready|marcas)\.json$/u;

/**
 * Wraps a reader so that an audio index the build does not hold (`historia/audio/…/ready.json` or
 * `marcas.json` missing from `held`) is refused at once, with no request. Every other path goes
 * through unchanged.
 */
export function holdingReadText(read: ReadText, held: readonly string[]): ReadText {
  const known = new Set(held);
  return (path) =>
    AUDIO_INDEX.test(path) && !known.has(path)
      ? Promise.reject(new Error(`${path}: not in this build`))
      : read(path);
}
