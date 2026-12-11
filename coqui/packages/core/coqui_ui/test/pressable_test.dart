import 'dart:ui' show PointerDeviceKind, SemanticsAction, Tristate;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(
  Widget child, {
  TextDirection direction = TextDirection.ltr,
  NavigationMode navigationMode = NavigationMode.traditional,
}) => Directionality(
  textDirection: direction,
  child: MediaQuery(
    data: MediaQueryData(
      navigationMode: navigationMode,
      size: const Size(390, 844),
      devicePixelRatio: 1,
      disableAnimations: true,
    ),
    // What WidgetsApp gives an app: Tab moves the focus.
    child: Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.tab): NextFocusIntent(),
      },
      child: Actions(
        actions: {NextFocusIntent: NextFocusAction()},
        child: FocusScope(
          autofocus: true,
          child: FocusTraversalGroup(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: child,
            ),
          ),
        ),
      ),
    ),
  ),
);

Widget _box({double size = 48, Key? key}) => SizedBox.square(
  key: key,
  dimension: size,
  child: const ColoredBox(color: NocheColors.panel),
);

Finder _rimPaint() => find.descendant(
  of: find.byType(Pressable),
  matching: find.byType(CustomPaint),
);

void _highlightTraditional() {
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );
}

/// Draws a [Pressable]'s ring and rim over [box].
Widget _pressable({
  VoidCallback? onPressed,
  bool disc = false,
  double rimInset = 0,
  BorderRadiusGeometry? rimRadius,
  Widget? child,
  Key? key,
}) => rimRadius == null
    ? Pressable(
        key: key,
        onPressed: onPressed,
        disc: disc,
        rimInset: rimInset,
        semanticLabel: 'p',
        builder: (_, _) => child ?? _box(),
      )
    : Pressable(
        key: key,
        onPressed: onPressed,
        disc: disc,
        rimInset: rimInset,
        rimRadius: rimRadius,
        semanticLabel: 'p',
        builder: (_, _) => child ?? _box(),
      );

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  Widget build(BuildContext context) => _box();
}

void main() {
  group('Tab and keys', () {
    testWidgets('Tab reaches enabled ones in reading order, skips disabled', (
      tester,
    ) async {
      final pressed = <String>[];
      Widget one(String name, {bool enabled = true}) => Pressable(
        onPressed: enabled ? () => pressed.add(name) : null,
        semanticLabel: name,
        builder: (_, _) => _box(),
      );
      await tester.pumpWidget(
        _wrap(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [one('a'), one('b', enabled: false), one('c')],
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, ['a', 'c']);
    });

    for (final (name, key) in [
      ('Enter', LogicalKeyboardKey.enter),
      ('numpad Enter', LogicalKeyboardKey.numpadEnter),
      ('Space', LogicalKeyboardKey.space),
    ]) {
      testWidgets('$name presses once', (tester) async {
        var pressed = 0;
        await tester.pumpWidget(_wrap(_pressable(onPressed: () => pressed++)));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(key);
        expect(pressed, 1);
      });
    }

    testWidgets('tapping still works', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(_wrap(_pressable(onPressed: () => pressed++)));
      await tester.tap(find.byType(Pressable));
      expect(pressed, 1);
    });
  });

  group('focus ring and hover rim', () {
    testWidgets('a focused disc shows a 2 px NocheColors.next circle', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {}, disc: true)));
      expect(
        tester.renderObject(_rimPaint().first),
        isNot(paints..circle()),
        reason: 'nothing at rest',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints..circle(color: NocheColors.next, strokeWidth: 2),
      );
    });

    testWidgets('a focused box shows the rounded rect', (tester) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final render = tester.renderObject(_rimPaint().first);
      expect(
        render,
        paints..drrect(
          outer: RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(16)),
          inner: RRect.fromLTRBR(2, 2, 46, 46, const Radius.circular(14)),
          color: NocheColors.next,
        ),
      );
      expect(render, isNot(paints..circle()));
    });

    testWidgets('rimRadius shapes the ring and rimInset deflates it', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(
        _wrap(
          _pressable(
            onPressed: () {},
            rimInset: 2,
            rimRadius: BorderRadius.circular(8),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // The stroke lies inside the box deflated by the inset.
      expect(
        tester.renderObject(_rimPaint().first),
        paints..drrect(
          outer: RRect.fromLTRBR(2, 2, 46, 46, const Radius.circular(8)),
          inner: RRect.fromLTRBR(4, 4, 44, 44, const Radius.circular(6)),
          color: NocheColors.next,
        ),
      );
    });

    testWidgets('a disc ring lies on the inset disc', (tester) async {
      _highlightTraditional();
      await tester.pumpWidget(
        _wrap(_pressable(onPressed: () {}, disc: true, rimInset: 2)),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints..circle(
          x: 24,
          y: 24,
          radius: 21,
          color: NocheColors.next,
          strokeWidth: 2,
        ),
      );
    });

    testWidgets('a mouse over it shows the 1 px rim, away clears it', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(tester.renderObject(_rimPaint().first), isNot(paints..drrect()));
      await mouse.moveTo(const Offset(24, 24));
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints..drrect(
          outer: RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(16)),
          inner: RRect.fromLTRBR(1, 1, 47, 47, const Radius.circular(15)),
          color: NocheColors.label,
        ),
      );
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump();
      expect(tester.renderObject(_rimPaint().first), isNot(paints..drrect()));
    });

    testWidgets('focus wins over hover', (tester) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(24, 24));
      addTearDown(mouse.removePointer);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final render = tester.renderObject(_rimPaint().first);
      expect(
        render,
        paints..drrect(
          outer: RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(16)),
          inner: RRect.fromLTRBR(2, 2, 46, 46, const Radius.circular(14)),
          color: NocheColors.next,
        ),
      );
      expect(
        render,
        isNot(
          paints..drrect(
            outer: RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(16)),
            inner: RRect.fromLTRBR(1, 1, 47, 47, const Radius.circular(15)),
            color: NocheColors.label,
          ),
        ),
      );
    });

    testWidgets('the size is the same at rest, focused and hovered', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(
        _wrap(_pressable(onPressed: () {}, disc: true, rimInset: 2)),
      );
      final rest = tester.getSize(find.byType(Pressable));
      expect(rest, const Size(48, 48));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(24, 24));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(tester.getSize(find.byType(Pressable)), rest);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tester.getSize(find.byType(Pressable)), rest);
    });

    testWidgets('the rim takes no touch', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(_wrap(_pressable(onPressed: () => pressed++)));
      final paint = tester.renderObject<RenderCustomPaint>(_rimPaint().first);
      expect(paint.foregroundPainter!.hitTest(const Offset(24, 24)), isFalse);
      await tester.tapAt(const Offset(24, 24));
      expect(pressed, 1);
    });
  });

  group('disabled', () {
    testWidgets('never focused by Tab, no rim on hover, cursor defers', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tester.renderObject(_rimPaint().first), isNot(paints..drrect()));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(24, 24));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(tester.renderObject(_rimPaint().first), isNot(paints..drrect()));
      final region = tester.widget<MouseRegion>(
        find
            .descendant(
              of: find.byType(Pressable),
              matching: find.byType(MouseRegion),
            )
            .first,
      );
      expect(region.cursor, MouseCursor.defer);
      expect(tester.getSize(find.byType(Pressable)), const Size(48, 48));
    });

    testWidgets('semantics are a disabled button and nothing about focus', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
      final data = tester
          .getSemantics(find.bySemanticsLabel('p'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isFalse);
      expect(data.flagsCollection.isFocused, Tristate.none);
      expect(data.hasAction(SemanticsAction.focus), isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('enabled semantics say focusable, with no focus action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      final data = tester
          .getSemantics(find.bySemanticsLabel('p'))
          .getSemanticsData();
      expect(data.flagsCollection.isFocused, Tristate.isFalse);
      // No accessibility focus action: it must not move the keyboard focus.
      expect(data.hasAction(SemanticsAction.focus), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = tester
          .getSemantics(find.bySemanticsLabel('p'))
          .getSemanticsData();
      expect(focused.flagsCollection.isFocused, Tristate.isTrue);
      handle.dispose();
    });

    testWidgets('turning it on and off keeps the builder child alive', (
      tester,
    ) async {
      State<_Probe> probe() => tester.state<State<_Probe>>(find.byType(_Probe));
      await tester.pumpWidget(
        _wrap(_pressable(onPressed: null, child: const _Probe())),
      );
      final first = probe();
      await tester.pumpWidget(
        _wrap(_pressable(onPressed: () {}, child: const _Probe())),
      );
      expect(identical(probe(), first), isTrue);
      await tester.pumpWidget(
        _wrap(_pressable(onPressed: null, child: const _Probe())),
      );
      expect(identical(probe(), first), isTrue);
    });

    testWidgets('going disabled while focused clears the ring', (tester) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints..drrect(color: NocheColors.next),
      );
      await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
      await tester.pump();
      expect(tester.renderObject(_rimPaint().first), isNot(paints..drrect()));
    });
  });

  group('review fixes', () {
    testWidgets('Space and Enter in a focused field are not taken', (
      tester,
    ) async {
      var pressed = 0;
      final seen = <LogicalKeyboardKey>[];
      final fieldNode = FocusNode();
      addTearDown(fieldNode.dispose);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _wrap(
          _pressable(
            onPressed: () => pressed++,
            child: SizedBox(
              width: 200,
              height: 48,
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent) seen.add(event.logicalKey);
                  return KeyEventResult.ignored;
                },
                child: EditableText(
                  controller: controller,
                  focusNode: fieldNode,
                  style: const TextStyle(color: NocheColors.text),
                  cursorColor: NocheColors.text,
                  backgroundCursorColor: NocheColors.panel,
                ),
              ),
            ),
          ),
        ),
      );
      fieldNode.requestFocus();
      await tester.pump();
      expect(fieldNode.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, 0);
      // The field's own subtree still sees both keys, and still types.
      expect(seen, [LogicalKeyboardKey.space, LogicalKeyboardKey.enter]);
      await tester.enterText(find.byType(EditableText), 'a b');
      expect(controller.text, 'a b');
      expect(pressed, 0);
    });

    testWidgets('key repeat does not press again', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(_wrap(_pressable(onPressed: () => pressed++)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(pressed, 1);
    });

    testWidgets('directional navigation: a disabled one is never focused', (
      tester,
    ) async {
      final pressed = <String>[];
      final b = GlobalKey();
      Widget one(String name, {bool enabled = true, Key? key}) => Pressable(
        key: key,
        onPressed: enabled ? () => pressed.add(name) : null,
        semanticLabel: name,
        builder: (_, _) => _box(),
      );
      await tester.pumpWidget(
        _wrap(
          navigationMode: NavigationMode.directional,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              one('a'),
              one('b', enabled: false, key: b),
              one('c'),
            ],
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, ['a', 'c']);
      final node = tester
          .widget<Focus>(
            find
                .descendant(of: find.byKey(b), matching: find.byType(Focus))
                .first,
          )
          .focusNode!;
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isFalse);
      expect(node.canRequestFocus, isFalse);
      // The focus stayed where it was (on c); b never took it.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(pressed, ['a', 'c', 'c']);
    });

    testWidgets('disabling the focused one drops its focus', (tester) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      final node = tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byType(Pressable),
                  matching: find.byType(Focus),
                )
                .first,
          )
          .focusNode!;
      expect(node.hasPrimaryFocus, isTrue);
      await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
      await tester.pump();
      expect(node.hasFocus, isFalse);
    });

    testWidgets('a focused box has the next ring and a ground keyline', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints
          ..drrect(color: NocheColors.next)
          ..rrect(
            rrect: RRect.fromLTRBR(
              2.5,
              2.5,
              45.5,
              45.5,
              const Radius.circular(13.5),
            ),
            color: NocheColors.ground,
            strokeWidth: 1,
          ),
      );
    });

    testWidgets('a focused disc has the next ring and a ground keyline', (
      tester,
    ) async {
      _highlightTraditional();
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {}, disc: true)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        paints
          ..circle(color: NocheColors.next, strokeWidth: 2)
          ..circle(radius: 21.5, color: NocheColors.ground, strokeWidth: 1),
      );
    });

    testWidgets('a hovered one has no keyline', (tester) async {
      await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(24, 24));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(
        tester.renderObject(_rimPaint().first),
        isNot(paints..rrect(color: NocheColors.ground)),
      );
    });

    testWidgets(
      'a production outline pill: the rim follows its 24 px corners',
      (tester) async {
        await tester.pumpWidget(
          _wrap(NochePill.outline(label: 'Hola', onPressed: () {})),
        );
        final size = tester.getSize(find.byType(Pressable));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: size.center(Offset.zero));
        addTearDown(mouse.removePointer);
        await tester.pump();
        expect(
          tester.renderObject(_rimPaint().first),
          paints
            ..drrect(
              outer: RRect.fromRectAndRadius(
                Offset.zero & size,
                const Radius.circular(NocheSize.pillRadius),
              ),
              inner: RRect.fromRectAndRadius(
                (Offset.zero & size).deflate(1),
                const Radius.circular(NocheSize.pillRadius - 1),
              ),
              color: NocheColors.line,
            )
            ..drrect(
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
      },
    );

    group('hover by pointer, whatever the highlight mode', () {
      Future<TestGesture> mouse(WidgetTester tester, Offset at) async {
        final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await g.addPointer(location: at);
        addTearDown(g.removePointer);
        return g;
      }

      final rim = paints
        ..drrect(
          outer: RRect.fromLTRBR(0, 0, 48, 48, const Radius.circular(16)),
          inner: RRect.fromLTRBR(1, 1, 47, 47, const Radius.circular(15)),
          color: NocheColors.label,
        );

      testWidgets('a tap elsewhere, then a mouse hover, shows the rim', (
        tester,
      ) async {
        expect(
          FocusManager.instance.highlightStrategy,
          FocusHighlightStrategy.automatic,
        );
        await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
        await tester.tapAt(const Offset(300, 300));
        await tester.pump();
        expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
        final g = await mouse(tester, const Offset(300, 300));
        await g.moveTo(const Offset(24, 24));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), rim);
        await g.moveTo(const Offset(300, 300));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), isNot(rim));
      });

      testWidgets('a resting mouse over a control that becomes enabled', (
        tester,
      ) async {
        await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
        final g = await mouse(tester, const Offset(300, 300));
        await g.moveTo(const Offset(24, 24));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), isNot(rim));
        await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), rim);
      });

      testWidgets('disabling a hovered one hides the rim, enabling shows it', (
        tester,
      ) async {
        await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
        final g = await mouse(tester, const Offset(24, 24));
        await g.moveTo(const Offset(25, 25));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), rim);
        await tester.pumpWidget(_wrap(_pressable(onPressed: null)));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), isNot(rim));
        await tester.pumpWidget(_wrap(_pressable(onPressed: () {})));
        await tester.pump();
        expect(tester.renderObject(_rimPaint().first), rim);
      });
    });
  });
}
