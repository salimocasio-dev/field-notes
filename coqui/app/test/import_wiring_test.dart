// Wiring of ImportFilePicker, BookFileStore, and WebPageFetcher from
// AppPlatform (and realPlatform / TestApp) into Services and LibraryModule.
import 'dart:typed_data';

import 'package:app/src/real_platform.dart';
import 'package:app/src/switches.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  test('realPlatform wires coqui_platform bookFiles, webPages, and platform-appropriate filePicker', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    final platform = realPlatform(const AppSwitches());

    expect(platform.bookFiles, isA<BookFileStore>());
    expect(platform.bookFiles, isNot(isA<FakeBookFileStore>()));
    expect(platform.webPages, isA<WebPageFetcher>());
    expect(platform.webPages, isNot(isA<FakeWebPageFetcher>()));
    if (kIsWeb) {
      expect(platform.filePicker, isA<ImportFilePicker>());
      expect(platform.filePicker, isNot(isA<FakeImportFilePicker>()));
    } else {
      expect(platform.filePicker, isNull);
    }
  });

  testWidgets(
    'TestApp wires FakeImportFilePicker, FakeBookFileStore, and FakeWebPageFetcher into Services by default',
    (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      expect(app.services.filePicker, isA<FakeImportFilePicker>());
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, isA<FakeBookFileStore>());
      expect(app.services.bookFiles, same(app.bookFiles));
      expect(app.services.webPages, isA<FakeWebPageFetcher>());
      expect(app.services.webPages, same(app.webPages));

      final sampleBytes = Uint8List.fromList([1, 2, 3]);
      app.filePicker!.answers.add(
        PickedImportFile(name: 'cuento.txt', bytes: sampleBytes),
      );
      final picked = await app.services.filePicker!.pick(
        allowedExtensions: ['txt'],
      );
      expect(picked, isNotNull);
      expect(picked!.name, 'cuento.txt');
      expect(picked.bytes, sampleBytes);
      expect(app.filePicker!.asked, [
        ['txt'],
      ]);

      await app.services.bookFiles!.writeBook('libro-1', 'Hola');
      expect(await app.services.bookFiles!.readBook('libro-1'), 'Hola');
      expect(app.bookFiles!.books['libro-1'], 'Hola');

      await app.services.bookFiles!.deleteBook('libro-1');
      expect(await app.services.bookFiles!.readBook('libro-1'), isNull);

      final url = Uri.parse('https://example.com/articulo');
      final pageBytes = Uint8List.fromList([60, 112, 62]);
      app.webPages!.pages[url] = FetchedWebPage(
        url: url,
        contentType: 'text/html',
        bytes: pageBytes,
      );
      final fetched = await app.services.webPages!.fetch(url);
      expect(fetched.url, url);
      expect(fetched.contentType, 'text/html');
      expect(fetched.bytes, pageBytes);
      expect(app.webPages!.asked, [url]);
    },
  );

  testWidgets(
    'CoquiApp forwards custom and null filePicker, bookFiles, and webPages from AppPlatform to Services',
    (tester) async {
      final customPicker = FakeImportFilePicker();
      final customStore = FakeBookFileStore(quotaBytes: 64);
      final customFetcher = FakeWebPageFetcher.blocked();
      final app = TestApp(tester)
        ..filePicker = customPicker
        ..bookFiles = customStore
        ..webPages = customFetcher;

      await app.open(stored: seed('curso'));
      expect(app.services.filePicker, same(customPicker));
      expect(app.services.bookFiles, same(customStore));
      expect(app.services.webPages, same(customFetcher));
      await expectLater(
        app.services.webPages!.fetch(Uri.parse('https://example.com/blocked')),
        throwsA(isA<WebPageBlockedException>()),
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());

      app
        ..filePicker = null
        ..bookFiles = null
        ..webPages = null;
      await app.open(stored: seed('curso'));
      expect(app.services.filePicker, isNull);
      expect(app.services.bookFiles, isNull);
      expect(app.services.webPages, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Services keeps filePicker, bookFiles, and webPages wired across language switches',
    (tester) async {
      final app = TestApp(tester)
        ..loadCourse = (code) async =>
            code == 'ar' ? FakeCourseCatalog.arabic() : FakeCourseCatalog();

      await app.open(stored: seed('curso'));
      expect(app.services.course.language.code, 'es');
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, same(app.bookFiles));
      expect(app.services.webPages, same(app.webPages));

      app.services.progress.setSetting('idioma', 'ar');
      await app.settle(rounds: 15);

      expect(app.services.course.language.code, 'ar');
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, same(app.bookFiles));
      expect(app.services.webPages, same(app.webPages));
    },
  );

  testWidgets(
    'Services.webPages flows through AppPlatform into LibraryModule routes',
    (tester) async {
      final sampleUrl = Uri.parse('https://example.com/articulo');
      final sampleBytes = Uint8List.fromList([60, 112, 62]);
      final customFetcher = FakeWebPageFetcher(
        pages: {
          sampleUrl: FetchedWebPage(
            url: sampleUrl,
            contentType: 'text/html',
            bytes: sampleBytes,
          ),
        },
      );
      final app = TestApp(tester)..webPages = customFetcher;

      await app.open(stored: seed('curso'));

      await app.openTab('library');
      expect(findShellTab('library'), findsOneWidget);
      expect(app.services.webPages, same(customFetcher));

      await app.go(const BookRoute('la-familia'));
      expect(findShellRoute(const BookRoute('la-familia')), findsOneWidget);
      expect(find.byKey(const ValueKey('book:la-familia')), findsOneWidget);
      expect(app.services.webPages, same(customFetcher));
      expect(tester.takeException(), isNull);

      await app.go(const ImportRoute());
      expect(findShellRoute(const ImportRoute()), findsOneWidget);
      expect(find.byKey(const ValueKey('import')), findsOneWidget);
      expect(app.services.webPages, same(customFetcher));
      final fetched = await app.services.webPages!.fetch(sampleUrl);
      expect(fetched.url, sampleUrl);
      expect(fetched.contentType, 'text/html');
      expect(fetched.bytes, sampleBytes);
      expect(tester.takeException(), isNull);

      expect(
        const LibraryModule().screenFor(
          const BookRoute('la-familia'),
          app.services,
        ),
        isNotNull,
      );
      expect(
        const LibraryModule().screenFor(const ImportRoute(), app.services),
        isNotNull,
      );
    },
  );
}
