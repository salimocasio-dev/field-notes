// The real stories, played on their real scenes with the real course: no praise line after a right answer (Salim's word).
// The setup is the differential's (same seed and draws as coqui/ref/trazas/<story>/<plan>.json, which holds the old page's
// "¡Sí! ¡Muy bien!"); only `praise` differs. With `praise: true` the right run does play it, so the check is not empty.
import 'dart:convert';
import 'dart:io';

import 'package:feature_story/src/play/play.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/disk_course.dart';
import '../tool/sha256.dart';
import '../tool/tool_progress.dart';
import 'real_scene.dart';

const stories = {'uno-dos-tres': 'camino', 'el-jugo': 'balcon'};

void main() {
  final root = findRoot();
  final trazas = Directory('${root.path}/coqui/ref/trazas');
  late DiskCourse course;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    course = DiskCourse(root);
    await course.load();
  });

  /// The clip ids of a run's trace, in order.
  List<String> clipIds(Map<String, dynamic> trace) => [
    for (final c in (trace['clips'] as List).cast<Map<String, dynamic>>())
      c['id'] as String,
  ];

  Future<Map<String, dynamic>> played(
    String story,
    String scene,
    String plan, {
    required bool praise,
  }) async {
    final committed = jsonDecode(
      File('${trazas.path}/$story/$plan.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final file = await course.story(story);
    return play(
      story: file,
      plan: plan,
      praise: praise,
      seed: committed['seed'] as int,
      sceneFor: await realSceneFor(scene),
      course: course,
      progress: ToolProgress(),
      storySha256: sha256Hex(course.storyBytes(story)),
      startFrog: startFrogOf,
      frogShadow: frogShadowOf,
    );
  }

  for (final e in stories.entries) {
    test(
      '${e.key} on ${e.value}: right, wrong and alternate finish with no praise clip',
      () async {
        final own = (await course.story(e.key))['bien'] as String;
        expect(own, 'si_muy_bien');
        final praise = {own, 'muy_bien', course.fixedClip('story_praise')};
        for (final plan in ['right', 'wrong', 'alternate']) {
          final trace = await played(e.key, e.value, plan, praise: false);
          expect(trace['errors'], isEmpty, reason: '${e.key} $plan');
          expect(trace['finished'], isTrue, reason: '${e.key} $plan');
          expect(trace['end'], 'finished', reason: '${e.key} $plan');
          expect(
            clipIds(trace).where(praise.contains),
            isEmpty,
            reason: '${e.key} $plan',
          );
        }
        final on = await played(e.key, e.value, 'right', praise: true);
        expect(on['errors'], isEmpty);
        expect(clipIds(on), contains(own), reason: '${e.key} with praise');
      },
    );
  }
}
