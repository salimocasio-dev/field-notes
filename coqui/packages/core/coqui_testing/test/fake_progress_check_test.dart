import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z

Future<int> _countEvents(Stream<void> stream, void Function() act) async {
  var count = 0;
  final sub = stream.listen((_) => count++);
  act();
  await Future<void>.delayed(Duration.zero);
  await sub.cancel();
  return count;
}

SkillCheckResult _skillResult(
  CheckSkill skill,
  CheckLevel level, {
  num points = 100,
  int completedAtMs = _t0,
  String? testId,
}) => SkillCheckResult(
  skill: skill,
  points: points,
  level: level,
  completedAtMs: completedAtMs,
  testId: testId,
);

SkillCheckInProgress _inProgress(
  CheckSkill skill, {
  String testId = 'wip',
  int taskIndex = 1,
  Map<String, Object?> answers = const {},
}) => SkillCheckInProgress(
  skill: skill,
  testId: testId,
  taskIndex: taskIndex,
  itemIndex: 2,
  answers: answers,
  elapsedSeconds: 45,
  startedAtMs: _t0,
  updatedAtMs: _t0 + 45000,
);

StageExamResult _stageExam(
  CheckLevel stage, {
  required bool passed,
  int completedAtMs = _t0,
  String? testId,
  num? points,
}) {
  final score = points ?? (passed ? 18 : 10);
  return StageExamResult(
    stage: stage,
    reading: StageExamPaperResult(skill: CheckSkill.reading, points: score),
    writing: StageExamPaperResult(skill: CheckSkill.writing, points: score),
    listening: StageExamPaperResult(skill: CheckSkill.listening, points: score),
    speaking: StageExamPaperResult(skill: CheckSkill.speaking, points: score),
    completedAtMs: completedAtMs,
    testId: testId,
  );
}

void _saveAllSkills(
  FakeProgressStore store,
  CheckLevel level, {
  CheckLevel? speaking,
}) {
  for (final skill in CheckSkill.values) {
    store.saveSkillCheckResult(
      _skillResult(
        skill,
        skill == CheckSkill.speaking ? (speaking ?? level) : level,
        points: 90,
      ),
    );
  }
}

void main() {
  group('saved progress visibility', () {
    final result = _skillResult(
      CheckSkill.reading,
      CheckLevel.belowA1,
      points: 0,
    );
    final checkpoint = _inProgress(CheckSkill.reading, taskIndex: 0);
    final exam = _stageExam(CheckLevel.a1, passed: false, points: 0);

    final checkWriters = <String, void Function(FakeProgressStore)>{
      'a zero-score skill result': (store) =>
          store.saveSkillCheckResult(result),
      'a resumable checkpoint at task zero': (store) =>
          store.saveSkillCheckInProgress(checkpoint),
      'a completed failed exam with zero scores': (store) =>
          store.saveStageExamResult(exam),
    };

    for (final entry in checkWriters.entries) {
      test('${entry.key} counts on its own and after reimport', () {
        final store = FakeProgressStore(language: arabicTestLanguage);
        expect(store.hasProgress, isFalse);
        entry.value(store);
        expect(store.hasProgress, isTrue);
        expect(store.raw['palabras'], isEmpty);
        expect(store.raw['cuentos'], isEmpty);
        final json = store.export();

        store.reset();
        expect(store.hasProgress, isFalse);
        expect(FakeProgressStore(json: json).hasProgress, isTrue);
        store.import(json);
        expect(store.hasProgress, isTrue);

        store.import('{}');
        expect(store.hasProgress, isFalse);
      });
    }

    test('clearing the last checkpoint removes visibility', () {
      final store = FakeProgressStore()..saveSkillCheckInProgress(checkpoint);
      expect(store.hasProgress, isTrue);
      store.clearSkillCheckInProgress(CheckSkill.reading);
      expect(store.hasProgress, isFalse);
    });

    test(
      'truthy word or story values count, while unrelated state does not',
      () {
        final store = FakeProgressStore(
          json: '{"palabras":{"w":false,"x":0},"cuentos":{"s":null,"t":""}}',
        );
        store
          ..addMinutes(1)
          ..markA1Done();
        expect(store.hasProgress, isFalse);

        store.import('{"palabras":{"w":{}},"cuentos":[]}');
        expect(store.hasProgress, isTrue);
        store.import('{"palabras":[],"cuentos":{"s":{"n":0}}}');
        expect(store.hasProgress, isTrue);
      },
    );

    test('ignores invalid, incomplete, and mismatched check records', () {
      final resultJson = result.toJson();
      final checkpointJson = checkpoint.toJson();
      final examJson = exam.toJson();
      final readingPaper = exam.reading.toJson();
      final invalidChecks = <Object?>[
        'junk',
        {'skills': [], 'inProgress': false, 'stageExams': {}},
        for (final field in ['points', 'completedAtMs'])
          {
            'skills': {
              'reading': {...resultJson}..remove(field),
            },
          },
        {
          'skills': {
            'reading': {...resultJson, 'points': '0'},
          },
        },
        {
          'skills': {'writing': resultJson},
        },
        for (final field in ['taskIndex', 'startedAtMs', 'updatedAtMs'])
          {
            'inProgress': {
              'reading': {...checkpointJson}..remove(field),
            },
          },
        {
          'inProgress': {'writing': checkpointJson},
        },
        {
          'inProgress': {
            'reading': {...checkpointJson, 'testId': '  '},
          },
        },
        {
          'inProgress': {
            'reading': {...checkpointJson, 'taskIndex': -1},
          },
        },
        {
          'stageExams': [
            {...examJson}..remove('completedAtMs'),
          ],
        },
        {
          'stageExams': [
            {...examJson}..remove('speaking'),
          ],
        },
        {
          'stageExams': [
            {...examJson, 'reading': readingPaper..remove('points')},
          ],
        },
        {
          'stageExams': [
            {...examJson, 'reading': exam.writing.toJson()},
          ],
        },
      ];
      for (final checks in invalidChecks) {
        final store = FakeProgressStore(json: jsonEncode({'checks': checks}));
        expect(store.hasProgress, isFalse, reason: '$checks');
      }
    });

    test('check readers still decode missing numeric fields as zero', () {
      final store = FakeProgressStore(
        json: jsonEncode({
          'checks': {
            'skills': {'reading': result.toJson()..remove('points')},
            'inProgress': {'reading': checkpoint.toJson()..remove('taskIndex')},
            'stageExams': [
              {
                ...exam.toJson(),
                'reading': exam.reading.toJson()..remove('points'),
              },
            ],
          },
        }),
      );
      expect(store.skillCheckResult(CheckSkill.reading)?.points, 0);
      expect(store.skillCheckInProgress(CheckSkill.reading)?.taskIndex, 0);
      expect(store.stageExamResults.single.reading.points, 0);
      expect(store.hasProgress, isFalse);
    });
  });

  group('FakeProgressStore as CheckProgressStore', () {
    test('implements CheckProgressStore and delegates via ProgressStore', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      expect(store, isA<CheckProgressStore>());

      final ProgressStore asProgress = store;
      final wip = _inProgress(CheckSkill.reading, answers: const {'q1': 'a'});
      asProgress.saveSkillCheckInProgress(wip);
      expect(asProgress.skillCheckInProgress(CheckSkill.reading), wip);
      asProgress.clearSkillCheckInProgress(CheckSkill.reading);
      expect(asProgress.skillCheckInProgress(CheckSkill.reading), isNull);

      final r = _skillResult(CheckSkill.reading, CheckLevel.a1, points: 50);
      asProgress.saveSkillCheckResult(r);
      expect(asProgress.skillCheckResult(CheckSkill.reading), r);
      expect(asProgress.skillCheckResults, {CheckSkill.reading: r});

      final exam = _stageExam(CheckLevel.a1, passed: false);
      asProgress.saveStageExamResult(exam);
      expect(asProgress.stageExamResults, [exam]);
      expect(asProgress.latestStageExamResult(CheckLevel.a1), exam);
      expect(asProgress.stageExamPassed(CheckLevel.a1), isFalse);
    });

    test('an empty store reads empty, never saves, and exports unchanged', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final before = store.export();
      expect(store.skillCheckResults, isEmpty);
      for (final skill in CheckSkill.values) {
        expect(store.skillCheckResult(skill), isNull);
        expect(store.skillCheckInProgress(skill), isNull);
      }
      expect(store.stageExamResults, isEmpty);
      for (final stage in CheckLevel.values) {
        expect(store.latestStageExamResult(stage), isNull);
        expect(store.stageExamPassed(stage), isFalse);
      }
      expect(store.checkPlacementStage, isNull);
      expect(store.saves, 0);
      expect(store.raw.containsKey('checks'), isFalse);
      expect(store.export(), before);
      expect(
        before,
        '{"palabras":{},"dias":{},"cuentos":{},'
        '"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},'
        '"minutos":0,"v":1,"nivel":{"cefr":"A1"}}',
      );
      expect(store.cefrLevel, 'A1');
    });
  });

  group('per-skill level check results', () {
    test('partial skills persist, do not compute placement, and write the shared JSON shape', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final r = _skillResult(CheckSkill.reading, CheckLevel.a2, points: 90);
      final l = _skillResult(CheckSkill.listening, CheckLevel.b1, points: 140);
      final w = _skillResult(CheckSkill.writing, CheckLevel.a1, points: 50);
      store
        ..saveSkillCheckResult(r)
        ..saveSkillCheckResult(l)
        ..saveSkillCheckResult(w);

      expect(store.skillCheckResults, {
        CheckSkill.reading: r,
        CheckSkill.listening: l,
        CheckSkill.writing: w,
      });
      expect(store.skillCheckResult(CheckSkill.speaking), isNull);
      expect(store.checkPlacementStage, isNull);
      expect(store.cefrLevel, 'A1');
      expect(store.a1Done, isFalse);
      expect(store.saves, 3);

      final checks = store.raw['checks'] as Map<String, dynamic>;
      expect(checks.keys, ['skills']);
      expect((checks['skills'] as Map).keys, [
        'reading',
        'listening',
        'writing',
      ]);
      expect((checks['skills'] as Map)['reading'], r.toJson());
    });

    test('completing all 4 skills raises the level to the placement stage', () {
      const cases = <(CheckLevel, CheckLevel, String, bool)>[
        (CheckLevel.belowA1, CheckLevel.a1, 'A1', false),
        (CheckLevel.a1, CheckLevel.a2, 'A2', true),
        (CheckLevel.a2, CheckLevel.b1, 'B1', true),
        (CheckLevel.b1, CheckLevel.b2, 'B2', true),
        (CheckLevel.b2, CheckLevel.c1, 'C1', true),
        (CheckLevel.c1, CheckLevel.c2, 'C2', true),
      ];
      for (final (lowest, placement, cefr, a1Done) in cases) {
        final store = FakeProgressStore(clock: FakeClock(_t0));
        _saveAllSkills(store, CheckLevel.c1, speaking: lowest);
        expect(store.checkPlacementStage, placement);
        expect(store.cefrLevel, cefr);
        expect(store.levelResult?['cefr'], cefr);
        expect(store.a1Done, a1Done);
      }
    });

    test('retakes keep the better result, upgrade when higher, and avoid redundant saves', () async {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      store
        ..saveSkillCheckResult(
          _skillResult(CheckSkill.reading, CheckLevel.a2, points: 80),
        )
        ..saveSkillCheckResult(
          _skillResult(CheckSkill.listening, CheckLevel.a2, points: 80),
        )
        ..saveSkillCheckResult(
          _skillResult(CheckSkill.writing, CheckLevel.a2, points: 80),
        );
      final sA1 = _skillResult(CheckSkill.speaking, CheckLevel.a1, points: 50);
      store.saveSkillCheckResult(sA1);
      expect(store.saves, 4);
      expect(store.cefrLevel, 'A2');

      // Lower level: kept, no save, no event.
      final lowerLevel = _skillResult(
        CheckSkill.speaking,
        CheckLevel.belowA1,
        points: 20,
        completedAtMs: _t0 + 1000,
      );
      expect(
        await _countEvents(
          store.changes,
          () => store.saveSkillCheckResult(lowerLevel),
        ),
        0,
      );
      expect(store.saves, 4);
      expect(store.skillCheckResult(CheckSkill.speaking), sA1);
      expect(store.cefrLevel, 'A2');

      // Same level, lower points: kept.
      final lowerPoints = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a1,
        points: 45,
        completedAtMs: _t0 + 2000,
      );
      store.saveSkillCheckResult(lowerPoints);
      expect(store.saves, 4);
      expect(store.skillCheckResult(CheckSkill.speaking), sA1);

      // Same level, equal points: replaced, one save.
      final equalPoints = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a1,
        points: 50,
        completedAtMs: _t0 + 3000,
        testId: 'retake-eq',
      );
      expect(
        await _countEvents(
          store.changes,
          () => store.saveSkillCheckResult(equalPoints),
        ),
        1,
      );
      expect(store.saves, 5);
      expect(store.skillCheckResult(CheckSkill.speaking), equalPoints);

      // Same level, higher points: replaced.
      final higherPoints = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a1,
        points: 70,
        completedAtMs: _t0 + 4000,
      );
      store.saveSkillCheckResult(higherPoints);
      expect(store.skillCheckResult(CheckSkill.speaking), higherPoints);
      expect(store.cefrLevel, 'A2');

      // Higher level: replaced, placement lifts to B1.
      final higherLevel = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a2,
        points: 95,
        completedAtMs: _t0 + 5000,
      );
      store.saveSkillCheckResult(higherLevel);
      expect(store.skillCheckResult(CheckSkill.speaking), higherLevel);
      expect(store.checkPlacementStage, CheckLevel.b1);
      expect(store.cefrLevel, 'B1');
      expect(store.levelResult?['cefr'], 'B1');
    });

    test('never lowers a higher stored level, presume included', () {
      final a1Done = FakeProgressStore(clock: FakeClock(_t0))..markA1Done();
      for (final skill in CheckSkill.values) {
        a1Done.saveSkillCheckResult(
          _skillResult(skill, CheckLevel.belowA1, points: 10),
        );
      }
      expect(a1Done.checkPlacementStage, CheckLevel.a1);
      expect(a1Done.cefrLevel, 'A2');
      expect(a1Done.levelResult?['cefr'], 'A2');

      final presumed = FakeProgressStore(clock: FakeClock(_t0))
        ..presume(['hola'], ['s1'], const [], cefr: 'B1');
      for (final skill in CheckSkill.values) {
        presumed.saveSkillCheckResult(
          _skillResult(skill, CheckLevel.a1, points: 45),
        );
      }
      expect(presumed.checkPlacementStage, CheckLevel.a2);
      expect(presumed.cefrLevel, 'B1');
      expect(presumed.levelResult?['cefr'], 'B1');

      // presume after check results keeps checks and does not lower the level.
      final checkFirst = FakeProgressStore(clock: FakeClock(_t0));
      _saveAllSkills(checkFirst, CheckLevel.a2);
      expect(checkFirst.cefrLevel, 'B1');
      checkFirst.presume(['casa'], ['s1'], const [], cefr: 'A1');
      expect(checkFirst.cefrLevel, 'B1');
      expect(checkFirst.levelResult?['cefr'], 'B1');
      expect(checkFirst.skillCheckResults.length, 4);
      expect(checkFirst.checkPlacementStage, CheckLevel.b1);
    });

    test('skillCheckResults is unmodifiable', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      expect(
        () => store.skillCheckResults[CheckSkill.reading] = _skillResult(
          CheckSkill.reading,
          CheckLevel.a1,
        ),
        throwsUnsupportedError,
      );
      store.saveSkillCheckResult(
        _skillResult(CheckSkill.reading, CheckLevel.a1),
      );
      expect(
        () => store.skillCheckResults[CheckSkill.writing] = _skillResult(
          CheckSkill.writing,
          CheckLevel.a1,
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('resumable mid-skill state', () {
    test(
      'saving always saves once and leaves results and level alone',
      () async {
        final store = FakeProgressStore(clock: FakeClock(_t0));
        final reading = _inProgress(
          CheckSkill.reading,
          answers: const {
            't1': ['a', 'b'],
            't2': {'gap1': 'mesa', 'gap2': 3},
          },
        );
        final listening = _inProgress(CheckSkill.listening, taskIndex: 0);
        expect(
          await _countEvents(
            store.changes,
            () => store.saveSkillCheckInProgress(reading),
          ),
          1,
        );
        store.saveSkillCheckInProgress(listening);
        // Saving the same state again still saves.
        store.saveSkillCheckInProgress(listening);
        expect(store.saves, 3);
        expect(store.skillCheckInProgress(CheckSkill.reading), reading);
        expect(store.skillCheckInProgress(CheckSkill.listening), listening);
        expect(store.skillCheckInProgress(CheckSkill.writing), isNull);
        expect(store.skillCheckResults, isEmpty);
        expect(store.cefrLevel, 'A1');
      },
    );

    test(
      'clear removes only that skill, drops empty maps, and is idempotent',
      () async {
        final store = FakeProgressStore(clock: FakeClock(_t0));
        expect(
          await _countEvents(
            store.changes,
            () => store.clearSkillCheckInProgress(CheckSkill.reading),
          ),
          0,
        );
        expect(store.saves, 0);
        expect(store.raw.containsKey('checks'), isFalse);

        final rProg = _inProgress(CheckSkill.reading, testId: 'r1');
        final wProg = _inProgress(CheckSkill.writing, testId: 'w1');
        store
          ..saveSkillCheckInProgress(rProg)
          ..saveSkillCheckInProgress(wProg);
        expect(store.saves, 2);

        expect(
          await _countEvents(
            store.changes,
            () => store.clearSkillCheckInProgress(CheckSkill.reading),
          ),
          1,
        );
        expect(store.saves, 3);
        expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
        expect(store.skillCheckInProgress(CheckSkill.writing), wProg);

        store.clearSkillCheckInProgress(CheckSkill.reading);
        expect(store.saves, 3);

        store.clearSkillCheckInProgress(CheckSkill.writing);
        expect(store.saves, 4);
        expect(store.raw.containsKey('checks'), isFalse);

        // Results keep `checks` alive; only `inProgress` goes.
        store
          ..saveSkillCheckResult(
            _skillResult(CheckSkill.reading, CheckLevel.a1),
          )
          ..saveSkillCheckInProgress(wProg)
          ..clearSkillCheckInProgress(CheckSkill.writing);
        final checks = store.raw['checks'] as Map<String, dynamic>;
        expect(checks.containsKey('inProgress'), isFalse);
        expect(checks.containsKey('skills'), isTrue);
      },
    );

    test('a result clears that skill even when a lower retake is kept, other skills stay', () async {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final best = _skillResult(CheckSkill.reading, CheckLevel.b1, points: 150);
      store.saveSkillCheckResult(best);
      final rProg = _inProgress(CheckSkill.reading, testId: 'r-retake');
      final sProg = _inProgress(CheckSkill.speaking, testId: 's-1');
      store
        ..saveSkillCheckInProgress(rProg)
        ..saveSkillCheckInProgress(sProg);
      final before = store.saves;

      final lowerRetake = _skillResult(
        CheckSkill.reading,
        CheckLevel.a1,
        points: 40,
        completedAtMs: _t0 + 3000,
      );
      expect(
        await _countEvents(
          store.changes,
          () => store.saveSkillCheckResult(lowerRetake),
        ),
        1,
      );
      expect(store.saves, before + 1);
      expect(store.skillCheckResult(CheckSkill.reading), best);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.skillCheckInProgress(CheckSkill.speaking), sProg);
    });
  });

  group('stage exam results', () {
    test('a failed A1 exam is kept without raising the level', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final failed = _stageExam(CheckLevel.a1, passed: false, testId: 'a1-1');
      store.saveStageExamResult(failed);
      expect(store.saves, 1);
      expect(store.stageExamPassed(CheckLevel.a1), isFalse);
      expect(store.latestStageExamResult(CheckLevel.a1), failed);
      expect(store.stageExamResults, [failed]);
      expect(store.a1Done, isFalse);
      expect(store.cefrLevel, 'A1');
      expect(store.levelResult?['cefr'], 'A1');
    });

    test('a passed A1 exam marks A1 done and saves once', () async {
      final clock = FakeClock(_t0);
      final store = FakeProgressStore(clock: clock);
      final passed = _stageExam(CheckLevel.a1, passed: true, testId: 'a1-pass');
      expect(
        await _countEvents(
          store.changes,
          () => store.saveStageExamResult(passed),
        ),
        1,
      );
      expect(store.saves, 1);
      expect(store.stageExamPassed(CheckLevel.a1), isTrue);
      expect(store.a1Done, isTrue);
      expect(store.cefrLevel, 'A2');
      expect(store.levelResult, {'cefr': 'A2', 'a1Done': _t0});
    });

    test('a passed A1 exam when A1 is already done still saves once', () {
      final clock = FakeClock(_t0);
      final store = FakeProgressStore(clock: clock)..markA1Done();
      expect(store.saves, 1);
      clock.now = _t0 + 5000;
      final passed = _stageExam(
        CheckLevel.a1,
        passed: true,
        completedAtMs: _t0 + 5000,
      );
      store.saveStageExamResult(passed);
      expect(store.saves, 2);
      expect(store.stageExamResults, [passed]);
      expect(store.levelResult?['a1Done'], _t0);
    });

    test('a failed higher exam saves once and leaves the level', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      store.saveStageExamResult(_stageExam(CheckLevel.a2, passed: false));
      expect(store.saves, 1);
      expect(store.cefrLevel, 'A1');
    });

    test('a later fail keeps the stage passed while becoming the latest', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final passed = _stageExam(
        CheckLevel.a1,
        passed: true,
        completedAtMs: _t0,
        testId: 'a1-pass',
      );
      final failedLater = _stageExam(
        CheckLevel.a1,
        passed: false,
        completedAtMs: _t0 + 10000,
        testId: 'a1-fail-later',
      );
      store
        ..saveStageExamResult(passed)
        ..saveStageExamResult(failedLater);
      expect(store.stageExamPassed(CheckLevel.a1), isTrue);
      expect(store.a1Done, isTrue);
      expect(store.cefrLevel, 'A2');
      expect(store.latestStageExamResult(CheckLevel.a1), failedLater);
      expect(store.stageExamResults, [passed, failedLater]);
    });

    test(
      'passed higher exams raise the level one stage, clamp at C2, never lower',
      () {
        final store = FakeProgressStore(clock: FakeClock(_t0));
        final passA2 = _stageExam(CheckLevel.a2, passed: true);
        store.saveStageExamResult(passA2);
        expect(store.saves, 1);
        expect(store.cefrLevel, 'B1');
        expect(store.levelResult?['cefr'], 'B1');
        expect(store.stageExamPassed(CheckLevel.a2), isTrue);
        expect(store.stageExamPassed(CheckLevel.a1), isFalse);

        final higher = FakeProgressStore(clock: FakeClock(_t0))
          ..presume(['hola'], ['s1'], const [], cefr: 'B2');
        final savesBefore = higher.saves;
        higher.saveStageExamResult(passA2);
        expect(higher.saves, savesBefore + 1);
        expect(higher.cefrLevel, 'B2');
        expect(higher.levelResult?['cefr'], 'B2');

        store.saveStageExamResult(_stageExam(CheckLevel.b1, passed: true));
        expect(store.cefrLevel, 'B2');
        store.saveStageExamResult(_stageExam(CheckLevel.b2, passed: true));
        expect(store.cefrLevel, 'C1');
        store.saveStageExamResult(_stageExam(CheckLevel.c1, passed: true));
        expect(store.cefrLevel, 'C2');
        store.saveStageExamResult(_stageExam(CheckLevel.c2, passed: true));
        expect(store.cefrLevel, 'C2');
        expect(store.saves, 5);
      },
    );

    test('stageExamResults is unmodifiable and latest orders by completedAtMs, later entry on a tie', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      final a1Old = _stageExam(
        CheckLevel.a1,
        passed: false,
        completedAtMs: 100,
        testId: 'a1-old',
      );
      final a1Newest = _stageExam(
        CheckLevel.a1,
        passed: true,
        completedAtMs: 300,
        testId: 'a1-newest',
      );
      final a1Mid = _stageExam(
        CheckLevel.a1,
        passed: false,
        completedAtMs: 200,
        testId: 'a1-mid',
      );
      final a2Tie1 = _stageExam(
        CheckLevel.a2,
        passed: false,
        completedAtMs: 500,
        testId: 'a2-tie-1',
      );
      final a2Tie2 = _stageExam(
        CheckLevel.a2,
        passed: true,
        completedAtMs: 500,
        testId: 'a2-tie-2',
      );
      store
        ..saveStageExamResult(a1Old)
        ..saveStageExamResult(a1Newest)
        ..saveStageExamResult(a1Mid)
        ..saveStageExamResult(a2Tie1)
        ..saveStageExamResult(a2Tie2);

      final list = store.stageExamResults;
      expect(list, [a1Old, a1Newest, a1Mid, a2Tie1, a2Tie2]);
      expect(() => list.add(a1Old), throwsUnsupportedError);
      expect(store.latestStageExamResult(CheckLevel.a1), a1Newest);
      expect(store.latestStageExamResult(CheckLevel.a2), a2Tie2);
      expect(store.latestStageExamResult(CheckLevel.b1), isNull);
    });
  });

  group('JSON, healing, resilience, and reset', () {
    test(
      'export, import, and the json constructor round-trip all three kinds',
      () {
        final store = FakeProgressStore(clock: FakeClock(_t0));
        final result = _skillResult(
          CheckSkill.reading,
          CheckLevel.a2,
          points: 90,
        );
        final wip = _inProgress(
          CheckSkill.writing,
          answers: const {
            't1': ['a', 'b'],
          },
        );
        final exam = _stageExam(CheckLevel.a1, passed: false, testId: 'e1');
        store
          ..saveSkillCheckResult(result)
          ..saveSkillCheckInProgress(wip)
          ..saveStageExamResult(exam);

        final json = store.export();
        final decoded = jsonDecode(json) as Map<String, dynamic>;
        expect((decoded['checks'] as Map).keys, [
          'skills',
          'inProgress',
          'stageExams',
        ]);

        void expectAll(FakeProgressStore s) {
          expect(s.skillCheckResults, {CheckSkill.reading: result});
          expect(s.skillCheckInProgress(CheckSkill.writing), wip);
          expect(s.stageExamResults, [exam]);
        }

        final constructed = FakeProgressStore(
          clock: FakeClock(_t0),
          json: json,
        );
        expectAll(constructed);
        expect(constructed.saves, 0);
        expect(constructed.export(), json);

        final imported = FakeProgressStore(clock: FakeClock(_t0))..import(json);
        expectAll(imported);
        expect(imported.export(), json);
      },
    );

    test('malformed stored checks do not throw and recover on write', () {
      for (final rawChecks in ['null', '123', '"bad"', '[]']) {
        final store = FakeProgressStore(
          clock: FakeClock(_t0),
          json: '{"checks":$rawChecks}',
        );
        expect(store.saves, 0);
        expect(store.skillCheckResults, isEmpty);
        expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
        expect(store.stageExamResults, isEmpty);
        expect(store.cefrLevel, 'A1');

        final r = _skillResult(CheckSkill.reading, CheckLevel.a1, points: 50);
        store.saveSkillCheckResult(r);
        expect(store.skillCheckResult(CheckSkill.reading), r);
      }

      final validReading = _skillResult(
        CheckSkill.reading,
        CheckLevel.a2,
        points: 100,
      );
      final validExam = _stageExam(CheckLevel.a1, passed: false, testId: 'ok');
      final store = FakeProgressStore(
        clock: FakeClock(_t0),
        json: jsonEncode({
          'checks': {
            'skills': {
              'reading': validReading.toJson(),
              // Stored under the wrong key.
              'listening': _skillResult(
                CheckSkill.writing,
                CheckLevel.b1,
              ).toJson(),
              'writing': 'not-a-map',
              'speaking': {'skill': 'speaking', 'points': 9999, 'level': 'c1'},
            },
            'inProgress': {
              'reading': _inProgress(CheckSkill.writing).toJson(),
              'listening': {'skill': 'listening', 'taskIndex': -1},
            },
            'stageExams': [
              'bad-item',
              {'stage': 'belowA1'},
              validExam.toJson(),
            ],
          },
        }),
      );
      expect(store.saves, 0);
      expect(store.skillCheckResults, {CheckSkill.reading: validReading});
      expect(store.skillCheckResult(CheckSkill.listening), isNull);
      expect(store.skillCheckResult(CheckSkill.writing), isNull);
      expect(store.skillCheckResult(CheckSkill.speaking), isNull);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.skillCheckInProgress(CheckSkill.listening), isNull);
      expect(store.stageExamResults, [validExam]);

      final newListening = _skillResult(
        CheckSkill.listening,
        CheckLevel.a2,
        points: 90,
      );
      store.saveSkillCheckResult(newListening);
      expect(store.skillCheckResult(CheckSkill.listening), newListening);
    });

    test(
      'a stale nivel heals from four skills or a passed exam with no save',
      () {
        final fourSkills = jsonEncode({
          'nivel': {'cefr': 'A1'},
          'checks': {
            'skills': {
              for (final skill in CheckSkill.values)
                skill.name: _skillResult(
                  skill,
                  CheckLevel.a2,
                  points: 90,
                ).toJson(),
            },
          },
        });
        final loadedSkills = FakeProgressStore(
          clock: FakeClock(_t0),
          json: fourSkills,
        );
        expect(loadedSkills.saves, 0);
        expect(loadedSkills.cefrLevel, 'B1');
        expect(loadedSkills.levelResult?['cefr'], 'B1');
        expect(loadedSkills.a1Done, isTrue);

        final passedExam = jsonEncode({
          'checks': {
            'stageExams': [_stageExam(CheckLevel.b1, passed: true).toJson()],
          },
        });
        final loadedExam = FakeProgressStore(
          clock: FakeClock(_t0),
          json: passedExam,
        );
        expect(loadedExam.saves, 0);
        expect(loadedExam.cefrLevel, 'B2');
        expect(loadedExam.levelResult?['cefr'], 'B2');
        expect(loadedExam.a1Done, isTrue);

        final imported = FakeProgressStore(clock: FakeClock(_t0))
          ..import(passedExam);
        expect(imported.cefrLevel, 'B2');
        expect(imported.levelResult?['cefr'], 'B2');
        expect(imported.stageExamPassed(CheckLevel.b1), isTrue);

        // Three skills only: nothing derived.
        final threeSkills = FakeProgressStore(
          clock: FakeClock(_t0),
          json: jsonEncode({
            'checks': {
              'skills': {
                for (final skill in CheckSkill.values.take(3))
                  skill.name: _skillResult(skill, CheckLevel.c1).toJson(),
              },
            },
          }),
        );
        expect(threeSkills.cefrLevel, 'A1');
      },
    );

    test('reset drops checks and returns the level to A1', () {
      final store = FakeProgressStore(clock: FakeClock(_t0));
      _saveAllSkills(store, CheckLevel.b1);
      store
        ..saveSkillCheckInProgress(_inProgress(CheckSkill.reading))
        ..saveStageExamResult(_stageExam(CheckLevel.a1, passed: true));
      expect(store.cefrLevel, 'B2');

      store.reset();
      expect(store.skillCheckResults, isEmpty);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.stageExamResults, isEmpty);
      expect(store.stageExamPassed(CheckLevel.a1), isFalse);
      expect(store.checkPlacementStage, isNull);
      expect(store.cefrLevel, 'A1');
      expect(store.a1Done, isFalse);
      expect(store.levelResult, {'cefr': 'A1'});
      expect(store.raw.containsKey('checks'), isFalse);
    });
  });
}
