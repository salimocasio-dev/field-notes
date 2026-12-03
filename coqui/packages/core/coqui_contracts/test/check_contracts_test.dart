import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _LegacyProgressStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FullCheckProgressStore extends _LegacyProgressStore
    implements CheckProgressStore {
  final Map<CheckSkill, SkillCheckResult> _skillResults = {};
  final Map<CheckSkill, SkillCheckInProgress> _inProgress = {};
  final List<StageExamResult> _stageResults = [];

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      Map.unmodifiable(_skillResults);

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) => _skillResults[skill];

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
    _skillResults[result.skill] = keepBetterSkillResult(
      _skillResults[result.skill],
      result,
    );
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
  List<StageExamResult> get stageExamResults =>
      List.unmodifiable(_stageResults);

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    for (var i = _stageResults.length - 1; i >= 0; i--) {
      if (_stageResults[i].stage == stage) return _stageResults[i];
    }
    return null;
  }

  @override
  bool stageExamPassed(CheckLevel stage) =>
      _stageResults.any((r) => r.stage == stage && r.passed);

  @override
  void saveStageExamResult(StageExamResult result) {
    _stageResults.add(result);
  }
}

class _LegacyCatalog implements CourseCatalog {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CheckAwareCatalog extends _LegacyCatalog implements CheckCatalog {
  _CheckAwareCatalog({
    this.levelCheck,
    this.checkSoundTestClipId,
    this.stageExams = const {},
  });

  @override
  final CheckTest? levelCheck;

  @override
  final String? checkSoundTestClipId;

  final Map<CheckLevel, CheckTest> stageExams;

  @override
  CheckTest? stageExam(CheckLevel stage) => stageExams[stage];
}

void main() {
  group('Check enums and constants', () {
    test('constants match SIELE and DELE specifications', () {
      expect(sieleMaxSkillPoints, 250);
      expect(sieleObjectiveItemCount, 38);
      expect(stageExamPaperMaxPoints, 25);
      expect(stageExamGroupMaxPoints, 50);
      expect(stageExamGroupPassPoints, 30);
    });

    test('CheckSkill.examGroup maps skills to the two DELE groups', () {
      expect(CheckSkill.reading.examGroup, StageExamGroup.readingWriting);
      expect(CheckSkill.writing.examGroup, StageExamGroup.readingWriting);
      expect(CheckSkill.listening.examGroup, StageExamGroup.listeningSpeaking);
      expect(CheckSkill.speaking.examGroup, StageExamGroup.listeningSpeaking);
    });

    test('CheckLevel properties and parsers', () {
      expect(CheckLevel.belowA1.cefrCode, isNull);
      expect(CheckLevel.belowA1.stageCode, 'A1');
      expect(CheckLevel.belowA1.isStage, isFalse);

      expect(CheckLevel.a1.cefrCode, 'A1');
      expect(CheckLevel.a2.cefrCode, 'A2');
      expect(CheckLevel.b1.cefrCode, 'B1');
      expect(CheckLevel.b2.cefrCode, 'B2');
      expect(CheckLevel.c1.cefrCode, 'C1');
      expect(CheckLevel.c2.cefrCode, 'C2');
      for (final level in CheckLevel.values.where((l) => l.isStage)) {
        expect(level.stageCode, level.cefrCode);
      }

      expect(CheckLevel.tryParse('belowA1'), CheckLevel.belowA1);
      expect(CheckLevel.tryParse('  below_a1 '), CheckLevel.belowA1);
      expect(CheckLevel.tryParse('BELOW-A1'), CheckLevel.belowA1);
      expect(CheckLevel.tryParse('Below A1'), CheckLevel.belowA1);
      expect(CheckLevel.tryParse(' a1 '), CheckLevel.a1);
      expect(CheckLevel.tryParse('A2'), CheckLevel.a2);
      expect(CheckLevel.tryParse('b-1'), CheckLevel.b1);
      expect(CheckLevel.tryParse('B_2'), CheckLevel.b2);
      expect(CheckLevel.tryParse('c1'), CheckLevel.c1);
      expect(CheckLevel.tryParse('C2'), CheckLevel.c2);
      expect(CheckLevel.tryParse(null), isNull);
      expect(CheckLevel.tryParse(''), isNull);
      expect(CheckLevel.tryParse('C3'), isNull);

      expect(CheckLevel.tryParseStage('below_a1'), isNull);
      expect(CheckLevel.tryParseStage('belowa1'), isNull);
      expect(CheckLevel.tryParseStage(null), isNull);
      expect(CheckLevel.tryParseStage('a1'), CheckLevel.a1);
      expect(CheckLevel.tryParseStage('B2'), CheckLevel.b2);
      expect(CheckLevel.tryParseStage('c2'), CheckLevel.c2);

      expect(CheckLevel.fromStageSlug('a1'), CheckLevel.a1);
      expect(CheckLevel.fromStageSlug('a2'), CheckLevel.a2);
      expect(CheckLevel.fromStageSlug('b1'), CheckLevel.b1);
      expect(CheckLevel.fromStageSlug('b2'), CheckLevel.b2);
      expect(CheckLevel.fromStageSlug('c1'), CheckLevel.c1);
      expect(CheckLevel.fromStageSlug('c2'), CheckLevel.c2);
      expect(CheckLevel.fromStageSlug('belowA1'), isNull);
      expect(CheckLevel.fromStageSlug('A1'), isNull);
      expect(CheckLevel.fromStageSlug('a-1'), isNull);
      expect(CheckLevel.fromStageSlug('a_1'), isNull);
      expect(CheckLevel.fromStageSlug(' a1 '), isNull);
      expect(CheckLevel.fromStageSlug(null), isNull);
      expect(CheckLevel.fromStageSlug(''), isNull);

      for (final level in CheckLevel.values.where((l) => l.isStage)) {
        final route = StageExamRoute(level);
        expect(CheckLevel.fromStageSlug(route.stage.name), route.stage);
      }
    });
  });

  group('sieleLevelForPoints', () {
    const boundaries = <CheckSkill, List<(num, CheckLevel)>>{
      CheckSkill.reading: [
        (0, CheckLevel.belowA1),
        (32, CheckLevel.belowA1),
        (32.9, CheckLevel.belowA1),
        (33, CheckLevel.a1),
        (65, CheckLevel.a1),
        (65.9, CheckLevel.a1),
        (66, CheckLevel.a2),
        (117, CheckLevel.a2),
        (118, CheckLevel.b1),
        (177, CheckLevel.b1),
        (178, CheckLevel.b2),
        (216, CheckLevel.b2),
        (217, CheckLevel.c1),
        (250, CheckLevel.c1),
      ],
      CheckSkill.listening: [
        (0, CheckLevel.belowA1),
        (32, CheckLevel.belowA1),
        (33, CheckLevel.a1),
        (65, CheckLevel.a1),
        (66, CheckLevel.a2),
        (111, CheckLevel.a2),
        (112, CheckLevel.b1),
        (163, CheckLevel.b1),
        (164, CheckLevel.b2),
        (210, CheckLevel.b2),
        (211, CheckLevel.c1),
        (250, CheckLevel.c1),
      ],
      CheckSkill.writing: [
        (0, CheckLevel.belowA1),
        (33, CheckLevel.belowA1),
        (33.9, CheckLevel.belowA1),
        (34, CheckLevel.a1),
        (68, CheckLevel.a1),
        (69, CheckLevel.a2),
        (103, CheckLevel.a2),
        (104, CheckLevel.b1),
        (166, CheckLevel.b1),
        (167, CheckLevel.b2),
        (214, CheckLevel.b2),
        (215, CheckLevel.c1),
        (250, CheckLevel.c1),
      ],
      CheckSkill.speaking: [
        (0, CheckLevel.belowA1),
        (39, CheckLevel.belowA1),
        (40, CheckLevel.a1),
        (75, CheckLevel.a1),
        (76, CheckLevel.a2),
        (124, CheckLevel.a2),
        (125, CheckLevel.b1),
        (175, CheckLevel.b1),
        (176, CheckLevel.b2),
        (214, CheckLevel.b2),
        (215, CheckLevel.c1),
        (250, CheckLevel.c1),
      ],
    };

    test('matches every SIELE Global band boundary for all 4 skills', () {
      for (final entry in boundaries.entries) {
        final skill = entry.key;
        for (final (points, expected) in entry.value) {
          expect(
            sieleLevelForPoints(skill, points),
            expected,
            reason: '${skill.name} at $points',
          );
        }
      }
    });

    test('rejects out-of-range, NaN, and infinite points', () {
      for (final bad in <num>[
        -1,
        -0.01,
        250.01,
        251,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(
          () => sieleLevelForPoints(CheckSkill.reading, bad),
          throwsArgumentError,
          reason: '$bad',
        );
      }
    });
  });

  group('sielePointsFromCorrect', () {
    test('rounds objective counts out of 38 to 0..250', () {
      expect(sielePointsFromCorrect(0), 0);
      expect(sielePointsFromCorrect(1), 7);
      expect(sielePointsFromCorrect(2), 13);
      expect(sielePointsFromCorrect(12), 79);
      expect(sielePointsFromCorrect(18), 118);
      expect(sielePointsFromCorrect(19), 125);
      expect(sielePointsFromCorrect(20), 132);
      expect(sielePointsFromCorrect(38), 250);
      expect(sielePointsFromCorrect(5, total: 10), 125);
    });

    test('rejects invalid correct or total counts', () {
      expect(() => sielePointsFromCorrect(-1), throwsRangeError);
      expect(() => sielePointsFromCorrect(39), throwsRangeError);
      expect(() => sielePointsFromCorrect(0, total: 0), throwsRangeError);
      expect(() => sielePointsFromCorrect(0, total: -5), throwsRangeError);
    });
  });

  group('placementStageForSkills', () {
    test('places one stage above the lowest across all four skills', () {
      expect(placementStageForSkills(const {}), CheckLevel.a1);
      expect(
        placementStageForSkills(const {
          CheckSkill.reading: CheckLevel.c1,
          CheckSkill.listening: CheckLevel.b2,
          CheckSkill.writing: CheckLevel.b1,
        }),
        CheckLevel.a1,
      );
      expect(
        placementStageForSkills(const {
          CheckSkill.reading: CheckLevel.c1,
          CheckSkill.listening: CheckLevel.b1,
          CheckSkill.writing: CheckLevel.belowA1,
          CheckSkill.speaking: CheckLevel.a2,
        }),
        CheckLevel.a1,
      );
      expect(
        placementStageForSkills(const {
          CheckSkill.reading: CheckLevel.b1,
          CheckSkill.listening: CheckLevel.a2,
          CheckSkill.writing: CheckLevel.a1,
          CheckSkill.speaking: CheckLevel.a1,
        }),
        CheckLevel.a2,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.a1,
        }),
        CheckLevel.a2,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.a2,
        }),
        CheckLevel.b1,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.b1,
        }),
        CheckLevel.b2,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.b2,
        }),
        CheckLevel.c1,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.c1,
        }),
        CheckLevel.c2,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.c2,
        }),
        CheckLevel.c2,
      );
      expect(
        placementStageForSkills({
          for (final s in CheckSkill.values) s: CheckLevel.b2,
        }, maxStage: CheckLevel.b2),
        CheckLevel.b2,
      );
    });

    test('rejects maxStage belowA1', () {
      expect(
        () => placementStageForSkills(const {}, maxStage: CheckLevel.belowA1),
        throwsArgumentError,
      );
    });
  });

  group('keepBetterSkillResult', () {
    final a1Low = SkillCheckResult.fromSielePoints(
      skill: CheckSkill.reading,
      points: 40,
      completedAtMs: 1000,
    );
    final a1Equal = SkillCheckResult.fromSielePoints(
      skill: CheckSkill.reading,
      points: 40,
      completedAtMs: 2000,
    );
    final a1High = SkillCheckResult.fromSielePoints(
      skill: CheckSkill.reading,
      points: 55,
      completedAtMs: 3000,
    );
    final a2 = SkillCheckResult.fromSielePoints(
      skill: CheckSkill.reading,
      points: 70,
      completedAtMs: 4000,
    );

    test(
      'never lowers level and prefers higher/equal candidate at same level',
      () {
        expect(keepBetterSkillResult(null, a1Low), a1Low);
        expect(keepBetterSkillResult(a1Low, a2), a2);
        expect(keepBetterSkillResult(a2, a1High), a2);
        expect(keepBetterSkillResult(a1Low, a1High), a1High);
        expect(keepBetterSkillResult(a1High, a1Low), a1High);
        expect(keepBetterSkillResult(a1Low, a1Equal), a1Equal);
      },
    );

    test('throws on mismatched skills', () {
      final listening = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.listening,
        points: 80,
        completedAtMs: 5000,
      );
      expect(
        () => keepBetterSkillResult(a1Low, listening),
        throwsArgumentError,
      );
    });
  });

  group('Content types JSON round-trip and semantics', () {
    test('round-trips full CheckTest covering all 7 CheckTaskKind values', () {
      final tasks = [
        CheckTask(
          id: 't1',
          number: 1,
          kind: CheckTaskKind.threeOptions,
          targetLevel: CheckLevel.a1,
          title: 'Short messages',
          instructions: 'Choose one answer.',
          passages: [
            CheckPassage(
              id: 'p1',
              title: 'Note',
              text: 'Hola Ana',
              points: ['greeting', 'time'],
            ),
          ],
          items: [
            CheckItem(
              id: 'i1-ex',
              prompt: 'Example prompt',
              isExample: true,
              passageId: 'p1',
              options: const [
                CheckOption(id: 'a', label: 'A', text: 'One'),
                CheckOption(id: 'b', label: 'B', text: 'Two'),
                CheckOption(id: 'c', label: 'C', text: 'Three'),
              ],
              answerKey: CheckAnswerKey(correctOptionId: 'a'),
            ),
            CheckItem(
              id: 'i1',
              prompt: 'Scored prompt',
              passageId: 'p1',
              options: const [
                CheckOption(id: 'a', label: 'A', text: 'One'),
                CheckOption(id: 'b', label: 'B', text: 'Two'),
                CheckOption(id: 'c', label: 'C', text: 'Three'),
              ],
              answerKey: CheckAnswerKey(correctOptionId: 'b'),
            ),
          ],
        ),
        CheckTask(
          id: 't2',
          number: 2,
          kind: CheckTaskKind.match,
          targetLevel: CheckLevel.b1,
          title: 'Match people to ads',
          instructions: 'Match each statement.',
          sharedOptions: const [
            CheckOption(id: 'A', label: 'A', text: 'Text A'),
            CheckOption(id: 'B', label: 'B', text: 'Text B'),
          ],
          items: [
            CheckItem(
              id: 'i2',
              prompt: 'Statement 1',
              answerKey: CheckAnswerKey(correctOptionId: 'A'),
            ),
          ],
        ),
        CheckTask(
          id: 't3',
          number: 3,
          kind: CheckTaskKind.fillGap,
          targetLevel: CheckLevel.c1,
          title: 'Complete the gaps',
          instructions: 'Pick the word for each gap.',
          items: [
            CheckItem(
              id: 'i3',
              prompt: 'Gap 1',
              answerKey: CheckAnswerKey(correctOptionId: 'c'),
              points: 1.5,
            ),
          ],
        ),
        CheckTask(
          id: 't4',
          number: 4,
          kind: CheckTaskKind.optionBank,
          targetLevel: CheckLevel.c1,
          title: 'Pick 2 ideas',
          instructions: 'Select 2 from the bank.',
          clipId: 'clip_talk',
          maxPlays: 2,
          preReadSeconds: 30,
          items: [
            CheckItem(
              id: 'i4',
              prompt: 'Ideas mentioned',
              selectCount: 2,
              answerKey: CheckAnswerKey(correctOptionIds: ['x', 'y']),
              points: 2,
            ),
          ],
        ),
        CheckTask(
          id: 't5',
          number: 5,
          kind: CheckTaskKind.pictureOptions,
          targetLevel: CheckLevel.a1,
          title: 'Conversations with pictures',
          instructions: 'Listen and pick a picture.',
          maxPlays: 2,
          items: [
            CheckItem(
              id: 'i5',
              prompt: 'Where are they?',
              clipId: 'clip_conv_1',
              options: const [
                CheckOption(id: 'p1', label: 'A', picture: 'img/a.png'),
                CheckOption(id: 'p2', label: 'B', picture: 'img/b.png'),
                CheckOption(id: 'p3', label: 'C', picture: 'img/c.png'),
              ],
              answerKey: CheckAnswerKey(correctOptionId: 'p2'),
            ),
          ],
        ),
        CheckTask(
          id: 't6',
          number: 6,
          kind: CheckTaskKind.writtenAnswer,
          targetLevel: CheckLevel.a1,
          targetLevelMax: CheckLevel.b1,
          title: 'Reply to email',
          instructions: 'Write 100 to 150 words.',
          allowBackNavigation: true,
          items: [
            CheckItem(
              id: 'i6',
              prompt: 'Write your reply.',
              selectCount: 0,
              answerKey: CheckAnswerKey(
                minWords: 100,
                maxWords: 150,
                requiredPoints: ['greet', 'answer', 'farewell'],
                sampleAnswers: ['Hola...'],
              ),
              points: 25,
            ),
          ],
        ),
        CheckTask(
          id: 't7',
          number: 7,
          kind: CheckTaskKind.spokenAnswer,
          targetLevel: CheckLevel.b1,
          targetLevelMax: CheckLevel.c1,
          title: 'Choose a photo',
          instructions: 'Describe one photo.',
          prepSeconds: 120,
          responseSeconds: 180,
          choosePromptCount: 2,
          passages: [
            CheckPassage(
              id: 'card1',
              title: 'Option 1',
              picture: 'img/photo1.png',
              clipId: 'clip_q1',
            ),
          ],
          items: [
            CheckItem(
              id: 'i7',
              prompt: 'Describe the situation.',
              picture: 'img/photo1.png',
              selectCount: 0,
              answerKey: CheckAnswerKey(
                requiredPoints: ['who', 'where'],
                sampleAnswers: ['En la foto...'],
              ),
              points: 25,
            ),
          ],
        ),
      ];

      final paper = CheckPaper(
        id: 'paper_read',
        skill: CheckSkill.reading,
        timeLimitSeconds: 3600,
        prepSeconds: 30,
        maxPoints: 250,
        allowsTaskNavigation: true,
        requiresAudioCheck: true,
        tasks: tasks,
      );

      final testModel = CheckTest(
        id: 'siele_es_1',
        kind: CheckKind.levelCheck,
        languageCode: 'es',
        papers: [paper],
      );

      final encoded =
          jsonDecode(jsonEncode(testModel.toJson())) as Map<String, dynamic>;
      final decoded = CheckTest.fromJson(encoded);

      expect(decoded, testModel);
      expect(decoded.hashCode, testModel.hashCode);
      expect(decoded.paperFor(CheckSkill.reading), paper);
      expect(decoded.paperFor(CheckSkill.speaking), isNull);
      expect(paper.tasks.first.scoredItems, hasLength(1));
      expect(paper.tasks.first.scoredItems.single.id, 'i1');
      // 7 tasks: t1 has 1 example + 1 scored; t2..t7 have 1 scored each = 7.
      expect(paper.scoredItemCount, 7);

      expect(() => decoded.papers.add(paper), throwsUnsupportedError);
      expect(
        () => decoded.papers.first.tasks.first.passages.first.points.add('x'),
        throwsUnsupportedError,
      );
    });

    test('CheckAnswerKey objective and multi-select matching', () {
      final single = CheckAnswerKey(correctOptionId: 'a');
      expect(single.isObjective, isTrue);
      expect(single.isMultiSelect, isFalse);
      expect(single.matchesOption('a'), isTrue);
      expect(single.matchesOption('b'), isFalse);
      expect(single.matchesOption(null), isFalse);
      expect(single.matchedOptionCount(['a']), 0);

      final multi = CheckAnswerKey(correctOptionIds: ['b', 'd', 'f']);
      expect(multi.isObjective, isTrue);
      expect(multi.isMultiSelect, isTrue);
      expect(multi.matchesOption('b'), isFalse);
      expect(multi.matchedOptionCount(['b', 'f']), 2);
      expect(multi.matchedOptionCount(['b', 'd', 'f']), 3);
      // Duplicate selection still yields distinct set <= 3.
      expect(multi.matchedOptionCount(['b', 'b', 'd']), 2);
      // Over-selection yields 0.
      expect(multi.matchedOptionCount(['a', 'b', 'd', 'f']), 0);

      final open = CheckAnswerKey(minWords: 30, maxWords: 40);
      expect(open.isObjective, isFalse);
      expect(open.isMultiSelect, isFalse);
    });

    test('validates content model invariants', () {
      expect(() => CheckAnswerKey(minWords: -1), throwsRangeError);
      expect(() => CheckAnswerKey(maxWords: -1), throwsRangeError);
      expect(
        () => CheckAnswerKey(minWords: 50, maxWords: 20),
        throwsArgumentError,
      );

      expect(
        () => CheckItem(
          id: 'x',
          prompt: 'p',
          selectCount: -1,
          answerKey: CheckAnswerKey(),
        ),
        throwsRangeError,
      );
      expect(
        () => CheckItem(
          id: 'x',
          prompt: 'p',
          selectCount: 0,
          answerKey: CheckAnswerKey(correctOptionId: 'a'),
        ),
        throwsArgumentError,
      );
      expect(
        () => CheckItem(
          id: 'x',
          prompt: 'p',
          selectCount: 0,
          answerKey: CheckAnswerKey(correctOptionIds: const ['a', 'b']),
        ),
        throwsArgumentError,
      );
      final openZeroSelect = CheckItem(
        id: 'x',
        prompt: 'p',
        selectCount: 0,
        answerKey: CheckAnswerKey(minWords: 30, maxWords: 40),
      );
      expect(openZeroSelect.selectCount, 0);
      expect(openZeroSelect.answerKey.isObjective, isFalse);
      expect(
        () => CheckItem(
          id: 'x',
          prompt: 'p',
          points: -1,
          answerKey: CheckAnswerKey(),
        ),
        throwsArgumentError,
      );
      expect(
        () => CheckItem(
          id: 'x',
          prompt: 'p',
          points: double.nan,
          answerKey: CheckAnswerKey(),
        ),
        throwsArgumentError,
      );

      expect(
        () => CheckTask(
          id: 't',
          number: 0,
          kind: CheckTaskKind.threeOptions,
          title: 't',
          instructions: 'i',
        ),
        throwsRangeError,
      );
      expect(
        () => CheckTask(
          id: 't',
          number: 1,
          kind: CheckTaskKind.threeOptions,
          targetLevel: CheckLevel.b2,
          targetLevelMax: CheckLevel.a2,
          title: 't',
          instructions: 'i',
        ),
        throwsArgumentError,
      );
      expect(
        () => CheckTask(
          id: 't',
          number: 1,
          kind: CheckTaskKind.threeOptions,
          maxPlays: -1,
          title: 't',
          instructions: 'i',
        ),
        throwsRangeError,
      );

      expect(
        () => CheckPaper(
          id: 'p',
          skill: CheckSkill.reading,
          timeLimitSeconds: 0,
          maxPoints: 25,
        ),
        throwsRangeError,
      );
      expect(
        () => CheckPaper(
          id: 'p',
          skill: CheckSkill.reading,
          timeLimitSeconds: 60,
          prepSeconds: -1,
          maxPoints: 25,
        ),
        throwsRangeError,
      );
      expect(
        () => CheckPaper(
          id: 'p',
          skill: CheckSkill.reading,
          timeLimitSeconds: 60,
          maxPoints: 0,
        ),
        throwsRangeError,
      );

      expect(
        () => CheckTest(id: 'd1', kind: CheckKind.stageExam),
        throwsArgumentError,
      );
      expect(
        () => CheckTest(
          id: 'd1',
          kind: CheckKind.stageExam,
          stage: CheckLevel.belowA1,
        ),
        throwsArgumentError,
      );
      expect(
        () => CheckTest(
          id: 's1',
          kind: CheckKind.levelCheck,
          stage: CheckLevel.belowA1,
        ),
        throwsArgumentError,
      );

      final stageExam = CheckTest(
        id: 'dele_a1',
        kind: CheckKind.stageExam,
        stage: CheckLevel.a1,
      );
      final roundTripped = CheckTest.fromJson(
        jsonDecode(jsonEncode(stageExam.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped, stageExam);
    });
  });

  group('Result and resumable session types', () {
    test('SkillCheckResult round-trip and fromSielePoints', () {
      final result = SkillCheckResult.fromSielePoints(
        skill: CheckSkill.speaking,
        points: 125.5,
        completedAtMs: 1700000000000,
        testId: 'siele_1',
      );
      expect(result.level, CheckLevel.b1);
      expect(
        result.completedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
      );

      final decoded = SkillCheckResult.fromJson(
        jsonDecode(jsonEncode(result.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, result);
      expect(decoded.hashCode, result.hashCode);

      expect(
        () => SkillCheckResult(
          skill: CheckSkill.reading,
          points: 251,
          level: CheckLevel.c1,
          completedAtMs: 1,
        ),
        throwsRangeError,
      );
    });

    test(
      'fromJson throws FormatException for unknown or non-string enum names',
      () {
        expect(
          () => SkillCheckResult.fromJson({
            'skill': 'unknownSkill',
            'points': 100,
            'level': 'a1',
            'completedAtMs': 1,
          }),
          throwsFormatException,
        );
        expect(
          () => SkillCheckResult.fromJson({
            'skill': 42,
            'points': 100,
            'level': 'a1',
            'completedAtMs': 1,
          }),
          throwsFormatException,
        );
        expect(
          () => SkillCheckResult.fromJson({
            'skill': 'reading',
            'points': 100,
            'level': 'c3',
            'completedAtMs': 1,
          }),
          throwsFormatException,
        );
        expect(
          () => CheckTask.fromJson({
            'id': 't1',
            'number': 1,
            'kind': 'unknownKind',
            'title': 't',
            'instructions': 'i',
          }),
          throwsFormatException,
        );
        expect(
          () => CheckTest.fromJson({'id': 'test1', 'kind': 'unknownKind'}),
          throwsFormatException,
        );
      },
    );

    test('SkillCheckInProgress deep-freezes answers and round-trips', () {
      final mutable = <String, Object?>{
        'i1': 'b',
        'i4': ['x', 'y'],
        'meta': {'note': 'ok'},
      };
      final progress = SkillCheckInProgress(
        skill: CheckSkill.listening,
        testId: 'siele_1',
        taskIndex: 3,
        itemIndex: 2,
        answers: mutable,
        elapsedSeconds: 420,
        startedAtMs: 1000,
        updatedAtMs: 2000,
      );
      mutable['i1'] = 'mutated';

      expect(progress.answers['i1'], 'b');
      expect(() => progress.answers['k'] = 'v', throwsUnsupportedError);
      expect(
        () => (progress.answers['i4'] as List).add('z'),
        throwsUnsupportedError,
      );
      expect(
        () => (progress.answers['meta'] as Map)['note'] = 'no',
        throwsUnsupportedError,
      );

      final decoded = SkillCheckInProgress.fromJson(
        jsonDecode(jsonEncode(progress.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, progress);
      expect(decoded.hashCode, progress.hashCode);

      expect(
        () => SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 't',
          taskIndex: -1,
          startedAtMs: 0,
          updatedAtMs: 0,
        ),
        throwsRangeError,
      );
      expect(
        () => SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 't',
          taskIndex: 0,
          itemIndex: -1,
          startedAtMs: 0,
          updatedAtMs: 0,
        ),
        throwsRangeError,
      );
      expect(
        () => SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 't',
          taskIndex: 0,
          elapsedSeconds: -1,
          startedAtMs: 0,
          updatedAtMs: 0,
        ),
        throwsRangeError,
      );
    });

    test('StageExamPaperResult, StageExamGroupResult, and StageExamResult', () {
      StageExamPaperResult paper(CheckSkill s, num pts) =>
          StageExamPaperResult(skill: s, points: pts);

      final exactPass = StageExamResult(
        stage: CheckLevel.a1,
        reading: paper(CheckSkill.reading, 15),
        writing: paper(CheckSkill.writing, 15),
        listening: paper(CheckSkill.listening, 15),
        speaking: paper(CheckSkill.speaking, 15),
        completedAtMs: 1700000000000,
        testId: 'dele_a1',
      );
      expect(exactPass.readingWritingGroup.points, 30);
      expect(exactPass.readingWritingGroup.maxPoints, 50);
      expect(exactPass.readingWritingGroup.passed, isTrue);
      expect(exactPass.readingWritingGroup.pointsShort, 0);
      expect(exactPass.listeningSpeakingGroup.passed, isTrue);
      expect(exactPass.passed, isTrue);
      expect(exactPass.totalPoints, 60);
      expect(exactPass.maxTotalPoints, 100);
      expect(exactPass.papers, hasLength(4));
      expect(exactPass.groups, hasLength(2));
      expect(
        exactPass.paperFor(CheckSkill.writing),
        paper(CheckSkill.writing, 15),
      );
      expect(
        exactPass.completedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
      );

      final decoded = StageExamResult.fromJson(
        jsonDecode(jsonEncode(exactPass.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, exactPass);
      expect(decoded.hashCode, exactPass.hashCode);

      // Fail group 1 (<30) even though group 2 is 50/50.
      final failGroup1 = StageExamResult(
        stage: CheckLevel.a1,
        reading: paper(CheckSkill.reading, 20),
        writing: paper(CheckSkill.writing, 9.5),
        listening: paper(CheckSkill.listening, 25),
        speaking: paper(CheckSkill.speaking, 25),
        completedAtMs: 1700000001000,
      );
      expect(failGroup1.readingWritingGroup.passed, isFalse);
      expect(failGroup1.readingWritingGroup.pointsShort, 0.5);
      expect(failGroup1.listeningSpeakingGroup.passed, isTrue);
      expect(failGroup1.passed, isFalse);

      // Fail group 2 (<30) even though group 1 is 50/50.
      final failGroup2 = StageExamResult(
        stage: CheckLevel.a2,
        reading: paper(CheckSkill.reading, 25),
        writing: paper(CheckSkill.writing, 25),
        listening: paper(CheckSkill.listening, 14),
        speaking: paper(CheckSkill.speaking, 15),
        completedAtMs: 1700000002000,
      );
      expect(failGroup2.readingWritingGroup.passed, isTrue);
      expect(failGroup2.listeningSpeakingGroup.passed, isFalse);
      expect(failGroup2.listeningSpeakingGroup.pointsShort, 1);
      expect(failGroup2.passed, isFalse);

      // Validations.
      expect(
        () => StageExamPaperResult(skill: CheckSkill.reading, points: 26),
        throwsRangeError,
      );
      expect(
        () => StageExamPaperResult(
          skill: CheckSkill.reading,
          points: 0,
          maxPoints: 0,
        ),
        throwsRangeError,
      );
      expect(
        () => StageExamGroupResult(
          group: StageExamGroup.readingWriting,
          first: paper(CheckSkill.writing, 15),
          second: paper(CheckSkill.reading, 15),
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamGroupResult(
          group: StageExamGroup.listeningSpeaking,
          first: paper(CheckSkill.reading, 15),
          second: paper(CheckSkill.speaking, 15),
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.belowA1,
          reading: paper(CheckSkill.reading, 15),
          writing: paper(CheckSkill.writing, 15),
          listening: paper(CheckSkill.listening, 15),
          speaking: paper(CheckSkill.speaking, 15),
          completedAtMs: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: paper(CheckSkill.listening, 15),
          writing: paper(CheckSkill.writing, 15),
          listening: paper(CheckSkill.listening, 15),
          speaking: paper(CheckSkill.speaking, 15),
          completedAtMs: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: paper(CheckSkill.reading, 15),
          writing: paper(CheckSkill.reading, 15),
          listening: paper(CheckSkill.listening, 15),
          speaking: paper(CheckSkill.speaking, 15),
          completedAtMs: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: paper(CheckSkill.reading, 15),
          writing: paper(CheckSkill.writing, 15),
          listening: paper(CheckSkill.speaking, 15),
          speaking: paper(CheckSkill.speaking, 15),
          completedAtMs: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: paper(CheckSkill.reading, 15),
          writing: paper(CheckSkill.writing, 15),
          listening: paper(CheckSkill.listening, 15),
          speaking: paper(CheckSkill.listening, 15),
          completedAtMs: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => StageExamGroupResult(
          group: StageExamGroup.readingWriting,
          first: StageExamPaperResult(
            skill: CheckSkill.reading,
            points: 10,
            maxPoints: 10,
          ),
          second: StageExamPaperResult(
            skill: CheckSkill.writing,
            points: 10,
            maxPoints: 10,
          ),
          passThreshold: 21,
        ),
        throwsRangeError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: StageExamPaperResult(
            skill: CheckSkill.reading,
            points: 10,
            maxPoints: 10,
          ),
          writing: StageExamPaperResult(
            skill: CheckSkill.writing,
            points: 10,
            maxPoints: 10,
          ),
          listening: paper(CheckSkill.listening, 15),
          speaking: paper(CheckSkill.speaking, 15),
          completedAtMs: 1,
          groupPassThreshold: 21,
        ),
        throwsRangeError,
      );
      expect(
        () => StageExamResult(
          stage: CheckLevel.a1,
          reading: paper(CheckSkill.reading, 15),
          writing: paper(CheckSkill.writing, 15),
          listening: StageExamPaperResult(
            skill: CheckSkill.listening,
            points: 10,
            maxPoints: 10,
          ),
          speaking: StageExamPaperResult(
            skill: CheckSkill.speaking,
            points: 10,
            maxPoints: 10,
          ),
          completedAtMs: 1,
          groupPassThreshold: 21,
        ),
        throwsRangeError,
      );
      expect(
        () => StageExamResult.fromJson({
          'stage': 'a1',
          'reading': {'skill': 'reading', 'points': 10, 'maxPoints': 10},
          'writing': {'skill': 'writing', 'points': 10, 'maxPoints': 10},
          'listening': {'skill': 'listening', 'points': 15, 'maxPoints': 25},
          'speaking': {'skill': 'speaking', 'points': 15, 'maxPoints': 25},
          'completedAtMs': 1,
          'groupPassThreshold': 21,
        }),
        throwsRangeError,
      );
    });
  });

  group('CheckProgress extension on ProgressStore', () {
    test('returns safe defaults for queries and throws UnsupportedError on writes/deletes for legacy stores', () {
      final ProgressStore store = _LegacyProgressStore();
      expect(store.skillCheckResults, isEmpty);
      expect(store.skillCheckResult(CheckSkill.reading), isNull);
      expect(store.skillCheckInProgress(CheckSkill.reading), isNull);
      expect(store.stageExamResults, isEmpty);
      expect(store.latestStageExamResult(CheckLevel.a1), isNull);
      expect(store.stageExamPassed(CheckLevel.a1), isFalse);
      expect(store.checkPlacementStage, isNull);

      expect(
        () => store.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.reading,
            points: 100,
            completedAtMs: 1000,
          ),
        ),
        throwsUnsupportedError,
      );
      expect(
        () => store.saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: 't1',
            taskIndex: 0,
            startedAtMs: 100,
            updatedAtMs: 200,
          ),
        ),
        throwsUnsupportedError,
      );
      expect(
        () => store.clearSkillCheckInProgress(CheckSkill.reading),
        throwsUnsupportedError,
      );
      expect(
        () => store.saveStageExamResult(
          StageExamResult(
            stage: CheckLevel.a1,
            reading: StageExamPaperResult(
              skill: CheckSkill.reading,
              points: 20,
            ),
            writing: StageExamPaperResult(
              skill: CheckSkill.writing,
              points: 20,
            ),
            listening: StageExamPaperResult(
              skill: CheckSkill.listening,
              points: 20,
            ),
            speaking: StageExamPaperResult(
              skill: CheckSkill.speaking,
              points: 20,
            ),
            completedAtMs: 1000,
          ),
        ),
        throwsUnsupportedError,
      );
      expect(store.skillCheckResults, isEmpty);
      expect(store.stageExamResults, isEmpty);
    });

    test(
      'delegates to CheckProgressStore and computes checkPlacementStage',
      () {
        final ProgressStore store = _FullCheckProgressStore();

        final inProg = SkillCheckInProgress(
          skill: CheckSkill.reading,
          testId: 'siele_1',
          taskIndex: 1,
          itemIndex: 2,
          answers: const {'i1': 'a'},
          elapsedSeconds: 90,
          startedAtMs: 1000,
          updatedAtMs: 2000,
        );
        store.saveSkillCheckInProgress(inProg);
        expect(store.skillCheckInProgress(CheckSkill.reading), inProg);
        store.clearSkillCheckInProgress(CheckSkill.reading);
        expect(store.skillCheckInProgress(CheckSkill.reading), isNull);

        // Partial skills -> checkPlacementStage stays null.
        store.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.reading,
            points: 180,
            completedAtMs: 10,
          ),
        );
        store.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.listening,
            points: 120,
            completedAtMs: 20,
          ),
        );
        store.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.writing,
            points: 80,
            completedAtMs: 30,
          ),
        );
        expect(store.checkPlacementStage, isNull);

        // All 4 skills present -> lowest is A1 (speaking 50) -> stage A2.
        store.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: CheckSkill.speaking,
            points: 50,
            completedAtMs: 40,
          ),
        );
        expect(store.skillCheckResults, hasLength(4));
        expect(
          store.skillCheckResult(CheckSkill.speaking)?.level,
          CheckLevel.a1,
        );
        expect(store.checkPlacementStage, CheckLevel.a2);

        final failAttempt = StageExamResult(
          stage: CheckLevel.a1,
          reading: StageExamPaperResult(skill: CheckSkill.reading, points: 10),
          writing: StageExamPaperResult(skill: CheckSkill.writing, points: 10),
          listening: StageExamPaperResult(
            skill: CheckSkill.listening,
            points: 20,
          ),
          speaking: StageExamPaperResult(
            skill: CheckSkill.speaking,
            points: 20,
          ),
          completedAtMs: 100,
        );
        store.saveStageExamResult(failAttempt);
        expect(store.stageExamPassed(CheckLevel.a1), isFalse);
        expect(store.latestStageExamResult(CheckLevel.a1), failAttempt);

        final passAttempt = StageExamResult(
          stage: CheckLevel.a1,
          reading: StageExamPaperResult(skill: CheckSkill.reading, points: 16),
          writing: StageExamPaperResult(skill: CheckSkill.writing, points: 15),
          listening: StageExamPaperResult(
            skill: CheckSkill.listening,
            points: 18,
          ),
          speaking: StageExamPaperResult(
            skill: CheckSkill.speaking,
            points: 17,
          ),
          completedAtMs: 200,
        );
        store.saveStageExamResult(passAttempt);
        expect(store.stageExamResults, [failAttempt, passAttempt]);
        expect(store.latestStageExamResult(CheckLevel.a1), passAttempt);
        expect(store.stageExamPassed(CheckLevel.a1), isTrue);
        expect(store.stageExamPassed(CheckLevel.a2), isFalse);
      },
    );
  });

  group('CourseCheck extension on CourseCatalog', () {
    CheckTest exam(String id, CheckLevel stage) =>
        CheckTest(id: id, kind: CheckKind.stageExam, stage: stage);

    test('a catalog without CheckCatalog has no check content', () {
      final CourseCatalog course = _LegacyCatalog();

      expect(course, isNot(isA<CheckCatalog>()));
      expect(course.levelCheck, isNull);
      expect(course.checkSoundTestClipId, isNull);
      for (final stage in CheckLevel.values) {
        expect(course.stageExam(stage), isNull, reason: stage.name);
      }
    });

    test('a CheckCatalog catalog delegates to its content', () {
      final levelCheck = CheckTest(id: 'level', kind: CheckKind.levelCheck);
      final a1 = exam('a1-exam', CheckLevel.a1);
      final a2 = exam('a2-exam', CheckLevel.a2);
      final CourseCatalog course = _CheckAwareCatalog(
        levelCheck: levelCheck,
        checkSoundTestClipId: 'sound-test',
        stageExams: {CheckLevel.a1: a1, CheckLevel.a2: a2},
      );

      expect(course.levelCheck, same(levelCheck));
      expect(course.checkSoundTestClipId, 'sound-test');
      expect(course.stageExam(CheckLevel.a1), same(a1));
      expect(course.stageExam(CheckLevel.a2), same(a2));
      expect(course.stageExam(CheckLevel.b1), isNull);
      expect(course.stageExam(CheckLevel.belowA1), isNull);
    });

    test('a CheckCatalog catalog with no content returns null', () {
      final CourseCatalog course = _CheckAwareCatalog();

      expect(course, isA<CheckCatalog>());
      expect(course.levelCheck, isNull);
      expect(course.checkSoundTestClipId, isNull);
      for (final stage in CheckLevel.values) {
        expect(course.stageExam(stage), isNull, reason: stage.name);
      }
    });
  });
}
