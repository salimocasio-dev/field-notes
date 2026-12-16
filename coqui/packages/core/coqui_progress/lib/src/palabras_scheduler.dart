import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';
import 'package:coqui_progress/src/palabras_word_records.dart';
import 'package:coqui_progress/src/study_calendar.dart';

/// Updates word records and computes review dates on the store's study calendar.
class PalabrasScheduler {
  PalabrasScheduler(
    this._records,
    this._clock,
    this._calendar, {
    required bool legacyIntroMiss,
    required bool legacyScheduler,
  }) : _palabrasJsIntroMiss = legacyIntroMiss,
       _palabrasJsScheduler = legacyScheduler;

  static const int maxStage = 4;
  static const double _day = 864e5; // DAY
  static const int _slow = 2000; // SLOW
  static const int _retryDelay = 10 * 60000;
  static const int _legacyParkDuration = 7 * 86400000;

  final PalabrasWordRecords _records;
  final Clock _clock;
  final StudyCalendar _calendar;
  final bool _palabrasJsIntroMiss;
  final bool _palabrasJsScheduler;

  /// Restores retry dates overwritten by the legacy seven-day park.
  static void clearLegacyParks(Object? words) {
    if (words is! Map<String, dynamic>) return;
    for (final word in words.values) {
      if (word is! Map<String, dynamic>) continue;
      for (final skill in Skill.values) {
        final record = word[skill.name];
        if (record is! Map<String, dynamic>) continue;
        final park = record['aparcada'];
        if (park is! num || !park.isFinite || park <= 0) continue;
        record['aparcada'] = 0;
        final retryDue = park - _legacyParkDuration + _retryDelay;
        if (record['due'] == park && retryDue > 0) {
          record['due'] = retryDue;
        }
      }
    }
  }

  int _nextMorning(int t) {
    if (_palabrasJsScheduler) {
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      return DateTime(d.year, d.month, d.day, 4).millisecondsSinceEpoch +
          _day.toInt();
    }
    return _calendar.nextMorning(t);
  }

  double? _finiteTimestamp(Object? v) {
    if (v is bool || !jsTruthy(v)) return null;
    final n = jsToNumber(v);
    return n.isFinite ? n : null;
  }

  // ---- palabras.js line 26: oida --------------------------------------------------------------

  // palabras.js: oida. It does not save: only a function that follows it does.
  Map<String, dynamic> hear(String w) {
    final r = _records.ensureWord(w);
    r.remove('agregada');
    r.remove('earAgregada');
    jsIncrement(r, 'oida');
    final e = _records.skillOf(r, 'ear');
    if (jsNumberAt(e, 'etapa') < 1) e['etapa'] = 1;
    if (!jsTruthy(e['due'])) {
      e['due'] = _nextMorning(_clock.nowMs());
      e['gap'] = 1;
    }
    return r;
  }

  /// Whether a story decision is a return of a previously due word.
  bool isStoryReturn(String word, int at) {
    final record = _records.scheduledWord(word);
    if (!jsTruthy(record)) return false;
    final ear = _records.skillOf(record, 'ear');
    return jsTruthy(ear['due']) && jsNumberAt(ear, 'due') <= at;
  }

  // ---- palabras.js lines 29 to 37: responde ---------------------------------------------------

  // palabras.js: responde
  ({Map<String, dynamic> record, bool changed}) grade(
    String w,
    Skill skill, {
    required bool ok,
    required int? ms,
    required bool intro,
  }) {
    final sk = skill.name;
    final r = _records.ensureWord(w);
    final e = sk == Skill.read.name
        ? _records.ensureSkill(r, sk)
        : _records.skillOf(r, sk);
    final t = _clock.nowMs();
    if (_palabrasJsScheduler) {
      jsIncrement(e, 'n');
      if (ok) jsIncrement(e, 'bien');
      e['ultima'] = t;
      if (intro) {
        _applyIntro(e, t, ok);
        return (record: e, changed: true);
      }
      final prevGap = jsTruthy(e['gap']) ? jsNumberAt(e, 'gap') : 0.0;
      if (ok) {
        _applyNormalSuccess(e, t, ms, prevGap, allowEarlyScaling: false);
      } else {
        _applyMiss(e, t, prevGap);
      }
      return (record: e, changed: true);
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
      jsIncrement(e, 'n');
      jsIncrement(e, 'bien');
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
      return (record: e, changed: true);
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
        return (record: e, changed: false);
      }
      jsIncrement(e, 'n');
      jsIncrement(e, 'bien');
      e['ultima'] = t;
      e['fallos'] = 0;
      final keptGap = prevGap > 0 ? prevGap : 1.0;
      e['gap'] = jsNumberOut(keptGap);
      if (intro) {
        e['due'] = _nextMorning(t);
      } else {
        e['due'] = jsNumberOut(t + keptGap * _day);
      }
      return (record: e, changed: true);
    }

    if (intro) {
      jsIncrement(e, 'n');
      if (ok) jsIncrement(e, 'bien');
      e['ultima'] = t;
      _applyIntro(e, t, ok);
      return (record: e, changed: true);
    }

    jsIncrement(e, 'n');
    if (ok) {
      jsIncrement(e, 'bien');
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
    return (record: e, changed: true);
  }

  void _applyIntro(Map<String, dynamic> e, int t, bool ok) {
    if (ok && jsNumberAt(e, 'etapa') < 2) e['etapa'] = 2;
    if (jsNumberAt(e, 'etapa') < 1) e['etapa'] = 1;
    if (!jsTruthy(e['due'])) {
      e['due'] = _nextMorning(t);
      e['gap'] = 1;
    }
    // Coquí brings a missed intro word back later in the session. Replay can retain a park.
    if (!ok && !_palabrasJsIntroMiss && !(jsNumberAt(e, 'aparcada') > t)) {
      e['due'] = t + _retryDelay;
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
    jsIncrement(e, 'seguidas');
    if (jsNumberAt(e, 'seguidas') >= 2 && jsNumberAt(e, 'paso') < 4) {
      jsIncrement(e, 'paso');
      e['seguidas'] = 0;
    }
    final slow = ms != null && ms > _slow;
    // right but slow: counts as right, the gap is not stretched
    if (!slow) {
      if (allowEarlyScaling &&
          prevN > 0 &&
          prevUltima.isFinite &&
          prevUltima > 0 &&
          prevGap > 0 &&
          prevDue > 0 &&
          t < prevDue) {
        final elapsed = (t - prevUltima) / _day;
        final fraction = (elapsed / prevGap).clamp(0.0, 1.0);
        final factor = 1.0 + (2.5 - 1.0) * fraction;
        e['gap'] = jsNumberOut(math.max(1.0, prevGap * factor));
      } else if (allowEarlyScaling &&
          prevN == 0 &&
          jsTruthy(e['presunta']) &&
          prevGap > 0 &&
          prevDue > 0 &&
          t < prevDue) {
        final waitStart = prevDue - prevGap * _day;
        final elapsed = (t - waitStart) / _day;
        final fraction = (elapsed / prevGap).clamp(0.0, 1.0);
        final factor = 1.0 + (2.5 - 1.0) * fraction;
        e['gap'] = jsNumberOut(math.max(1.0, prevGap * factor));
      } else {
        final gap = prevGap > 0 ? prevGap : 1.0;
        e['gap'] = jsNumberOut(math.max(1.0, gap * 2.5));
      }
    }
    (e['aciertos'] as List<dynamic>).add(t);
    e['due'] = jsNumberOut(t + jsNumberAt(e, 'gap') * _day);
    if (jsNumberAt(e, 'etapa') < 2) e['etapa'] = 2;
    final a = e['aciertos'] as List<dynamic>;
    // aciertos.length>=1
    if (jsNumberAt(e, 'etapa') < 3 && a.isNotEmpty) e['etapa'] = 3;
    if (a.length >= 3 &&
        jsToNumber(a[a.length - 1]) - jsToNumber(a[0]) >= 14 * _day) {
      e['etapa'] = 4;
    }
  }

  void _applyMiss(Map<String, dynamic> e, int t, double prevGap) {
    e['seguidas'] = 0;
    jsIncrement(e, 'fallos');
    if (jsNumberAt(e, 'paso') > 1) {
      e['paso'] = jsNumberOut(jsNumberAt(e, 'paso') - 1);
    }
    if (jsNumberAt(e, 'etapa') > 3) e['etapa'] = 3;
    final gap = prevGap > 0 ? prevGap : 1.0;
    e['gap'] = jsNumberOut(math.max(1.0, gap / 3));
    // back later in this session, and sooner after it
    e['due'] = t + _retryDelay;
    if (jsNumberAt(e, 'fallos') >= 3) {
      if (_palabrasJsScheduler) {
        e['aparcada'] = t + _legacyParkDuration;
        e['due'] = e['aparcada'];
      } else {
        e['aparcada'] = 0;
      }
      e['marca'] = 1;
      e['fallos'] = 0;
      e['etapa'] = jsNumberOut(math.min(jsNumberAt(e, 'etapa'), 2.0));
      e['aciertos'] = <Object?>[];
    }
  }

  // ---- palabras.js lines 47 to 49: presume ----------------------------------------------------

  // palabras.js: presume. The level check: words he is presumed to know start at "se queda",
  // are due for a cold check the next morning, and open for speaking at once.
  int presume(List<String> words) {
    final t = _clock.nowMs();
    for (final w in words) {
      final r = _records.ensureWord(w);
      r.remove('agregada');
      r.remove('earAgregada');
      final e = _records.skillOf(r, 'ear');
      if (jsNumberAt(e, 'etapa') < 3) {
        e['etapa'] = 3;
        e['paso'] = jsNumberOut(math.max(jsNumberAt(e, 'paso'), 2.0));
        e['gap'] = 1;
        e['due'] = _nextMorning(t);
        e['presunta'] = 1;
      }
    }
    return t;
  }

  int presumeSpread(
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  }) {
    _validateSpreadRange(minDays, maxDays);
    final t = _clock.nowMs();
    for (final w in words) {
      final r = _records.ensureWord(w);
      r.remove('agregada');
      r.remove('earAgregada');
      r['met'] = true;
      r.remove('recheck');
      final e = _records.skillOf(r, 'ear');
      if (jsNumberAt(e, 'etapa') < 3) {
        final days = _drawSpreadDays(rng, minDays, maxDays);
        e['etapa'] = 3;
        e['paso'] = jsNumberOut(math.max(jsNumberAt(e, 'paso'), 2.0));
        e['gap'] = days;
        e['due'] = t + days * _day.toInt();
        e['presunta'] = 1;
      }
    }
    return t;
  }

  List<String> presumeSkillSpread(
    Skill skill,
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  }) {
    if (skill != Skill.read && skill != Skill.mouth) {
      throw ArgumentError.value(skill, 'skill', 'must be read or mouth');
    }
    _validateSpreadRange(minDays, maxDays);
    final t = _clock.nowMs();
    final sk = skill.name;
    final placed = <String>[];
    for (final word in words) {
      final existing = _records.scheduledWord(word);
      final target = existing is Map ? existing[sk] : null;
      if (target is Map<String, dynamic> &&
          !SkillRecord.fromJson(target).isUntouched) {
        continue;
      }

      final record = _records.ensureWord(word, at: t);
      final schedule = _records.ensureSkill(record, sk);
      // Older untouched records can omit fields used by grading.
      for (final field in PalabrasWordRecords.newSkill().entries) {
        schedule[field.key] ??= field.value;
      }
      final days = _drawSpreadDays(rng, minDays, maxDays);
      schedule['etapa'] = 3;
      schedule['paso'] = 2;
      schedule['presunta'] = 1;
      schedule['gap'] = days;
      schedule['due'] = t + days * _day.toInt();
      placed.add(word);
    }
    return placed;
  }

  static void _validateSpreadRange(int minDays, int maxDays) {
    if (minDays < 1) {
      throw ArgumentError.value(minDays, 'minDays', 'must be >= 1');
    }
    if (maxDays < minDays) {
      throw ArgumentError.value(maxDays, 'maxDays', 'must be >= minDays');
    }
  }

  static int _drawSpreadDays(Rng rng, int minDays, int maxDays) {
    final span = maxDays - minDays + 1;
    final offset = (rng.next() * span).floor().clamp(0, span - 1);
    return minDays + offset;
  }

  bool isMet(String w) {
    final r = _records.scheduledWord(w);
    if (r is! Map) return false;
    return jsTruthy(r['met']);
  }

  bool needsSessionRecheck(String w) {
    final r = _records.scheduledWord(w);
    if (r is! Map) return false;
    return jsTruthy(r['recheck']);
  }

  bool markMet(String w) {
    final existing = _records.scheduledWord(w);
    if (existing is Map && jsTruthy(existing['met'])) return false;
    final r = _records.ensureWord(w);
    r.remove('agregada');
    r['met'] = true;
    r['recheck'] = true;
    return true;
  }

  bool isFullyLearned(String w) {
    final r = _records.scheduledWord(w);
    if (r is! Map) return false;
    final mouth = r['mouth'];
    if (mouth is! Map<String, dynamic>) return false;
    return jsNumberAt(mouth, 'bien') > 0;
  }

  // palabras.js: abiertaHabla.
  bool openForSpeaking(String w) {
    final r = _records.scheduledWord(w);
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
      if (jsNumberAt(ear, 'etapa') >= maxStage) return true;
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
  List<String> due(Skill skill, {int? at}) {
    final t = (at != null && at != 0) ? at : _clock.nowMs();
    final sk = skill.name;
    final rs = _records.inJsOrder.where((r) {
      if (skill == Skill.read) {
        final rawSkill = (r as Map<String, dynamic>)[sk];
        if (rawSkill is! Map<String, dynamic>) return false;
        return _isSkillDue(rawSkill, t);
      }
      return _isSkillDue(_records.skillOf(r, sk), t);
    }).toList();
    mergeSort<dynamic>(
      rs,
      compare: (a, b) {
        final d =
            jsNumberAt(_records.skillOf(a, sk), 'due') -
            jsNumberAt(_records.skillOf(b, sk), 'due');
        return d > 0 ? 1 : (d < 0 ? -1 : 0);
      },
    );
    return [for (final r in rs) (r as Map<String, dynamic>)['w'] as String];
  }
}
