// The story screen of a frame-2 scene (page 26, section 1) on page 26's six phones and on its side: the header, the
// frame right under it, the line strip, the answer cards in the band and the mic or the start disc over the frame,
// never both in the band.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PixelView;
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/screen/story_bubble.dart';
import 'package:feature_story/src/screen/story_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/frame2_scene.dart';
import 'support/frame2_story.dart';
import 'support/screen_harness.dart';

/// One of page 26's phones: its size, ratio and insets in points, and the table's frame and "On screen" numbers.
typedef _Phone = ({
  String name,
  Size size,
  double ratio,
  double top,
  double bottom,
  StoryFrame frame,
  Size shown,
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
  ),
  (
    name: 'the iPhone SE',
    size: Size(375, 667),
    ratio: 2,
    top: 20,
    bottom: 0,
    frame: StoryFrame(216, 342, 3),
    shown: Size(324, 513),
  ),
  (
    name: 'the Android 360 × 800',
    size: Size(360, 800),
    ratio: 3,
    top: 24,
    bottom: 24,
    frame: StoryFrame(180, 312, 6),
    shown: Size(360, 624),
  ),
  (
    name: 'the testers\' iPhone',
    size: Size(390, 844),
    ratio: 3,
    top: 47,
    bottom: 34,
    frame: StoryFrame(192, 312, 6),
    shown: Size(384, 624),
  ),
  (
    name: 'the Android 412 × 915',
    size: Size(412, 915),
    ratio: 2.625,
    top: 24,
    bottom: 24,
    frame: StoryFrame(180, 318, 6),
    shown: Size(411, 727),
  ),
  (
    name: 'the iPhone Pro Max',
    size: Size(440, 956),
    ratio: 3,
    top: 62,
    bottom: 34,
    frame: StoryFrame(186, 312, 7),
    shown: Size(434, 728),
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
}) => openScreen(
  tester,
  id: frame2StoryId,
  course: Frame2Course(beats),
  scenes: (String _, Rng _) async => frame2StoryScene(scene),
  options: StoryOptions(micStub: stub, allOpen: true),
  size: size,
  ratio: ratio,
);

Rect _picture(WidgetTester tester) => tester.getRect(find.byType(PixelView));

Rect _controls(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey('story_frame_controls')));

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

      // the mic, no cards: over the band, 24 above the frame's foot
      await tester.tap(find.byKey(const Key('story-start-disc')));
      await s.until(() => s.runner.HAB.est == 'ready', what: 'the mic');
      await tester.pump();
      expect(s.runner.hasAnswerCards, isFalse);
      expect(_controls(tester).bottom, closeTo(pic.bottom - 24, 1e-6));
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
      expect(_controls(tester).bottom, closeTo(pic.bottom - 24, 1e-6));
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
    );
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(() => s.runner.hasAnswerCards, what: 'the cards');
    expect(s.runner.frame, const StoryFrame(192, 312, 6));
    tester.view.physicalSize = const Size(1080, 2400);
    _insets(tester, 3, top: 24, bottom: 24);
    await tester.pump();
    expect(s.runner.frame, const StoryFrame(180, 312, 6));
    expect(s.runner.cam, [30, 36, 180, 312]);
    expect(s.frame.display.length, 180 * 312);
    expect(s.frame.display.any((p) => p == 0), isFalse, reason: 'drawn');
    expect(_picture(tester).size, const Size(360, 624));
    await _close(tester);
  });

  testWidgets('on its side: the frame at the start, the lines and the mic in '
      'the end half, the cards in the band', (tester) async {
    _insets(tester, 3, left: 47, right: 47, bottom: 21);
    final s = await _open(
      tester,
      [cardsAndTurnBeat],
      size: const Size(844, 390),
      ratio: 3,
    );
    expect(s.runner.frame, const StoryFrame(216, 300, 3));
    await tester.tap(find.byKey(const Key('story-start-disc')));
    await s.until(
      () => s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
      what: 'the cards and the mic',
    );
    await tester.pump();
    final pic = _picture(tester),
        header = tester.getRect(find.byType(StoryHeader)),
        mic = tester.getRect(find.byType(NocheMic));
    expect(pic.size, const Size(216, 300));
    expect(pic.left, 47);
    expect(pic.center.dy, closeTo((390 - 21) / 2, .5));
    expect(header.left, pic.right);
    expect(header.top, 0);
    expect(mic.left, greaterThan(pic.right));
    expect(find.byKey(const ValueKey('story_play_body_slot')), findsNothing);
    final card = _onScreen(tester, s, s.runner.respBox('b')!);
    expect(card.top, closeTo(pic.top + (300 - 82), 1e-6));
    expect(pic.contains(card.bottomRight), isTrue);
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
