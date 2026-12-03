import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_level_check.dart';

class _FailingWriteKeyValueStore extends FakeKeyValueStore {
  _FailingWriteKeyValueStore();

  bool failWrites = true;

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) {
      throw StateError('Simulated write failure for $key');
    }
    await super.write(key, value);
  }
}

class _RecordingCheckProgressStore extends FakeProgressStore
    implements CheckProgressStore {
  _RecordingCheckProgressStore();

  final Map<CheckSkill, SkillCheckResult> _results = {};
  final Map<CheckSkill, SkillCheckInProgress> _inProgress = {};
  final List<StageExamResult> _stageExams = [];

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      Map.unmodifiable(_results);

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) => _results[skill];

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
    _results[result.skill] = result;
  }

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      _inProgress[skill];

  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    _inProgress[progress.skill] = progress;
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    _inProgress.remove(skill);
  }

  @override
  List<StageExamResult> get stageExamResults => List.unmodifiable(_stageExams);

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    for (final r in _stageExams.reversed) {
      if (r.stage == stage) return r;
    }
    return null;
  }

  @override
  bool stageExamPassed(CheckLevel stage) =>
      _stageExams.any((r) => r.stage == stage && r.passed);

  @override
  void saveStageExamResult(StageExamResult result) {
    _stageExams.add(result);
  }
}

void main() {
  group('orderedOptionsForTask', () {
    test('balances slots on threeOptions so fixed-spot tapping always scores < 50%', () {
      final testModel = buildBiasedLevelCheckTest();
      final task1 = testModel.paperFor(CheckSkill.reading)!.tasks.first;

      for (final seed in [1, 7, 42, 999, 123456]) {
        final ordered = orderedOptionsForTask(task1, seed: seed);
        for (var spot = 0; spot < 3; spot++) {
          final answers = <String, Object?>{
            for (final item in task1.scoredItems)
              item.id: ordered[item.id]![spot].id,
          };
          final result = scoreTask(task1, answers);
          expect(
            result.correct,
            lessThanOrEqualTo(2),
            reason: 'seed=$seed spot=$spot scored ${result.correct}/5',
          );
          expect(result.shouldStopEarly, isTrue);
        }
      }
    });

    test('balances fillGap and pictureOptions and is deterministic for the same seed', () {
      final full = buildTestLevelCheck();
      final fillGapTask = full.paperFor(CheckSkill.reading)!.tasks[4];
      final first = orderedOptionsForTask(fillGapTask, seed: 31415);
      final second = orderedOptionsForTask(fillGapTask, seed: 31415);

      for (final item in fillGapTask.scoredItems) {
        expect(first[item.id], equals(second[item.id]));
      }

      // 12 items x 3 options -> every spot gets exactly 4 correct hits (< 50%).
      for (var spot = 0; spot < 3; spot++) {
        final answers = <String, Object?>{
          for (final item in fillGapTask.scoredItems)
            item.id: first[item.id]![spot].id,
        };
        final score = scoreTask(fillGapTask, answers);
        expect(score.correct, 4);
        expect(score.shouldStopEarly, isTrue);
      }

      final picTask = buildPictureAndExampleCheckTest()
          .paperFor(CheckSkill.reading)!
          .tasks
          .first;
      final picOrdered = orderedOptionsForTask(picTask, seed: 88);
      // Example keeps original order verbatim.
      expect(
        picOrdered['pr1-ex']!.map((o) => o.id).toList(),
        equals(['ex0', 'ex1']),
      );
      // Scored items have distinct target slots across 2 items of 3 options.
      final slot0 = picOrdered['pr1-i1']!.indexWhere((o) => o.id == 'p0');
      final slot1 = picOrdered['pr1-i2']!.indexWhere((o) => o.id == 'p1');
      expect(slot0, isNot(equals(slot1)));
    });

    test('preserves original option order for match, optionBank, and sharedOptions', () {
      final full = buildTestLevelCheck();
      final matchTask = full.paperFor(CheckSkill.reading)!.tasks[2];
      final bankSingle = full.paperFor(CheckSkill.listening)!.tasks[0];
      final bankMulti = full.paperFor(CheckSkill.listening)!.tasks[5];

      final matchOrdered = orderedOptionsForTask(matchTask, seed: 12);
      for (final item in matchTask.scoredItems) {
        expect(matchOrdered[item.id], equals(matchTask.sharedOptions));
      }

      final bankOrdered = orderedOptionsForTask(bankSingle, seed: 12);
      for (final item in bankSingle.scoredItems) {
        expect(bankOrdered[item.id], equals(bankSingle.sharedOptions));
      }

      final multiOrdered = orderedOptionsForTask(bankMulti, seed: 12);
      expect(
        multiOrdered[bankMulti.scoredItems.first.id],
        equals(bankMulti.scoredItems.first.options),
      );
    });

    test('distributes extra remainder slot across all option positions for uneven item counts', () {
      final task = CheckTask(
        id: 'uneven-4x3',
        number: 1,
        kind: CheckTaskKind.threeOptions,
        title: 'Four items',
        instructions: 'Choose one.',
        items: [
          for (var i = 1; i <= 4; i++)
            CheckItem(
              id: 'u-$i',
              prompt: 'Question $i',
              options: const [
                CheckOption(id: 'o0', text: 'Zero'),
                CheckOption(id: 'o1', text: 'One'),
                CheckOption(id: 'o2', text: 'Two'),
              ],
              answerKey: CheckAnswerKey(correctOptionId: 'o0'),
            ),
        ],
      );

      final extraSlotsSeen = <int>{};
      for (var seed = 1; seed <= 30; seed++) {
        final ordered = orderedOptionsForTask(task, seed: seed);
        final slotCounts = [0, 0, 0];
        for (final item in task.scoredItems) {
          final slot = ordered[item.id]!.indexWhere((o) => o.id == 'o0');
          expect(slot, inInclusiveRange(0, 2));
          slotCounts[slot]++;
        }
        // 4 items across 3 options: one slot gets 2 items and the other two get 1.
        expect(slotCounts.where((c) => c == 2).length, 1);
        expect(slotCounts.where((c) => c == 1).length, 2);
        extraSlotsSeen.add(slotCounts.indexOf(2));
      }

      expect(extraSlotsSeen, equals({0, 1, 2}));
    });
  });

  group('scoring and scale helpers', () {
    test('paperQuestionCount counts 38 Reading and 38 Listening points', () {
      final check = buildTestLevelCheck();
      expect(paperQuestionCount(check.paperFor(CheckSkill.reading)!), 38);
      expect(paperQuestionCount(check.paperFor(CheckSkill.listening)!), 38);
    });

    test('excludes isExample items and scores multi-select partially', () {
      final picTest = buildPictureAndExampleCheckTest();
      final paper = picTest.paperFor(CheckSkill.reading)!;
      expect(paperQuestionCount(paper), 2);

      // Even if someone passes an answer for the example item, it is ignored.
      final res = scorePaper(
        paper,
        answers: {'pr1-ex': 'ex0', 'pr1-i1': 'p0'},
        completedUpToTaskIndex: 0,
        completedAtMs: 1000,
        testId: picTest.id,
      );
      expect(res.points, 125); // 1 of 2 -> 125/250

      final full = buildTestLevelCheck();
      final listening = full.paperFor(CheckSkill.listening)!;
      final task6 = listening.tasks[5];
      expect(itemQuestionCount(task6.scoredItems.first), 6);
      final task6Score = scoreTask(task6, {
        task6.scoredItems.first.id: ['t0', 't2', 't3', 't9', 't10', 't11'],
      });
      expect(task6Score.correct, 3);
      expect(task6Score.total, 6);
      expect(task6Score.shouldStopEarly, isFalse);

      // Over-selecting returns 0 per CheckAnswerKey.matchedOptionCount.
      final overSelect = scoreTask(task6, {
        task6.scoredItems.first.id: ['t0', 't1', 't2', 't3', 't5', 't7', 't8'],
      });
      expect(overSelect.correct, 0);
      expect(overSelect.shouldStopEarly, isTrue);
    });

    test('countTaskAnswered handles multi-select and single-select tasks', () {
      final full = buildTestLevelCheck();
      final r1 = full.paperFor(CheckSkill.reading)!.tasks[0];
      expect(countTaskAnswered(r1, {'r1-i1': 'b', '_check_seed': 1}), 1);

      final l6 = full.paperFor(CheckSkill.listening)!.tasks[5];
      expect(
        countTaskAnswered(l6, {
          'l6-i1': ['t0', 't2', 't3'],
        }),
        3,
      );
    });

    test('sieleBarFraction stays inside 0..1 across all bands', () {
      for (final skill in CheckSkill.values) {
        expect(sieleBarFraction(skill, 0), greaterThan(0.0));
        expect(sieleBarFraction(skill, 250), lessThan(1.0));
        expect(
          sieleBarFraction(skill, 200),
          greaterThan(sieleBarFraction(skill, 100)),
        );
      }
    });
  });

  group('CheckStateStore', () {
    test('persists via CheckProgressStore and keeps best result on retake', () {
      final progress = _RecordingCheckProgressStore();
      final fallback = FakeKeyValueStore();
      final store = CheckStateStore(
        progress: progress,
        fallbackStorage: fallback,
      );

      final inProg = SkillCheckInProgress(
        skill: CheckSkill.reading,
        testId: 't1',
        taskIndex: 1,
        itemIndex: 2,
        answers: const {'a': 'b', checkSeedKey: 42},
        elapsedSeconds: 30,
        startedAtMs: 100,
        updatedAtMs: 130,
      );
      store.saveInProgress(inProg);
      expect(store.inProgressFor(CheckSkill.reading), equals(inProg));

      final first = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.reading,
        points: 130,
        completedAtMs: 200,
        testId: 't1',
      );
      final o1 = store.saveResult(first);
      expect(o1.previous, isNull);
      expect(o1.kept, equals(first));
      expect(store.inProgressFor(CheckSkill.reading), isNull);

      // Lower retake never lowers stored level.
      final lower = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.reading,
        points: 40,
        completedAtMs: 300,
        testId: 't1',
      );
      final o2 = store.saveResult(lower);
      expect(o2.kept, equals(first));
      expect(o2.keptPreviousHigher, isTrue);
      expect(store.resultFor(CheckSkill.reading), equals(first));

      // Higher retake upgrades stored level.
      final higher = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.reading,
        points: 190,
        completedAtMs: 400,
        testId: 't1',
      );
      final o3 = store.saveResult(higher);
      expect(o3.improved, isTrue);
      expect(o3.kept, equals(higher));
      expect(store.resultFor(CheckSkill.reading), equals(higher));
    });

    test('falls back to KeyValueStore when ProgressStore lacks CheckProgressStore', () {
      final fallback = FakeKeyValueStore();
      final store1 = CheckStateStore(
        progress: FakeProgressStore(),
        fallbackStorage: fallback,
      );

      store1.saveInProgress(
        SkillCheckInProgress(
          skill: CheckSkill.listening,
          testId: 't1',
          taskIndex: 2,
          itemIndex: 1,
          answers: const {'l3-i1': 'm0', checkSeedKey: 9},
          elapsedSeconds: 45,
          startedAtMs: 1000,
          updatedAtMs: 1045,
        ),
      );

      // Re-reading from a new store instance with the same KeyValueStore works.
      final store2 = CheckStateStore(
        progress: FakeProgressStore(),
        fallbackStorage: fallback,
      );
      expect(store2.inProgressFor(CheckSkill.listening)?.taskIndex, 2);
      expect(
        store2.inProgressFor(CheckSkill.listening)?.answers['l3-i1'],
        'm0',
      );

      final res = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.listening,
        points: 80,
        completedAtMs: 2000,
        testId: 't1',
      );
      store2.saveResult(res);
      expect(store2.inProgressFor(CheckSkill.listening), isNull);

      final store3 = CheckStateStore(
        progress: FakeProgressStore(),
        fallbackStorage: fallback,
      );
      expect(store3.resultFor(CheckSkill.listening), equals(res));
    });

    test(
      'reports fallback storage write failures and invalidates in-memory cache',
      () async {
        final fallback = _FailingWriteKeyValueStore();
        final errors = <Object>[];
        final store = CheckStateStore(
          progress: FakeProgressStore(),
          fallbackStorage: fallback,
          onStorageError: (error, _) => errors.add(error),
        );

        store.saveInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: 't1',
            taskIndex: 0,
            itemIndex: 1,
            answers: const {'r1-i1': 'a', checkSeedKey: 7},
            elapsedSeconds: 10,
            startedAtMs: 100,
            updatedAtMs: 110,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(errors, hasLength(1));
        expect(store.inProgressFor(CheckSkill.reading), isNull);

        store.saveResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.reading,
            points: 120,
            completedAtMs: 500,
            testId: 't1',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(errors, hasLength(2));
        expect(store.resultFor(CheckSkill.reading), isNull);
      },
    );
  });
}
