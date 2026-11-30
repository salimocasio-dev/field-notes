// A comer's review and level pictures through ScenePictures: the 24 pictures of its 12 review pairs, by their names (the
// sheet's names fold the word's accents, write a space as _ and leave out the question marks: ¿qué quieres?.si is
// que_quieres.si), are the sheet's crops of the frame (196 x 104: at zoom 2 each pixel a 2 x 2 block, at zoom 1 the crop
// itself), and the 12 level cells (café, azúcar, un poco, mucho) are 96 x 106 at zoom 1 at the centre of their entries'
// crops. They show A comer's own gingham table (the old pictures showed El balcón's round one by an old fault: the
// sheet's faults). The places a pair's own W holds deeper than its top level (the people, the things on the cloth) go
// through the sheet's remap too (Comer.placePair: comer-preview.html's remapW for cual-comer). (The same checks as El
// frente's in pictures_test.dart, and every converted scene's after it.)
import 'dart:typed_data';

import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/pictures.dart'
    show PictureFailed, sheetPictureName;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/pairs.dart';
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

Uint32List blocks(
  Uint32List pic,
  List<int> region,
  int zoom,
  int width,
  int height,
) {
  expect(region[2] * zoom, width);
  expect(region[3] * zoom, height);
  final out = Uint32List(width * height);
  for (var y = 0; y < region[3]; y++) {
    for (var x = 0; x < region[2]; x++) {
      final v = pic[(region[1] + y) * 240 + region[0] + x];
      for (var j = 0; j < zoom; j++) {
        for (var i = 0; i < zoom; i++) {
          out[(y * zoom + j) * width + x * zoom + i] = v;
        }
      }
    }
  }
  return out;
}

String errorText(WidgetTester tester) => tester
    .widgetList<PictureFailed>(find.byType(PictureFailed))
    .map((w) => '${w.error}')
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pairs = comerPairs();
  // a level entry names its pair picture as the sheet does: the word with its accents and ñ folded, a space as _, no
  // question marks
  String fold(String w) => w
      .split('')
      .map((c) => 'áéíóúñ'.contains(c) ? 'aeioun'['áéíóúñ'.indexOf(c)] : c)
      .join()
      .replaceAll(' ', '_')
      .replaceAll(RegExp('[¿?]'), '');
  final byFolded = {for (final p in pairs) fold(p.word): p};

  testWidgets(
    'the 24 pictures of the 12 pairs draw through ScenePictures, by their names',
    (tester) async {
      expect(pairs, hasLength(12));
      final source = ScenePictures(bundle: testBundle());
      final frame = (await tester.runAsync(() => source.frameOf('comer')))!;
      final sheet = frame.scene.sheet;
      var n = 0;
      for (final p in pairs) {
        for (final (side, spec) in [('si', p.yes), ('no', p.no)]) {
          final name0 = '${p.word}.$side', ref = PictureRef.of(p, spec);
          expect(ref.scene, 'comer');
          expect(ref.name, name0);
          final name = sheetPictureName(sheet, name0);
          await show(tester, source.of(ref));
          expect(
            find.byType(PixelView),
            findsOneWidget,
            reason: errorText(tester),
          );
          final view = tester.widget<PixelView>(find.byType(PixelView));
          expect([view.width, view.height], [196, 104], reason: name);
          final drawn = (await tester.runAsync(() => source.pixels(ref)))!;
          expect(view.pixels, drawn, reason: '$name is what pixels() draws');
          // (the sheet's crop, which is what the preview drew and what ScenePictures cuts)
          final c = sheet.pictures[name]!;
          expect(
            view.pixels,
            blocks(frame.picture, c.crop, c.zoom, 196, 104),
            reason: '$name is the sheet\'s crop, each pixel a zoom block',
          );
          n++;
        }
      }
      expect(n, 24);
      await settle(tester);
    },
  );

  testWidgets(
    'the 12 level cells that use A comer are 96 x 106 at zoom 1, found by their level names',
    (tester) async {
      final source = ScenePictures(bundle: testBundle());
      final frame = (await tester.runAsync(() => source.frameOf('comer')))!;
      final sheet = frame.scene.sheet;
      expect(sheet.level, hasLength(12));
      for (final l in sheet.level) {
        // the pair picture the cell uses, with its state, under the level entry's name
        final dot = l.picture.lastIndexOf('.');
        final p = byFolded[l.picture.substring(0, dot)]!,
            spec = l.picture.endsWith('.si') ? p.yes : p.no;
        final ref = PictureRef(
          scene: 'comer',
          set: spec.set,
          cam: spec.cam,
          name: 'nivel.${l.word}.${l.index}',
        );
        expect(sheet.pictures[l.picture]!.crop, l.crop);
        await show(tester, source.of(ref, width: 96, height: 106));
        expect(
          find.byType(PixelView),
          findsOneWidget,
          reason: errorText(tester),
        );
        final view = tester.widget<PixelView>(find.byType(PixelView));
        expect([view.width, view.height], [96, 106]);
        const w = 96, h = 106;
        final cx = l.crop[0] + l.crop[2] / 2, cy = l.crop[1] + l.crop[3] / 2;
        final x = ((cx - w / 2) + .5).floor().clamp(0, 240 - w),
            y = ((cy - h / 2) + .5).floor().clamp(0, 216 - h);
        expect(
          view.pixels,
          blocks(frame.picture, [x, y, w, h], 1, 96, 106),
          reason: '${l.word} ${l.index}: ${l.picture} as a cell',
        );
      }
      await settle(tester);
    },
  );
}
