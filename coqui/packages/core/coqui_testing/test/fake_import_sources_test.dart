import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

PickedImportFile _file(String name) =>
    PickedImportFile(name: name, bytes: Uint8List.fromList([1, 2, 3]));

void main() {
  group('FakeScannedPageReader', () {
    test('returns texts as a defensive copy', () async {
      final reader = FakeScannedPageReader(texts: ['page one', 'page two']);
      final result = await reader.readPages(Uint8List.fromList([9, 8]), [0, 1]);

      expect(result, ['page one', 'page two']);
      result.add('mutated');
      expect(reader.texts, ['page one', 'page two']);

      final second = await reader.readPages(Uint8List.fromList([7]), [0]);
      expect(second, ['page one', 'page two']);
      expect(identical(result, second), isFalse);
    });

    test(
      'reports onPage sequence and skips onPage for empty indexes',
      () async {
        final reader = FakeScannedPageReader(texts: ['a', 'b', 'c']);
        final progress = <(int, int)>[];

        await reader.readPages(Uint8List.fromList([1]), [
          2,
          5,
          8,
        ], onPage: (done, total) => progress.add((done, total)));
        expect(progress, [(1, 3), (2, 3), (3, 3)]);

        final emptyProgress = <(int, int)>[];
        await reader.readPages(
          Uint8List.fromList([2]),
          [],
          onPage: (done, total) => emptyProgress.add((done, total)),
        );
        expect(emptyProgress, isEmpty);
      },
    );

    test(
      'records unmodifiable asked indexes and defensive pdf copies',
      () async {
        final reader = FakeScannedPageReader();
        final pdf = Uint8List.fromList([10, 20, 30]);
        final indexes = [0, 2];

        await reader.readPages(pdf, indexes);
        pdf[0] = 99;
        indexes.add(4);

        expect(reader.asked, [
          [0, 2],
        ]);
        expect(() => reader.asked[0].add(7), throwsUnsupportedError);
        expect(reader.pdfs, [
          Uint8List.fromList([10, 20, 30]),
        ]);
      },
    );

    test('gates pause each page and propagate gate errors mid-scan', () async {
      final gate0 = Completer<void>();
      final gate1 = Completer<void>();
      final reader = FakeScannedPageReader(
        texts: ['p0', 'p1'],
        gates: [gate0, gate1],
      );
      final progress = <(int, int)>[];
      var completed = false;

      final future = reader
          .readPages(Uint8List.fromList([1, 2]), [
            0,
            1,
          ], onPage: (done, total) => progress.add((done, total)))
          .whenComplete(() => completed = true);

      await Future<void>.delayed(Duration.zero);
      expect(progress, isEmpty);
      expect(completed, isFalse);

      gate0.complete();
      await Future<void>.delayed(Duration.zero);
      expect(progress, [(1, 2)]);
      expect(completed, isFalse);

      final gateError = StateError('ocr crashed on page 2');
      gate1.completeError(gateError);
      await expectLater(future, throwsA(same(gateError)));
      expect(progress, [(1, 2)]);
    });

    test(
      'failing and custom error record call, skip onPage, recover',
      () async {
        final defaultFailing = FakeScannedPageReader.failing();
        var called = false;

        await expectLater(
          defaultFailing.readPages(Uint8List.fromList([4]), [
            0,
            1,
          ], onPage: (_, _) => called = true),
          throwsStateError,
        );
        expect(called, isFalse);
        expect(defaultFailing.asked, [
          [0, 1],
        ]);
        expect(defaultFailing.pdfs, [
          Uint8List.fromList([4]),
        ]);

        final customErr = FormatException('bad pdf');
        final customFailing = FakeScannedPageReader.failing(customErr)
          ..texts.add('recovered');
        await expectLater(
          customFailing.readPages(Uint8List.fromList([5]), [
            3,
          ], onPage: (_, _) => called = true),
          throwsA(same(customErr)),
        );
        expect(called, isFalse);

        customFailing.error = null;
        final progress = <(int, int)>[];
        final texts = await customFailing.readPages(Uint8List.fromList([6]), [
          3,
        ], onPage: (done, total) => progress.add((done, total)));
        expect(texts, ['recovered']);
        expect(progress, [(1, 1)]);
      },
    );
  });

  group('FakeWebPageFetcher', () {
    test(
      'returns page with redirect url, null contentType, and bytes',
      () async {
        final requested = Uri.parse('https://example.com/start');
        final finalUrl = Uri.parse('https://example.com/final');
        final page = FetchedWebPage(
          url: finalUrl,
          contentType: null,
          bytes: Uint8List.fromList([65, 66, 67]),
        );
        final fetcher = FakeWebPageFetcher(pages: {requested: page});

        final fetched = await fetcher.fetch(requested);
        expect(fetched, same(page));
        expect(fetched.url, finalUrl);
        expect(fetched.contentType, isNull);
        expect(fetched.bytes, Uint8List.fromList([65, 66, 67]));
        expect(fetcher.asked, [requested]);
      },
    );

    test('pages map can be mutated after construction', () async {
      final uri = Uri.parse('https://example.com/added');
      final page = FetchedWebPage(
        url: uri,
        contentType: 'text/html',
        bytes: Uint8List.fromList([1]),
      );
      final fetcher = FakeWebPageFetcher();
      fetcher.pages[uri] = page;

      expect(await fetcher.fetch(uri), same(page));
    });

    test('missing url throws StateError and still records asked', () async {
      final missing = Uri.parse('https://example.com/missing');
      final fetcher = FakeWebPageFetcher();

      await expectLater(fetcher.fetch(missing), throwsStateError);
      expect(fetcher.asked, [missing]);
    });

    test(
      'blocked constructor throws WebPageBlockedException and records asked',
      () async {
        final uri = Uri.parse('https://example.com/cors');
        final fetcher = FakeWebPageFetcher.blocked();

        await expectLater(
          fetcher.fetch(uri),
          throwsA(isA<WebPageBlockedException>()),
        );
        expect(fetcher.asked, [uri]);
      },
    );

    test('error overrides handler and pages, clearing recovers', () async {
      final uri = Uri.parse('https://example.com/page');
      final page = FetchedWebPage(
        url: uri,
        contentType: 'text/plain',
        bytes: Uint8List.fromList([2, 3]),
      );
      final injected = StateError('offline');
      var handlerCalled = false;
      final fetcher = FakeWebPageFetcher(
        pages: {uri: page},
        handler: (_) async {
          handlerCalled = true;
          return page;
        },
        error: injected,
      );

      await expectLater(fetcher.fetch(uri), throwsA(same(injected)));
      expect(handlerCalled, isFalse);
      expect(fetcher.asked, [uri]);

      fetcher.error = null;
      expect(await fetcher.fetch(uri), same(page));
      expect(handlerCalled, isTrue);
    });

    test('handler supports async completion and error propagation', () async {
      final uri = Uri.parse('https://example.com/async');
      final completer = Completer<FetchedWebPage>();
      final fetcher = FakeWebPageFetcher(handler: (_) => completer.future);

      final pending = fetcher.fetch(uri);
      expect(fetcher.asked, [uri]);

      final page = FetchedWebPage(
        url: uri,
        contentType: 'text/html',
        bytes: Uint8List.fromList([4, 5]),
      );
      completer.complete(page);
      expect(await pending, same(page));

      final boom = StateError('timeout');
      fetcher.handler = (_) async => throw boom;
      await expectLater(fetcher.fetch(uri), throwsA(same(boom)));
    });
  });

  group('FakeShareInbox', () {
    test('starts empty and increments takes even when empty', () {
      final inbox = FakeShareInbox();

      expect(inbox.hasPending, isFalse);
      expect(inbox.pending, isEmpty);
      expect(inbox.takes, 0);
      expect(inbox.takePending(), isEmpty);
      expect(inbox.takes, 1);
      expect(inbox.hasPending, isFalse);
    });

    test(
      'seeded items are pending without firing arrived and drain oldest first',
      () async {
        final first = const SharedText('https://example.com', subject: 'Link');
        final second = SharedFile(_file('book.epub'));
        final inbox = FakeShareInbox([first, second]);

        var events = 0;
        final sub = inbox.arrived.listen((_) => events++);
        await Future<void>.delayed(Duration.zero);

        expect(events, 0);
        expect(inbox.hasPending, isTrue);

        final snapshot = inbox.pending;
        expect(snapshot, [first, second]);
        expect(() => snapshot.add(first), throwsUnsupportedError);
        expect(inbox.hasPending, isTrue);

        final taken = inbox.takePending();
        expect(taken, [first, second]);
        taken.add(first);
        expect(inbox.takes, 1);
        expect(inbox.hasPending, isFalse);
        expect(inbox.pending, isEmpty);
        expect(inbox.takePending(), isEmpty);
        expect(inbox.takes, 2);

        await sub.cancel();
        inbox.dispose();
      },
    );

    test('share adds SharedText and SharedFile and fires arrived', () async {
      final inbox = FakeShareInbox();
      var events = 0;
      final sub = inbox.arrived.listen((_) => events++);

      final textItem = const SharedText('hello world');
      final fileItem = SharedFile(_file('notes.txt'));

      inbox.share(textItem);
      inbox.share(fileItem);
      await Future<void>.delayed(Duration.zero);

      expect(events, 2);
      expect(inbox.hasPending, isTrue);
      expect(inbox.takePending(), [textItem, fileItem]);

      await sub.cancel();
      inbox.dispose();
    });

    test(
      'shareAll fires arrived once per non-empty batch and skips empty batch',
      () async {
        final inbox = FakeShareInbox();
        var events = 0;
        final sub = inbox.arrived.listen((_) => events++);

        inbox.shareAll(const []);
        await Future<void>.delayed(Duration.zero);
        expect(events, 0);
        expect(inbox.hasPending, isFalse);

        final a = const SharedText('one');
        final b = SharedFile(_file('two.pdf'));
        inbox.shareAll([a, b]);
        await Future<void>.delayed(Duration.zero);

        expect(events, 1);
        expect(inbox.takePending(), [a, b]);

        await sub.cancel();
        inbox.dispose();
      },
    );

    test(
      'broadcast stream notifies multiple listeners and tracks isListened',
      () async {
        final inbox = FakeShareInbox();
        expect(inbox.isListened, isFalse);

        var count1 = 0;
        var count2 = 0;
        final sub1 = inbox.arrived.listen((_) => count1++);
        expect(inbox.isListened, isTrue);
        final sub2 = inbox.arrived.listen((_) => count2++);

        inbox.share(const SharedText('ping'));
        await Future<void>.delayed(Duration.zero);

        expect(count1, 1);
        expect(count2, 1);

        await sub1.cancel();
        expect(inbox.isListened, isTrue);
        await sub2.cancel();
        expect(inbox.isListened, isFalse);

        inbox.dispose();
      },
    );

    test(
      'dispose closes arrived cleanly, is idempotent, and still allows queuing',
      () async {
        final inbox = FakeShareInbox();
        var done = false;
        final sub = inbox.arrived.listen((_) {}, onDone: () => done = true);

        inbox.dispose();
        inbox.dispose();
        await Future<void>.delayed(Duration.zero);
        expect(done, isTrue);

        final afterText = const SharedText('after dispose');
        final afterFile = SharedFile(_file('after.txt'));
        inbox.share(afterText);
        inbox.shareAll([afterFile]);

        expect(inbox.hasPending, isTrue);
        expect(inbox.takePending(), [afterText, afterFile]);

        await sub.cancel();
      },
    );
  });
}
