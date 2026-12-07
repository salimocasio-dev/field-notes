part of 'palabras_store.dart';

extension _PalabrasScheduler on PalabrasStore {
  int _nextMorning(int t) {
    if (_palabrasJsScheduler) {
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      return DateTime(d.year, d.month, d.day, 4).millisecondsSinceEpoch +
          PalabrasStore._day.toInt();
    }
    return _calendar.nextMorning(t);
  }

  double? _finiteTimestamp(Object? v) {
    if (v is bool || !jsTruthy(v)) return null;
    final n = jsToNumber(v);
    return n.isFinite ? n : null;
  }

  Map<String, dynamic> get _palabras => _db['palabras'] as Map<String, dynamic>;
  // Object.values(db.palabras)
  List<dynamic> get _palabrasInJsOrder => [
    for (final k in jsKeys(_palabras)) _palabras[k],
  ];

  // r[sk] / r.ear: reading a field of a record that is not there throws, as in JavaScript.
  Map<String, dynamic> _skillOf(Object? r, String sk) =>
      (r as Map<String, dynamic>)[sk] as Map<String, dynamic>;

  Map<String, dynamic> _ensureSkill(Map<String, dynamic> r, String sk) {
    final existing = r[sk];
    if (existing is Map<String, dynamic>) return existing;
    if (existing is Map) {
      final copy = Map<String, dynamic>.from(existing);
      r[sk] = copy;
      return copy;
    }
    final created = _skill();
    r[sk] = created;
    return created;
  }

  // ---- palabras.js lines 23 and 24: rec, skill ----------------------------------------------

  // palabras.js: skill
  Map<String, dynamic> _skill() => <String, dynamic>{
    'etapa': 0,
    'paso': 1,
    'seguidas': 0,
    'fallos': 0,
    'gap': 0,
    'due': 0,
    'aciertos': <Object?>[],
    'ultima': 0,
    'aparcada': 0,
    'marca': 0,
    'n': 0,
    'bien': 0,
  };

  // palabras.js: rec. It does not save.
  Map<String, dynamic> _rec(String w) {
    final p = _palabras;
    if (!jsTruthy(p[w])) {
      p[w] = <String, dynamic>{
        'w': w,
        'primera': _now(),
        'oida': 0,
        'ear': _skill(),
        'mouth': _skill(),
      };
    }
    return p[w] as Map<String, dynamic>;
  }

  // ---- palabras.js line 26: oida --------------------------------------------------------------

  // palabras.js: oida. It does not save: only a function that follows it does.
  Map<String, dynamic> _oida(String w) {
    final r = _rec(w);
    r.remove('agregada');
    r.remove('earAgregada');
    _inc(r, 'oida');
    final e = _skillOf(r, 'ear');
    if (jsNumberAt(e, 'etapa') < 1) e['etapa'] = 1;
    if (!jsTruthy(e['due'])) {
      e['due'] = _nextMorning(_now());
      e['gap'] = 1;
    }
    return r;
  }

  WordRecord _heard(String w, {bool save = false}) {
    final record = WordRecord.fromJson(_oida(w));
    if (save) _save();
    return record;
  }

  // ---- palabras.js lines 29 to 37: responde ---------------------------------------------------

  // palabras.js: responde
  Map<String, dynamic> _responde(
    String w,
    String sk,
    bool ok,
    int? ms,
    bool intro,
  ) {
    final r = _rec(w);
    final e = sk == Skill.read.name ? _ensureSkill(r, sk) : _skillOf(r, sk);
    final t = _now();
    if (_palabrasJsScheduler) {
      _inc(e, 'n');
      if (ok) _inc(e, 'bien');
      e['ultima'] = t;
      if (intro) {
        _applyIntro(e, t, ok);
        _save();
        return e;
      }
      final prevGap = jsTruthy(e['gap']) ? jsNumberAt(e, 'gap') : 0.0;
      if (ok) {
        _applyNormalSuccess(e, t, ms, prevGap, allowEarlyScaling: false);
      } else {
        _applyMiss(e, t, prevGap);
      }
      _save();
      return e;
    }

    final prevN = jsNumberAt(e, 'n');
    final prevUltima = jsNumberAt(e, 'ultima');
    final prevGap = jsTruthy(e['gap']) ? jsNumberAt(e, 'gap') : 0.0;
    final prevDue = jsTruthy(e['due']) ? jsNumberAt(e, 'due') : 0.0;
    final prevFallos = jsNumberAt(e, 'fallos');
    final wasRecheck = sk == Skill.ear.name && jsTruthy(r['recheck']);
    final today = _calendar.dayKey(t);
    final alreadyGradedToday =
        prevN > 0 &&
        prevUltima.isFinite &&
        _calendar.dayKey(prevUltima.toInt()) == today;

    if (wasRecheck && ok) {
      r.remove('recheck');
      _inc(e, 'n');
      _inc(e, 'bien');
      e['ultima'] = t;
      e['fallos'] = 0;
      if (jsNumberAt(e, 'etapa') < 2) e['etapa'] = 2;
      if (!jsTruthy(e['gap'])) e['gap'] = 1;
      if (!jsTruthy(e['due']) || jsNumberAt(e, 'due') <= t) {
        e['due'] = _nextMorning(t);
      }
      if (!intro) {
        final aciertos = e['aciertos'] as List<dynamic>;
        final lastTs = aciertos.isEmpty
            ? null
            : _finiteTimestamp(aciertos.last);
        if (lastTs == null || _calendar.dayKey(lastTs.toInt()) != today) {
          aciertos.add(t);
        }
      }
      _save();
      return e;
    }

    if (alreadyGradedToday && ok) {
      final isParked = jsNumberAt(e, 'aparcada') > t;
      final dueLaterToday =
          !isParked &&
          prevDue.isFinite &&
          prevDue > t &&
          // Only project timestamps within the next review boundary. Imports
          // can contain finite due values beyond DateTime's supported range.
          prevDue < _calendar.nextMorning(t) &&
          _calendar.dayKey(prevDue.toInt()) == today;
      if (prevFallos == 0 &&
          (prevDue == 0 || (prevDue > t && (intro || !dueLaterToday)))) {
        return e;
      }
      _inc(e, 'n');
      _inc(e, 'bien');
      e['ultima'] = t;
      e['fallos'] = 0;
      final keptGap = prevGap > 0 ? prevGap : 1.0;
      e['gap'] = jsNumberOut(keptGap);
      if (intro) {
        e['due'] = _nextMorning(t);
      } else {
        e['due'] = jsNumberOut(t + keptGap * PalabrasStore._day);
      }
      _save();
      return e;
    }

    if (intro) {
      _inc(e, 'n');
      if (ok) _inc(e, 'bien');
      e['ultima'] = t;
      _applyIntro(e, t, ok);
      _save();
      return e;
    }

    _inc(e, 'n');
    if (ok) {
      _inc(e, 'bien');
      e['ultima'] = t;
      _applyNormalSuccess(
        e,
        t,
        ms,
        prevGap,
        allowEarlyScaling: true,
        prevN: prevN,
        prevUltima: prevUltima,
        prevDue: prevDue,
      );
    } else {
      e['ultima'] = t;
      _applyMiss(e, t, prevGap);
    }
    _save();
    return e;
  }

  void _applyIntro(Map<String, dynamic> e, int t, bool ok) {
    if (ok && jsNumberAt(e, 'etapa') < 2) e['etapa'] = 2;
    if (jsNumberAt(e, 'etapa') < 1) e['etapa'] = 1;
    if (!jsTruthy(e['due'])) {
      e['due'] = _nextMorning(t);
      e['gap'] = 1;
    }
    // Coquí, not palabras.js: a missed word comes back sooner than a right one (back later in
    // this session), unless parked.
    if (!ok && !_palabrasJsIntroMiss && !(jsNumberAt(e, 'aparcada') > t)) {
      e['due'] = t + 10 * 60000;
    }
  }

  void _applyNormalSuccess(
    Map<String, dynamic> e,
    int t,
    int? ms,
    double prevGap, {
    required bool allowEarlyScaling,
    double prevN = 0,
    double prevUltima = 0,
    double prevDue = 0,
  }) {
    e['fallos'] = 0;
    _inc(e, 'seguidas');
    if (jsNumberAt(e, 'seguidas') >= 2 && jsNumberAt(e, 'paso') < 4) {
      _inc(e, 'paso');
      e['seguidas'] = 0;
    }
    final slow = ms != null && ms > PalabrasStore._slow;
    // right but slow: counts as right, the gap is not stretched
    if (!slow) {
      if (allowEarlyScaling &&
          prevN > 0 &&
          prevUltima.isFinite &&
          prevUltima > 0 &&
          prevGap > 0 &&
          prevDue > 0 &&
          t < prevDue) {
        final elapsed = (t - prevUltima) / PalabrasStore._day;
        final fraction = (elapsed / prevGap).clamp(0.0, 1.0);
        final factor = 1.0 + (2.5 - 1.0) * fraction;
        e['gap'] = jsNumberOut(math.max(1.0, prevGap * factor));
      } else if (allowEarlyScaling &&
          prevN == 0 &&
          jsTruthy(e['presunta']) &&
          prevGap > 0 &&
          prevDue > 0 &&
          t < prevDue) {
        final waitStart = prevDue - prevGap * PalabrasStore._day;
        final elapsed = (t - waitStart) / PalabrasStore._day;
        final fraction = (elapsed / prevGap).clamp(0.0, 1.0);
        final factor = 1.0 + (2.5 - 1.0) * fraction;
        e['gap'] = jsNumberOut(math.max(1.0, prevGap * factor));
      } else {
        final gap = prevGap > 0 ? prevGap : 1.0;
        e['gap'] = jsNumberOut(math.max(1.0, gap * 2.5));
      }
    }
    (e['aciertos'] as List<dynamic>).add(t);
    e['due'] = jsNumberOut(t + jsNumberAt(e, 'gap') * PalabrasStore._day);
    if (jsNumberAt(e, 'etapa') < 2) e['etapa'] = 2;
    final a = e['aciertos'] as List<dynamic>;
    // aciertos.length>=1
    if (jsNumberAt(e, 'etapa') < 3 && a.isNotEmpty) e['etapa'] = 3;
    if (a.length >= 3 &&
        jsToNumber(a[a.length - 1]) - jsToNumber(a[0]) >=
            14 * PalabrasStore._day) {
      e['etapa'] = 4;
    }
  }

  void _applyMiss(Map<String, dynamic> e, int t, double prevGap) {
    e['seguidas'] = 0;
    _inc(e, 'fallos');
    if (jsNumberAt(e, 'paso') > 1) {
      e['paso'] = jsNumberOut(jsNumberAt(e, 'paso') - 1);
    }
    if (jsNumberAt(e, 'etapa') > 3) e['etapa'] = 3;
    final gap = prevGap > 0 ? prevGap : 1.0;
    e['gap'] = jsNumberOut(math.max(1.0, gap / 3));
    // back later in this session, and sooner after it
    e['due'] = t + 10 * 60000;
    if (jsNumberAt(e, 'fallos') >= 3) {
      // parked for a week; flagged
      e['aparcada'] = t + (7 * PalabrasStore._day).toInt();
      e['due'] = e['aparcada'];
      e['marca'] = 1;
      e['fallos'] = 0;
      e['etapa'] = jsNumberOut(math.min(jsNumberAt(e, 'etapa'), 2.0));
      e['aciertos'] = <Object?>[];
    }
  }

  SkillRecord _answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => SkillRecord.fromJson(_responde(w, skill.name, ok, ms, intro));

  // ---- palabras.js lines 47 to 49: presume ----------------------------------------------------

  // palabras.js: presume. The level check: words he is presumed to know start at "se queda",
  // are due for a cold check the next morning, and open for speaking at once. The stories that
  // teach them count as done.
  void _presume(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    String? cefr,
  }) {
    final t = _now();
    for (final w in words) {
      final r = _rec(w);
      r.remove('agregada');
      r.remove('earAgregada');
      final e = _skillOf(r, 'ear');
      if (jsNumberAt(e, 'etapa') < 3) {
        e['etapa'] = 3;
        e['paso'] = jsNumberOut(math.max(jsNumberAt(e, 'paso'), 2.0));
        e['gap'] = 1;
        e['due'] = _nextMorning(t);
        e['presunta'] = 1;
      }
    }
    _finishPresume(t, stories, log, cefr);
  }

  void _presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
    String? cefr,
  }) {
    if (minDays < 1) {
      throw ArgumentError.value(minDays, 'minDays', 'must be >= 1');
    }
    if (maxDays < minDays) {
      throw ArgumentError.value(maxDays, 'maxDays', 'must be >= minDays');
    }
    final t = _now();
    final span = maxDays - minDays + 1;
    for (final w in words) {
      final r = _rec(w);
      r.remove('agregada');
      r.remove('earAgregada');
      r['met'] = true;
      r.remove('recheck');
      final e = _skillOf(r, 'ear');
      if (jsNumberAt(e, 'etapa') < 3) {
        final offset = (rng.next() * span).floor().clamp(0, span - 1);
        final days = minDays + offset;
        e['etapa'] = 3;
        e['paso'] = jsNumberOut(math.max(jsNumberAt(e, 'paso'), 2.0));
        e['gap'] = days;
        e['due'] = t + days * PalabrasStore._day.toInt();
        e['presunta'] = 1;
      }
    }
    _finishPresume(t, stories, log, cefr);
  }

  void _finishPresume(
    int t,
    List<String> stories,
    List<Object?> log,
    String? cefr,
  ) {
    for (final id in stories) {
      final c = _cuentoRec(id, t);
      if (!jsTruthy(c['n'])) {
        c['n'] = 1;
        c['ultima'] = t;
        c['presunto'] = 1;
      }
    }
    final existingNivel = _db['nivel'];
    final String? resolvedCefr;
    if (_palabrasJsLevel) {
      resolvedCefr = (cefr != null && cefr.isNotEmpty) ? cefr : null;
    } else {
      final existingCefr = _storedCefr();
      final requestedCefr =
          _PalabrasChecks._normalizeCefr(cefr) ??
          PalabrasStore.defaultCefrLevel;
      resolvedCefr = _PalabrasChecks._higherCefr(existingCefr, requestedCefr);
    }
    final nextNivel = <String, dynamic>{
      't': t,
      'log': [...log],
      'historias': stories.length,
      'cefr': ?resolvedCefr,
    };
    if (!_palabrasJsLevel && existingNivel is Map) {
      for (final entry in existingNivel.entries) {
        final key = entry.key;
        if (key is String && !nextNivel.containsKey(key)) {
          nextNivel[key] = entry.value;
        }
      }
    }
    _db['nivel'] = nextNivel;
    final dayKey = _activityCalendar.dayKey(t);
    if (_shared != null) {
      _shared.recordDayActivity(
        dayKey,
        languageCode: _language.code,
        hasProgress: hasProgress,
        source: this,
      );
      _save(syncSharedProgress: false);
    } else {
      _dias[dayKey] = jsTruthy(_dias[dayKey]) ? _dias[dayKey] : 1;
      _save();
    }
  }

  bool _isMet(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    return jsTruthy(r['met']);
  }

  bool _needsSessionRecheck(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    return jsTruthy(r['recheck']);
  }

  void _markMet(String w) {
    final existing = _palabras[w];
    if (existing is Map && jsTruthy(existing['met'])) return;
    final r = _rec(w);
    r.remove('agregada');
    r['met'] = true;
    r['recheck'] = true;
    _save();
  }

  bool _isFullyLearned(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    final mouth = r['mouth'];
    if (mouth is! Map<String, dynamic>) return false;
    return jsNumberAt(mouth, 'bien') > 0;
  }

  // palabras.js: abiertaHabla.
  bool _openForSpeaking(String w) {
    final r = _palabras[w];
    if (!jsTruthy(r)) return false;
    final m = r as Map<String, dynamic>;
    final ear = m['ear'];
    final mouth = m['mouth'];
    if (_palabrasJsScheduler) {
      if (jsTruthy(ear) &&
          jsNumberAt(ear as Map<String, dynamic>, 'etapa') >= 3) {
        return true;
      }
      return jsTruthy(mouth) &&
          jsNumberAt(mouth as Map<String, dynamic>, 'n') > 0;
    }
    if (jsTruthy(mouth) && jsNumberAt(mouth as Map<String, dynamic>, 'n') > 0) {
      return true;
    }
    if (ear is Map<String, dynamic>) {
      if (jsTruthy(ear['presunta'])) return true;
      if (jsNumberAt(ear, 'etapa') >= PalabrasStore.maxStage) return true;
      final aciertos = ear['aciertos'];
      if (aciertos is List && aciertos.length >= 2) {
        final days = <String>{};
        for (final ts in aciertos) {
          final n = _finiteTimestamp(ts);
          if (n != null) {
            days.add(_calendar.dayKey(n.toInt()));
            if (days.length >= 2) return true;
          }
        }
      }
    }
    return false;
  }

  bool _isSkillDue(Map<String, dynamic> e, int t) =>
      jsNumberAt(e, 'etapa') > 0 &&
      jsTruthy(e['due']) &&
      jsNumberAt(e, 'due') <= t &&
      !(jsNumberAt(e, 'aparcada') > t);

  // palabras.js: vence. The words whose time has come, most overdue first. `t||now()`: an `at`
  // of 0 is now. A stored record with no `ear` (or `mouth`) makes it throw, as in the old code.
  List<String> _due(Skill skill, {int? at}) {
    final t = (at != null && at != 0) ? at : _now();
    final sk = skill.name;
    final rs = _palabrasInJsOrder.where((r) {
      if (skill == Skill.read) {
        final rawSkill = (r as Map<String, dynamic>)[sk];
        if (rawSkill is! Map<String, dynamic>) return false;
        return _isSkillDue(rawSkill, t);
      }
      return _isSkillDue(_skillOf(r, sk), t);
    }).toList();
    mergeSort<dynamic>(
      rs,
      compare: (a, b) {
        final d =
            jsNumberAt(_skillOf(a, sk), 'due') -
            jsNumberAt(_skillOf(b, sk), 'due');
        return d > 0 ? 1 : (d < 0 ? -1 : 0);
      },
    );
    return [for (final r in rs) (r as Map<String, dynamic>)['w'] as String];
  }

  Iterable<WordRecord> get _words => [
    for (final r in _palabrasInJsOrder)
      WordRecord.fromJson(r as Map<String, dynamic>),
  ];

  WordRecord? _word(String w) {
    final r = _palabras[w];
    return jsTruthy(r) ? WordRecord.fromJson(r as Map<String, dynamic>) : null;
  }
}
