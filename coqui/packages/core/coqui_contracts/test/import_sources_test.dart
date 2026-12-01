import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _Reader implements ScannedPageReader {
  _Reader(this.pages);
  final Map<int, String> pages;

  @override
  Future<List<String>> readPages(
    Uint8List pdf,
    List<int> pageIndexes, {
    void Function(int done, int total)? onPage,
  }) async {
    final out = <String>[];
    for (final i in pageIndexes) {
      out.add(pages[i] ?? '');
      onPage?.call(out.length, pageIndexes.length);
    }
    return out;
  }
}

class _Fetcher implements WebPageFetcher {
  @override
  Future<FetchedWebPage> fetch(Uri url) async {
    if (url.host == 'blocked.example') throw const WebPageBlockedException();
    return FetchedWebPage(
      url: url,
      contentType: 'text/html',
      bytes: Uint8List.fromList([104, 105]),
    );
  }
}

class _Inbox implements ShareInbox {
  final _pending = <SharedImport>[];
  final _controller = StreamController<void>.broadcast(sync: true);

  void share(SharedImport s) {
    _pending.add(s);
    _controller.add(null);
  }

  @override
  bool get hasPending => _pending.isNotEmpty;

  @override
  List<SharedImport> takePending() {
    final out = List<SharedImport>.of(_pending);
    _pending.clear();
    return out;
  }

  @override
  Stream<void> get arrived => _controller.stream;
}

String _describe(SharedImport s) => switch (s) {
  SharedText(:final text, :final subject) => 'text:$text:${subject ?? '-'}',
  SharedFile(:final file) => 'file:${file.name}:${file.byteSize}',
};

void main() {
  test('FetchedWebPage keeps its url, content type and bytes', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final p = FetchedWebPage(
      url: Uri.parse('https://a.example/x'),
      contentType: 'text/html; charset=utf-8',
      bytes: bytes,
    );
    expect(p.url, Uri.parse('https://a.example/x'));
    expect(p.contentType, 'text/html; charset=utf-8');
    expect(p.bytes, bytes);
    final n = FetchedWebPage(
      url: Uri.parse('https://a.example/'),
      contentType: null,
      bytes: Uint8List(0),
    );
    expect(n.contentType, isNull);
  });

  test('WebPageBlockedException is an Exception', () {
    expect(const WebPageBlockedException(), isA<Exception>());
  });

  test('SharedImport switches over text and file', () {
    final items = <SharedImport>[
      const SharedText('hola'),
      const SharedText('https://a.example', subject: 'Una página'),
      SharedFile(
        PickedImportFile(
          name: 'El faro.txt',
          bytes: Uint8List.fromList([1, 2]),
        ),
      ),
    ];
    expect(
      [for (final s in items) _describe(s)],
      [
        'text:hola:-',
        'text:https://a.example:Una página',
        'file:El faro.txt:2',
      ],
    );
  });

  test(
    'a ScannedPageReader gives one string per asked page, in order',
    () async {
      final ScannedPageReader r = _Reader({0: 'uno', 2: 'tres'});
      final seen = <(int, int)>[];
      final out = await r.readPages(Uint8List(0), [
        2,
        1,
        0,
      ], onPage: (d, t) => seen.add((d, t)));
      expect(out, ['tres', '', 'uno']);
      expect(seen, [(1, 3), (2, 3), (3, 3)]);
    },
  );

  test('a WebPageFetcher returns a page or throws when blocked', () async {
    final WebPageFetcher f = _Fetcher();
    final p = await f.fetch(Uri.parse('https://ok.example/a'));
    expect(p.contentType, 'text/html');
    expect(p.bytes, [104, 105]);
    expect(
      () => f.fetch(Uri.parse('https://blocked.example/a')),
      throwsA(isA<WebPageBlockedException>()),
    );
  });

  test('a ShareInbox keeps what arrived until taken, oldest first', () {
    final inbox = _Inbox();
    final ShareInbox i = inbox;
    var fired = 0;
    final sub = i.arrived.listen((_) => fired++);
    expect(i.hasPending, isFalse);
    inbox.share(const SharedText('uno'));
    inbox.share(const SharedText('dos'));
    expect(fired, 2);
    expect(i.hasPending, isTrue);
    expect(i.hasPending, isTrue);
    expect(
      [for (final s in i.takePending()) _describe(s)],
      ['text:uno:-', 'text:dos:-'],
    );
    expect(i.hasPending, isFalse);
    expect(i.takePending(), isEmpty);
    sub.cancel();
  });
}
