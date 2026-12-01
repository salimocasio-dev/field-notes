// Checks that speech bubbles never cover answer cards across all 9 scenes
// in places 1-3 (`banco`, `camino`, `nevera`, `lago`, `sala`, `patio`,
// `campo`, `estufa`, `mesa`) and all 45 stories in those scenes.
import 'dart:convert';

import 'package:feature_story/feature_story.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

import 'support/bubble_cards_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DiskCourse course;
  late Map<String, List<String>> byScene;

  setUpAll(() async {
    course = DiskCourse(findRoot());
    await course.load();
    byScene = await storiesForBubbleCardScenes(course);
  });

  test('storiesForBubbleCardScenes covers all 9 scenes and all 45 stories', () {
    expect(byScene.keys.toList(), bubbleCardScenes);
    var total = 0;
    for (final scene in bubbleCardScenes) {
      final ids = byScene[scene]!;
      expect(ids, isNotEmpty, reason: '$scene must have at least one story');
      expect(
        ids.toSet().length,
        ids.length,
        reason: '$scene story IDs must be deduplicated',
      );
      total += ids.length;
    }
    expect(total, 45);
  });

  test(
    'storyDrawsOf, coveringDrawsOf, and BubbleFrame overlap detection work',
    () {
      final synthetic = <String, dynamic>{
        'id': 'synthetic-draws',
        'beats': [
          {'dots': 1},
          {
            'draw': 'a',
            'other': 'oa',
            'options': ['uno', 'dos'],
          },
          {
            'if': 'a=uno',
            'then': [
              {
                'draw': 'b',
                'options': ['x', 'y'],
              },
            ],
            'else': [
              {
                'draw': 'b',
                'options': ['z'],
              },
            ],
          },
          {'calc': 'flag', 'cond': 'a=uno', 'then': 'si', 'else': 'no'},
          {
            'if': 'flag=si',
            'then': [
              {
                'draw': 'c',
                'options': [r'$a', 'tres'],
              },
            ],
            'else': [
              {
                'draw': 'c',
                'options': ['cuatro'],
              },
            ],
          },
          {'dots': 2},
          {
            'reparte': ['r1', 'r2'],
            'options': ['p', 'q'],
          },
          {
            'decide': 'say',
            'as': 'd1',
            'options': ['m', 'n'],
          },
        ],
        'final': <Object?>[],
      };

      final allDraws = storyDrawsOf(synthetic);
      // a=uno -> b in {x,y} (2) * c in {uno,tres} (2) = 4
      // a=dos -> b=z (1) * c=cuatro (1) = 1
      // total = 5 * 2 (reparte) * 2 (decide d1) = 20
      expect(allDraws, hasLength(20));
      for (final d in allDraws) {
        if (d['a'] == 'uno') {
          expect(d['oa'], 'dos');
          expect(d['b'], anyOf('x', 'y'));
          expect(d['c'], anyOf('uno', 'tres'));
          expect(d['flag'], 'si');
        } else {
          expect(d['a'], 'dos');
          expect(d['oa'], 'uno');
          expect(d['b'], 'z');
          expect(d['c'], 'cuatro');
          expect(d['flag'], 'no');
        }
        expect({d['r1'], d['r2']}, {'p', 'q'});
        expect(d['d1'], anyOf('m', 'n'));
      }

      // When <= exhaustiveLimit, coveringDrawsOf returns allDraws verbatim.
      expect(coveringDrawsOf(synthetic, exhaustiveLimit: 32), allDraws);

      // When total > exhaustiveLimit but each round <= exhaustiveLimit,
      // coveringDrawsOf covers every round-local tuple.
      final covered = coveringDrawsOf(synthetic, exhaustiveLimit: 8);
      expect(covered.length, lessThan(allDraws.length));
      expect(
        {for (final d in covered) '${d['a']}|${d['b']}|${d['c']}'},
        {'uno|x|uno', 'uno|x|tres', 'uno|y|uno', 'uno|y|tres', 'dos|z|cuatro'},
      );
      expect(
        {for (final d in covered) '${d['r1']}|${d['r2']}'},
        {'p|q', 'q|p'},
      );
      expect({for (final d in covered) d['d1']}, {'m', 'n'});

      // Decision patterns and choice letters helpers.
      expect(decisionPatterns(0), ['']);
      expect(decisionPatterns(2), ['rr', 'rw', 'wr', 'ww']);
      expect(choiceLettersForPattern([2, 5], 'wr', length: 8), 'rrwrrrrr');

      // Overlap detection: overlapping vs touching vs separated.
      final overlapping = BubbleFrame(
        frame: 1,
        cards: const [
          [50, 50, 60, 40],
        ],
        cardKeys: const ['cardA'],
        bubble: const [80, 70, 50, 30],
        who: 'luis',
        kind: BubbleKind.words,
        clipId: 'c1',
      );
      expect(overlapping.coversCard, isTrue);
      expect(boxesMeet(overlapping.bubble!, overlapping.cards.first), isTrue);

      final touching = BubbleFrame(
        frame: 2,
        cards: const [
          [50, 50, 60, 40],
        ],
        cardKeys: const ['cardA'],
        bubble: const [110, 50, 40, 30],
        who: 'luis',
        kind: BubbleKind.words,
        clipId: 'c2',
      );
      expect(touching.coversCard, isFalse);
      expect(boxesMeet(touching.bubble!, touching.cards.first), isFalse);

      final separated = BubbleFrame(
        frame: 3,
        cards: const [
          [50, 50, 60, 40],
        ],
        cardKeys: const ['cardA'],
        bubble: const [10, 10, 30, 20],
        who: 'luis',
        kind: BubbleKind.words,
        clipId: 'c3',
      );
      expect(separated.coversCard, isFalse);
      expect(boxesMeet(separated.bubble!, separated.cards.first), isFalse);
    },
  );

  test('coveringDrawsOf falls back to step-wise covering when a round exceeds exhaustiveLimit', () async {
    final largeRound = <String, dynamic>{
      'id': 'synthetic-stepwise',
      'beats': [
        {'dots': 1},
        {
          'draw': 'x',
          'other': 'ox',
          'options': ['a', 'b'],
        },
        {
          'draw': 'y',
          'options': ['a', 'b'],
        },
        {
          'draw': 'z',
          'options': ['1', '2'],
        },
        {
          'draw': 'w',
          'options': ['p', 'q'],
        },
        {'calc': 'same', 'cond': r'x=$y', 'then': 'yes', 'else': 'no'},
      ],
      'final': <Object?>[],
    };

    // 2^4 = 16 combinations > exhaustiveLimit (8): triggers step-wise covering.
    final draws = coveringDrawsOf(largeRound, exhaustiveLimit: 8);
    expect(draws.length, lessThanOrEqualTo(8));
    expect({for (final d in draws) d['x']}, {'a', 'b'});
    expect({for (final d in draws) d['y']}, {'a', 'b'});
    expect({for (final d in draws) d['z']}, {'1', '2'});
    expect({for (final d in draws) d['w']}, {'p', 'q'});
    expect({for (final d in draws) d['same']}, {'yes', 'no'});
    for (final d in draws) {
      expect(d['ox'], d['x'] == 'a' ? 'b' : 'a');
      expect(d['same'], d['x'] == d['y'] ? 'yes' : 'no');
    }

    // Real story: nevera/para-los-pajaros has 7 binary draws (128 combos) in dots(4).
    final pajaros = await course.story('para-los-pajaros');
    final pajarosDraws = coveringDrawsOf(pajaros);
    expect(pajarosDraws.length, lessThanOrEqualTo(16));
    expect({for (final d in pajarosDraws) d['ka']}, {'pan', 'fruta'});
    expect({for (final d in pajarosDraws) d['za']}, {'pan', 'fruta'});
    expect({for (final d in pajarosDraws) d['ha']}, {'1', '2'});
    expect({for (final d in pajarosDraws) d['kc']}, {'guineo', 'manzana'});
    expect({for (final d in pajarosDraws) d['qb']}, {'guineo', 'manzana'});
    expect({for (final d in pajarosDraws) d['hb']}, {'1', '2'});
    expect({for (final d in pajarosDraws) d['ke']}, {'guineo', 'manzana'});
    expect({for (final d in pajarosDraws) d['pv']}, {'luis', 'carmen'});
    expect({for (final d in pajarosDraws) d['pw']}, {'luis', 'carmen'});
  });

  for (final scene in bubbleCardScenes) {
    test(
      '$scene: speech bubbles never cover answer cards across all stories',
      () async {
        final make = await realSceneFor(scene);
        final ids = byScene[scene]!;
        var totalCardFrames = 0;

        void checkResult(BubbleCheckResult r) {
          totalCardFrames += r.cardFrames;
          final diag = jsonEncode(r.toJson());
          expect(r.end, 'finished', reason: diag);
          expect(r.errors, isEmpty, reason: diag);
          expect(
            r.overlaps,
            isEmpty,
            reason: r.overlaps.map((o) => o.toString()).join('\n'),
          );
        }

        for (final id in ids) {
          final story = await course.story(id);
          final draws = coveringDrawsOf(story);
          final firstDraw = draws.first;
          final isHazTipo = story['tipo'] == 'haz';
          final at = isHazTipo
              ? const <int>[]
              : await storyDecisionLetters(course, make, story);
          final isHaz = isHazTipo || at.length > 4;

          if (isHaz) {
            for (final plan in const ['right', 'wrong', 'alternate']) {
              checkResult(
                await playBubbleCardsCheck(
                  course: course,
                  sceneFor: make,
                  story: story,
                  plan: plan,
                  draws: firstDraw,
                ),
              );
            }
            for (final d in draws.skip(1)) {
              checkResult(
                await playBubbleCardsCheck(
                  course: course,
                  sceneFor: make,
                  story: story,
                  plan: 'right',
                  draws: d,
                ),
              );
            }
            for (final plan in const ['right', 'wrong']) {
              checkResult(
                await playBubbleCardsCheck(
                  course: course,
                  sceneFor: make,
                  story: story,
                  plan: plan,
                  draws: firstDraw,
                  seed: 2,
                ),
              );
              checkResult(
                await playBubbleCardsCheck(
                  course: course,
                  sceneFor: make,
                  story: story,
                  plan: plan,
                  draws: firstDraw,
                  allOpen: false,
                ),
              );
            }
          } else {
            for (final pat in decisionPatterns(at.length)) {
              checkResult(
                await playBubbleCardsCheck(
                  course: course,
                  sceneFor: make,
                  story: story,
                  plan: 'alternate',
                  letters: choiceLettersForPattern(at, pat),
                  draws: firstDraw,
                ),
              );
            }
            if (!(at.isEmpty && draws.length == 1)) {
              for (final d in draws.skip(1)) {
                checkResult(
                  await playBubbleCardsCheck(
                    course: course,
                    sceneFor: make,
                    story: story,
                    plan: 'right',
                    draws: d,
                  ),
                );
              }
              for (final d in draws.take(4)) {
                checkResult(
                  await playBubbleCardsCheck(
                    course: course,
                    sceneFor: make,
                    story: story,
                    plan: 'wrong',
                    draws: d,
                  ),
                );
              }
              for (final plan in const ['right', 'wrong']) {
                checkResult(
                  await playBubbleCardsCheck(
                    course: course,
                    sceneFor: make,
                    story: story,
                    plan: plan,
                    draws: firstDraw,
                    seed: 2,
                  ),
                );
                checkResult(
                  await playBubbleCardsCheck(
                    course: course,
                    sceneFor: make,
                    story: story,
                    plan: plan,
                    draws: firstDraw,
                    allOpen: false,
                  ),
                );
              }
            }
          }
        }

        expect(
          totalCardFrames,
          greaterThan(0),
          reason: '$scene must observe at least one frame with answer cards',
        );
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}
