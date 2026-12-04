import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_scoring.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_level_check.dart';
import 'legacy_progress_store.dart';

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
        progress: LegacyProgressStore(),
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
        progress: LegacyProgressStore(),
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
        progress: LegacyProgressStore(),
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
          progress: LegacyProgressStore(),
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

    test('computes placementStage once all 4 skills are saved', () {
      final progress = _RecordingCheckProgressStore();
      final store = CheckStateStore(
        progress: progress,
        fallbackStorage: FakeKeyValueStore(),
      );

      store.saveResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.reading,
          points: 185,
          completedAtMs: 100,
        ),
      );
      store.saveResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.listening,
          points: 170,
          completedAtMs: 200,
        ),
      );
      store.saveResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.writing,
          points: 80,
          completedAtMs: 300,
        ),
      );
      expect(store.placementStage, isNull);

      store.saveResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.speaking,
          points: 130,
          completedAtMs: 400,
        ),
      );
      // Lowest is Writing (A2 at 80 pts) -> placement stage is B1.
      expect(store.placementStage, CheckLevel.b1);
    });
  });

  group('Writing & Speaking scoring and helpers', () {
    Language makeLanguage({
      required String code,
      required String script,
      LanguageDirection direction = LanguageDirection.ltr,
    }) {
      return Language(
        code: code,
        englishName: code,
        nativeName: code,
        recognitionLocale: '$code-XX',
        direction: direction,
        script: script,
        partnerName: 'Partner',
        callAgentId: 'agent',
        micWords: const {
          'ready': 'r',
          'listening': 'l',
          'thinking': 't',
          'theySpeak': 's',
          'right': 'y',
          'notYet': 'n',
        },
        tabNames: const {
          'library': 'L',
          'words': 'W',
          'map': 'M',
          'speak': 'S',
          'me': 'Me',
        },
      );
    }

    final en = makeLanguage(code: 'en', script: 'Latn');

    SkillCheckResult scoreW(
      CheckPaper paper,
      Map<String, Object?> answers, [
      Map<String, String> choices = const {},
    ]) => scoreWritingPaper(
      paper,
      answers: answers,
      selectedPassageByTaskId: choices,
      language: en,
      completedAtMs: 1000,
    );

    SkillCheckResult scoreS(
      CheckPaper paper,
      Map<String, Object?> answers, {
      Map<String, double> conf = const {},
      Map<String, String> choices = const {},
      int upTo = 0,
    }) => scoreSpeakingPaper(
      paper,
      answers: answers,
      confidences: conf,
      selectedPassageByTaskId: choices,
      completedUpToTaskIndex: upTo,
      language: en,
      completedAtMs: 2000,
    );

    test('countCheckWords handles empty, punctuation, accented, multiline, and Arabic', () {
      expect(countCheckWords(''), 0);
      expect(countCheckWords('   \n\t  '), 0);
      expect(countCheckWords('!!! ??? ... —'), 0);
      expect(countCheckWords('Café, résumé & naïve!'), 3);
      expect(countCheckWords('First line\nSecond line here.\nThird.'), 6);
      expect(countCheckWords('مرحبا بكم في البيت'), 4);
    });

    test('accentKeysForLanguage returns es, fr, and empty for others', () {
      expect(
        accentKeysForLanguage(Language.spanish),
        equals(['á', 'é', 'í', 'ó', 'ú', 'ü', 'ñ', '¿', '¡']),
      );
      expect(
        accentKeysForLanguage(makeLanguage(code: 'fr', script: 'Latn')),
        equals([
          'é',
          'è',
          'ê',
          'ë',
          'à',
          'â',
          'ç',
          'ù',
          'û',
          'ô',
          'î',
          'ï',
          'œ',
        ]),
      );
      expect(
        accentKeysForLanguage(
          makeLanguage(
            code: 'ar',
            script: 'Arab',
            direction: LanguageDirection.rtl,
          ),
        ),
        isEmpty,
      );
    });

    test(
      'writingRangeBarFraction maps 0, below, inside [50..75%], and above',
      () {
        expect(writingRangeBarFraction(0, 100, 150), 0.0);
        expect(writingRangeBarFraction(50, 100, 150), closeTo(0.25, 0.001));
        expect(writingRangeBarFraction(100, 100, 150), closeTo(0.50, 0.001));
        expect(writingRangeBarFraction(125, 100, 150), closeTo(0.625, 0.001));
        expect(writingRangeBarFraction(150, 100, 150), closeTo(0.75, 0.001));
        expect(
          writingRangeBarFraction(200, 100, 150),
          inInclusiveRange(0.75, 1.0),
        );
        expect(writingRangeBarFraction(500, 100, 150), 1.0);
      },
    );

    test('scoreWritingTask & scoreWritingPaper differentiate empty, spam, copy-paste, A1, B1, and C1', () {
      final paper = buildTestLevelCheck().paperFor(CheckSkill.writing)!;
      final task1 = paper.tasks[0];
      final task2 = paper.tasks[1];

      // Empty -> 0 pts (<A1).
      final emptyRes = scoreW(paper, const {});
      expect(emptyRes.points, 0);
      expect(emptyRes.level, CheckLevel.belowA1);

      // Single-word repeated spam -> <A1.
      final spamText = List.filled(120, 'hello').join(' ');
      expect(
        scoreWritingTask(task1, spamText, language: en),
        lessThanOrEqualTo(0.05),
      );
      expect(scoreW(paper, {'w1-i1': spamText}).level, CheckLevel.belowA1);

      // Copy-pasted prompt -> capped at <= 0.05 (<A1).
      expect(
        scoreWritingTask(task1, task1.passages.first.text!, language: en),
        lessThanOrEqualTo(0.05),
      );

      // Short A1 response on Task 1.
      const shortA1 =
          'Hello Daniel. My name is Clara and I live upstairs. '
          'Near the building there is a quiet cafe with fresh bread and warm soup. '
          'On Saturday morning I walk in the park and visit my family for lunch.';
      expect(
        scoreWritingTask(task1, shortA1, language: en),
        inInclusiveRange(0.25, 0.70),
      );

      // Solid 125-word response on Task 1 alone -> around B1.
      const solidTask1 =
          'Hello Daniel, welcome to our apartment building! My name is Clara '
          'and I live on the fourth floor with my two cats. I moved into this '
          'neighborhood three years ago, so I am happy to share a few local '
          'favorites with you. For an affordable dinner, try the corner cafe '
          'across from the central pharmacy. Their roasted vegetable soup, '
          'fresh bread, and grilled chicken plates taste homemade and cost very '
          'little compared with downtown restaurants. On weekends the avenue '
          'feels lively and welcoming. Saturday mornings start with an outdoor '
          'produce market near the fountain where local farmers sell fruit, '
          'flowers, and roasted coffee. Afterward I usually cycle along the '
          'river trail or meet friends at the community library courtyard. '
          'Feel free to knock anytime if you need help.';
      expect(
        scoreWritingTask(task1, solidTask1, language: en),
        greaterThan(0.75),
      );
      expect(
        scoreW(paper, {'w1-i1': solidTask1}).level.index,
        greaterThanOrEqualTo(CheckLevel.b1.index),
      );

      // Full strong Task 1 + Task 2 -> B2 or C1.
      const solidTask2 =
          'Every year, small mountain communities watch younger generations '
          'depart toward distant coastal cities in search of university '
          'programs and dependable salaries. While urban centers promise wider '
          'career ladders, this steady migration leaves rural towns struggling '
          'to maintain clinics, neighborhood schools, and seasonal traditions. '
          'Reversing that decline requires practical investment rather than '
          'nostalgia alone. First, regional governments and local employers '
          'should expand reliable fiber internet and cooperative workspaces so '
          'engineers, teachers, and designers can work remotely without '
          'abandoning their hometowns. Second, repairing mountain highways and '
          'funding regular commuter buses would allow residents to reach '
          'larger hospitals and regional colleges within a reasonable hour. '
          'Equally important are targeted grants for small family farms, '
          'artisan bakeries, and eco-tourism lodges, which create stable '
          'year-round livelihoods for young adults who prefer working outdoors. '
          'Critics sometimes argue that rural development costs too much per '
          'resident compared with dense metropolitan infrastructure. However, '
          'allowing interior towns to empty creates far heavier expenses later, '
          'from overcrowded city housing to neglected forests at higher risk '
          'of seasonal fires. Furthermore, vibrant small towns preserve '
          'agricultural knowledge, clean water basins, and cultural festivals '
          'that enrich the entire country. When young families can earn a '
          'fair living, educate their children safely, and travel reliably, '
          'many choose the calmer pace and strong community bonds of mountain '
          'life. Supporting rural opportunity therefore benefits both interior '
          'villages and crowded coastal cities alike through balanced growth '
          'and shared national resilience across generations.';
      expect(
        scoreWritingTask(
          task2,
          solidTask2,
          language: en,
          selectedPassage: task2.passages.first,
        ),
        greaterThan(0.75),
      );
      expect(
        scoreW(
          paper,
          {'w1-i1': solidTask1, 'w2-i1': solidTask2},
          {'w2': 'w2-p1'},
        ).level.index,
        greaterThanOrEqualTo(CheckLevel.b2.index),
      );
    });

    test('scoreSpeakingItem, scoreSpeakingTask, and scoreSpeakingPaper enforce anti-spam, levels, and early stop', () {
      final paper = buildTestLevelCheck().paperFor(CheckSkill.speaking)!;
      final task1 = paper.tasks[0];

      // Silence -> 0 score and shouldStopEarly == true.
      final silenceTask = scoreSpeakingTask(
        task1,
        answers: const {},
        confidences: const {},
        language: en,
      );
      expect(silenceTask.score, 0.0);
      expect(silenceTask.shouldStopEarly, isTrue);

      final silencePaper = scoreS(paper, const {});
      expect(silencePaper.points, 0);
      expect(silencePaper.level, CheckLevel.belowA1);

      // Single-word spam -> capped <= 0.10 and stops early.
      final spamItem = scoreSpeakingItem(
        task1,
        task1.scoredItems.first,
        'yes yes yes yes yes yes yes yes',
        language: en,
      );
      expect(spamItem, lessThanOrEqualTo(0.10));

      // Progressive rich answers across all 5 tasks climb to B2/C1.
      final richAnswers = <String, Object?>{
        's1-i1':
            'My name is Elena and I live in a coastal town with my family.',
        's1-i2': 'On weekends I visit my grandparents, cook lunch together, and walk by the sea.',
        's1-i3': 'My apartment has two sunny bedrooms, a small kitchen, and a quiet balcony.',
        's1-i4': 'Last Sunday I met old school friends at the bakery and read a novel.',
        's2-i1':
            'In this lively cafe scene two friends sit beside a sunny window sharing coffee, '
            'smiling comfortably, and talking about their plans for the afternoon together.',
        's3-i1':
            'Hi Marco, thank you so much for inviting me to your birthday celebration on Saturday. '
            'Unfortunately my evening hospital shift runs late, so could we meet Sunday morning for breakfast instead?',
        's3-i2':
            'Good afternoon, I bought these leather running shoes yesterday and kept the original receipt. '
            'When I tried them at home they felt too narrow, so could I exchange them for a larger size?',
        's4-i1':
            'Families are moving away from crowded downtown neighborhoods because remote work lets '
            'parents keep steady office salaries while enjoying cleaner air, affordable houses, and calmer daily schedules.',
        's4-i2':
            'Moving to an interior village brings clear financial relief and stronger neighborly trust, '
            'although families must plan carefully around fewer medical clinics, longer highway drives, and limited transit.',
        's4-i3':
            'Communities can balance growth by funding local schools, protecting historic public squares, '
            'and supporting small workshops so longtime residents benefit alongside newcomers without rising costs.',
        's5-i1':
            'While strict classroom bans reduce immediate distractions during lectures, teaching young people '
            'practical digital habits prepares them far better for university research and modern workplaces. '
            'Guided rules that separate quiet study blocks from verified information searches build lasting '
            'self-discipline, critical evaluation skills, and respectful communication habits rather than secrecy.',
      };

      final fullResult = scoreS(
        paper,
        richAnswers,
        conf: {for (final k in richAnswers.keys) k: 0.92},
        choices: const {'s2': 's2-p1', 's4': 's4-p1', 's5': 's5-p2'},
        upTo: 4,
      );
      expect(fullResult.level.index, greaterThanOrEqualTo(CheckLevel.b2.index));

      // Early stop at task 0 leaves tasks 1..4 scoring 0.
      final task0Answers = {
        for (final k in const ['s1-i1', 's1-i2', 's1-i3', 's1-i4'])
          k: richAnswers[k],
      };
      final partialOnlyTask0 = scoreS(paper, task0Answers);
      final partialWithIgnoredTask1 = scoreS(paper, {
        ...task0Answers,
        's2-i1': richAnswers['s2-i1'], // must be ignored since stopped at 0
      });
      expect(partialWithIgnoredTask1.points, partialOnlyTask0.points);
      expect(partialWithIgnoredTask1.points, lessThan(fullResult.points));
      expect(partialWithIgnoredTask1.level, CheckLevel.a2);
    });

    test(
      'real A1 question echoes stop Speaking while a related answer scores',
      () {
        final paper = loadRealSpanishLevelCheck().paperFor(
          CheckSkill.speaking,
        )!;
        final task = paper.tasks.first;
        final answers = <String, Object?>{
          for (final item in task.scoredItems) item.id: item.prompt,
        };
        final scored = scoreSpeakingTask(
          task,
          answers: answers,
          confidences: const {},
          language: Language.spanish,
        );
        expect(scored.score, 0.05);
        expect(scored.shouldStopEarly, isTrue);
        expect(
          scoreSpeakingPaper(
            paper,
            answers: answers,
            confidences: const {},
            selectedPassageByTaskId: const {},
            completedUpToTaskIndex: 0,
            language: Language.spanish,
            completedAtMs: 2000,
          ).level,
          CheckLevel.belowA1,
        );
        expect(
          scoreSpeakingItem(
            task,
            task.scoredItems[1],
            'Los fines de semana visito a mi abuela y cocino con ella.',
            language: Language.spanish,
          ),
          greaterThan(0.6),
        );
      },
    );

    test('Speaking guards the recorded scenario in task and paper scoring', () {
      final real = loadRealSpanishLevelCheck().paperFor(CheckSkill.speaking)!;
      final scenarioTask = real.tasks[2];
      final task = CheckTask(
        id: scenarioTask.id,
        number: scenarioTask.number,
        kind: scenarioTask.kind,
        targetLevel: scenarioTask.targetLevel,
        title: scenarioTask.title,
        instructions: scenarioTask.instructions,
        items: [scenarioTask.scoredItems.first],
      );
      final item = task.scoredItems.single;
      final readBack = item.options.first.text!;
      final paper = CheckPaper(
        id: real.id,
        skill: real.skill,
        timeLimitSeconds: real.timeLimitSeconds,
        maxPoints: real.maxPoints,
        tasks: [task],
      );

      Map<String, Object?> answersFor(String choice) => {
        item.id: readBack,
        checkSpeakingChoicesKey: {item.id: choice},
      };

      final selected = answersFor(item.options.first.id);
      expect(
        scoreSpeakingTask(
          task,
          answers: selected,
          confidences: const {},
          language: Language.spanish,
        ),
        (score: 0.05, shouldStopEarly: true),
      );
      expect(
        scoreSpeakingPaper(
          paper,
          answers: selected,
          confidences: const {},
          selectedPassageByTaskId: const {},
          completedUpToTaskIndex: 0,
          language: Language.spanish,
          completedAtMs: 2000,
        ).points,
        13,
      );
      expect(
        scoreSpeakingTask(
          task,
          answers: answersFor(item.options.last.id),
          confidences: const {},
          language: Language.spanish,
        ).score,
        greaterThan(0.4),
      );
      expect(
        scoreSpeakingItem(task, item, readBack, language: Language.spanish),
        0.05,
      );
    });

    test(
      'Speaking checks the resolved passage and instructions for echoes',
      () {
        final task = loadRealSpanishLevelCheck()
            .paperFor(CheckSkill.speaking)!
            .tasks[1];
        final item = task.scoredItems.single;
        final selected = task.passages.last;
        for (final source in [
          selected.title!,
          selected.text!,
          task.instructions,
        ]) {
          expect(
            scoreSpeakingItem(
              task,
              item,
              source,
              selectedPassage: selected,
              language: Language.spanish,
            ),
            0.05,
          );
        }
        expect(
          scoreSpeakingItem(
            task,
            item,
            'Bueno, ${task.instructions}',
            selectedPassage: selected,
            language: Language.spanish,
          ),
          0.05,
        );
      },
    );

    test(
      'Speaking matches normalized short prompts and respects word boundaries',
      () {
        final task = buildTestLevelCheck()
            .paperFor(CheckSkill.speaking)!
            .tasks
            .first;
        final short = CheckItem(
          id: 'short',
          prompt: '¿Y tú, cómo estás?',
          answerKey: CheckAnswerKey(minWords: 5),
        );
        expect(
          scoreSpeakingItem(
            task,
            short,
            '  Y TU  COMO ESTAS! ',
            language: Language.spanish,
          ),
          0.05,
        );
        final bounded = CheckItem(
          id: 'bounded',
          prompt: 'Prefirst alpha bravo charlie delta lasting',
          answerKey: CheckAnswerKey(
            minWords: 6,
            sampleAnswers: const ['First alpha bravo charlie delta last'],
          ),
        );
        expect(
          scoreSpeakingItem(
            task,
            bounded,
            bounded.answerKey.sampleAnswers.single,
            language: en,
          ),
          greaterThan(0.6),
        );
      },
    );

    test('Writing applies its copy rule to the real task instructions', () {
      final paper = loadRealSpanishLevelCheck().paperFor(CheckSkill.writing)!;
      for (final task in paper.tasks) {
        expect(
          scoreWritingTask(
            task,
            task.instructions,
            language: Language.spanish,
            selectedPassage: task.passages.firstOrNull,
          ),
          0.05,
        );
      }
    });

    test('scoreWritingPaper rejects keyboard-mash gibberish as belowA1', () {
      final paper = buildTestLevelCheck().paperFor(CheckSkill.writing)!;
      const c = 'bcdfghjklmnpqrstvwxz';
      final tokens = [
        for (var i = 0; i < 120; i++)
          '${c[i % 20]}${c[(i * 3 + 1) % 20]}${c[(i * 5 + 2) % 20]}${c[(i * 7 + 3) % 20]}${c[(i * 11 + 4) % 20]}',
      ];
      final gibberish = '${tokens.join(' ')}.';
      final result = scoreW(
        paper,
        {'w1-i1': gibberish, 'w2-i1': gibberish},
        const {'w2': 'w2-p1'},
      );
      expect(result.points, lessThan(34));
      expect(result.level, CheckLevel.belowA1);

      // Even mixed with vowel-bearing mash like "qwerty", gibberish stays <A1.
      final mixed =
          '${[for (var i = 0; i < 120; i++) i.isEven ? 'qwerty${tokens[i].substring(0, 2)}' : tokens[i]].join(' ')}.';
      final mixedResult = scoreW(
        paper,
        {'w1-i1': mixed, 'w2-i1': mixed},
        const {'w2': 'w2-p1'},
      );
      expect(mixedResult.points, lessThan(34));
      expect(mixedResult.level, CheckLevel.belowA1);
    });

    test('scoreWritingTask catches copy-paste from any passage when selectedPassage is null on choice task', () {
      final task2 = buildTestLevelCheck()
          .paperFor(CheckSkill.writing)!
          .tasks[1];
      expect(task2.choosePromptCount, 1);
      expect(task2.passages.length, greaterThanOrEqualTo(2));
      expect(
        scoreWritingTask(
          task2,
          task2.passages[1].text!,
          language: en,
          selectedPassage: null,
        ),
        lessThanOrEqualTo(0.05),
      );
    });

    test(
      'scoreSpeakingItem weights confidence consistently across platforms',
      () {
        final task1 = buildTestLevelCheck()
            .paperFor(CheckSkill.speaking)!
            .tasks[0];
        final item = task1.scoredItems.first;
        const answer =
            'My name is Elena and I live in a coastal town with my family.';

        final highConf = scoreSpeakingItem(
          task1,
          item,
          answer,
          language: en,
          confidence: 0.9,
        );
        final nullConf = scoreSpeakingItem(
          task1,
          item,
          answer,
          language: en,
          confidence: null,
        );
        final midConf = scoreSpeakingItem(
          task1,
          item,
          answer,
          language: en,
          confidence: 0.70,
        );

        expect(highConf, greaterThan(nullConf));
        expect(nullConf, lessThanOrEqualTo(midConf));
      },
    );

    test('scoreSpeakingTask and scoreSpeakingPaper ignore empty tasks without stopping early or penalizing score', () {
      final emptyTask = CheckTask(
        id: 's-empty',
        number: 1,
        kind: CheckTaskKind.spokenAnswer,
        title: 'Empty task',
        instructions: 'Speak.',
        items: const [],
      );
      final scoredTask = CheckTask(
        id: 's-real',
        number: 2,
        kind: CheckTaskKind.spokenAnswer,
        targetLevel: CheckLevel.a1,
        title: 'Real task',
        instructions: 'Introduce yourself.',
        items: [
          CheckItem(
            id: 'sr-i1',
            prompt: 'What is your name and where are you from?',
            answerKey: CheckAnswerKey(
              minWords: 8,
              sampleAnswers: const [
                'My name is Elena and I live in a quiet coastal town with my family.',
              ],
            ),
          ),
        ],
      );

      final emptyResult = scoreSpeakingTask(
        emptyTask,
        answers: const {},
        confidences: const {},
        language: en,
      );
      expect(emptyResult.shouldStopEarly, isFalse);
      expect(emptyResult.score, 0.0);

      const answers = <String, Object?>{
        'sr-i1': 'My name is Elena and I live in a quiet coastal town with my family.',
      };
      const conf = <String, double>{'sr-i1': 0.92};
      CheckPaper paperWith(List<CheckTask> tasks) => CheckPaper(
        id: 'sp-${tasks.length}',
        skill: CheckSkill.speaking,
        timeLimitSeconds: 600,
        maxPoints: sieleMaxSkillPoints,
        tasks: tasks,
      );

      final resWithEmpty = scoreS(
        paperWith([emptyTask, scoredTask]),
        answers,
        conf: conf,
        upTo: 1,
      );
      final resWithoutEmpty = scoreS(
        paperWith([scoredTask]),
        answers,
        conf: conf,
        upTo: 0,
      );

      expect(resWithEmpty.points, equals(resWithoutEmpty.points));
      expect(resWithEmpty.points, greaterThan(0));
    });
  });
}
