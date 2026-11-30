/// What `coqui_platform` will give the importer: reading scanned pages,
/// fetching a web page, and the OS Share sheet's inbox. Local copies until
/// `coqui_contracts` has them
/// (`coqui/requests/117-feature-library-needs-coqui-contracts-scanned-web-share-seams.md`).
library;

import 'dart:typed_data';

import 'package:feature_library/src/book_importer.dart';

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
  const FetchedWebPage({
    required this.url,
    required this.contentType,
    required this.bytes,
  });

  /// The address the body came from, after any redirects.
  final Uri url;

  /// The response's Content-Type header, or null when it sent none.
  final String? contentType;

  /// The response's body.
  final Uint8List bytes;
}

/// What [WebPageFetcher.fetch] throws when the platform is not allowed to read
/// the address (the browser's cross-origin rules on the web build).
class WebPageBlockedException implements Exception {
  const WebPageBlockedException();
}

/// Fetches a web page on the device (coqui_platform). Throws
/// [WebPageBlockedException] when the platform may not read it; any other
/// failure (offline, timeout, HTTP error, over 20 MB) throws anything else.
abstract interface class WebPageFetcher {
  /// The page at [url], which is an http or https address.
  Future<FetchedWebPage> fetch(Uri url);
}

/// Something another app shared into Coquí (the OS Share sheet).
sealed class SharedImport {
  const SharedImport();
}

/// Shared text: a web address, or words to read.
final class SharedText extends SharedImport {
  const SharedText(this.text, {this.subject});

  /// The shared text as the other app gave it.
  final String text;

  /// The title the other app gave with it, or null when it gave none.
  final String? subject;
}

/// A shared file.
final class SharedFile extends SharedImport {
  const SharedFile(this.file);

  /// The file's name and contents.
  final PickedImportFile file;
}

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
