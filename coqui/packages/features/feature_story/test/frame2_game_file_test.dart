// A frame-2 scene's camera steps come from the story's game file (page 23: `content/games/<id>.json`), joined with the
// lines of a language: no file under historia/ is read or changed to give a story new views (page 26, section 3).
import 'package:feature_story/src/runner/split_story.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/frame2_scene.dart';
import 'support/rig.dart';

void main() {
  test('the camera moves as the game file writes it', () async {
    final game = <String, dynamic>{
      'format': 'coqui.game.v1',
      'id': 'prueba',
      'scene': 'prueba',
      'dots': 5,
      'beats': [
        {'act': 'mark'},
        {'cam': 'sala.wide'},
        {'act': 'mark'},
        {'cam': 'puerta'},
        {'act': 'mark'},
        {'cam': 'casa.llave', 'n': 5},
        {'act': 'mark'},
      ],
      'final': <dynamic>[],
    };
    final lines = <String, dynamic>{
      'format': 'coqui.lines.v1',
      'id': 'prueba',
      'lang': 'es',
      'title': 'Prueba',
      'clips': <String, dynamic>{},
    };
    final marks = <(int, String, List<num>)>[];
    late final Rig r;
    final scene = Frame2Scene(
      acts: {
        'mark': (_) async => marks.add((
          r.runner.F,
          r.runner.W['space'] as String,
          List<num>.of(r.runner.cam),
        )),
      },
    );
    r = await Rig.make(
      joinSplitStory(game: game, lines: lines, expectedLang: 'es'),
      scene: scene,
      spaces: scene.spaces,
    );
    await r.finish((_) => null);

    expect([for (final m in marks) m.$2], ['casa', 'sala', 'casa', 'casa']);
    expect(
      [for (final m in marks) m.$3],
      [
        [12, 0, 216, 384],
        [0, 0, 216, 384],
        [0, 28, 108, 192],
        [102, 115, 72, 128],
      ],
    );
    expect(
      [for (var i = 1; i < marks.length; i++) marks[i].$1 - marks[i - 1].$1],
      [9, 9, 5],
    );
  });
}
