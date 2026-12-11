import 'dart:ui' show PointerDeviceKind;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(
      size: Size(390, 844),
      devicePixelRatio: 1,
      disableAnimations: true,
    ),
    // What WidgetsApp gives an app: Tab and Shift+Tab move the focus.
    child: Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.tab): NextFocusIntent(),
        SingleActivator(LogicalKeyboardKey.tab, shift: true):
            PreviousFocusIntent(),
      },
      child: Actions(
        actions: {
          NextFocusIntent: NextFocusAction(),
          PreviousFocusIntent: PreviousFocusAction(),
        },
        child: FocusScope(
          autofocus: true,
          child: FocusTraversalGroup(child: Material(child: child)),
        ),
      ),
    ),
  ),
);

Future<void> _shiftTab(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

FocusNode _nodeOf(WidgetTester tester, Finder pressable) => tester
    .widget<Focus>(
      find.descendant(of: pressable, matching: find.byType(Focus)).first,
    )
    .focusNode!;

void main() {
  group('NocheSheetOverlay focus scope', () {
    const bg = ValueKey('bg');
    const body = ValueKey('body');
    late StateSetter setOuter;
    var show = false;
    final pressed = <String>[];

    Widget page() => StatefulBuilder(
      builder: (context, set) {
        setOuter = set;
        return Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: AlignmentDirectional.topStart,
              child: Pressable(
                key: bg,
                onPressed: () => pressed.add('bg'),
                semanticLabel: 'bg',
                builder: (_, _) => const SizedBox.square(dimension: 48),
              ),
            ),
            if (show)
              NocheSheetOverlay(
                sheet: NocheSheet(
                  title: 'Sheet',
                  onClose: () => pressed.add('close'),
                  respectSafeArea: false,
                  scrollable: false,
                  child: Pressable(
                    key: body,
                    onPressed: () => pressed.add('body'),
                    semanticLabel: 'body',
                    builder: (_, _) => const SizedBox.square(dimension: 48),
                  ),
                ),
              ),
          ],
        );
      },
    );

    testWidgets('focus moves in, stays in, and comes back', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      show = false;
      pressed.clear();
      await tester.pumpWidget(_app(page()));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      final bgNode = _nodeOf(tester, find.byKey(bg));
      expect(bgNode.hasPrimaryFocus, isTrue);

      setOuter(() => show = true);
      await tester.pump();
      await tester.pump();
      // Focus left the page; Enter does not reach the control behind.
      expect(bgNode.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, isNot(contains('bg')));

      final bodyNode = _nodeOf(tester, find.byKey(body));
      final closeNode = _nodeOf(
        tester,
        find.byWidgetPredicate((w) => w is Pressable && w.disc),
      );
      final seen = <FocusNode>{};
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        expect(bgNode.hasFocus, isFalse, reason: 'Tab $i');
        final f = FocusManager.instance.primaryFocus;
        if (f != null) seen.add(f);
      }
      for (var i = 0; i < 6; i++) {
        await _shiftTab(tester);
        expect(bgNode.hasFocus, isFalse, reason: 'Shift+Tab $i');
        final f = FocusManager.instance.primaryFocus;
        if (f != null) seen.add(f);
      }
      expect(seen, containsAll([bodyNode, closeNode]));

      setOuter(() => show = false);
      await tester.pump();
      await tester.pump();
      expect(bgNode.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed.last, 'bg');
    });
  });

  group('grouped controls: the hover rim follows the drawn contour', () {
    Future<void> hover(WidgetTester tester, Finder at) async {
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: const Offset(380, 800));
      addTearDown(g.removePointer);
      await g.moveTo(tester.getCenter(at));
      await tester.pump();
    }

    testWidgets('NochePillGroup item: 24 px', (tester) async {
      await tester.pumpWidget(
        _app(
          Align(
            alignment: AlignmentDirectional.topStart,
            child: NochePillGroup<int>(
              selected: 0,
              onChanged: (_) {},
              options: const [
                NochePillOption(value: 0, label: 'Uno'),
                NochePillOption(value: 1, label: 'Dos'),
              ],
            ),
          ),
        ),
      );
      final item = find.byType(Pressable).last;
      await hover(tester, item);
      final size = tester.getSize(item);
      expect(
        tester.renderObject(
          find.descendant(of: item, matching: find.byType(CustomPaint)).first,
        ),
        paints..drrect(
          outer: RRect.fromRectAndRadius(
            Offset.zero & size,
            const Radius.circular(NocheSize.pillRadius),
          ),
          inner: RRect.fromRectAndRadius(
            (Offset.zero & size).deflate(1),
            const Radius.circular(NocheSize.pillRadius - 1),
          ),
          color: NocheColors.label,
        ),
      );
    });

    testWidgets('NocheOutlineGroup item: the group borderRadius', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: 300,
              child: NocheOutlineGroup<int>(
                selected: 0,
                onChanged: (_) {},
                borderRadius: 20,
                options: const [
                  NocheOutlineOption(
                    value: 0,
                    child: SizedBox(height: 56, child: Text('Uno')),
                  ),
                  NocheOutlineOption(
                    value: 1,
                    child: SizedBox(height: 56, child: Text('Dos')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final item = find.byType(Pressable).last;
      await hover(tester, item);
      final size = tester.getSize(item);
      expect(
        tester.renderObject(
          find.descendant(of: item, matching: find.byType(CustomPaint)).first,
        ),
        paints..drrect(
          outer: RRect.fromRectAndRadius(
            Offset.zero & size,
            const Radius.circular(20),
          ),
          inner: RRect.fromRectAndRadius(
            (Offset.zero & size).deflate(1),
            const Radius.circular(19),
          ),
          color: NocheColors.label,
        ),
      );
    });
  });

  group('inset speaker discs', () {
    testWidgets('the word bubble replay: 44 px disc in a 48 px box', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Stack(
            children: [
              Positioned.fill(
                child: TownWordMeaningBubble(
                  anchor: const Rect.fromLTWH(100, 400, 80, 44),
                  word: 'agua',
                  meaning: 'water',
                  onReplay: () {},
                ),
              ),
            ],
          ),
        ),
      );
      final replay = find.byKey(TownWordMeaningBubble.replayKey);
      expect(tester.getSize(replay), const Size(48, 48));
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: const Offset(380, 800));
      addTearDown(g.removePointer);
      await g.moveTo(tester.getCenter(replay));
      await tester.pump();
      expect(
        tester.renderObject(
          find.descendant(of: replay, matching: find.byType(CustomPaint)).first,
        ),
        paints
          ..circle(color: NocheColors.panel)
          ..circle(color: NocheColors.bar)
          ..circle(x: 24, y: 24, radius: 21.5, color: NocheColors.label),
      );
    });

    testWidgets('the word-tile speaker: 40 px face in a 48 px box', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: 300,
              child: NocheWordTile(
                word: 'agua',
                onTap: () {},
                onSpeaker: () {},
              ),
            ),
          ),
        ),
      );
      final speaker = find.byWidgetPredicate(
        (w) => w is Pressable && w.rimInset == 4,
      );
      expect(speaker, findsOneWidget);
      expect(tester.getSize(speaker), const Size(48, 48));
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: const Offset(380, 800));
      addTearDown(g.removePointer);
      await g.moveTo(tester.getCenter(speaker));
      await tester.pump();
      expect(
        tester.renderObject(
          find
              .descendant(of: speaker, matching: find.byType(CustomPaint))
              .first,
        ),
        paints..drrect(
          outer: RRect.fromLTRBR(4, 4, 44, 44, const Radius.circular(20)),
          inner: RRect.fromLTRBR(5, 5, 43, 43, const Radius.circular(19)),
          color: NocheColors.label,
        ),
      );
    });
  });
}
