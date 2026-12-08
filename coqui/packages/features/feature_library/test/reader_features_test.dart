import 'dart:async';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_page.dart';
import 'package:feature_library/src/reader_word_keeper.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show TestCourse, TimedClips, line, settle;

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

class _CourseWithClips extends FakeCourseCatalog {
  _CourseWithClips({required Map<String, ClipInfo> clips, super.repaso})
    : _extraClips = clips;

  final Map<String, ClipInfo> _extraClips;

  @override
  ClipInfo? clip(String id) => _extraClips[id] ?? super.clip(id);
}

class _CourseWithRepaso extends TestCourse implements RepasoCatalog {
  _CourseWithRepaso({
    super.books,
    super.stories,
    super.recorded,
    this.repaso,
    this.extraClips = const {},
  });

  @override
  final RepasoData? repaso;
  final Map<String, ClipInfo> extraClips;

  @override
  ClipInfo? clip(String id) => extraClips[id] ?? super.clip(id);
}

class _ConfigurableClips extends TimedClips implements VariableSpeedClipPlayer {
  _ConfigurableClips({
    this.missingPreload = const {},
    this.falseOnPlay = const {},
    this.throwOnPlay = const {},
    this.preloadGate,
    this.playGate,
  }) : super(length: const Duration(milliseconds: 100));

  final Set<String> missingPreload;
  final Set<String> falseOnPlay;
  final Set<String> throwOnPlay;
  final Completer<void>? preloadGate;
  final Completer<void>? playGate;

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    if (preloadGate != null && !preloadGate!.isCompleted) {
      await preloadGate!.future;
    }
    final baseMissing = await super.preload(clipIds);
    return [
      ...baseMissing,
      for (final id in clipIds)
        if (missingPreload.contains(id) && !baseMissing.contains(id)) id,
    ];
  }

  @override
  Future<bool> playAtRate(
    String clipId, {
    double rate = 1.0,
    Duration? limit,
  }) async {
    if (throwOnPlay.contains(clipId)) {
      played.add(clipId);
      throw StateError('audio error on $clipId');
    }
    if (falseOnPlay.contains(clipId)) {
      played.add(clipId);
      return false;
    }
    if (playGate != null && !playGate!.isCompleted) {
      played.add(clipId);
      await playGate!.future;
      return true;
    }
    return super.play(clipId, limit: limit);
  }
}

void _view(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Offset _centerOfWord(WidgetTester tester, String word) {
  final para = tester.renderObject(
    find.textContaining(word, findRichText: true).first,
  ) as RenderParagraph;
  final plain = para.text.toPlainText();
  final idx = plain.indexOf(word);
  expect(idx, greaterThanOrEqualTo(0), reason: 'word "$word" not found');
  final boxes = para.getBoxesForSelection(
    TextSelection(baseOffset: idx, extentOffset: idx + word.length),
  );
  expect(boxes, isNotEmpty, reason: 'no box for "$word"');
  return para.localToGlobal(boxes.first.toRect().center);
}

void main() {
  setUpAll(_loadNocheFonts);

  group('Learn this word in TextReader', () {
    testWidgets(
      'known-meaning word adds on one tap with single sentence and updates bubble without replaying audio',
      (tester) async {
        _view(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final course = _CourseWithClips(
          clips: {
            'solo-casa': ClipInfo(
              id: 'solo-casa',
              who: 'narr',
              text: 'casa',
              startMs: 0,
              endMs: 400,
              url: 'audio/solo-casa.mp3',
            ),
          },
          repaso: RepasoData(
            sentences: const [],
            words: [
              RepasoWord(
                word: 'casa',
                place: 'frente',
                scoring: RepasoScoring.cual,
                solo: 'solo-casa',
                meaning: 'house',
              ),
              RepasoWord(
                word: 'sol',
                place: 'frente',
                scoring: RepasoScoring.cual,
                solo: 'solo-sol',
                meaning: 'sun',
              ),
              RepasoWord(
                word: 'agua',
                place: 'frente',
                scoring: RepasoScoring.cual,
                meaning: 'water',
              ),
            ],
          ),
        );
        final clips = TimedClips(length: const Duration(milliseconds: 50));
        final services = fakeServices(
          course: course,
          progress: progress,
          clips: clips,
          clock: clock,
        );
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 1,
          title: 'Mi cuento',
          body: 'La casa es azul. El sol brilla.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: book.id),
          ),
        );
        await settle(tester);

        await tester.tapAt(_centerOfWord(tester, 'casa'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(NocheMotion.quick);
        await settle(tester);

        expect(find.byType(ReaderWordBubble), findsOneWidget);
        expect(clips.played, ['solo-casa']);
        expect(
          find.byKey(const Key('reader-word-bubble-learn')),
          findsOneWidget,
        );
        final minutesBeforeLearn = progress.minutes;

        await tester.tap(find.byKey(const Key('reader-word-bubble-learn')));
        await settle(tester);

        // Bubble stays open, switches to kept status, and did not replay audio.
        expect(find.byType(ReaderWordBubble), findsOneWidget);
        expect(clips.played, ['solo-casa']);
        expect(find.byKey(const Key('reader-word-bubble-learn')), findsNothing);
        expect(
          find.byKey(const Key('reader-word-bubble-kept')),
          findsOneWidget,
        );
        expect(find.text(LibraryWording.inRepaso), findsOneWidget);

        final added = progress.addedWord('casa');
        expect(added, isNotNull);
        expect(added!.sentence, 'La casa es azul.');
        expect(added.source, AddedWordSource.text);
        expect(added.sourceTitle, 'Mi cuento');
        expect(progress.minutes, minutesBeforeLearn);

        // Unrecorded known-meaning word tapped next comes back today immediately.
        await tester.tapAt(_centerOfWord(tester, 'sol'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        await settle(tester);
        final minutesBeforeSolLearn = progress.minutes;
        await tester.tap(find.byKey(const Key('reader-word-bubble-learn')));
        await settle(tester);
        expect(
          find.byKey(const Key('reader-word-bubble-kept')),
          findsOneWidget,
        );
        expect(find.text(LibraryWording.inRepasoToday), findsOneWidget);
        expect(progress.addedWord('sol')?.sentence, 'El sol brilla.');
        expect(progress.minutes, minutesBeforeSolLearn);
      },
    );

    testWidgets(
      'unknown-meaning word opens meaning sheet, validates empty input, and adds typed meaning + single sentence',
      (tester) async {
        _view(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final course = FakeCourseCatalog(
          repaso: RepasoData(sentences: const [], words: const []),
        );
        final services = fakeServices(
          course: course,
          progress: progress,
          clock: clock,
        );
        final store = ReadingStore(services.storage(ReadingStore.space));
        final book = await store.add(
          now: 1,
          title: 'Cuento',
          body: 'Primero caminamos. Montaña alta se ve lejos.',
          generated: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: book.id),
          ),
        );
        await settle(tester);

        await tester.tapAt(_centerOfWord(tester, 'Montaña'));
        await tester.pump();
        await tester.pump(NocheMotion.quick);
        await settle(tester);

        await tester.tap(find.byKey(const Key('reader-word-bubble-learn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('reader-learn-meaning-field')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('reader-learn-meaning-submit')));
        await settle(tester);
        expect(find.text(LibraryWording.needMeaning), findsOneWidget);
        expect(progress.addedWords, isEmpty);

        await tester.enterText(
          find.byKey(const Key('reader-learn-meaning-field')),
          'mountain',
        );
        await tester.tap(find.byKey(const Key('reader-learn-meaning-submit')));
        await tester.pumpAndSettle();

        final added = progress.addedWord('montaña');
        expect(added, isNotNull);
        expect(added!.word, 'montaña');
        expect(added.meaning, 'mountain');
        expect(added.sentence, 'Montaña alta se ve lejos.');
        expect(added.source, AddedWordSource.text);
        expect(added.sourceTitle, 'Cuento');
      },
    );
  });

  group('Silent reading minutes', () {
    testWidgets(
      'counts silent reading minutes, caps idle time per page, pauses on background, and excludes Fin/preload/muted time',
      (tester) async {
        _view(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final preloadGate = Completer<void>();
        final clips = _ConfigurableClips(preloadGate: preloadGate);
        final course = _CourseWithRepaso(
          books: {
            'timed': Book(
              id: 'timed',
              title: 'Tiempo',
              readable: true,
              pages: [
                BookPage(image: 'img/1.png', clips: ['c1']),
              ],
            ),
          },
          stories: {
            'timed': {
              'title': 'Tiempo',
              'clips': {'c1': line('narr', 'Hola amigo.')},
            },
          },
          recorded: {'c1'},
        );
        final nav = FakeNavigator();
        final services = fakeServices(
          course: course,
          progress: progress,
          clips: clips,
          clock: clock,
          nav: nav,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: 'timed'),
          ),
        );
        await settle(tester);

        // 1. Idle for 5 minutes on page 1 -> capped at TextReader.silentPageIdleCapMs (2 min).
        clock.advance(const Duration(minutes: 5));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await settle(tester);
        expect(
          progress.minutes,
          closeTo(TextReader.silentPageIdleCapMs / 6e4, 1e-9),
        );
        expect(progress.streak, 0);

        // 2. Time spent while backgrounded does not count.
        clock.advance(const Duration(minutes: 4));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        expect(
          progress.minutes,
          closeTo(TextReader.silentPageIdleCapMs / 6e4, 1e-9),
        );

        // 3. Read silently for 30s, then start Listen while preload stalls for 45s.
        clock.advance(const Duration(seconds: 30));
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pump();
        expect(progress.minutes, closeTo(2.5, 1e-9));
        expect(progress.streak, 0);

        clock.advance(const Duration(seconds: 45)); // preload delay -> 0 min
        preloadGate.complete();
        await tester.pump();
        clock.advance(const Duration(seconds: 15)); // actual audio -> +0.25 min
        await tester.pump(const Duration(milliseconds: 150));
        await settle(tester);
        expect(progress.minutes, closeTo(2.75, 1e-9));
        expect(progress.streak, 0);

        // 4. Muted audio for 20s logs 0 minutes; Fin page time logs 0 minutes.
        clips.muted = true;
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pump();
        clock.advance(const Duration(seconds: 20));
        await tester.pump(const Duration(milliseconds: 150));
        await settle(tester);
        expect(progress.minutes, closeTo(2.75, 1e-9));

        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);
        clock.advance(const Duration(minutes: 3));
        await tester.tap(find.byKey(const Key('reader-fin-library')));
        await settle(tester);
        expect(progress.minutes, closeTo(2.75, 1e-9));
        expect(progress.streak, 0);
        expect(nav.backs, 0);
        expect(nav.routes, [const TabRoute('library')]);
      },
    );

    testWidgets(
      'silent reading, Listen narration, and tapped word clip add daily and total minutes without marking a streak day',
      (tester) async {
        _view(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final clips = _ConfigurableClips();
        final course = _CourseWithRepaso(
          books: {
            'minutes-only': Book(
              id: 'minutes-only',
              title: 'Minutos',
              readable: true,
              pages: [
                BookPage(image: 'img/1.png', clips: ['c1']),
              ],
            ),
          },
          stories: {
            'minutes-only': {
              'title': 'Minutos',
              'clips': {'c1': line('narr', 'La casa azul.')},
            },
          },
          recorded: {'c1'},
          extraClips: {
            'solo-casa': ClipInfo(
              id: 'solo-casa',
              who: 'narr',
              text: 'casa',
              startMs: 0,
              endMs: 400,
              url: 'audio/solo-casa.mp3',
            ),
          },
          repaso: RepasoData(
            sentences: const [],
            words: [
              RepasoWord(
                word: 'casa',
                place: 'casa',
                scoring: RepasoScoring.cual,
                solo: 'solo-casa',
                meaning: 'house',
              ),
            ],
          ),
        );
        final services = fakeServices(
          course: course,
          progress: progress,
          clips: clips,
          clock: clock,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: 'minutes-only'),
          ),
        );
        await settle(tester);

        final today = DateTime.fromMillisecondsSinceEpoch(clock.now);

        // 1. Silent reading for 30s -> +0.5 min, streak remains 0.
        clock.advance(const Duration(seconds: 30));
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pump();
        expect(progress.minutes, closeTo(0.5, 1e-9));
        expect(progress.minutesOn(today), closeTo(0.5, 1e-9));
        expect(progress.streak, 0);

        // 2. Listen narration playback for 15s -> +0.25 min (0.75 min total), streak remains 0.
        clock.advance(const Duration(seconds: 15));
        await tester.pump(const Duration(milliseconds: 150));
        await settle(tester);
        expect(clips.played, ['c1']);
        expect(progress.minutes, closeTo(0.75, 1e-9));
        expect(progress.minutesOn(today), closeTo(0.75, 1e-9));
        expect(progress.streak, 0);

        // 3. Tapping a recorded word plays its clip (6s) and closes reader -> +0.1 min (0.85 min total), streak remains 0.
        await tester.tapAt(_centerOfWord(tester, 'casa'));
        await tester.pump();
        clock.advance(const Duration(seconds: 6));
        await tester.pump(const Duration(milliseconds: 150));
        await settle(tester);
        expect(clips.played, ['c1', 'solo-casa']);

        await tester.tap(find.byKey(const Key('reader-close-button')));
        await settle(tester);
        expect(progress.minutes, closeTo(0.85, 1e-9));
        expect(progress.minutesOn(today), closeTo(0.85, 1e-9));
        expect(progress.streak, 0);
      },
    );
  });

  group('Listen error resilience', () {
    testWidgets(
      'continues past missing preload, false playAtRate, and thrown exception without crediting failed sentences, while Pause stops',
      (tester) async {
        _view(tester);
        final progress = FakeProgressStore();
        final playGate = Completer<void>();
        final clips = _ConfigurableClips(
          missingPreload: {'c1'},
          falseOnPlay: {'c2'},
          throwOnPlay: {'c3'},
          playGate: playGate,
        );
        final course = TestCourse(
          books: {
            'resilient': Book(
              id: 'resilient',
              title: 'Audio',
              readable: true,
              pages: [
                BookPage(image: 'img/1.png', clips: ['c1', 'c2', 'c3', 'c4']),
              ],
            ),
          },
          stories: {
            'resilient': {
              'title': 'Audio',
              'clips': {
                'c1': line('narr', 'casa.'),
                'c2': line('narr', 'sol.'),
                'c3': line('narr', 'mesa.'),
                'c4': line('narr', 'agua.'),
              },
            },
          },
          recorded: {'c1', 'c2', 'c3', 'c4'},
        );
        final services = fakeServices(
          course: course,
          progress: progress,
          clips: clips,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: 'resilient'),
          ),
        );
        await settle(tester);

        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pump();

        // c1 skipped in preload, c2 returned false, c3 threw, c4 started & waiting on playGate.
        expect(clips.played, ['c2', 'c3', 'c4']);
        expect(progress.word('casa'), isNull);
        expect(progress.word('sol'), isNull);
        expect(progress.word('mesa'), isNull);

        // Pause while c4 is mid-play -> stops immediately without crediting c4.
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        playGate.complete();
        await settle(tester);
        expect(progress.word('agua'), isNull);
        expect(
          find.bySemanticsLabel(NocheA11y.label(NocheA11y.listen)),
          findsOneWidget,
        );
      },
    );
  });

  group('ReaderWordBubble learn pill palette', () {
    testWidgets(
      'uses inverted bubble palette (never NocheColors.next) across Night, Sepia, and Day',
      (tester) async {
        _view(tester);
        for (final theme in ReaderPageTheme.values) {
          final palette = ReaderPalette.of(theme);
          await tester.pumpWidget(
            MaterialApp(
              home: Stack(
                children: [
                  ReaderWordBubble(
                    selected: const SelectedWord(
                      chapterIndex: 0,
                      paragraphIndex: 0,
                      charOffset: 3,
                      token: 'casa',
                      rectInViewport: Rect.fromLTWH(40, 120, 48, 24),
                      clipId: null,
                      meaning: 'house',
                      sentence: 'La casa.',
                      opensSentence: false,
                    ),
                    viewportSize: const Size(390, 844),
                    settings: ReaderSettings(page: theme),
                    palette: palette,
                    language: Language.spanish,
                    onTap: () {},
                    keepState: ReaderKeepState.notKept,
                    onLearnWord: () {},
                    positioned: false,
                  ),
                ],
              ),
            ),
          );
          await tester.pump();

          final buttonFinder = find.byKey(
            const Key('reader-word-bubble-learn'),
          );
          final pillBox = tester.widget<Container>(
            find.descendant(of: buttonFinder, matching: find.byType(Container)),
          );
          final decoration = pillBox.decoration! as BoxDecoration;
          expect(
            decoration.color,
            palette.bubbleText,
            reason: '$theme fill should match bubbleText',
          );
          expect(decoration.color, isNot(NocheColors.next));

          final pillText = tester.widget<Text>(
            find.descendant(of: buttonFinder, matching: find.byType(Text)),
          );
          expect(
            pillText.style?.color,
            palette.bubbleFill,
            reason: '$theme label should match bubbleFill',
          );
        }
      },
    );
  });

  group('Read again audio reset', () {
    testWidgets(
      'Listen and Repeat sentence start from the first sentence after tapping Read again on Fin',
      (tester) async {
        _view(tester);
        final clips = _ConfigurableClips();
        final course = TestCourse(
          books: {
            'again': Book(
              id: 'again',
              title: 'Otra vez',
              readable: true,
              pages: [
                BookPage(image: 'img/1.png', clips: ['c1', 'c2']),
              ],
            ),
          },
          stories: {
            'again': {
              'title': 'Otra vez',
              'clips': {
                'c1': line('narr', 'Casa.'),
                'c2': line('narr', 'Luna.'),
              },
            },
          },
          recorded: {'c1', 'c2'},
        );
        final services = fakeServices(course: course, clips: clips);

        await tester.pumpWidget(
          MaterialApp(
            home: TextReader(services: services, id: 'again'),
          ),
        );
        await settle(tester);

        // Listen through the entire book so _lastSentenceId points to the last sentence (c2).
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pumpAndSettle();
        expect(clips.played, ['c1', 'c2']);
        clips.played.clear();

        // Advance to Fin and tap Read again.
        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        expect(find.byKey(const Key('reader-fin-title')), findsOneWidget);

        await tester.tap(find.byKey(const Key('reader-fin-again')));
        await settle(tester);

        // Repeat sentence should play the first sentence (c1), not the last (c2).
        await tester.tap(
          find.bySemanticsLabel(NocheA11y.label(NocheA11y.sentenceAgain)),
        );
        await tester.pumpAndSettle();
        expect(clips.played, ['c1']);
        clips.played.clear();

        // Listen through again to set _lastSentenceId back to c2, advance to Fin, Read again,
        // and verify Listen also restarts from the first sentence (c1, c2).
        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pumpAndSettle();
        expect(clips.played, ['c1', 'c2']);
        clips.played.clear();

        await tester.tap(find.byKey(const Key('reader-next-page')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('reader-fin-again')));
        await settle(tester);

        await tester.tap(find.byKey(const Key('reader-play-disc')));
        await tester.pumpAndSettle();
        expect(clips.played, ['c1', 'c2']);
      },
    );
  });
}
