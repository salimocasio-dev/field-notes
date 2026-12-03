/// Content and result models for the level check (SIELE Global format) and
/// stage exams (DELE format), plus scoring, placement, and progress contracts.
///
/// See `docs/proyecto/33-cefr-test-formats.md`. Pure Dart.
library;

import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/course.dart';
import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/progress.dart';

/// Maximum points per skill in the SIELE Global level check.
const int sieleMaxSkillPoints = 250;

/// Number of scored objective items in SIELE Global Reading and Listening.
const int sieleObjectiveItemCount = 38;

/// Maximum points per paper in a DELE-format stage exam.
const int stageExamPaperMaxPoints = 25;

/// Maximum combined points per two-paper group in a stage exam.
const int stageExamGroupMaxPoints = 50;

/// Minimum combined points required in each group to pass a stage exam.
const int stageExamGroupPassPoints = 30;

const _stringListEq = ListEquality<String>();
const _optionListEq = ListEquality<CheckOption>();
const _passageListEq = ListEquality<CheckPassage>();
const _itemListEq = ListEquality<CheckItem>();
const _taskListEq = ListEquality<CheckTask>();
const _paperListEq = ListEquality<CheckPaper>();
const _deepEq = DeepCollectionEquality();

T _enumByName<T extends Enum>(List<T> values, Object? raw, {T? orElse}) {
  if (raw == null && orElse != null) return orElse;
  if (raw is! String) {
    throw FormatException('Expected ${T.toString()} name string, got $raw');
  }
  for (final value in values) {
    if (value.name == raw) return value;
  }
  throw FormatException('Unknown ${T.toString()} name: $raw', raw);
}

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

void _requireNonNegative(int value, String name) {
  if (value < 0) {
    throw RangeError.value(value, name, 'Must be non-negative.');
  }
}

void _requirePositive(int value, String name) {
  if (value <= 0) {
    throw RangeError.value(value, name, 'Must be positive.');
  }
}

void _requireFiniteRange(num value, num max, String name) {
  if (!value.isFinite) {
    throw ArgumentError.value(value, name, 'Must be finite.');
  }
  if (value < 0 || value > max) {
    throw RangeError.value(value, name, 'Must be between 0 and $max.');
  }
}

/// Which kind of assessment a [CheckTest] represents.
enum CheckKind { levelCheck, stageExam }

/// The two pass/fail scoring groups of a DELE-format stage exam.
enum StageExamGroup { readingWriting, listeningSpeaking }

/// The four CEFR communication skills assessed in level checks and stage exams.
enum CheckSkill {
  reading,
  listening,
  writing,
  speaking;

  /// Which DELE-format [StageExamGroup] this skill belongs to.
  StageExamGroup get examGroup =>
      (this == CheckSkill.reading || this == CheckSkill.writing)
      ? StageExamGroup.readingWriting
      : StageExamGroup.listeningSpeaking;
}

/// CEFR placement / stage levels, including pre-A1 ([belowA1]).
enum CheckLevel {
  belowA1,
  a1,
  a2,
  b1,
  b2,
  c1,
  c2;

  /// Standard uppercase CEFR code (`'A1'`..`'C2'`), or `null` for [belowA1].
  String? get cefrCode => switch (this) {
    CheckLevel.belowA1 => null,
    CheckLevel.a1 => 'A1',
    CheckLevel.a2 => 'A2',
    CheckLevel.b1 => 'B1',
    CheckLevel.b2 => 'B2',
    CheckLevel.c1 => 'C1',
    CheckLevel.c2 => 'C2',
  };

  /// Stage CEFR code (`'A1'`..`'C2'`), mapping [belowA1] to `'A1'`.
  String get stageCode => cefrCode ?? 'A1';

  /// Whether this level names a playable/testable stage (`A1` or higher).
  bool get isStage => this != CheckLevel.belowA1;

  /// Parses a [CheckLevel] from strings like `'A1'`, `'below_a1'`, or `'below-a1'`.
  static CheckLevel? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
    return switch (normalized) {
      'belowa1' => CheckLevel.belowA1,
      'a1' => CheckLevel.a1,
      'a2' => CheckLevel.a2,
      'b1' => CheckLevel.b1,
      'b2' => CheckLevel.b2,
      'c1' => CheckLevel.c1,
      'c2' => CheckLevel.c2,
      _ => null,
    };
  }

  /// Parses a stage [CheckLevel] (`a1`..`c2`), returning `null` for [belowA1]
  /// or invalid input.
  static CheckLevel? tryParseStage(String? raw) {
    final parsed = tryParse(raw);
    return parsed == null || parsed == CheckLevel.belowA1 ? null : parsed;
  }

  /// Parses an exact canonical lowercase stage slug (`'a1'`..`'c2'`), returning
  /// `null` for anything else (including `'belowA1'`, uppercase, separators, or
  /// whitespace).
  static CheckLevel? fromStageSlug(String? raw) => switch (raw) {
    'a1' => CheckLevel.a1,
    'a2' => CheckLevel.a2,
    'b1' => CheckLevel.b1,
    'b2' => CheckLevel.b2,
    'c1' => CheckLevel.c1,
    'c2' => CheckLevel.c2,
    _ => null,
  };
}

/// Task interaction shapes across SIELE Global and DELE stage exams.
enum CheckTaskKind {
  threeOptions,
  match,
  fillGap,
  optionBank,
  pictureOptions,
  writtenAnswer,
  spokenAnswer,
}

const Map<CheckSkill, List<int>> _sieleThresholds = {
  CheckSkill.reading: [33, 66, 118, 178, 217],
  CheckSkill.listening: [33, 66, 112, 164, 211],
  CheckSkill.writing: [34, 69, 104, 167, 215],
  CheckSkill.speaking: [40, 76, 125, 176, 215],
};

/// Maps SIELE Global [points] (`0..250`) for [skill] to its [CheckLevel]
/// (`belowA1` through `c1`).
CheckLevel sieleLevelForPoints(CheckSkill skill, num points) {
  _requireFiniteRange(points, sieleMaxSkillPoints, 'points');
  final t = _sieleThresholds[skill]!;
  if (points < t[0]) return CheckLevel.belowA1;
  if (points < t[1]) return CheckLevel.a1;
  if (points < t[2]) return CheckLevel.a2;
  if (points < t[3]) return CheckLevel.b1;
  if (points < t[4]) return CheckLevel.b2;
  return CheckLevel.c1;
}

/// Converts [correct] answers out of [total] into rounded SIELE points (`0..250`).
int sielePointsFromCorrect(int correct, {int total = sieleObjectiveItemCount}) {
  _requirePositive(total, 'total');
  if (correct < 0 || correct > total) {
    throw RangeError.value(correct, 'correct', 'Must be between 0 and $total.');
  }
  return (correct * sieleMaxSkillPoints / total).round();
}

/// Computes the learner's placement stage after the lowest level reached across
/// all four [CheckSkill]s, clamped to `[CheckLevel.a1, maxStage]`.
CheckLevel placementStageForSkills(
  Map<CheckSkill, CheckLevel> skills, {
  CheckLevel maxStage = CheckLevel.c2,
}) {
  if (maxStage == CheckLevel.belowA1) {
    throw ArgumentError.value(
      maxStage,
      'maxStage',
      'maxStage must be A1 or higher.',
    );
  }
  var lowest = CheckLevel.c2;
  for (final skill in CheckSkill.values) {
    final level = skills[skill] ?? CheckLevel.belowA1;
    if (level.index < lowest.index) {
      lowest = level;
    }
  }
  final nextIndex = (lowest.index + 1).clamp(
    CheckLevel.a1.index,
    maxStage.index,
  );
  return CheckLevel.values[nextIndex];
}

/// Returns whichever [SkillCheckResult] is stronger for the same skill (a retake
/// never lowers a level, and at the same level keeps the higher or equal
/// [candidate] points).
SkillCheckResult keepBetterSkillResult(
  SkillCheckResult? existing,
  SkillCheckResult candidate,
) {
  if (existing == null) return candidate;
  if (existing.skill != candidate.skill) {
    throw ArgumentError(
      'Cannot compare ${existing.skill.name} with ${candidate.skill.name}.',
    );
  }
  if (candidate.level.index > existing.level.index) return candidate;
  if (candidate.level.index < existing.level.index) return existing;
  return candidate.points >= existing.points ? candidate : existing;
}

/// A selectable choice for an objective item or a task's shared option bank.
final class CheckOption {
  const CheckOption({
    required this.id,
    this.label,
    this.text,
    this.picture,
    this.clipId,
  });

  factory CheckOption.fromJson(Map<String, dynamic> j) => CheckOption(
    id: j['id'] as String,
    label: j['label'] as String?,
    text: j['text'] as String?,
    picture: j['picture'] as String?,
    clipId: j['clipId'] as String?,
  );

  final String id;
  final String? label;
  final String? text;
  final String? picture;
  final String? clipId;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (label != null) 'label': label,
    if (text != null) 'text': text,
    if (picture != null) 'picture': picture,
    if (clipId != null) 'clipId': clipId,
  };

  @override
  bool operator ==(Object other) =>
      other is CheckOption &&
      other.id == id &&
      other.label == label &&
      other.text == text &&
      other.picture == picture &&
      other.clipId == clipId;

  @override
  int get hashCode =>
      Object.hash(CheckOption, id, label, text, picture, clipId);

  @override
  String toString() => 'CheckOption($id)';
}

/// A stimulus passage, card, prompt text, picture, or audio clip within a task.
final class CheckPassage {
  CheckPassage({
    required this.id,
    this.title,
    this.text,
    this.picture,
    this.clipId,
    List<String> points = const [],
  }) : points = List.unmodifiable(points);

  factory CheckPassage.fromJson(Map<String, dynamic> j) => CheckPassage(
    id: j['id'] as String,
    title: j['title'] as String?,
    text: j['text'] as String?,
    picture: j['picture'] as String?,
    clipId: j['clipId'] as String?,
    points: jsonStrings(j['points']),
  );

  final String id;
  final String? title;
  final String? text;
  final String? picture;
  final String? clipId;
  final List<String> points;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (title != null) 'title': title,
    if (text != null) 'text': text,
    if (picture != null) 'picture': picture,
    if (clipId != null) 'clipId': clipId,
    if (points.isNotEmpty) 'points': [...points],
  };

  @override
  bool operator ==(Object other) =>
      other is CheckPassage &&
      other.id == id &&
      other.title == title &&
      other.text == text &&
      other.picture == picture &&
      other.clipId == clipId &&
      _stringListEq.equals(other.points, points);

  @override
  int get hashCode => Object.hash(
    CheckPassage,
    id,
    title,
    text,
    picture,
    clipId,
    _stringListEq.hash(points),
  );

  @override
  String toString() => 'CheckPassage($id)';
}

/// Scoring key and rubric guidance for a [CheckItem].
final class CheckAnswerKey {
  CheckAnswerKey({
    this.correctOptionId,
    List<String> correctOptionIds = const [],
    this.minWords,
    this.maxWords,
    List<String> requiredPoints = const [],
    List<String> sampleAnswers = const [],
  }) : correctOptionIds = List.unmodifiable(correctOptionIds),
       requiredPoints = List.unmodifiable(requiredPoints),
       sampleAnswers = List.unmodifiable(sampleAnswers) {
    if (minWords != null) _requireNonNegative(minWords!, 'minWords');
    if (maxWords != null) _requireNonNegative(maxWords!, 'maxWords');
    if (minWords != null && maxWords != null && minWords! > maxWords!) {
      throw ArgumentError(
        'minWords ($minWords) cannot exceed maxWords ($maxWords).',
      );
    }
  }

  factory CheckAnswerKey.fromJson(Map<String, dynamic> j) => CheckAnswerKey(
    correctOptionId: j['correctOptionId'] as String?,
    correctOptionIds: jsonStrings(j['correctOptionIds']),
    minWords: jsonIntOrNull(j['minWords']),
    maxWords: jsonIntOrNull(j['maxWords']),
    requiredPoints: jsonStrings(j['requiredPoints']),
    sampleAnswers: jsonStrings(j['sampleAnswers']),
  );

  final String? correctOptionId;
  final List<String> correctOptionIds;
  final int? minWords;
  final int? maxWords;
  final List<String> requiredPoints;
  final List<String> sampleAnswers;

  /// Whether this item has an objective option-based answer key.
  bool get isObjective =>
      correctOptionId != null || correctOptionIds.isNotEmpty;

  /// Whether this item scores a set of selected option IDs.
  bool get isMultiSelect => correctOptionIds.isNotEmpty;

  /// Whether [optionId] matches [correctOptionId].
  bool matchesOption(String? optionId) =>
      optionId != null &&
      correctOptionId != null &&
      optionId == correctOptionId;

  /// Counts how many entries in [correctOptionIds] are present in
  /// [selectedIds], returning `0` when [correctOptionIds] is empty or the
  /// caller selected more distinct IDs than [correctOptionIds.length].
  int matchedOptionCount(Iterable<String> selectedIds) {
    if (correctOptionIds.isEmpty) return 0;
    final selectedSet = selectedIds.toSet();
    if (selectedSet.length > correctOptionIds.length) return 0;
    var count = 0;
    for (final id in correctOptionIds) {
      if (selectedSet.contains(id)) count++;
    }
    return count;
  }

  Map<String, dynamic> toJson() => {
    if (correctOptionId != null) 'correctOptionId': correctOptionId,
    if (correctOptionIds.isNotEmpty) 'correctOptionIds': [...correctOptionIds],
    if (minWords != null) 'minWords': minWords,
    if (maxWords != null) 'maxWords': maxWords,
    if (requiredPoints.isNotEmpty) 'requiredPoints': [...requiredPoints],
    if (sampleAnswers.isNotEmpty) 'sampleAnswers': [...sampleAnswers],
  };

  @override
  bool operator ==(Object other) =>
      other is CheckAnswerKey &&
      other.correctOptionId == correctOptionId &&
      _stringListEq.equals(other.correctOptionIds, correctOptionIds) &&
      other.minWords == minWords &&
      other.maxWords == maxWords &&
      _stringListEq.equals(other.requiredPoints, requiredPoints) &&
      _stringListEq.equals(other.sampleAnswers, sampleAnswers);

  @override
  int get hashCode => Object.hash(
    CheckAnswerKey,
    correctOptionId,
    _stringListEq.hash(correctOptionIds),
    minWords,
    maxWords,
    _stringListEq.hash(requiredPoints),
    _stringListEq.hash(sampleAnswers),
  );

  @override
  String toString() =>
      'CheckAnswerKey(objective: $isObjective, multi: $isMultiSelect)';
}

/// One question, gap, worked example, or open response item inside a [CheckTask].
final class CheckItem {
  CheckItem({
    required this.id,
    required this.prompt,
    this.isExample = false,
    this.passageId,
    this.clipId,
    this.picture,
    List<CheckOption> options = const [],
    this.selectCount = 1,
    required this.answerKey,
    this.points = 1,
  }) : options = List.unmodifiable(options) {
    _requireNonNegative(selectCount, 'selectCount');
    if (answerKey.isObjective && selectCount < 1) {
      throw ArgumentError.value(
        selectCount,
        'selectCount',
        'Must be at least 1 for objective items.',
      );
    }
    if (!points.isFinite || points < 0) {
      throw ArgumentError.value(
        points,
        'points',
        'Must be finite and non-negative.',
      );
    }
  }

  factory CheckItem.fromJson(Map<String, dynamic> j) => CheckItem(
    id: j['id'] as String,
    prompt: j['prompt'] as String,
    isExample: j['isExample'] == true,
    passageId: j['passageId'] as String?,
    clipId: j['clipId'] as String?,
    picture: j['picture'] as String?,
    options: [
      for (final o in (j['options'] as List?) ?? const [])
        CheckOption.fromJson(jsonMap(o)),
    ],
    selectCount: jsonInt(j['selectCount'], 1),
    answerKey: CheckAnswerKey.fromJson(jsonMap(j['answerKey'])),
    points: jsonNum(j['points'], 1),
  );

  final String id;
  final String prompt;
  final bool isExample;
  final String? passageId;
  final String? clipId;
  final String? picture;
  final List<CheckOption> options;
  final int selectCount;
  final CheckAnswerKey answerKey;
  final num points;

  Map<String, dynamic> toJson() => {
    'id': id,
    'prompt': prompt,
    if (isExample) 'isExample': true,
    if (passageId != null) 'passageId': passageId,
    if (clipId != null) 'clipId': clipId,
    if (picture != null) 'picture': picture,
    if (options.isNotEmpty) 'options': [for (final o in options) o.toJson()],
    if (selectCount != 1) 'selectCount': selectCount,
    'answerKey': answerKey.toJson(),
    if (points != 1) 'points': jsonNumber(points),
  };

  @override
  bool operator ==(Object other) =>
      other is CheckItem &&
      other.id == id &&
      other.prompt == prompt &&
      other.isExample == isExample &&
      other.passageId == passageId &&
      other.clipId == clipId &&
      other.picture == picture &&
      _optionListEq.equals(other.options, options) &&
      other.selectCount == selectCount &&
      other.answerKey == answerKey &&
      other.points == points;

  @override
  int get hashCode => Object.hash(
    CheckItem,
    id,
    prompt,
    isExample,
    passageId,
    clipId,
    picture,
    _optionListEq.hash(options),
    selectCount,
    answerKey,
    points,
  );

  @override
  String toString() => 'CheckItem($id, example: $isExample)';
}

/// One numbered task within a [CheckPaper].
final class CheckTask {
  CheckTask({
    required this.id,
    required this.number,
    required this.kind,
    this.targetLevel,
    this.targetLevelMax,
    required this.title,
    required this.instructions,
    List<CheckPassage> passages = const [],
    List<CheckOption> sharedOptions = const [],
    List<CheckItem> items = const [],
    this.clipId,
    this.maxPlays = 0,
    this.preReadSeconds,
    this.prepSeconds,
    this.responseSeconds,
    this.choosePromptCount,
    this.allowBackNavigation = false,
  }) : passages = List.unmodifiable(passages),
       sharedOptions = List.unmodifiable(sharedOptions),
       items = List.unmodifiable(items) {
    _requirePositive(number, 'number');
    _requireNonNegative(maxPlays, 'maxPlays');
    if (preReadSeconds != null) {
      _requireNonNegative(preReadSeconds!, 'preReadSeconds');
    }
    if (prepSeconds != null) _requireNonNegative(prepSeconds!, 'prepSeconds');
    if (responseSeconds != null) {
      _requireNonNegative(responseSeconds!, 'responseSeconds');
    }
    if (choosePromptCount != null) {
      _requireNonNegative(choosePromptCount!, 'choosePromptCount');
    }
    if (targetLevel != null &&
        targetLevelMax != null &&
        targetLevel!.index > targetLevelMax!.index) {
      throw ArgumentError(
        'targetLevel (${targetLevel!.name}) cannot exceed '
        'targetLevelMax (${targetLevelMax!.name}).',
      );
    }
  }

  factory CheckTask.fromJson(Map<String, dynamic> j) => CheckTask(
    id: j['id'] as String,
    number: jsonInt(j['number']),
    kind: _enumByName(CheckTaskKind.values, j['kind']),
    targetLevel: j['targetLevel'] == null
        ? null
        : _enumByName(CheckLevel.values, j['targetLevel']),
    targetLevelMax: j['targetLevelMax'] == null
        ? null
        : _enumByName(CheckLevel.values, j['targetLevelMax']),
    title: j['title'] as String,
    instructions: j['instructions'] as String,
    passages: [
      for (final p in (j['passages'] as List?) ?? const [])
        CheckPassage.fromJson(jsonMap(p)),
    ],
    sharedOptions: [
      for (final o in (j['sharedOptions'] as List?) ?? const [])
        CheckOption.fromJson(jsonMap(o)),
    ],
    items: [
      for (final i in (j['items'] as List?) ?? const [])
        CheckItem.fromJson(jsonMap(i)),
    ],
    clipId: j['clipId'] as String?,
    maxPlays: jsonInt(j['maxPlays']),
    preReadSeconds: jsonIntOrNull(j['preReadSeconds']),
    prepSeconds: jsonIntOrNull(j['prepSeconds']),
    responseSeconds: jsonIntOrNull(j['responseSeconds']),
    choosePromptCount: jsonIntOrNull(j['choosePromptCount']),
    allowBackNavigation: j['allowBackNavigation'] == true,
  );

  final String id;
  final int number;
  final CheckTaskKind kind;
  final CheckLevel? targetLevel;
  final CheckLevel? targetLevelMax;
  final String title;
  final String instructions;
  final List<CheckPassage> passages;
  final List<CheckOption> sharedOptions;
  final List<CheckItem> items;
  final String? clipId;
  final int maxPlays;
  final int? preReadSeconds;
  final int? prepSeconds;
  final int? responseSeconds;
  final int? choosePromptCount;
  final bool allowBackNavigation;

  /// Non-example items in this task that count toward scoring.
  List<CheckItem> get scoredItems =>
      List.unmodifiable(items.where((i) => !i.isExample));

  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'kind': kind.name,
    if (targetLevel != null) 'targetLevel': targetLevel!.name,
    if (targetLevelMax != null) 'targetLevelMax': targetLevelMax!.name,
    'title': title,
    'instructions': instructions,
    if (passages.isNotEmpty) 'passages': [for (final p in passages) p.toJson()],
    if (sharedOptions.isNotEmpty)
      'sharedOptions': [for (final o in sharedOptions) o.toJson()],
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
    if (clipId != null) 'clipId': clipId,
    if (maxPlays != 0) 'maxPlays': maxPlays,
    if (preReadSeconds != null) 'preReadSeconds': preReadSeconds,
    if (prepSeconds != null) 'prepSeconds': prepSeconds,
    if (responseSeconds != null) 'responseSeconds': responseSeconds,
    if (choosePromptCount != null) 'choosePromptCount': choosePromptCount,
    if (allowBackNavigation) 'allowBackNavigation': true,
  };

  @override
  bool operator ==(Object other) =>
      other is CheckTask &&
      other.id == id &&
      other.number == number &&
      other.kind == kind &&
      other.targetLevel == targetLevel &&
      other.targetLevelMax == targetLevelMax &&
      other.title == title &&
      other.instructions == instructions &&
      _passageListEq.equals(other.passages, passages) &&
      _optionListEq.equals(other.sharedOptions, sharedOptions) &&
      _itemListEq.equals(other.items, items) &&
      other.clipId == clipId &&
      other.maxPlays == maxPlays &&
      other.preReadSeconds == preReadSeconds &&
      other.prepSeconds == prepSeconds &&
      other.responseSeconds == responseSeconds &&
      other.choosePromptCount == choosePromptCount &&
      other.allowBackNavigation == allowBackNavigation;

  @override
  int get hashCode => Object.hash(
    CheckTask,
    id,
    number,
    kind,
    targetLevel,
    targetLevelMax,
    title,
    instructions,
    _passageListEq.hash(passages),
    _optionListEq.hash(sharedOptions),
    _itemListEq.hash(items),
    clipId,
    maxPlays,
    preReadSeconds,
    prepSeconds,
    responseSeconds,
    choosePromptCount,
    allowBackNavigation,
  );

  @override
  String toString() => 'CheckTask($id, #$number, ${kind.name})';
}

/// One skill paper inside a [CheckTest].
final class CheckPaper {
  CheckPaper({
    required this.id,
    required this.skill,
    required this.timeLimitSeconds,
    this.prepSeconds = 0,
    required this.maxPoints,
    this.allowsTaskNavigation = false,
    this.requiresAudioCheck = false,
    List<CheckTask> tasks = const [],
  }) : tasks = List.unmodifiable(tasks) {
    _requirePositive(timeLimitSeconds, 'timeLimitSeconds');
    _requireNonNegative(prepSeconds, 'prepSeconds');
    _requirePositive(maxPoints, 'maxPoints');
  }

  factory CheckPaper.fromJson(Map<String, dynamic> j) => CheckPaper(
    id: j['id'] as String,
    skill: _enumByName(CheckSkill.values, j['skill']),
    timeLimitSeconds: jsonInt(j['timeLimitSeconds']),
    prepSeconds: jsonInt(j['prepSeconds']),
    maxPoints: jsonInt(j['maxPoints']),
    allowsTaskNavigation: j['allowsTaskNavigation'] == true,
    requiresAudioCheck: j['requiresAudioCheck'] == true,
    tasks: [
      for (final t in (j['tasks'] as List?) ?? const [])
        CheckTask.fromJson(jsonMap(t)),
    ],
  );

  final String id;
  final CheckSkill skill;
  final int timeLimitSeconds;
  final int prepSeconds;
  final int maxPoints;
  final bool allowsTaskNavigation;
  final bool requiresAudioCheck;
  final List<CheckTask> tasks;

  /// Total count of non-example items across all [tasks].
  int get scoredItemCount => tasks.fold(0, (n, t) => n + t.scoredItems.length);

  Map<String, dynamic> toJson() => {
    'id': id,
    'skill': skill.name,
    'timeLimitSeconds': timeLimitSeconds,
    if (prepSeconds != 0) 'prepSeconds': prepSeconds,
    'maxPoints': maxPoints,
    if (allowsTaskNavigation) 'allowsTaskNavigation': true,
    if (requiresAudioCheck) 'requiresAudioCheck': true,
    if (tasks.isNotEmpty) 'tasks': [for (final t in tasks) t.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is CheckPaper &&
      other.id == id &&
      other.skill == skill &&
      other.timeLimitSeconds == timeLimitSeconds &&
      other.prepSeconds == prepSeconds &&
      other.maxPoints == maxPoints &&
      other.allowsTaskNavigation == allowsTaskNavigation &&
      other.requiresAudioCheck == requiresAudioCheck &&
      _taskListEq.equals(other.tasks, tasks);

  @override
  int get hashCode => Object.hash(
    CheckPaper,
    id,
    skill,
    timeLimitSeconds,
    prepSeconds,
    maxPoints,
    allowsTaskNavigation,
    requiresAudioCheck,
    _taskListEq.hash(tasks),
  );

  @override
  String toString() => 'CheckPaper($id, ${skill.name})';
}

/// Complete definition of a level check or stage exam and its skill [papers].
final class CheckTest {
  CheckTest({
    required this.id,
    required this.kind,
    this.languageCode = 'es',
    this.stage,
    List<CheckPaper> papers = const [],
  }) : papers = List.unmodifiable(papers) {
    if (stage == CheckLevel.belowA1) {
      throw ArgumentError.value(stage, 'stage', 'stage cannot be belowA1.');
    }
    if (kind == CheckKind.stageExam && stage == null) {
      throw ArgumentError('stageExam requires a non-null stage.');
    }
  }

  factory CheckTest.fromJson(Map<String, dynamic> j) => CheckTest(
    id: j['id'] as String,
    kind: _enumByName(CheckKind.values, j['kind']),
    languageCode: j['languageCode'] as String? ?? 'es',
    stage: j['stage'] == null
        ? null
        : _enumByName(CheckLevel.values, j['stage']),
    papers: [
      for (final p in (j['papers'] as List?) ?? const [])
        CheckPaper.fromJson(jsonMap(p)),
    ],
  );

  final String id;
  final CheckKind kind;
  final String languageCode;
  final CheckLevel? stage;
  final List<CheckPaper> papers;

  /// Returns the paper for [skill], or `null` if not present.
  CheckPaper? paperFor(CheckSkill skill) {
    for (final paper in papers) {
      if (paper.skill == skill) return paper;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'languageCode': languageCode,
    if (stage != null) 'stage': stage!.name,
    if (papers.isNotEmpty) 'papers': [for (final p in papers) p.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is CheckTest &&
      other.id == id &&
      other.kind == kind &&
      other.languageCode == languageCode &&
      other.stage == stage &&
      _paperListEq.equals(other.papers, papers);

  @override
  int get hashCode => Object.hash(
    CheckTest,
    id,
    kind,
    languageCode,
    stage,
    _paperListEq.hash(papers),
  );

  @override
  String toString() =>
      'CheckTest($id, ${kind.name}${stage != null ? ', ${stage!.name}' : ''})';
}

/// Completed SIELE-style level-check outcome for one [skill].
///
/// [level] is stored explicitly and preserved verbatim on
/// [SkillCheckResult.fromJson]; use [SkillCheckResult.fromSielePoints] when
/// deriving [level] from SIELE point bands.
final class SkillCheckResult {
  SkillCheckResult({
    required this.skill,
    required this.points,
    required this.level,
    required this.completedAtMs,
    this.testId,
  }) {
    _requireFiniteRange(points, sieleMaxSkillPoints, 'points');
  }

  /// Builds a [SkillCheckResult] computing [level] from [sieleLevelForPoints].
  factory SkillCheckResult.fromSielePoints({
    required CheckSkill skill,
    required num points,
    required int completedAtMs,
    String? testId,
  }) => SkillCheckResult(
    skill: skill,
    points: points,
    level: sieleLevelForPoints(skill, points),
    completedAtMs: completedAtMs,
    testId: testId,
  );

  /// Decodes a [SkillCheckResult], preserving the stored [level] verbatim.
  factory SkillCheckResult.fromJson(Map<String, dynamic> j) => SkillCheckResult(
    skill: _enumByName(CheckSkill.values, j['skill']),
    points: jsonNum(j['points']),
    level: _enumByName(CheckLevel.values, j['level']),
    completedAtMs: jsonInt(j['completedAtMs']),
    testId: j['testId'] as String?,
  );

  final CheckSkill skill;
  final num points;
  final CheckLevel level;
  final int completedAtMs;
  final String? testId;

  /// Completion instant in UTC.
  DateTime get completedAt =>
      DateTime.fromMillisecondsSinceEpoch(completedAtMs, isUtc: true);

  Map<String, dynamic> toJson() => {
    'skill': skill.name,
    'points': jsonNumber(points),
    'level': level.name,
    'completedAtMs': completedAtMs,
    if (testId != null) 'testId': testId,
  };

  @override
  bool operator ==(Object other) =>
      other is SkillCheckResult &&
      other.skill == skill &&
      other.points == points &&
      other.level == level &&
      other.completedAtMs == completedAtMs &&
      other.testId == testId;

  @override
  int get hashCode => Object.hash(
    SkillCheckResult,
    skill,
    points,
    level,
    completedAtMs,
    testId,
  );

  @override
  String toString() =>
      'SkillCheckResult(${skill.name}: $points -> ${level.name})';
}

/// Resumable mid-skill state for an in-progress level check.
final class SkillCheckInProgress {
  SkillCheckInProgress({
    required this.skill,
    required this.testId,
    required this.taskIndex,
    this.itemIndex = 0,
    Map<String, Object?> answers = const {},
    this.elapsedSeconds = 0,
    required this.startedAtMs,
    required this.updatedAtMs,
  }) : answers = _freezeMap(answers) {
    _requireNonNegative(taskIndex, 'taskIndex');
    _requireNonNegative(itemIndex, 'itemIndex');
    _requireNonNegative(elapsedSeconds, 'elapsedSeconds');
  }

  factory SkillCheckInProgress.fromJson(Map<String, dynamic> j) =>
      SkillCheckInProgress(
        skill: _enumByName(CheckSkill.values, j['skill']),
        testId: j['testId'] as String,
        taskIndex: jsonInt(j['taskIndex']),
        itemIndex: jsonInt(j['itemIndex']),
        answers: jsonMap(j['answers']),
        elapsedSeconds: jsonInt(j['elapsedSeconds']),
        startedAtMs: jsonInt(j['startedAtMs']),
        updatedAtMs: jsonInt(j['updatedAtMs']),
      );

  final CheckSkill skill;
  final String testId;
  final int taskIndex;
  final int itemIndex;
  final Map<String, Object?> answers;
  final int elapsedSeconds;
  final int startedAtMs;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
    'skill': skill.name,
    'testId': testId,
    'taskIndex': taskIndex,
    'itemIndex': itemIndex,
    'answers': Map<String, Object?>.from(answers),
    'elapsedSeconds': elapsedSeconds,
    'startedAtMs': startedAtMs,
    'updatedAtMs': updatedAtMs,
  };

  @override
  bool operator ==(Object other) =>
      other is SkillCheckInProgress &&
      other.skill == skill &&
      other.testId == testId &&
      other.taskIndex == taskIndex &&
      other.itemIndex == itemIndex &&
      _deepEq.equals(other.answers, answers) &&
      other.elapsedSeconds == elapsedSeconds &&
      other.startedAtMs == startedAtMs &&
      other.updatedAtMs == updatedAtMs;

  @override
  int get hashCode => Object.hash(
    SkillCheckInProgress,
    skill,
    testId,
    taskIndex,
    itemIndex,
    _deepEq.hash(answers),
    elapsedSeconds,
    startedAtMs,
    updatedAtMs,
  );

  @override
  String toString() =>
      'SkillCheckInProgress(${skill.name}, task: $taskIndex, item: $itemIndex)';
}

/// Score of a single paper in a DELE-format stage exam.
final class StageExamPaperResult {
  StageExamPaperResult({
    required this.skill,
    required this.points,
    this.maxPoints = stageExamPaperMaxPoints,
  }) {
    _requirePositive(maxPoints, 'maxPoints');
    _requireFiniteRange(points, maxPoints, 'points');
  }

  factory StageExamPaperResult.fromJson(Map<String, dynamic> j) =>
      StageExamPaperResult(
        skill: _enumByName(CheckSkill.values, j['skill']),
        points: jsonNum(j['points']),
        maxPoints: jsonInt(j['maxPoints'], stageExamPaperMaxPoints),
      );

  final CheckSkill skill;
  final num points;
  final int maxPoints;

  Map<String, dynamic> toJson() => {
    'skill': skill.name,
    'points': jsonNumber(points),
    'maxPoints': maxPoints,
  };

  @override
  bool operator ==(Object other) =>
      other is StageExamPaperResult &&
      other.skill == skill &&
      other.points == points &&
      other.maxPoints == maxPoints;

  @override
  int get hashCode =>
      Object.hash(StageExamPaperResult, skill, points, maxPoints);

  @override
  String toString() =>
      'StageExamPaperResult(${skill.name}: $points/$maxPoints)';
}

/// Combined score of a two-paper DELE-format group (`readingWriting` or
/// `listeningSpeaking`).
final class StageExamGroupResult {
  StageExamGroupResult({
    required this.group,
    required this.first,
    required this.second,
    this.passThreshold = stageExamGroupPassPoints,
  }) {
    _requireNonNegative(passThreshold, 'passThreshold');
    switch (group) {
      case StageExamGroup.readingWriting:
        if (first.skill != CheckSkill.reading ||
            second.skill != CheckSkill.writing) {
          throw ArgumentError(
            'readingWriting group requires reading then writing '
            '(got ${first.skill.name}, ${second.skill.name}).',
          );
        }
      case StageExamGroup.listeningSpeaking:
        if (first.skill != CheckSkill.listening ||
            second.skill != CheckSkill.speaking) {
          throw ArgumentError(
            'listeningSpeaking group requires listening then speaking '
            '(got ${first.skill.name}, ${second.skill.name}).',
          );
        }
    }
    if (passThreshold > maxPoints) {
      throw RangeError.value(
        passThreshold,
        'passThreshold',
        'Must not exceed group maxPoints ($maxPoints).',
      );
    }
  }

  factory StageExamGroupResult.fromJson(Map<String, dynamic> j) =>
      StageExamGroupResult(
        group: _enumByName(StageExamGroup.values, j['group']),
        first: StageExamPaperResult.fromJson(jsonMap(j['first'])),
        second: StageExamPaperResult.fromJson(jsonMap(j['second'])),
        passThreshold: jsonInt(j['passThreshold'], stageExamGroupPassPoints),
      );

  final StageExamGroup group;
  final StageExamPaperResult first;
  final StageExamPaperResult second;
  final int passThreshold;

  /// Combined points scored in this group.
  num get points => first.points + second.points;

  /// Combined maximum points possible in this group.
  int get maxPoints => first.maxPoints + second.maxPoints;

  /// Whether [points] meets or exceeds [passThreshold].
  bool get passed => points >= passThreshold;

  /// How many points short of [passThreshold], or `0` when [passed].
  num get pointsShort => passed ? 0 : passThreshold - points;

  Map<String, dynamic> toJson() => {
    'group': group.name,
    'first': first.toJson(),
    'second': second.toJson(),
    'passThreshold': passThreshold,
  };

  @override
  bool operator ==(Object other) =>
      other is StageExamGroupResult &&
      other.group == group &&
      other.first == first &&
      other.second == second &&
      other.passThreshold == passThreshold;

  @override
  int get hashCode =>
      Object.hash(StageExamGroupResult, group, first, second, passThreshold);

  @override
  String toString() =>
      'StageExamGroupResult(${group.name}: $points/$maxPoints, passed: $passed)';
}

/// Complete outcome of one sitting of a DELE-format stage exam.
final class StageExamResult {
  StageExamResult({
    required this.stage,
    required this.reading,
    required this.writing,
    required this.listening,
    required this.speaking,
    required this.completedAtMs,
    this.groupPassThreshold = stageExamGroupPassPoints,
    this.testId,
  }) {
    if (stage == CheckLevel.belowA1) {
      throw ArgumentError.value(stage, 'stage', 'stage must be A1 or higher.');
    }
    _requireNonNegative(groupPassThreshold, 'groupPassThreshold');
    if (reading.skill != CheckSkill.reading) {
      throw ArgumentError('reading slot requires reading paper.');
    }
    if (writing.skill != CheckSkill.writing) {
      throw ArgumentError('writing slot requires writing paper.');
    }
    if (listening.skill != CheckSkill.listening) {
      throw ArgumentError('listening slot requires listening paper.');
    }
    if (speaking.skill != CheckSkill.speaking) {
      throw ArgumentError('speaking slot requires speaking paper.');
    }
    final rwMax = reading.maxPoints + writing.maxPoints;
    if (groupPassThreshold > rwMax) {
      throw RangeError.value(
        groupPassThreshold,
        'groupPassThreshold',
        'Must not exceed reading+writing maxPoints ($rwMax).',
      );
    }
    final lsMax = listening.maxPoints + speaking.maxPoints;
    if (groupPassThreshold > lsMax) {
      throw RangeError.value(
        groupPassThreshold,
        'groupPassThreshold',
        'Must not exceed listening+speaking maxPoints ($lsMax).',
      );
    }
  }

  factory StageExamResult.fromJson(Map<String, dynamic> j) => StageExamResult(
    stage: _enumByName(CheckLevel.values, j['stage']),
    reading: StageExamPaperResult.fromJson(jsonMap(j['reading'])),
    writing: StageExamPaperResult.fromJson(jsonMap(j['writing'])),
    listening: StageExamPaperResult.fromJson(jsonMap(j['listening'])),
    speaking: StageExamPaperResult.fromJson(jsonMap(j['speaking'])),
    completedAtMs: jsonInt(j['completedAtMs']),
    groupPassThreshold: jsonInt(
      j['groupPassThreshold'],
      stageExamGroupPassPoints,
    ),
    testId: j['testId'] as String?,
  );

  final CheckLevel stage;
  final StageExamPaperResult reading;
  final StageExamPaperResult writing;
  final StageExamPaperResult listening;
  final StageExamPaperResult speaking;
  final int completedAtMs;
  final int groupPassThreshold;
  final String? testId;

  /// Group 1 (reading + writing).
  StageExamGroupResult get readingWritingGroup => StageExamGroupResult(
    group: StageExamGroup.readingWriting,
    first: reading,
    second: writing,
    passThreshold: groupPassThreshold,
  );

  /// Group 2 (listening + speaking).
  StageExamGroupResult get listeningSpeakingGroup => StageExamGroupResult(
    group: StageExamGroup.listeningSpeaking,
    first: listening,
    second: speaking,
    passThreshold: groupPassThreshold,
  );

  /// All four paper results in canonical order.
  List<StageExamPaperResult> get papers =>
      List.unmodifiable([reading, writing, listening, speaking]);

  /// Both group results (`readingWriting`, `listeningSpeaking`).
  List<StageExamGroupResult> get groups =>
      List.unmodifiable([readingWritingGroup, listeningSpeakingGroup]);

  /// Both groups must meet [groupPassThreshold] in the same sitting.
  bool get passed =>
      readingWritingGroup.passed && listeningSpeakingGroup.passed;

  /// Total points across all four papers.
  num get totalPoints =>
      reading.points + writing.points + listening.points + speaking.points;

  /// Maximum possible points across all four papers.
  int get maxTotalPoints =>
      reading.maxPoints +
      writing.maxPoints +
      listening.maxPoints +
      speaking.maxPoints;

  /// Completion instant in UTC.
  DateTime get completedAt =>
      DateTime.fromMillisecondsSinceEpoch(completedAtMs, isUtc: true);

  /// Returns the paper result for [skill].
  StageExamPaperResult paperFor(CheckSkill skill) => switch (skill) {
    CheckSkill.reading => reading,
    CheckSkill.writing => writing,
    CheckSkill.listening => listening,
    CheckSkill.speaking => speaking,
  };

  Map<String, dynamic> toJson() => {
    'stage': stage.name,
    'reading': reading.toJson(),
    'writing': writing.toJson(),
    'listening': listening.toJson(),
    'speaking': speaking.toJson(),
    'completedAtMs': completedAtMs,
    'groupPassThreshold': groupPassThreshold,
    if (testId != null) 'testId': testId,
  };

  @override
  bool operator ==(Object other) =>
      other is StageExamResult &&
      other.stage == stage &&
      other.reading == reading &&
      other.writing == writing &&
      other.listening == listening &&
      other.speaking == speaking &&
      other.completedAtMs == completedAtMs &&
      other.groupPassThreshold == groupPassThreshold &&
      other.testId == testId;

  @override
  int get hashCode => Object.hash(
    StageExamResult,
    stage,
    reading,
    writing,
    listening,
    speaking,
    completedAtMs,
    groupPassThreshold,
    testId,
  );

  @override
  String toString() =>
      'StageExamResult(${stage.name}: $totalPoints/$maxTotalPoints, passed: $passed)';
}

/// Optional interface for a [ProgressStore] that persists level-check skill
/// results, resumable mid-skill level-check sessions, and stage-exam results.
///
/// Kept separate from [ProgressStore] so existing stores keep compiling
/// unchanged; callers read and write through [CheckProgress]. When a
/// [ProgressStore] does not implement [CheckProgressStore], read-only queries
/// on [CheckProgress] return safe defaults while writes and deletions throw
/// [UnsupportedError].
abstract interface class CheckProgressStore {
  Map<CheckSkill, SkillCheckResult> get skillCheckResults;
  SkillCheckResult? skillCheckResult(CheckSkill skill);
  void saveSkillCheckResult(SkillCheckResult result);

  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill);
  void saveSkillCheckInProgress(SkillCheckInProgress progress);
  void clearSkillCheckInProgress(CheckSkill skill);

  List<StageExamResult> get stageExamResults;
  StageExamResult? latestStageExamResult(CheckLevel stage);
  bool stageExamPassed(CheckLevel stage);
  void saveStageExamResult(StageExamResult result);
}

/// Level-check and stage-exam helpers on [ProgressStore], delegating to
/// [CheckProgressStore] when implemented.
///
/// Read-only queries return safe defaults when [CheckProgressStore] is not
/// implemented; write and delete methods throw [UnsupportedError] so
/// unsupported persistence or session clearing never reports quiet success.
extension CheckProgress on ProgressStore {
  /// Saved level-check results by skill, defaulting to an empty map.
  Map<CheckSkill, SkillCheckResult> get skillCheckResults {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).skillCheckResults
        : const {};
  }

  /// Saved level-check result for [skill], defaulting to `null`.
  SkillCheckResult? skillCheckResult(CheckSkill skill) {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).skillCheckResult(skill)
        : null;
  }

  /// Saves a level-check [result], or throws [UnsupportedError] when this
  /// store does not implement [CheckProgressStore].
  void saveSkillCheckResult(SkillCheckResult result) {
    final p = this;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).saveSkillCheckResult(result);
      return;
    }
    throw UnsupportedError(
      '$runtimeType does not implement CheckProgressStore',
    );
  }

  /// Resumable in-progress state for [skill], defaulting to `null`.
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).skillCheckInProgress(skill)
        : null;
  }

  /// Saves in-progress state for a skill check, or throws [UnsupportedError]
  /// when this store does not implement [CheckProgressStore].
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    final p = this;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).saveSkillCheckInProgress(progress);
      return;
    }
    throw UnsupportedError(
      '$runtimeType does not implement CheckProgressStore',
    );
  }

  /// Clears in-progress state for [skill], or throws [UnsupportedError] when
  /// this store does not implement [CheckProgressStore].
  void clearSkillCheckInProgress(CheckSkill skill) {
    final p = this;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).clearSkillCheckInProgress(skill);
      return;
    }
    throw UnsupportedError(
      '$runtimeType does not implement CheckProgressStore',
    );
  }

  /// Saved stage-exam results, defaulting to an empty list.
  List<StageExamResult> get stageExamResults {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).stageExamResults
        : const [];
  }

  /// Most recent stage-exam result for [stage], defaulting to `null`.
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).latestStageExamResult(stage)
        : null;
  }

  /// Whether [stage]'s exam has been passed, defaulting to `false`.
  bool stageExamPassed(CheckLevel stage) {
    final p = this;
    return p is CheckProgressStore
        ? (p as CheckProgressStore).stageExamPassed(stage)
        : false;
  }

  /// Saves a stage-exam [result], or throws [UnsupportedError] when this
  /// store does not implement [CheckProgressStore].
  void saveStageExamResult(StageExamResult result) {
    final p = this;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).saveStageExamResult(result);
      return;
    }
    throw UnsupportedError(
      '$runtimeType does not implement CheckProgressStore',
    );
  }

  /// Placement stage computed from [skillCheckResults] once all four skills
  /// are present, or `null` if any skill has not been checked yet.
  CheckLevel? get checkPlacementStage {
    final results = skillCheckResults;
    if (results.length != CheckSkill.values.length) return null;
    return placementStageForSkills({
      for (final e in results.entries) e.key: e.value.level,
    });
  }
}

/// Optional interface for a [CourseCatalog] that supplies the course's level
/// check and stage exams.
///
/// Kept separate from [CourseCatalog] (same pattern as `LanguageCatalog` and
/// [CallsCatalog]): adding an abstract member directly to [CourseCatalog]
/// would break every catalog implemented in other packages. Catalogs that do
/// not implement this have no check content: every member of [CourseCheck]
/// returns `null`.
abstract interface class CheckCatalog {
  /// The course's level check, or `null` when the course has none.
  CheckTest? get levelCheck;

  /// Clip id of the sound test played before [levelCheck]'s listening paper,
  /// or `null` when the course has none.
  String? get checkSoundTestClipId;

  /// The exam that [stage] ends with, or `null` when the course has none for
  /// it. Always `null` for [CheckLevel.belowA1], which is not a stage.
  CheckTest? stageExam(CheckLevel stage);
}

/// Level-check and stage-exam content on [CourseCatalog], delegating to
/// [CheckCatalog] when implemented and returning `null` otherwise.
extension CourseCheck on CourseCatalog {
  /// [CheckCatalog.levelCheck], or `null` when the catalog does not implement
  /// [CheckCatalog].
  CheckTest? get levelCheck {
    final c = this;
    return c is CheckCatalog ? (c as CheckCatalog).levelCheck : null;
  }

  /// [CheckCatalog.checkSoundTestClipId], or `null` when the catalog does not
  /// implement [CheckCatalog].
  String? get checkSoundTestClipId {
    final c = this;
    return c is CheckCatalog ? (c as CheckCatalog).checkSoundTestClipId : null;
  }

  /// [CheckCatalog.stageExam] for [stage], or `null` when the catalog does not
  /// implement [CheckCatalog].
  CheckTest? stageExam(CheckLevel stage) {
    final c = this;
    return c is CheckCatalog ? (c as CheckCatalog).stageExam(stage) : null;
  }
}
