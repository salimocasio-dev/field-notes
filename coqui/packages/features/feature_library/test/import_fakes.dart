// Fakes of the importer's platform seams: the scanned page reader, the web
// page fetcher, the share inbox and the file picker.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

// dart format off
import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile, FetchedWebPage, ScannedPageReader, ShareInbox, SharedImport, WebPageFetcher;
// dart format on
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/import_sources.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

/// Answers with [texts], reporting each page done. With [gates], it waits for
/// one before each page.
class FakeScannedPageReader implements ScannedPageReader {
  FakeScannedPageReader(this.texts, {this.gates = const []}) : fails = false;

  FakeScannedPageReader.failing()
    : texts = const [],
      gates = const [],
      fails = true;

  final List<String> texts;
  final List<Completer<void>> gates;
  final bool fails;
  final List<List<int>> asked = [];
  final List<Uint8List> pdfs = [];

  @override
  Future<List<String>> readPages(
    Uint8List pdf,
    List<int> pageIndexes, {
    void Function(int done, int total)? onPage,
  }) async {
    asked.add(List<int>.of(pageIndexes));
    pdfs.add(pdf);
    if (fails) throw StateError('no text recognition');
    for (var i = 0; i < pageIndexes.length; i++) {
      if (i < gates.length) await gates[i].future;
      onPage?.call(i + 1, pageIndexes.length);
    }
    return texts;
  }
}

/// A body as a web server would answer with it.
FetchedWebPage fetched(
  String url,
  Object body, {
  String? contentType = 'text/html; charset=utf-8',
}) => FetchedWebPage(
  url: Uri.parse(url),
  contentType: contentType,
  bytes: body is String
      ? Uint8List.fromList(utf8.encode(body))
      : body as Uint8List,
);

/// Answers each address with what [answer] gives for it.
class FakeWebPageFetcher implements WebPageFetcher {
  FakeWebPageFetcher(this.answer);

  final Future<FetchedWebPage> Function(Uri url) answer;
  final List<Uri> asked = [];

  @override
  Future<FetchedWebPage> fetch(Uri url) {
    asked.add(url);
    return answer(url);
  }
}

class FakeShareInbox implements ShareInbox {
  FakeShareInbox([List<SharedImport> waiting = const []]) {
    _pending.addAll(waiting);
  }

  final List<SharedImport> _pending = [];
  final StreamController<void> _arrived = StreamController<void>.broadcast();
  int takes = 0;

  bool get isListened => _arrived.hasListener;

  /// Another app shares [item] while Coquí is open.
  void share(SharedImport item) {
    _pending.add(item);
    _arrived.add(null);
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

class QueueFilePicker implements ImportFilePicker {
  QueueFilePicker(this.queue);

  final List<PickedImportFile?> queue;

  @override
  Future<PickedImportFile?> pick({
    required List<String> allowedExtensions,
  }) async => queue.isEmpty ? null : queue.removeAt(0);
}

/// Keeps the route the screen asked for, so a test can show it.
class RouteNavigator implements AppNavigator {
  final ValueNotifier<AppRoute?> current = ValueNotifier(null);

  @override
  void go(AppRoute route) => current.value = route;

  @override
  void back() => current.value = null;
}
