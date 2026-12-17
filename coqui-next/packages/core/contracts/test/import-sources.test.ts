// Port of import_sources.dart and the picker types of book_import.dart.
// The FetchedWebPage and WebPageFetcher shapes They must stay
// identical to the copies in coqui-next/packages/core/platform/src/web-page.ts, so a fetcher
// built there is a WebPageFetcher here and the other way round.
import { runInNewContext } from 'node:vm';
import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  WebPageBlockedError,
  isWebPageBlockedError,
  type FetchedWebPage,
  type ImportFilePicker,
  type PickedImportFile,
  type ScannedPageReader,
  type ShareInbox,
  type SharedImport,
  type Subscribable,
  type WebPageFetcher,
} from '../src/index';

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

describe('WebPageBlockedError', () => {
  test('is an Error with a fixed name', () => {
    const error = new WebPageBlockedError();
    expect(error).toBeInstanceOf(Error);
    expect(error.name).toBe('WebPageBlockedError');
    expect(error.message).not.toBe('');
  });

  test('isWebPageBlockedError says yes to it and to a same-named Error from another realm, no to the rest', () => {
    expect(isWebPageBlockedError(new WebPageBlockedError())).toBe(true);
    const foreign = new Error('blocked');
    foreign.name = 'WebPageBlockedError';
    expect(isWebPageBlockedError(foreign)).toBe(true);
    expect(isWebPageBlockedError(new Error('offline'))).toBe(false);
    expect(isWebPageBlockedError({ name: 'WebPageBlockedError' })).toBe(true);
    expect(isWebPageBlockedError({ name: 'Other' })).toBe(false);
    expect(isWebPageBlockedError(runInNewContext("Object.assign(new Error('x'), { name: 'WebPageBlockedError' })"))).toBe(true);
    expect(isWebPageBlockedError(runInNewContext('({ name: "WebPageBlockedError" })'))).toBe(true);
    expect(isWebPageBlockedError('WebPageBlockedError')).toBe(false);
    expect(isWebPageBlockedError(null)).toBe(false);
    expect(isWebPageBlockedError(undefined)).toBe(false);
  });
});

describe('importer seams', () => {
  const file: PickedImportFile = { name: 'El faro.txt', bytes: new Uint8Array([1, 2, 3]) };

  test('SharedImport is told apart by the Dart subclass name', () => {
    const items: SharedImport[] = [
      { type: 'sharedText', text: 'https://example.com', subject: 'A page' },
      { type: 'sharedText', text: 'hola' },
      { type: 'sharedFile', file },
    ];
    expect(items.map((item) => item.type)).toEqual(['sharedText', 'sharedText', 'sharedFile']);
    const names = items.map((item) => (item.type === 'sharedFile' ? item.file.name : item.text));
    expect(names).toEqual(['https://example.com', 'hola', 'El faro.txt']);
  });

  test('a share inbox empties when taken and announces arrivals', () => {
    let pending: SharedImport[] = [{ type: 'sharedText', text: 'a' }];
    const listeners = new Set<() => void>();
    const inbox: ShareInbox = {
      get hasPending() {
        return pending.length > 0;
      },
      takePending() {
        const taken = pending;
        pending = [];
        return taken;
      },
      arrived: {
        subscribe(listener) {
          listeners.add(listener);
          return () => listeners.delete(listener);
        },
      } satisfies Subscribable<void>,
    };
    expect(inbox.hasPending).toBe(true);
    expect(inbox.takePending()).toHaveLength(1);
    expect(inbox.hasPending).toBe(false);
    expect(inbox.takePending()).toEqual([]);
  });

  test('a file picker resolves the file or null, and a page reader reports each page', async () => {
    const picker: ImportFilePicker = {
      pick: ({ allowedExtensions }) =>
        Promise.resolve(allowedExtensions.includes('txt') ? file : null),
    };
    await expect(picker.pick({ allowedExtensions: ['txt'] })).resolves.toBe(file);
    await expect(picker.pick({ allowedExtensions: ['epub'] })).resolves.toBeNull();

    const reader: ScannedPageReader = {
      readPages: (_pdf, pageIndexes, onPage) => {
        pageIndexes.forEach((_page, i) => onPage?.(i + 1, pageIndexes.length));
        return Promise.resolve(pageIndexes.map((page) => `page ${String(page)}`));
      },
    };
    const done: number[] = [];
    await expect(reader.readPages(new Uint8Array(), [0, 4], (n) => done.push(n))).resolves.toEqual([
      'page 0',
      'page 4',
    ]);
    expect(done).toEqual([1, 2]);
  });
});
