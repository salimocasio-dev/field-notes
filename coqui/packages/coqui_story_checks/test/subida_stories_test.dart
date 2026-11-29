// El camino al fuerte's three stories (108 to 110) played with no screen on the REAL scene (order 74), covering all
// four right/wrong patterns (rr, rw, wr, ww) across fixed draw combinations (22 x 4 = 88 fixed paths) plus seeded
// plays (2 seeds x 4 patterns = 8 paths per story, 24 seeded paths -> 112 total across the 3 stories), with
// SubidaRules checked at every act's end and at the story's end.
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart' show Mulberry32;
import 'package:coqui_pixel/coqui_pixel.dart' show Thing;
import 'package:coqui_scenes/coqui_scenes.dart' show StillHost;
import 'package:flutter_test/flutter_test.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

import 'support/subida_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DiskCourse course;
  setUpAll(() async {
    course = DiskCourse(findRoot());
    await course.load();
  });

  for (final id in subidaStories) {
    test('$id: fixed draws x rr/rw/wr/ww + seeded plays', () async {
      final story = jsonDecode(
        File(
          '${findRoot().path}/coqui/packages/core/coqui_scenes/test/support/fixtures/subida/$id.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>;
      final make = await realSceneFor('subida');
      final at = await subidaDecisionLetters(course, make, story);
      expect(at, hasLength(2));
      final draws = subidaDrawsOf(id);
      final jobs = <SubidaJob>[
        for (final d in draws)
          for (final pat in const ['rr', 'rw', 'wr', 'ww'])
            (d: d, pat: pat, seed: 1),
        for (var seed = 1; seed <= 2; seed++)
          for (final pat in const ['rr', 'rw', 'wr', 'ww'])
            (d: const <String, String>{}, pat: pat, seed: seed),
      ];
      final summaries = await playSubidaSummaries(story, at, jobs);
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
    'la-fiesta hangs lanterns only on right rounds and sets lit on final108',
    () async {
      final make = await realSceneFor('subida');
      final dynamic scene = make(Mulberry32(1));
      final host = StillHost(scene);
      host.W = {
        ...host.W,
        'lost': 0,
        'resp': null,
        'twinkle': null,
        ...scene.fresh({'id': 'la-fiesta'}),
      };
      await scene.acts['faroles']!(<String, dynamic>{'donde': 'muralla,-'});
      await scene.acts['final108']!(<String, dynamic>{});
      expect(host.W['farolLit'], 1);
      expect((host.W['farolHung'] as Map)['muralla'], 1);
      expect((host.W['farolHung'] as Map)['bandera'], 0);
      expect((host.W['farolHung'] as Map)['puerta'], 1);
      expect(
        (scene.placed(host.W, 0) as List).where(
          (it) => it.tag == 'cosa:gancho_bandera',
        ),
        isEmpty,
      );
      final b = (scene.cosas as List<Thing>).firstWhere(
        (t) => t.id == 'bandera',
      );
      expect(b.box!(host.W), isNotNull);
    },
  );
}
