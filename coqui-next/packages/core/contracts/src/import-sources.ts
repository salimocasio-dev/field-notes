// import_sources.dart: FetchedWebPage and WebPageFetcher (Dart's url is a Uri).
// ScannedPageReader, WebPageBlockedException and the Share inbox types are not ported.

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
/** Fetches a web page on the device (`@coqui/platform`). Rejects when it cannot. */
export interface WebPageFetcher {
  /** The page at `url`, an http or https address. */
  fetch(url: string): Promise<FetchedWebPage>;
}
