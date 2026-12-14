import 'dart:async';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/library_shelf_widgets.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_page.dart';
import 'package:feature_library/src/reader_pagination.dart';
import 'package:feature_library/src/reader_settings_sheet.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show TestCourse, TimedClips, settle;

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

class _CourseWithRepaso extends TestCourse
    implements RepasoCatalog, LanguageCatalog {
  _CourseWithRepaso({Language? language, this.repaso})
    : _language = language ?? Language.spanish;

  final Language _language;

  @override
  final RepasoData? repaso;

  @override
  Language get language => _language;
}

class _FakeWordDictionary implements WordDictionary {
  _FakeWordDictionary({
    this.languageCode = 'es',
    this.entries = const {},
    this.pending = const {},
  });

  @override
  final String languageCode;
  final Map<String, List<DictionaryMeaning>> entries;
  final Map<String, Completer<List<DictionaryMeaning>>> pending;
  final List<String> queries = [];

  @override
  Future<List<DictionaryMeaning>> lookup(String word) async {
    queries.add(word);
    final key = addedWordKey(
      word.replaceAll(
        RegExp(r'^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$', unicode: true),
        '',
      ),
    );
    final completer = pending[key];
    if (completer != null) return completer.future;
    return entries[key] ?? const [];
  }
}

class _GatedBookFileStore implements BookFileStore {
  _GatedBookFileStore(this.inner, this.gate);

  final FakeBookFileStore inner;
  final Completer<void> gate;

  @override
  Future<void> writeBook(String id, String content) =>
      inner.writeBook(id, content);

  @override
  Future<String?> readBook(String id) async {
    if (!gate.isCompleted) await gate.future;
    return inner.readBook(id);
  }

  @override
  Future<void> deleteBook(String id) => inner.deleteBook(id);
}

class _RecordingCanvas implements Canvas {
  final List<({Offset p1, Offset p2, int argb})> lines = [];
  final List<({Rect rect, int argb})> rects = [];
  final List<({RRect rrect, int argb})> rrects = [];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1: p1, p2: p2, argb: paint.color.toARGB32()));
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add((rect: rect, argb: paint.color.toARGB32()));
  }

  @override
  void drawRRect(RRect rrect, Paint paint) {
    rrects.add((rrect: rrect, argb: paint.color.toARGB32()));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

_RecordingCanvas _paintPageDecorations(WidgetTester tester) {
  final canvas = _RecordingCanvas();
  final customPaints = find.descendant(
    of: find.byType(ReaderPageView),
    matching: find.byType(CustomPaint),
  );
  for (final element in customPaints.evaluate()) {
    final widget = element.widget as CustomPaint;
    final painter = widget.painter;
    final box = element.renderObject as RenderBox?;
    if (painter != null && box != null && box.hasSize) {
      painter.paint(canvas, box.size);
    }
  }
  return canvas;
}

Services _buildServices({
  ProgressStore? progress,
  CourseCatalog? course,
  WordDictionary? dictionary,
  BookFileStore? bookFiles,
  Map<String, FakeKeyValueStore>? spaces,
  FakeNavigator? nav,
}) {
  final clock = FakeClock();
  final cat = course ?? _CourseWithRepaso();
  final storeMap = spaces ?? {};
  final base = fakeServices(
    progress:
        progress ?? FakeProgressStore(clock: clock, language: cat.language),
    course: cat,
    clips: TimedClips(),
    nav: nav ?? FakeNavigator(),
    clock: clock,
    storage: (space) => storeMap.putIfAbsent(space, FakeKeyValueStore.new),
  );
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
    bookFiles: bookFiles ?? base.bookFiles,
    dictionary: dictionary ?? base.dictionary,
  );
}

Offset _centerOfRichTextSubstring(WidgetTester tester, String substring) {
  final finder = find.descendant(
    of: find.byType(ReaderPageView),
    matching: find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains(substring),
    ),
  );
  final para = tester.renderObject(finder.first) as RenderParagraph;
  final plain = para.text.toPlainText();
  final idx = plain.indexOf(substring);
  expect(idx, greaterThanOrEqualTo(0));
  final boxes = para.getBoxesForSelection(
    TextSelection(baseOffset: idx, extentOffset: idx + substring.length),
  );
  return para.localToGlobal(boxes.first.toRect().center);
}

void main() {
  setUpAll(() async {
    await _loadNocheFonts();
  });

  group('Word-tap meanings & known-word underlines', () {
    test('ReaderEarIndex treats oida/mouth/read/addedWords as non-neverHeard and supports multi-word phrases', () {
      final index = ReaderEarIndex(
        [
          WordRecord(w: 'desconocida', primera: 0),
          WordRecord(w: 'oidaSolo', primera: 0, oida: 1),
          WordRecord(w: 'hablada', primera: 0, mouth: SkillRecord(etapa: 2)),
          WordRecord(w: 'leida', primera: 0, read: SkillRecord(etapa: 4)),
          WordRecord(w: 'tengo sed', primera: 0, ear: SkillRecord(etapa: 4)),
        ],
        Language.spanish,
        addedWords: [AddedWord(word: 'libro', meaning: 'book', addedAt: 1)],
      );

      expect(index.markFor('desconocida'), WordMarkKind.neverHeard);
      expect(index.markFor('oidaSolo'), WordMarkKind.learning);
      expect(index.markFor('hablada'), WordMarkKind.learning);
      expect(index.markFor('leida'), WordMarkKind.known);
      expect(index.markFor('libro'), WordMarkKind.learning);

      final phraseTokens = Language.spanish.tokens('Tengo sed ahora');
      expect(index.markForTokenAt(phraseTokens, 0), WordMarkKind.known);
      expect(index.markForTokenAt(phraseTokens, 1), WordMarkKind.known);
      expect(index.markForTokenAt(phraseTokens, 2), WordMarkKind.neverHeard);
    });

    test('ReaderWordMeanings resolves course > addedWord > dictionary, ignores mismatched language', () async {
      final progress = FakeProgressStore(language: Language.spanish);
      progress.addAddedWord(
        AddedWord(word: 'libro', meaning: 'my book', addedAt: 1),
      );
      progress.addAddedWord(
        AddedWord(word: 'gato', meaning: 'my cat', addedAt: 2),
      );

      final course = _CourseWithRepaso(
        repaso: RepasoData(
          sentences: const [],
          words: [
            RepasoWord(
              word: 'gato',
              place: 'casa',
              scoring: RepasoScoring.cual,
              meaning: 'cat',
            ),
          ],
        ),
      );

      final dict = _FakeWordDictionary(
        languageCode: 'es',
        entries: {
          'abro': [
            const DictionaryMeaning(headword: 'abrir', meaning: 'to open'),
          ],
          'gato': [
            const DictionaryMeaning(headword: 'gato', meaning: 'feline'),
          ],
          'libro': [
            const DictionaryMeaning(headword: 'libro', meaning: 'volume'),
          ],
        },
      );

      final meanings = ReaderWordMeanings(
        course,
        progress: progress,
        dictionary: dict,
      );

      expect(meanings.hasDictionary, isTrue);
      // Course meaning wins over addedWord and dictionary.
      expect(await meanings.lookupMeaning('gato'), 'cat');
      // AddedWord wins over dictionary.
      expect(await meanings.lookupMeaning('libro'), 'my book');
      // Dictionary formats inflected form with headword.
      expect(await meanings.lookupMeaning('Abro'), 'abrir: to open');

      // Mismatched language dictionary is ignored.
      final arabicCourse = _CourseWithRepaso(
        language: FakeCourseCatalog.arabic().language,
      );
      final mismatched = ReaderWordMeanings(arabicCourse, dictionary: dict);
      expect(mismatched.hasDictionary, isFalse);
      expect(await mismatched.lookupMeaning('Abro'), isNull);
    });

    testWidgets(
      'custom-added word resolves meaning with dotted learning underline (no blue), starter inflected word resolves via dictionary without No meaning flash, and stale slow lookups do not overwrite newer tap',
      (tester) async {
        final progress = FakeProgressStore(language: Language.spanish);
        progress.addAddedWord(
          AddedWord(word: 'libro', meaning: 'book', addedAt: 1),
        );
        progress.put(
          WordRecord(w: 'tengo sed', primera: 0, ear: SkillRecord(etapa: 4)),
        );

        final abroCompleter = Completer<List<DictionaryMeaning>>();
        final lentoCompleter = Completer<List<DictionaryMeaning>>();
        final dict = _FakeWordDictionary(
          languageCode: 'es',
          pending: {'abro': abroCompleter, 'lento': lentoCompleter},
          entries: {
            'nuevo': [
              const DictionaryMeaning(headword: 'nuevo', meaning: 'new'),
            ],
          },
        );

        final course = _CourseWithRepaso(
          repaso: RepasoData(
            sentences: const [],
            words: [
              RepasoWord(
                word: 'nuevo',
                place: 'casa',
                scoring: RepasoScoring.cual,
                meaning: 'course new',
              ),
            ],
          ),
        );

        final services = _buildServices(
          progress: progress,
          course: course,
          dictionary: dict,
        );
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 1,
          title: 'Lectura',
          body: 'Abro libro tengo sed lento nuevo.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: book.id),
          ),
        );
        await settle(tester);

        // Verify underlines: only 'Abro' and 'lento' and 'nuevo' are neverHeard
        // (solid blue); 'libro' is dotted learning; 'tengo' and 'sed' are known.
        final canvas = _paintPageDecorations(tester);
        final blueArgbs = NocheColors.listening.toARGB32();
        final blueLines = canvas.lines
            .where((l) => l.argb == blueArgbs)
            .toList();
        // 'Abro' has 2 pieces (drop-cap 'A' + 'bro'), plus 'lento' + 'nuevo' = 4 solid lines.
        // Crucially 'libro', 'tengo', 'sed' must NOT have solid blue lines.
        expect(blueLines.length, 4);

        // Tap custom-added 'libro': immediately shows 'book'.
        await tester.tapAt(_centerOfRichTextSubstring(tester, 'libro'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        expect(find.text('book'), findsOneWidget);

        // Tap 'Abro' (pending dictionary lookup): must NOT flash "No meaning...".
        await tester.tapAt(_centerOfRichTextSubstring(tester, 'bro'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        expect(find.text(LibraryWording.wordNoMeaning), findsNothing);
        expect(
          find.byKey(const Key('reader-word-bubble-meaning')),
          findsNothing,
        );

        // Complete dictionary lookup for 'Abro'.
        abroCompleter.complete([
          const DictionaryMeaning(headword: 'abrir', meaning: 'to open'),
        ]);
        await tester.pump();
        await tester.pump();
        expect(find.text('abrir: to open'), findsOneWidget);

        // Tap slow word 'lento', then immediately tap 'nuevo' before 'lento' resolves.
        await tester.tapAt(_centerOfRichTextSubstring(tester, 'lento'));
        await tester.pump();
        await tester.tapAt(_centerOfRichTextSubstring(tester, 'nuevo'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        expect(find.text('course new'), findsOneWidget);

        // Resolving stale 'lento' must NOT overwrite 'course new'.
        lentoCompleter.complete([
          const DictionaryMeaning(headword: 'lento', meaning: 'slow'),
        ]);
        await tester.pump();
        expect(find.text('course new'), findsOneWidget);
        expect(find.text('slow'), findsNothing);
      },
    );

    testWidgets(
      'learning an unknown word via sheet updates the open bubble meaning immediately',
      (tester) async {
        final services = _buildServices();
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 1,
          title: 'Piedra',
          body: 'Veo roca grande.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: book.id),
          ),
        );
        await settle(tester);

        await tester.tapAt(_centerOfRichTextSubstring(tester, 'roca'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        expect(find.text(LibraryWording.wordNoMeaning), findsOneWidget);

        await tester.tap(find.byKey(const Key('reader-word-bubble-learn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('reader-learn-meaning-field')),
          'rock',
        );
        await tester.tap(find.byKey(const Key('reader-learn-meaning-submit')));
        await tester.pumpAndSettle();

        expect(find.text('rock'), findsOneWidget);
        expect(find.text(LibraryWording.wordNoMeaning), findsNothing);
      },
    );
  });

  group('Drop-cap integrity', () {
    testWidgets(
      'opening word Abro paints matching underlines on A and bro, highlights both on either tap, and bubble does not overlap drop-cap',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final dict = _FakeWordDictionary(
          entries: {
            'abro': [
              const DictionaryMeaning(headword: 'abrir', meaning: 'to open'),
            ],
            'la': [const DictionaryMeaning(headword: 'el', meaning: 'the')],
          },
        );
        final services = _buildServices(dictionary: dict);
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 1,
          title: 'Puerta',
          body: 'Abro la puerta grande de la casa amarilla todos los días.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: book.id),
          ),
        );
        await settle(tester);

        // Before tap: both drop-cap 'A' and tail 'bro' have solid blue underlines.
        final initialCanvas = _paintPageDecorations(tester);
        final blueRgb = NocheColors.listening.toARGB32() & 0x00FFFFFF;
        final blueLines = initialCanvas.lines
            .where((l) => (l.argb & 0x00FFFFFF) == blueRgb)
            .toList();
        expect(blueLines.length, greaterThanOrEqualTo(2));

        // Tap drop-cap 'A': highlights BOTH A and bro, bubble shows 'Abro' and does not overlap drop-cap.
        final dropCapTextFinder = find.descendant(
          of: find.byType(ReaderPageView),
          matching: find.text('A'),
        );
        expect(dropCapTextFinder, findsOneWidget);
        final dropCapRect = tester.getRect(dropCapTextFinder);

        await tester.tap(dropCapTextFinder);
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        await tester.pump();

        expect(
          find.byKey(const Key('reader-word-bubble-word')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('reader-word-bubble-word')))
              .data,
          'Abro',
        );
        expect(find.text('abrir: to open'), findsOneWidget);

        // Two highlight rrects: one for drop-cap 'A' and one for 'bro'.
        final selectedCanvasA = _paintPageDecorations(tester);
        final highlightRRectsA = selectedCanvasA.rrects
            .where((r) => (r.argb & 0x00FFFFFF) == blueRgb)
            .toList();
        expect(highlightRRectsA.length, 2);

        final bubbleRect = tester.getRect(
          find.byKey(const Key('reader-word-bubble-body')),
        );
        expect(bubbleRect.overlaps(dropCapRect), isFalse);

        // Dismiss, then tap 'bro' tail: also selects whole word 'Abro' and highlights both A and bro.
        await tester.tapAt(const Offset(200, 600));
        await tester.pumpAndSettle();

        await tester.tapAt(_centerOfRichTextSubstring(tester, 'bro'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        await tester.pump();

        expect(
          tester
              .widget<Text>(find.byKey(const Key('reader-word-bubble-word')))
              .data,
          'Abro',
        );
        final selectedCanvasBro = _paintPageDecorations(tester);
        final highlightRRectsBro = selectedCanvasBro.rrects
            .where((r) => (r.argb & 0x00FFFFFF) == blueRgb)
            .toList();
        expect(highlightRRectsBro.length, 2);

        final bubbleRectBro = tester.getRect(
          find.byKey(const Key('reader-word-bubble-body')),
        );
        expect(bubbleRectBro.overlaps(dropCapRect), isFalse);

        // Tap 'la' beside the drop-cap: bubble still never overlaps drop-cap.
        await tester.tapAt(_centerOfRichTextSubstring(tester, 'la'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        await tester.pump();
        final bubbleRectLa = tester.getRect(
          find.byKey(const Key('reader-word-bubble-body')),
        );
        expect(bubbleRectLa.overlaps(dropCapRect), isFalse);
      },
    );

    test('pagination skips drop-cap when beside width would split inside opening word', () {
      const doc = ReaderDocument(
        id: 'b1',
        title: '',
        hasAudio: false,
        chapters: [
          ReaderChapterDoc(
            title: '',
            paragraphs: [
              ReaderParagraph([
                ReaderSentence(
                  id: 's0',
                  text: 'Supercalifragilisticexpialidocious palabra.',
                ),
              ]),
            ],
          ),
        ],
      );
      final pages = paginateDocument(
        doc: doc,
        contentWidth: 160,
        contentHeight: 500,
        settings: const ReaderSettings(step: 7),
        language: Language.spanish,
        textScaler: TextScaler.noScaling,
      );
      expect(pages, isNotEmpty);
      expect(pages.first.slices.first.hasDropCap, isFalse);
    });
  });

  group(
    'Reader defaults, font previews, resize dismissal & Aa sheet cleanup',
    () {
      testWidgets(
        'fresh TextReader defaults to Step 4 of 7 and renders 3 distinct font previews',
        (tester) async {
          final services = _buildServices();
          final store = ReadingStore(services.storage(ReadingStore.space));
          final book = await store.add(
            now: 1,
            title: 'Prueba',
            body: 'Hola mundo.',
            generated: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(services: services, id: book.id),
            ),
          );
          await settle(tester);

          await tester.tap(find.byKey(const Key('reader-aa-button')));
          await tester.pumpAndSettle();

          expect(find.text('Step 4 of 7'), findsOneWidget);

          final agFinder = find.descendant(
            of: find.byKey(const Key('reader-font-group')),
            matching: find.text('Ag'),
          );
          expect(agFinder, findsNWidgets(3));
          final styles = agFinder
              .evaluate()
              .map((e) => (e.widget as Text).style!)
              .toList();
          final families = styles.map((s) => s.fontFamily).toSet();
          expect(families.length, 3);

          // Verify distinct rendered widths across the 3 bundled fonts.
          final widths = [
            for (final style in styles)
              (TextPainter(
                text: TextSpan(text: 'Ag', style: style),
                textDirection: TextDirection.ltr,
              )..layout()).width,
          ];
          expect(widths.toSet().length, greaterThanOrEqualTo(2));
        },
      );

      testWidgets(
        'resizing viewport between 1280x800 and 390x844 dismisses open definition popup immediately',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(1280, 800);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final services = _buildServices(
            dictionary: _FakeWordDictionary(
              entries: {
                'hola': [
                  const DictionaryMeaning(headword: 'hola', meaning: 'hello'),
                ],
              },
            ),
          );
          final store = ReadingStore(services.storage(ReadingStore.space));
          final book = await store.add(
            now: 1,
            title: 'Prueba',
            body: 'Hola amigo.',
            generated: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(services: services, id: book.id),
            ),
          );
          await settle(tester);

          await tester.tapAt(_centerOfRichTextSubstring(tester, 'amigo'));
          await tester.pump();
          await tester.pump(NocheMotion.quick);
          expect(find.byType(ReaderWordBubble), findsOneWidget);

          // Resize to phone.
          tester.view.physicalSize = const Size(390, 844);
          await tester.pump();
          expect(find.byType(ReaderWordBubble), findsNothing);
          await tester.pumpAndSettle();

          // Re-open on phone, resize back to desktop.
          await tester.tapAt(_centerOfRichTextSubstring(tester, 'amigo'));
          await tester.pump();
          await tester.pump(NocheMotion.quick);
          expect(find.byType(ReaderWordBubble), findsOneWidget);

          tester.view.physicalSize = const Size(1280, 800);
          await tester.pump();
          expect(find.byType(ReaderWordBubble), findsNothing);
        },
      );

      testWidgets(
        'leaving TextReader via back button and via unmount closes open Aa sheet cleanly',
        (tester) async {
          final nav = FakeNavigator();
          final services = _buildServices(nav: nav);
          final store = ReadingStore(services.storage(ReadingStore.space));
          final book = await store.add(
            now: 1,
            title: 'Prueba',
            body: 'Hola mundo.',
            generated: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(services: services, id: book.id),
            ),
          );
          await settle(tester);

          // 1. Open Aa sheet, then invoke close/back on TextReader -> closes sheet and leaves.
          await tester.tap(find.byKey(const Key('reader-aa-button')));
          await tester.pumpAndSettle();
          expect(find.byType(ReaderSettingsSheet), findsOneWidget);

          tester
              .widget<Pressable>(find.byKey(const Key('reader-close-button')))
              .onPressed!();
          await tester.pumpAndSettle();
          expect(find.byType(ReaderSettingsSheet), findsNothing);
          expect(nav.backs, 1);

          // 2. Re-pump TextReader, open Aa sheet, then unmount TextReader directly.
          await tester.pumpWidget(
            MaterialApp(
              home: TextReader(
                key: const ValueKey('reader-2'),
                services: services,
                id: book.id,
              ),
            ),
          );
          await settle(tester);

          await tester.tap(find.byKey(const Key('reader-aa-button')));
          await tester.pumpAndSettle();
          expect(find.byType(ReaderSettingsSheet), findsOneWidget);

          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(ReaderSettingsSheet), findsNothing);
        },
      );
    },
  );

  group('Biblioteca shelf polish', () {
    testWidgets(
      'does not flash "No books on your shelf yet." while BookFileStore is loading',
      (tester) async {
        final innerFiles = FakeBookFileStore();
        final gate = Completer<void>();
        final gatedFiles = _GatedBookFileStore(innerFiles, gate);
        final services = _buildServices(bookFiles: gatedFiles);
        final store = ReadingStore(
          services.storage(ReadingStore.space),
          bookFiles: innerFiles,
        );
        await store.add(
          now: 100,
          title: 'Libro guardado',
          body: 'Un texto largo.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ReadingHome(
              services: services,
              generator: StoryGenerator(const []),
            ),
          ),
        );
        // Initial frame while loadTexts() is still blocked on gate:
        await tester.pump();
        expect(find.text(LibraryWording.emptyShelfBooks), findsNothing);

        // Complete loading and verify book appears without ever showing empty message.
        gate.complete();
        await settle(tester);
        expect(find.text(LibraryWording.emptyShelfBooks), findsNothing);
        expect(find.text('Libro guardado'), findsOneWidget);
      },
    );

    testWidgets(
      'all LibraryShelfPlank widgets have symmetric 16px horizontal margins at 390x844',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final services = _buildServices();
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 100,
          title: 'Libro',
          body: 'La casa.',
          generated: false,
        );
        await store.savePlace(
          book.id,
          const ReadingPlace(page: 0, openedAt: 200, totalPages: 2),
        );

        final videoData = LibraryVideoShelfData(
          hasSaved: false,
          cards: [
            LibraryVideoCard(
              id: 'p1',
              kind: LibraryVideoKind.playlist,
              title: 'Mexico A1',
              suggested: true,
              cefrLevel: 'A1',
              accent: 'Mexico (Guanajuato)',
              videoCount: 5,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ReadingHome(
              services: services,
              generator: StoryGenerator(const []),
              videoShelf: videoData,
            ),
          ),
        );
        await settle(tester);

        final planks = find.byType(LibraryShelfPlank);
        expect(planks, findsNWidgets(4));
        for (final element in planks.evaluate()) {
          final col = find.descendant(
            of: find.byWidget(element.widget),
            matching: find.byType(Column),
          );
          final rect = tester.getRect(col.first);
          expect(rect.left, 16.0);
          expect(390.0 - rect.right, 16.0);
        }
      },
    );

    testWidgets(
      'Continue reading scrolls with content without clipping VIDEOS thumbnails at 390x844 and 1280x800',
      (tester) async {
        for (final size in const [Size(390, 844), Size(1280, 800)]) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;

          final services = _buildServices();
          final store = ReadingStore(services.storage(ReadingStore.space));
          final book = await store.add(
            now: 100,
            title: 'Libro activo',
            body: 'Una oración corta.',
            generated: false,
          );
          await store.savePlace(
            book.id,
            const ReadingPlace(page: 0, openedAt: 200, totalPages: 1),
          );
          final videoData = LibraryVideoShelfData(
            hasSaved: false,
            cards: [
              LibraryVideoCard(
                id: 'v1',
                kind: LibraryVideoKind.playlist,
                title: 'Guanajuato',
                suggested: true,
                cefrLevel: 'A1',
                accent: 'Mexico (Guanajuato)',
                videoCount: 4,
              ),
            ],
          );

          await tester.pumpWidget(
            MaterialApp(
              home: ReadingHome(
                services: services,
                generator: StoryGenerator(const []),
                videoShelf: videoData,
              ),
            ),
          );
          await settle(tester);

          final continueFinder = find.text(LibraryWording.continueReading);
          final videoCardFinder = find.byKey(
            const ValueKey('library-video:v1'),
          );
          expect(continueFinder, findsOneWidget);
          expect(videoCardFinder, findsOneWidget);

          await tester.ensureVisible(videoCardFinder);
          await tester.pumpAndSettle();

          final continueRect = tester.getRect(continueFinder);
          final videoRect = tester.getRect(videoCardFinder);
          expect(continueRect.overlaps(videoRect), isFalse);
          expect(videoRect.bottom, lessThanOrEqualTo(size.height));
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'unopened books stay off KEEP READING, opened 1-page books show 0.5 progress, and finished books leave KEEP READING with Read badge',
      (tester) async {
        final services = _buildServices();
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 100,
          title: 'Corto',
          body: 'Una página.',
          generated: false,
        );

        // Unopened: not in KEEP READING.
        await tester.pumpWidget(
          MaterialApp(
            home: ReadingHome(
              services: services,
              generator: StoryGenerator(const []),
            ),
          ),
        );
        await settle(tester);
        expect(find.text(LibraryWording.continueReading), findsNothing);

        // Opened 1-page book: appears in KEEP READING with 0.5 progress.
        await store.savePlace(
          book.id,
          const ReadingPlace(page: 0, openedAt: 200, totalPages: 1),
        );
        await tester.pump();
        await settle(tester);
        expect(find.text(LibraryWording.continueReading), findsOneWidget);
        final bar = tester.widget<NocheProgressBar>(
          find.byType(NocheProgressBar),
        );
        expect(bar.value, 0.5);

        // Finished: leaves KEEP READING and shows Read ✓ badge.
        await store.savePlace(
          book.id,
          const ReadingPlace(
            page: 0,
            openedAt: 200,
            totalPages: 1,
            finished: true,
          ),
        );
        await tester.pump();
        await settle(tester);
        expect(find.text(LibraryWording.continueReading), findsNothing);
        expect(
          find.byKey(ValueKey('library-read-badge:${book.id}')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'VIDEOS shelf regional subtitle uses maxLines: 2 without single-line truncation at 1280x800',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final services = _buildServices();
        const subtitle = 'Playlist · Level A1 · Mexico (Guanajuato)';
        final videoData = LibraryVideoShelfData(
          hasSaved: false,
          cards: [
            LibraryVideoCard(
              id: 'gto',
              kind: LibraryVideoKind.playlist,
              title: 'Caminando por Guanajuato',
              suggested: true,
              cefrLevel: 'A1',
              accent: 'Mexico (Guanajuato)',
              videoCount: 6,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ReadingHome(
              services: services,
              generator: StoryGenerator(const []),
              videoShelf: videoData,
            ),
          ),
        );
        await settle(tester);

        final textWidget = tester.widget<Text>(find.text(subtitle));
        expect(textWidget.maxLines, 2);
        final tp = TextPainter(
          text: TextSpan(text: subtitle, style: textWidget.style),
          textDirection: TextDirection.ltr,
          maxLines: 2,
        )..layout(maxWidth: 213);
        expect(tp.didExceedMaxLines, isFalse);
      },
    );
  });
}
