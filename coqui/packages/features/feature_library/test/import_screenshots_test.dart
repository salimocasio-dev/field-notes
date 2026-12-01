// The screens of N5.6 at the two phone sizes. `CAPTURE_IMPORT_SHOTS=1` writes
// them to test/screenshots/; without it they are only drawn.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/import_screen.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/web_page_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:feature_library/src/youtube_link_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'import_fakes.dart';
import 'support.dart' show settle;

const List<Size> _viewports = [Size(390, 844), Size(412, 915)];

bool get _captureShots => Platform.environment['CAPTURE_IMPORT_SHOTS'] == '1';

Future<void> _loadNocheFonts() async {
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final relPath in entry.value.values) {
        final file = File('../../core/coqui_ui/$relPath');
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      await loader.load();
    }
  }
}

Future<void> _saveScreenshot(WidgetTester tester, String filename) async {
  final boundary = tester.renderObject(
    find.byType(RepaintBoundary).first,
  ) as RenderRepaintBoundary;
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.0));
  final byteData = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final outFile = File('test/screenshots/$filename');
  outFile.parent.createSync(recursive: true);
  outFile.writeAsBytesSync(byteData!.buffer.asUint8List());
}

const String _line = 'Cuando llegamos Cabo Rojo noche sofrito gandules.';

/// The shelf of the board: one EPUB of nine chapters, 71% of it heard (five of
/// every seven words).
Future<Services> _boardShelf() async {
  final progress = FakeProgressStore();
  for (final word in ['cuando', 'llegamos', 'cabo', 'rojo', 'noche']) {
    progress.put(WordRecord(w: word, primera: 0, ear: SkillRecord(etapa: 2)));
  }
  final services = fakeServices(progress: progress);
  await ReadingStore(services.storage(ReadingStore.space)).add(
    now: 1,
    title: 'Un verano en Cabo Rojo',
    body: _line,
    chapters: [
      for (var i = 1; i <= 9; i++)
        ReadingChapter(title: '$i', paragraphs: const [_line]),
    ],
    generated: false,
    format: LibraryWording.formatEpub,
    importedAt: 1,
    estimatedPages: 86,
  );
  return services;
}

void main() {
  setUpAll(() async {
    if (_captureShots) await _loadNocheFonts();
  });

  for (final size in _viewports) {
    final tag = '${size.width.toInt()}x${size.height.toInt()}';

    Future<void> shoot(WidgetTester tester, Widget screen, String name) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        RepaintBoundary(
          child: MaterialApp(debugShowCheckedModeBanner: false, home: screen),
        ),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      if (_captureShots) await _saveScreenshot(tester, '${name}_$tag.png');
    }

    testWidgets('import screen with both tiles and the share line at $tag', (
      tester,
    ) async {
      final services = await _boardShelf();
      await shoot(
        tester,
        ImportScreen(
          services: services,
          shareInbox: FakeShareInbox(),
          initialErrors: const [
            ImportErrorItem(
              id: 'locked',
              fileName: 'La isla de noche.azw3',
              reason: LibraryWording.errorLockedBook,
              locked: true,
            ),
          ],
        ),
        'import_web_tile_share',
      );
      expect(find.text(LibraryWording.webPageTile), findsOneWidget);
      expect(find.text(LibraryWording.shareLine), findsOneWidget);
    });

    testWidgets('web page screen at $tag', (tester) async {
      await shoot(
        tester,
        WebPageScreen(language: Language.spanish),
        'import_web_page_screen',
      );
      await tester.enterText(
        find.byType(TextField),
        'https://es.wikipedia.org/wiki/Coquí',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (_captureShots) {
        await _saveScreenshot(tester, 'import_web_page_screen_$tag.png');
      }
    });

    testWidgets('YouTube link screen at $tag', (tester) async {
      await shoot(
        tester,
        YouTubeLinkScreen(language: Language.spanish),
        'import_youtube_link_screen',
      );
      await tester.enterText(find.byType(TextField), 'hola');
      await tester.pump();
      await tester.tap(find.text(LibraryWording.youTubeWatchButton));
      await tester.pumpAndSettle();
      expect(find.text(LibraryWording.errorYouTubeLink), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (_captureShots) {
        await _saveScreenshot(tester, 'import_youtube_link_refused_$tag.png');
      }
    });

    testWidgets('scanned pages progress at $tag', (tester) async {
      final services = await _boardShelf();
      await shoot(
        tester,
        ImportScreen(
          services: services,
          shareInbox: FakeShareInbox(),
          initialJobs: [
            ImportJobState(
              id: 'scan',
              fileName: 'El faro de Rincón.pdf',
              byteSize: (8.4 * 1024 * 1024).round(),
              step: 2,
              stepProgress: 118 / 214,
              pagesDone: 118,
              pagesTotal: 214,
              scannedPages: true,
            ),
          ],
        ),
        'import_scanned_progress',
      );
      expect(
        find.textContaining(
          'Reading the scanned pages, 118 of 214.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('8.4 MB'), findsOneWidget);
    });
  }
}
