// Where a call may connect: only our own call server, never the voice provider. The token URL is
// the one fixed address (build setting); the ticket's socket address must be on the same host.

const SOCKET_PATH = '/v1/call/ws';
const TOKEN_PATH_SUFFIX = '/v1/call-token';

const bare = (hostname: string): string => hostname.toLowerCase().replace(/\.+$/, '');

/** The host in one form: lower case, no trailing dot, with the port when it is not the default. */
export function normalizedHost(url: URL): string {
  const host = bare(url.hostname);
  return url.port === '' ? host : `${host}:${url.port}`;
}

/** Whether `hostname` is the voice provider's: `elevenlabs.io` or `.com`, or any subdomain. */
export function isProviderHost(hostname: string): boolean {
  const name = bare(hostname.replace(/:\d+$/, ''));
  return ['elevenlabs.io', 'elevenlabs.com'].some(
    (provider) => name === provider || name.endsWith(`.${provider}`),
  );
}

/** The call-token address, or a TypeError: https, our own server, `.../v1/call-token`. */
export function checkedTokenUrl(tokenUrl: string): URL {
  let url: URL;
  try {
    url = new URL(tokenUrl);
  } catch {
    throw new TypeError('tokenUrl must be an https address.');
  }
  if (
    url.protocol !== 'https:' ||
    url.username !== '' ||
    url.password !== '' ||
    url.search !== '' ||
    url.hash !== '' ||
    !url.pathname.endsWith(TOKEN_PATH_SUFFIX)
  ) {
    throw new TypeError('tokenUrl must be an https address ending in /v1/call-token.');
  }
  if (isProviderHost(url.hostname)) {
    throw new TypeError('tokenUrl must be our call server, not the voice provider.');
  }
  return url;
}

/**
 * `signedUrl` when it is a `wss:` address on the token URL's own host, at `/v1/call/ws`, with a
 * ticket, and not the voice provider's; otherwise null.
 */
export function checkSignedUrl(signedUrl: unknown, tokenUrl: string): string | null {
  if (typeof signedUrl !== 'string') return null;
  let url: URL;
  let token: URL;
  try {
    url = new URL(signedUrl);
    token = new URL(tokenUrl);
  } catch {
    return null;
  }
  if (
    url.protocol !== 'wss:' ||
    url.username !== '' ||
    url.password !== '' ||
    normalizedHost(url) !== normalizedHost(token) ||
    url.pathname !== SOCKET_PATH ||
    (url.searchParams.get('ticket') ?? '') === '' ||
    isProviderHost(url.hostname)
  ) {
    return null;
  }
  return signedUrl;
}
