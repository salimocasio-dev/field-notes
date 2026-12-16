// coqui_contracts import_sources.dart and coqui_platform web_page/web_page_limits.dart.
// The native side enforces the SSRF policy on every hop; this pre-checks the address.
import { isBlockedAddress } from './blocked-address';
import { errorCode, errorData, errorMessage } from './native-error';
import { nativeWebPagePlugin, type NativeWebPagePlugin } from './plugins';

// import_sources.dart: FetchedWebPage
export interface FetchedWebPage {
  /** The address the body came from, after any redirects. */
  readonly url: string;
  readonly contentType: string | null;
  readonly bytes: Uint8Array;
}

// import_sources.dart: WebPageFetcher
export interface WebPageFetcher {
  fetch(url: string): Promise<FetchedWebPage>;
}

// web_page_limits.dart
export const WEB_PAGE_LIMITS = Object.freeze({
  maxBytes: 20 * 1024 * 1024,
  timeoutMs: 20_000,
  maxRedirects: 5,
  userAgent: 'Coqui/1.0',
});

export type WebPageLimitOverrides = Partial<
  Record<'maxBytes' | 'timeoutMs' | 'maxRedirects', number>
>;

export type WebPageFetchReason =
  | 'badUrl'
  | 'blockedAddress'
  | 'tooManyRedirects'
  | 'tooLarge'
  | 'timeout'
  | 'httpStatus'
  | 'network';

export class WebPageFetchError extends Error {
  override readonly name = 'WebPageFetchError';

  constructor(
    readonly reason: WebPageFetchReason,
    readonly status: number | null = null,
    detail: string | null = null,
  ) {
    super(detail === null ? reason : `${reason} (${detail})`);
  }
}

const NATIVE_REASONS: ReadonlyMap<string, WebPageFetchReason> = new Map([
  ['BAD_URL', 'badUrl'],
  ['BLOCKED_ADDRESS', 'blockedAddress'],
  ['TOO_MANY_REDIRECTS', 'tooManyRedirects'],
  ['TOO_LARGE', 'tooLarge'],
  ['TIMEOUT', 'timeout'],
  ['HTTP_STATUS', 'httpStatus'],
  ['NETWORK', 'network'],
]);

/** The parsed address, when it is an `http(s)` URL that may be fetched. */
export function checkWebPageUrl(url: string): URL {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    throw new WebPageFetchError('badUrl');
  }
  const web = parsed.protocol === 'http:' || parsed.protocol === 'https:';
  const host = parsed.hostname.replace(/\.+$/, '');
  if (!web || host === '' || parsed.username !== '' || parsed.password !== '') {
    throw new WebPageFetchError('badUrl');
  }
  // The parser has already put IPv4 into four decimal parts and bracketed IPv6.
  const literal = host.startsWith('[')
    ? host.slice(1, -1)
    : /^\d+\.\d+\.\d+\.\d+$/.test(host)
      ? host
      : null;
  if (
    host === 'localhost' ||
    host.endsWith('.localhost') ||
    (literal !== null && isBlockedAddress(literal))
  ) {
    throw new WebPageFetchError('blockedAddress');
  }
  return parsed;
}

function clamp(value: number | undefined, ceiling: number, floor: number, name: string): number {
  if (value === undefined) return ceiling;
  if (!(value >= floor)) throw new TypeError(`${name} must be at least ${String(floor)}`);
  return Math.floor(Math.min(value, ceiling));
}

function decodeBase64(text: string): Uint8Array {
  const binary = atob(text);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function toFetchError(error: unknown): WebPageFetchError {
  const reason = NATIVE_REASONS.get(errorCode(error) ?? '') ?? 'network';
  const status = errorData(error, 'status');
  return new WebPageFetchError(
    reason,
    typeof status === 'number' ? status : null,
    errorMessage(error),
  );
}

/** `limits` can only lower `WEB_PAGE_LIMITS`; native clamps again. */
export function createNativeWebPageFetcher(
  plugin: NativeWebPagePlugin = nativeWebPagePlugin,
  limits: WebPageLimitOverrides = {},
): WebPageFetcher {
  const request = {
    maxBytes: clamp(limits.maxBytes, WEB_PAGE_LIMITS.maxBytes, 0, 'maxBytes'),
    timeoutMs: clamp(limits.timeoutMs, WEB_PAGE_LIMITS.timeoutMs, 1, 'timeoutMs'),
    maxRedirects: clamp(limits.maxRedirects, WEB_PAGE_LIMITS.maxRedirects, 0, 'maxRedirects'),
    userAgent: WEB_PAGE_LIMITS.userAgent,
  };
  return {
    async fetch(url) {
      const checked = checkWebPageUrl(url);
      try {
        const page = await plugin.fetch({ url: checked.href, ...request });
        const bytes = decodeBase64(page.bodyBase64);
        if (bytes.length > request.maxBytes) throw new WebPageFetchError('tooLarge');
        const contentType = page.contentType?.trim() ?? '';
        return { url: page.url, contentType: contentType === '' ? null : contentType, bytes };
      } catch (error) {
        throw error instanceof WebPageFetchError ? error : toFetchError(error);
      }
    },
  };
}
