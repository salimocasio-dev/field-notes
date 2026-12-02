import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/level_check.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/fixture_catalog.dart';
import 'support/lab.dart';
import 'support/recording_store.dart';

void main() {
  final course = FixtureCatalog();

  Future<
    ({LevelCheckSession session, RecordingStore store, List<int> rightSlots})
  >
  runLogicSession({
    required int seed,
    required int Function(LevelCheckSession s, List<LevelPanel> panels) pick,
    LevelOptions options = const LevelOptions(),
  }) async {
    final vt = VirtualTime();
    final rng = Mulberry32(seed);
    final clips = ScriptedClips(vt);
    final store = RecordingStore(vt, clock: FakeClock(kNow), json: dbJson([]));
    final session = LevelCheckSession(
      rng: rng,
      clock: vt,
      course: course,
      progress: store,
      clips: clips,
      wait: vt.wait,
      options: options,
    );
    session.prepare();
    await vt.settle();
    unawaited(session.run());
    await vt.settle();

    final rightSlots = <int>[];
    var acted = -1;
    for (var i = 0; i < 200000 && session.screen != LessonScreen.end; i++) {
      final ps = session.panels;
      if (ps != null && session.ready && acted != session.index) {
        acted = session.index;
        rightSlots.add(ps.indexWhere((p) => p.right));
        session.touch(pick(session, ps));
      }
      if (!vt.fireNext()) break;
      await vt.settle();
    }
    expect(session.screen, LessonScreen.end);
    session.dispose();
    return (session: session, store: store, rightSlots: rightSlots);
  }

  group('right-answer position spread', () {
    test('balanced 4-item blocks place the right answer in each slot once (13 each across 52 items)', () async {
      for (var seed = 1; seed <= 20; seed++) {
        final run = await runLogicSession(
          seed: seed,
          options: const LevelOptions(all: true),
          pick: (s, ps) => ps.indexWhere((p) => p.right),
        );
        final slots = run.rightSlots;
        expect(slots.length, 52, reason: 'seed $seed');
        final counts = List.filled(4, 0);
        for (var i = 0; i < slots.length; i += 4) {
          final block = slots.sublist(i, i + 4);
          expect(block.toSet(), {
            0,
            1,
            2,
            3,
          }, reason: 'seed $seed block ${i ~/ 4}: $block');
          for (final slot in block) {
            counts[slot]++;
          }
        }
        expect(counts, [13, 13, 13, 13], reason: 'seed $seed');
      }
    });

    test('first question right-answer slot is spread evenly over 0..3 across 400 seeds', () async {
      final counts = List.filled(4, 0);
      for (var seed = 1; seed <= 400; seed++) {
        final vt = VirtualTime();
        final session = LevelCheckSession(
          rng: Mulberry32(seed),
          clock: vt,
          course: course,
          progress: RecordingStore(
            vt,
            clock: FakeClock(kNow),
            json: dbJson([]),
          ),
          clips: ScriptedClips(vt),
          wait: vt.wait,
        );
        session.prepare();
        await vt.settle();
        unawaited(session.run());
        await vt.settle();
        for (var i = 0; i < 100 && !session.ready; i++) {
          if (!vt.fireNext()) break;
          await vt.settle();
        }
        expect(session.ready, isTrue, reason: 'seed $seed');
        counts[session.panels!.indexWhere((p) => p.right)]++;
        session.dispose();
      }
      for (var slot = 0; slot < 4; slot++) {
        expect(
          counts[slot],
          inInclusiveRange(70, 130),
          reason: 'slot $slot counts=$counts',
        );
      }
    });
  });

  group('fixed-spot tapping', () {
    test('tapping the same spot every time always places at frontier 0 (200/200 runs)', () async {
      for (var seed = 1; seed <= 50; seed++) {
        for (var spot = 0; spot < 4; spot++) {
          final run = await runLogicSession(seed: seed, pick: (_, _) => spot);
          final r = run.session.result!;
          expect(r.frontier, 0, reason: 'seed $seed spot $spot');
          expect(r.stories, isEmpty, reason: 'seed $seed spot $spot');
          expect(r.words, isEmpty, reason: 'seed $seed spot $spot');
          expect(run.store.words, isEmpty, reason: 'seed $seed spot $spot');
        }
      }
    });

    testWidgets(
      'LevelCheckScreen: tapping top-left picture every time places at beginning even when Q0 is a hit',
      (t) async {
        var sawQ0Hit = false;
        for (var seed = 1; seed <= 8; seed++) {
          setPhone(t, 412, 915, 2.625);
          final lab = Lab(t, db: dbJson([]), seed: seed);
          await lab.openLevel();
          await lab.start();
          await lab.until(() => lab.lv.ready);

          if (lab.lv.panels![0].right) {
            sawQ0Hit = true;
          }

          while (lab.lv.screen != LessonScreen.end) {
            final current = lab.lv.index;
            await lab.touchPicture(0);
            await lab.until(
              () =>
                  lab.lv.screen == LessonScreen.end ||
                  (lab.lv.ready && lab.lv.index > current),
            );
          }
          await t.pump(const Duration(milliseconds: 400));

          expect(
            find.text('You start at the beginning.'),
            findsOneWidget,
            reason: 'seed $seed',
          );
          expect(lab.lv.result!.frontier, 0, reason: 'seed $seed');
          expect(lab.lv.result!.stories, isEmpty, reason: 'seed $seed');
          expect(lab.lv.result!.words, isEmpty, reason: 'seed $seed');
          expect(lab.store.words, isEmpty, reason: 'seed $seed');
        }
        expect(
          sawQ0Hit,
          isTrue,
          reason:
              'at least one seed in 1..8 must have Q0 right answer at slot 0',
        );
      },
    );
  });

  group('random and rotating guessing', () {
    test(
      'uniform random taps place >= 94% of runs at frontier 0 with median 0',
      () async {
        final frontiers = <int>[];
        for (var seed = 1; seed <= 200; seed++) {
          final tapRng = Mulberry32(seed + 10000);
          final run = await runLogicSession(
            seed: seed,
            pick: (_, _) => (tapRng.next() * 4).floor().clamp(0, 3),
          );
          frontiers.add(run.session.result!.frontier);
        }
        final zeros = frontiers.where((f) => f == 0).length;
        expect(zeros, greaterThanOrEqualTo(188), reason: 'zeros=$zeros/200');
        final sorted = [...frontiers]..sort();
        expect(sorted[sorted.length ~/ 2], 0);
      },
    );

    test('rotating taps (0, 1, 2, 3, ...) place >= 90% of runs at frontier 0 with median 0', () async {
      final frontiers = <int>[];
      for (var seed = 1; seed <= 200; seed++) {
        var step = 0;
        final run = await runLogicSession(
          seed: seed,
          pick: (_, _) => (step++) % 4,
        );
        frontiers.add(run.session.result!.frontier);
      }
      final zeros = frontiers.where((f) => f == 0).length;
      expect(zeros, greaterThanOrEqualTo(180), reason: 'zeros=$zeros/200');
      final sorted = [...frontiers]..sort();
      expect(sorted[sorted.length ~/ 2], 0);
    });
  });

  group('placement rule and real learners', () {
    List<LevelAnswer> synthAnswers(int right, int asked) => [
      for (var k = 0; k < asked; k++)
        LevelAnswer(i: k, word: 'w$k', story: k + 1, ok: k < right, ms: 500),
    ];

    List<LevelAnswer> frontierAnswers(int right, int asked, {int story = 1}) {
      // Put a right answer at the target story and distribute any misses earlier
      // so `de.every((x) => x.ok)` holds at `story` when `right >= 1`.
      final misses = asked - right;
      return [
        for (var k = 0; k < asked; k++)
          LevelAnswer(
            i: k,
            word: 'w$k',
            story: k == asked - 1 ? story : 1,
            ok: k >= misses,
            ms: 500,
          ),
      ];
    }

    test(
      'levelGuessTail matches exact 4-choice binomial upper-tail cutoffs',
      () {
        expect(levelGuessTail(0, 4), 1.0);
        expect(levelGuessTail(1, 1), closeTo(0.25, 1e-9));
        expect(levelGuessTail(2, 2), closeTo(0.0625, 1e-9));
        expect(levelGuessTail(3, 3), closeTo(0.015625, 1e-9));
        expect(levelGuessTail(3, 3), greaterThan(levelMaxGuessChance));
        expect(levelGuessTail(3, 4), greaterThan(levelMaxGuessChance));
        expect(levelGuessTail(4, 5), greaterThan(levelMaxGuessChance));

        expect(levelGuessTail(4, 4), closeTo(0.00390625, 1e-9));
        expect(levelGuessTail(4, 4), lessThanOrEqualTo(levelMaxGuessChance));
        expect(levelGuessTail(5, 6), lessThanOrEqualTo(levelMaxGuessChance));
        expect(levelGuessTail(6, 7), lessThanOrEqualTo(levelMaxGuessChance));
        expect(levelGuessTail(6, 8), lessThanOrEqualTo(levelMaxGuessChance));
      },
    );

    test('frontier rejects small samples consistent with chance', () {
      for (final (right, asked) in const [
        (1, 1),
        (2, 2),
        (3, 3),
        (3, 4),
        (4, 5),
      ]) {
        final h = frontierAnswers(right, asked, story: 5);
        expect(
          LevelCheckSession.frontier(h, course.levelItems),
          0,
          reason: '$right/$asked should place at 0',
        );
      }
      expect(
        LevelCheckSession.frontier(synthAnswers(0, 3), course.levelItems),
        0,
      );
    });

    test(
      'frontier places at highest qualifying story once guess tail <= 0.01',
      () {
        for (final (right, asked, story) in const [
          (4, 4, 4),
          (5, 5, 6),
          (5, 6, 8),
          (6, 7, 11),
          (6, 8, 12),
        ]) {
          final h = frontierAnswers(right, asked, story: story);
          expect(
            LevelCheckSession.frontier(h, course.levelItems),
            story,
            reason: '$right/$asked at story $story should place at $story',
          );
        }
      },
    );

    test('simulated real learners knowing stories <= K place at K', () async {
      // K = 1 only has 2 items in story 1, so it cannot clear levelMaxGuessChance
      // and stops at 0 without asking impossible confirmation questions.
      final k1Run = await runLogicSession(
        seed: 7,
        pick: (s, ps) {
          final r = ps.indexWhere((p) => p.right);
          return (s.currentStory ?? 0) <= 1 ? r : (r + 1) % 4;
        },
      );
      expect(k1Run.session.result!.frontier, 0);
      expect(
        k1Run.session.answers.length,
        lessThan(levelCap),
        reason: 'K=1 should stop early without exhausting confirmation budget',
      );

      final itemStories = {for (final item in course.levelItems) item.step};
      for (final expected in const [2, 4, 5, 6, 7, 8, 11, 20, 35]) {
        expect(itemStories, contains(expected));
      }

      for (var k = 2; k <= 35; k++) {
        if (!itemStories.contains(k)) continue;
        final run = await runLogicSession(
          seed: 7,
          pick: (s, ps) {
            final r = ps.indexWhere((p) => p.right);
            return (s.currentStory ?? 0) <= k ? r : (r + 1) % 4;
          },
        );
        expect(
          run.session.result!.frontier,
          k,
          reason: 'learner knowing stories <= $k',
        );
      }

      // Codex P2 regression: K = 5 places at 5 and K = 2 places at 2.
      for (final k in const [2, 5]) {
        final run = await runLogicSession(
          seed: 7,
          pick: (s, ps) {
            final r = ps.indexWhere((p) => p.right);
            return (s.currentStory ?? 0) <= k ? r : (r + 1) % 4;
          },
        );
        expect(run.session.result!.frontier, k, reason: 'explicit K=$k check');
      }

      // K = 11 with an early miss on the first item (story 1) still places at 11.
      final slipRun = await runLogicSession(
        seed: 7,
        pick: (s, ps) {
          final r = ps.indexWhere((p) => p.right);
          if (s.index == 0) return (r + 1) % 4;
          return (s.currentStory ?? 0) <= 11 ? r : (r + 1) % 4;
        },
      );
      expect(slipRun.session.result!.frontier, 11);
    });
  });
}
