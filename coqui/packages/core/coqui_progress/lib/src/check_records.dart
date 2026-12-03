import 'package:coqui_contracts/coqui_contracts.dart';

Map<dynamic, dynamic>? checkSubMap(Object? checks, String key) {
  final value = checks is Map ? checks[key] : null;
  return value is Map ? value : null;
}

Iterable<Object?> stageExamEntries(Object? checks) {
  final value = checks is Map ? checks['stageExams'] : null;
  return value is List ? value : const [];
}

T? _decode<T>(Object? raw, T Function(Map<String, dynamic>) fromJson) {
  if (raw is! Map) return null;
  try {
    return fromJson(Map<String, dynamic>.from(raw));
  } catch (_) {
    return null;
  }
}

T? decodeForSkill<T>(
  CheckSkill skill,
  Object? raw,
  T Function(Map<String, dynamic>) fromJson,
  CheckSkill Function(T) skillOf,
) {
  final decoded = _decode(raw, fromJson);
  return decoded != null && skillOf(decoded) == skill ? decoded : null;
}

StageExamResult? decodeStageExam(Object? raw) =>
    _decode(raw, StageExamResult.fromJson);

/// The contract decoders can supply zeroes for absent fields. Visibility
/// requires evidence of a stored attempt, including an explicit zero score.
bool hasSavedChecks(Object? checks) {
  final skills = checkSubMap(checks, 'skills');
  final inProgress = checkSubMap(checks, 'inProgress');
  for (final skill in CheckSkill.values) {
    final result = skills?[skill.name];
    if (result is Map &&
        result['points'] is num &&
        result['completedAtMs'] is num &&
        decodeForSkill(
              skill,
              result,
              SkillCheckResult.fromJson,
              (r) => r.skill,
            ) !=
            null) {
      return true;
    }

    final checkpoint = inProgress?[skill.name];
    if (checkpoint is Map &&
        checkpoint['taskIndex'] is num &&
        checkpoint['startedAtMs'] is num &&
        checkpoint['updatedAtMs'] is num) {
      final decoded = decodeForSkill(
        skill,
        checkpoint,
        SkillCheckInProgress.fromJson,
        (r) => r.skill,
      );
      if (decoded != null && decoded.testId.trim().isNotEmpty) return true;
    }
  }

  return stageExamEntries(checks).any(
    (entry) =>
        entry is Map &&
        entry['completedAtMs'] is num &&
        CheckSkill.values.every((skill) {
          final paper = entry[skill.name];
          return paper is Map && paper['points'] is num;
        }) &&
        decodeStageExam(entry) != null,
  );
}
