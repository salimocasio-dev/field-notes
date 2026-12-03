import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z

Language _arabicLanguage() => Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'agent_arabic_test',
  micWords: const {
    'ready': 'اضغط وتكلم',
    'listening': 'أسمعك',
    'thinking': 'لحظة',
    'theySpeak': 'اسمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'المكتبة',
    'words': 'الكلمات',
    'map': 'الخريطة',
    'speak': 'تكلم',
    'me': 'أنا',
  },
);

Future<int> _countEvents(Stream<void> stream, void Function() act) async {
  var count = 0;
  final sub = stream.listen((_) => count++);
  act();
  await pumpEventQueue();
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

StageExamResult _stageExam(
  CheckLevel stage, {
  required bool passed,
  int completedAtMs = _t0,
  String? testId,
}) {
  final score = passed ? 18 : 10;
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

class _SpyPalabrasStore extends PalabrasStore {
  _SpyPalabrasStore(super.kv, super.clock);

  int markA1DoneCalls = 0;

  @override
  void markA1Done() {
    markA1DoneCalls++;
    super.markA1Done();
  }
}

void main() {
  final arabic = _arabicLanguage();

  group('check-only language visibility', () {
    final checkpoint = SkillCheckInProgress(
      skill: CheckSkill.reading,
      testId: 'reading-check',
      taskIndex: 0,
      startedAtMs: _t0,
      updatedAtMs: _t0,
    );
    final result = _skillResult(
      CheckSkill.reading,
      CheckLevel.belowA1,
      points: 0,
    );
    final exam = _stageExam(CheckLevel.a1, passed: false);

    test(
      'a completed skill check or failed stage exam appears after restart',
      () {
        final kv = MemoryKeyValueStore();
        final clock = SettableClock(_t0);
        final stores = ProgressStores(kv, clock);
        final es = stores.forLanguage(Language.spanish);
        final ar = stores.forLanguage(arabic);
        es.saveSkillCheckResult(result);
        ar.saveStageExamResult(exam);
        expect(stores.languagesWithProgress, ['es', 'ar']);
        expect(es.words, isEmpty);
        expect(ar.words, isEmpty);

        stores.dispose();
        final restarted = ProgressStores(kv, clock);
        addTearDown(restarted.dispose);
        expect(restarted.hasProgress('es'), isTrue);
        expect(restarted.hasProgress('ar'), isTrue);
        expect(restarted.languagesWithProgress, ['es', 'ar']);
        final reloadedEs = restarted.forLanguage(Language.spanish);
        final reloadedAr = restarted.forLanguage(arabic);
        expect(reloadedEs.skillCheckResult(CheckSkill.reading), result);
        expect(reloadedAr.stageExamResults.single.passed, isFalse);
        expect(restarted.languagesWithProgress, ['es', 'ar']);
        reloadedAr.reset();
        expect(restarted.languagesWithProgress, ['es']);
        expect(restarted.streak, 0);
        expect(restarted.minutes, 0);
      },
    );

    test('a checkpoint is visible only while it exists', () {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock);
      final ar = stores.forLanguage(arabic);
      expect(stores.languagesWithProgress, isEmpty);
      ar.saveSkillCheckInProgress(checkpoint);
      expect(ar.hasProgress, isTrue);
      expect(stores.languagesWithProgress, ['ar']);

      stores.dispose();
      final restarted = ProgressStores(kv, clock);
      addTearDown(restarted.dispose);
      expect(restarted.languagesWithProgress, ['ar']);
      final reloaded = restarted.forLanguage(arabic);
      expect(reloaded.skillCheckInProgress(CheckSkill.reading), checkpoint);
      reloaded.clearSkillCheckInProgress(CheckSkill.reading);
      expect(reloaded.hasProgress, isFalse);
      expect(restarted.languagesWithProgress, isEmpty);
      expect(
        jsonDecode(kv.data[PalabrasStore.sharedStorageKey]!)['idiomas'],
        isEmpty,
      );
    });

    test('older checks are read from known languages, legacy Spanish and deduplicated recorded codes', () {
      final legacy = jsonEncode({
        'checks': {
          'skills': {'reading': result.toJson()},
        },
      });
      final kv =
          MemoryKeyValueStore(stored: legacy, key: PalabrasStore.storageKey)
            ..data['coqui.ar.palabras.v1'] = jsonEncode({
              'checks': {
                'inProgress': {'reading': checkpoint.toJson()},
              },
            })
            ..data['coqui.fr.palabras.v1'] = jsonEncode({
              'checks': {
                'stageExams': [exam.toJson()],
              },
            });
      final clock = SettableClock(_t0);
      final migrated = ProgressStores(kv, clock, languages: [arabic]);
      expect(migrated.languagesWithProgress, ['es', 'ar']);
      expect(kv.data['coqui.es.palabras.v1'], legacy);
      expect(kv.data[PalabrasStore.storageKey], legacy);
      migrated.dispose();

      kv.data[PalabrasStore.sharedStorageKey] =
          '{"idiomas":["ar","ar","es","es"]}';
      final restarted = ProgressStores(kv, clock, languages: [arabic]);
      addTearDown(restarted.dispose);
      expect(restarted.languagesWithProgress, ['ar', 'es']);
    });

    test('empty buckets and incomplete or malformed entries do not create summaries', () {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock);
      addTearDown(stores.dispose);
      final ar = stores.forLanguage(arabic);
      final incompleteExam = exam.toJson()..remove('completedAtMs');
      final missingPaperPoints = exam.toJson()
        ..['reading'] = {'skill': 'reading'};
      final checks = [
        {'skills': {}, 'inProgress': {}, 'stageExams': []},
        {
          'skills': {
            'reading': {'skill': 'reading', 'level': 'a1'},
            'listening': result.toJson(),
            'writing': {
              'skill': 'writing',
              'level': 'a1',
              'points': -1,
              'completedAtMs': _t0,
            },
            'speaking': {},
          },
          'inProgress': {
            'reading': {'skill': 'reading', 'testId': 'placeholder'},
            'listening': checkpoint.toJson(),
            'writing': {
              'skill': 'writing',
              'testId': '',
              'taskIndex': 0,
              'startedAtMs': 0,
              'updatedAtMs': 0,
            },
          },
          'stageExams': [null, {}, incompleteExam, missingPaperPoints],
          'unrelated': result.toJson(),
        },
      ];
      for (final value in checks) {
        ar.import(jsonEncode({'checks': value}));
        expect(ar.hasProgress, isFalse);
        expect(stores.hasProgress('ar'), isFalse);
        expect(stores.languagesWithProgress, isEmpty);
      }
      final restarted = ProgressStores(kv, clock, languages: [arabic]);
      addTearDown(restarted.dispose);
      expect(restarted.hasProgress('ar'), isFalse);
      expect(restarted.languagesWithProgress, isEmpty);
    });
  });

  group('contract implementation and existing save compatibility', () {
    test('PalabrasStore implements CheckProgressStore in legacy and multi-language modes and delegates via ProgressStore', () {
      final legacyKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final legacy = PalabrasStore(legacyKv, SettableClock(_t0));
      expect(legacy, isA<CheckProgressStore>());

      final ProgressStore asProgress = legacy;
      asProgress.saveSkillCheckInProgress(
        SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 'check-r-1',
          taskIndex: 1,
          itemIndex: 2,
          answers: const {'q1': 'a'},
          elapsedSeconds: 45,
          startedAtMs: _t0,
          updatedAtMs: _t0 + 45000,
        ),
      );
      expect(asProgress.skillCheckInProgress(CheckSkill.reading)?.taskIndex, 1);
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

      final stores = ProgressStores(
        MemoryKeyValueStore(),
        SettableClock(_t0),
        languages: [arabic],
      );
      expect(stores.forLanguage(Language.spanish), isA<CheckProgressStore>());
      expect(stores.forLanguage(arabic), isA<CheckProgressStore>());
      stores.dispose();
    });

    test('empty and existing saves without checks load with zero writes and safe defaults', () {
      final emptyKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final emptyStore = PalabrasStore(emptyKv, SettableClock(_t0));
      expect(emptyKv.writes, 0);
      expect(emptyStore.raw.containsKey('checks'), isFalse);
      expect(emptyStore.skillCheckResults, isEmpty);
      for (final skill in CheckSkill.values) {
        expect(emptyStore.skillCheckResult(skill), isNull);
        expect(emptyStore.skillCheckInProgress(skill), isNull);
      }
      expect(emptyStore.stageExamResults, isEmpty);
      for (final stage in CheckLevel.values) {
        expect(emptyStore.latestStageExamResult(stage), isNull);
        expect(emptyStore.stageExamPassed(stage), isFalse);
      }
      expect(emptyStore.checkPlacementStage, isNull);

      final legacyKv = MemoryKeyValueStore(
        stored: '{"palabras":{},"dias":{},"cuentos":{},"nivel":{"t":1000,"historias":2},"minutos":3,"v":1}',
        key: PalabrasStore.storageKey,
      );
      final legacyStore = PalabrasStore(legacyKv, SettableClock(_t0));
      expect(legacyKv.writes, 0);
      expect(legacyStore.raw.containsKey('checks'), isFalse);
      expect(legacyStore.skillCheckResults, isEmpty);
      expect(legacyStore.stageExamResults, isEmpty);
      expect(legacyStore.checkPlacementStage, isNull);
      expect(legacyStore.cefrLevel, 'A1');

      final jsReplayStore = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
        palabrasJsLevel: true,
      );
      expect(jsReplayStore.raw.containsKey('checks'), isFalse);
      expect(jsReplayStore.raw.containsKey('nivel'), isFalse);
      expect(
        jsonEncode(jsReplayStore.raw),
        '{"palabras":{},"dias":{},"cuentos":{},'
        '"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},"minutos":0,"v":1}',
      );
    });
  });

  group('per-skill level check results', () {
    test('partial skills persist across restart and export/import without computing placement', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      final r = _skillResult(
        CheckSkill.reading,
        CheckLevel.a2,
        points: 90,
        testId: 'siele-r1',
      );
      final l = _skillResult(
        CheckSkill.listening,
        CheckLevel.b1,
        points: 140,
        completedAtMs: _t0 + 1000,
      );
      final w = _skillResult(
        CheckSkill.writing,
        CheckLevel.a1,
        points: 50,
        completedAtMs: _t0 + 2000,
      );

      store.saveSkillCheckResult(r);
      store.saveSkillCheckResult(l);
      store.saveSkillCheckResult(w);

      expect(store.checkPlacementStage, isNull);
      expect(store.cefrLevel, 'A1');
      expect(store.levelResult?['cefr'], 'A1');
      expect(store.a1Done, isFalse);

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.skillCheckResults, {
        CheckSkill.reading: r,
        CheckSkill.listening: l,
        CheckSkill.writing: w,
      });
      expect(restarted.skillCheckResult(CheckSkill.speaking), isNull);
      expect(restarted.checkPlacementStage, isNull);
      expect(restarted.cefrLevel, 'A1');

      final imported = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        clock,
      );
      imported.import(store.export());
      expect(imported.skillCheckResults, {
        CheckSkill.reading: r,
        CheckSkill.listening: l,
        CheckSkill.writing: w,
      });
      expect(imported.checkPlacementStage, isNull);
    });

    test('completing all 4 skills computes placement across all levels and updates cefrLevel, levelResult, and a1Done', () {
      final cases =
          <
            (
              CheckLevel lowest,
              CheckLevel expectedPlacement,
              String expectedCefr,
              bool expectedA1Done,
            )
          >[
            (CheckLevel.belowA1, CheckLevel.a1, 'A1', false),
            (CheckLevel.a1, CheckLevel.a2, 'A2', true),
            (CheckLevel.a2, CheckLevel.b1, 'B1', true),
            (CheckLevel.b1, CheckLevel.b2, 'B2', true),
            (CheckLevel.b2, CheckLevel.c1, 'C1', true),
            (CheckLevel.c1, CheckLevel.c2, 'C2', true),
          ];

      for (final (lowest, expectedPlacement, expectedCefr, expectedA1Done)
          in cases) {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final clock = SettableClock(_t0);
        final store = PalabrasStore(kv, clock);

        store.saveSkillCheckResult(
          _skillResult(CheckSkill.reading, CheckLevel.c1, points: 230),
        );
        store.saveSkillCheckResult(
          _skillResult(CheckSkill.listening, CheckLevel.c1, points: 220),
        );
        store.saveSkillCheckResult(
          _skillResult(CheckSkill.writing, CheckLevel.c1, points: 225),
        );
        store.saveSkillCheckResult(
          _skillResult(CheckSkill.speaking, lowest, points: 20),
        );

        expect(store.checkPlacementStage, expectedPlacement);
        expect(store.cefrLevel, expectedCefr);
        expect(store.levelResult?['cefr'], expectedCefr);
        expect(store.a1Done, expectedA1Done);

        final restarted = PalabrasStore(kv, clock);
        expect(restarted.checkPlacementStage, expectedPlacement);
        expect(restarted.cefrLevel, expectedCefr);
        expect(restarted.levelResult?['cefr'], expectedCefr);
        expect(restarted.a1Done, expectedA1Done);
      }
    });

    test('retakes keep better level/points, upgrade when higher, and avoid redundant saves', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      final rA2 = _skillResult(CheckSkill.reading, CheckLevel.a2, points: 80);
      final lA2 = _skillResult(CheckSkill.listening, CheckLevel.a2, points: 80);
      final wA2 = _skillResult(CheckSkill.writing, CheckLevel.a2, points: 80);
      final sA1 = _skillResult(CheckSkill.speaking, CheckLevel.a1, points: 50);
      store.saveSkillCheckResult(rA2);
      store.saveSkillCheckResult(lA2);
      store.saveSkillCheckResult(wA2);
      store.saveSkillCheckResult(sA1);
      expect(kv.writes, 4);
      expect(store.cefrLevel, 'A2');

      // Retake speaking at lower level (belowA1): keeps a1 and emits 0 writes/events.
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
      expect(kv.writes, 4);
      expect(store.skillCheckResult(CheckSkill.speaking), sA1);
      expect(store.cefrLevel, 'A2');
      expect(store.levelResult?['cefr'], 'A2');

      // Retake speaking at same level (a1) with lower points: keeps higher points, 0 writes.
      final lowerPoints = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a1,
        points: 45,
        completedAtMs: _t0 + 2000,
      );
      expect(
        await _countEvents(
          store.changes,
          () => store.saveSkillCheckResult(lowerPoints),
        ),
        0,
      );
      expect(kv.writes, 4);
      expect(store.skillCheckResult(CheckSkill.speaking), sA1);

      // Retake speaking at same level (a1) with equal points: updates to new result.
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
      expect(kv.writes, 5);
      expect(store.skillCheckResult(CheckSkill.speaking), equalPoints);

      // Retake speaking at same level (a1) with higher points: updates to new result.
      final higherPoints = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a1,
        points: 70,
        completedAtMs: _t0 + 4000,
      );
      store.saveSkillCheckResult(higherPoints);
      expect(store.skillCheckResult(CheckSkill.speaking), higherPoints);
      expect(store.cefrLevel, 'A2');

      // Retake speaking with higher level (a2): upgrades skill and lifts 4-skill placement to B1.
      final higherLevel = _skillResult(
        CheckSkill.speaking,
        CheckLevel.a2,
        points: 95,
        completedAtMs: _t0 + 5000,
      );
      expect(
        await _countEvents(
          store.changes,
          () => store.saveSkillCheckResult(higherLevel),
        ),
        1,
      );
      expect(store.skillCheckResult(CheckSkill.speaking), higherLevel);
      expect(store.checkPlacementStage, CheckLevel.b1);
      expect(store.cefrLevel, 'B1');
      expect(store.levelResult?['cefr'], 'B1');
    });

    test(
      'never lowers existing higher cefrLevel and presume preserves checks',
      () {
        final kvA1Done = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final s1 = PalabrasStore(kvA1Done, SettableClock(_t0))..markA1Done();
        expect(s1.cefrLevel, 'A2');
        for (final skill in CheckSkill.values) {
          s1.saveSkillCheckResult(
            _skillResult(skill, CheckLevel.belowA1, points: 10),
          );
        }
        expect(s1.checkPlacementStage, CheckLevel.a1);
        expect(s1.cefrLevel, 'A2');
        expect(s1.levelResult?['cefr'], 'A2');

        final kvPresumed = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final s2 = PalabrasStore(kvPresumed, SettableClock(_t0))
          ..presume(['hola'], ['s1'], const [], cefr: 'B1');
        for (final skill in CheckSkill.values) {
          s2.saveSkillCheckResult(
            _skillResult(skill, CheckLevel.a1, points: 45),
          );
        }
        expect(s2.checkPlacementStage, CheckLevel.a2);
        expect(s2.cefrLevel, 'B1');
        expect(s2.levelResult?['cefr'], 'B1');

        // Calling presume after check results preserves checks and does not lower cefrLevel.
        final kvCheckFirst = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final s3 = PalabrasStore(kvCheckFirst, SettableClock(_t0));
        for (final skill in CheckSkill.values) {
          s3.saveSkillCheckResult(
            _skillResult(skill, CheckLevel.a2, points: 90),
          );
        }
        expect(s3.cefrLevel, 'B1');
        s3.presume(['casa'], ['s1'], const [], cefr: 'A1');
        expect(s3.cefrLevel, 'B1');
        expect(s3.levelResult?['cefr'], 'B1');
        expect(s3.skillCheckResults.length, 4);
        expect(s3.checkPlacementStage, CheckLevel.b1);
      },
    );

    test('skillCheckResults returns an unmodifiable map', () {
      final store = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );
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

  group('resumable mid-skill state (SkillCheckInProgress)', () {
    test('persists nested answers across restart and export/import without touching results or cefrLevel', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      final readingProgress = SkillCheckInProgress(
        skill: CheckSkill.reading,
        testId: 'siele-reading-1',
        taskIndex: 2,
        itemIndex: 4,
        answers: const {
          't1': ['a', 'b', 'c'],
          't2': {'gap1': 'mesa', 'gap2': 3},
        },
        elapsedSeconds: 312,
        startedAtMs: _t0,
        updatedAtMs: _t0 + 312000,
      );
      final listeningProgress = SkillCheckInProgress(
        skill: CheckSkill.listening,
        testId: 'siele-listening-1',
        taskIndex: 1,
        itemIndex: 0,
        answers: const {'q1': 'opt2'},
        elapsedSeconds: 85,
        startedAtMs: _t0 + 500000,
        updatedAtMs: _t0 + 585000,
      );

      store.saveSkillCheckInProgress(readingProgress);
      store.saveSkillCheckInProgress(listeningProgress);

      expect(store.skillCheckResults, isEmpty);
      expect(store.cefrLevel, 'A1');
      expect(store.skillCheckInProgress(CheckSkill.reading), readingProgress);
      expect(
        store.skillCheckInProgress(CheckSkill.listening),
        listeningProgress,
      );
      expect(store.skillCheckInProgress(CheckSkill.writing), isNull);

      final restarted = PalabrasStore(kv, clock);
      expect(
        restarted.skillCheckInProgress(CheckSkill.reading),
        readingProgress,
      );
      expect(
        restarted.skillCheckInProgress(CheckSkill.listening),
        listeningProgress,
      );

      final imported = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        clock,
      );
      imported.import(store.export());
      expect(
        imported.skillCheckInProgress(CheckSkill.reading),
        readingProgress,
      );
      expect(
        imported.skillCheckInProgress(CheckSkill.listening),
        listeningProgress,
      );
    });

    test('clearSkillCheckInProgress removes only that skill, cleans empty maps, and is idempotent', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      // Idempotent no-op when absent.
      expect(
        await _countEvents(
          store.changes,
          () => store.clearSkillCheckInProgress(CheckSkill.reading),
        ),
        0,
      );
      expect(kv.writes, 0);

      final rProg = SkillCheckInProgress(
        skill: CheckSkill.reading,
        testId: 'r1',
        taskIndex: 0,
        startedAtMs: _t0,
        updatedAtMs: _t0,
      );
      final wProg = SkillCheckInProgress(
        skill: CheckSkill.writing,
        testId: 'w1',
        taskIndex: 1,
        startedAtMs: _t0,
        updatedAtMs: _t0,
      );
      store.saveSkillCheckInProgress(rProg);
      store.saveSkillCheckInProgress(wProg);
      expect(kv.writes, 2);

      // Clearing reading keeps writing intact.
      expect(
        await _countEvents(
          store.changes,
          () => store.clearSkillCheckInProgress(CheckSkill.reading),
        ),
        1,
      );
      expect(kv.writes, 3);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.skillCheckInProgress(CheckSkill.writing), wProg);

      // Clearing already-cleared reading is a no-op.
      expect(
        await _countEvents(
          store.changes,
          () => store.clearSkillCheckInProgress(CheckSkill.reading),
        ),
        0,
      );
      expect(kv.writes, 3);

      // Clearing writing cleans up empty inProgress and checks keys.
      store.clearSkillCheckInProgress(CheckSkill.writing);
      expect(kv.writes, 4);
      expect(store.raw.containsKey('checks'), isFalse);

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(restarted.skillCheckInProgress(CheckSkill.writing), isNull);
      expect(restarted.raw.containsKey('checks'), isFalse);
    });

    test('saveSkillCheckResult clears inProgress for that skill even on lower-scoring retake while keeping other skills', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      final bestReading = _skillResult(
        CheckSkill.reading,
        CheckLevel.b1,
        points: 150,
      );
      store.saveSkillCheckResult(bestReading);

      final rProg = SkillCheckInProgress(
        skill: CheckSkill.reading,
        testId: 'r-retake',
        taskIndex: 3,
        startedAtMs: _t0 + 1000,
        updatedAtMs: _t0 + 2000,
      );
      final sProg = SkillCheckInProgress(
        skill: CheckSkill.speaking,
        testId: 's-1',
        taskIndex: 1,
        startedAtMs: _t0 + 1000,
        updatedAtMs: _t0 + 2000,
      );
      store.saveSkillCheckInProgress(rProg);
      store.saveSkillCheckInProgress(sProg);
      final writesBefore = kv.writes;

      // Retake scores lower: prior result is kept, inProgress for reading is cleared, speaking stays.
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
      expect(kv.writes, writesBefore + 1);
      expect(store.skillCheckResult(CheckSkill.reading), bestReading);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.skillCheckInProgress(CheckSkill.speaking), sProg);
    });
  });

  group('stage exam results (StageExamResult)', () {
    test('failing A1 exam persists across restart without setting a1Done or raising cefrLevel', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      final failedA1 = _stageExam(CheckLevel.a1, passed: false, testId: 'a1-1');
      store.saveStageExamResult(failedA1);

      expect(store.stageExamPassed(CheckLevel.a1), isFalse);
      expect(store.latestStageExamResult(CheckLevel.a1), failedA1);
      expect(store.stageExamResults, [failedA1]);
      expect(store.a1Done, isFalse);
      expect(store.cefrLevel, 'A1');
      expect(store.levelResult?['cefr'], 'A1');

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.stageExamPassed(CheckLevel.a1), isFalse);
      expect(restarted.latestStageExamResult(CheckLevel.a1), failedA1);
      expect(restarted.a1Done, isFalse);
      expect(restarted.cefrLevel, 'A1');
    });

    test('passing A1 exam literally calls markA1Done, upgrades to A2 once, and survives restart', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final spy = _SpyPalabrasStore(kv, clock);

      final passedA1 = _stageExam(
        CheckLevel.a1,
        passed: true,
        completedAtMs: _t0,
        testId: 'a1-pass',
      );
      final events = await _countEvents(
        spy.changes,
        () => spy.saveStageExamResult(passedA1),
      );

      expect(spy.markA1DoneCalls, 1);
      expect(events, 1);
      expect(kv.writes, 1);
      expect(spy.stageExamPassed(CheckLevel.a1), isTrue);
      expect(spy.latestStageExamResult(CheckLevel.a1), passedA1);
      expect(spy.a1Done, isTrue);
      expect(spy.cefrLevel, 'A2');
      expect(spy.levelResult, {'cefr': 'A2', 'a1Done': _t0});

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.stageExamPassed(CheckLevel.a1), isTrue);
      expect(restarted.latestStageExamResult(CheckLevel.a1), passedA1);
      expect(restarted.a1Done, isTrue);
      expect(restarted.cefrLevel, 'A2');
      expect(restarted.levelResult, {'cefr': 'A2', 'a1Done': _t0});
    });

    test('passing A1 exam when already a1Done still saves the new exam result once', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final spy = _SpyPalabrasStore(kv, clock)..markA1Done();
      expect(kv.writes, 1);
      expect(spy.markA1DoneCalls, 1);

      clock.now = _t0 + 5000;
      final passedA1 = _stageExam(
        CheckLevel.a1,
        passed: true,
        completedAtMs: _t0 + 5000,
        testId: 'a1-repeat',
      );
      final events = await _countEvents(
        spy.changes,
        () => spy.saveStageExamResult(passedA1),
      );

      expect(spy.markA1DoneCalls, 2);
      expect(events, 1);
      expect(kv.writes, 2);
      expect(spy.stageExamResults, [passedA1]);
      expect(spy.levelResult?['a1Done'], _t0);
    });

    test('subsequent failed A1 attempt keeps stageExamPassed true while updating latestStageExamResult', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      final passedA1 = _stageExam(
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
      store.saveStageExamResult(passedA1);
      store.saveStageExamResult(failedLater);

      expect(store.stageExamPassed(CheckLevel.a1), isTrue);
      expect(store.a1Done, isTrue);
      expect(store.cefrLevel, 'A2');
      expect(store.latestStageExamResult(CheckLevel.a1), failedLater);
      expect(store.stageExamResults, [passedA1, failedLater]);
    });

    test('passing higher stage exams upgrades cefrLevel without lowering higher stored levels', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final store = PalabrasStore(kv, SettableClock(_t0));

      final passA2 = _stageExam(
        CheckLevel.a2,
        passed: true,
        completedAtMs: _t0,
      );
      store.saveStageExamResult(passA2);
      expect(store.cefrLevel, 'B1');
      expect(store.levelResult?['cefr'], 'B1');
      expect(store.stageExamPassed(CheckLevel.a2), isTrue);
      expect(store.stageExamPassed(CheckLevel.a1), isFalse);

      // Already at B2 -> passing A2 keeps B2.
      final kvHigher = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final higher = PalabrasStore(kvHigher, SettableClock(_t0))
        ..presume(['hola'], ['s1'], const [], cefr: 'B2');
      higher.saveStageExamResult(passA2);
      expect(higher.cefrLevel, 'B2');
      expect(higher.levelResult?['cefr'], 'B2');

      // B1 -> B2, B2 -> C1, C1 -> C2, C2 -> C2.
      store.saveStageExamResult(_stageExam(CheckLevel.b1, passed: true));
      expect(store.cefrLevel, 'B2');
      store.saveStageExamResult(_stageExam(CheckLevel.b2, passed: true));
      expect(store.cefrLevel, 'C1');
      store.saveStageExamResult(_stageExam(CheckLevel.c1, passed: true));
      expect(store.cefrLevel, 'C2');
      store.saveStageExamResult(_stageExam(CheckLevel.c2, passed: true));
      expect(store.cefrLevel, 'C2');
    });

    test('stageExamResults is unmodifiable and latestStageExamResult orders by completedAtMs with later tie-break', () {
      final store = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );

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

      store.saveStageExamResult(a1Old);
      store.saveStageExamResult(a1Newest);
      store.saveStageExamResult(a1Mid);
      store.saveStageExamResult(a2Tie1);
      store.saveStageExamResult(a2Tie2);

      final list = store.stageExamResults;
      expect(list, [a1Old, a1Newest, a1Mid, a2Tie1, a2Tie2]);
      expect(() => list.add(a1Old), throwsUnsupportedError);

      expect(store.latestStageExamResult(CheckLevel.a1), a1Newest);
      expect(store.latestStageExamResult(CheckLevel.a2), a2Tie2);
      expect(store.latestStageExamResult(CheckLevel.b1), isNull);
    });
  });

  group('resilience, load healing, reset, and multi-language isolation', () {
    test('malformed stored checks JSON does not throw and recovers cleanly on write', () {
      for (final rawChecks in ['null', '123', '"bad"', '[]']) {
        final kv = MemoryKeyValueStore(
          stored: '{"checks":$rawChecks}',
          key: PalabrasStore.storageKey,
        );
        final store = PalabrasStore(kv, SettableClock(_t0));
        expect(kv.writes, 0);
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
      final corruptedEntriesJson = jsonEncode({
        'checks': {
          'skills': {
            'reading': validReading.toJson(),
            // Skill-key mismatch: stored under 'listening' but skill says 'writing'.
            'listening': _skillResult(
              CheckSkill.writing,
              CheckLevel.b1,
            ).toJson(),
            'writing': 'not-a-map',
            'speaking': {'skill': 'speaking', 'points': 9999, 'level': 'c1'},
          },
          'inProgress': {
            // Skill-key mismatch + invalid entry.
            'reading': SkillCheckInProgress(
              skill: CheckSkill.writing,
              testId: 'mismatch',
              taskIndex: 0,
              startedAtMs: _t0,
              updatedAtMs: _t0,
            ).toJson(),
            'listening': {'skill': 'listening', 'taskIndex': -1},
          },
          'stageExams': [
            'bad-item',
            {'stage': 'belowA1'},
            validExam.toJson(),
          ],
        },
      });

      final kvCorrupt = MemoryKeyValueStore(
        stored: corruptedEntriesJson,
        key: PalabrasStore.storageKey,
      );
      final corruptStore = PalabrasStore(kvCorrupt, SettableClock(_t0));
      expect(kvCorrupt.writes, 0);
      expect(corruptStore.skillCheckResults, {
        CheckSkill.reading: validReading,
      });
      expect(corruptStore.skillCheckResult(CheckSkill.listening), isNull);
      expect(corruptStore.skillCheckResult(CheckSkill.writing), isNull);
      expect(corruptStore.skillCheckResult(CheckSkill.speaking), isNull);
      expect(corruptStore.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(corruptStore.skillCheckInProgress(CheckSkill.listening), isNull);
      expect(corruptStore.stageExamResults, [validExam]);

      final newListening = _skillResult(
        CheckSkill.listening,
        CheckLevel.a2,
        points: 90,
      );
      corruptStore.saveSkillCheckResult(newListening);
      expect(corruptStore.skillCheckResult(CheckSkill.listening), newListening);
    });

    test('loading or importing a save with 4 skill checks or passed stage exams heals cefrLevel and levelResult with zero writes on load', () {
      final fourSkillsPayload = jsonEncode({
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
      final kvSkills = MemoryKeyValueStore(
        stored: fourSkillsPayload,
        key: PalabrasStore.storageKey,
      );
      final loadedSkills = PalabrasStore(kvSkills, SettableClock(_t0));
      expect(kvSkills.writes, 0);
      expect(loadedSkills.cefrLevel, 'B1');
      expect(loadedSkills.levelResult?['cefr'], 'B1');
      expect(loadedSkills.a1Done, isTrue);

      final passedExamPayload = jsonEncode({
        'checks': {
          'stageExams': [_stageExam(CheckLevel.b1, passed: true).toJson()],
        },
      });
      final kvExam = MemoryKeyValueStore(
        stored: passedExamPayload,
        key: PalabrasStore.storageKey,
      );
      final loadedExam = PalabrasStore(kvExam, SettableClock(_t0));
      expect(kvExam.writes, 0);
      expect(loadedExam.cefrLevel, 'B2');
      expect(loadedExam.levelResult?['cefr'], 'B2');
      expect(loadedExam.a1Done, isTrue);

      final imported = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );
      imported.import(passedExamPayload);
      expect(imported.cefrLevel, 'B2');
      expect(imported.levelResult?['cefr'], 'B2');
      expect(imported.stageExamPassed(CheckLevel.b1), isTrue);
    });

    test('reset clears all skill results, inProgress states, stage exams, and resets cefrLevel to A1', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final store = PalabrasStore(kv, clock);

      for (final skill in CheckSkill.values) {
        store.saveSkillCheckResult(
          _skillResult(skill, CheckLevel.b1, points: 150),
        );
      }
      store.saveSkillCheckInProgress(
        SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 'r-wip',
          taskIndex: 1,
          startedAtMs: _t0,
          updatedAtMs: _t0,
        ),
      );
      store.saveStageExamResult(_stageExam(CheckLevel.a1, passed: true));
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

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.skillCheckResults, isEmpty);
      expect(restarted.stageExamResults, isEmpty);
      expect(restarted.cefrLevel, 'A1');
    });

    test('check state stays per-language and the first saved check notifies shared visibility', () async {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock, languages: [arabic]);
      final es = stores.forLanguage(Language.spanish);
      final ar = stores.forLanguage(arabic);

      var esEvents = 0;
      var arEvents = 0;
      var storesEvents = 0;
      final subEs = es.changes.listen((_) => esEvents++);
      final subAr = ar.changes.listen((_) => arEvents++);
      final subStores = stores.changes.listen((_) => storesEvents++);

      final esSkill = _skillResult(
        CheckSkill.reading,
        CheckLevel.b1,
        points: 150,
      );
      final esProgress = SkillCheckInProgress(
        skill: CheckSkill.writing,
        testId: 'es-w',
        taskIndex: 1,
        startedAtMs: _t0,
        updatedAtMs: _t0,
      );
      final esExam = _stageExam(CheckLevel.a1, passed: true);

      es.saveSkillCheckResult(esSkill);
      es.saveSkillCheckInProgress(esProgress);
      es.saveStageExamResult(esExam);
      await pumpEventQueue();

      expect(esEvents, 3);
      expect(storesEvents, 3);
      expect(arEvents, 1); // Only the shared saved-language list changed.

      expect(es.skillCheckResults, {CheckSkill.reading: esSkill});
      expect(es.skillCheckInProgress(CheckSkill.writing), esProgress);
      expect(es.stageExamResults, [esExam]);
      expect(es.stageExamPassed(CheckLevel.a1), isTrue);
      expect(es.cefrLevel, 'A2');

      expect(ar.skillCheckResults, isEmpty);
      expect(ar.skillCheckInProgress(CheckSkill.writing), isNull);
      expect(ar.stageExamResults, isEmpty);
      expect(ar.stageExamPassed(CheckLevel.a1), isFalse);
      expect(ar.cefrLevel, 'A1');
      expect(ar.a1Done, isFalse);

      final restarted = ProgressStores(kv, clock, languages: [arabic]);
      expect(restarted.forLanguage(Language.spanish).skillCheckResults, {
        CheckSkill.reading: esSkill,
      });
      expect(
        restarted
            .forLanguage(Language.spanish)
            .skillCheckInProgress(CheckSkill.writing),
        esProgress,
      );
      expect(
        restarted.forLanguage(Language.spanish).stageExamPassed(CheckLevel.a1),
        isTrue,
      );
      expect(restarted.forLanguage(arabic).skillCheckResults, isEmpty);
      expect(restarted.forLanguage(arabic).stageExamResults, isEmpty);

      await subEs.cancel();
      await subAr.cancel();
      await subStores.cancel();
      stores.dispose();
      restarted.dispose();
    });
  });
}
