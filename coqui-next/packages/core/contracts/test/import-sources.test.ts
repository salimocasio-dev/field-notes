// Port of the FetchedWebPage and WebPageFetcher shapes in import_sources.dart. They must stay
// identical to the copies in coqui-next/packages/core/platform/src/web-page.ts, so a fetcher
// built there is a WebPageFetcher here and the other way round.
import { describe, expect, expectTypeOf, test } from 'vitest';
import type { FetchedWebPage, WebPageFetcher } from '../src/index';

describe('web page fetcher contract', () => {
  test('FetchedWebPage is exactly url, contentType and bytes', () => {
    expectTypeOf<FetchedWebPage>().toEqualTypeOf<{
      readonly url: string;
      readonly contentType: string | null;
      readonly bytes: Uint8Array;
    }>();
  });

  test('WebPageFetcher.fetch takes a string and resolves a FetchedWebPage', () => {
    expectTypeOf<WebPageFetcher>().toEqualTypeOf<{
      fetch(url: string): Promise<FetchedWebPage>;
    }>();
  });

  test('a fetcher written against the contract hands back the page', async () => {
    const fetcher: WebPageFetcher = {
      fetch: (url) =>
        Promise.resolve({
          url: `${url}/after-redirect`,
          contentType: null,
          bytes: new Uint8Array([60, 104, 49, 62]),
        }),
    };
    const page = await fetcher.fetch('https://example.com');
    expect(page.url).toBe('https://example.com/after-redirect');
    expect(page.contentType).toBeNull();
    expect(Array.from(page.bytes)).toEqual([60, 104, 49, 62]);
  });
});
