// The design-owned inputs textDirection, script and locale: the gallery page goldens, the proof that they draw what
// `language:` drew, PressScaleLock, and the assert.
//
// The parity and assert tests pass the deprecated `language:` input on purpose: it is the old path they compare with.
// ignore_for_file: deprecated_member_use_from_same_package
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/lesson_direction.dart';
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

typedef _Drawn = ({
  List<(String?, TextDirection?, Locale?, String?)> texts,
  Size size,
  Uint8List bytes,
});

/// Pumps [child] afresh and returns what its texts were given and the picture of it.
Future<_Drawn> _draw(WidgetTester tester, Widget child) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    _screen(
      Center(
        child: RepaintBoundary(
          key: key,
          // room for what a widget draws outside its box: a bubble's tail, the mic's halo
          child: ColoredBox(
            color: NocheColors.lessonGround,
            child: Padding(
              padding: const EdgeInsetsDirectional.all(24),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);

  final texts = [
    for (final t in tester.widgetList<Text>(
      find.descendant(of: find.byKey(key), matching: find.byType(Text)),
    ))
      (t.data, t.textDirection, t.locale, t.style?.fontFamily),
  ];
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final out = Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    image.dispose();
    return out;
  });
  return (texts: texts, size: boundary.size, bytes: bytes!);
}

Future<void> _expectSame(
  WidgetTester tester, {
  required Widget old,
  required Widget replacement,
}) async {
  _usePhone(tester);
  final before = await _draw(tester, old);
  final after = await _draw(tester, replacement);
  expect(before.texts, isNotEmpty);
  expect(after.texts, before.texts);
  expect(after.size, before.size);
  expect(after.bytes, equals(before.bytes));
}

typedef _Case = ({
  Language language,
  TextDirection textDirection,
  String script,
  Locale locale,
  String word,
  String line,
});

final List<_Case> _cases = [
  (
    language: Language.spanish,
    textDirection: TextDirection.ltr,
    script: 'Latn',
    locale: const Locale('es'),
    word: 'puerta',
    line: '¡Hola! ¿Quieres bizcocho?',
  ),
  (
    language: lessonDirectionArabicLanguage,
    textDirection: TextDirection.rtl,
    script: 'Arab',
    locale: const Locale('ar'),
    word: 'باب',
    line: 'مرحباً! هل تريد كعكة؟',
  ),
];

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

  group('the new inputs draw what language: drew', () {
    for (final c in _cases) {
      final code = c.language.code;

      for (final sign in [false, true]) {
        testWidgets('$code WordTile ${sign ? 'with sign' : 'plain'}', (
          tester,
        ) async {
          await _expectSame(
            tester,
            old: WordTile(
              word: c.word,
              language: c.language,
              sign: sign,
              onTap: () {},
            ),
            replacement: WordTile(
              word: c.word,
              textDirection: c.textDirection,
              script: c.script,
              locale: c.locale,
              sign: sign,
              onTap: () {},
            ),
          );
        });
      }

      for (final tailSide in [BubbleTailSide.start, BubbleTailSide.end]) {
        for (final dark in [false, true]) {
          testWidgets(
            '$code LessonSpeechBubble ${tailSide.name} ${dark ? 'dark' : 'light'}',
            (tester) async {
              await _expectSame(
                tester,
                old: LessonSpeechBubble(
                  text: c.line,
                  language: c.language,
                  tailSide: tailSide,
                  dark: dark,
                ),
                replacement: LessonSpeechBubble(
                  text: c.line,
                  textDirection: c.textDirection,
                  script: c.script,
                  locale: c.locale,
                  tailSide: tailSide,
                  dark: dark,
                ),
              );
            },
          );
        }
      }

      for (final state in [NocheMicState.ready, NocheMicState.listening]) {
        testWidgets('$code NocheMic ${state.name}', (tester) async {
          await _expectSame(
            tester,
            old: NocheMic(
              state: state,
              language: c.language,
              level: 0.75,
              onPressed: () {},
            ),
            replacement: NocheMic.custom(
              state: state,
              micWords: c.language.micWords,
              script: c.script,
              textDirection: c.textDirection,
              locale: c.locale,
              a11yWords: c.language.a11yWords,
              level: 0.75,
              onPressed: () {},
            ),
          );
        });
      }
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

  group('language: is never mixed with the new inputs', () {
    final mixed = <String, Widget Function()>{
      'WordTile textDirection': () => WordTile(
        word: 'sol',
        language: Language.spanish,
        textDirection: TextDirection.ltr,
      ),
      'WordTile script': () =>
          WordTile(word: 'sol', language: Language.spanish, script: 'Latn'),
      'WordTile locale': () => WordTile(
        word: 'sol',
        language: Language.spanish,
        locale: const Locale('es'),
      ),
      'LessonSpeechBubble textDirection': () => LessonSpeechBubble(
        text: 'Hola',
        language: Language.spanish,
        textDirection: TextDirection.ltr,
      ),
      'LessonSpeechBubble script': () => LessonSpeechBubble(
        text: 'Hola',
        language: Language.spanish,
        script: 'Latn',
      ),
      'LessonSpeechBubble locale': () => LessonSpeechBubble(
        text: 'Hola',
        language: Language.spanish,
        locale: const Locale('es'),
      ),
    };
    for (final entry in mixed.entries) {
      test('${entry.key} with language fails the assert', () {
        expect(entry.value, throwsAssertionError);
      });
    }
  });
}
