/// The level check's and the stage exam's content, read at the start and handed to `CheckModule`.
///
/// The files are `check/<language>/level_check_form1.json` and `check/<language>/stage_exam_a1_form1.json` in the split
/// content tree. No audio is fetched here: only those two JSON files (and their scripts and audio manifests). The metadata
/// of the recorded clips is kept ([CheckContent.clips]) so the app's clip player can play them, course clips first
/// ([courseThenCheckClips]). A paper whose recordings do not all exist yet is
/// left out ([playablePapersOnly]), so the level check's start screen shows "Coming soon" for it instead of a paper
/// that cannot be played. Anything that fails to load leaves its test out and never fails the app.
///
/// A test's scripts file is read when the loader reaches the optional files, never before the required test file: a
/// test whose required file is missing asks for nothing else. When the scripts say `"recorded": false`, that test's
/// audio manifest is not asked for (it is not there yet, and asking would log a failed request); otherwise the manifest
/// is read. A file is asked for once in a load.
library;

import 'dart:async';
import 'dart:convert';

import 'package:app/src/content.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart' show ClipLookup;

/// The stages whose exam is loaded. Adding a stage whose exam content exists is one line here.
const List<CheckLevel> _examStages = [CheckLevel.a1];

/// The languages with a level check and stage exams in `content/check/`; adding one is one line here. Any other
/// language gets no check content and no fetch under `check/`.
const Set<String> _checkLanguages = {'es'};

/// The form of the level check and of the stage exams that the app loads.
const String _form = 'form1';

/// The level check's audio manifest, in the language's check folder.
const String _levelManifestFile = 'audio_manifest.json';

/// The [stage] exam's own audio manifest, in the language's check folder.
String _examManifestFile(CheckLevel stage) =>
    'stage_exam_${stage.name}_${_form}_audio_manifest.json';

/// What the app gives `CheckModule`.
class CheckContent {
  const CheckContent({
    this.levelCheck,
    this.soundTestClipId,
    this.stageExams = const {},
    this.stageExamSoundTestClipId,
    this.clips = const {},
  });

  /// No check content: the module shows its own "not ready" screens.
  const CheckContent.none() : this();

  final CheckTest? levelCheck;
  final String? soundTestClipId;
  final Map<CheckLevel, CheckTest> stageExams;
  final String? stageExamSoundTestClipId;

  /// The playable recorded clips of the kept tests, by clip id, their urls relative to the content base.
  final Map<String, ClipInfo> clips;

  /// The playable recorded clip [id], or null.
  ClipInfo? clip(String id) => clips[id];
}

/// The app's clip lookup: the course's clip first, then the level check's and stage exams' recorded clips.
ClipLookup courseThenCheckClips(ClipLookup course, CheckContent check) =>
    (id) => course(id) ?? check.clip(id);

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
  if (fetchSplit == null || !_checkLanguages.contains(languageCode)) {
    return const CheckContent.none();
  }
  final asked = <String, Future<String>>{};
  Future<String> once(String path) =>
      asked[path] ??= Future<String>.sync(() => fetchSplit(path));

  // The loader for one test: when it asks for [manifestFile], that file counts
  // as absent, unasked, if [scriptsFile] says the test is not recorded.
  LevelCheckLoader loaderFor(String scriptsFile, String manifestFile) {
    final manifestPath = 'check/$languageCode/$manifestFile';
    return LevelCheckLoader((path) async {
      if (path != manifestPath) return once(path);
      var unrecorded = false;
      try {
        final scripts = jsonDecode(
          await once('check/$languageCode/$scriptsFile'),
        );
        unrecorded = scripts is Map && scripts['recorded'] == false;
      } catch (_) {
        // no readable scripts file: the manifest is asked for
      }
      if (unrecorded) throw StateError('$path is not recorded');
      return once(path);
    }, basePath: 'check');
  }

  Future<(CheckTest, String?, Map<String, ClipInfo>)?> attempt(
    Future<(CheckTest, String?, List<String>, Map<String, CheckAudioClip>)>
    Function()
    read,
  ) async {
    try {
      final (test, sound, missing, audio) = await read();
      final missingSet = missing.toSet();
      final filtered = playablePapersOnly(
        test,
        missingClipIds: missingSet,
        soundTestClipId: sound,
      );
      final soundOk = sound != null && !missingSet.contains(sound);
      final playable = <String, ClipInfo>{};
      for (final clip in audio.values) {
        final info = clip.toClipInfo(
          urlPrefix: checkClipUrlPrefix(languageCode),
        );
        if (info != null) playable[clip.clipId] = info;
      }
      return (filtered, soundOk ? sound : null, playable);
    } catch (_) {
      return null;
    }
  }

  final level = attempt(() async {
    final loader = loaderFor(
      'level_check_${_form}_scripts.json',
      _levelManifestFile,
    );
    final r = await loader.load(
      languageCode,
      form: _form,
      audioManifestFile: _levelManifestFile,
    );
    return (r.test, r.soundTestClipId, r.missingRecordedClipIds, r.clips);
  });
  final exams = [
    for (final stage in _examStages)
      attempt(() async {
        final manifestFile = _examManifestFile(stage);
        final loader = loaderFor(
          'stage_exam_${stage.name}_${_form}_scripts.json',
          manifestFile,
        );
        final r = await loader.loadStageExam(
          languageCode,
          stage: stage,
          form: _form,
          audioManifestFile: manifestFile,
        );
        return (r.test, r.soundTestClipId, r.missingRecordedClipIds, r.clips);
      }).then((v) => (stage, v)),
  ];
  final levelResult = await level;
  final examResults = await Future.wait(exams);
  final stageExams = <CheckLevel, CheckTest>{};
  final clips = <String, ClipInfo>{...?levelResult?.$3};
  String? examSound;
  for (final (stage, v) in examResults) {
    if (v == null) continue;
    stageExams[stage] = v.$1;
    examSound ??= v.$2;
    for (final e in v.$3.entries) {
      clips.putIfAbsent(e.key, () => e.value);
    }
  }
  return CheckContent(
    levelCheck: levelResult?.$1,
    soundTestClipId: levelResult?.$2,
    stageExams: stageExams,
    stageExamSoundTestClipId: examSound,
    clips: clips,
  );
}
