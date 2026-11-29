// El camino al fuerte's paths: exhaustive fixed-draw combinations across all 3 stories
// (2 for la-fiesta, 16 for de-quien-cuando, 12 for vamos-a-jugar -> 30 x 4 = 120 fixed paths) plus seeded
// multi-round plays, with worker-isolate parallel execution and SubidaRules checked at every act's end and at
// the story's end.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show Scene;
import 'package:coqui_scenes/coqui_scenes.dart'
    show SetScene, loadSheet, sceneRegistry;
import 'package:feature_story/feature_story.dart';
import 'package:flutter/services.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

import 'mostrador_paths.dart' show letterPlan;
import 'subida_rules.dart';

export 'mostrador_paths.dart' show letterPlan;

const List<String> subidaStories = [
  'la-fiesta',
  'de-quien-cuando',
  'vamos-a-jugar',
];

/// Fixed draw assignments covering every place order (108), passer-by & question (109), and guest & plan (110).
List<Map<String, String>> subidaDrawsOf(String storyId) {
  switch (storyId) {
    case 'la-fiesta':
      return const [
        {'pa': 'muralla', 'pb': 'bandera'},
        {'pa': 'bandera', 'pb': 'muralla'},
      ];
    case 'de-quien-cuando':
      const guests = ['senora', 'joven'];
      const qs = ['quien', 'cuando'];
      return [
        for (final ga in guests)
          for (final gb in guests)
            if (ga != gb)
              for (final qa in qs)
                for (final qb in qs) {'ga': ga, 'gb': gb, 'qa': qa, 'qb': qb},
      ];
    case 'vamos-a-jugar':
      const guests = ['piraguero', 'senora'];
      const plans = ['comer', 'tomar', 'dormir'];
      return [
        for (final ga in guests)
          for (final gb in guests)
            if (ga != gb)
              for (final pa in plans)
                for (final pb in plans)
                  if (pa != pb)
                    {
                      'ga': ga,
                      'gb': gb,
                      'pa': pa,
                      'pb': pb,
                      'pc': plans.firstWhere((p) => p != pa && p != pb),
                    },
      ];
    default:
      throw ArgumentError.value(storyId, 'storyId', 'unknown subida story');
  }
}

class _TextBundle extends CachingAssetBundle {
  _TextBundle(this.text);
  final String text;
  @override
  Future<ByteData> load(String key) => throw UnimplementedError();
  @override
  Future<String> loadString(String key, {bool cache = true}) async => text;
}

Future<Map<String, dynamic>> playSubida(
  CourseCatalog course,
  Scene Function(Rng rng) make,
  Map<String, dynamic> story,
  Map<String, String> draws,
  String letters, {
  bool watch = false,
  int seed = 1,
}) async {
  final allRules = <SubidaRules>[];
  final t = await play(
    story: story,
    plan: 'alternate',
    letters: letters,
    draws: draws,
    seed: seed,
    sceneFor: (rng) {
      final s = make(rng) as SetScene;
      if (watch) {
        final r = SubidaRules(s)..wrap();
        allRules.add(r);
      }
      return s;
    },
    course: course,
    progress: ToolProgress(),
    startFrog: startFrogOf,
    frogShadow: frogShadowOf,
  );
  if (allRules.isNotEmpty) {
    allRules.last.check('the end');
    t['_rules'] = allRules;
  }
  return t;
}

Future<List<int>> subidaDecisionLetters(
  CourseCatalog course,
  Scene Function(Rng rng) make,
  Map<String, dynamic> story,
) async {
  final at = <int>[];
  for (var i = 0; i < 16 && at.length < 2; i++) {
    final t = await playSubida(
      course,
      make,
      story,
      const {},
      (List.filled(16, 'r')..[i] = 'w').join(),
    );
    final ch = [
      for (final c in t['choices'] as List)
        if (c['kind'] == 'decide') c['letter'],
    ];
    for (var k = 0; k < ch.length; k++) {
      if (ch[k] == 'w' && at.length == k) at.add(i);
    }
  }
  return at;
}

typedef SubidaJob = ({Map<String, String> d, String pat, int seed});

Future<List<Map<String, dynamic>>> playSubidaSummaries(
  Map<String, dynamic> story,
  List<int> at,
  List<SubidaJob> jobs,
) async {
  if (jobs.isEmpty) return const [];
  final id = story['id'] as String;
  final root = findRoot();
  final sheetText = File(
    '${root.path}/coqui/packages/core/coqui_scenes/assets/sheets/subida-sheet.json',
  ).readAsStringSync();
  final workers = math.min(
    jobs.length,
    math.min(4, math.max(1, Platform.numberOfProcessors)),
  );
  final slices = <List<SubidaJob>>[for (var w = 0; w < workers; w++) []];
  for (var i = 0; i < jobs.length; i++) {
    slices[i % workers].add(jobs[i]);
  }
  final parts = await Future.wait([
    for (final slice in slices)
      Isolate.run(() async {
        await loadSheet('subida', bundle: _TextBundle(sheetText));
        final course = DiskCourse(root);
        await course.load();
        SetScene make(Rng rng) =>
            sceneRegistry['subida']!(rng: rng) as SetScene;
        final out = <Map<String, dynamic>>[];
        for (final j in slice) {
          final t = await playSubida(
            course,
            make,
            story,
            j.d,
            letterPlan(at, j.pat),
            watch: true,
            seed: j.seed,
          );
          final allRules = t['_rules'] as List<SubidaRules>;
          var checked = 0;
          final breaches = <Map<String, String>>[];
          for (final r in allRules) {
            checked += r.checked;
            for (final b in r.breaches) {
              breaches.add({'at': b.at, 'rule': b.rule, 'what': b.what});
            }
          }
          out.add({
            'story': id,
            'draws': j.d,
            'seed': j.seed,
            'pattern': j.pat,
            'decisionsPlayed': [
              for (final c in t['choices'] as List)
                if (c['kind'] == 'decide') c['letter'],
            ].join(),
            'end': t['end'],
            'lost': t['lost'],
            'errors': t['errors'],
            'checks': checked,
            'breaches': breaches,
          });
        }
        return out;
      }),
  ]);
  return [for (final p in parts) ...p];
}
