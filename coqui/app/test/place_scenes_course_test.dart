// The place gate loads the place a story is listed in (`Place.stories`). That is the right code only if the story's scene
// is in the same place of `scenePlaces`. Checked on the real course with the preview stories merged in.
import 'dart:convert';
import 'dart:io';

import 'package:app/src/previa.dart';
import 'package:coqui_scenes/coqui_scenes.dart' show scenePlaces;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  test('every story of the real course (with the preview overlay) uses a scene of its own place', () {
    final overlay = PreviaOverlay.parse(
      File('assets/previa/curso.json').readAsStringSync(),
    );
    final merged = mergeCourse(repoFile('historia/datos/curso.json'), overlay);
    final course = jsonDecode(merged.text) as Map<String, dynamic>;
    var stories = 0, inPlaces = 0;
    final scenes = <String>{};
    final wrong = <String>[];
    for (final l in course['lugares'] as List) {
      final place = (l as Map)['id'] as String;
      for (final id in ((l['cuentos'] as List?) ?? const []).cast<String>()) {
        final file = merged.preview.contains(id)
            ? File('assets/previa/cuentos/$id.json')
            : File('$repoRoot/historia/cuentos/$id.json');
        final scene =
            (jsonDecode(file.readAsStringSync()) as Map)['scene'] as String?;
        stories++;
        if (scene == null || !scenePlaces.containsKey(scene)) continue;
        inPlaces++;
        scenes.add(scene);
        if (scenePlaces[scene] != place) {
          wrong.add(
            '$id: scene $scene is in ${scenePlaces[scene]}, not $place',
          );
        }
      }
    }
    // ignore: avoid_print
    print(
      'place_scenes_course: $stories stories, $inPlaces with a scene in scenePlaces, ${scenes.length} scenes, '
      '${merged.preview.length} preview stories',
    );
    expect(wrong, isEmpty);
    expect(inPlaces, greaterThan(0));
  });
}
