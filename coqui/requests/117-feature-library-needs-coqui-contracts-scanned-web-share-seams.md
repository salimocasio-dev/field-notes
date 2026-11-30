# Request: Scanned page, web page and Share seams in `coqui_contracts`

## What I need

These types, with these shapes and their doc comments, beside `book_import.dart` and exported from `coqui_contracts`:

```dart
/// Reads text off scanned PDF pages on the device: Apple Vision on iOS,
/// ML Kit on Android (coqui_platform). Not available on the web.
abstract interface class ScannedPageReader {
  /// The text of each page in [pageIndexes] (0-based) of [pdf], in the same
  /// order. Within a page, a blank line separates text blocks. A page with no
  /// text found is ''. [onPage] reports pages done. Throws on failure.
  Future<List<String>> readPages(
    Uint8List pdf,
    List<int> pageIndexes, {
    void Function(int done, int total)? onPage,
  });
}

/// A fetched web address: where it ended up after redirects, its
/// Content-Type header (null when absent), and its body bytes.
class FetchedWebPage {
  const FetchedWebPage({required this.url, required this.contentType, required this.bytes});
  final Uri url;
  final String? contentType;
  final Uint8List bytes;
}

/// What [WebPageFetcher.fetch] throws when the platform is not allowed to read
/// the address (the browser's cross-origin rules on the web build).
class WebPageBlockedException implements Exception { const WebPageBlockedException(); }

/// Fetches a web page on the device (coqui_platform). Throws
/// [WebPageBlockedException] when the platform may not read it; any other
/// failure (offline, timeout, HTTP error, over 20 MB) throws anything else.
abstract interface class WebPageFetcher {
  Future<FetchedWebPage> fetch(Uri url);
}

/// Something another app shared into Coquí (the OS Share sheet).
sealed class SharedImport { const SharedImport(); }
final class SharedText extends SharedImport { const SharedText(this.text, {this.subject}); final String text; final String? subject; }
final class SharedFile extends SharedImport { const SharedFile(this.file); final PickedImportFile file; }

/// The OS Share sheet's inbox (coqui_platform; the shell opens ImportRoute on
/// [arrived]). Null where sharing into Coquí is not built.
abstract interface class ShareInbox {
  /// Whether something is waiting, without taking it. The shell checks this at
  /// start and opens ImportRoute when true.
  bool get hasPending;
  /// Everything shared since the last call, oldest first; empties the inbox.
  List<SharedImport> takePending();
  /// Fires each time something new is shared.
  Stream<void> get arrived;
}
```

`SharedFile.file` is the contracts' own `PickedImportFile`.

## Why

Order #117 (N5.6) adds scanned PDF pages, web pages and Share to the importer. The work behind each is a platform capability, so `coqui_platform` implements it and the feature only sees the contract.

## What I am using meanwhile

The same types, local to `feature_library`, in `lib/src/import_sources.dart` (with the feature's own `PickedImportFile`), the fakes in `feature_library/test/import_fakes.dart`, and the screen's notes: with no reader or fetcher it says what is not available, and with no inbox it shows no Share line.

## Order and branch

- Order: #117
- Branch: `lane/feature_library/117`
