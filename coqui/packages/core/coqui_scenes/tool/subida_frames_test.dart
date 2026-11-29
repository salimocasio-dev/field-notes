// El camino al fuerte's frames at every act's end, on a still host (dev tool): walks each story as
// test/subida_acts_test.dart walks them, and writes DIR/<story>-pick<n>.png contact sheets.
//
//   COQUI_OUT=DIR [COQUI_PICK=0|1] flutter test tool/subida_frames_test.dart      (in this package)
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart' show jsTruthy;
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/subida/subida.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/subida_acts_test.dart' show walkSubidaSteps;
import '../test/support/png.dart';
import '../test/support/sheet_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['COQUI_OUT'] ?? '';
  final pick = int.tryParse(Platform.environment['COQUI_PICK'] ?? '') ?? 0;
  setUpAll(() async {
    await ScenePictures(bundle: testBundle()).frameOf('subida');
  });
  test('the frames of El camino al fuerte at every act', () async {
    if (out.isEmpty) return;
    Directory(out).createSync(recursive: true);
    for (final id in const ['la-fiesta', 'de-quien-cuando', 'vamos-a-jugar']) {
      final story = jsonDecode(
        File('test/support/fixtures/subida/$id.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final scene = createSubida() as Subida;
      final frame = StillFrame(scene);
      final host = frame.host;
      host.S = story;
      host.W = {
        ...host.W,
        'lost': 0,
        'resp': null,
        'twinkle': null,
        ...scene.fresh(story),
      };
      final v = <String, String>{}, shots = <Uint32List>[];
      void shot() {
        frame.draw(host.W, F: host.F, cam: host.cam);
        shots.add(Uint32List.fromList(frame.display));
      }

      shot();
      for (final s in [story['beats'], story['final']]) {
        await walkSubidaSteps(
          s,
          scene,
          host,
          v,
          pick,
          runBothIfOk: false,
          mutateDecideLost: false,
          onAct: (act, o) async {
            if (!jsTruthy(o['suelto']) && act != 'ya') shot();
          },
        );
      }
      const cols = 6, w = 196, h = 216;
      final rows = (shots.length + cols - 1) ~/ cols;
      final sheet = Uint32List(cols * w * rows * h);
      for (var n = 0; n < shots.length; n++) {
        final ox = (n % cols) * w, oy = (n ~/ cols) * h;
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            sheet[(oy + y) * cols * w + ox + x] = shots[n][y * w + x];
          }
        }
      }
      writePng('$out/$id-pick$pick.png', sheet, cols * w, rows * h, scale: 1);
    }
  });
}
