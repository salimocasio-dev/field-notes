// Exhaustive bubble-over-cards path runner for all 9 scenes in places 1-3
// (`banco`, `camino`, `nevera`, `lago`, `sala`, `patio`, `campo`, `estufa`,
// `mesa`).
//
//   flutter test tool/bubble_cards_paths_test.dart \
//     [--dart-define=SHARD=i/n] \
//     [--dart-define=OUT=dir] \
//     [--dart-define=ONLY=scene_or_story] \
//     [--dart-define=SEEDS=n]
//
// With OUT it writes <OUT>/bubble-cards-<i>.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

import '../test/support/bubble_cards_paths.dart';

const String _shard = String.fromEnvironment('SHARD', defaultValue: '0/1');
const String _out = String.fromEnvironment('OUT');
const String _only = String.fromEnvironment('ONLY');
const int _seeds = int.fromEnvironment('SEEDS', defaultValue: 1);
const bool _cover = bool.fromEnvironment('COVER', defaultValue: false);
const bool _dry = bool.fromEnvironment('DRY', defaultValue: false);
const int _exhaustiveCap = 512;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DiskCourse course;
  late Map<String, List<String>> byScene;
  final results = <Map<String, dynamic>>[];

  setUpAll(() async {
    course = DiskCourse(findRoot());
    await course.load();
    byScene = await storiesForBubbleCardScenes(course);
  });

  final parts = _shard.split('/').map(int.parse).toList();
  test('Bubble-over-cards exhaustive runner ($_shard)', () async {
    var n = 0;
    var totalCardFrames = 0;
    var totalDrawnBubbles = 0;
    var totalNoBubbles = 0;
    final coveredInsteadOfExhaustive = <String, int>{};

    for (final scene in bubbleCardScenes) {
      final ids = byScene[scene] ?? const <String>[];
      final matching = [
        for (final id in ids)
          if (_only.isEmpty || _only == scene || _only == id) id,
      ];
      if (matching.isEmpty) continue;

      final make = await realSceneFor(scene);
      for (final id in matching) {
        final sw = Stopwatch()..start();
        final story = await course.story(id);
        final isHazTipo = story['tipo'] == 'haz';
        if (_dry) {
          final probe = storyDrawsOf(story, maxCombinations: 10000);
          final cov = coveringDrawsOf(story);
          final beats = (story['beats'] as List?) ?? const [];
          final summary = <String>[];
          for (var bi = 0; bi < beats.length; bi++) {
            final b = beats[bi];
            if (b is Map) {
              if (b['dots'] != null) summary.add('dots(${b['dots']})@$bi');
              if (b['draw'] != null) summary.add('draw(${b['draw']})@$bi');
            }
          }
          // ignore: avoid_print
          print(
            'DRY [$scene/$id] tipo=${story['tipo']} '
            'raw=${probe.length >= 10000 ? '>=10000' : probe.length} '
            'covering=${cov.length} steps=${summary.join(",")}',
          );
          continue;
        }
        final at = isHazTipo
            ? const <int>[]
            : await storyDecisionLetters(course, make, story);
        final probeDraws = _cover
            ? const <Map<String, String>>[]
            : storyDrawsOf(story, maxCombinations: _exhaustiveCap + 1);
        final List<Map<String, String>> draws;
        if (!_cover && probeDraws.length <= _exhaustiveCap) {
          draws = probeDraws;
        } else {
          if (!_cover) coveredInsteadOfExhaustive[id] = _exhaustiveCap + 1;
          draws = coveringDrawsOf(story);
        }
        final isHaz = isHazTipo || at.length > 4;
        // ignore: avoid_print
        print(
          '[$scene/$id] at=$at (${at.length}) draws=${draws.length} '
          'probe=${probeDraws.length} isHaz=$isHaz '
          '(prep ${sw.elapsedMilliseconds}ms)',
        );

        Future<void> maybeRun({
          required Map<String, String> d,
          required String plan,
          String? letters,
          required int seed,
          required bool allOpen,
        }) async {
          if (n++ % parts[1] != parts[0]) return;
          final r = await playBubbleCardsCheck(
            course: course,
            sceneFor: make,
            story: story,
            plan: plan,
            letters: letters,
            draws: d,
            seed: seed,
            allOpen: allOpen,
          );
          totalCardFrames += r.cardFrames;
          totalDrawnBubbles += r.drawnBubbleFrames;
          totalNoBubbles += r.noBubbleFrames;
          results.add(r.toJson());
        }

        for (var seed = 1; seed <= _seeds; seed++) {
          if (isHaz) {
            for (final d in draws) {
              if (identical(d, draws.first)) {
                for (final plan in const ['right', 'wrong', 'alternate']) {
                  await maybeRun(d: d, plan: plan, seed: seed, allOpen: true);
                }
              } else {
                await maybeRun(d: d, plan: 'right', seed: seed, allOpen: true);
              }
            }
            for (final plan in const ['right', 'wrong']) {
              await maybeRun(
                d: draws.first,
                plan: plan,
                seed: seed,
                allOpen: false,
              );
            }
          } else {
            final patterns = decisionPatterns(at.length);
            for (final d in draws) {
              for (final pat in patterns) {
                await maybeRun(
                  d: d,
                  plan: 'alternate',
                  letters: choiceLettersForPattern(at, pat),
                  seed: seed,
                  allOpen: true,
                );
              }
              await maybeRun(d: d, plan: 'wrong', seed: seed, allOpen: true);
            }
            for (final plan in const ['right', 'wrong']) {
              await maybeRun(
                d: draws.first,
                plan: plan,
                seed: seed,
                allOpen: false,
              );
            }
          }
        }
      }
    }

    if (_out.isNotEmpty) {
      Directory(_out).createSync(recursive: true);
      File('$_out/bubble-cards-${parts[0]}.json')
          .writeAsStringSync(jsonEncode(results));
    }

    final bad = results
        .where(
          (r) => r['end'] != 'finished' || (r['errors'] as List).isNotEmpty,
        )
        .toList();
    final overlapped = results
        .where((r) => (r['overlaps'] as List).isNotEmpty)
        .toList();

    if (coveredInsteadOfExhaustive.isNotEmpty) {
      // ignore: avoid_print
      print(
        'round-covered (> $_exhaustiveCap raw draws): '
        '${jsonEncode(coveredInsteadOfExhaustive)}',
      );
    }
    // ignore: avoid_print
    print(
      'paths ${results.length}, cardFrames $totalCardFrames, '
      'drawnBubbles $totalDrawnBubbles, noBubbles $totalNoBubbles, '
      'failed ${bad.length}, overlaps ${overlapped.length}',
    );

    expect(bad, isEmpty, reason: bad.take(3).map(jsonEncode).join('\n'));
    expect(
      overlapped,
      isEmpty,
      reason: overlapped.take(3).map(jsonEncode).join('\n'),
    );
  }, timeout: Timeout.none);
}
