// La muralla's three stories (117 to 119) played with no screen on the REAL scene (order 77), covering all four
// right/wrong patterns (rr, rw, wr, ww) across fixed draw combinations (34 x 4 = 136 fixed paths) plus seeded plays
// (2 seeds x 4 patterns = 8 paths per story, 24 seeded paths -> 160 total across the 3 stories), with MurallaRules
// checked at every act's end and at the story's end.
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart' show Mulberry32;
import 'package:coqui_pixel/coqui_pixel.dart' show Thing;
import 'package:coqui_scenes/coqui_scenes.dart' show StillHost;
import 'package:flutter_test/flutter_test.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

import 'support/muralla_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DiskCourse course;
  setUpAll(() async {
    course = DiskCourse(findRoot());
    await course.load();
  });

  for (final id in murallaStories) {
    test('$id: fixed draws x rr/rw/wr/ww + seeded plays', () async {
      final story = jsonDecode(
        File(
          '${findRoot().path}/coqui/packages/core/coqui_scenes/test/support/fixtures/muralla/$id.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>;
      final make = await realSceneFor('muralla');
      final at = await murallaDecisionLetters(course, make, story);
      expect(at, hasLength(2));
      final draws = murallaDrawsOf(id);
      final jobs = <MurallaJob>[
        for (final d in draws)
          for (final pat in const ['rr', 'rw', 'wr', 'ww'])
            (d: d, pat: pat, seed: 1),
        for (var seed = 1; seed <= 2; seed++)
          for (final pat in const ['rr', 'rw', 'wr', 'ww'])
            (d: const <String, String>{}, pat: pat, seed: seed),
      ];
      final summaries = await playMurallaSummaries(story, at, jobs);
      for (final s in summaries) {
        final pat = s['pattern'] as String;
        final what = jsonEncode(s);
        expect(s['end'], 'finished', reason: what);
        expect(s['errors'], isEmpty, reason: what);
        expect(s['decisionsPlayed'], pat, reason: what);
        expect(s['lost'], 'w'.allMatches(pat).length, reason: what);
        expect(s['breaches'], isEmpty, reason: what);
        expect(s['checks'], greaterThan(10), reason: what);
      }
    }, timeout: const Timeout(Duration(minutes: 20)));
  }

  test(
    'por-que-no-bailas hides chair from table once a guest takes it',
    () async {
      final make = await realSceneFor('muralla');
      final dynamic scene = make(Mulberry32(1));
      final host = StillHost(scene);
      host.W = {
        ...host.W,
        'lost': 0,
        'resp': null,
        'twinkle': null,
        ...scene.fresh({'id': 'por-que-no-bailas'}),
      };
      await scene.acts['trae118']!({'a': 'maestra', 'que': 'silla', 'ok': 1});
      expect(host.W['sillaAt'], 'hidden');
      final s = (scene.cosas as List<Thing>).firstWhere((t) => t.id == 'silla');
      expect(s.si!(host.W), isFalse);
      expect(
        (scene.placed(host.W, 0) as List).where((it) => it.tag == 'cosa:silla'),
        isEmpty,
      );
    },
  );
}
