/// The level check's and the stage exam's content, read at the start and handed to `CheckModule`.
///
/// The files are `check/<language>/level_check_form1.json` and `check/<language>/stage_exam_a1_form1.json` in the split
/// content tree. No audio is fetched here: only those two JSON files. A paper whose recordings do not all exist yet is
/// left out ([playablePapersOnly]), so the level check's start screen shows "Coming soon" for it instead of a paper
/// that cannot be played. Anything that fails to load leaves its test out and never fails the app.
library;

import 'dart:async';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

/// The stages whose exam is loaded. Adding a stage whose exam content exists is one line here.
const List<CheckLevel> _examStages = [CheckLevel.a1];

/// What the app gives `CheckModule`.
class CheckContent {
  const CheckContent({
    this.levelCheck,
    this.soundTestClipId,
    this.stageExams = const {},
    this.stageExamSoundTestClipId,
  });

  /// No check content: the module shows its own "not ready" screens.
  const CheckContent.none() : this();

  final CheckTest? levelCheck;
  final String? soundTestClipId;
  final Map<CheckLevel, CheckTest> stageExams;
  final String? stageExamSoundTestClipId;
}

/// [test] with only the papers a learner can sit now, in their original order. A paper stays when none of the clips it
/// names is in [missingClipIds] and, if it needs the sound test, the sound test exists and is not missing.
CheckTest playablePapersOnly(
  CheckTest test, {
  required Set<String> missingClipIds,
  required String? soundTestClipId,
}) {
  final soundOk =
      soundTestClipId != null && !missingClipIds.contains(soundTestClipId);
  bool playable(CheckPaper paper) {
    if (paper.requiresAudioCheck && !soundOk) return false;
    for (final task in paper.tasks) {
      final ids = <String?>[
        task.clipId,
        for (final p in task.passages) p.clipId,
        for (final o in task.sharedOptions) o.clipId,
        for (final i in task.items) ...[
          i.clipId,
          for (final o in i.options) o.clipId,
        ],
      ];
      if (ids.any((id) => id != null && missingClipIds.contains(id))) {
        return false;
      }
    }
    return true;
  }

  return CheckTest(
    id: test.id,
    kind: test.kind,
    languageCode: test.languageCode,
    stage: test.stage,
    papers: [
      for (final paper in test.papers)
        if (playable(paper)) paper,
    ],
  );
}

/// Reads the level check and the stage exams of [languageCode] through [fetchSplit] (null: no split content, so no
/// check content). Each file is read on its own, in parallel, and a failure leaves only that one out.
Future<CheckContent> loadCheckContent(
  FetchText? fetchSplit,
  String languageCode,
) async {
  if (fetchSplit == null) return const CheckContent.none();
  final loader = LevelCheckLoader(fetchSplit, basePath: 'check');

  Future<(CheckTest, String?)?> attempt(
    Future<(CheckTest, String?, List<String>)> Function() read,
  ) async {
    try {
      final (test, sound, missing) = await read();
      final missingSet = missing.toSet();
      final filtered = playablePapersOnly(
        test,
        missingClipIds: missingSet,
        soundTestClipId: sound,
      );
      final soundOk = sound != null && !missingSet.contains(sound);
      return (filtered, soundOk ? sound : null);
    } catch (_) {
      return null;
    }
  }

  final level = attempt(() async {
    final r = await loader.load(languageCode);
    return (r.test, r.soundTestClipId, r.missingRecordedClipIds);
  });
  final exams = [
    for (final stage in _examStages)
      attempt(() async {
        final r = await loader.loadStageExam(languageCode, stage: stage);
        return (r.test, r.soundTestClipId, r.missingRecordedClipIds);
      }).then((v) => (stage, v)),
  ];
  final levelResult = await level;
  final examResults = await Future.wait(exams);
  final stageExams = <CheckLevel, CheckTest>{};
  String? examSound;
  for (final (stage, v) in examResults) {
    if (v == null) continue;
    stageExams[stage] = v.$1;
    examSound ??= v.$2;
  }
  return CheckContent(
    levelCheck: levelResult?.$1,
    soundTestClipId: levelResult?.$2,
    stageExams: stageExams,
    stageExamSoundTestClipId: examSound,
  );
}
