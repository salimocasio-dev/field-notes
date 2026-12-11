import 'dart:ui' show PointerDeviceKind, SemanticsAction;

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

  group('the overlay takes focus itself, never a field', () {
    Future<void> openOver(
      WidgetTester tester, {
      required Widget body,
      required List<String> pressed,
    }) async {
      late StateSetter set;
      var show = false;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, s) {
              set = s;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Pressable(
                      key: const ValueKey('bg'),
                      onPressed: () => pressed.add('bg'),
                      semanticLabel: 'bg',
                      builder: (_, _) => const SizedBox.square(dimension: 48),
                    ),
                  ),
                  if (show)
                    NocheSheetOverlay(
                      sheet: NocheSheet(
                        title: 'Sheet',
                        respectSafeArea: false,
                        scrollable: false,
                        child: body,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(
        _nodeOf(tester, find.byKey(const ValueKey('bg'))).hasPrimaryFocus,
        isTrue,
      );
      set(() => show = true);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a field as the first item does not get focus on open', (
      tester,
    ) async {
      final pressed = <String>[];
      final fieldNode = FocusNode();
      addTearDown(fieldNode.dispose);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await openOver(
        tester,
        pressed: pressed,
        body: SizedBox(
          height: 48,
          child: EditableText(
            controller: controller,
            focusNode: fieldNode,
            style: const TextStyle(color: NocheColors.text),
            cursorColor: NocheColors.text,
            backgroundCursorColor: NocheColors.panel,
          ),
        ),
      );
      expect(fieldNode.hasFocus, isFalse);
      expect(
        _nodeOf(tester, find.byKey(const ValueKey('bg'))).hasFocus,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, isEmpty);
      // The first Tab moves into the sheet.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(FocusManager.instance.primaryFocus, isNotNull);
      expect(
        _nodeOf(tester, find.byKey(const ValueKey('bg'))).hasFocus,
        isFalse,
      );
    });

    testWidgets(
      'a sheet with nothing focusable still takes focus off the page',
      (tester) async {
        final pressed = <String>[];
        await openOver(tester, pressed: pressed, body: const Text('Only text'));
        expect(
          _nodeOf(tester, find.byKey(const ValueKey('bg'))).hasFocus,
          isFalse,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        expect(pressed, isEmpty);
      },
    );
  });

  group('round 3: stacked sheets and semantics', () {
    Widget sheetOf(String name, List<String> pressed) => NocheSheetOverlay(
      key: ValueKey('overlay$name'),
      sheet: NocheSheet(
        title: 'Sheet $name',
        onClose: () => pressed.add('close$name'),
        respectSafeArea: false,
        scrollable: false,
        child: Pressable(
          key: ValueKey('btn$name'),
          onPressed: () => pressed.add('btn$name'),
          semanticLabel: 'btn$name',
          builder: (_, _) => const SizedBox.square(dimension: 48),
        ),
      ),
    );

    testWidgets(
      'removing a covered sheet leaves focus where the top one put it',
      (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );
        final pressed = <String>[];
        late StateSetter set;
        var a = false;
        var b = false;
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, s) {
                set = s;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.topStart,
                      child: Pressable(
                        key: const ValueKey('bg'),
                        onPressed: () => pressed.add('bg'),
                        semanticLabel: 'bg',
                        builder: (_, _) => const SizedBox.square(dimension: 48),
                      ),
                    ),
                    if (a) sheetOf('A', pressed),
                    if (b) sheetOf('B', pressed),
                  ],
                );
              },
            ),
          ),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        set(() => a = true);
        await tester.pump();
        await tester.pump();
        set(() => b = true);
        await tester.pump();
        await tester.pump();
        // Focus B's button.
        _nodeOf(tester, find.byKey(const ValueKey('btnB'))).requestFocus();
        await tester.pump();
        final bNode = _nodeOf(tester, find.byKey(const ValueKey('btnB')));
        expect(bNode.hasPrimaryFocus, isTrue);

        set(() => a = false);
        await tester.pump();
        await tester.pump();
        expect(bNode.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(pressed, ['btnB']);
      },
    );

    testWidgets('the covered page is out of the semantics tree', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final pressed = <String>[];
      await tester.pumpWidget(
        _app(
          Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: AlignmentDirectional.topStart,
                child: Pressable(
                  onPressed: () {},
                  semanticLabel: 'behind',
                  builder: (_, _) => const SizedBox.square(dimension: 48),
                ),
              ),
              sheetOf('A', pressed),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('behind'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('btnA')), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      handle.dispose();
    });
  });

  testWidgets('an accessibility focus action cannot move keyboard focus onto a '
      'control covered by a sheet in its own container', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final handle = tester.ensureSemantics();
    final pressed = <String>[];
    await tester.pumpWidget(
      _app(
        Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: AlignmentDirectional.topStart,
              child: Pressable(
                key: const ValueKey('behind'),
                onPressed: () => pressed.add('behind'),
                semanticLabel: 'behind',
                builder: (_, _) => const SizedBox.square(dimension: 48),
              ),
            ),
            // The overlay sits in a semantics container of its own, so its
            // BlockSemantics does not cover the page.
            Positioned.fill(
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: NocheSheetOverlay(
                        sheet: NocheSheet(
                          title: 'Sheet',
                          onClose: () => pressed.add('close'),
                          respectSafeArea: false,
                          scrollable: false,
                          child: const Text('Body'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final node = tester.getSemantics(find.bySemanticsLabel('behind'));
    // The covered node is still in the tree, but offers no focus action.
    expect(node.getSemanticsData().hasAction(SemanticsAction.focus), isFalse);
    if (node.getSemanticsData().hasAction(SemanticsAction.focus)) {
      tester.binding.rootPipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.focus,
      );
    }
    await tester.pump();
    final behindNode = _nodeOf(tester, find.byKey(const ValueKey('behind')));
    expect(behindNode.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(pressed, isEmpty);
    expect(behindNode.hasPrimaryFocus, isFalse);
    expect(find.text('Sheet'), findsOneWidget);
    handle.dispose();
  });
}
