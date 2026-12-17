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
