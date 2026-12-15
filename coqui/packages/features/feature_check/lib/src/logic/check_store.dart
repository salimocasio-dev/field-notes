import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_check/src/logic/listening_placement.dart';

/// Result of completing one skill check, including prior result and the kept
/// best result (retakes never lower a stored level).
final class SkillAttemptOutcome {
  const SkillAttemptOutcome({
    required this.previous,
    required this.attempt,
    required this.kept,
  });

  final SkillCheckResult? previous;
  final SkillCheckResult attempt;
  final SkillCheckResult kept;

  bool get improved =>
      previous != null && kept.level.index > previous!.level.index;

  bool get keptPreviousHigher =>
      previous != null && attempt.level.index < previous!.level.index;
}

/// Persists level-check skill results and resumable mid-skill sessions through
/// [CheckProgressStore] when implemented, or [fallbackStorage] otherwise.
final class CheckStateStore {
  CheckStateStore({
    required this.progress,
    required this.fallbackStorage,
    this.onStorageError,
    this._course,
    this._townPack,
    this._rng,
  });

  static const String _resultsKey = 'results';
  static const String _inProgressKey = 'in_progress';

  final ProgressStore progress;
  final KeyValueStore fallbackStorage;
  final void Function(Object error, StackTrace stackTrace)? onStorageError;
  final CourseCatalog? _course;
  final TownPack? _townPack;
  final Rng? _rng;

  Map<CheckSkill, SkillCheckResult>? _fallbackResultsCache;
  Map<CheckSkill, SkillCheckInProgress>? _fallbackInProgressCache;
  bool _hasPresumedListeningWords = false;

  /// Whether this store has applied a listening placement during this flow.
  bool get hasPresumedListeningWords => _hasPresumedListeningWords;

  Map<CheckSkill, SkillCheckResult> get results {
    final p = progress;
    if (p is CheckProgressStore) {
      return Map<CheckSkill, SkillCheckResult>.unmodifiable(
        (p as CheckProgressStore).skillCheckResults,
      );
    }
    return Map<CheckSkill, SkillCheckResult>.unmodifiable(
      _readFallbackResults(),
    );
  }

  SkillCheckResult? resultFor(CheckSkill skill) {
    final p = progress;
    if (p is CheckProgressStore) {
      return (p as CheckProgressStore).skillCheckResult(skill);
    }
    return _readFallbackResults()[skill];
  }

  SkillCheckInProgress? inProgressFor(CheckSkill skill) {
    final p = progress;
    if (p is CheckProgressStore) {
      return (p as CheckProgressStore).skillCheckInProgress(skill);
    }
    return _readFallbackInProgress()[skill];
  }

  void saveInProgress(SkillCheckInProgress inProgress) {
    final p = progress;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).saveSkillCheckInProgress(inProgress);
      return;
    }
    final map = Map<CheckSkill, SkillCheckInProgress>.from(
      _readFallbackInProgress(),
    );
    map[inProgress.skill] = inProgress;
    _fallbackInProgressCache = map;
    _writeFallbackInProgress(map);
  }

  void clearInProgress(CheckSkill skill) {
    final p = progress;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).clearSkillCheckInProgress(skill);
      return;
    }
    final map = Map<CheckSkill, SkillCheckInProgress>.from(
      _readFallbackInProgress(),
    );
    if (!map.containsKey(skill)) return;
    map.remove(skill);
    _fallbackInProgressCache = map;
    _writeFallbackInProgress(map);
  }

  SkillAttemptOutcome saveResult(SkillCheckResult attempt) {
    final existing = resultFor(attempt.skill);
    final kept = keepBetterSkillResult(existing, attempt);
    final p = progress;
    if (p is CheckProgressStore) {
      (p as CheckProgressStore).saveSkillCheckResult(kept);
      (p as CheckProgressStore).clearSkillCheckInProgress(attempt.skill);
    } else {
      final map = Map<CheckSkill, SkillCheckResult>.from(
        _readFallbackResults(),
      );
      map[attempt.skill] = kept;
      _fallbackResultsCache = map;
      _writeFallbackResults(map);
      clearInProgress(attempt.skill);
    }
    _placeListeningWords();
    return SkillAttemptOutcome(
      previous: existing,
      attempt: attempt,
      kept: kept,
    );
  }

  void _placeListeningWords() {
    final course = _course;
    final rng = _rng;
    if (course == null || rng == null) return;
    final keptResults = results;
    final listening = keptResults[CheckSkill.listening];
    if (keptResults.length != CheckSkill.values.length || listening == null) {
      return;
    }
    if (presumeListeningWords(
      progress: progress,
      course: course,
      townPack: _townPack,
      rng: rng,
      listeningLevel: listening.level,
    )) {
      _hasPresumedListeningWords = true;
    }
  }

  /// Placement stage once all four skills are recorded, or `null` otherwise.
  CheckLevel? get placementStage {
    final map = results;
    if (map.length != CheckSkill.values.length) return null;
    return placementStageForSkills({
      for (final e in map.entries) e.key: e.value.level,
    });
  }

  Map<CheckSkill, SkillCheckResult> _readFallbackResults() {
    if (_fallbackResultsCache != null) return _fallbackResultsCache!;
    final raw = fallbackStorage.read(_resultsKey);
    final decoded = <CheckSkill, SkillCheckResult>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final obj = jsonDecode(raw);
        if (obj is Map) {
          for (final entry in obj.entries) {
            final skill = _parseSkill(entry.key);
            if (skill != null && entry.value is Map) {
              decoded[skill] = SkillCheckResult.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
        }
      } catch (_) {
        // Ignore malformed fallback data and start clean.
      }
    }
    _fallbackResultsCache = decoded;
    return decoded;
  }

  Map<CheckSkill, SkillCheckInProgress> _readFallbackInProgress() {
    if (_fallbackInProgressCache != null) return _fallbackInProgressCache!;
    final raw = fallbackStorage.read(_inProgressKey);
    final decoded = <CheckSkill, SkillCheckInProgress>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final obj = jsonDecode(raw);
        if (obj is Map) {
          for (final entry in obj.entries) {
            final skill = _parseSkill(entry.key);
            if (skill != null && entry.value is Map) {
              decoded[skill] = SkillCheckInProgress.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
        }
      } catch (_) {
        // Ignore malformed fallback data and start clean.
      }
    }
    _fallbackInProgressCache = decoded;
    return decoded;
  }

  void _writeFallbackResults(Map<CheckSkill, SkillCheckResult> map) {
    final encoded = jsonEncode({
      for (final e in map.entries) e.key.name: e.value.toJson(),
    });
    unawaited(
      Future<void>.sync(() => fallbackStorage.write(_resultsKey, encoded))
          .catchError((Object error, StackTrace stackTrace) {
            _fallbackResultsCache = null;
            onStorageError?.call(error, stackTrace);
          }),
    );
  }

  void _writeFallbackInProgress(Map<CheckSkill, SkillCheckInProgress> map) {
    final encoded = jsonEncode({
      for (final e in map.entries) e.key.name: e.value.toJson(),
    });
    unawaited(
      Future<void>.sync(() => fallbackStorage.write(_inProgressKey, encoded))
          .catchError((Object error, StackTrace stackTrace) {
            _fallbackInProgressCache = null;
            onStorageError?.call(error, stackTrace);
          }),
    );
  }

  static CheckSkill? _parseSkill(Object? raw) {
    if (raw is! String) return null;
    for (final s in CheckSkill.values) {
      if (s.name == raw) return s;
    }
    return null;
  }
}
