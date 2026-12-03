import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';

/// Key in [SkillCheckInProgress.answers] holding the task option shuffle seed.
const String checkSeedKey = '_check_seed';

/// Key in [SkillCheckInProgress.answers] holding completed play counts per task ID.
const String checkAudioPlaysKey = '_check_audio_plays';

/// Key in [SkillCheckInProgress.answers] holding selected prompt passage IDs
/// per Writing task ID (`Map<String, String>`).
const String checkWritingChoicesKey = '_check_writing_choices';

/// Key in [SkillCheckInProgress.answers] holding selected prompt/situation IDs
/// per Speaking task ID or item ID (`Map<String, String>`).
const String checkSpeakingChoicesKey = '_check_speaking_choices';

/// Key in [SkillCheckInProgress.answers] holding speech recognition confidence
/// scores per Speaking item ID (`Map<String, double>`).
const String checkSpeakingConfidencesKey = '_check_speaking_confidences';

/// Key in [SkillCheckInProgress.answers] holding the current step index within
/// the active Speaking task.
const String checkSpeakingStepKey = '_check_speaking_step';

/// Whether [key] in [SkillCheckInProgress.answers] is internal metadata rather
/// than a learner response.
bool isCheckMetaKey(String key) => key.startsWith('_check_');

/// Result of scoring a single [CheckTask].
typedef TaskScore = ({int correct, int total, bool shouldStopEarly});

/// 32-bit unsigned integer multiplication using 16-bit halves so web builds
/// never lose precision in 53-bit doubles.
int _imul32(int a, int b) {
  final aLo = a & 0xFFFF;
  final aHi = (a >>> 16) & 0xFFFF;
  final bLo = b & 0xFFFF;
  final bHi = (b >>> 16) & 0xFFFF;
  return ((aLo * bLo) + (((aHi * bLo + aLo * bHi) & 0xFFFF) << 16)) &
      0xFFFFFFFF;
}

/// Deterministic 32-bit FNV-1a hash of [value] so shuffling with [Mulberry32]
/// stays identical across isolates, VM, and web builds.
int _stableHash32(String value) {
  var hash = 0x811C9DC5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = _imul32(hash, 0x01000193);
  }
  return hash;
}

void _shuffleInPlace<T>(List<T> items, Rng rng) {
  for (var i = items.length - 1; i > 0; i--) {
    final j = (rng.next() * (i + 1)).floor();
    final tmp = items[i];
    items[i] = items[j];
    items[j] = tmp;
  }
}

/// Computes display-ordered options for every item in [task].
///
/// - For [CheckTaskKind.match], [CheckTaskKind.optionBank], or any item using
///   [CheckTask.sharedOptions] (`item.options.isEmpty`), original option order is
///   preserved verbatim.
/// - For per-item independent-option tasks ([CheckTaskKind.threeOptions],
///   [CheckTaskKind.pictureOptions], and [CheckTaskKind.fillGap] when items
///   define their own [CheckItem.options]), option positions are balanced across
///   the task's scored items with [Mulberry32] so tapping the same spot every
///   time can never exceed half right on a task.
Map<String, List<CheckOption>> orderedOptionsForTask(
  CheckTask task, {
  required int seed,
}) {
  final result = <String, List<CheckOption>>{};

  for (final item in task.items) {
    final source = item.options.isNotEmpty ? item.options : task.sharedOptions;
    result[item.id] = List<CheckOption>.unmodifiable(source);
  }

  final supportsPerItemOrdering =
      task.kind == CheckTaskKind.threeOptions ||
      task.kind == CheckTaskKind.pictureOptions ||
      task.kind == CheckTaskKind.fillGap;
  if (!supportsPerItemOrdering) {
    return Map<String, List<CheckOption>>.unmodifiable(result);
  }

  final byOptionCount = <int, List<CheckItem>>{};
  for (final item in task.scoredItems) {
    if (item.options.length < 2) continue;
    final correctId = item.answerKey.correctOptionId;
    if (correctId == null || item.answerKey.isMultiSelect) continue;
    if (!item.options.any((o) => o.id == correctId)) continue;
    (byOptionCount[item.options.length] ??= []).add(item);
  }

  if (byOptionCount.isEmpty) {
    return Map<String, List<CheckOption>>.unmodifiable(result);
  }

  final taskSeed = (seed ^ _stableHash32(task.id)) & 0xFFFFFFFF;
  final rng = Mulberry32(taskSeed);

  for (final entry in byOptionCount.entries) {
    final k = entry.key;
    final group = entry.value;
    final fullCycles = group.length ~/ k;
    final remainder = group.length % k;
    final slots = <int>[
      for (var c = 0; c < fullCycles; c++)
        for (var pos = 0; pos < k; pos++) pos,
    ];
    if (remainder > 0) {
      final extra = List<int>.generate(k, (i) => i);
      _shuffleInPlace(extra, rng);
      slots.addAll(extra.take(remainder));
    }
    _shuffleInPlace(slots, rng);

    for (var idx = 0; idx < group.length; idx++) {
      final item = group[idx];
      final targetSlot = slots[idx];
      final correctId = item.answerKey.correctOptionId!;
      final correctOption = item.options.firstWhere((o) => o.id == correctId);
      final distractors = [
        for (final option in item.options)
          if (option.id != correctId) option,
      ];
      _shuffleInPlace(distractors, rng);

      final ordered = <CheckOption>[];
      var distractorIndex = 0;
      for (var pos = 0; pos < k; pos++) {
        if (pos == targetSlot) {
          ordered.add(correctOption);
        } else {
          ordered.add(distractors[distractorIndex++]);
        }
      }
      result[item.id] = List<CheckOption>.unmodifiable(ordered);
    }
  }

  return Map<String, List<CheckOption>>.unmodifiable(result);
}

/// Number of objective scoring points for [item] (`0` for examples).
int itemQuestionCount(CheckItem item) {
  if (item.isExample) return 0;
  if (item.answerKey.isMultiSelect) {
    return item.answerKey.correctOptionIds.length;
  }
  return 1;
}

/// Number of correct selections for [item] given [rawAnswer].
int itemCorrectCount(CheckItem item, Object? rawAnswer) {
  if (item.isExample) return 0;
  if (item.answerKey.isMultiSelect) {
    if (rawAnswer is! Iterable) return 0;
    return item.answerKey.matchedOptionCount(rawAnswer.whereType<String>());
  }
  final selected = rawAnswer is String ? rawAnswer : null;
  return item.answerKey.matchesOption(selected) ? 1 : 0;
}

/// Scores [task] against [answers]. Sets `shouldStopEarly` when fewer than
/// half of the task's objective points are right (`correct * 2 < total`).
TaskScore scoreTask(CheckTask task, Map<String, Object?> answers) {
  var total = 0;
  var correct = 0;
  for (final item in task.scoredItems) {
    total += itemQuestionCount(item);
    correct += itemCorrectCount(item, answers[item.id]);
  }
  return (
    correct: correct,
    total: total,
    shouldStopEarly: total > 0 && correct * 2 < total,
  );
}

/// Total objective points across all tasks in [paper].
int paperQuestionCount(CheckPaper paper) {
  var total = 0;
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      total += itemQuestionCount(item);
    }
  }
  return total;
}

/// Scores [paper] using answers from tasks `0..completedUpToTaskIndex`,
/// dividing by [paperQuestionCount(paper)] across the full paper.
SkillCheckResult scorePaper(
  CheckPaper paper, {
  required Map<String, Object?> answers,
  required int completedUpToTaskIndex,
  required int completedAtMs,
  String? testId,
}) {
  final total = paperQuestionCount(paper);
  var correct = 0;
  final limit = paper.tasks.isEmpty
      ? -1
      : math.min(completedUpToTaskIndex, paper.tasks.length - 1);
  for (var i = 0; i <= limit; i++) {
    correct += scoreTask(paper.tasks[i], answers).correct;
  }
  final points = total == 0 ? 0 : sielePointsFromCorrect(correct, total: total);
  return SkillCheckResult.fromSielePoints(
    skill: paper.skill,
    points: points,
    completedAtMs: completedAtMs,
    testId: testId,
  );
}

/// Counts how many responses have been entered in [task] (chosen options for a
/// single multi-select item, or answered items otherwise).
int countTaskAnswered(CheckTask task, Map<String, Object?> answers) {
  final scored = task.scoredItems;
  if (scored.length == 1 && scored.first.answerKey.isMultiSelect) {
    final raw = answers[scored.first.id];
    if (raw is Iterable) {
      return raw.whereType<String>().toSet().length;
    }
    return 0;
  }
  var count = 0;
  for (final item in scored) {
    final raw = answers[item.id];
    if (item.answerKey.isMultiSelect) {
      if (raw is Iterable && raw.whereType<String>().isNotEmpty) {
        count++;
      }
    } else if (raw is String && raw.isNotEmpty) {
      count++;
    }
  }
  return count;
}

const Map<CheckSkill, List<int>> _sieleScaleBounds = {
  CheckSkill.reading: [0, 33, 66, 118, 178, 217, 251],
  CheckSkill.listening: [0, 33, 66, 112, 164, 211, 251],
  CheckSkill.writing: [0, 34, 69, 104, 167, 215, 251],
  CheckSkill.speaking: [0, 40, 76, 125, 176, 215, 251],
};

/// Returns the `0.0..1.0` horizontal marker position across the 6 equal CEFR
/// segments (`Below A1`, `A1`, `A2`, `B1`, `B2`, `C1`), matching
/// `Noche-Nivel-Resultado.dc.html`.
double sieleBarFraction(CheckSkill skill, num points) {
  final clamped = points.clamp(0, sieleMaxSkillPoints);
  final bounds = _sieleScaleBounds[skill]!;
  var band = 0;
  while (band < 5 && clamped >= bounds[band + 1]) {
    band++;
  }
  final span = bounds[band + 1] - bounds[band];
  final withinBand = span <= 0 ? 0.0 : ((clamped - bounds[band]) / span);
  return ((band + 0.12 + withinBand.clamp(0.0, 1.0) * 0.76) / 6.0).clamp(
    0.0,
    1.0,
  );
}
