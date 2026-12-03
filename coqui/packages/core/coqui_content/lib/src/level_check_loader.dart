import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:coqui_content/src/content_catalog.dart';
import 'package:coqui_content/src/split_story.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

bool _isClipPlayable(CheckAudioClip? clip) =>
    clip != null &&
    clip.isRecorded &&
    clip.audioPath != null &&
    clip.audioPath!.trim().isNotEmpty &&
    clip.endMs != null &&
    clip.endMs! > clip.startMs;

/// Whether nothing is missing, every required clip is playable and, when [needsSoundTest], the sound test is too.
bool _allClipsPlayable({
  required List<String> missingRecordedClipIds,
  required List<String> requiredClipIds,
  required Map<String, CheckAudioClip> clips,
  required bool needsSoundTest,
  required String? soundTestClipId,
}) {
  if (missingRecordedClipIds.isNotEmpty) {
    return false;
  }
  for (final clipId in requiredClipIds) {
    if (!_isClipPlayable(clips[clipId])) {
      return false;
    }
  }
  if (needsSoundTest &&
      (soundTestClipId == null || !_isClipPlayable(clips[soundTestClipId]))) {
    return false;
  }
  return true;
}

const _deepEq = DeepCollectionEquality();

Map<String, Object?> _freezeMap(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final e in source.entries) e.key: _freezeValue(e.value),
    });

Object? _freezeValue(Object? value) => switch (value) {
  Map<String, Object?> m => _freezeMap(m),
  Map m => Map.unmodifiable({
    for (final e in m.entries) e.key: _freezeValue(e.value),
  }),
  List l => List.unmodifiable([for (final v in l) _freezeValue(v)]),
  Set s => Set.unmodifiable({for (final v in s) _freezeValue(v)}),
  _ => value,
};

/// A single schema or semantic validation failure found while loading a level check or stage exam.
final class LevelCheckValidationIssue {
  /// Creates an immutable validation issue.
  const LevelCheckValidationIssue({
    required this.code,
    required this.path,
    required this.message,
  });

  final String code;
  final String path;
  final String message;

  @override
  bool operator ==(Object other) =>
      other is LevelCheckValidationIssue &&
      other.code == code &&
      other.path == path &&
      other.message == message;

  @override
  int get hashCode =>
      Object.hash(LevelCheckValidationIssue, code, path, message);

  @override
  String toString() => '[$code] $path: $message';
}

/// Exception thrown by [LevelCheckLoader.load] and [LevelCheckLoader.loadStageExam] when a level check or
/// stage exam fails loading or validation.
final class LevelCheckValidationException implements FormatException {
  /// Creates an immutable validation exception for [languageCode].
  LevelCheckValidationException(
    this.languageCode,
    List<LevelCheckValidationIssue> issues,
  ) : issues = List.unmodifiable(issues);

  final String languageCode;
  final List<LevelCheckValidationIssue> issues;

  @override
  String get message => issues.map((i) => i.toString()).join('; ');

  @override
  Object? get source => languageCode;

  @override
  int? get offset => null;

  @override
  String toString() => 'LevelCheckValidationException($languageCode): $message';
}

/// An immutable audio clip entry resolved from level check scripts and/or an audio manifest.
final class CheckAudioClip {
  /// Creates an immutable level check audio clip descriptor.
  CheckAudioClip({
    required this.clipId,
    this.taskId,
    this.level,
    this.title,
    this.speakerId,
    this.voiceId,
    this.spokenText,
    this.estimatedDurationSeconds,
    this.audioPath,
    this.startMs = 0,
    this.endMs,
    this.isRecorded = false,
    this.isSoundTest = false,
    Map<String, Object?> metadata = const {},
  }) : metadata = _freezeMap(metadata) {
    final dur = estimatedDurationSeconds;
    if (dur != null && dur < 0) {
      throw RangeError.value(
        dur,
        'estimatedDurationSeconds',
        'Must be non-negative.',
      );
    }
    if (startMs < 0) {
      throw RangeError.value(startMs, 'startMs', 'Must be non-negative.');
    }
    final end = endMs;
    if (end != null && end < startMs) {
      throw ArgumentError.value(
        end,
        'endMs',
        'Must be greater than or equal to startMs ($startMs).',
      );
    }
  }

  final String clipId;
  final String? taskId;
  final String? level;
  final String? title;
  final String? speakerId;
  final String? voiceId;
  final String? spokenText;
  final int? estimatedDurationSeconds;
  final String? audioPath;
  final int startMs;
  final int? endMs;
  final bool isRecorded;
  final bool isSoundTest;
  final Map<String, Object?> metadata;

  /// Converts this clip to a playable [ClipInfo], or `null` when not ready for playback.
  ClipInfo? toClipInfo({String urlPrefix = ''}) {
    final path = audioPath;
    final end = endMs;
    if (!isRecorded ||
        path == null ||
        path.trim().isEmpty ||
        end == null ||
        end <= startMs) {
      return null;
    }
    final String url;
    if (urlPrefix.isEmpty) {
      url = path;
    } else {
      final cleanPrefix = urlPrefix.replaceAll(RegExp(r'/+$'), '');
      final cleanPath = path.replaceAll(RegExp(r'^/+'), '');
      url = cleanPrefix.isEmpty ? cleanPath : '$cleanPrefix/$cleanPath';
    }
    return ClipInfo(
      id: clipId,
      who: speakerId ?? '',
      text: spokenText ?? '',
      startMs: startMs,
      endMs: end,
      url: url,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CheckAudioClip &&
      other.clipId == clipId &&
      other.taskId == taskId &&
      other.level == level &&
      other.title == title &&
      other.speakerId == speakerId &&
      other.voiceId == voiceId &&
      other.spokenText == spokenText &&
      other.estimatedDurationSeconds == estimatedDurationSeconds &&
      other.audioPath == audioPath &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.isRecorded == isRecorded &&
      other.isSoundTest == isSoundTest &&
      _deepEq.equals(other.metadata, metadata);

  @override
  int get hashCode => Object.hash(
    CheckAudioClip,
    clipId,
    taskId,
    level,
    title,
    speakerId,
    voiceId,
    spokenText,
    estimatedDurationSeconds,
    audioPath,
    startMs,
    endMs,
    isRecorded,
    isSoundTest,
    _deepEq.hash(metadata),
  );

  @override
  String toString() => 'CheckAudioClip($clipId, recorded: $isRecorded)';
}

/// A validated, immutable level check test along with its resolved listening clips.
final class LoadedLevelCheck {
  /// Creates an immutable loaded level check bundle.
  LoadedLevelCheck({
    required this.languageCode,
    required this.form,
    this.dialect,
    required this.test,
    this.soundTestClipId,
    Map<String, CheckAudioClip> clips = const {},
    List<String> requiredClipIds = const [],
    List<String> missingRecordedClipIds = const [],
  }) : clips = Map.unmodifiable(clips),
       requiredClipIds = List.unmodifiable(requiredClipIds),
       missingRecordedClipIds = List.unmodifiable(missingRecordedClipIds);

  final String languageCode;
  final String form;
  final String? dialect;
  final CheckTest test;
  final String? soundTestClipId;
  final Map<String, CheckAudioClip> clips;
  final List<String> requiredClipIds;
  final List<String> missingRecordedClipIds;

  /// Whether every required listening clip (including any required sound test) is recorded and playable.
  bool get allListeningAudioRecorded => _allClipsPlayable(
    missingRecordedClipIds: missingRecordedClipIds,
    requiredClipIds: requiredClipIds,
    clips: clips,
    needsSoundTest:
        test.paperFor(CheckSkill.listening)?.requiresAudioCheck == true,
    soundTestClipId: soundTestClipId,
  );

  /// Returns the [CheckAudioClip] for [clipId], or `null` if unknown.
  CheckAudioClip? clip(String clipId) => clips[clipId];

  /// Returns the playable [ClipInfo] for [clipId], or `null` if missing or unrecorded.
  ClipInfo? clipInfo(String clipId, {String urlPrefix = ''}) =>
      clips[clipId]?.toClipInfo(urlPrefix: urlPrefix);

  @override
  bool operator ==(Object other) =>
      other is LoadedLevelCheck &&
      other.languageCode == languageCode &&
      other.form == form &&
      other.dialect == dialect &&
      other.test == test &&
      other.soundTestClipId == soundTestClipId &&
      _deepEq.equals(other.clips, clips) &&
      _deepEq.equals(other.requiredClipIds, requiredClipIds) &&
      _deepEq.equals(other.missingRecordedClipIds, missingRecordedClipIds);

  @override
  int get hashCode => Object.hash(
    LoadedLevelCheck,
    languageCode,
    form,
    dialect,
    test,
    soundTestClipId,
    _deepEq.hash(clips),
    _deepEq.hash(requiredClipIds),
    _deepEq.hash(missingRecordedClipIds),
  );

  @override
  String toString() =>
      'LoadedLevelCheck($languageCode/$form, ${test.id}, clips: ${clips.length})';
}

/// A validated, immutable stage exam along with its resolved audio clips and picture paths.
final class LoadedStageExam {
  /// Creates an immutable loaded stage exam bundle.
  LoadedStageExam({
    required this.languageCode,
    required this.stage,
    required this.form,
    this.dialect,
    required this.test,
    this.soundTestClipId,
    Map<String, CheckAudioClip> clips = const {},
    List<String> requiredClipIds = const [],
    List<String> missingRecordedClipIds = const [],
    Map<String, String> picturePaths = const {},
  }) : clips = Map.unmodifiable(clips),
       requiredClipIds = List.unmodifiable(requiredClipIds),
       missingRecordedClipIds = List.unmodifiable(missingRecordedClipIds),
       picturePaths = Map.unmodifiable(picturePaths);

  final String languageCode;
  final CheckLevel stage;
  final String form;
  final String? dialect;
  final CheckTest test;
  final String? soundTestClipId;
  final Map<String, CheckAudioClip> clips;
  final List<String> requiredClipIds;
  final List<String> missingRecordedClipIds;

  /// Each authored picture path (`word_assets/<slug>.png`) to its path relative to `historia/`.
  final Map<String, String> picturePaths;

  /// Whether every required clip (including any required sound test) is recorded and playable.
  bool get allAudioRecorded => _allClipsPlayable(
    missingRecordedClipIds: missingRecordedClipIds,
    requiredClipIds: requiredClipIds,
    clips: clips,
    needsSoundTest: test.papers.any((p) => p.requiresAudioCheck),
    soundTestClipId: soundTestClipId,
  );

  /// Returns the [CheckAudioClip] for [clipId], or `null` if unknown.
  CheckAudioClip? clip(String clipId) => clips[clipId];

  /// Returns the playable [ClipInfo] for [clipId], or `null` if missing or unrecorded.
  ClipInfo? clipInfo(String clipId, {String urlPrefix = ''}) =>
      clips[clipId]?.toClipInfo(urlPrefix: urlPrefix);

  /// Returns the path relative to `historia/` for an authored [picture], or `null` if null or unknown.
  String? picturePath(String? picture) =>
      picture == null ? null : picturePaths[picture];

  @override
  bool operator ==(Object other) =>
      other is LoadedStageExam &&
      other.languageCode == languageCode &&
      other.stage == stage &&
      other.form == form &&
      other.dialect == dialect &&
      other.test == test &&
      other.soundTestClipId == soundTestClipId &&
      _deepEq.equals(other.clips, clips) &&
      _deepEq.equals(other.requiredClipIds, requiredClipIds) &&
      _deepEq.equals(other.missingRecordedClipIds, missingRecordedClipIds) &&
      _deepEq.equals(other.picturePaths, picturePaths);

  @override
  int get hashCode => Object.hash(
    LoadedStageExam,
    languageCode,
    stage,
    form,
    dialect,
    test,
    soundTestClipId,
    _deepEq.hash(clips),
    _deepEq.hash(requiredClipIds),
    _deepEq.hash(missingRecordedClipIds),
    _deepEq.hash(picturePaths),
  );

  @override
  String toString() =>
      'LoadedStageExam($languageCode/${stage.name}/$form, ${test.id}, clips: ${clips.length})';
}

/// What [LevelCheckLoader._loadCheck] resolves, before it becomes a public bundle.
final class _LoadedCheck {
  const _LoadedCheck({
    required this.dialect,
    required this.test,
    required this.soundTestClipId,
    required this.clips,
    required this.requiredClipIds,
    required this.missingRecordedClipIds,
    required this.picturePaths,
  });

  final String? dialect;
  final CheckTest test;
  final String? soundTestClipId;
  final Map<String, CheckAudioClip> clips;
  final List<String> requiredClipIds;
  final List<String> missingRecordedClipIds;
  final Map<String, String> picturePaths;
}

/// Loads and validates a level check (`level_check_<form>.json`), optional listening
/// scripts (`level_check_<form>_scripts.json`), and an optional audio manifest; also a stage exam.
final class LevelCheckLoader {
  /// Creates a [LevelCheckLoader] backed by [_fetch] and an optional [basePath].
  const LevelCheckLoader(this._fetch, {this.basePath = ''});

  final FetchText _fetch;
  final String basePath;

  String _joinPath(String languageCode, String relativePath) {
    final prefix = basePath.replaceAll(RegExp(r'^/+|/+$'), '');
    return prefix.isEmpty
        ? '$languageCode/$relativePath'
        : '$prefix/$languageCode/$relativePath';
  }

  /// Loads and validates the level check for [languageCode] and [form].
  Future<LoadedLevelCheck> load(
    String languageCode, {
    String form = 'form1',
    String audioManifestFile = 'audio_manifest.json',
  }) async {
    final r = await _loadCheck(
      languageCode,
      form: form,
      stem: 'level_check_$form',
      label: 'Level check',
      expectedKind: CheckKind.levelCheck,
      expectedStage: null,
      audioManifestFile: audioManifestFile,
      needsSoundTest: (test) =>
          test.paperFor(CheckSkill.listening)?.requiresAudioCheck == true,
      withPictures: false,
    );
    return LoadedLevelCheck(
      languageCode: languageCode,
      form: form,
      dialect: r.dialect,
      test: r.test,
      soundTestClipId: r.soundTestClipId,
      clips: r.clips,
      requiredClipIds: r.requiredClipIds,
      missingRecordedClipIds: r.missingRecordedClipIds,
    );
  }

  /// Loads and validates the [stage] exam for [languageCode] and [form].
  ///
  /// The default manifest is the exam's own (`stage_exam_<stage>_<form>_audio_manifest.json`), never the level
  /// check's `audio_manifest.json`: that one carries the level check's test id and would fail the exam with
  /// `test_id_mismatch` once the level check is recorded.
  Future<LoadedStageExam> loadStageExam(
    String languageCode, {
    CheckLevel stage = CheckLevel.a1,
    String form = 'form1',
    String? audioManifestFile,
  }) async {
    final r = await _loadCheck(
      languageCode,
      form: form,
      stem: 'stage_exam_${stage.name}_$form',
      label: 'Stage exam',
      expectedKind: CheckKind.stageExam,
      expectedStage: stage,
      audioManifestFile: audioManifestFile,
      needsSoundTest: (test) => test.papers.any((p) => p.requiresAudioCheck),
      withPictures: true,
    );
    return LoadedStageExam(
      languageCode: languageCode,
      stage: stage,
      form: form,
      dialect: r.dialect,
      test: r.test,
      soundTestClipId: r.soundTestClipId,
      clips: r.clips,
      requiredClipIds: r.requiredClipIds,
      missingRecordedClipIds: r.missingRecordedClipIds,
      picturePaths: r.picturePaths,
    );
  }

  Future<_LoadedCheck> _loadCheck(
    String languageCode, {
    required String form,
    required String stem,
    required String label,
    required CheckKind expectedKind,
    required CheckLevel? expectedStage,
    required String? audioManifestFile,
    required bool Function(CheckTest) needsSoundTest,
    required bool withPictures,
  }) async {
    final issues = <LevelCheckValidationIssue>[];

    if (!isSafeSegment(languageCode)) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_language_code',
          path: 'languageCode',
          message: 'Unsafe or empty language code "$languageCode".',
        ),
      );
    }
    if (!isSafeSegment(form)) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_form',
          path: 'form',
          message: 'Unsafe or empty form "$form".',
        ),
      );
    }
    if (audioManifestFile != null && !_isSafeRelativePath(audioManifestFile)) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_audio_manifest_file',
          path: 'audioManifestFile',
          message: 'Unsafe or empty audio manifest path "$audioManifestFile".',
        ),
      );
    }
    if (issues.isNotEmpty) {
      throw LevelCheckValidationException(languageCode, issues);
    }

    final testPath = _joinPath(languageCode, '$stem.json');
    final String rawTestText;
    try {
      rawTestText = await _fetch(testPath);
    } catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'missing_file',
          path: testPath,
          message: 'Missing required file "$testPath": $error',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    }

    final Object? decodedTest;
    try {
      decodedTest = jsonDecode(rawTestText);
    } on FormatException catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_json',
          path: testPath,
          message: 'Malformed JSON in "$testPath": ${error.message}',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    }

    if (decodedTest is! Map) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_json',
          path: testPath,
          message: '$label file "$testPath" must decode to a JSON object.',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    }

    final CheckTest test;
    try {
      test = CheckTest.fromJson(_dynamicKeyMap(decodedTest));
    } on FormatException catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_test',
          path: testPath,
          message: 'Invalid CheckTest in "$testPath": ${error.message}',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    } on ArgumentError catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_test',
          path: testPath,
          message: 'Invalid CheckTest in "$testPath": $error',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    } on TypeError catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_test',
          path: testPath,
          message: 'Invalid CheckTest type in "$testPath": $error',
        ),
      );
      throw LevelCheckValidationException(languageCode, issues);
    }

    if (test.kind != expectedKind) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_kind',
          path: '$testPath.kind',
          message:
              'Expected CheckKind.${expectedKind.name}, got CheckKind.${test.kind.name}.',
        ),
      );
    }
    if (test.stage != expectedStage) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_stage',
          path: '$testPath.stage',
          message: expectedStage == null
              ? 'Level check stage must be null, got "${test.stage!.name}".'
              : 'Stage exam stage must be "${expectedStage.name}", got ${test.stage == null ? 'none' : '"${test.stage!.name}"'}.',
        ),
      );
    }
    if (test.languageCode != languageCode) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'language_mismatch',
          path: '$testPath.languageCode',
          message:
              'Test languageCode "${test.languageCode}" does not match "$languageCode".',
        ),
      );
    }

    final taskById = <String, CheckTask>{};
    final owningTaskIdByClipId = <String, String>{};
    final referencedClipIds = <String>[];
    final seenReferencedClips = <String>{};
    final seenPaperIds = <String>{};

    void recordClipRef(String? clipId, String taskId, String path) {
      if (clipId == null) return;
      if (clipId.trim().isEmpty) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_clip_id',
            path: path,
            message: 'Referenced clipId must not be empty or whitespace.',
          ),
        );
        return;
      }
      if (seenReferencedClips.add(clipId)) {
        referencedClipIds.add(clipId);
      }
      owningTaskIdByClipId.putIfAbsent(clipId, () => taskId);
    }

    for (var pIdx = 0; pIdx < test.papers.length; pIdx++) {
      final paper = test.papers[pIdx];
      final paperPath = '$testPath.papers[$pIdx]';
      if (!seenPaperIds.add(paper.id)) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'duplicate_id',
            path: '$paperPath.id',
            message: 'Duplicate paper id "${paper.id}".',
          ),
        );
      }
      final seenTaskIds = <String>{};
      for (var tIdx = 0; tIdx < paper.tasks.length; tIdx++) {
        final task = paper.tasks[tIdx];
        final taskPath = '$paperPath.tasks[$tIdx]';
        if (!seenTaskIds.add(task.id)) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'duplicate_id',
              path: '$taskPath.id',
              message: 'Duplicate task id "${task.id}" in paper "${paper.id}".',
            ),
          );
        }
        taskById.putIfAbsent(task.id, () => task);
        recordClipRef(task.clipId, task.id, '$taskPath.clipId');

        for (var gIdx = 0; gIdx < task.passages.length; gIdx++) {
          final passage = task.passages[gIdx];
          recordClipRef(
            passage.clipId,
            task.id,
            '$taskPath.passages[$gIdx].clipId',
          );
        }
        for (var oIdx = 0; oIdx < task.sharedOptions.length; oIdx++) {
          final option = task.sharedOptions[oIdx];
          recordClipRef(
            option.clipId,
            task.id,
            '$taskPath.sharedOptions[$oIdx].clipId',
          );
        }

        final seenItemIds = <String>{};
        for (var iIdx = 0; iIdx < task.items.length; iIdx++) {
          final item = task.items[iIdx];
          final itemPath = '$taskPath.items[$iIdx]';
          if (!seenItemIds.add(item.id)) {
            issues.add(
              LevelCheckValidationIssue(
                code: 'duplicate_id',
                path: '$itemPath.id',
                message: 'Duplicate item id "${item.id}" in task "${task.id}".',
              ),
            );
          }
          recordClipRef(item.clipId, task.id, '$itemPath.clipId');
          for (var oIdx = 0; oIdx < item.options.length; oIdx++) {
            final option = item.options[oIdx];
            recordClipRef(
              option.clipId,
              task.id,
              '$itemPath.options[$oIdx].clipId',
            );
          }
        }
      }
    }

    final scriptsPath = _joinPath(languageCode, '${stem}_scripts.json');
    final manifestPath = _joinPath(
      languageCode,
      audioManifestFile ?? '${stem}_audio_manifest.json',
    );

    final scriptsFuture = _fetchOptionalText(scriptsPath)..ignore();
    final manifestFuture = _fetchOptionalText(manifestPath)..ignore();

    final rawScriptsText = await scriptsFuture;
    final rawManifestText = await manifestFuture;

    final Object? decodedScripts = rawScriptsText == null
        ? null
        : _decodeOptionalJson(rawScriptsText, scriptsPath, issues);
    final Object? decodedManifest = rawManifestText == null
        ? null
        : _decodeOptionalJson(rawManifestText, manifestPath, issues);

    final parsedScripts = decodedScripts == null
        ? null
        : _parseScripts(
            decodedScripts,
            scriptsPath: scriptsPath,
            expectedTestId: test.id,
            expectedLanguageCode: languageCode,
            taskById: taskById,
            issues: issues,
          );

    final parsedManifest = decodedManifest == null
        ? null
        : _parseAudioManifest(
            decodedManifest,
            manifestPath: manifestPath,
            expectedTestId: test.id,
            expectedLanguageCode: languageCode,
            taskById: taskById,
            issues: issues,
          );

    final scriptsPresent = rawScriptsText != null;
    final manifestPresent = rawManifestText != null;

    final mergedClips = <String, CheckAudioClip>{};
    if (parsedScripts != null) {
      mergedClips.addAll(parsedScripts.clips);
    }
    if (parsedManifest != null) {
      for (final entry in parsedManifest.clips.entries) {
        final clipId = entry.key;
        final mClip = entry.value;
        final sClip = mergedClips[clipId];
        final effectiveTaskId = mClip.taskId ?? sClip?.taskId;
        final effectiveLevel = mClip.level ?? sClip?.level;
        final effectiveIsSoundTest =
            mClip.isSoundTest ??
            sClip?.isSoundTest ??
            _inferSoundTest(
              clipId: clipId,
              level: effectiveLevel,
              taskId: effectiveTaskId,
            );
        mergedClips[clipId] = CheckAudioClip(
          clipId: clipId,
          taskId: effectiveTaskId,
          level: effectiveLevel,
          title: mClip.title ?? sClip?.title,
          speakerId: mClip.speakerId ?? sClip?.speakerId,
          voiceId: mClip.voiceId,
          spokenText: mClip.spokenText ?? sClip?.spokenText,
          estimatedDurationSeconds:
              mClip.estimatedDurationSeconds ?? sClip?.estimatedDurationSeconds,
          audioPath: mClip.audioPath,
          startMs: mClip.startMs,
          endMs: mClip.endMs,
          isRecorded: mClip.isRecorded,
          isSoundTest: effectiveIsSoundTest,
          metadata: mClip.metadata,
        );
      }
    }

    if (!scriptsPresent && !manifestPresent) {
      for (final clipId in referencedClipIds) {
        mergedClips[clipId] = CheckAudioClip(
          clipId: clipId,
          taskId: owningTaskIdByClipId[clipId],
          isRecorded: false,
        );
      }
    } else if ((!scriptsPresent || parsedScripts != null) &&
        (!manifestPresent || parsedManifest != null)) {
      for (final clipId in referencedClipIds) {
        if (!mergedClips.containsKey(clipId)) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'missing_listening_clip',
              path: testPath,
              message:
                  'Referenced listening clip "$clipId" was not found in scripts or audio manifest.',
            ),
          );
        }
      }
    }

    final soundTestClips = [
      for (final clip in mergedClips.values)
        if (clip.isSoundTest) clip,
    ];
    String? soundTestClipId;
    if (soundTestClips.length > 1) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'duplicate_sound_test',
          path: manifestPresent ? manifestPath : scriptsPath,
          message:
              'Multiple sound test clips found: ${soundTestClips.map((c) => c.clipId).join(', ')}.',
        ),
      );
    } else if (soundTestClips.length == 1) {
      soundTestClipId = soundTestClips.first.clipId;
    }

    final requiredClipIds = <String>[];
    final seenRequired = <String>{};
    if (needsSoundTest(test) &&
        soundTestClipId != null &&
        seenRequired.add(soundTestClipId)) {
      requiredClipIds.add(soundTestClipId);
    }
    for (final clipId in referencedClipIds) {
      if (seenRequired.add(clipId)) {
        requiredClipIds.add(clipId);
      }
    }

    final missingRecordedClipIds = <String>[
      for (final clipId in requiredClipIds)
        if (!_isClipPlayable(mergedClips[clipId])) clipId,
    ];

    final picturePaths = withPictures
        ? _collectPictures(test, testPath, issues)
        : const <String, String>{};

    if (issues.isNotEmpty) {
      throw LevelCheckValidationException(languageCode, issues);
    }

    return _LoadedCheck(
      dialect: parsedManifest?.dialect ?? parsedScripts?.dialect,
      test: test,
      soundTestClipId: soundTestClipId,
      clips: mergedClips,
      requiredClipIds: requiredClipIds,
      missingRecordedClipIds: missingRecordedClipIds,
      picturePaths: picturePaths,
    );
  }

  /// Checks every picture in document order and maps each valid one to its path relative to `historia/`.
  Map<String, String> _collectPictures(
    CheckTest test,
    String testPath,
    List<LevelCheckValidationIssue> issues,
  ) {
    final paths = <String, String>{};
    void visit(String? picture, String path) {
      if (picture == null) return;
      if (picture != picture.trim() ||
          !WordPictureEntry.isValidAssetPath(picture)) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_picture_path',
            path: path,
            message:
                'Picture "$picture" must be a dedicated word asset path (word_assets/<slug>.png).',
          ),
        );
        return;
      }
      paths[picture] = 'libros/$picture';
    }

    for (var pIdx = 0; pIdx < test.papers.length; pIdx++) {
      final paper = test.papers[pIdx];
      for (var tIdx = 0; tIdx < paper.tasks.length; tIdx++) {
        final task = paper.tasks[tIdx];
        final taskPath = '$testPath.papers[$pIdx].tasks[$tIdx]';
        for (var gIdx = 0; gIdx < task.passages.length; gIdx++) {
          visit(
            task.passages[gIdx].picture,
            '$taskPath.passages[$gIdx].picture',
          );
        }
        for (var oIdx = 0; oIdx < task.sharedOptions.length; oIdx++) {
          visit(
            task.sharedOptions[oIdx].picture,
            '$taskPath.sharedOptions[$oIdx].picture',
          );
        }
        for (var iIdx = 0; iIdx < task.items.length; iIdx++) {
          final item = task.items[iIdx];
          final itemPath = '$taskPath.items[$iIdx]';
          visit(item.picture, '$itemPath.picture');
          for (var oIdx = 0; oIdx < item.options.length; oIdx++) {
            visit(
              item.options[oIdx].picture,
              '$itemPath.options[$oIdx].picture',
            );
          }
        }
      }
    }
    return paths;
  }

  Future<String?> _fetchOptionalText(String path) async {
    try {
      return await _fetch(path);
    } catch (_) {
      return null;
    }
  }

  Object? _decodeOptionalJson(
    String text,
    String path,
    List<LevelCheckValidationIssue> issues,
  ) {
    try {
      final decoded = jsonDecode(text);
      if (decoded == null) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_json',
            path: path,
            message: 'JSON file "$path" must not be null.',
          ),
        );
        return null;
      }
      return decoded;
    } on FormatException catch (error) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_json',
          path: path,
          message: 'Malformed JSON in "$path": ${error.message}',
        ),
      );
      return null;
    }
  }

  _ParsedScripts? _parseScripts(
    Object decoded, {
    required String scriptsPath,
    required String expectedTestId,
    required String expectedLanguageCode,
    required Map<String, CheckTask> taskById,
    required List<LevelCheckValidationIssue> issues,
  }) {
    if (decoded is! Map) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_scripts',
          path: scriptsPath,
          message: 'Scripts file "$scriptsPath" must decode to a JSON object.',
        ),
      );
      return null;
    }
    final raw = _stringKeyMap(decoded);

    final rawTestId = raw['testId'];
    if (rawTestId != null) {
      if (rawTestId is! String) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_scripts',
            path: '$scriptsPath.testId',
            message: 'Scripts "testId" must be a string when present.',
          ),
        );
      } else if (rawTestId != expectedTestId) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'test_id_mismatch',
            path: '$scriptsPath.testId',
            message:
                'Scripts testId "$rawTestId" does not match "$expectedTestId".',
          ),
        );
      }
    }

    final rawLang = raw['languageCode'];
    if (rawLang != null) {
      if (rawLang is! String) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_scripts',
            path: '$scriptsPath.languageCode',
            message: 'Scripts "languageCode" must be a string when present.',
          ),
        );
      } else if (rawLang != expectedLanguageCode) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'language_mismatch',
            path: '$scriptsPath.languageCode',
            message:
                'Scripts languageCode "$rawLang" does not match "$expectedLanguageCode".',
          ),
        );
      }
    }

    String? dialect;
    final rawDialect = raw['dialect'];
    if (rawDialect != null) {
      if (rawDialect is! String) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_scripts',
            path: '$scriptsPath.dialect',
            message: 'Scripts "dialect" must be a string when present.',
          ),
        );
      } else {
        dialect = rawDialect;
      }
    }

    var fileRecorded = false;
    final rawRecorded = raw['recorded'];
    if (rawRecorded != null) {
      if (rawRecorded is! bool) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_scripts',
            path: '$scriptsPath.recorded',
            message: 'Scripts "recorded" must be a boolean when present.',
          ),
        );
      } else {
        fileRecorded = rawRecorded;
      }
    }

    final rawClips = raw['clips'];
    final entries =
        <(String path, String? keyClipId, Map<String, Object?> map)>[];
    if (rawClips is List) {
      for (var i = 0; i < rawClips.length; i++) {
        final elem = rawClips[i];
        final elemPath = '$scriptsPath.clips[$i]';
        if (elem is! Map) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_scripts',
              path: elemPath,
              message: 'Scripts clip entry must be a JSON object.',
            ),
          );
          continue;
        }
        entries.add((elemPath, null, _stringKeyMap(elem)));
      }
    } else if (rawClips is Map) {
      for (final kv in rawClips.entries) {
        final key = kv.key.toString();
        final elemPath = '$scriptsPath.clips.$key';
        if (key.trim().isEmpty) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_scripts',
              path: elemPath,
              message: 'Scripts clip key must be non-empty.',
            ),
          );
          continue;
        }
        if (kv.value is! Map) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_scripts',
              path: elemPath,
              message: 'Scripts clip entry "$key" must be a JSON object.',
            ),
          );
          continue;
        }
        entries.add((elemPath, key, _stringKeyMap(kv.value as Map)));
      }
    } else {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_scripts',
          path: '$scriptsPath.clips',
          message: 'Scripts "clips" must be a JSON array or object.',
        ),
      );
      return null;
    }

    final clips = <String, CheckAudioClip>{};
    for (final (entryPath, keyClipId, entry) in entries) {
      final issueCountBefore = issues.length;

      final rawClipId = entry['clipId'];
      final String? clipId;
      if (keyClipId != null) {
        if (rawClipId != null && rawClipId != keyClipId) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_scripts',
              path: '$entryPath.clipId',
              message:
                  'Scripts clipId "$rawClipId" does not match key "$keyClipId".',
            ),
          );
          clipId = null;
        } else {
          clipId = keyClipId;
        }
      } else if (rawClipId is! String || rawClipId.trim().isEmpty) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_scripts',
            path: '$entryPath.clipId',
            message: 'Scripts clip entry must have a non-empty string clipId.',
          ),
        );
        clipId = null;
      } else {
        clipId = rawClipId;
      }

      if (clipId != null && clips.containsKey(clipId)) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'duplicate_id',
            path: '$entryPath.clipId',
            message: 'Duplicate clipId "$clipId" in "$scriptsPath".',
          ),
        );
      }

      final taskId = _optionalString(
        entry['taskId'],
        '$entryPath.taskId',
        'invalid_scripts',
        issues,
      );
      if (taskId != null && clipId != null) {
        _validateTaskReference(
          taskId: taskId,
          clipId: clipId,
          path: '$entryPath.taskId',
          taskById: taskById,
          issues: issues,
        );
      }

      final level = _optionalString(
        entry['level'],
        '$entryPath.level',
        'invalid_scripts',
        issues,
      );
      final title = _optionalString(
        entry['title'],
        '$entryPath.title',
        'invalid_scripts',
        issues,
      );
      final spokenText = _optionalString(
        entry['spokenText'],
        '$entryPath.spokenText',
        'invalid_scripts',
        issues,
      );
      final estimatedDurationSeconds = _optionalNonNegativeInt(
        entry['estimatedDurationSeconds'],
        '$entryPath.estimatedDurationSeconds',
        'invalid_scripts',
        issues,
      );

      var speakerId = _optionalString(
        entry['speakerId'],
        '$entryPath.speakerId',
        'invalid_scripts',
        issues,
      );
      final rawSpeakers = entry['speakers'];
      if (rawSpeakers != null) {
        if (rawSpeakers is! List) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_scripts',
              path: '$entryPath.speakers',
              message: 'Scripts "speakers" must be a JSON array when present.',
            ),
          );
        } else {
          for (var sIdx = 0; sIdx < rawSpeakers.length; sIdx++) {
            final speaker = rawSpeakers[sIdx];
            if (speaker is! Map) {
              issues.add(
                LevelCheckValidationIssue(
                  code: 'invalid_scripts',
                  path: '$entryPath.speakers[$sIdx]',
                  message: 'Scripts speaker entry must be a JSON object.',
                ),
              );
              continue;
            }
            if (sIdx == 0 && speakerId == null) {
              final rawId = speaker['id'];
              if (rawId != null) {
                if (rawId is! String) {
                  issues.add(
                    LevelCheckValidationIssue(
                      code: 'invalid_scripts',
                      path: '$entryPath.speakers[0].id',
                      message: 'Speaker id must be a string.',
                    ),
                  );
                } else if (rawId.trim().isNotEmpty) {
                  speakerId = rawId;
                }
              }
            }
          }
        }
      }

      final audioPath = _optionalSafeRelativePath(
        entry,
        entryPath: entryPath,
        code: 'invalid_scripts',
        issues: issues,
      );

      final entryRecorded = _optionalBool(
        entry['recorded'],
        '$entryPath.recorded',
        'invalid_scripts',
        issues,
      );
      final effectiveRecorded =
          (entryRecorded ?? fileRecorded) &&
          audioPath != null &&
          audioPath.trim().isNotEmpty;
      final timing = _parseClipTiming(
        entry,
        entryPath: entryPath,
        code: 'invalid_scripts',
        requirePlayableTiming: effectiveRecorded,
        clipId: clipId,
        issues: issues,
      );

      if (issues.length == issueCountBefore && clipId != null) {
        clips[clipId] = CheckAudioClip(
          clipId: clipId,
          taskId: taskId,
          level: level,
          title: title,
          speakerId: speakerId,
          spokenText: spokenText,
          estimatedDurationSeconds: estimatedDurationSeconds,
          audioPath: audioPath,
          startMs: timing.startMs,
          endMs: timing.endMs,
          isRecorded: effectiveRecorded,
          isSoundTest: _inferSoundTest(
            clipId: clipId,
            level: level,
            taskId: taskId,
          ),
        );
      }
    }

    return _ParsedScripts(dialect: dialect, clips: clips);
  }

  _ParsedAudioManifest? _parseAudioManifest(
    Object decoded, {
    required String manifestPath,
    required String expectedTestId,
    required String expectedLanguageCode,
    required Map<String, CheckTask> taskById,
    required List<LevelCheckValidationIssue> issues,
  }) {
    String? dialect;
    var defaultRecorded = true;
    final rawEntries =
        <(String path, String? keyClipId, Map<String, Object?> map)>[];

    void addListEntries(List<Object?> list, String listPath) {
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        final itemPath = '$listPath[$i]';
        if (item is! Map) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: itemPath,
              message: 'Audio manifest entry must be a JSON object.',
            ),
          );
          continue;
        }
        rawEntries.add((itemPath, null, _stringKeyMap(item)));
      }
    }

    void addMapEntries(Map<Object?, Object?> map, String mapPath) {
      for (final kv in map.entries) {
        final key = kv.key.toString();
        final itemPath = '$mapPath.$key';
        if (key.trim().isEmpty) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: itemPath,
              message: 'Audio clipId key must be non-empty.',
            ),
          );
          continue;
        }
        if (kv.value is! Map) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: itemPath,
              message: 'Audio manifest entry "$key" must be a JSON object.',
            ),
          );
          continue;
        }
        rawEntries.add((itemPath, key, _stringKeyMap(kv.value as Map)));
      }
    }

    if (decoded is List) {
      addListEntries(decoded, manifestPath);
    } else if (decoded is Map) {
      final top = _stringKeyMap(decoded);
      if (top.containsKey('clips')) {
        final rawTestId = top['testId'];
        if (rawTestId != null) {
          if (rawTestId is! String) {
            issues.add(
              LevelCheckValidationIssue(
                code: 'invalid_audio_manifest',
                path: '$manifestPath.testId',
                message:
                    'Audio manifest "testId" must be a string when present.',
              ),
            );
          } else if (rawTestId != expectedTestId) {
            issues.add(
              LevelCheckValidationIssue(
                code: 'test_id_mismatch',
                path: '$manifestPath.testId',
                message:
                    'Audio manifest testId "$rawTestId" does not match "$expectedTestId".',
              ),
            );
          }
        }

        final rawLang = top['languageCode'];
        if (rawLang != null) {
          if (rawLang is! String) {
            issues.add(
              LevelCheckValidationIssue(
                code: 'invalid_audio_manifest',
                path: '$manifestPath.languageCode',
                message: 'Audio manifest "languageCode" must be a string when present.',
              ),
            );
          } else if (rawLang != expectedLanguageCode &&
              !rawLang.startsWith('$expectedLanguageCode-')) {
            issues.add(
              LevelCheckValidationIssue(
                code: 'language_mismatch',
                path: '$manifestPath.languageCode',
                message:
                    'Audio manifest languageCode "$rawLang" does not match "$expectedLanguageCode".',
              ),
            );
          }
        }

        dialect = _optionalString(
          top['dialect'],
          '$manifestPath.dialect',
          'invalid_audio_manifest',
          issues,
        );
        final topRecorded = _optionalBool(
          top['recorded'],
          '$manifestPath.recorded',
          'invalid_audio_manifest',
          issues,
        );
        final approvalRequired = _optionalBool(
          top['approvalRequired'],
          '$manifestPath.approvalRequired',
          'invalid_audio_manifest',
          issues,
        );
        final ttsCallsExecuted = _optionalNonNegativeInt(
          top['ttsCallsExecuted'],
          '$manifestPath.ttsCallsExecuted',
          'invalid_audio_manifest',
          issues,
        );

        if (topRecorded != null) {
          defaultRecorded = topRecorded;
        } else if (approvalRequired == true &&
            (ttsCallsExecuted == null || ttsCallsExecuted == 0)) {
          defaultRecorded = false;
        } else {
          defaultRecorded = true;
        }

        final rawClips = top['clips'];
        if (rawClips is List) {
          addListEntries(rawClips, '$manifestPath.clips');
        } else if (rawClips is Map) {
          addMapEntries(rawClips, '$manifestPath.clips');
        } else {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$manifestPath.clips',
              message: 'Audio manifest "clips" must be a JSON array or object.',
            ),
          );
          return null;
        }
      } else {
        addMapEntries(decoded, manifestPath);
      }
    } else {
      issues.add(
        LevelCheckValidationIssue(
          code: 'invalid_audio_manifest',
          path: manifestPath,
          message:
              'Audio manifest "$manifestPath" must be a JSON array or object.',
        ),
      );
      return null;
    }

    final clips = <String, _ManifestClipEntry>{};
    for (final (entryPath, keyClipId, entry) in rawEntries) {
      final issueCountBefore = issues.length;

      final declaredId = entry['clipId'] ?? entry['id'];
      final String? clipId;
      if (keyClipId != null) {
        if (declaredId != null && declaredId != keyClipId) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: entryPath,
              message:
                  'Audio entry clipId "$declaredId" does not match key "$keyClipId".',
            ),
          );
          clipId = null;
        } else {
          clipId = keyClipId;
        }
      } else if (declaredId is! String || declaredId.trim().isEmpty) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_audio_manifest',
            path: '$entryPath.clipId',
            message:
                'Audio manifest entry must have a non-empty string clipId/id.',
          ),
        );
        clipId = null;
      } else {
        clipId = declaredId;
      }

      if (clipId != null && clips.containsKey(clipId)) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'duplicate_id',
            path: '$entryPath.clipId',
            message: 'Duplicate audio clipId "$clipId" in "$manifestPath".',
          ),
        );
      }

      final audioPath = _optionalSafeRelativePath(
        entry,
        entryPath: entryPath,
        code: 'invalid_audio_manifest',
        issues: issues,
        preferPathField: true,
      );
      final speakerId = _optionalString(
        entry['speakerId'],
        '$entryPath.speakerId',
        'invalid_audio_manifest',
        issues,
      );
      final voiceId = _optionalString(
        entry['voiceId'],
        '$entryPath.voiceId',
        'invalid_audio_manifest',
        issues,
      );
      final rawSpokenText = _optionalString(
        entry['spokenText'],
        '$entryPath.spokenText',
        'invalid_audio_manifest',
        issues,
      );
      final rawText = _optionalString(
        entry['text'],
        '$entryPath.text',
        'invalid_audio_manifest',
        issues,
      );
      final spokenText = rawSpokenText ?? rawText;

      final taskId = _optionalString(
        entry['taskId'],
        '$entryPath.taskId',
        'invalid_audio_manifest',
        issues,
      );
      if (taskId != null && clipId != null) {
        _validateTaskReference(
          taskId: taskId,
          clipId: clipId,
          path: '$entryPath.taskId',
          taskById: taskById,
          issues: issues,
        );
      }

      final level = _optionalString(
        entry['level'],
        '$entryPath.level',
        'invalid_audio_manifest',
        issues,
      );
      final title = _optionalString(
        entry['title'],
        '$entryPath.title',
        'invalid_audio_manifest',
        issues,
      );

      final estimatedDurationSeconds = _optionalNonNegativeInt(
        entry['estimatedDurationSeconds'],
        '$entryPath.estimatedDurationSeconds',
        'invalid_audio_manifest',
        issues,
      );

      final entryRecorded = _optionalBool(
        entry['recorded'],
        '$entryPath.recorded',
        'invalid_audio_manifest',
        issues,
      );
      final isSoundTest = _optionalBool(
        entry['isSoundTest'],
        '$entryPath.isSoundTest',
        'invalid_audio_manifest',
        issues,
      );

      var metadata = const <String, Object?>{};
      if (entry['metadata'] != null) {
        final rawMeta = entry['metadata'];
        if (rawMeta is! Map) {
          issues.add(
            LevelCheckValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$entryPath.metadata',
              message:
                  'Audio entry metadata must be a JSON object when present.',
            ),
          );
        } else {
          metadata = _stringKeyMap(rawMeta);
        }
      }

      final shouldBeRecorded = entryRecorded ?? defaultRecorded;
      if (shouldBeRecorded &&
          entry['path'] == null &&
          entry['audioPath'] == null) {
        issues.add(
          LevelCheckValidationIssue(
            code: 'invalid_audio_manifest',
            path: '$entryPath.path',
            message:
                'Recorded audio entry "${clipId ?? '?'}" must have a non-empty path.',
          ),
        );
      }

      final effectiveRecorded =
          shouldBeRecorded && audioPath != null && audioPath.trim().isNotEmpty;
      final timing = _parseClipTiming(
        entry,
        entryPath: entryPath,
        code: 'invalid_audio_manifest',
        requirePlayableTiming: effectiveRecorded,
        clipId: clipId,
        issues: issues,
      );

      if (issues.length == issueCountBefore && clipId != null) {
        clips[clipId] = _ManifestClipEntry(
          clipId: clipId,
          taskId: taskId,
          level: level,
          title: title,
          speakerId: speakerId,
          voiceId: voiceId,
          spokenText: spokenText,
          estimatedDurationSeconds: estimatedDurationSeconds,
          audioPath: audioPath,
          startMs: timing.startMs,
          endMs: timing.endMs,
          isRecorded: effectiveRecorded,
          isSoundTest: isSoundTest,
          metadata: metadata,
        );
      }
    }

    return _ParsedAudioManifest(dialect: dialect, clips: clips);
  }

  void _validateTaskReference({
    required String taskId,
    required String clipId,
    required String path,
    required Map<String, CheckTask> taskById,
    required List<LevelCheckValidationIssue> issues,
  }) {
    final task = taskById[taskId];
    if (task == null) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'unknown_task_id',
          path: path,
          message: 'Clip "$clipId" references unknown task "$taskId".',
        ),
      );
      return;
    }
    if (task.clipId != null && task.clipId != clipId) {
      issues.add(
        LevelCheckValidationIssue(
          code: 'task_clip_mismatch',
          path: path,
          message:
              'Clip "$clipId" declares taskId "$taskId", whose task clipId is "${task.clipId}".',
        ),
      );
    }
  }

  bool _inferSoundTest({
    required String clipId,
    required String? level,
    required String? taskId,
  }) =>
      level == 'sound_test' ||
      (taskId == null && clipId.endsWith('_sound_test'));

  String? _optionalString(
    Object? raw,
    String path,
    String code,
    List<LevelCheckValidationIssue> issues,
  ) {
    if (raw == null) return null;
    if (raw is! String) {
      issues.add(
        LevelCheckValidationIssue(
          code: code,
          path: path,
          message: 'Field "$path" must be a string when present.',
        ),
      );
      return null;
    }
    return raw;
  }

  bool? _optionalBool(
    Object? raw,
    String path,
    String code,
    List<LevelCheckValidationIssue> issues,
  ) {
    if (raw == null) return null;
    if (raw is! bool) {
      issues.add(
        LevelCheckValidationIssue(
          code: code,
          path: path,
          message: 'Field "$path" must be a boolean when present.',
        ),
      );
      return null;
    }
    return raw;
  }

  int? _optionalNonNegativeInt(
    Object? raw,
    String path,
    String code,
    List<LevelCheckValidationIssue> issues,
  ) {
    if (raw == null) return null;
    if (raw is int && raw >= 0) return raw;
    if (raw is double &&
        raw.isFinite &&
        raw >= 0 &&
        raw.truncateToDouble() == raw) {
      return raw.toInt();
    }
    issues.add(
      LevelCheckValidationIssue(
        code: code,
        path: path,
        message: 'Field "$path" must be a non-negative integer when present.',
      ),
    );
    return null;
  }

  ({int startMs, int? endMs}) _parseClipTiming(
    Map<String, Object?> entry, {
    required String entryPath,
    required String code,
    required bool requirePlayableTiming,
    required String? clipId,
    required List<LevelCheckValidationIssue> issues,
  }) {
    final startMs =
        _optionalNonNegativeInt(
          entry['startMs'],
          '$entryPath.startMs',
          code,
          issues,
        ) ??
        0;
    final rawEndMs = _optionalNonNegativeInt(
      entry['endMs'],
      '$entryPath.endMs',
      code,
      issues,
    );
    final durationMs = _optionalNonNegativeInt(
      entry['durationMs'],
      '$entryPath.durationMs',
      code,
      issues,
    );

    var resolvedEndMs = rawEndMs;
    if (resolvedEndMs == null && durationMs != null) {
      resolvedEndMs = startMs + durationMs;
    }
    if (resolvedEndMs != null && resolvedEndMs < startMs) {
      issues.add(
        LevelCheckValidationIssue(
          code: code,
          path: '$entryPath.endMs',
          message:
              'Audio entry endMs ($resolvedEndMs) must be >= startMs ($startMs).',
        ),
      );
    } else if (requirePlayableTiming &&
        (resolvedEndMs == null || resolvedEndMs <= startMs)) {
      issues.add(
        LevelCheckValidationIssue(
          code: code,
          path: rawEndMs != null
              ? '$entryPath.endMs'
              : (durationMs != null ? '$entryPath.durationMs' : entryPath),
          message:
              'Recorded audio entry "${clipId ?? '?'}" must specify endMs > startMs (or positive durationMs).',
        ),
      );
    }
    return (startMs: startMs, endMs: resolvedEndMs);
  }

  String? _optionalSafeRelativePath(
    Map<String, Object?> entry, {
    required String entryPath,
    required String code,
    required List<LevelCheckValidationIssue> issues,
    bool preferPathField = false,
  }) {
    final rawPath = entry['path'];
    final rawAudioPath = entry['audioPath'];

    String? validatedPath;
    if (rawPath != null) {
      if (rawPath is! String || !_isSafeRelativePath(rawPath)) {
        issues.add(
          LevelCheckValidationIssue(
            code: code,
            path: '$entryPath.path',
            message: 'Field "path" must be a non-empty safe relative path without URLs or traversal.',
          ),
        );
      } else {
        validatedPath = rawPath;
      }
    }

    String? validatedAudioPath;
    if (rawAudioPath != null) {
      if (rawAudioPath is! String || !_isSafeRelativePath(rawAudioPath)) {
        issues.add(
          LevelCheckValidationIssue(
            code: code,
            path: '$entryPath.audioPath',
            message: 'Field "audioPath" must be a non-empty safe relative path without URLs or traversal.',
          ),
        );
      } else {
        validatedAudioPath = rawAudioPath;
      }
    }

    return preferPathField
        ? (validatedPath ?? validatedAudioPath)
        : (validatedAudioPath ?? validatedPath);
  }

  bool _isSafeRelativePath(String path) {
    if (path.isEmpty ||
        path.contains('://') ||
        path.startsWith('/') ||
        path.endsWith('/') ||
        path.contains('\\') ||
        path.contains('..')) {
      return false;
    }
    final segments = path.split('/');
    return segments.isNotEmpty && segments.every(isSafeSegment);
  }

  Map<String, Object?> _stringKeyMap(Map<Object?, Object?> source) => {
    for (final entry in source.entries) entry.key.toString(): entry.value,
  };

  Map<String, dynamic> _dynamicKeyMap(Map<Object?, Object?> source) => {
    for (final entry in source.entries) entry.key.toString(): entry.value,
  };
}

final class _ParsedScripts {
  _ParsedScripts({required this.dialect, required this.clips});

  final String? dialect;
  final Map<String, CheckAudioClip> clips;
}

final class _ParsedAudioManifest {
  _ParsedAudioManifest({required this.dialect, required this.clips});

  final String? dialect;
  final Map<String, _ManifestClipEntry> clips;
}

final class _ManifestClipEntry {
  _ManifestClipEntry({
    required this.clipId,
    required this.taskId,
    required this.level,
    required this.title,
    required this.speakerId,
    required this.voiceId,
    required this.spokenText,
    required this.estimatedDurationSeconds,
    required this.audioPath,
    required this.startMs,
    required this.endMs,
    required this.isRecorded,
    required this.isSoundTest,
    required this.metadata,
  });

  final String clipId;
  final String? taskId;
  final String? level;
  final String? title;
  final String? speakerId;
  final String? voiceId;
  final String? spokenText;
  final int? estimatedDurationSeconds;
  final String? audioPath;
  final int startMs;
  final int? endMs;
  final bool isRecorded;
  final bool? isSoundTest;
  final Map<String, Object?> metadata;
}
