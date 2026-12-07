// The design-owned inputs textDirection, script and locale: the gallery page goldens and PressScaleLock.
import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/script_inputs.dart';

const Size _phone = Size(390, 844);

/// Loads the fonts the script inputs widgets draw with.
Future<void> loadScriptInputsFonts() async {
  final roboto = FontLoader('packages/coqui_ui/Roboto');
  for (final path in coquiFontFiles.values) {
    roboto.addFont(
      Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
    );
  }
  await roboto.load();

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

/// [child] on a still phone screen.
Widget _screen(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
}) => Directionality(
  textDirection: textDirection,
  child: MediaQuery(
    data: const MediaQueryData(
      size: _phone,
      devicePixelRatio: 1,
      disableAnimations: true,
    ),
    child: Material(color: NocheColors.lessonGround, child: child),
  ),
);

void _usePhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _phone;
  addTearDown(tester.view.reset);
}

/// Pumps one script inputs page as its golden captures it, and returns what the golden captures.
Future<Finder> pumpScriptInputsPage(
  WidgetTester tester, {
  required bool rtl,
}) async {
  _usePhone(tester);
  final key = GlobalKey();
  await tester.pumpWidget(
    _screen(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      RepaintBoundary(
        key: key,
        child: ScriptInputsGalleryPage(rtl: rtl),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  return find.byKey(key);
}

/// A descendant that must keep whole-number scaling: it attaches to the nearest [PressScaleLock].
class _Locker extends StatefulWidget {
  const _Locker();

  @override
  State<_Locker> createState() => _LockerState();
}

class _LockerState extends State<_Locker> {
  PressScaleLock? _lock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PressScaleLock.maybeOf(context);
    if (next?.owner != _lock?.owner) {
      _lock?.detach();
      _lock = next;
      _lock?.attach();
    }
  }

  @override
  void dispose() {
    _lock?.detach();
    _lock = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 64, height: 64);
}

/// The press scale of the [Pressable] with [key] (its own transform is the first one under it).
double _scaleOf(WidgetTester tester, Key key) => tester
    .widget<Transform>(
      find
          .descendant(of: find.byKey(key), matching: find.byType(Transform))
          .first,
    )
    .transform
    .storage[0];

/// Holds a finger on [target] until the press has run, calls [whileDown], and lets go.
Future<void> _press(
  WidgetTester tester,
  Finder target,
  void Function() whileDown,
) async {
  final gesture = await tester.startGesture(tester.getCenter(target));
  await tester.pump(kPressTimeout);
  await tester.pump(NocheMotion.press);
  whileDown();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// With reduced motion nothing scales, so the lock tests run with motion on.
Widget _moving(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(disableAnimations: false),
    child: Center(child: child),
  ),
);

void main() {
  setUpAll(loadScriptInputsFonts);

  group('script inputs gallery goldens', () {
    for (final (rtl, name) in const [(false, 'ltr'), (true, 'rtl')]) {
      testWidgets('$name page', (tester) async {
        final page = await pumpScriptInputsPage(tester, rtl: rtl);
        await expectLater(
          page,
          matchesGoldenFile('goldens/script_inputs_$name.png'),
        );
      });
    }
  });

  group('PressScaleLock', () {
    testWidgets(
      'an attached descendant stops the press scale; detach brings it back',
      (tester) async {
        const target = ValueKey('target');
        Widget build({required bool locked}) => _moving(
          Pressable(
            key: target,
            onPressed: () {},
            builder: (context, _) => locked
                ? const _Locker()
                : const SizedBox(width: 64, height: 64),
          ),
        );

        await tester.pumpWidget(build(locked: true));
        final state = tester.state(find.byKey(target));
        await _press(tester, find.byKey(target), () {
          expect(_scaleOf(tester, target), closeTo(1.0, 1e-6));
        });

        await tester.pumpWidget(build(locked: false));
        expect(find.byType(_Locker), findsNothing);
        expect(tester.state(find.byKey(target)), same(state));
        await _press(tester, find.byKey(target), () {
          expect(
            _scaleOf(tester, target),
            closeTo(NocheMotion.pressScale, 1e-6),
          );
        });
      },
    );

    testWidgets('in nested Pressables both stop, through the parent chain', (
      tester,
    ) async {
      const outer = ValueKey('outer');
      const inner = ValueKey('inner');
      const outerOnly = ValueKey('outer only');
      Widget build({required bool locked}) => _moving(
        Pressable(
          key: outer,
          onPressed: () {},
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(key: outerOnly, width: 48, height: 64),
              Pressable(
                key: inner,
                onPressed: () {},
                builder: (context, _) => locked
                    ? const _Locker()
                    : const SizedBox(width: 64, height: 64),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(build(locked: true));
      await _press(tester, find.byKey(inner), () {
        expect(_scaleOf(tester, inner), closeTo(1.0, 1e-6));
        expect(_scaleOf(tester, outer), closeTo(1.0, 1e-6));
      });
      await _press(tester, find.byKey(outerOnly), () {
        expect(_scaleOf(tester, outer), closeTo(1.0, 1e-6));
      });

      await tester.pumpWidget(build(locked: false));
      await _press(tester, find.byKey(inner), () {
        expect(_scaleOf(tester, inner), closeTo(NocheMotion.pressScale, 1e-6));
      });
      await _press(tester, find.byKey(outerOnly), () {
        expect(_scaleOf(tester, outer), closeTo(NocheMotion.pressScale, 1e-6));
      });
    });
  });
}
