import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/check_records.dart';
import 'package:coqui_progress/src/js.dart';

/// Reads and updates recorded checks and the learner's CEFR level.
class PalabrasChecks {
  PalabrasChecks(
    this._db,
    this._clock, {
    required this._placementStage,
    required this._readStageExams,
  });

  final Map<String, dynamic> _db;
  final Clock _clock;
  final CheckLevel? Function() _placementStage;
  final List<StageExamResult> Function() _readStageExams;

  /// Ordered CEFR levels from lowest (`'A1'`) to highest (`'C2'`).
  static const List<String> cefrLevels = <String>[
    'A1',
    'A2',
    'B1',
    'B2',
    'C1',
    'C2',
  ];

  /// Default CEFR level for a learner who has not yet unlocked a higher level.
  static const String defaultCefrLevel = 'A1';

  static String? _normalizeCefr(Object? value) {
    if (value is! String) return null;
    final upper = value.trim().toUpperCase();
    return cefrLevels.contains(upper) ? upper : null;
  }

  static int _cefrRank(String cefr) => cefrLevels.indexOf(cefr);

  static String _higherCefr(String a, String b) =>
      _cefrRank(b) > _cefrRank(a) ? b : a;

  static String _nextStageAfter(CheckLevel stage) => CheckLevel
      .values[(stage.index + 1).clamp(CheckLevel.a1.index, CheckLevel.c2.index)]
      .stageCode;

  String _derivedCheckCefr() {
    if (_db['checks'] is! Map) return defaultCefrLevel;
    var level = defaultCefrLevel;
    final placement = _placementStage();
    if (placement != null) {
      level = _higherCefr(level, placement.stageCode);
    }
    for (final exam in _readStageExams()) {
      if (exam.passed) {
        level = _higherCefr(level, _nextStageAfter(exam.stage));
      }
    }
    return level;
  }

  String storedCefr() {
    final nivel = _db['nivel'];
    var level = defaultCefrLevel;
    if (nivel is Map) {
      level = _normalizeCefr(nivel['cefr']) ?? defaultCefrLevel;
      if (jsTruthy(nivel['a1Done'])) {
        level = _higherCefr(level, 'A2');
      }
    }
    return _higherCefr(level, _derivedCheckCefr());
  }

  Map<String, dynamic> ensureNivelCefr() {
    final existing = _db['nivel'];
    final Map<String, dynamic> nivel;
    if (existing is Map<String, dynamic>) {
      nivel = existing;
    } else if (existing is Map) {
      nivel = Map<String, dynamic>.from(existing);
    } else {
      nivel = <String, dynamic>{};
    }
    nivel['cefr'] = storedCefr();
    _db['nivel'] = nivel;
    return nivel;
  }

  bool get a1Done => _cefrRank(storedCefr()) >= _cefrRank('A2');

  bool markA1Done() {
    final targetCefr = _higherCefr(storedCefr(), 'A2');
    final existing = _db['nivel'];
    if (existing is Map<String, dynamic> &&
        jsTruthy(existing['a1Done']) &&
        existing['cefr'] == targetCefr) {
      return false;
    }
    final nivel = ensureNivelCefr();
    nivel['cefr'] = targetCefr;
    if (!jsTruthy(nivel['a1Done'])) {
      final t = _clock.nowMs();
      nivel['a1Done'] = t == 0 ? 1 : t;
    }
    return true;
  }

  /// Writes the placement record while retaining any existing level fields.
  void recordPresumedLevel({
    required int at,
    required List<Object?> log,
    required int storyCount,
    required String? cefr,
    required bool legacyLevel,
  }) {
    final existingNivel = _db['nivel'];
    final String? resolvedCefr;
    if (legacyLevel) {
      resolvedCefr = (cefr != null && cefr.isNotEmpty) ? cefr : null;
    } else {
      final existingCefr = storedCefr();
      final requestedCefr = _normalizeCefr(cefr) ?? defaultCefrLevel;
      resolvedCefr = _higherCefr(existingCefr, requestedCefr);
    }
    final nextNivel = <String, dynamic>{
      't': at,
      'log': [...log],
      'historias': storyCount,
      'cefr': ?resolvedCefr,
    };
    if (!legacyLevel && existingNivel is Map) {
      for (final entry in existingNivel.entries) {
        final key = entry.key;
        if (key is String && !nextNivel.containsKey(key)) {
          nextNivel[key] = entry.value;
        }
      }
    }
    _db['nivel'] = nextNivel;
  }

  // ---- CheckProgressStore (db.checks) ---------------------------------------------------------

  Map<String, dynamic> _ensureChecksMap() {
    final existing = _db['checks'];
    if (existing is Map<String, dynamic>) return existing;
    final checks = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};
    _db['checks'] = checks;
    return checks;
  }

  Map<String, dynamic> _ensureChecksSubMap(String key) {
    final checks = _ensureChecksMap();
    final existing = checks[key];
    if (existing is Map<String, dynamic>) return existing;
    final sub = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};
    checks[key] = sub;
    return sub;
  }

  bool clearSkillCheckInProgress(CheckSkill skill) {
    final checks = _db['checks'];
    if (checks is! Map) return false;
    final inProgress = checks['inProgress'];
    if (inProgress is! Map || !inProgress.containsKey(skill.name)) {
      return false;
    }
    final checksMap = checks is Map<String, dynamic>
        ? checks
        : Map<String, dynamic>.from(checks);
    final inProgressMap = inProgress is Map<String, dynamic>
        ? inProgress
        : Map<String, dynamic>.from(inProgress);
    inProgressMap.remove(skill.name);
    if (inProgressMap.isEmpty) {
      checksMap.remove('inProgress');
    } else {
      checksMap['inProgress'] = inProgressMap;
    }
    if (checksMap.isEmpty) {
      _db.remove('checks');
    } else {
      _db['checks'] = checksMap;
    }
    return true;
  }

  Map<CheckSkill, SkillCheckResult> get skillCheckResults {
    final skills = checkSubMap(_db['checks'], 'skills');
    if (skills == null) return const {};
    final results = <CheckSkill, SkillCheckResult>{};
    for (final skill in CheckSkill.values) {
      final decoded = decodeForSkill(
        skill,
        skills[skill.name],
        SkillCheckResult.fromJson,
        (r) => r.skill,
      );
      if (decoded != null) {
        results[skill] = decoded;
      }
    }
    return Map<CheckSkill, SkillCheckResult>.unmodifiable(results);
  }

  SkillCheckResult? skillCheckResult(CheckSkill skill) {
    final skills = checkSubMap(_db['checks'], 'skills');
    if (skills == null) return null;
    return decodeForSkill(
      skill,
      skills[skill.name],
      SkillCheckResult.fromJson,
      (r) => r.skill,
    );
  }

  bool updateSkillCheckResult(
    SkillCheckResult result,
    SkillCheckResult? existing,
  ) {
    final kept = keepBetterSkillResult(existing, result);
    final skillChanged = existing == null || kept != existing;
    if (skillChanged) {
      final skills = _ensureChecksSubMap('skills');
      skills[result.skill.name] = kept.toJson();
    }

    final clearedInProgress = clearSkillCheckInProgress(result.skill);

    var cefrChanged = false;
    final placement = _placementStage();
    if (placement != null) {
      final targetCefr = _higherCefr(storedCefr(), placement.stageCode);
      final currentNivel = _db['nivel'];
      final currentCefr = currentNivel is Map ? currentNivel['cefr'] : null;
      if (currentCefr != targetCefr) {
        ensureNivelCefr()['cefr'] = targetCefr;
        cefrChanged = true;
      }
    }

    return skillChanged || clearedInProgress || cefrChanged;
  }

  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) {
    final inProgress = checkSubMap(_db['checks'], 'inProgress');
    if (inProgress == null) return null;
    return decodeForSkill(
      skill,
      inProgress[skill.name],
      SkillCheckInProgress.fromJson,
      (p) => p.skill,
    );
  }

  void writeSkillCheckInProgress(SkillCheckInProgress progress) {
    final inProgress = _ensureChecksSubMap('inProgress');
    inProgress[progress.skill.name] = progress.toJson();
  }

  List<StageExamResult> get stageExamResults {
    final results = <StageExamResult>[
      for (final item in stageExamEntries(_db['checks']))
        ?decodeStageExam(item),
    ];
    return List<StageExamResult>.unmodifiable(results);
  }

  StageExamResult? latestStageExamResult(CheckLevel stage) {
    StageExamResult? latest;
    for (final result in _readStageExams()) {
      if (result.stage != stage) continue;
      if (latest == null || result.completedAtMs >= latest.completedAtMs) {
        latest = result;
      }
    }
    return latest;
  }

  bool stageExamPassed(CheckLevel stage) =>
      _readStageExams().any((r) => r.stage == stage && r.passed);

  void addStageExamResult(StageExamResult result) {
    final checks = _ensureChecksMap();
    final existing = checks['stageExams'];
    final stageExams = existing is List
        ? List<Object?>.from(existing)
        : <Object?>[];
    stageExams.add(result.toJson());
    checks['stageExams'] = stageExams;
  }

  void advanceAfterStageExam(CheckLevel stage) {
    final targetCefr = _higherCefr(storedCefr(), _nextStageAfter(stage));
    ensureNivelCefr()['cefr'] = targetCefr;
  }

  Map<String, dynamic>? get levelResult {
    final n = _db['nivel'];
    if (!jsTruthy(n) || n is! Map<String, dynamic>) return null;
    final log = n['log'];
    if (log is List) {
      return UnmodifiableMapView<String, dynamic>(<String, dynamic>{
        ...n,
        'log': List<Object?>.unmodifiable(log),
      });
    }
    return UnmodifiableMapView<String, dynamic>(n);
  }
}
