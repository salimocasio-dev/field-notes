// The import screen with the Web page tile, the Share inbox and a PDF, from
// the tap to the reader.
import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_library/src/import_screen.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/web_page_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'import_fakes.dart';
import 'pdf_fixtures.dart';
import 'support.dart' show settle;

/// The words every sample below holds: five, three of them heard (60%).
const String _words = 'Casa árbol agua.\n\nPerro desconocido.';

const String _page =
    '<html><head><title>Un paseo</title></head>'
    '<body><nav>Inicio</nav><article>'
    '<p>Casa árbol agua.</p><p>Perro desconocido.</p></article></body></html>';

/// A shared file that cannot even say its name, so that its import throws past
/// the screen's own error handling.
class _GoneFile extends PickedImportFile {
  _GoneFile() : super(name: '', bytes: Uint8List(0));

  @override
  String get name => throw StateError('the file is gone');
}

/// [_words] as a PDF of two pages.
Uint8List _wordsPdf({String? infoEntries, bool compress = false}) => pagedPdf(
  [textAt(72, 720, 'Casa árbol agua.'), textAt(72, 720, 'Perro desconocido.')],
  infoEntries: infoEntries,
  compress: compress,
);

class _App {
  _App({this.servicesWebPages}) {
    for (final entry in {'casa': 2, 'arbol': 3, 'agua': 4}.entries) {
      progress.put(
        WordRecord(
          w: entry.key,
          primera: 0,
          ear: SkillRecord(etapa: entry.value),
        ),
      );
    }
  }

  final WebPageFetcher? servicesWebPages;
  final RouteNavigator nav = RouteNavigator();
  final FakeProgressStore progress = FakeProgressStore();
  final Map<String, FakeKeyValueStore> spaces = {};

  late final Services services = _buildServices();

  Services _buildServices() {
    final base = fakeServices(
      progress: progress,
      nav: nav,
      storage: (space) => spaces.putIfAbsent(space, FakeKeyValueStore.new),
    );
    if (servicesWebPages == null) return base;
    return Services(
      progress: base.progress,
      course: base.course,
      clips: base.clips,
      speech: base.speech,
      call: base.call,
      nav: base.nav,
      clock: base.clock,
      rng: base.rng,
      haptics: base.haptics,
      info: base.info,
      pictures: base.pictures,
      storage: base.storage,
      reduceMotion: base.reduceMotion,
      entitlements: base.entitlements,
      progressStores: base.progressStores,
      availableCourses: base.availableCourses,
      filePicker: base.filePicker,
      bookFiles: base.bookFiles,
      scannedPages: base.scannedPages,
      webPages: servicesWebPages,
      shareInbox: base.shareInbox,
      townEngine: base.townEngine,
      townPack: base.townPack,
    );
  }

  List<ReadingText> get books =>
      ReadingStore(services.storage(ReadingStore.space)).texts();

  Future<void> pump(
    WidgetTester tester, {
    ImportFilePicker? filePicker,
    WebPageFetcher? webPageFetcher,
    ScannedPageReader? scannedPageReader,
    ShareInbox? shareInbox,
    bool? isWeb = false,
    Size size = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<AppRoute?>(
          valueListenable: nav.current,
          builder: (context, route, _) {
            if (route is BookRoute) {
              return const LibraryModule().screenFor(route, services)!;
            }
            return ImportScreen(
              services: services,
              filePicker: filePicker,
              webPageFetcher: webPageFetcher,
              scannedPageReader: scannedPageReader,
              shareInbox: shareInbox,
              isWeb: isWeb,
              stepYield: () async {},
            );
          },
        ),
      ),
    );
    await settle(tester);
  }
}

Finder get _addButton =>
    find.widgetWithText(NochePrimaryButton, LibraryWording.webPageAddButton);

Future<void> _addWebPage(WidgetTester tester, String address) async {
  await tester.tap(find.text(LibraryWording.webPageTile));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), address);
  await tester.pump();
  await tester.tap(_addButton);
  await tester.pumpAndSettle();
  await settle(tester);
}

Finder _coverage(int percent) => find.textContaining(
  LibraryWording.coverageHeadline(percent),
  findRichText: true,
);

Finder _meta(ReadingText book) => find.text(
  LibraryWording.bookMetaLine(
    format: book.format!,
    pages: book.estimatedPages!,
    chapters: book.chapters?.length,
  ),
);

/// Opens the Ready row of [title] and checks the reader shows its words.
Future<void> _openInReader(
  WidgetTester tester,
  _App app,
  ReadingText book,
) async {
  await tester.tap(find.text(book.title).last);
  await settle(tester);
  expect(app.nav.current.value, BookRoute(book.id));
  expect(find.byType(TextReader), findsOneWidget);
  expect(
    find.textContaining('Perro desconocido.', findRichText: true),
    findsOneWidget,
  );
}

void main() {
  group('Web page', () {
    for (final size in const [Size(390, 844), Size(412, 915)]) {
      testWidgets(
        'three equal tiles 8 apart at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          final app = _App();
          await app.pump(tester, size: size);
          Finder tile(String label) => find.ancestor(
            of: find.text(label),
            matching: find.byType(Pressable),
          );
          final paste = tester.getRect(tile(LibraryWording.pasteTextTile));
          final web = tester.getRect(tile(LibraryWording.webPageTile));
          final video = tester.getRect(tile(LibraryWording.youTubeTile));
          expect(paste.size, web.size);
          expect(web.size, video.size);
          expect(paste.height, 64);
          expect(web.left - paste.right, 8);
          expect(video.left - web.right, 8);
          expect(paste.left, 16);
          expect(video.right, closeTo(size.width - 16, 0.001));
          expect(find.byType(NochePrimaryButton), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('tile, screen, Add: the page becomes a book the reader opens '
        'with the right coverage', (tester) async {
      final app = _App();
      final fetcher = StubWebPageFetcher((url) async => fetched('$url', _page));
      await app.pump(tester, webPageFetcher: fetcher);

      await tester.tap(find.text(LibraryWording.webPageTile));
      await tester.pumpAndSettle();
      expect(find.byType(WebPageScreen), findsOneWidget);
      expect(find.text(LibraryWording.webPageScreenTitle), findsOneWidget);
      expect(find.text(LibraryWording.webPageAddressLabel), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.hintText, LibraryWording.webPageAddressHint);
      expect(field.keyboardType, TextInputType.url);
      expect(field.maxLines, 1);
      expect(tester.widget<NochePrimaryButton>(_addButton).onPressed, isNull);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(tester.widget<NochePrimaryButton>(_addButton).onPressed, isNull);

      await tester.enterText(find.byType(TextField), ' ejemplo.pr/nota ');
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      await settle(tester);

      expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
      final book = app.books.single;
      expect(book.title, 'Un paseo');
      expect(book.format, LibraryWording.formatWebPage);
      expect(book.body, _words);
      expect(_meta(book), findsOneWidget);
      expect(_coverage(60), findsOneWidget);
      await _openInReader(tester, app, book);
    });

    testWidgets('the keyboard action adds; closing the screen adds nothing', (
      tester,
    ) async {
      final app = _App();
      final fetcher = StubWebPageFetcher((url) async => fetched('$url', _page));
      await app.pump(tester, webPageFetcher: fetcher);

      await tester.tap(find.text(LibraryWording.webPageTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ejemplo.pr');
      await tester.tap(find.bySemanticsLabel(LibraryWording.importClose));
      await tester.pumpAndSettle();
      expect(fetcher.asked, isEmpty);
      expect(app.books, isEmpty);

      await tester.tap(find.text(LibraryWording.webPageTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ejemplo.pr');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      await settle(tester);
      expect(app.books.single.title, 'Un paseo');
    });

    testWidgets('the job card shows the host, no size, and the opening step', (
      tester,
    ) async {
      final app = _App();
      final arrives = Completer<FetchedWebPage>();
      await app.pump(
        tester,
        webPageFetcher: StubWebPageFetcher((_) => arrives.future),
      );
      await _addWebPage(tester, 'https://ejemplo.pr/nota');

      expect(find.text('ejemplo.pr'), findsOneWidget);
      expect(find.text(LibraryWording.formatFileSize(0)), findsNothing);
      expect(
        find.text(
          '${LibraryWording.stepOfTotal(1)} ${LibraryWording.stepOpeningPageDetail}',
          findRichText: true,
        ),
        findsOneWidget,
      );

      arrives.complete(fetched('https://ejemplo.pr/nota', _page));
      await settle(tester);
      expect(
        find.text(LibraryWording.addingNowHeading.toUpperCase()),
        findsNothing,
      );
      expect(app.books, hasLength(1));
    });

    testWidgets(
      'an address that is not one shows its card and fetches nothing',
      (tester) async {
        final app = _App();
        final fetcher = StubWebPageFetcher(
          (url) async => fetched('$url', _page),
        );
        await app.pump(tester, webPageFetcher: fetcher);
        await _addWebPage(tester, '  casa azul  ');

        expect(find.text('casa azul'), findsOneWidget);
        expect(find.text(LibraryWording.errorWebPageAddress), findsOneWidget);
        expect(fetcher.asked, isEmpty);
      },
    );

    testWidgets('blocked, unreachable, unsupported and wordless pages show '
        'their cards under the host', (tester) async {
      final answers = <String, Future<FetchedWebPage> Function()>{
        'bloqueado.pr': () async => throw const WebPageBlockedException(),
        'caido.pr': () async => throw StateError('offline'),
        'foto.pr': () async =>
            fetched('https://foto.pr', 'GIF89a', contentType: 'image/gif'),
        'vacio.pr': () async => fetched('https://vacio.pr', '<body></body>'),
        'roto.pr': () async => fetched(
          'https://roto.pr/a.pdf',
          '%PDF-1.4',
          contentType: 'application/pdf',
        ),
        'nulo.pr': () async => fetched(
          'https://nulo.pr/a.txt',
          Uint8List(4),
          contentType: 'text/plain',
        ),
      };
      final reasons = {
        'bloqueado.pr': LibraryWording.errorWebPageOnWeb,
        'caido.pr': LibraryWording.errorWebPageCouldNotOpen,
        'foto.pr': LibraryWording.errorWebPageUnsupported,
        'vacio.pr': LibraryWording.errorWebPageNoText,
        'roto.pr': LibraryWording.errorInvalidPdf,
        'nulo.pr': LibraryWording.errorInvalidText,
      };
      final app = _App();
      await app.pump(
        tester,
        webPageFetcher: StubWebPageFetcher((url) => answers[url.host]!()),
      );
      for (final host in answers.keys) {
        await _addWebPage(tester, host);
        // The newest card is on top.
        await tester.ensureVisible(find.text(reasons[host]!));
        expect(find.text(host), findsOneWidget);
        expect(find.text(reasons[host]!), findsOneWidget);
      }
      expect(app.books, isEmpty);
      expect(
        find.text(LibraryWording.addingNowHeading.toUpperCase()),
        findsNothing,
      );
    });

    for (final (isWeb, reason) in [
      (true, LibraryWording.errorWebPageOnWeb),
      (false, LibraryWording.errorWebPageUnavailable),
    ]) {
      testWidgets('with no fetcher, isWeb $isWeb says why', (tester) async {
        final app = _App();
        await app.pump(tester, isWeb: isWeb);
        await _addWebPage(tester, 'ejemplo.pr/nota');
        expect(find.text('ejemplo.pr'), findsOneWidget);
        expect(find.text(reason), findsOneWidget);
        expect(app.books, isEmpty);
      });
    }

    testWidgets('a PDF address goes through the PDF flow to the reader', (
      tester,
    ) async {
      final app = _App();
      await app.pump(
        tester,
        webPageFetcher: StubWebPageFetcher(
          (url) async =>
              fetched('$url', _wordsPdf(), contentType: 'application/pdf'),
        ),
      );
      await _addWebPage(tester, 'ejemplo.pr/docs/Paseo.pdf');

      final book = app.books.single;
      expect(book.title, 'Paseo');
      expect(book.format, LibraryWording.formatPdf);
      expect(_coverage(60), findsOneWidget);
      await _openInReader(tester, app, book);
    });

    testWidgets(
      'ImportScreen uses Services.webPages when widget.webPageFetcher is omitted',
      (tester) async {
        final fetcher = StubWebPageFetcher(
          (url) async => fetched('$url', _page),
        );
        final app = _App(servicesWebPages: fetcher);
        await app.pump(tester);

        await _addWebPage(tester, 'https://ejemplo.pr/nota');

        expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
        final book = app.books.single;
        expect(book.title, 'Un paseo');
        expect(book.format, LibraryWording.formatWebPage);
        expect(book.body, _words);
        expect(_meta(book), findsOneWidget);
        expect(_coverage(60), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('explicit widget.webPageFetcher overrides Services.webPages', (
      tester,
    ) async {
      final servicesFetcher = StubWebPageFetcher(
        (url) async => fetched('$url', _page),
      );
      final overrideFetcher = StubWebPageFetcher(
        (url) async => fetched('$url', _page),
      );
      final app = _App(servicesWebPages: servicesFetcher);
      await app.pump(tester, webPageFetcher: overrideFetcher);

      await _addWebPage(tester, 'https://ejemplo.pr/nota');

      expect(overrideFetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
      expect(servicesFetcher.asked, isEmpty);
      expect(app.books.single.title, 'Un paseo');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'LibraryModule.screenFor forwards Services.webPages into ImportScreen',
      (tester) async {
        final fetcher = StubWebPageFetcher(
          (url) async => fetched('$url', _page),
        );
        final app = _App(servicesWebPages: fetcher);
        final screen = const LibraryModule().screenFor(
          const ImportRoute(),
          app.services,
        )!;
        expect(screen, isA<ImportScreen>());
        expect((screen as ImportScreen).webPageFetcher, same(fetcher));

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(MaterialApp(home: screen));
        await settle(tester);

        await _addWebPage(tester, 'https://ejemplo.pr/nota');

        expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
        expect(app.books.single.title, 'Un paseo');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shared URL via ShareInbox falls back to Services.webPages when widget.webPageFetcher is omitted',
      (tester) async {
        final fetcher = StubWebPageFetcher(
          (url) async => fetched('$url', _page),
        );
        final app = _App(servicesWebPages: fetcher);
        final inbox = StubShareInbox([
          const SharedText('https://ejemplo.pr/nota'),
        ]);
        await app.pump(tester, shareInbox: inbox);
        await settle(tester);

        expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
        expect(app.books.single.title, 'Un paseo');
        expect(app.books.single.format, LibraryWording.formatWebPage);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Web documents', () {
    testWidgets('a fetched PDF keeps the host on its job card and its error '
        'card', (tester) async {
      final app = _App();
      final gate = Completer<void>();
      await app.pump(
        tester,
        webPageFetcher: StubWebPageFetcher(
          (url) async => fetched(
            '$url',
            scannedPdf([drawPicture]),
            contentType: 'application/pdf',
          ),
        ),
        scannedPageReader: StubScannedPageReader([''], gates: [gate]),
      );
      await _addWebPage(tester, 'ejemplo.pr/docs/Escaneo.pdf');

      expect(find.text('ejemplo.pr'), findsOneWidget);
      expect(find.text('Escaneo.pdf'), findsNothing);
      expect(
        find.text(
          '${LibraryWording.stepOfTotal(2)} '
          '${LibraryWording.stepReadingScannedPagesDetail(0, 1)}',
          findRichText: true,
        ),
        findsOneWidget,
      );

      // No words come off the page, so the import fails.
      gate.complete();
      await settle(tester);
      expect(find.text(LibraryWording.errorEmptyText), findsOneWidget);
      expect(find.text('ejemplo.pr'), findsOneWidget);
      expect(find.text('Escaneo.pdf'), findsNothing);
      expect(app.books, isEmpty);
    });
  });

  group('PDF files', () {
    testWidgets('a chosen PDF reaches the reader with the right coverage', (
      tester,
    ) async {
      final app = _App();
      await app.pump(
        tester,
        filePicker: QueueFilePicker([
          PickedImportFile(
            name: 'Paseo.pdf',
            bytes: _wordsPdf(
              infoEntries: '/Title (Un paseo largo)',
              compress: true,
            ),
          ),
        ]),
      );
      await tester.tap(find.text(LibraryWording.chooseFileButton));
      await settle(tester);

      final book = app.books.single;
      expect(book.title, 'Un paseo largo');
      expect(book.format, 'PDF');
      expect(book.body, _words);
      expect(_meta(book), findsOneWidget);
      expect(_coverage(60), findsOneWidget);
      await _openInReader(tester, app, book);
    });

    testWidgets('scanned pages show their progress, then become a book', (
      tester,
    ) async {
      final app = _App();
      final gates = [Completer<void>(), Completer<void>()];
      await app.pump(
        tester,
        scannedPageReader: StubScannedPageReader([
          'Casa árbol agua.',
          'Perro desconocido.',
        ], gates: gates),
        filePicker: QueueFilePicker([
          PickedImportFile(
            name: 'Escaneo.pdf',
            bytes: scannedPdf([drawPicture, drawPicture]),
          ),
        ]),
      );
      await tester.tap(find.text(LibraryWording.chooseFileButton));
      await settle(tester);

      Finder detail(int done) => find.text(
        '${LibraryWording.stepOfTotal(2)} '
        'Reading the scanned pages, $done of 2. Then: checking its words against yours.',
        findRichText: true,
      );
      expect(detail(0), findsOneWidget);
      gates[0].complete();
      await settle(tester);
      expect(detail(1), findsOneWidget);
      gates[1].complete();
      await settle(tester);

      final book = app.books.single;
      expect(book.body, _words);
      expect(_coverage(60), findsOneWidget);
    });

    testWidgets('protected and scanned PDFs show calm cards', (tester) async {
      final app = _App();
      await app.pump(
        tester,
        isWeb: true,
        filePicker: QueueFilePicker([
          PickedImportFile(
            name: 'Cerrado.pdf',
            bytes: pagedPdf([
              textAt(72, 720, 'x'),
            ], trailerEntries: '/Encrypt << >>'),
          ),
          PickedImportFile(
            name: 'Escaneo.pdf',
            bytes: scannedPdf([drawPicture]),
          ),
        ]),
      );
      await tester.tap(find.text(LibraryWording.chooseFileButton));
      await settle(tester);
      expect(find.text('Cerrado.pdf'), findsOneWidget);
      expect(find.text(LibraryWording.errorProtectedPdf), findsOneWidget);
      expect(
        tester
            .widgetList<NocheIcon>(find.byType(NocheIcon))
            .where((i) => i.data == NocheIcons.lock),
        hasLength(1),
      );

      await tester.tap(find.text(LibraryWording.chooseFileButton));
      await settle(tester);
      expect(find.text('Escaneo.pdf'), findsOneWidget);
      expect(find.text(LibraryWording.errorScannedOnWeb), findsOneWidget);
      expect(app.books, isEmpty);
    });
  });

  group('Share', () {
    SharedFile sharedPdf() => SharedFile(
      PickedImportFile(name: 'Compartido.pdf', bytes: _wordsPdf()),
    );

    testWidgets('the share line shows only where there is an inbox', (
      tester,
    ) async {
      final app = _App();
      await app.pump(tester);
      expect(find.text(LibraryWording.shareLine), findsNothing);

      await app.pump(tester, shareInbox: StubShareInbox());
      expect(find.text('Or from any app: Share, then Coquí.'), findsOneWidget);
      final line = tester.getRect(find.text(LibraryWording.shareLine));
      final button = tester.getRect(find.byType(NochePrimaryButton));
      expect(line.top - button.bottom, 12);
      expect(line.center.dx, closeTo(390 / 2, 0.5));
      final style = tester
          .widget<Text>(find.text(LibraryWording.shareLine))
          .style!;
      expect(style.color, NocheColors.label);
      expect(style.fontSize, NocheType.bodySmall.fontSize);
      expect(tester.takeException(), isNull);
    });

    testWidgets('what waits at the start is imported in order: a file, a link '
        'and a text under its subject', (tester) async {
      final app = _App();
      final fetcher = StubWebPageFetcher((url) async => fetched('$url', _page));
      final inbox = StubShareInbox([
        sharedPdf(),
        const SharedText('Mira esto: https://ejemplo.pr/nota'),
        const SharedText(_words, subject: 'Mensaje de Abuela'),
      ]);
      await app.pump(tester, shareInbox: inbox, webPageFetcher: fetcher);
      await settle(tester);

      expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
      final byFormat = {for (final b in app.books) b.format: b.title};
      expect(byFormat, {
        LibraryWording.formatPdf: 'Compartido',
        LibraryWording.formatWebPage: 'Un paseo',
        LibraryWording.formatPasted: 'Mensaje de Abuela',
      });
      expect(app.books, hasLength(3));
      expect(inbox.takePending(), isEmpty);
    });

    testWidgets('something shared while the screen is open is imported', (
      tester,
    ) async {
      final app = _App();
      final inbox = StubShareInbox();
      await app.pump(tester, shareInbox: inbox);
      expect(app.books, isEmpty);

      inbox.share(const SharedText(_words));
      await settle(tester);
      expect(app.books.single.format, LibraryWording.formatPasted);
      expect(_coverage(60), findsOneWidget);

      inbox.share(sharedPdf());
      await settle(tester);
      expect(app.books, hasLength(2));
      await _openInReader(
        tester,
        app,
        app.books.firstWhere((b) => b.format == LibraryWording.formatPdf),
      );
    });

    testWidgets('a shared link says why where pages cannot be fetched', (
      tester,
    ) async {
      final app = _App();
      await app.pump(
        tester,
        isWeb: true,
        shareInbox: StubShareInbox([
          const SharedText('https://ejemplo.pr/nota'),
        ]),
      );
      await settle(tester);
      expect(find.text('ejemplo.pr'), findsOneWidget);
      expect(find.text(LibraryWording.errorWebPageOnWeb), findsOneWidget);
    });

    testWidgets(
      'closing the screen stops listening but finishes what it took',
      (tester) async {
        final app = _App();
        final arrives = Completer<FetchedWebPage>();
        final inbox = StubShareInbox([
          const SharedText('https://ejemplo.pr/nota'),
          const SharedText('Después del enlace.', subject: 'Segundo'),
        ]);
        await app.pump(
          tester,
          shareInbox: inbox,
          webPageFetcher: StubWebPageFetcher((_) => arrives.future),
        );
        expect(inbox.isListened, isTrue);

        await tester.pumpWidget(const SizedBox());
        expect(inbox.isListened, isFalse);
        arrives.complete(fetched('https://ejemplo.pr/nota', _page));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(
          app.books.map((b) => b.title),
          containsAll(['Un paseo', 'Segundo']),
        );
      },
    );

    testWidgets('a shared import still running when the screen is disposed '
        'ends without an exception, whether it fails or succeeds', (
      tester,
    ) async {
      final app = _App();
      final arrives = Completer<FetchedWebPage>();
      final gate = Completer<void>();
      final reader = StubScannedPageReader(['Casa árbol agua.'], gates: [gate]);
      await app.pump(
        tester,
        shareInbox: StubShareInbox([
          const SharedText('https://ejemplo.pr/nota'),
          SharedFile(
            PickedImportFile(
              name: 'Escaneo.pdf',
              bytes: scannedPdf([drawPicture]),
            ),
          ),
        ]),
        webPageFetcher: StubWebPageFetcher((_) => arrives.future),
        scannedPageReader: reader,
      );
      expect(find.text('ejemplo.pr'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      expect(find.byType(ImportScreen), findsNothing);
      // The first fails with the screen gone.
      arrives.completeError(StateError('offline'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      // The second is being read: it reports its progress and finishes.
      expect(reader.asked, hasLength(1));
      gate.complete();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(app.books.single.title, 'Escaneo');
    });

    testWidgets('a first shared item that fails shows its card and the second '
        'still imports', (tester) async {
      final app = _App();
      await app.pump(
        tester,
        scannedPageReader: StubScannedPageReader.failing(),
        shareInbox: StubShareInbox([
          SharedFile(
            PickedImportFile(
              name: 'Escaneo.pdf',
              bytes: scannedPdf([drawPicture]),
            ),
          ),
          const SharedText(_words, subject: 'Segundo'),
        ]),
      );
      await settle(tester);

      expect(find.text('Escaneo.pdf'), findsOneWidget);
      expect(find.text(LibraryWording.errorScannedFailed), findsOneWidget);
      expect(app.books.single.title, 'Segundo');
    });

    testWidgets("an item that throws past the screen's own handling does not "
        'stop the next one', (tester) async {
      final app = _App();
      final inbox = StubShareInbox([
        SharedFile(_GoneFile()),
        const SharedText(_words, subject: 'Segundo'),
      ]);
      await app.pump(tester, shareInbox: inbox);
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(inbox.hasPending, isFalse);
      expect(app.books.single.title, 'Segundo');

      // The queue still takes what is shared later.
      inbox.share(const SharedText('Después.', subject: 'Tercero'));
      await settle(tester);
      expect(app.books, hasLength(2));
    });

    testWidgets('a new inbox replaces the old one', (tester) async {
      final app = _App();
      final first = StubShareInbox();
      final second = StubShareInbox([
        const SharedText('Del segundo buzón.', subject: 'Nuevo'),
      ]);
      await app.pump(tester, shareInbox: first);
      await app.pump(tester, shareInbox: second);
      await settle(tester);

      expect(first.isListened, isFalse);
      expect(second.isListened, isTrue);
      expect(app.books.single.title, 'Nuevo');

      await app.pump(tester);
      expect(second.isListened, isFalse);
      expect(find.text(LibraryWording.shareLine), findsNothing);
    });
  });
}
