import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<Uint8List> _rasterizeThoughtCloud({required bool gold}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 80, 64));
  Town3dBubbles.paintThoughtCloud(
    canvas,
    const Rect.fromLTWH(6, 6, 68, 52),
    gold: gold,
    content: (inner) {
      canvas.drawCircle(inner.center, 4.0, Paint()..color = NocheColors.text);
    },
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(80, 64);
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  picture.dispose();
  return Uint8List.fromList(data.buffer.asUint8List());
}

void main() {
  testWidgets(
    'Town3dBubbles.paintThoughtCloud renders smooth cream and gold clouds that differ cleanly',
    (tester) async {
      late Uint8List creamBytes;
      late Uint8List goldBytes;
      await tester.runAsync(() async {
        creamBytes = await _rasterizeThoughtCloud(gold: false);
        goldBytes = await _rasterizeThoughtCloud(gold: true);
      });

      expect(creamBytes.length, 80 * 64 * 4);
      expect(goldBytes.length, creamBytes.length);

      var nonTransparentCream = 0;
      var nonTransparentGold = 0;
      var differingPixels = 0;
      for (var i = 0; i < creamBytes.length; i += 4) {
        if (creamBytes[i + 3] > 0) nonTransparentCream++;
        if (goldBytes[i + 3] > 0) nonTransparentGold++;
        if (creamBytes[i] != goldBytes[i] ||
            creamBytes[i + 1] != goldBytes[i + 1] ||
            creamBytes[i + 2] != goldBytes[i + 2] ||
            creamBytes[i + 3] != goldBytes[i + 3]) {
          differingPixels++;
        }
      }

      expect(nonTransparentCream, greaterThan(400));
      expect(nonTransparentGold, greaterThan(400));
      expect(differingPixels, greaterThan(200));
    },
  );
}
