import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/feature_review.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/repaso_layout.dart';
import 'package:feature_review/src/ui/repaso_screen.dart';
import 'package:feature_review/src/wording.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repaso_fixes_test.dart' show shotOf;
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

class _PictureCourse extends RepasoTestCourse implements WordPictureCatalog {
  _PictureCourse(this.wordPictureIndex);

  @override
  final WordPictureIndex wordPictureIndex;
}

class _HeldPicture extends ImageProvider<_HeldPicture> {
  final frame = _HeldFrame();

  @override
  Future<_HeldPicture> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _HeldPicture key,
    ImageDecoderCallback decode,
  ) => frame;
}

class _HeldFrame extends ImageStreamCompleter {
  void failDecode() =>
      reportError(exception: StateError('image failed to decode'));

  void resolveFrame(ui.Image image) => setImage(ImageInfo(image: image));

  ui.Image resolveImage({int width = 128, int height = 128}) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(NocheColors.right, BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    resolveFrame(image);
    return image;
  }
}

String _path(String name) => 'word_assets/$name.png';

final _historia = '${repoRoot.path}/historia';
final _pictureIndexJson = jsonDecode(
  File('$_historia/$wordPictureIndexPath').readAsStringSync(),
) as Map<String, dynamic>;

Future<ui.Image> _decodeWordPicture(String path) async {
  final bytes = File('$_historia/libros/$path').readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

CualItem _pictureItem(Screen screen, {String suffix = ''}) {
  const word = 'puerta';
  final yes = _path('door$suffix');
  final no = _path('window$suffix');
  return CualItem(
    word: word,
    pair: screen.services.course.pairFor(word)!,
    line: RepasoPairLine(clip: 'cue$suffix', text: 'Es la puerta.'),
    rightPanel: 0,
    asset: WordPictureAsset(word: word, yesAsset: yes, noAsset: no),
  );
}

void main() {
  test(
    'the production module wires the 65 exact validated word-asset paths',
    () async {
      final index = WordPictureIndex.fromJson(_pictureIndexJson);
      final entries = _pictureIndexJson['palabras'] as List;
      final expected = <String, String>{
        for (final entry in entries.cast<Map<String, dynamic>>())
          if (entry['picturable'] == true && entry['img'] is String)
            entry['w'] as String: entry['img'] as String,
      };
      expect(expected, hasLength(65));
      final screen =
          const ReviewModule().screenFor(
                const ReviewRoute(),
                fakeServices(course: _PictureCourse(index)),
              )!
              as RepasoScreen;
      expect(
        screen.wordAssets.map(
          (word, image) => MapEntry(word, image.singleAsset),
        ),
        expected,
      );
      for (final entry in expected.entries) {
        final asset = screen.wordAssets[entry.key]!;
        expect(asset.word, entry.key);
        expect(WordPictureEntry.isValidAssetPath(entry.value), isTrue);
        expect(screen.imageUrl(entry.value), 'libros/${entry.value}?v=39');
        final frame = await _decodeWordPicture(entry.value);
        try {
          expect((frame.width, frame.height), (128, 128));
        } finally {
          frame.dispose();
        }
      }
    },
  );

  for (final rightPanel in [0, 1]) {
    testWidgets(
      'Cual reveals both indexed PNGs together with mesa in slot $rightPanel',
      (t) async {
        final index = WordPictureIndex.fromJson(_pictureIndexJson);
        final mesa = index.entryFor('mesa')!.picturePath!;
        final silla = index.entryFor('silla')!.picturePath!;
        final paths = rightPanel == 0 ? [mesa, silla] : [silla, mesa];
        final providers = {for (final path in paths) path: _HeldPicture()};
        final frames = (await t.runAsync(() async {
          return {
            for (final path in paths) path: await _decodeWordPicture(path),
          };
        }))!;
        for (final image in frames.values) {
          addTearDown(image.dispose);
        }

        final screen = Screen(t);
        await screen.open(
          imageProvider: (url) => providers.entries
              .singleWhere((entry) => defaultBookImageUrl(entry.key) == url)
              .value,
        );
        final item = CualItem(
          word: 'mesa',
          pair: screen.services.course.pairFor('mesa')!,
          line: realRepaso.word('mesa')!.pairLines.first,
          rightPanel: rightPanel,
          asset: WordPictureAsset(word: 'mesa', yesAsset: mesa, noAsset: silla),
        );
        screen.s.queue = [QueueEntry.scored(item)];
        await t.tap(find.byKey(const Key('review-start-disc')));
        await screen.settle();
        final cards = find.byType(NochePictureChoice);
        final images = find.descendant(
          of: cards,
          matching: find.byType(RawImage),
        );
        expect(cards, findsNWidgets(2));
        expect(images, findsNothing);
        final slots = [t.getRect(cards.first), t.getRect(cards.last)];

        providers[paths.first]!.frame.resolveFrame(
          frames[paths.first]!.clone(),
        );
        await screen.settle();
        expect(cards, findsNWidgets(2));
        expect(images, findsNothing, reason: 'one frame must stay hidden');
        expect(screen.clips.plays, isEmpty);
        expect(screen.s.yourTurn, isFalse);

        providers[paths.last]!.frame.resolveFrame(frames[paths.last]!.clone());
        await screen.settle();
        expect([t.getRect(cards.first), t.getRect(cards.last)], slots);
        expect(screen.s.answers, isEmpty);
        for (final (i, path) in paths.indexed) {
          final book = find.descendant(
            of: cards.at(i),
            matching: find.byType(BookImage),
          );
          expect(t.widget<BookImage>(book).provider, same(providers[path]));
          final raw = find.descendant(
            of: book,
            matching: find.byType(RawImage),
          );
          expect(
            t.widget<RawImage>(raw).image?.isCloneOf(frames[path]!),
            isTrue,
          );
        }

        await screen.vt.runUntil(() => screen.s.yourTurn);
        await screen.settle();
        await screen.down(cards.at(rightPanel));
        expect(screen.s.answers.single.ok, isTrue);
      },
    );
  }

  testWidgets(
    'desktop Cual shows rounded pictures during read-in and takes a late first tap',
    (t) async {
      final screen = Screen(t, reduceMotion: false);
      final picture = _HeldPicture();
      await screen.open(w: 1280, h: 800, dpr: 1, bookPicture: picture);
      final item = _pictureItem(screen);
      screen.s.queue = [QueueEntry.scored(item)];
      screen.s.makeDots(1);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byKey(const Key('review-start-disc')));
      await screen.vt.settle();
      await t.pump();
      final cards = find.byType(NochePictureChoice);
      expect(cards, findsNWidgets(2));
      final left = t.getRect(cards.first);
      final right = t.getRect(cards.last);
      expect(left.size, right.size);
      expect(left.width, greaterThan(300));
      expect(left.width, left.height);
      expect(left.top, right.top);
      expect(right.left - left.right, closeTo(repasoGap, .01));
      final clip = find
          .ancestor(of: cards.first, matching: find.byType(ClipPath))
          .first;
      final path = t.widget<ClipPath>(clip).clipper!.getClip(left.size);
      expect(path.contains(const Offset(1, 1)), isFalse);
      expect(path.contains(const Offset(NocheSize.cardRadius, 1)), isTrue);
      expect(path.contains(Offset(-2, left.height / 2)), isTrue);
      final row = find.byKey(const ValueKey('review_item_row_2'));
      expect(
        t
            .widget<Opacity>(
              find.descendant(of: row, matching: find.byType(Opacity)).first,
            )
            .opacity,
        1,
      );
      expect(find.byType(RawImage), findsNothing);
      await t.pump(const Duration(milliseconds: 400));
      final placeholder = await shotOf(t);
      expect(
        placeholder.at(left.center.dx, left.center.dy),
        NocheColors.lessonPanel,
      );
      expect(
        placeholder.at(left.left + .25, left.center.dy),
        NocheColors.lessonBorder,
      );
      expect(
        placeholder.at(left.left + 1, left.top + 1),
        NocheColors.lessonGround,
      );

      final instruction = find.byKey(const ValueKey('game-instruction'));
      final speaker = find.byType(NocheRoundSpeaker);
      expect(t.widget<Text>(instruction).textAlign, TextAlign.center);
      expect(t.getCenter(instruction).dx, closeTo(640, .01));
      expect(t.getCenter(speaker).dx, closeTo(640, .01));
      expect((left.left + right.right) / 2, closeTo(640, .01));

      picture.frame.resolveImage();
      await t.pump();
      await screen.vt.runUntil(() => screen.s.sentencePlaying);
      await t.pump();
      expect(screen.s.yourTurn, isFalse);
      expect(find.byType(RawImage), findsNWidgets(2));
      final readIn = await shotOf(t);
      expect(readIn.at(left.center.dx, left.center.dy), NocheColors.right);
      await t.tapAt(right.center);
      await screen.vt.runUntil(() => screen.s.yourTurn);
      await screen.vt.advance(25000);
      await t.pump();
      expect(screen.s.entry?.item, same(item));
      expect(screen.s.barMarks, [DashMark.none]);
      expect(screen.s.answers, isEmpty);
      expect(
        screen.store.calls.where((call) => call['op'] == 'responde'),
        isEmpty,
      );
      expect(find.byType(NocheTouchSign), findsNothing);
      expect(find.text('Es la puerta.', findRichText: true), findsNothing);
      expect(find.byKey(const Key('review-next-button')), findsNothing);

      await t.tapAt(left.center);
      await screen.vt.runUntil(() => screen.s.canNext);
      await t.pump(const Duration(milliseconds: 400));
      expect(screen.s.answers.single.ok, isTrue);
      expect(screen.s.barMarks, [DashMark.right]);
      expect(
        screen.store.calls.where((call) => call['op'] == 'responde'),
        hasLength(1),
      );
      expect(find.text('Es la puerta.', findRichText: true), findsOneWidget);
      expect(find.byType(NocheTouchSign), findsNothing);
      expect(t.getRect(cards.first), left);
      expect(t.getRect(cards.last), right);
    },
  );

  testWidgets(
    'desktop Where lays out three available choices in a centered row',
    (t) async {
      final screen = Screen(t, reduceMotion: false);
      await screen.open(w: 1280, h: 800, dpr: 1);
      final paths = ['door', 'window', 'chair'].map(_path).toList();
      screen.s.queue = [
        QueueEntry.play(
          WhereItem(
            word: 'puerta',
            sentence: realRepaso.sentences.first,
            pictures: paths,
            answer: 0,
            farthest: paths.last,
          ),
        ),
      ];
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byKey(const Key('review-start-disc')));
      await screen.vt.settle();
      await t.pump();
      final cards = find.byType(NochePictureChoice);
      expect(cards, findsNWidgets(3));
      final boxes = [for (var i = 0; i < 3; i++) t.getRect(cards.at(i))];
      for (final box in boxes) {
        expect(box.width / box.height, closeTo(wherePictureAspectRatio, .01));
        expect(box.width, greaterThanOrEqualTo(whereMinWidth));
        expect(box.top, boxes.first.top);
      }
      expect(boxes[1].center.dx, closeTo(640, .01));
      expect(boxes[1].left - boxes[0].right, closeTo(whereGap, .01));
      expect(boxes[2].left - boxes[1].right, closeTo(whereGap, .01));
      await screen.vt.runUntil(() => screen.s.sentencePlaying);
      await t.pump(const Duration(milliseconds: 300));
      expect(t.widget<NochePictureChoice>(cards.first).dim, ChoiceDim.none);
      await t.tapAt(boxes.last.center);
      await screen.vt.runUntil(() => screen.s.yourTurn);
      expect(
        screen.s.choices.every((choice) => !choice.cross && !choice.sign),
        isTrue,
      );
      expect(screen.s.canNext, isFalse);
    },
  );

  test('a validated single remains available when the only other drawing is listed as confusable', () {
    final course = _PictureCourse(
      WordPictureIndex(
        entries: [
          for (final word in ['ventana', 'ven'])
            WordPictureEntry(
              word: word,
              place: 'dev',
              picturable: true,
              image: _path(word),
            ),
          WordPictureEntry(
            word: 'casa',
            place: 'dev',
            picturable: true,
            image: 'img/casa.png',
          ),
        ],
      ),
    );
    final clock = FakeClock(curseNow);
    final progress = FakeProgressStore(
      clock: clock,
      json: everythingJson(realRepaso),
    );
    final services = fakeServices(
      course: course,
      progress: progress,
      clock: clock,
    );
    final widget =
        const ReviewModule().screenFor(const ReviewRoute(), services)!
            as RepasoScreen;
    final planner = RepasoPlanner(
      data: realRepaso,
      progress: progress,
      pairs: course.pairs,
      rng: Mulberry32(1),
      clock: clock,
      wordAssets: widget.wordAssets,
    );
    expect(widget.wordAssets.keys, ['ventana', 'ven']);
    expect(planner.singlePictureFor('ventana'), _path('ventana'));
    expect(planner.cualLines(realRepaso.word('ventana')!), isEmpty);
  });

  testWidgets(
    'BookImage keeps its box and paints only the first decoded frame',
    (t) async {
      final initial = _HeldPicture();
      final replacement = _HeldPicture();
      final results = <bool>[];
      const size = Size(190.25, 209.75);
      Future<void> show(_HeldPicture provider) => t.pumpWidget(
        Center(
          child: BookImage(
            provider: provider,
            size: size,
            onResolved: results.add,
          ),
        ),
      );
      final book = find.byType(BookImage);
      final raw = find.descendant(of: book, matching: find.byType(RawImage));

      await show(initial);
      expect(t.getSize(book), size);
      expect(raw, findsNothing);
      expect(results, isEmpty);

      final frame = initial.frame.resolveImage(width: 96, height: 128);
      await t.pump();
      final image = t.widget<RawImage>(raw);
      expect(image.image!.isCloneOf(frame), isTrue);
      expect(image.fit, BoxFit.contain);
      expect(image.filterQuality, FilterQuality.medium);
      expect(image.isAntiAlias, isTrue);
      expect(t.getSize(raw), size);
      expect(t.getSize(book), size);
      expect(results, [true]);

      initial.frame.resolveImage(width: 64);
      await t.pump();
      expect(t.widget<RawImage>(raw).image, same(image.image));
      expect(results, [true]);

      await show(replacement);
      expect(t.getSize(book), size);
      expect(raw, findsNothing);
      initial.frame.resolveImage();
      await t.pump();
      expect(raw, findsNothing);
      expect(results, [true]);

      replacement.frame.failDecode();
      await t.pump();
      expect(t.getSize(book), size);
      expect(results, [true, false]);
    },
  );

  for (final mode in ['decode error', 'timeout']) {
    testWidgets(
      'Cual item with $mode cannot score and late frames cannot enable the next item',
      (t) async {
        final screen = Screen(t);
        final outgoing = _HeldPicture();
        final incoming = _HeldPicture();
        await screen.open(
          w: 280.5,
          h: 1400,
          dpr: 2.625,
          imageProvider: (url) {
            if (url.contains('window.png')) return outgoing;
            if (url.contains('window_second.png')) return incoming;
            return dotPicture;
          },
        );
        final first = _pictureItem(screen);
        final second = _pictureItem(screen, suffix: '_second');
        screen.s.queue = [QueueEntry.scored(first), QueueEntry.scored(second)];
        await t.tap(find.byKey(const Key('review-start-disc')));
        await screen.settle();
        expect(screen.s.item, same(first));
        expect(screen.s.yourTurn, isFalse);
        expect(
          t.widget<NocheRoundSpeaker>(find.byType(NocheRoundSpeaker)).onTap,
          isNull,
        );
        expect(t.widgetList<BookImage>(find.byType(BookImage)), hasLength(2));
        for (final image in t.widgetList<BookImage>(find.byType(BookImage))) {
          expect(t.getSize(find.byWidget(image)), const Size.square(248.5));
        }
        await screen.down(find.byType(NochePictureChoice).first);
        await screen.vt.advance(5500);
        await screen.settle();
        expect(screen.s.item, same(first));
        expect(find.byType(RawImage), findsNothing);
        expect(screen.s.yourTurn, isFalse);
        expect(screen.clips.plays, isEmpty);

        if (mode == 'decode error') outgoing.frame.failDecode();
        await screen.vt.advance(501);
        await screen.settle();
        expect(screen.s.item, same(second));
        expect(screen.s.barMarks, [DashMark.skipped, DashMark.none]);
        expect(screen.s.streak, 0);
        expect(screen.s.returns, 0);
        expect(screen.s.answers, isEmpty);
        expect(screen.store.calls.where((c) => c['op'] == 'responde'), isEmpty);

        if (mode == 'timeout') outgoing.frame.resolveImage();
        await screen.vt.advance(1000);
        await screen.settle();
        expect(screen.s.yourTurn, isFalse);
        expect(screen.clips.plays, isEmpty);
        expect(find.byType(RawImage), findsNothing);

        final loading = find.byWidgetPredicate(
          (widget) => widget is BookImage && widget.provider == incoming,
        );
        final loadingBounds = t.getRect(loading);
        incoming.frame.resolveImage(width: 96);
        await screen.vt.runUntil(() => screen.s.yourTurn);
        await screen.settle();
        expect(screen.s.yourTurn, isTrue);
        expect(t.getRect(loading), loadingBounds);
        expect(
          t.widget<NocheRoundSpeaker>(find.byType(NocheRoundSpeaker)).onTap,
          isNotNull,
        );
        await screen.down(find.byType(NochePictureChoice).first);
        expect(screen.s.answers.single.ok, isTrue);
        expect(screen.s.canNext, isTrue);
      },
    );
  }

  for (final (height, count) in [(300.0, 2), (500.0, 2), (1100.0, 3)]) {
    testWidgets('Where fits $count dedicated choices at height $height', (
      t,
    ) async {
      final screen = Screen(t);
      final picture = _HeldPicture();
      await screen.open(w: 412.25, h: height, dpr: 2.625, bookPicture: picture);
      final paths = ['door', 'window', 'chair'].map(_path).toList();
      screen.s.queue = [
        QueueEntry.play(
          WhereItem(
            word: 'puerta',
            sentence: realRepaso.sentences.first,
            pictures: paths,
            answer: 0,
            farthest: paths.last,
          ),
        ),
      ];
      await t.tap(find.byKey(const Key('review-start-disc')));
      await screen.vt.runUntil(() => screen.s.yourTurn);
      await screen.settle();
      expect(
        screen.s.choices.map((choice) => choice.label),
        count == 3 ? paths : [paths.first, paths.last],
      );
      final books = find.byType(BookImage);
      expect(books, findsNWidgets(count));
      final bounds = [for (var i = 0; i < count; i++) t.getRect(books.at(i))];
      for (final box in bounds) {
        expect(box.width / box.height, closeTo(196 / 216, 1e-9));
        expect(box.width, inInclusiveRange(48, 380.25));
        if (height == 300) expect(box.width, closeTo(48, 1e-9));
        if (count == 3) expect(box.width, greaterThanOrEqualTo(whereMinWidth));
      }
      expect(bounds[1].top - bounds[0].bottom, closeTo(whereGap, 1e-9));

      picture.frame.resolveImage();
      await screen.settle();
      expect([for (var i = 0; i < count; i++) t.getRect(books.at(i))], bounds);
      final answer = find.byType(NochePictureChoice).first;
      await t.ensureVisible(answer);
      await screen.settle();
      await screen.down(answer);
      await screen.vt.runUntil(() => screen.s.canNext);
      expect(screen.s.barMarks.single, DashMark.right);
    });
  }

  testWidgets('X closes a pending image item and returns to its caller', (
    t,
  ) async {
    final screen = Screen(t);
    final held = _HeldPicture();
    await screen.open(imageProvider: (_) => held);
    final session = screen.s;
    session.queue = [QueueEntry.scored(_pictureItem(screen))];
    await t.tap(find.byKey(const Key('review-start-disc')));
    await screen.settle();
    expect(session.yourTurn, isFalse);
    await t.tap(find.byKey(NocheLessonFrame.closeKey));
    expect(screen.nav.backs, 1);
    expect(screen.nav.routes, isEmpty);
    expect(session.running, isFalse);
    held.frame.resolveImage();
    await screen.vt.advance(30000);
    expect(session.end, isNull);
    expect(session.answers, isEmpty);
    expect(screen.clips.plays, isEmpty);
    expect(screen.store.addedMinutes, hasLength(1));
  });

  for (final malformed in [false, true]) {
    testWidgets(
      '${malformed ? 'malformed' : 'missing'} Repaso data shows unavailable with X to origin',
      (t) async {
        final nav = FakeNavigator();
        final course = FakeCourseCatalog(
          fetch: (path) => malformed && path == 'datos/repaso.json'
              ? Future.value('{bad json')
              : sampleFile(path),
        );
        await course.load();
        final services = fakeServices(course: course, nav: nav);
        final page = const ReviewModule().screenFor(
          const ReviewRoute(),
          services,
        )!;
        await t.pumpWidget(MaterialApp(theme: coquiTheme(), home: page));
        expect(find.text(RepasoStrings.unavailable), findsOneWidget);
        expect(find.byKey(const Key('review-start-disc')), findsNothing);
        expect(find.byType(NochePictureChoice), findsNothing);
        await t.tap(find.byKey(NocheLessonFrame.closeKey));
        expect(nav.backs, 1);
        expect(nav.routes, isEmpty);
      },
    );
  }

  testWidgets('Words-labeled Done goes to Words', (t) async {
    final screen = Screen(t);
    await screen.open();
    final word = realRepaso.words.firstWhere(
      (word) => screen.s.planner.hearSentences(word).isNotEmpty,
    );
    final line = screen.s.planner.hearSentences(word).first;
    final item = screen.s.planner.hearItem(word, line);
    screen.s.queue = [QueueEntry.scored(item)];
    await t.tap(find.byKey(const Key('review-start-disc')));
    await screen.vt.runUntil(() => screen.s.yourTurn);
    screen.s.touch(item.answer);
    await screen.vt.runUntil(() => screen.s.canNext);
    screen.s.pressNext();
    await screen.vt.runUntil(() => screen.s.screen == LessonScreen.end);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('review-end-action')));
    expect(screen.nav.backs, 0);
    expect(screen.nav.routes, [const TabRoute('words')]);
  });
}
