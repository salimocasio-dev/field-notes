import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/town_hud.dart';

/// While true the golden tests write the PNGs and print them, so the ones CI
/// renders on Linux can be committed.
const bool _dumpGoldens = true;

Widget _wrap(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size size = const Size(390, 844),
  bool disableAnimations = true,
}) => Directionality(
  textDirection: textDirection,
  child: Align(
    alignment: AlignmentDirectional.topStart,
    child: SizedBox(
      width: size.width,
      height: size.height,
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          devicePixelRatio: 1,
          disableAnimations: disableAnimations,
        ),
        child: Material(color: NocheColors.ground, child: child),
      ),
    ),
  ),
);

Future<void> _loadFonts() async {
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      }
      await loader.load();
    }
  }
}

const _icon = NocheIcon(TownIcons.hungry, size: 20, color: NocheColors.text);

/// The goal button's ring: its first [CustomPaint].
Finder _goalRing() => find
    .descendant(
      of: find.byType(TownGoalRingButton),
      matching: find.byType(CustomPaint),
    )
    .first;

/// The drawn disc inside [of].
Finder _disc(Finder of) => find.descendant(
  of: of,
  matching: find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration! as BoxDecoration).shape == BoxShape.circle,
  ),
);

Widget _goal({
  int steps = 2,
  int total = 3,
  bool completed = false,
  VoidCallback? onPressed,
}) => Center(
  child: TownGoalRingButton(
    completedSteps: steps,
    totalSteps: total,
    completed: completed,
    semanticLabel: 'Goal',
    onPressed: onPressed,
    child: _icon,
  ),
);

TownTouchRingPainter _ring(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(TownTouchRing.ringKey)).painter!
        as TownTouchRingPainter;

/// The alpha of the halo's circle as it is painted now.
double _haloAlpha(WidgetTester tester) {
  double? alpha;
  expect(
    find.byKey(TownGoalRingButton.haloKey),
    paints..something((method, arguments) {
      if (method != #drawCircle) return false;
      alpha = (arguments[2] as Paint).color.a;
      return true;
    }),
  );
  return alpha!;
}

BoxDecoration _foreground(WidgetTester tester, Finder tile) =>
    tester
            .widget<Container>(
              find.descendant(of: tile, matching: find.byType(Container)).first,
            )
            .foregroundDecoration!
        as BoxDecoration;

List<TownSurfaceTrayItem> _items() => const [
  TownSurfaceTrayItem(
    id: 'glass',
    icon: _icon,
    semanticLabel: 'Empty glass',
    highlighted: true,
  ),
  TownSurfaceTrayItem(id: 'bottle', icon: _icon, semanticLabel: 'Bottle'),
  TownSurfaceTrayItem(
    id: 'letter',
    icon: _icon,
    semanticLabel: 'Letter',
    dimmed: true,
  ),
  TownSurfaceTrayItem(
    id: 'cup',
    icon: _icon,
    semanticLabel: 'Cup',
    badge: NocheNumberBadge(number: 2),
  ),
];

void main() {
  setUpAll(_loadFonts);

  group('TownRoomRoundButton', () {
    testWidgets('48 px target, 44 px disc, tap, button semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          Center(
            child: TownRoomRoundButton(
              icon: NocheIcons.map,
              semanticLabel: 'Map',
              onPressed: () => taps++,
            ),
          ),
        ),
      );
      final button = find.byType(TownRoomRoundButton);
      expect(tester.getSize(button), const Size(48, 48));
      expect(tester.getSize(_disc(button)), const Size(44, 44));
      final decoration =
          tester.widget<Container>(_disc(button)).decoration! as BoxDecoration;
      expect(decoration.color, TownHud.discFill);
      expect((decoration.border! as Border).top.color, NocheColors.line);
      expect((decoration.border! as Border).top.width, 1);
      // The corner of the 48 box, outside the disc, still taps.
      await tester.tapAt(tester.getRect(button).topLeft + const Offset(2, 2));
      await tester.tap(button);
      expect(taps, 2);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Map'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets('with no onPressed it is a label that cannot be tapped', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const Center(
            child: TownRoomRoundButton(
              icon: NocheIcons.replay,
              semanticLabel: 'Replay',
            ),
          ),
        ),
      );
      expect(find.byType(Pressable), findsNothing);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Replay'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });
  });

  group('TownGoalRingButton', () {
    List<Color> colors(int done, {bool completed = false}) =>
        TownGoalRingButton.segmentColors(
          completed: completed,
          completedSteps: done,
          totalSteps: 3,
        );

    test('segment colours', () {
      const lit = NocheColors.next;
      const unlit = NocheColors.line;
      const right = NocheColors.right;
      expect(colors(0), [unlit, unlit, unlit]);
      expect(colors(2), [lit, lit, unlit]);
      expect(colors(3), [lit, lit, lit]);
      expect(colors(3, completed: true), [right, right, right]);
      expect(colors(1, completed: true), [right, right, right]);
      expect(colors(-1), [unlit, unlit, unlit]);
      expect(colors(9), [lit, lit, lit]);
    });

    testWidgets('paints the segments in those colours', (tester) async {
      await tester.pumpWidget(_wrap(_goal()));
      expect(
        _goalRing(),
        paints
          ..arc(color: NocheColors.next, strokeWidth: 3)
          ..arc(color: NocheColors.next)
          ..arc(color: NocheColors.line),
      );
    });

    testWidgets('segments start at 12 o\'clock with a 6 degree gap', (
      tester,
    ) async {
      final sweeps = <(double, double)>[];
      await tester.pumpWidget(_wrap(_goal()));
      expect(
        _goalRing(),
        paints..everything((method, arguments) {
          if (method == #drawArc) {
            sweeps.add((arguments[1] as double, arguments[2] as double));
          }
          return true;
        }),
      );
      const gap = 6 * math.pi / 180;
      expect(sweeps.first.$1, closeTo(-math.pi / 2, 1e-9));
      expect(sweeps.first.$2, closeTo(2 * math.pi / 3 - gap, 1e-9));

      sweeps.clear();
      await tester.pumpWidget(_wrap(_goal(steps: 1, total: 1)));
      expect(
        _goalRing(),
        paints..everything((method, arguments) {
          if (method == #drawArc) {
            sweeps.add((arguments[1] as double, arguments[2] as double));
          }
          return true;
        }),
      );
      expect(sweeps.first.$2, closeTo(2 * math.pi, 1e-9));
    });

    test('bad step counts assert', () {
      for (final (done, total) in const [(0, 0), (-1, 3), (4, 3)]) {
        expect(
          () => TownGoalRingButton(
            completedSteps: done,
            totalSteps: total,
            semanticLabel: 'Goal',
            child: _icon,
          ),
          throwsAssertionError,
          reason: '$done/$total',
        );
      }
    });

    testWidgets('48 px target, 44 px disc, border, tap and semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(_wrap(_goal(onPressed: () => taps++)));
      final button = find.byType(TownGoalRingButton);
      expect(tester.getSize(button), const Size(48, 48));
      expect(tester.getSize(_disc(button)), const Size(44, 44));
      BoxDecoration decoration() =>
          tester.widget<Container>(_disc(button)).decoration! as BoxDecoration;
      expect((decoration().border! as Border).top.color, NocheColors.line);
      await tester.tap(button);
      expect(taps, 1);
      var data = tester
          .getSemantics(find.bySemanticsLabel('Goal'))
          .getSemanticsData();
      expect(data.value, '2/3');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);

      await tester.pumpWidget(_wrap(_goal(steps: 3, completed: true)));
      expect((decoration().border! as Border).top.color, NocheColors.right);
      data = tester
          .getSemantics(find.bySemanticsLabel('Goal'))
          .getSemanticsData();
      expect(data.value, '3/3');
      expect(data.flagsCollection.isButton, isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('halo plays and fades once when completed turns true', (
      tester,
    ) async {
      final halo = find.byKey(TownGoalRingButton.haloKey);
      await tester.pumpWidget(_wrap(_goal(), disableAnimations: false));
      expect(halo, findsNothing);
      await tester.pumpWidget(
        _wrap(_goal(steps: 3, completed: true), disableAnimations: false),
      );
      expect(halo, findsOneWidget);
      final first = _haloAlpha(tester);
      expect(first, closeTo(0.8, 0.01));
      await tester.pump(const Duration(milliseconds: 100));
      expect(halo, findsOneWidget);
      expect(_haloAlpha(tester), lessThan(first));
      await tester.pump(TownGoalRingButton.flash);
      expect(halo, findsNothing);
      // Still completed: it does not play again.
      await tester.pumpWidget(
        _wrap(_goal(steps: 3, completed: true), disableAnimations: false),
      );
      expect(halo, findsNothing);
    });

    testWidgets('no halo with reduced motion, nor on first build', (
      tester,
    ) async {
      final halo = find.byKey(TownGoalRingButton.haloKey);
      await tester.pumpWidget(_wrap(_goal()));
      await tester.pumpWidget(_wrap(_goal(steps: 3, completed: true)));
      expect(halo, findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(halo, findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _wrap(_goal(steps: 3, completed: true), disableAnimations: false),
      );
      expect(halo, findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(halo, findsNothing);
    });
  });

  group('TownTouchRing', () {
    const position = Offset(120, 80);

    Widget ring({
      int tapId = 0,
      Offset at = position,
      VoidCallback? onDone,
      bool reduced = false,
      VoidCallback? below,
    }) => _wrap(
      Stack(
        children: [
          if (below != null)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: below,
              ),
            ),
          Positioned.fill(
            child: TownTouchRing(position: at, tapId: tapId, onDone: onDone),
          ),
        ],
      ),
      disableAnimations: reduced,
    );

    testWidgets('shows on the first frame, grows, ends, reports once', (
      tester,
    ) async {
      var done = 0;
      await tester.pumpWidget(ring(onDone: () => done++));
      expect(_ring(tester).center, position);
      expect(_ring(tester).radius, TownTouchRing.startRadius);
      expect(_ring(tester).strokeWidth, 3);
      expect(_ring(tester).color.a, closeTo(0.9, 0.01));
      expect(
        find.byKey(TownTouchRing.ringKey),
        paints..circle(x: 120, y: 80, radius: 12),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(_ring(tester).radius, greaterThan(TownTouchRing.startRadius));
      expect(_ring(tester).radius, lessThan(TownTouchRing.endRadius));
      expect(_ring(tester).color.a, lessThan(0.9));
      expect(done, 0);
      await tester.pump(TownTouchRing.expand);
      expect(find.byKey(TownTouchRing.ringKey), paintsNothing);
      expect(done, 1);
      await tester.pump(TownTouchRing.expand);
      await tester.pumpWidget(ring(onDone: () => done++));
      expect(find.byKey(TownTouchRing.ringKey), paintsNothing);
      expect(done, 1);
    });

    testWidgets('a new tapId or position plays it again', (tester) async {
      var done = 0;
      await tester.pumpWidget(ring(onDone: () => done++));
      await tester.pumpAndSettle();
      expect(done, 1);

      await tester.pumpWidget(ring(tapId: 1, onDone: () => done++));
      expect(_ring(tester).radius, TownTouchRing.startRadius);
      expect(_ring(tester).color.a, closeTo(0.9, 0.01));
      await tester.pumpAndSettle();
      expect(done, 2);

      const moved = Offset(40, 40);
      await tester.pumpWidget(ring(tapId: 1, at: moved, onDone: () => done++));
      expect(_ring(tester).center, moved);
      expect(_ring(tester).radius, TownTouchRing.startRadius);
      await tester.pumpAndSettle();
      expect(done, 3);
    });

    testWidgets('reduced motion: a steady ring, then nothing', (tester) async {
      var done = 0;
      await tester.pumpWidget(ring(reduced: true, onDone: () => done++));
      void steady() {
        expect(_ring(tester).radius, TownTouchRing.steadyRadius);
        expect(_ring(tester).strokeWidth, 2);
        expect(_ring(tester).color.a, closeTo(0.6, 0.01));
      }

      steady();
      await tester.pump(const Duration(milliseconds: 300));
      steady();
      expect(done, 0);
      await tester.pump(TownTouchRing.expand);
      expect(find.byKey(TownTouchRing.ringKey), paintsNothing);
      expect(done, 1);
    });

    testWidgets('a platform that disables animations keeps the full time', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      var done = 0;
      await tester.pumpWidget(ring(reduced: true, onDone: () => done++));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_ring(tester).color.a, closeTo(0.6, 0.01));
      expect(done, 0);
    });

    testWidgets('takes no touch and says nothing', (tester) async {
      final handle = tester.ensureSemantics();
      var below = 0;
      await tester.pumpWidget(ring(below: () => below++));
      await tester.tapAt(position);
      expect(below, 1);
      expect(
        find.descendant(
          of: find.byType(TownTouchRing),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('townPopoverPlacementFor', () {
    const area = Size(390, 220);
    const popover = Size(160, 60);
    TownPopoverPlacement place(Rect anchor, {Size size = popover}) =>
        townPopoverPlacementFor(anchor: anchor, popover: size, area: area);

    test('above, centred on the anchor', () {
      expect(
        place(const Rect.fromLTWH(150, 144, 80, 44)),
        const TownPopoverPlacement(
          topLeft: Offset(110, 76),
          above: true,
          tailX: 80,
        ),
      );
    });

    test('clamps at both edges; the tail stays on the anchor', () {
      final start = place(const Rect.fromLTWH(20, 144, 44, 44));
      expect(start.topLeft.dx, 12);
      expect(start.tailX, 30);
      final end = place(const Rect.fromLTWH(326, 144, 44, 44));
      expect(end.topLeft.dx, 390 - 12 - 160);
      expect(end.tailX, 348 - (390 - 12 - 160));
    });

    test('flips below when there is no room above', () {
      final p = place(const Rect.fromLTWH(150, 20, 80, 44));
      expect(p.above, isFalse);
      expect(p.topLeft.dy, 20 + 44 + 8);
    });

    /// Places a 200 wide popover and checks it stays inside the margins: at
    /// the top always, at the bottom whenever it can fit at all.
    TownPopoverPlacement inside(Rect anchor, {double height = 100}) {
      final p = place(anchor, size: Size(200, height));
      expect(p.topLeft.dy, greaterThanOrEqualTo(12));
      if (height <= area.height - 2 * 12) {
        expect(p.topLeft.dy + height, lessThanOrEqualTo(area.height - 12));
      }
      return p;
    }

    test('neither side fits, more room above: stays inside the area', () {
      final p = inside(const Rect.fromLTRB(100, 95, 160, 139));
      expect(p.above, isTrue);
      expect(p.topLeft.dy, 12);
    });

    test('below when it fits there exactly', () {
      final p = inside(const Rect.fromLTRB(100, 48, 160, 92));
      expect(p.above, isFalse);
      expect(p.topLeft.dy, 100);
    });

    test('neither side fits, more room below: clamped to the bottom', () {
      final p = inside(const Rect.fromLTRB(100, 75, 160, 119));
      expect(p.above, isFalse);
      expect(p.topLeft.dy, 220 - 12 - 100);
    });

    test('a popover taller than the area starts at the margin', () {
      final p = inside(const Rect.fromLTRB(100, 95, 160, 139), height: 250);
      expect(p.topLeft.dy, 12);
    });

    test('the tail clamps to 16 from either corner', () {
      expect(place(const Rect.fromLTWH(0, 144, 10, 44)).tailX, 16);
      expect(place(const Rect.fromLTWH(380, 144, 10, 44)).tailX, 160 - 16);
    });

    test('a popover wider than the area starts at the margin', () {
      final p = place(
        const Rect.fromLTWH(150, 144, 80, 44),
        size: const Size(500, 60),
      );
      expect(p.topLeft.dx, 12);
      expect(p.tailX, 178);
    });
  });

  group('TownWordMeaningBubble', () {
    Widget bubble(
      Rect anchor, {
      VoidCallback? onReplay,
      VoidCallback? below,
      String word = 'agua',
      TextDirection? textDirection,
      String script = 'Latn',
      TextDirection? meaningTextDirection,
    }) => _wrap(
      size: const Size(390, 220),
      Stack(
        children: [
          if (below != null)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: below,
              ),
            ),
          Positioned.fill(
            child: TownWordMeaningBubble(
              anchor: anchor,
              word: word,
              meaning: 'water',
              textDirection: textDirection,
              script: script,
              meaningTextDirection: meaningTextDirection,
              onReplay: onReplay,
            ),
          ),
        ],
      ),
    );

    const low = Rect.fromLTWH(155, 144, 80, 44);
    final box = find.byKey(TownWordMeaningBubble.bubbleKey);

    /// Where the tail's tip is, in the bubble's coordinates.
    Offset tip(WidgetTester tester) {
      final paths = <Path>[];
      expect(
        find.ancestor(of: box, matching: find.byType(CustomPaint)).first,
        paints..everything((method, arguments) {
          if (method == #drawPath) paths.add(arguments[0] as Path);
          return true;
        }),
      );
      // The tail is painted last: its fill, then its outline.
      final bounds = paths[paths.length - 2].getBounds();
      final down = bounds.bottom > tester.getSize(box).height;
      return Offset(bounds.center.dx, down ? bounds.bottom : bounds.top);
    }

    testWidgets('sits 8 px above the word with its tail on it', (tester) async {
      await tester.pumpWidget(bubble(low, onReplay: () {}));
      final rect = tester.getRect(box);
      expect(rect.bottom, closeTo(low.top - 8, 0.01));
      expect(rect.center.dx, closeTo(low.center.dx, 0.01));
      final point = tip(tester);
      expect(rect.left + point.dx, closeTo(low.center.dx, 0.01));
      expect(rect.top + point.dy, greaterThan(rect.bottom));
      expect(rect.top + point.dy, lessThanOrEqualTo(low.top));
    });

    testWidgets('goes below a word near the top, tail up', (tester) async {
      const high = Rect.fromLTWH(20, 10, 60, 44);
      await tester.pumpWidget(bubble(high, onReplay: () {}));
      final rect = tester.getRect(box);
      expect(rect.top, closeTo(high.bottom + 8, 0.01));
      expect(rect.left, closeTo(12, 0.01));
      final point = tip(tester);
      expect(rect.left + point.dx, closeTo(high.center.dx, 0.01));
      expect(point.dy, lessThan(0));
    });

    testWidgets('the tail follows the word when the bubble stays put', (
      tester,
    ) async {
      await tester.pumpWidget(
        bubble(const Rect.fromLTWH(20, 144, 44, 44), onReplay: () {}),
      );
      final first = tester.getRect(box);
      final firstTip = tip(tester).dx;
      await tester.pumpWidget(
        bubble(const Rect.fromLTWH(30, 144, 44, 44), onReplay: () {}),
      );
      expect(tester.getRect(box), first);
      expect(tip(tester).dx, closeTo(firstTip + 10, 0.01));
    });

    testWidgets('replay is a 48 px button of its own', (tester) async {
      final handle = tester.ensureSemantics();
      var plays = 0;
      await tester.pumpWidget(bubble(low, onReplay: () => plays++));
      final replay = find.byKey(TownWordMeaningBubble.replayKey);
      expect(tester.getSize(replay).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(replay).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(_disc(replay)), const Size(44, 44));
      await tester.tap(replay);
      expect(plays, 1);
      expect(find.bySemanticsLabel('agua, water'), findsOneWidget);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Play again'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.label, 'Play again');

      await tester.pumpWidget(bubble(low));
      expect(replay, findsNothing);
      handle.dispose();
    });

    testWidgets('a tap outside the bubble goes through, inside does not', (
      tester,
    ) async {
      var below = 0;
      await tester.pumpWidget(bubble(low, below: () => below++));
      await tester.tapAt(const Offset(5, 5));
      expect(below, 1);
      await tester.tapAt(tester.getCenter(box));
      expect(below, 1);
    });

    testWidgets('word and meaning each keep their own direction', (
      tester,
    ) async {
      await tester.pumpWidget(
        bubble(
          low,
          word: 'استمع',
          textDirection: TextDirection.rtl,
          script: 'Arab',
          meaningTextDirection: TextDirection.ltr,
        ),
      );
      final word = tester.widget<Text>(find.text('استمع'));
      expect(word.textDirection, TextDirection.rtl);
      expect(
        word.style!.fontFamily,
        'packages/coqui_ui/$nocheFontNotoSansArabic',
      );
      expect(word.style!.color, NocheColors.text);
      final meaning = tester.widget<Text>(find.text('water'));
      expect(meaning.textDirection, TextDirection.ltr);
      expect(meaning.style!.color, NocheColors.label);
    });
  });

  group('TownCaptionWord', () {
    testWidgets('a one-letter word is 44 tall at its natural width and taps', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          Center(
            child: TownCaptionWord(text: 'y', onTap: () => taps++),
          ),
        ),
      );
      final size = tester.getSize(find.byType(TownCaptionWord));
      expect(size.height, greaterThanOrEqualTo(TownHud.captionWordHeight));
      expect(size.width, lessThan(TownHud.captionWordHeight));
      final text = tester.renderObject<RenderParagraph>(find.text('y'));
      expect(size.width, closeTo(text.size.width + 7, 0.001));
      await tester.tapAt(
        tester.getRect(find.byType(TownCaptionWord)).topLeft +
            const Offset(2, 2),
      );
      expect(taps, 1);
    });

    group('syllables', () {
      Future<void> pumpWord(
        WidgetTester tester, {
        List<String> syllables = const ['Ma', 'mi?'],
        Set<int> lit = const {0},
        double width = 390,
        VoidCallback? onTap,
      }) => tester.pumpWidget(
        _wrap(
          Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: width,
              child: TownCaptionWord(
                text: 'Mami?',
                syllables: syllables,
                litSyllables: lit,
                onTap: onTap ?? () {},
              ),
            ),
          ),
        ),
      );

      Finder richText() => find.descendant(
        of: find.byType(TownCaptionWord),
        matching: find.byType(RichText),
      );

      List<TextSpan> spans(WidgetTester tester) =>
          // Text.rich puts the caption's own span inside one that holds the style.
          ((tester.widget<RichText>(richText()).text as TextSpan)
                      .children!
                      .single
                  as TextSpan)
              .children!
              .cast<TextSpan>();

      testWidgets('one RichText that never wraps', (tester) async {
        await pumpWord(tester);
        expect(richText(), findsOneWidget);
        final widget = tester.widget<RichText>(richText());
        expect(widget.softWrap, isFalse);
        expect(widget.maxLines, 1);
        expect((widget.text as TextSpan).toPlainText(), 'Ma — mi?');
      });

      testWidgets('separator, lit and unlit colours', (tester) async {
        await pumpWord(tester);
        final children = spans(tester);
        expect(children.map((c) => c.text), ['Ma', ' — ', 'mi?']);
        expect(children[0].style!.color, NocheColors.next);
        expect(children[1].style!.color, NocheColors.label);
        // Unlit: the base style's colour.
        expect(children[2].style, isNull);
        final rich = tester.widget<RichText>(richText());
        expect((rich.text as TextSpan).style!.color, NocheColors.text);

        await pumpWord(tester, lit: const {0, 1});
        final all = spans(tester);
        expect(all[0].style!.color, NocheColors.next);
        expect(all[2].style!.color, NocheColors.next);
        await pumpWord(tester, lit: const {});
        final none = spans(tester);
        expect(none[0].style, isNull);
        expect(none[2].style, isNull);
      });

      testWidgets('stays one line in a narrow box', (tester) async {
        await pumpWord(
          tester,
          syllables: const ['Mu', 'cho', 'gus', 'ta', 'ria', 'mos'],
          lit: const {1},
          width: 30,
        );
        final paragraph = tester.renderObject<RenderParagraph>(richText());
        final length = paragraph.text.toPlainText().length;
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: length),
        );
        expect(boxes.map((b) => b.top).toSet(), hasLength(1));
      });

      testWidgets('fewer than two syllables is the plain Text', (tester) async {
        for (final one in [
          const <String>[],
          const ['Mami?'],
        ]) {
          await pumpWord(tester, syllables: one);
          final text = find.descendant(
            of: find.byType(TownCaptionWord),
            matching: find.text('Mami?'),
          );
          expect(text, findsOneWidget);
          final widget = tester.widget<Text>(text);
          expect(widget.data, 'Mami?');
          expect(widget.style!.color, NocheColors.text);
          expect(widget.softWrap, isNull);
          expect(widget.maxLines, isNull);
        }
      });

      testWidgets('the semantics label is text', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpWord(tester);
        final data = tester
            .getSemantics(find.bySemanticsLabel('Mami?'))
            .getSemanticsData();
        expect(data.label, 'Mami?');
        expect(data.flagsCollection.isButton, isTrue);
        handle.dispose();
      });
    });

    testWidgets('selected: chip, blue underline and semantics', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TownCaptionWord(text: 'agua', selected: true, onTap: () {}),
                TownCaptionWord(text: 'por', onTap: () {}),
              ],
            ),
          ),
        ),
      );
      final marked = find.descendant(
        of: find.widgetWithText(TownCaptionWord, 'agua'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == NocheColors.chip,
        ),
      );
      expect(marked, findsOneWidget);
      final border =
          (tester.widget<DecoratedBox>(marked).decoration as BoxDecoration)
                  .border!
              as Border;
      expect(border.bottom.color, NocheColors.listening);
      expect(border.bottom.width, 2);

      final selected = tester
          .getSemantics(find.bySemanticsLabel('agua'))
          .getSemanticsData();
      expect(selected.flagsCollection.isButton, isTrue);
      expect(selected.flagsCollection.isToggled, Tristate.isTrue);
      final plain = tester
          .getSemantics(find.bySemanticsLabel('por'))
          .getSemanticsData();
      expect(plain.flagsCollection.isToggled, Tristate.none);
      handle.dispose();
    });
  });

  group('TownSurfaceTray', () {
    const anchor = Rect.fromLTWH(135, 400, 120, 40);

    Widget tray({
      ValueChanged<String>? onItemTap,
      VoidCallback? onDismiss,
      VoidCallback? onPutDown,
      Rect? at = anchor,
      bool putDownHighlighted = false,
      TextDirection textDirection = TextDirection.ltr,
      VoidCallback? below,
    }) => _wrap(
      textDirection: textDirection,
      size: const Size(390, 560),
      Stack(
        children: [
          if (below != null)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: below,
              ),
            ),
          Positioned.fill(
            child: TownSurfaceTray(
              items: _items(),
              onItemTap: onItemTap ?? (_) {},
              onDismiss: onDismiss,
              onPutDown: onPutDown,
              putDownHighlighted: putDownHighlighted,
              anchor: at,
              semanticLabel: 'Side table',
            ),
          ),
        ],
      ),
    );

    Finder tile(String id) => find.byKey(TownSurfaceTray.tileKey(id));

    testWidgets('56 px tiles report their ids, dimmed ones too', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final tapped = <String>[];
      await tester.pumpWidget(tray(onItemTap: tapped.add));
      for (final id in ['glass', 'bottle', 'letter', 'cup']) {
        expect(tester.getSize(tile(id)), const Size(56, 56), reason: id);
        await tester.tap(tile(id));
      }
      expect(tapped, ['glass', 'bottle', 'letter', 'cup']);
      expect(find.bySemanticsLabel('Side table'), findsOneWidget);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Empty glass'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.label, 'Empty glass');
      handle.dispose();
    });

    testWidgets('highlighted, dimmed and badge looks', (tester) async {
      await tester.pumpWidget(tray());
      final gold = _foreground(tester, tile('glass')).border! as Border;
      expect(gold.top.color, NocheColors.next);
      expect(gold.top.width, 2.5);
      final plain = _foreground(tester, tile('bottle')).border! as Border;
      expect(plain.top.color, NocheColors.bar);
      expect(plain.top.width, 1);

      double opacity(String id) => tester
          .widget<Opacity>(
            find.descendant(of: tile(id), matching: find.byType(Opacity)),
          )
          .opacity;
      expect(opacity('letter'), 0.45);
      expect(opacity('bottle'), 1);

      final badge = tester.getRect(find.byType(NocheNumberBadge));
      final cup = tester.getRect(tile('cup'));
      expect(badge.top, cup.top - 4);
      expect(badge.right, cup.right + 4);
    });

    testWidgets('the put-down slot comes last and fires', (tester) async {
      var put = 0;
      await tester.pumpWidget(tray(onPutDown: () => put++));
      final slot = find.byKey(TownSurfaceTray.putDownKey);
      expect(tester.getSize(slot), const Size(56, 56));
      expect(
        tester.getCenter(slot).dx,
        greaterThan(tester.getCenter(tile('cup')).dx),
      );
      var border = _foreground(tester, slot).border! as Border;
      expect(border.top.color, NocheColors.bar);
      expect(border.top.width, 2);
      await tester.tap(slot);
      expect(put, 1);

      await tester.pumpWidget(tray(onPutDown: () {}, putDownHighlighted: true));
      border = _foreground(tester, slot).border! as Border;
      expect(border.top.color, NocheColors.next);
      expect(border.top.width, 2.5);

      await tester.pumpWidget(tray());
      expect(slot, findsNothing);
    });

    testWidgets('a tap outside dismisses; on the card\'s padding it does not', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var dismissed = 0;
      await tester.pumpWidget(tray(onDismiss: () => dismissed++));
      await tester.tapAt(const Offset(5, 5));
      expect(dismissed, 1);
      // 4 px outside the first tile is the card's own padding.
      await tester.tapAt(
        tester.getRect(tile('glass')).centerLeft - const Offset(4, 0),
      );
      expect(dismissed, 1);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Close'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets('with no onDismiss only the card takes touches', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var below = 0;
      await tester.pumpWidget(tray(below: () => below++));
      expect(find.byKey(TownSurfaceTray.barrierKey), findsNothing);
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      expect(below, 1);
      // 4 px outside the first tile is the card's own padding.
      await tester.tapAt(
        tester.getRect(tile('glass')).centerLeft - const Offset(4, 0),
      );
      expect(below, 1);
      handle.dispose();
    });

    testWidgets('sits above the anchor, or at the bottom without one', (
      tester,
    ) async {
      await tester.pumpWidget(tray());
      // The card is 8 px of padding and a 1 px border round the tiles.
      var card = tester.getRect(find.byType(Wrap)).inflate(9);
      expect(card.bottom, closeTo(anchor.top - 8, 0.01));
      expect(card.center.dx, closeTo(anchor.center.dx, 0.01));

      await tester.pumpWidget(tray(at: null));
      card = tester.getRect(find.byType(Wrap)).inflate(9);
      expect(card.bottom, closeTo(560 - 16, 0.01));
      expect(card.center.dx, closeTo(195, 0.01));
    });

    testWidgets('left to right and right to left order', (tester) async {
      await tester.pumpWidget(tray());
      expect(
        tester.getCenter(tile('glass')).dx,
        lessThan(tester.getCenter(tile('cup')).dx),
      );
      await tester.pumpWidget(tray(textDirection: TextDirection.rtl));
      for (final id in ['bottle', 'letter', 'cup']) {
        expect(
          tester.getCenter(tile('glass')).dx,
          greaterThan(tester.getCenter(tile(id)).dx),
          reason: id,
        );
      }
    });
  });

  group('Town HUD gallery 48x48 touch audit & goldens', () {
    const captureHeight = 1100.0;

    Future<Finder> pumpGallery(WidgetTester tester, {required bool rtl}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, captureHeight);
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, captureHeight),
            devicePixelRatio: 1,
            disableAnimations: true,
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Align(
              alignment: AlignmentDirectional.topCenter,
              child: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: NocheColors.ground,
                  child: SizedBox(
                    width: 390,
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: TownHudGalleryPage(rtl: rtl, scrollable: false),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Not pumpAndSettle: the touch ring would be over.
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(_ring(tester).color.a, closeTo(0.6, 0.01));
      expect(
        tester.getSize(find.byType(TownHudGalleryPage)).height,
        lessThanOrEqualTo(captureHeight),
      );
      return find.byKey(key);
    }

    /// Every target is 48 x 48 or more, but a caption word, which is only
    /// 44 tall (its width is its text's).
    int auditTouchTargets(WidgetTester tester, String label) {
      var checked = 0;
      for (final element in find.byType(GestureDetector).evaluate()) {
        final gd = element.widget as GestureDetector;
        if (gd.onTap == null) continue;
        final ro = element.renderObject;
        if (ro is! RenderBox || !ro.hasSize) continue;
        final word =
            element.findAncestorWidgetOfExactType<TownCaptionWord>() != null;
        final least = word ? TownHud.captionWordHeight : NocheSize.touch;
        checked++;
        if (!word) {
          expect(
            ro.size.width,
            greaterThanOrEqualTo(least),
            reason: '$label GestureDetector width ${ro.size.width} < $least',
          );
        }
        expect(
          ro.size.height,
          greaterThanOrEqualTo(least),
          reason: '$label GestureDetector height ${ro.size.height} < $least',
        );
      }

      final words = {
        for (final w in tester.widgetList<TownCaptionWord>(
          find.byType(TownCaptionWord),
        ))
          w.text,
      };
      final handle = tester.ensureSemantics();
      try {
        var labelled = 0;
        void visit(SemanticsNode node, String above) {
          final data = node.getSemanticsData();
          // A Pressable's own tap node sits unnamed inside the named one.
          final name = data.label.isEmpty ? above : data.label;
          if (data.hasAction(SemanticsAction.tap)) {
            if (data.label.isNotEmpty) labelled++;
            final word = words.contains(name);
            final least = word ? TownHud.captionWordHeight : NocheSize.touch;
            if (!word) {
              expect(
                node.rect.width,
                greaterThanOrEqualTo(least),
                reason: '$label semantics "$name" width < $least',
              );
            }
            expect(
              node.rect.height,
              greaterThanOrEqualTo(least),
              reason: '$label semantics "$name" height < $least',
            );
          }
          node.visitChildren((child) {
            visit(child, name);
            return true;
          });
        }

        void visitOwner(PipelineOwner owner) {
          final root = owner.semanticsOwner?.rootSemanticsNode;
          if (root != null) visit(root, '');
          owner.visitChildren(visitOwner);
        }

        visitOwner(tester.binding.rootPipelineOwner);
        // Every audited target but the card, which says nothing.
        expect(labelled, checked - 1);
      } finally {
        handle.dispose();
      }
      return checked;
    }

    Future<void> golden(Finder page, String name) async {
      final matches = matchesGoldenFile('goldens/town_hud_$name.png');
      if (!_dumpGoldens) {
        await expectLater(page, matches);
        return;
      }
      final before = autoUpdateGoldenFiles;
      autoUpdateGoldenFiles = true;
      try {
        await expectLater(page, matches);
      } finally {
        autoUpdateGoldenFiles = before;
      }
      final text = base64Encode(
        File('test/goldens/town_hud_$name.png').readAsBytesSync(),
      );
      const size = 3000;
      final count = (text.length / size).ceil();
      // ignore: avoid_print
      print('TOWN_HUD_GOLDEN_BEGIN town_hud_$name.png');
      for (var i = 0; i < count; i++) {
        final chunk = text.substring(
          i * size,
          math.min((i + 1) * size, text.length),
        );
        // ignore: avoid_print
        print('TOWN_HUD_GOLDEN $name ${i + 1}/$count $chunk');
      }
      // ignore: avoid_print
      print('TOWN_HUD_GOLDEN_END town_hud_$name.png');
    }

    for (final (rtl, name) in const [(false, 'ltr'), (true, 'rtl')]) {
      testWidgets('$name gallery passes the touch audit & matches golden', (
        tester,
      ) async {
        final page = await pumpGallery(tester, rtl: rtl);
        // 2 round + 3 goal buttons; 4 words + replay + the syllable word;
        // barrier, card, 4 tiles and the put-down slot.
        expect(auditTouchTargets(tester, name.toUpperCase()), 18);
        await golden(page, name);
      });
    }
  });
}
