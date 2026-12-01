// Captures 4 issue #416 (¿Qué significa?) screenshots at 390 x 844, dpr 2 (780 x 1688 PNGs), with real Roboto fonts
// from coqui_ui and real PNGs from historia/libros/word_assets/.
//
//   flutter test tool/meaning_shots_test.dart --dart-define=OUT=test/screenshots
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/repaso_course.dart';
import '../test/support/repaso_screen_rig.dart';

const String _out = String.fromEnvironment('OUT');

Future<void> _loadFonts() async {
  final dir = '${repoRoot.path}/coqui/packages/core/coqui_ui';
  Future<void> load(String family, Iterable<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())),
      );
    }
    await loader.load();
  }

  await load('packages/coqui_ui/$coquiFontFamily', coquiFontFiles.values);
  await load(coquiFontFamily, coquiFontFiles.values);
  for (final entry in nocheFontFiles.entries) {
    await load('packages/coqui_ui/${entry.key}', entry.value.values);
    await load(entry.key, entry.value.values);
  }
}

ImageProvider _realWordAssetProvider(String url) {
  final clean = url.split('?').first;
  final file = File('${repoRoot.path}/historia/$clean');
  return MemoryImage(file.readAsBytesSync());
}

Future<void> _saveShot(WidgetTester t, Directory? dir, String file) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump(const Duration(milliseconds: 150));
  }
  expect(t.takeException(), isNull, reason: file);
  expect(find.byType(ErrorWidget), findsNothing, reason: file);
  if (dir == null) return;
  final view = t.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final shot = await t.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final width = image.width;
    final height = image.height;
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    image.dispose();
    return (width: width, height: height, bytes: Uint8List.fromList(bytes));
  });
  expect(shot!.width, 780, reason: file);
  expect(shot.height, 1688, reason: file);
  File('${dir.path}/$file').writeAsBytesSync(shot.bytes);
}

void main() {
  testWidgets('captures 4 issue #416 ¿Qué significa? screenshots', (t) async {
    await t.runAsync(_loadFonts);
    Directory? dir;
    if (_out.isNotEmpty) {
      dir = Directory(_out)..createSync(recursive: true);
    }

    // 1. Written-meaning item at yourTurn (¿de qué color?, 3 English meanings).
    {
      final sc = Screen(t, json: everythingJson(realRepaso), seed: 4);
      await sc.open(w: 390, h: 844, dpr: 2, text: 1);
      final wColor = realRepaso.word('¿de qué color?')!;
      final item = sc.s.planner.meaningItem(wColor);
      sc.s.queue = [QueueEntry.scored(item)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      expect(find.byKey(const ValueKey('meaning-prompt')), findsOneWidget);
      expect(find.byType(NocheWordTile), findsNWidgets(3));
      await _saveShot(t, dir, 'meaning_01_written.png');
    }

    // 2. Written-meaning item after a wrong touch (white outline + X badge on wrong tile, hand on right tile).
    {
      final sc = Screen(t, json: everythingJson(realRepaso), seed: 4);
      await sc.open(w: 390, h: 844, dpr: 2, text: 1);
      final wPuerta = realRepaso.word('puerta')!;
      final item = sc.s.planner.meaningItem(wPuerta);
      sc.s.queue = [QueueEntry.scored(item)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      final r = sc.s.choices.indexWhere((c) => c.right);
      final w = r == 0 ? 1 : 0;
      await t.tap(find.byType(NocheWordTile).at(w));
      await sc.vt.runUntil(() => sc.s.choices.any((c) => c.sign));
      await sc.settle();
      expect(find.byType(NocheWrongBadge), findsOneWidget);
      expect(find.byType(NocheTouchSign), findsOneWidget);
      await _saveShot(t, dir, 'meaning_02_miss.png');
    }

    // 3. End screen showing a ¿Qué significa? word alone alongside a ¿Qué oyes? word.
    {
      final sc = Screen(t, json: everythingJson(realRepaso), seed: 4);
      await sc.open(w: 390, h: 844, dpr: 2, text: 1);
      final wColor = realRepaso.word('¿de qué color?')!;
      final wPuerta = realRepaso.word('puerta')!;
      final meaningItem = sc.s.planner.meaningItem(wColor);
      final hearItem = sc.s.planner.hearItem(
        wPuerta,
        sc.s.planner.hearSentences(wPuerta).first,
      );
      sc.s.words = [wColor, wPuerta];
      sc.s.queue = [
        QueueEntry.scored(meaningItem),
        QueueEntry.scored(hearItem),
      ];
      sc.s.makeDots(2);
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();

      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      await t.tap(find.byType(NocheWordTile).at(meaningItem.answer));
      await sc.vt.runUntil(() => sc.s.canNext);
      await sc.settle();
      await t.tap(find.text('Next'));
      await sc.settle();

      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      await t.tap(find.byType(NocheWordTile).at(hearItem.answer));
      await sc.vt.runUntil(() => sc.s.canNext);
      await sc.settle();
      await t.tap(find.text('Next'));
      await sc.vt.runUntil(() => sc.s.screen == LessonScreen.end);
      await t.pump();
      await t.pump(const Duration(milliseconds: 1500));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Done'), findsOneWidget);
      await _saveShot(t, dir, 'meaning_03_end.png');
    }

    // 4. Picture-choice item using real historia/libros/word_assets/*.png PNGs (casa, puerta, ventana).
    {
      final sc = Screen(
        t,
        json: everythingJson(realRepaso),
        seed: 4,
        wordAssets: {
          'casa': const WordPictureAsset(
            word: 'casa',
            yesAsset: 'word_assets/casa.png',
          ),
          'puerta': const WordPictureAsset(
            word: 'puerta',
            yesAsset: 'word_assets/puerta.png',
          ),
          'ventana': const WordPictureAsset(
            word: 'ventana',
            yesAsset: 'word_assets/ventana.png',
          ),
        },
      );
      await sc.open(
        w: 390,
        h: 844,
        dpr: 2,
        text: 1,
        imageProvider: _realWordAssetProvider,
      );
      final wCasa = realRepaso.word('casa')!;
      final item = sc.s.planner.meaningItem(wCasa);
      expect(item.usePictures, isTrue);
      sc.s.queue = [QueueEntry.scored(item)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      expect(find.byType(NochePictureChoice), findsNWidgets(3));
      expect(find.byType(BookImage), findsNWidgets(3));
      await _saveShot(t, dir, 'meaning_04_pictures.png');
    }
  });
}
