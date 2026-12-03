import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:coqui_wiring/coqui_wiring.dart';

import '../tool/fake_stage_exam.dart';

/// A progress store that also keeps stage-exam results ([CheckProgressStore]).
class ExamProgressStore extends FakeProgressStore
    implements CheckProgressStore {
  final List<StageExamResult> saved = [];
  final Map<CheckSkill, SkillCheckInProgress> inProgress = {};

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults => const {};
  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) => null;
  @override
  void saveSkillCheckResult(SkillCheckResult result) {}
  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      inProgress[skill];
  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) =>
      inProgress[progress.skill] = progress;
  @override
  void clearSkillCheckInProgress(CheckSkill skill) => inProgress.remove(skill);
  @override
  List<StageExamResult> get stageExamResults => List.unmodifiable(saved);
  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) =>
      saved.where((r) => r.stage == stage).lastOrNull;
  @override
  bool stageExamPassed(CheckLevel stage) =>
      saved.any((r) => r.stage == stage && r.passed);
  @override
  void saveStageExamResult(StageExamResult result) => saved.add(result);
}

/// Answers the first [count] scored questions of [paper] correctly.
Map<String, Object?> correctAnswers(CheckPaper paper, int count) {
  final out = <String, Object?>{};
  var n = 0;
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      if (n++ < count) out[item.id] = item.answerKey.correctOptionId;
    }
  }
  return out;
}

/// The first sample answer of every scored item of [paper].
Map<String, Object?> sampleTexts(CheckPaper paper, {int sample = 0}) => {
  for (final task in paper.tasks)
    for (final item in task.scoredItems)
      item.id:
          item.answerKey.sampleAnswers[sample.clamp(
            0,
            item.answerKey.sampleAnswers.length - 1,
          )],
};

/// A finished sitting: [reading] and [listening] correct answers, and the
/// sample texts for writing and speaking (or nothing).
ExamSession finishedSession(
  CheckTest test, {
  required int reading,
  required int listening,
  bool writing = true,
  bool speaking = true,
}) {
  final w = test.paperFor(CheckSkill.writing)!;
  final s = test.paperFor(CheckSkill.speaking)!;
  final choices = {
    for (final t in s.tasks)
      if ((t.choosePromptCount ?? 0) > 0) t.id: t.passages.first.id,
  };
  Map<String, Object?> pick(CheckPaper p, bool on) => on ? sampleTexts(p) : {};
  final papers = {
    CheckSkill.reading: ExamPaperSession(
      finishedAtMs: 1,
      answers: correctAnswers(test.paperFor(CheckSkill.reading)!, reading),
    ),
    CheckSkill.listening: ExamPaperSession(
      finishedAtMs: 1,
      answers: correctAnswers(test.paperFor(CheckSkill.listening)!, listening),
    ),
    CheckSkill.writing: ExamPaperSession(
      finishedAtMs: 1,
      answers: pick(w, writing),
    ),
    CheckSkill.speaking: ExamPaperSession(
      finishedAtMs: 1,
      choices: choices,
      answers: pick(s, speaking),
    ),
  };
  return ExamSession(testId: test.id, startedAtMs: 0, papers: papers);
}

/// A controller over the fake exam on a fake clock.
({
  ExamController controller,
  StageExamStore store,
  FakeClock clock,
  Services services,
  FakeKeyValueStore storage,
})
examRig({CheckTest? test, ProgressStore? progress}) {
  final clock = FakeClock();
  final storage = FakeKeyValueStore();
  final services = fakeServices(
    clock: clock,
    progress: progress,
    storage: (_) => storage,
  );
  final t = test ?? buildFakeStageExam();
  final store = StageExamStore(
    progress: services.progress,
    storage: storage,
    languageCode: t.languageCode,
  );
  return (
    controller: ExamController(test: t, services: services, store: store),
    store: store,
    clock: clock,
    services: services,
    storage: storage,
  );
}

/// The real A1 form, read from the repo's `content/` folder.
CheckTest loadRealStageExam() {
  var dir = Directory.current;
  while (!File('${dir.path}/content/check/es/stage_exam_a1_form1.json')
      .existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repo root not found');
    dir = parent;
  }
  final raw = File('${dir.path}/content/check/es/stage_exam_a1_form1.json');
  return CheckTest.fromJson(
    jsonDecode(raw.readAsStringSync()) as Map<String, dynamic>,
  );
}

/// Points of [skill] in a result built from [session].
int pointsOf(CheckTest test, ExamSession session, CheckSkill skill) =>
    buildStageExamResult(
      test,
      session,
      Language.spanish,
      0,
    ).paperFor(skill).points.round();
