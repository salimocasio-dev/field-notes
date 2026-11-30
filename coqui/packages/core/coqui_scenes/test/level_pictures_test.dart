// Every picture of the level check, drawn the way the app draws it: each item of `historia/datos/nivel.json`, each of its
// pictures, made with PictureRef.ofLevel from the review pairs of the sets `datos/curso.json` names (what the content
// catalogue reads), through ScenePictures.of at 96 x 106. None may fail: a picture that cannot be drawn is an empty cell,
// and the question it belongs to cannot be answered. (A comer's pictures once failed only in a browser, a 32-bit multiply
// in its sheet check; the VM never saw it. This test walks the whole check on the VM, the comer pictures' own test runs
// in the browser.)
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/pictures.dart' show PictureFailed;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/content_files.dart';
import 'support/sheet_bundle.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
}

Future<void> show(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(alignment: Alignment.topLeft, child: w),
    ),
  );
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.runAsync(() async => tester.pump());
    await tester.pump();
    if (find.byType(PixelView).evaluate().isNotEmpty ||
        find.byType(PictureFailed).evaluate().isNotEmpty) {
      return;
    }
  }
}

String errorText(WidgetTester tester) => tester
    .widgetList<PictureFailed>(find.byType(PictureFailed))
    .map((w) => '${w.error}')
    .join('\n');

/// The text of a file under historia/, which must be there on the VM.
String file(String path) {
  final text = historiaFile(path);
  expect(text, isNotNull, reason: 'historia/$path is read on the VM');
  return text!;
}

/// The level items and the review pairs as the content catalogue reads them: `datos/nivel.json`, and the items of each
/// review set `datos/curso.json` names (`cual`, files `cuentos/<id>.json`, each `{scene, items}`), in that order.
(List<LevelItem>, List<ReviewPair>) readCheck() {
  final items = [
    for (final q in jsonDecode(file('datos/nivel.json')) as List)
      LevelItem.fromJson(Map<String, dynamic>.from(q as Map)),
  ];
  final curso = jsonDecode(file('datos/curso.json')) as Map<String, dynamic>;
  final pairs = <ReviewPair>[];
  for (final id in (curso['cual'] as List).cast<String>()) {
    final j = jsonDecode(file('cuentos/$id.json')) as Map<String, dynamic>;
    final scene = j['scene'] as String;
    for (final it in j['items'] as List) {
      pairs.add(
        ReviewPair.fromJson(Map<String, dynamic>.from(it as Map), scene: scene),
      );
    }
  }
  return (items, pairs);
}

// the juice of the jugo jug in A comer (comer_sprites.dart, 'jugo': hx('#F08818')), as a picture holds a pixel: 0xAABBGGRR
const int juice = 0xFF1888F0;

int count(Uint32List px, int colour) => px.where((p) => p == colour).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'every picture of every item of the level check draws',
    (tester) async {
      final (items, pairs) = readCheck();
      expect(items, isNotEmpty);
      expect(pairs, isNotEmpty);
      final byWord = {for (final it in pairs) it.word: it};
      final source = ScenePictures(pairs: pairs, bundle: testBundle());
      final expected = items.fold<int>(0, (n, i) => n + i.pictures.length);
      var checked = 0;
      for (final item in items) {
        for (var k = 0; k < item.pictures.length; k++) {
          final ref = PictureRef.ofLevel(item, k, pairs: byWord);
          await show(
            tester,
            source.of(ref, width: 96, height: 106, animated: true),
          );
          final reason =
              'item "${item.word}", picture $k (${item.pictures[k]}), scene ${ref.scene}: ${errorText(tester)}';
          expect(find.byType(PixelView), findsOneWidget, reason: reason);
          expect(find.byType(PictureFailed), findsNothing, reason: reason);
          checked++;
          await settle(tester);
        }
      }
      expect(checked, expected);
    },
    skip: kIsWeb,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  testWidgets('the right answer to "Aquí hay mucho jugo." shows juice', (
    tester,
  ) async {
    final (items, pairs) = readCheck();
    final byWord = {for (final it in pairs) it.word: it};
    final item = items.singleWhere((i) => i.word == 'mucho');
    final si = PictureRef.ofLevel(item, 0, pairs: byWord);
    final no = PictureRef.ofLevel(item, 1, pairs: byWord);
    expect(si.scene, 'comer');
    expect(si.name, 'nivel.mucho.0');
    expect(item.pictures[0], ['mucho', 'si']);
    expect(item.pictures[1], ['mucho', 'no']);
    final source = ScenePictures(pairs: pairs, bundle: testBundle());
    final yes = (await tester.runAsync(
      () => source.pixels(si, width: 96, height: 106),
    ))!;
    final little = (await tester.runAsync(
      () => source.pixels(no, width: 96, height: 106),
    ))!;
    final a = count(yes, juice), b = count(little, juice);
    printOnFailure('juice pixels: mucho.si $a, mucho.no $b');
    expect(a, greaterThanOrEqualTo(150), reason: 'mucho.si holds juice: $a');
    expect(a, greaterThan(b * 3), reason: 'mucho.si $a, mucho.no $b');
  }, skip: kIsWeb);
}
