part of 'palabras_store.dart';

extension _PalabrasChecks on PalabrasStore {
  static String? _normalizeCefr(Object? value) {
    if (value is! String) return null;
    final upper = value.trim().toUpperCase();
    return PalabrasStore.cefrLevels.contains(upper) ? upper : null;
  }

  static int _cefrRank(String cefr) => PalabrasStore.cefrLevels.indexOf(cefr);

  static String _higherCefr(String a, String b) =>
      _cefrRank(b) > _cefrRank(a) ? b : a;

  static String _nextStageAfter(CheckLevel stage) => CheckLevel
      .values[(stage.index + 1).clamp(CheckLevel.a1.index, CheckLevel.c2.index)]
      .stageCode;

  String _derivedCheckCefr() {
    if (_db['checks'] is! Map) return PalabrasStore.defaultCefrLevel;
    var level = PalabrasStore.defaultCefrLevel;
    final placement = checkPlacementStage;
    if (placement != null) {
      level = _higherCefr(level, placement.stageCode);
    }
    for (final exam in stageExamResults) {
      if (exam.passed) {
        level = _higherCefr(level, _nextStageAfter(exam.stage));
      }
    }
    return level;
  }

  String _storedCefr() {
    final nivel = _db['nivel'];
    var level = PalabrasStore.defaultCefrLevel;
    if (nivel is Map) {
      level = _normalizeCefr(nivel['cefr']) ?? PalabrasStore.defaultCefrLevel;
      if (jsTruthy(nivel['a1Done'])) {
        level = _higherCefr(level, 'A2');
      }
    }
    return _higherCefr(level, _derivedCheckCefr());
  }

  Map<String, dynamic> _ensureNivelCefr() {
    final existing = _db['nivel'];
    final Map<String, dynamic> nivel;
    if (existing is Map<String, dynamic>) {
      nivel = existing;
    } else if (existing is Map) {
      nivel = Map<String, dynamic>.from(existing);
    } else {
      nivel = <String, dynamic>{};
    }
    nivel['cefr'] = _storedCefr();
    _db['nivel'] = nivel;
    return nivel;
  }

  bool get _a1Done => _cefrRank(_storedCefr()) >= _cefrRank('A2');

  void _markA1Done() {
    final targetCefr = _higherCefr(_storedCefr(), 'A2');
    final existing = _db['nivel'];
    if (existing is Map<String, dynamic> &&
        jsTruthy(existing['a1Done']) &&
        existing['cefr'] == targetCefr) {
      return;
    }
    final nivel = _ensureNivelCefr();
    nivel['cefr'] = targetCefr;
    if (!jsTruthy(nivel['a1Done'])) {
      final t = _now();
      nivel['a1Done'] = t == 0 ? 1 : t;
    }
    _save();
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

  bool _removeInProgressKey(CheckSkill skill) {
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

  Map<CheckSkill, SkillCheckResult> get _skillCheckResults {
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

  SkillCheckResult? _skillCheckResult(CheckSkill skill) {
    final skills = checkSubMap(_db['checks'], 'skills');
    if (skills == null) return null;
    return decodeForSkill(
      skill,
      skills[skill.name],
      SkillCheckResult.fromJson,
      (r) => r.skill,
    );
  }

  void _saveSkillCheckResult(SkillCheckResult result) {
    final existing = skillCheckResult(result.skill);
    final kept = keepBetterSkillResult(existing, result);
    final skillChanged = existing == null || kept != existing;
    if (skillChanged) {
      final skills = _ensureChecksSubMap('skills');
      skills[result.skill.name] = kept.toJson();
    }

    final clearedInProgress = _removeInProgressKey(result.skill);

    var cefrChanged = false;
    final placement = checkPlacementStage;
    if (placement != null) {
      final targetCefr = _higherCefr(_storedCefr(), placement.stageCode);
      final currentNivel = _db['nivel'];
      final currentCefr = currentNivel is Map ? currentNivel['cefr'] : null;
      if (currentCefr != targetCefr) {
        _ensureNivelCefr()['cefr'] = targetCefr;
        cefrChanged = true;
      }
    }

    if (skillChanged || clearedInProgress || cefrChanged) {
      _save();
    }
  }

  SkillCheckInProgress? _skillCheckInProgress(CheckSkill skill) {
    final inProgress = checkSubMap(_db['checks'], 'inProgress');
    if (inProgress == null) return null;
    return decodeForSkill(
      skill,
      inProgress[skill.name],
      SkillCheckInProgress.fromJson,
      (p) => p.skill,
    );
  }

  void _saveSkillCheckInProgress(SkillCheckInProgress progress) {
    final inProgress = _ensureChecksSubMap('inProgress');
    inProgress[progress.skill.name] = progress.toJson();
    _save();
  }

  void _clearSkillCheckInProgress(CheckSkill skill) {
    if (_removeInProgressKey(skill)) {
      _save();
    }
  }

  List<StageExamResult> get _stageExamResults {
    final results = <StageExamResult>[
      for (final item in stageExamEntries(_db['checks']))
        ?decodeStageExam(item),
    ];
    return List<StageExamResult>.unmodifiable(results);
  }

  StageExamResult? _latestStageExamResult(CheckLevel stage) {
    StageExamResult? latest;
    for (final result in stageExamResults) {
      if (result.stage != stage) continue;
      if (latest == null || result.completedAtMs >= latest.completedAtMs) {
        latest = result;
      }
    }
    return latest;
  }

  bool _stageExamPassed(CheckLevel stage) =>
      stageExamResults.any((r) => r.stage == stage && r.passed);

  void _saveStageExamResult(StageExamResult result) {
    final checks = _ensureChecksMap();
    final existing = checks['stageExams'];
    final stageExams = existing is List
        ? List<Object?>.from(existing)
        : <Object?>[];
    stageExams.add(result.toJson());
    checks['stageExams'] = stageExams;

    final savesBefore = _saveCount;
    if (result.passed) {
      if (result.stage == CheckLevel.a1) {
        markA1Done();
      } else {
        final targetCefr = _higherCefr(
          _storedCefr(),
          _nextStageAfter(result.stage),
        );
        _ensureNivelCefr()['cefr'] = targetCefr;
      }
    }
    if (_saveCount == savesBefore) {
      _save();
    }
  }

  Map<String, dynamic>? get _levelResult {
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
