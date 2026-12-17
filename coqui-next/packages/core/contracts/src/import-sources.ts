// import_sources.dart: the importer's platform seams (Dart's url is a Uri, `Uint8List` is
// `Uint8Array`, `Stream` is `Subscribable`).
import type { PickedImportFile } from './book-store';
import type { Subscribable } from './subscribable';

// import_sources.dart: ScannedPageReader
/**
 * Reads text off scanned PDF pages on the device: Apple Vision on iOS, ML Kit on Android
 * (`@coqui/platform`). Not available on the web.
 */
export interface ScannedPageReader {
  /**
   * The text of each page in `pageIndexes` (0-based) of `pdf`, in the same order. Within a
   * page, a blank line separates text blocks. A page with no text found is ''. `onPage`
   * reports pages done. Rejects on failure.
   */
  readPages(
    pdf: Uint8Array,
    pageIndexes: readonly number[],
    onPage?: (done: number, total: number) => void,
  ): Promise<readonly string[]>;
}

// import_sources.dart: FetchedWebPage
/** A fetched web address: where it ended up, its Content-Type header and its body. */
export interface FetchedWebPage {
  /** The address the body came from, after any redirects. */
  readonly url: string;
  /** The response's Content-Type header, or null when it sent none. */
  readonly contentType: string | null;
  /** The response's body. */
  readonly bytes: Uint8Array;
}

// import_sources.dart: WebPageFetcher
/**
 * Fetches a web page on the device (`@coqui/platform`). Rejects with `WebPageBlockedError`
 * when the platform may not read it; any other failure (offline, timeout, HTTP error, over
 * 20 MB) rejects with anything else.
 */
export interface WebPageFetcher {
  /** The page at `url`, an http or https address. */
  fetch(url: string): Promise<FetchedWebPage>;
}

// import_sources.dart: WebPageBlockedException
/** What `WebPageFetcher.fetch` rejects with when the platform is not allowed to read the address. */
export class WebPageBlockedError extends Error {
  override readonly name = 'WebPageBlockedError';

  constructor() {
    super('The platform may not read this web page');
  }
}

/** Whether `err` is a `WebPageBlockedError`, or any object of that name (it may come from another realm). */
export function isWebPageBlockedError(err: unknown): err is WebPageBlockedError {
  return (
    err instanceof WebPageBlockedError ||
    (typeof err === 'object' &&
      err !== null &&
      (err as { readonly name?: unknown }).name === 'WebPageBlockedError')
  );
}

// import_sources.dart: SharedImport (SharedText, SharedFile)
/** Something another app shared into Coquí (the OS Share sheet). */
export type SharedImport =
  /** Shared text: a web address, or words to read. */
  | {
      readonly type: 'sharedText';
      /** The shared text as the other app gave it. */
      readonly text: string;
      /** The title the other app gave with it, or null (or missing) when it gave none. */
      readonly subject?: string | null | undefined;
    }
  /** A shared file. */
  | { readonly type: 'sharedFile'; readonly file: PickedImportFile };

// import_sources.dart: ShareInbox
/**
 * The OS Share sheet's inbox (`@coqui/platform`; the shell opens the import route on
 * `arrived`). Null where sharing into Coquí is not built.
 */
export interface ShareInbox {
  /** Whether something is waiting, without taking it. */
  readonly hasPending: boolean;
  /** Everything shared since the last call, oldest first; empties the inbox. */
  takePending(): readonly SharedImport[];
  /** Fires each time something new is shared. */
  readonly arrived: Subscribable<void>;
}
