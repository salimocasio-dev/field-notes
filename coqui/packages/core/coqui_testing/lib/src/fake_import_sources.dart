import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Scripted [ScannedPageReader] fake for tests.
///
/// What it does: records every [readPages] call's `pageIndexes` (as an
/// unmodifiable copy in [asked]) and `pdf` bytes (as a copy in [pdfs]), throws
/// [error] when non-null before emitting progress, awaits each matching entry
/// in [gates] per requested page, calls `onPage(i + 1, indexes.length)` after
/// each page, and returns a fresh copy of [texts].
///
/// What it does not do: no real PDF rendering or on-device OCR; it does not
/// inspect `pdf` bytes or slice [texts] to match `pageIndexes.length`.
class FakeScannedPageReader implements ScannedPageReader {
  FakeScannedPageReader({
    Iterable<String> texts = const [],
    Iterable<Completer<void>> gates = const [],
    this.error,
  }) : texts = List.of(texts),
       gates = List.of(gates);

  FakeScannedPageReader.failing([Object? error])
    : texts = [],
      gates = [],
      error = error ?? StateError('FakeScannedPageReader: read failed');

  /// Texts returned by [readPages] as a fresh copy. Mutate freely in tests.
  final List<String> texts;

  /// Optional per-page completers awaited before each `onPage` callback.
  final List<Completer<void>> gates;

  /// Error thrown by [readPages] when non-null.
  Object? error;

  /// Unmodifiable `pageIndexes` of every [readPages] call, in call order.
  final List<List<int>> asked = [];

  /// Copies of `pdf` bytes passed to every [readPages] call, in call order.
  final List<Uint8List> pdfs = [];

  @override
  Future<List<String>> readPages(
    Uint8List pdf,
    List<int> pageIndexes, {
    void Function(int done, int total)? onPage,
  }) async {
    final indexes = List<int>.unmodifiable(pageIndexes);
    asked.add(indexes);
    pdfs.add(Uint8List.fromList(pdf));

    final err = error;
    if (err != null) throw err;

    final activeGates = List<Completer<void>>.of(gates);
    for (var i = 0; i < indexes.length; i++) {
      if (i < activeGates.length) await activeGates[i].future;
      onPage?.call(i + 1, indexes.length);
    }

    return List<String>.of(texts);
  }
}

/// Scripted [WebPageFetcher] fake for tests.
///
/// What it does: records every requested `url` in [asked], throws [error] when
/// non-null, otherwise delegates to [handler] when non-null, or looks up
/// `url` in [pages] and throws a [StateError] if unconfigured.
///
/// What it does not do: no real HTTP requests, redirects, or size checks.
class FakeWebPageFetcher implements WebPageFetcher {
  FakeWebPageFetcher({
    Map<Uri, FetchedWebPage>? pages,
    this.handler,
    this.error,
  }) : pages = Map.of(pages ?? const {});

  FakeWebPageFetcher.blocked()
    : pages = {},
      handler = null,
      error = const WebPageBlockedException();

  /// Configured responses keyed by URI. Mutate freely in tests.
  final Map<Uri, FetchedWebPage> pages;

  /// Optional callback invoked when [error] is null.
  Future<FetchedWebPage> Function(Uri url)? handler;

  /// Error thrown by [fetch] when non-null (takes precedence over [handler]).
  Object? error;

  /// Every [Uri] passed to [fetch], in call order.
  final List<Uri> asked = [];

  @override
  Future<FetchedWebPage> fetch(Uri url) async {
    asked.add(url);
    final err = error;
    if (err != null) throw err;
    final fn = handler;
    if (fn != null) return await fn(url);
    final page = pages[url];
    if (page != null) return page;
    throw StateError('FakeWebPageFetcher: no page configured for $url');
  }
}

/// In-memory [ShareInbox] fake for tests.
///
/// What it does: holds queued [SharedImport] items in arrival order, exposes
/// [hasPending], [pending], [takes], [isListened], and [takePending], emits on
/// the broadcast [arrived] stream when [share] or a non-empty [shareAll] adds
/// items, and closes [arrived] on [dispose].
///
/// What it does not do: no OS share sheet integration or persistence. Items
/// seeded in the constructor or added after [dispose] still queue without
/// firing [arrived].
class FakeShareInbox implements ShareInbox {
  FakeShareInbox([Iterable<SharedImport> initial = const []])
    : _pending = List.of(initial);

  final List<SharedImport> _pending;
  final StreamController<void> _arrived = StreamController<void>.broadcast();

  /// How many times [takePending] has been called.
  int takes = 0;

  /// Whether any listener is currently subscribed to [arrived].
  bool get isListened => _arrived.hasListener;

  /// An unmodifiable snapshot of pending items, without draining them.
  List<SharedImport> get pending => List.unmodifiable(_pending);

  /// Enqueues [item] and notifies listeners on [arrived] unless disposed.
  void share(SharedImport item) {
    _pending.add(item);
    if (!_arrived.isClosed) _arrived.add(null);
  }

  /// Enqueues all [items] as one batch and notifies [arrived] once if
  /// non-empty.
  void shareAll(Iterable<SharedImport> items) {
    final batch = List<SharedImport>.of(items);
    if (batch.isEmpty) return;
    _pending.addAll(batch);
    if (!_arrived.isClosed) _arrived.add(null);
  }

  /// Closes the [arrived] stream. Safe to call more than once.
  void dispose() {
    if (!_arrived.isClosed) _arrived.close();
  }

  @override
  bool get hasPending => _pending.isNotEmpty;

  @override
  List<SharedImport> takePending() {
    takes++;
    final out = List<SharedImport>.of(_pending);
    _pending.clear();
    return out;
  }

  @override
  Stream<void> get arrived => _arrived.stream;
}
