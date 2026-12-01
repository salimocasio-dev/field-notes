// The story screen of a frame-2 scene (page 26, section 1) on page 26's six phones and on its side: the header, the
// frame right under it, the line strip with the words to say in view, the answer cards in the band and the mic or the
// start disc over the frame, never both in the band.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PixelView;
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/screen/story_bubble.dart';
import 'package:feature_story/src/screen/story_header.dart';
import 'package:feature_story/src/screen/story_picture.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/frame2_scene.dart';
import 'support/frame2_story.dart';
import 'support/screen_harness.dart';

/// One of page 26's phones: its size, ratio and insets in points, the table's frame and "On screen" numbers, and how
/// far above the frame's foot the mic stands: 24, or less where that would take it over the band's top.
typedef _Phone = ({
  String name,
  Size size,
  double ratio,
  double top,
  double bottom,
  StoryFrame frame,
  Size shown,
  double micBottom,
});

const List<_Phone> _phones = [
  (
    name: 'the small phone',
    size: Size(360, 640),
    ratio: 2,
    top: 24,
    bottom: 0,
    frame: StoryFrame(216, 324, 3),
    shown: Size(324, 486),
    micBottom: 18,
  ),
  (
    name: 'the iPhone SE',
    size: Size(375, 667),
    ratio: 2,
    top: 20,
    bottom: 0,
    frame: StoryFrame(216, 342, 3),
    shown: Size(324, 513),
    micBottom: 18,
  ),
  (
    name: 'the Android 360 × 800',
    size: Size(360, 800),
    ratio: 3,
    top: 24,
    bottom: 24,
    frame: StoryFrame(180, 312, 6),
    shown: Size(360, 624),
    micBottom: 24,
  ),
  (
    name: 'the testers\' iPhone',
    size: Size(390, 844),
    ratio: 3,
    top: 47,
    bottom: 34,
    frame: StoryFrame(192, 312, 6),
    shown: Size(384, 624),
    micBottom: 24,
  ),
  (
    name: 'the Android 412 × 915',
    size: Size(412, 915),
    ratio: 2.625,
    top: 24,
    bottom: 24,
    frame: StoryFrame(180, 318, 6),
    shown: Size(411, 727),
    micBottom: 24,
  ),
  (
    name: 'the iPhone Pro Max',
    size: Size(440, 956),
    ratio: 3,
    top: 62,
    bottom: 34,
    frame: StoryFrame(186, 312, 7),
    shown: Size(434, 728),
    micBottom: 24,
  ),
];

void _insets(
  WidgetTester tester,
  double ratio, {
  double top = 0,
  double bottom = 0,
  double left = 0,
  double right = 0,
}) {
  tester.view.padding = FakeViewPadding(
    top: top * ratio,
    bottom: bottom * ratio,
    left: left * ratio,
    right: right * ratio,
  );
}

Future<Screen> _open(
  WidgetTester tester,
  List<Object?> beats, {
  required Size size,
  required double ratio,
  Frame2Scene? scene,
  List<String> stub = const ['none'],
  CourseCatalog? course,
  bool showPerf = false,
}) => openScreen(
  tester,
  id: frame2StoryId,
  course: course ?? Frame2Course(beats),
  scenes: (String _, Rng _) async => frame2StoryScene(scene),
  options: StoryOptions(micStub: stub, allOpen: true),
  size: size,
  ratio: ratio,
  showPerf: showPerf,
);

class _ArabicFrame2Course extends FakeCourseCatalog {
  _ArabicFrame2Course(this.beats) : super.arabic();

  final List<Object?> beats;

  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (id != frame2StoryId) return super.story(id);
    return {
      'id': frame2StoryId,
      'title': 'Prueba',
      'scene': 'prueba',
      'dots': 5,
      'clips': <String, dynamic>{
        'turno': {
          'who': 'tu',
          'text': 'مرحبا',
          'tu_turno': [
            {
              'palabra': 'مرحبا',
              'formas': ['مرحبا'],
            },
          ],
        },
        'ta': {
          'who': 'tu',
          'text': 'واحد',
          'tu_turno': [
            {
              'palabra': 'واحد',
              'formas': ['واحد'],
            },
          ],
        },
        'tb': {
          'who': 'tu',
          'text': 'اثنان',
          'tu_turno': [
            {
              'palabra': 'اثنان',
              'formas': ['اثنان'],
            },
          ],
        },
        'tc': {
          'who': 'tu',
          'text': 'ثلاثة',
          'tu_turno': [
            {
              'palabra': 'ثلاثة',
              'formas': ['ثلاثة'],
            },
          ],
        },
        'pregunta': {'who': 'narr', 'text': 'اختر.'},
      },
      'beats': beats,
      'final': <dynamic>[],
    };
  }
}

Rect _picture(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(StoryPicture),
    matching: find.byType(PixelView),
  ),
);

Rect _controls(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey('story_frame_controls')));

Finder get _stripScrollable => find.descendant(
  of: find.byKey(const ValueKey('story_play_body_slot')),
  matching: find.byType(Scrollable),
);

/// What of the line strip's text is seen.
Rect _stripView(WidgetTester tester) => tester.getRect(_stripScrollable);

ScrollPosition _stripPosition(WidgetTester tester) =>
    tester.state<ScrollableState>(_stripScrollable).position;

/// Where the words to say stand on the screen, in the strip's prompt line.
Rect _wordsToSay(WidgetTester tester, Screen s) {
  final words = s.runner.view.turnPromptWords,
      line = '${s.runner.view.turnPromptPrefix}$words',
      paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: _stripScrollable,
          matching: find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == line,
          ),
        ),
      );
  return paragraph
      .getBoxesForSelection(
        TextSelection(
          baseOffset: line.length - words.length,
          extentOffset: line.length,
        ),
      )
      .map((b) => b.toRect())
      .map((r) => paragraph.localToGlobal(r.topLeft) & r.size)
      .reduce((a, b) => a.expandToInclude(b));
}

/// Where the display box [b] stands on the screen.
Rect _onScreen(WidgetTester tester, Screen s, List<num> b) {
  final f = s.runner.frame,
      pic = _picture(tester),
      pt = f.scale / tester.view.devicePixelRatio,
      at = pictureToDisplay(s.runner.cam, b[0], b[1], frameW: f.w, frameH: f.h),
      z = zoomOf(s.runner.cam, frameW: f.w, frameH: f.h);
  return Rect.fromLTWH(
    pic.left + at.x * pt,
    pic.top + at.y * pt,
    b[2] * z * pt,
    b[3] * z * pt,
  );
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 30));
}

void main() {
  for (final phone in _phones) {
    testWidgets('page 26 on ${phone.name}', (tester) async {
      _insets(tester, phone.ratio, top: phone.top, bottom: phone.bottom);
      final s = await _open(
        tester,
        [turnBeat, cardsAndTurnBeat, otherTurnBeat],
        size: phone.size,
        ratio: phone.ratio,
        stub: ['hola', 'none'],
      );
      final pt = phone.frame.scale / phone.ratio;
      expect(s.runner.frame, phone.frame);
      expect(s.frame.display.length, phone.frame.w * phone.frame.h);

      // the frame: the table's size, right under the header, centred
      final pic = _picture(tester);
      expect(pic.width, closeTo(phone.shown.width, .5));
      expect(pic.height, closeTo(phone.shown.height, .5));
      expect(pic.top, closeTo(phone.top + 64, 1e-6));
      expect(pic.center.dx, closeTo(phone.size.width / 2, 1e-6));
      expect(
        tester.getRect(find.byType(StoryHeader)),
        Rect.fromLTWH(0, phone.top, phone.size.width, 64),
      );
      // the 64-point line strip under it, inside the safe area
      final strip = tester.getRect(
        find.byKey(const ValueKey('story_play_body_slot')),
      );
      expect(strip.top, closeTo(pic.bottom, 1e-6));
      expect(strip.height, 64);
      expect(
        strip.bottom,
        lessThanOrEqualTo(phone.size.height - phone.bottom + 1e-6),
      );

      final bandTop = pic.top + (phone.frame.h - 96) * pt;
      // the start disc: over the band, 24 above the frame's foot
      final disc = tester.getRect(find.byKey(const Key('story-start-disc')));
      expect(disc.size, const Size(72, 72));
      expect(disc.bottom, closeTo(pic.bottom - 24, 1e-6));
      expect(disc.center.dx, closeTo(pic.center.dx, 1e-6));

      // the mic, no cards: wholly inside the band, 24 above the frame's foot
      // or as much lower as that takes
      await tester.tap(find.byKey(const Key('story-start-disc')));
      await s.until(() => s.runner.HAB.est == 'ready', what: 'the mic');
      await tester.pump();
      expect(s.runner.hasAnswerCards, isFalse);
      expect(
        _controls(tester).bottom,
        closeTo(pic.bottom - phone.micBottom, 1e-6),
      );
      expect(_controls(tester).top, greaterThanOrEqualTo(bandTop - 1e-6));
      expect(
        tester.getRect(find.byType(NocheMic)).center.dx,
        closeTo(pic.center.dx, .5),
      );
      await tester.tap(find.byType(NocheMic));

      // cards and mic at once: the cards in the band, the mic over the stage
      await s.until(
        () => s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
        what: 'the cards and the mic',
      );
      await tester.pump();
      final controls = _controls(tester);
      expect(controls.bottom, closeTo(bandTop - 8 * pt, 1e-6));
      expect(controls.top, greaterThan(pic.top));
      final cards = [
        for (final k in ['a', 'b', 'c'])
          _onScreen(tester, s, s.runner.respBox(k)!),
      ];
      final left = (phone.frame.w - 180) ~/ 2;
      for (final (i, c) in cards.indexed) {
        expect(c.left, closeTo(pic.left + (left + 62 * i) * pt, 1e-6));
        expect(c.top, closeTo(bandTop + 14 * pt, 1e-6));
        expect(c.width, closeTo(56 * pt, 1e-6));
        expect(c.height, closeTo(56 * pt, 1e-6));
        expect(c.overlaps(controls), isFalse);
      }
      // the strip stays, with the words
      expect(
        tester.getRect(find.byKey(const ValueKey('story_play_body_slot'))),
        strip,
      );
      // a touch on a card goes through to the picture, and the mic comes down
      await tester.tapAt(cards[1].center);
      await s.until(() => s.runner.V['elegido'] != null);
      expect(s.runner.V['elegido'], 'b');
      await s.until(
        () => !s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
        what: 'the mic with no cards',
      );
      await tester.pump();
      expect(
        _controls(tester).bottom,
        closeTo(pic.bottom - phone.micBottom, 1e-6),
      );
      expect(_controls(tester).top, greaterThanOrEqualTo(bandTop - 1e-6));
      await _close(tester);
    });
  }

  testWidgets('controls too tall for the band stand 8 above the frame\'s foot '
      'and reach over it', (tester) async {
    // smaller than any supported phone: scale 2, a band of 96 points
    _insets(tester, 2, top: 20);
    final s = await _open(
      tester,
      [turnBeat],
      size: const Size(320, 568),
      ratio: 2,
    );
    expect(s.runner.frame.scale, 2);
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(() => s.runner.HAB.est == 'ready', what: 'the mic');
    await s.advance(600);
    final pic = _picture(tester), controls = _controls(tester);
    expect(controls.height, greaterThan(96 - 8));
    expect(controls.bottom, closeTo(pic.bottom - 8, 1e-6));
    expect(controls.top, lessThan(pic.bottom - 96));
    await _close(tester);
  });

  for (final phone in [_phones[0], _phones[3]]) {
    testWidgets('on ${phone.name} the strip keeps the words to say in view, '
        'and else starts at the top', (tester) async {
      _insets(tester, phone.ratio, top: phone.top, bottom: phone.bottom);
      final s = await _open(
        tester,
        ['luis', turnBeat, 'luis', otherTurnBeat],
        size: phone.size,
        ratio: phone.ratio,
        stub: ['hola', 'none'],
      );
      void expectWordsInView(String words) {
        expect(s.runner.view.turnSpeaker, 'Luis');
        expect(s.runner.view.turnPromptWords, words);
        final strip = _stripView(tester), said = _wordsToSay(tester, s);
        expect(strip.height, 64);
        expect(said.top, greaterThanOrEqualTo(strip.top - 1e-6));
        expect(said.bottom, lessThanOrEqualTo(strip.bottom + 1e-6));
        expect(said.left, greaterThanOrEqualTo(strip.left));
        expect(said.right, lessThanOrEqualTo(strip.right));
        final at = _stripPosition(tester);
        // there is more text than the strip holds, and it stands at its end
        expect(at.maxScrollExtent, greaterThan(0));
        expect(at.pixels, closeTo(at.maxScrollExtent, 1e-6));
      }

      await tester.tap(find.byKey(const Key('story-start-disc')));
      await s.until(() => s.runner.HAB.est == 'ready', what: 'the mic');
      await s.advance(600);
      expectWordsInView('hola');
      // the TXT button takes the words away and brings them back
      s.runner.toggleTxt();
      await s.advance(600);
      s.runner.toggleTxt();
      await s.advance(600);
      expectWordsInView('hola');

      await tester.tap(find.byType(NocheMic));
      await s.until(
        () => s.runner.HAB.est == '' && s.runner.view.caption.isNotEmpty,
        what: 'the line after the turn',
      );
      await s.advance(600);
      expect(find.byType(NocheMic), findsNothing);
      final after = _stripPosition(tester);
      expect(after.maxScrollExtent, greaterThan(0));
      expect(after.pixels, 0);

      await s.until(
        () =>
            s.runner.HAB.est == 'ready' &&
            s.runner.view.turnPromptWords == 'adiós',
        what: 'the second turn',
      );
      await s.advance(600);
      expectWordsInView('adiós');
      await _close(tester);
    });
  }

  testWidgets('the mic moves on the frame the cards come and go', (
    tester,
  ) async {
    _insets(tester, 2, top: 24);
    final s = await _open(
      tester,
      [turnBeat],
      size: const Size(360, 640),
      ratio: 2,
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(() => s.runner.HAB.est == 'ready', what: 'the mic');
    await tester.pump();
    final low = _controls(tester).bottom;
    s.runner.W['resp'] = ['a', 'b'];
    s.runner.draw();
    s.runner.view.changed();
    await tester.pump();
    expect(
      _controls(tester).bottom,
      closeTo(_picture(tester).bottom - (96 + 8) * 1.5, 1e-6),
    );
    s.runner.W['resp'] = null;
    s.runner.view.changed();
    await tester.pump();
    expect(_controls(tester).bottom, low);
    await _close(tester);
  });

  testWidgets('a person low in the picture speaks in a bubble above the band', (
    tester,
  ) async {
    _insets(tester, 2, top: 24);
    final s = await _open(
      tester,
      ['luis'],
      size: const Size(360, 640),
      ratio: 2,
      // under the band's top, which is row 258 of the space at this view
      scene: Frame2Scene(
        talk: {
          'luis': [120, 340],
        },
      ),
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(() => s.runner.bubText.isNotEmpty, what: 'the bubble');
    await tester.pump();
    final bandTop = _picture(tester).top + (324 - 96) * 1.5,
        bubble = tester.getRect(find.byType(StoryBubbleBody));
    // the bubble and its tail, 10 under it
    expect(bubble.bottom + 10, lessThanOrEqualTo(bandTop));
    expect(bubble.bottom, greaterThan(bandTop - 14));
    await _close(tester);
  });

  testWidgets('a screen that changes size gets a new frame at once', (
    tester,
  ) async {
    _insets(tester, 3, top: 47, bottom: 34);
    final s = await _open(
      tester,
      [cardsBeat],
      size: const Size(390, 844),
      ratio: 3,
      showPerf: true,
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(() => s.runner.hasAnswerCards, what: 'the cards');
    expect(s.runner.frame, const StoryFrame(192, 312, 6));
    tester.view.physicalSize = const Size(1080, 2400);
    _insets(tester, 3, top: 24, bottom: 24);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(s.runner.frame, const StoryFrame(180, 312, 6));
    expect(s.runner.cam, [30, 36, 180, 312]);
    expect(s.frame.display.length, 180 * 312);
    expect(s.frame.display.any((p) => p == 0), isFalse, reason: 'drawn');
    expect(_picture(tester).size, const Size(360, 624));
    await _close(tester);
  });

  testWidgets('on its side: the frame at the start, the lines, the cards and '
      'the mic in the end half', (tester) async {
    _insets(tester, 3, left: 47, right: 47, bottom: 21);
    final s = await _open(
      tester,
      [cardsAndTurnBeat],
      size: const Size(844, 390),
      ratio: 3,
    );
    expect(s.runner.frame, const StoryFrame(216, 300, 3));
    expect(s.runner.cardsInBand, isFalse);
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
      what: 'the cards and the mic',
    );
    await tester.pump();
    final pic = _picture(tester),
        header = tester.getRect(find.byType(StoryHeader)),
        mic = tester.getRect(find.byType(NocheMic)),
        cardsRow = tester.getRect(
          find.byKey(const ValueKey('story_landscape_cards')),
        );
    expect(pic.size, const Size(216, 300));
    expect(pic.left, 47);
    expect(pic.center.dy, closeTo((390 - 21) / 2, .5));
    expect(header.left, pic.right);
    expect(header.top, 0);
    expect(mic.left, greaterThan(pic.right));
    expect(find.byKey(const ValueKey('story_play_body_slot')), findsNothing);
    expect(s.runner.respBox('b'), isNull);
    // the band in the display picture stays empty (ground colour, not white card)
    expect(
      s.frame.display[(300 - 82 + 4) * 216 + (18 + 2)],
      frame2Colours['casa']!.near,
    );
    expect(cardsRow.left, greaterThanOrEqualTo(pic.right));
    expect(cardsRow.overlaps(pic), isFalse);
    expect(cardsRow.overlaps(header), isFalse);
    expect(cardsRow.overlaps(mic), isFalse);
    for (final k in ['a', 'b', 'c']) {
      final cardRect = tester.getRect(
        find.byKey(ValueKey('story_landscape_card_$k')),
      );
      expect(cardRect.left, greaterThanOrEqualTo(pic.right));
      expect(cardRect.overlaps(pic), isFalse);
      expect(cardRect.overlaps(header), isFalse);
      expect(cardRect.overlaps(mic), isFalse);
    }

    // tapping where card 'b' would have been in the portrait band does nothing
    await tester.tapAt(
      pic.topLeft + Offset(108 * pic.width / 216, 246 * pic.height / 300),
    );
    await s.advance(100);
    expect(s.runner.V['elegido'], isNull);

    // tapping card 'b' in the end half answers and dismisses the cards
    await tester.tap(find.byKey(const ValueKey('story_landscape_card_b')));
    await s.until(() => s.runner.V['elegido'] != null);
    expect(s.runner.V['elegido'], 'b');
    await s.until(() => !s.runner.hasAnswerCards, what: 'cards dismissed');
    await tester.pump();
    expect(find.byKey(const ValueKey('story_landscape_cards')), findsNothing);
    await _close(tester);
  });

  for (final device in [
    (
      name: 'iPhone landscape',
      size: const Size(844, 390),
      ratio: 3.0,
      left: 47.0,
      right: 47.0,
      bottom: 21.0,
    ),
    (
      name: 'small phone landscape',
      size: const Size(640, 360),
      ratio: 2.0,
      left: 0.0,
      right: 0.0,
      bottom: 0.0,
    ),
  ]) {
    for (final mode in [
      (name: 'cards only', beat: cardsBeat),
      (name: 'cards and mic', beat: cardsAndTurnBeat),
    ]) {
      testWidgets('${device.name} (${mode.name}): zero overflow, whole-number '
          'card pixel scale, tap answers', (tester) async {
        _insets(
          tester,
          device.ratio,
          left: device.left,
          right: device.right,
          bottom: device.bottom,
        );
        final s = await _open(
          tester,
          [mode.beat],
          size: device.size,
          ratio: device.ratio,
        );
        await tester.tap(find.byKey(const Key('story-start-disc')));
        await s.until(
          () => s.runner.hasAnswerCards && s.runner.pendingNow?.tEnd != null,
          what: mode.name,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final cardsFinder = find.byKey(const ValueKey('story_landscape_cards'));
        expect(cardsFinder, findsOneWidget);
        final cardPixelViews = tester
            .renderObjectList<RenderBox>(
              find.descendant(
                of: cardsFinder,
                matching: find.byType(PixelView),
              ),
            )
            .toList();
        expect(cardPixelViews, hasLength(3));
        for (final ro in cardPixelViews) {
          final logical = ro.size.width;
          final pxPerCell = logical * device.ratio / BandSigns.cardPictureSide;
          expect(pxPerCell, closeTo(pxPerCell.roundToDouble(), 1e-6));
          expect(pxPerCell.round(), greaterThanOrEqualTo(1));
        }

        await tester.tap(find.byKey(const ValueKey('story_landscape_card_b')));
        await s.until(() => s.runner.V['elegido'] != null);
        expect(s.runner.V['elegido'], 'b');
        await s.until(() => !s.runner.hasAnswerCards, what: 'cards dismissed');
        await tester.pump();
        expect(cardsFinder, findsNothing);
        expect(tester.takeException(), isNull);
        await _close(tester);
      });
    }
  }

  testWidgets('landscape ask with resp: picture stays un-dimmed, spotted card '
      'is highlighted, wrong card is ignored, right card finishes', (
    tester,
  ) async {
    _insets(tester, 3, left: 47, right: 47, bottom: 21);
    final s = await _open(
      tester,
      [
        {
          'ask': 'b',
          'resp': ['a', 'b', 'c'],
          'line': 'pregunta',
        },
      ],
      size: const Size(844, 390),
      ratio: 3,
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => s.runner.hasAnswerCards && s.runner.pendingNow?.tEnd != null,
      what: 'ask with resp',
    );
    await tester.pump();
    expect(s.runner.spottedAnswerCard, 'b');
    // picture is not dimmed and has no hand drawn over it
    expect(s.frame.display[10 * 216 + 10], frame2Colours['casa']!.sky);

    Border? borderOf(String k) {
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(ValueKey('story_landscape_card_$k')),
          matching: find.byType(DecoratedBox),
        ),
      );
      return (box.decoration as BoxDecoration).border as Border?;
    }

    expect(borderOf('b')?.top.color, NocheColors.next);
    expect(borderOf('b')?.top.width, 3);
    expect(borderOf('a'), isNull);
    expect(borderOf('c'), isNull);

    // wrong card does nothing and leaves the ask open
    await tester.tap(find.byKey(const ValueKey('story_landscape_card_a')));
    await s.advance(100);
    expect(s.runner.running, isTrue);
    expect(s.runner.pendingNow, isNotNull);

    // right card finishes the ask
    await tester.tap(find.byKey(const ValueKey('story_landscape_card_b')));
    await s.until(() => !s.runner.running, what: 'ask finished');
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('rotating portrait <-> landscape moves cards between band and '
      'end half with showPerf', (tester) async {
    _insets(tester, 3, top: 47, bottom: 34);
    final s = await _open(
      tester,
      [cardsBeat],
      size: const Size(390, 844),
      ratio: 3,
      showPerf: true,
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => s.runner.hasAnswerCards && s.runner.pendingNow?.tEnd != null,
      what: 'portrait cards',
    );
    await tester.pump();
    expect(s.runner.frame, const StoryFrame(192, 312, 6));
    expect(s.runner.cardsInBand, isTrue);
    expect(s.frame.display[(312 - 82 + 2) * 192 + (6 + 2)], 0xFFFFFFFF);
    expect(find.byKey(const ValueKey('story_landscape_cards')), findsNothing);

    // rotate to landscape
    tester.view.physicalSize = const Size(844 * 3, 390 * 3);
    _insets(tester, 3, left: 47, right: 47, bottom: 21);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(s.runner.frame, const StoryFrame(216, 300, 3));
    expect(s.runner.cardsInBand, isFalse);
    expect(
      s.frame.display[(300 - 82 + 4) * 216 + (18 + 2)],
      frame2Colours['casa']!.near,
    );
    expect(find.byKey(const ValueKey('story_landscape_cards')), findsOneWidget);

    // rotate back to portrait
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    _insets(tester, 3, top: 47, bottom: 34);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(s.runner.frame, const StoryFrame(192, 312, 6));
    expect(s.runner.cardsInBand, isTrue);
    expect(s.frame.display[(312 - 82 + 2) * 192 + (6 + 2)], 0xFFFFFFFF);
    expect(find.byKey(const ValueKey('story_landscape_cards')), findsNothing);
    await _close(tester);
  });

  testWidgets('RTL Arabic landscape puts the frame on the right (start) and '
      'cards, header, and mic on the left (end)', (tester) async {
    _insets(tester, 3, left: 47, right: 47, bottom: 21);
    final s = await _open(
      tester,
      [cardsAndTurnBeat],
      size: const Size(844, 390),
      ratio: 3,
      course: _ArabicFrame2Course([cardsAndTurnBeat]),
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
      what: 'Arabic landscape cards and mic',
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final pic = _picture(tester),
        header = tester.getRect(find.byType(StoryHeader)),
        mic = tester.getRect(find.byType(NocheMic)),
        cardsRow = tester.getRect(
          find.byKey(const ValueKey('story_landscape_cards')),
        );
    expect(pic.right, closeTo(844 - 47, .5));
    expect(header.right, closeTo(pic.left, .5));
    expect(cardsRow.right, lessThanOrEqualTo(pic.left));
    expect(mic.right, lessThanOrEqualTo(pic.left));
    await _close(tester);
  });

  testWidgets('at the end the frame goes to the 296-high window at the top', (
    tester,
  ) async {
    _insets(tester, 3, top: 47, bottom: 34);
    final s = await _open(
      tester,
      <Object?>[],
      size: const Size(390, 844),
      ratio: 3,
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => find.byKey(const ValueKey('story_end_panel')).evaluate().isNotEmpty,
      what: 'the end',
    );
    await tester.pump();
    final panel = tester.getRect(
      find.byKey(const ValueKey('story_end_panel_slot')),
    );
    expect(panel.top, 47 + 296);
    // the picture keeps its size, its middle in the window
    final pic = _picture(tester);
    expect(pic.size, const Size(384, 624));
    expect(pic.center.dy, closeTo(47 + 148, .5));
    expect(find.byType(NocheMic), findsNothing);
    await _close(tester);
  });
}
