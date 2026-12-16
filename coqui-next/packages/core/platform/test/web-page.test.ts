import { describe, expect, it } from 'vitest';
import {
  checkWebPageUrl,
  createNativeWebPageFetcher,
  isBlockedAddress,
  WEB_PAGE_LIMITS,
  WebPageFetchError,
  type NativeWebPagePlugin,
} from '../src/index';
import { pluginError } from './fakes';
import vectors from './fixtures/blocked-addresses.json';

describe('blocked addresses', () => {
  it.each(vectors.blocked)('blocks "%s"', (address) => {
    expect(isBlockedAddress(address)).toBe(true);
  });

  it.each(vectors.allowed)('allows %s', (address) => {
    expect(isBlockedAddress(address)).toBe(false);
  });
});

const reasonOf = (url: string): string | null => {
  try {
    checkWebPageUrl(url);
    return null;
  } catch (error) {
    return error instanceof WebPageFetchError ? error.reason : 'other';
  }
};

describe('checkWebPageUrl', () => {
  it.each([
    'ftp://example.com/',
    'file:///etc/passwd',
    'javascript:alert(1)',
    'http://',
    'example.com',
    'https://user:pass@example.com/',
    'https://user@example.com/',
  ])('%s is a bad URL', (url) => {
    expect(reasonOf(url)).toBe('badUrl');
  });

  it.each([
    'http://localhost/',
    'http://LOCALHOST:8080/',
    'http://localhost./',
    'http://app.localhost/',
    'http://127.0.0.1/',
    'http://127.1/',
    'http://2130706433/',
    'http://0x7f.0.0.1/',
    'http://169.254.169.254/latest',
    'http://[::1]/',
    'http://[::ffff:10.0.0.1]/',
  ])('%s is a blocked address', (url) => {
    expect(reasonOf(url)).toBe('blockedAddress');
  });

  it.each(['http://example.com', 'https://8.8.8.8/x', 'https://[2606:4700:4700::1111]/'])(
    '%s is allowed',
    (url) => {
      expect(reasonOf(url)).toBeNull();
    },
  );
});

describe('native web page fetcher', () => {
  const bytes = [0, 1, 127, 128, 255];
  function fake(result: () => Promise<unknown>): {
    plugin: NativeWebPagePlugin;
    calls: unknown[];
  } {
    const calls: unknown[] = [];
    return {
      calls,
      plugin: {
        fetch: (options) => {
          calls.push(options);
          return result() as ReturnType<NativeWebPagePlugin['fetch']>;
        },
      },
    };
  }
  const page = {
    url: 'https://example.com/final',
    status: 200,
    contentType: ' text/html ',
    bodyBase64: Buffer.from(bytes).toString('base64'),
  };

  it('sends the limits and decodes the body', async () => {
    const { plugin, calls } = fake(() => Promise.resolve(page));
    const fetched = await createNativeWebPageFetcher(plugin).fetch('HTTPS://Example.com');
    expect(fetched).toEqual({
      url: 'https://example.com/final',
      contentType: 'text/html',
      bytes: new Uint8Array(bytes),
    });
    expect(calls).toEqual([{ url: 'https://example.com/', ...WEB_PAGE_LIMITS }]);
    expect(WEB_PAGE_LIMITS).toEqual({
      maxBytes: 20_971_520,
      timeoutMs: 20_000,
      maxRedirects: 5,
      userAgent: 'Coqui/1.0',
    });
  });

  it('an absent content type is null', async () => {
    const { plugin } = fake(() => Promise.resolve({ ...page, contentType: undefined }));
    const fetched = await createNativeWebPageFetcher(plugin).fetch('https://example.com');
    expect(fetched.contentType).toBeNull();
  });

  it('limits can only be lowered', async () => {
    const { plugin, calls } = fake(() => Promise.resolve(page));
    await createNativeWebPageFetcher(plugin, {
      maxBytes: 1e12,
      timeoutMs: 1e9,
      maxRedirects: 99,
    }).fetch('https://example.com');
    await createNativeWebPageFetcher(plugin, {
      maxBytes: 100,
      timeoutMs: 5,
      maxRedirects: 0,
    }).fetch('https://example.com');
    expect(calls[0]).toMatchObject({ maxBytes: 20_971_520, timeoutMs: 20_000, maxRedirects: 5 });
    expect(calls[1]).toMatchObject({ maxBytes: 100, timeoutMs: 5, maxRedirects: 0 });
    for (const bad of [{ maxBytes: -1 }, { timeoutMs: 0 }, { maxRedirects: Number.NaN }]) {
      expect(() => createNativeWebPageFetcher(plugin, bad)).toThrow(TypeError);
    }
  });

  it('refuses before calling native, and a body over the cap', async () => {
    const { plugin, calls } = fake(() => Promise.resolve(page));
    const fetcher = createNativeWebPageFetcher(plugin, { maxBytes: 4 });
    await expect(fetcher.fetch('http://10.0.0.1/')).rejects.toMatchObject({
      reason: 'blockedAddress',
    });
    expect(calls).toEqual([]);
    await expect(fetcher.fetch('https://example.com')).rejects.toMatchObject({
      reason: 'tooLarge',
    });
  });

  it.each([
    ['BAD_URL', 'badUrl'],
    ['BLOCKED_ADDRESS', 'blockedAddress'],
    ['TOO_MANY_REDIRECTS', 'tooManyRedirects'],
    ['TOO_LARGE', 'tooLarge'],
    ['TIMEOUT', 'timeout'],
    ['NETWORK', 'network'],
    ['SOMETHING', 'network'],
  ])('maps %s to %s', async (code, reason) => {
    const { plugin } = fake(() => Promise.reject(pluginError(code)));
    await expect(
      createNativeWebPageFetcher(plugin).fetch('https://example.com'),
    ).rejects.toMatchObject({ name: 'WebPageFetchError', reason, status: null });
  });

  it('keeps the HTTP status', async () => {
    const { plugin } = fake(() =>
      Promise.reject(pluginError('HTTP_STATUS', 'HTTP 404', { status: 404 })),
    );
    await expect(
      createNativeWebPageFetcher(plugin).fetch('https://example.com'),
    ).rejects.toMatchObject({ reason: 'httpStatus', status: 404 });
  });
});
