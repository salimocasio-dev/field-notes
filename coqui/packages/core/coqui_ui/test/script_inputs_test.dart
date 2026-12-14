// The design-owned inputs textDirection, script and locale: the gallery page goldens.
import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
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
}
