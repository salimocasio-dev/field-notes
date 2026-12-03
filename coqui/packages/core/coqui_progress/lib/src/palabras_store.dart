import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';
import 'package:coqui_progress/src/shared_progress.dart' as shared_store;

/// The learner's progress: historia/palabras.js (the global PAL), ported rule for rule, on a
/// [KeyValueStore] and a [Clock].
///
/// The whole store is the JSON object palabras.js keeps (`db`), held as a map and changed in
/// place as palabras.js changes it, so that a key this code does not know stays where it is
/// and a record the old code left half empty stays half empty. The typed records of
/// coqui_contracts are copies made from it when asked for.
///
/// Day keys and the 4 am cut default to deterministic UTC (with optional [utcOffset]);
/// `palabrasJsScheduler: true` restores palabras.js's local-time scheduler and legacy
/// rules for the recorded replay only.
class PalabrasStore
    implements
        ProgressStore,
        CallProgressStore,
        LanguageProgressStore,
        FlushableProgressStore,
        TownProgressStore,
        LevelProgressStore,
        CheckProgressStore,
        AddedWordsProgressStore {
  /// Loads what is under [storageKey] in [kv] (palabras.js lines 17 to 19), as the old file
  /// does when it starts. [clock] is the old `now()`: `Date.now()` and the `__PAL_NOW` hook.
  ///
  /// When [language] is omitted, runs in legacy single-store mode on [storageKey] with no
  /// migration or shared-key writes (in this mode [minutesOn] tracks only in-memory minutes
  /// added in the current session and returns 0 after restart). When [language] is provided,
  /// stores words and stories under `coqui.<lang>.palabras.v1` and coordinates shared streak
  /// and minutes under [sharedStorageKey] across all stores on the same [kv].
  ///
  /// When [courseWords] is provided, exact course-word matches in legacy `db.extra` are
  /// migrated into `addedWords` on load (saving once if any entry migrated) and on [import].
  PalabrasStore(
    this._kv,
    this._clock, {
    Language? language,
    Iterable<String>? courseWords,
    this._utcOffset = Duration.zero,
    this._palabrasJsIntroMiss = false,
    this._palabrasJsLevel = false,
    this._palabrasJsScheduler = false,
  }) : _language = language ?? Language.spanish,
       _storageKey = language == null
           ? storageKey
           : shared_store.languageStorageKey(language.code),
       _shared = language == null
           ? null
           : shared_store.SharedProgress.forStorage(_kv),
       _onSaved = null,
       _courseWords = courseWords == null
           ? null
           : List<String>.unmodifiable(courseWords) {
    if (language != null) {
      shared_store.migrateLegacySpanish(_kv, _shared!);
    }
    _load();
    _shared?.addListener(_onSharedChanged);
    if (_courseWords != null &&
        _migrateLegacyExtraInPlace(_courseWords).changed) {
      _save();
    }
  }

  /// Internal constructor used by `ProgressStores` so multiple languages share one
  /// [shared_store.SharedProgress] instance and change-notification channel.
  PalabrasStore.withShared(
    this._kv,
    this._clock,
    Language language,
    shared_store.SharedProgress shared, {
    this._onSaved,
    Iterable<String>? courseWords,
    this._utcOffset = Duration.zero,
  }) : _language = language,
       _storageKey = shared_store.languageStorageKey(language.code),
       _shared = shared,
       _courseWords = courseWords == null
           ? null
           : List<String>.unmodifiable(courseWords),
       _palabrasJsIntroMiss = false,
       _palabrasJsLevel = false,
       _palabrasJsScheduler = false {
    _load();
    shared.addListener(_onSharedChanged);
    if (_courseWords != null &&
        _migrateLegacyExtraInPlace(_courseWords).changed) {
      _save();
    }
  }

  /// The legacy key the JSON is kept under when constructed without a [Language].
  static const storageKey = shared_store.legacyStorageKey;

  /// The key cross-language shared progress (streak, minutes, active language) is kept under.
  static const sharedStorageKey = shared_store.sharedStorageKey;

  /// Maximum mastery stage (`etapa` 0..4).
  static const int maxStage = 4;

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

  /// Storage key for a language's word/story store: `coqui.<lang>.palabras.v1`.
  static String storageKeyFor(String languageCode) =>
      shared_store.languageStorageKey(languageCode);

  static const double _day = 864e5; // DAY
  static const int _slow = 2000; // SLOW
  static final RegExp _whitespaceRuns = RegExp(r'\s+');

  static String _normalizeCanonicalWord(String raw) =>
      raw.trim().replaceAll(_whitespaceRuns, ' ');

  final KeyValueStore _kv;
  final Clock _clock;
  final Language _language;
  final String _storageKey;
  final shared_store.SharedProgress? _shared;
  final void Function()? _onSaved;
  final List<String>? _courseWords;
  final Duration _utcOffset;

  /// When true, a wrong intro answer keeps palabras.js's rule (due the next morning, like a
  /// right one). Only the replay of the palabras.js recordings (test/replay_test.dart) sets it;
  /// the app never does.
  final bool _palabrasJsIntroMiss;

  /// When true, omits the default CEFR level in `_db['nivel']` so the store matches
  /// palabras.js byte-for-byte. Only the replay of the palabras.js recordings
  /// (test/replay_test.dart) sets it; the app never does.
  final bool _palabrasJsLevel;

  /// When true, restores palabras.js's local-time scheduler, streak stepping, speaking
  /// unlock threshold, and uncapped same-day spacing. Only the replay of the palabras.js
  /// recordings (test/replay_test.dart) sets it; the app never does.
  final bool _palabrasJsScheduler;
  final Map<String, dynamic> _legacyMinutesByDay = <String, dynamic>{};
  final StreamController<void> _changes = StreamController<void>.broadcast();
  late Map<String, dynamic> _db;
  int _saveCount = 0;

  // ---- palabras.js lines 17 to 23: the store, save, now, nextMorning -------------------------

  void _load() {
    _db = _emptyDb();
    try {
      final t = _kv.read(_storageKey);
      if (t != null && t.isNotEmpty) {
        jsAssign(_db, jsonDecode(t));
      }
    } catch (_) {
      // palabras.js line 18: a store that cannot be read, or is not JSON, is ignored.
    }
    _fixLoaded();
  }

  void _onSharedChanged(Object? source) {
    if (!identical(source, this) && !_changes.isClosed) {
      _changes.add(null);
    }
  }

  Map<String, dynamic> _emptyDb() => <String, dynamic>{
    'palabras': <String, dynamic>{},
    'dias': <String, dynamic>{},
    'cuentos': <String, dynamic>{},
    'ajustes': _defaultAjustes(),
    'minutos': 0,
    'v': 1,
    if (!_palabrasJsLevel) 'nivel': <String, dynamic>{'cefr': defaultCefrLevel},
  };

  Map<String, dynamic> _defaultAjustes() => <String, dynamic>{
    'min': 30,
    'todo': 0,
    'bienvenida': 0,
    'habla': 1,
  };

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
    var level = defaultCefrLevel;
    if (nivel is Map) {
      level = _normalizeCefr(nivel['cefr']) ?? defaultCefrLevel;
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

  // palabras.js line 19
  void _fixLoaded() {
    _db['cuentos'] = jsTruthy(_db['cuentos'])
        ? _db['cuentos']
        : <String, dynamic>{};
    final ajustes = _defaultAjustes();
    jsAssign(ajustes, jsTruthy(_db['ajustes']) ? _db['ajustes'] : null);
    _db['ajustes'] = ajustes;
    if (!_palabrasJsLevel) {
      _ensureNivelCefr();
    }
  }

  // palabras.js: save. A store that cannot be written is ignored: the data stays in memory.
  void _save({bool syncSharedProgress = true}) {
    _saveCount++;
    shared_store.safeWrite(_kv, _storageKey, jsonStringify(_db));
    if (syncSharedProgress) {
      _shared?.setLanguageHasProgress(
        _language.code,
        hasProgress,
        source: this,
      );
    }
    if (!_changes.isClosed) {
      _changes.add(null);
    }
    _onSaved?.call();
  }

  // palabras.js: now
  int _now() => _clock.nowMs();

  // Day boundary: deterministic UTC (shifted by `_utcOffset`), or legacy local time when
  // `_palabrasJsScheduler` is true.
  int _nextMorning(int t) {
    if (_palabrasJsScheduler) {
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      return DateTime(d.year, d.month, d.day, 4).millisecondsSinceEpoch +
          _day.toInt();
    }
    final offsetMs = _utcOffset.inMilliseconds;
    final shifted = DateTime.fromMillisecondsSinceEpoch(
      t + offsetMs,
      isUtc: true,
    );
    final morningShifted = DateTime.utc(
      shifted.year,
      shifted.month,
      shifted.day,
      4,
    ).millisecondsSinceEpoch;
    return morningShifted - offsetMs + _day.toInt();
  }

  // `new Date(t).toISOString().slice(0, 10)`: UTC.
  String _isoDay(int t) => shared_store.isoDayFromMs(t);

  String _dayKey(int t) => _utcOffset == Duration.zero
      ? shared_store.isoDayFromMs(t)
      : shared_store.isoDayFromMs(t + _utcOffset.inMilliseconds);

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
  Map<String, dynamic> get _dias => _db['dias'] as Map<String, dynamic>;
  Map<String, dynamic> get _cuentos => _db['cuentos'] as Map<String, dynamic>;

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

  // x++ on a field
  void _inc(Map<String, dynamic> m, String k) {
    m[k] = jsNumberOut(jsNumberAt(m, k) + 1);
  }

  // db.cuentos[id] || (db.cuentos[id] = {n: 0, primera: t})
  Map<String, dynamic> _cuentoRec(String id, int t) {
    final c = _cuentos[id];
    if (jsTruthy(c)) return c as Map<String, dynamic>;
    return _cuentos[id] = <String, dynamic>{'n': 0, 'primera': t};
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

  /// Persists any unsaved in-memory mutations (such as [heard] calls with
  /// `save: false`) to storage and emits [changes].
  @override
  void flush() => _save();

  /// palabras.js `oida`. By default (`save: false`) it does not save, matching
  /// `oida`: the word is in the store and in [raw] at once, and reaches storage
  /// on [flush] or the next saving call (answer, story, minutes, setting).
  /// Pass `save: true` to persist and emit [changes] immediately.
  @override
  WordRecord heard(String w, {bool save = false}) {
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
    final alreadyGradedToday =
        prevN > 0 &&
        prevUltima.isFinite &&
        _dayKey(prevUltima.toInt()) == _dayKey(t);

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
        if (lastTs == null || _dayKey(lastTs.toInt()) != _dayKey(t)) {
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
          prevDue < t + _day &&
          _dayKey(prevDue.toInt()) == _dayKey(t);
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
        e['due'] = jsNumberOut(t + keptGap * _day);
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
      e['aparcada'] = t + (7 * _day).toInt();
      e['due'] = e['aparcada'];
      e['marca'] = 1;
      e['fallos'] = 0;
      e['etapa'] = jsNumberOut(math.min(jsNumberAt(e, 'etapa'), 2.0));
      e['aciertos'] = <Object?>[];
    }
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => SkillRecord.fromJson(_responde(w, skill.name, ok, ms, intro));

  // ---- palabras.js lines 39 to 44: cuento -----------------------------------------------------

  // palabras.js: cuento. A finished story: every word it brings is heard; each decision is an
  // answer on the ear record.
  @override
  void storyFinished(StoryResult r) {
    final t = _now();
    // a word that was due: this play is its return
    bool pend(String w) {
      final rec = _palabras[w];
      if (!jsTruthy(rec)) return false;
      final ear = _skillOf(rec, 'ear');
      return jsTruthy(ear['due']) && jsNumberAt(ear, 'due') <= t;
    }

    bool named(Decision x) => x.word != null && x.word!.isNotEmpty;

    final ret = <String>{
      for (final x in r.log)
        if (named(x) && pend(x.word!)) x.word!,
    };
    for (final w in [...r.focusWords, ...r.backAgain]) {
      _oida(w);
    }
    for (final x in r.log) {
      if (named(x)) {
        _responde(x.word!, 'ear', x.ok, x.ms, !ret.contains(x.word));
      }
    }
    _db['cuentos'] = jsTruthy(_db['cuentos'])
        ? _db['cuentos']
        : <String, dynamic>{};
    final c = _cuentoRec(r.id, t);
    _inc(c, 'n');
    c['ultima'] = t;
    c['perdido'] = r.lost; // S._lost||0
    if (_shared != null) {
      _shared.recordDayActivity(
        _now(),
        increment: true,
        languageCode: _language.code,
        hasProgress: hasProgress,
        source: this,
      );
      _save(syncSharedProgress: false);
    } else {
      final d = _isoDay(_now());
      _dias[d] = jsNumberOut(
        (jsTruthy(_dias[d]) ? jsToNumber(_dias[d]) : 0) + 1,
      );
      _save();
    }
  }

  // ---- palabras.js lines 47 to 49: presume ----------------------------------------------------

  // palabras.js: presume. The level check: words he is presumed to know start at "se queda",
  // are due for a cold check the next morning, and open for speaking at once. The stories that
  // teach them count as done.
  @override
  void presume(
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

  /// Mirrors [presume] while deterministically spreading initial due dates across
  /// [minDays]..[maxDays] using [rng], marking each word met with no pending re-check.
  @override
  void presumeSpread(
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
        e['due'] = t + days * _day.toInt();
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
      final requestedCefr = _normalizeCefr(cefr) ?? defaultCefrLevel;
      resolvedCefr = _higherCefr(existingCefr, requestedCefr);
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
    if (_shared != null) {
      _shared.recordDayActivity(
        t,
        languageCode: _language.code,
        hasProgress: hasProgress,
        source: this,
      );
      _save(syncSharedProgress: false);
    } else {
      final d = _isoDay(t);
      _dias[d] = jsTruthy(_dias[d]) ? _dias[d] : 1;
      _save();
    }
  }

  @override
  bool isMet(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    return jsTruthy(r['met']);
  }

  @override
  bool needsSessionRecheck(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    return jsTruthy(r['recheck']);
  }

  @override
  void markMet(String w) {
    final existing = _palabras[w];
    if (existing is Map && jsTruthy(existing['met'])) return;
    final r = _rec(w);
    r.remove('agregada');
    r['met'] = true;
    r['recheck'] = true;
    _save();
  }

  @override
  bool isFullyLearned(String w) {
    final r = _palabras[w];
    if (r is! Map) return false;
    final mouth = r['mouth'];
    if (mouth is! Map<String, dynamic>) return false;
    return jsNumberAt(mouth, 'bien') > 0;
  }

  // ---- palabras.js lines 53 to 57: abiertaHabla, oido, minutos, vence, racha ------------------

  // palabras.js: abiertaHabla.
  @override
  bool openForSpeaking(String w) {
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
      if (jsNumberAt(ear, 'etapa') >= maxStage) return true;
      final aciertos = ear['aciertos'];
      if (aciertos is List && aciertos.length >= 2) {
        final days = <String>{};
        for (final ts in aciertos) {
          final n = _finiteTimestamp(ts);
          if (n != null) {
            days.add(_dayKey(n.toInt()));
            if (days.length >= 2) return true;
          }
        }
      }
    }
    return false;
  }

  // palabras.js: oido. Escuchar: how often a piece was heard to the end. Nothing is scored.
  @override
  void listened(String id) {
    _db['oidos'] = jsTruthy(_db['oidos']) ? _db['oidos'] : <String, dynamic>{};
    final oidos = _db['oidos'] as Map<String, dynamic>;
    oidos[id] = jsNumberOut(
      (jsTruthy(oidos[id]) ? jsToNumber(oidos[id]) : 0) + 1,
    );
    _save();
  }

  // palabras.js: minutos
  @override
  void addMinutes(double m) {
    if (_shared != null) {
      _shared.addMinutes(
        m,
        _now(),
        languageCode: _language.code,
        hasProgress: hasProgress,
        source: this,
      );
      _save(syncSharedProgress: false);
      return;
    }
    _db['minutos'] = jsNumberOut(
      (jsTruthy(_db['minutos']) ? jsToNumber(_db['minutos']) : 0) + m,
    );
    final t = _now();
    final d = _isoDay(t);
    _dias[d] = jsTruthy(_dias[d]) ? _dias[d] : 1;
    final prev = jsTruthy(_legacyMinutesByDay[d])
        ? jsToNumber(_legacyMinutesByDay[d])
        : 0.0;
    _legacyMinutesByDay[d] = jsNumberOut(prev + m);
    shared_store.pruneMinutesByDay(_legacyMinutesByDay, t);
    _save();
  }

  bool _isSkillDue(Map<String, dynamic> e, int t) =>
      jsNumberAt(e, 'etapa') > 0 &&
      jsTruthy(e['due']) &&
      jsNumberAt(e, 'due') <= t &&
      !(jsNumberAt(e, 'aparcada') > t);

  // palabras.js: vence. The words whose time has come, most overdue first. `t||now()`: an `at`
  // of 0 is now. A stored record with no `ear` (or `mouth`) makes it throw, as in the old code.
  @override
  List<String> due(Skill skill, {int? at}) {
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

  // palabras.js: racha. How many days in a row, counted back from today.
  @override
  int get streak {
    final shared = _shared;
    if (shared != null) return shared.streak(_now());
    var n = 0;
    if (_palabrasJsScheduler) {
      var d = DateTime.fromMillisecondsSinceEpoch(_now());
      for (;;) {
        final k = _isoDay(d.millisecondsSinceEpoch);
        if (jsTruthy(_dias[k])) {
          n++;
          d = DateTime(
            d.year,
            d.month,
            d.day - 1,
            d.hour,
            d.minute,
            d.second,
            d.millisecond,
          );
        } else {
          break;
        }
      }
      return n;
    }
    var d = DateTime.fromMillisecondsSinceEpoch(_now(), isUtc: true);
    for (;;) {
      final k = _isoDay(d.millisecondsSinceEpoch);
      if (jsTruthy(_dias[k])) {
        n++;
        d = DateTime.utc(d.year, d.month, d.day - 1);
      } else {
        break;
      }
    }
    return n;
  }

  // ---- palabras.js line 58: reset -------------------------------------------------------------

  // palabras.js: reset. Everything goes, unknown keys too.
  @override
  void reset() {
    _db = _emptyDb();
    _legacyMinutesByDay.clear();
    _save();
  }

  // ---- the rest of ProgressStore ---------------------------------------------------------------

  /// The language this store holds progress for.
  @override
  Language get language => _language;

  /// The highest mastery stage (`etapa`) a word can reach (4).
  @override
  int get stageMax => maxStage;

  /// Streak freeze count (not yet active; reserved for future use).
  @override
  int? get streakFreezes => null;

  /// Minutes logged on the UTC calendar day of [day]'s instant (rolling 35-day
  /// window, matching the UTC day keys used by [streak] and [addMinutes]).
  ///
  /// Callers querying a specific calendar day should pass `DateTime.utc(y, m, d)`
  /// or a `DateTime` built from `clock.nowMs()` rather than local midnight in
  /// UTC+ time zones. In legacy single-store mode (`PalabrasStore(kv, clock)`
  /// without `language:`), this reflects only minutes added during the current
  /// session and is not persisted across restarts.
  @override
  double minutesOn(DateTime day) {
    final shared = _shared;
    if (shared != null) return shared.minutesOn(day);
    final v = _legacyMinutesByDay[shared_store.isoDayFromDate(day)];
    return jsTruthy(v) ? jsToNumber(v) : 0;
  }

  /// Whether this language store currently has at least one saved word or story.
  bool get hasProgress => shared_store.dbHasProgress(_db);

  /// Unsubscribes from shared-state notifications and closes [changes].
  void dispose() {
    _shared?.removeListener(_onSharedChanged);
    if (!_changes.isClosed) {
      unawaited(_changes.close());
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  // palabras.js: get db
  @override
  Map<String, dynamic> get raw => UnmodifiableMapView<String, dynamic>(_db);

  @override
  Iterable<WordRecord> get words => [
    for (final r in _palabrasInJsOrder)
      WordRecord.fromJson(r as Map<String, dynamic>),
  ];

  @override
  WordRecord? word(String w) {
    final r = _palabras[w];
    return jsTruthy(r) ? WordRecord.fromJson(r as Map<String, dynamic>) : null;
  }

  @override
  StoryRecord? story(String id) {
    final c = _cuentos[id];
    return jsTruthy(c) ? StoryRecord.fromJson(c as Map<String, dynamic>) : null;
  }

  // app.html yo: d.minutos||0
  @override
  double get minutes {
    final shared = _shared;
    if (shared != null) return shared.minutes;
    return jsTruthy(_db['minutos']) ? jsToNumber(_db['minutos']) : 0;
  }

  // app.html line 185: hecho=id=>!!(db().cuentos[id]&&db().cuentos[id].n). A play is counted by
  // cuento() and by presume(), and both leave `n` at 1 or more.
  @override
  bool played(String id) {
    final c = jsGet(_db['cuentos'], id);
    return jsTruthy(c) && jsTruthy(jsGet(c, 'n'));
  }

  // app.html biblioteca: rd=db().leidos||{} ... leido=!!rd[c]
  @override
  bool hasRead(String id) {
    final rd = jsTruthy(_db['leidos']) ? _db['leidos'] : <String, dynamic>{};
    return jsTruthy(jsGet(rd, id));
  }

  // app.html: marcaLeido. "Completion only: no word record is written." The first time a book is
  // read its id gets the time (the palabras clock) and the store is saved; a book that is already
  // there changes nothing and saves nothing. The `leidos` object is made if it is not there.
  @override
  void markRead(String id) {
    _db['leidos'] = jsTruthy(_db['leidos'])
        ? _db['leidos']
        : <String, dynamic>{};
    final leidos = _db['leidos'] as Map<String, dynamic>;
    if (!jsTruthy(leidos[id])) {
      leidos[id] = _now();
      _save();
    }
  }

  /// Whether the learner has completed [callId] in this language (`db.llamadas`).
  @override
  bool callDone(String callId) {
    if (callId.trim().isEmpty) return false;
    final llamadas = _db['llamadas'];
    if (llamadas is! Map) return false;
    return jsTruthy(llamadas[callId]);
  }

  /// Marks [callId] completed in this language (`db.llamadas`) with the first
  /// completion timestamp from the clock and saves. Idempotent: a call already
  /// marked done changes nothing and saves nothing. Empty/whitespace IDs are
  /// ignored.
  @override
  void markCallDone(String callId) {
    if (callId.trim().isEmpty) return;
    final existing = _db['llamadas'];
    final Map<String, dynamic> llamadas;
    if (existing is Map<String, dynamic>) {
      llamadas = existing;
    } else if (existing is Map) {
      llamadas = Map<String, dynamic>.from(existing);
      _db['llamadas'] = llamadas;
    } else {
      llamadas = <String, dynamic>{};
      _db['llamadas'] = llamadas;
    }
    if (!jsTruthy(llamadas[callId])) {
      final t = _now();
      llamadas[callId] = t == 0 ? 1 : t;
      _save();
    }
  }

  // app.html: AJ()[key], with AJ=()=>db().ajustes. `ajustes` holds min, todo, bienvenida and habla
  // from the start (palabras.js), and any key a page has written (notaHabla).
  @override
  Object? setting(String key) => jsGet(_db['ajustes'], key);

  // app.html: AJ().key=value; PAL.save(). Every write of a setting in app.html is followed by the save.
  @override
  void setSetting(String key, Object value) {
    (_db['ajustes'] as Map<String, dynamic>)[key] = value is num
        ? jsNumberOut(value.toDouble())
        : value;
    _save();
  }

  // app.html palabras: ex=db().extra||[]
  @override
  List<String> get added {
    final x = _db['extra'];
    return jsTruthy(x) ? [for (final w in x as List<dynamic>) w as String] : [];
  }

  // app.html: extra. The value is trimmed as JavaScript trims; an empty one is dropped (nothing is
  // changed or saved); the rest goes to the end of `extra`, with no check for a word that is
  // already there and no limit on the length or the number.
  @override
  void add(String wordOrGoal) {
    final v = jsTrim(wordOrGoal);
    if (v.isEmpty) return;
    _db['extra'] = jsTruthy(_db['extra']) ? _db['extra'] : <Object?>[];
    (_db['extra'] as List<dynamic>).add(v);
    _save();
  }

  // ---- AddedWordsProgressStore (db.addedWords) ------------------------------------------------

  List<AddedWord> _readAddedWords() {
    final rawList = _db['addedWords'];
    if (rawList is! List) return const [];
    final parsed = <AddedWord>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      try {
        parsed.add(AddedWord.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // Skip malformed added word entries gracefully.
      }
    }
    return deduplicateAddedWords(parsed);
  }

  ({String key, Map<String, dynamic> record})? _findWordRecordByKey(
    String key, {
    String? rawWord,
  }) {
    if (key.isEmpty) return null;
    if (rawWord != null && rawWord.isNotEmpty) {
      final exactRaw = _palabras[rawWord];
      if (jsTruthy(exactRaw) && exactRaw is Map<String, dynamic>) {
        return (key: rawWord, record: exactRaw);
      }
    }
    final exact = _palabras[key];
    if (jsTruthy(exact) && exact is Map<String, dynamic>) {
      return (key: key, record: exact);
    }
    for (final entry in _palabras.entries) {
      if (addedWordKey(entry.key) == key &&
          jsTruthy(entry.value) &&
          entry.value is Map<String, dynamic>) {
        return (key: entry.key, record: entry.value as Map<String, dynamic>);
      }
    }
    return null;
  }

  bool _hasEarProgress(Map<String, dynamic> r) {
    final ear = r['ear'];
    if (ear is! Map<String, dynamic>) return false;
    return jsNumberAt(ear, 'etapa') > 0 ||
        jsTruthy(ear['due']) ||
        jsNumberAt(ear, 'n') > 0 ||
        jsTruthy(ear['presunta']);
  }

  bool _isAddedOnlyRecord(Map<String, dynamic> r) =>
      jsTruthy(r['agregada']) &&
      jsNumberAt(r, 'oida') == 0 &&
      !jsTruthy(r['met']) &&
      !(r['ear'] is Map<String, dynamic> &&
          jsTruthy((r['ear'] as Map<String, dynamic>)['presunta']));

  void _scheduleAddedWordRecord(String word, int nowMs) {
    final existing = _findWordRecordByKey(addedWordKey(word), rawWord: word);
    if (existing == null) {
      final r = _rec(word);
      r['agregada'] = 1;
      final ear = _skillOf(r, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
      return;
    }
    if (!_hasEarProgress(existing.record) &&
        jsNumberAt(existing.record, 'oida') == 0) {
      existing.record['earAgregada'] = 1;
      final ear = _ensureSkill(existing.record, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
    }
  }

  @override
  List<AddedWord> get addedWords => _readAddedWords();

  @override
  AddedWord? addedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return null;
    for (final entry in _readAddedWords()) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  @override
  AddedWord addAddedWord(AddedWord entry) {
    final current = _readAddedWords();
    for (final existing in current) {
      if (existing.key == entry.key) return existing;
    }
    final next = [...current, entry];
    _db['addedWords'] = [for (final e in next) e.toJson()];
    _scheduleAddedWordRecord(entry.word, _now());
    _save();
    return entry;
  }

  @override
  AddedWord? editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final key = addedWordKey(word);
    if (key.isEmpty) return null;
    final entries = [..._readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return null;
    final updated = entries[index].copyWith(
      meaning: meaning,
      clearMeaning: clearMeaning,
      sentence: sentence,
      clearSentence: clearSentence,
    );
    if (updated == entries[index]) return entries[index];
    entries[index] = updated;
    _db['addedWords'] = [for (final e in entries) e.toJson()];
    _save();
    return updated;
  }

  @override
  bool removeAddedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return false;
    final entries = [..._readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return false;
    entries.removeAt(index);
    if (entries.isEmpty) {
      _db.remove('addedWords');
    } else {
      _db['addedWords'] = [for (final e in entries) e.toJson()];
    }
    for (final storageKey in [..._palabras.keys]) {
      if (addedWordKey(storageKey) != key) continue;
      final rawRecord = _palabras[storageKey];
      if (!jsTruthy(rawRecord) || rawRecord is! Map<String, dynamic>) continue;
      if (_isAddedOnlyRecord(rawRecord)) {
        _palabras.remove(storageKey);
      } else if (jsTruthy(rawRecord['earAgregada'])) {
        rawRecord.remove('earAgregada');
        rawRecord['ear'] = _skill();
      }
    }
    _save();
    return true;
  }

  /// Migrates exact course-word entries from legacy `db.extra` into
  /// `addedWords` (with [AddedWordSource.migrated]) and schedules them due
  /// today on [Skill.ear], keeping goals and non-matching entries in [added].
  ///
  /// Saves once if `db.extra` or `db.addedWords` changed, and returns the newly
  /// migrated entries (empty if none).
  List<AddedWord> migrateLegacyExtra(Iterable<String> courseWords) {
    final result = _migrateLegacyExtraInPlace(courseWords);
    if (result.changed) {
      _save();
    }
    return List<AddedWord>.unmodifiable(result.migrated);
  }

  ({bool changed, List<AddedWord> migrated}) _migrateLegacyExtraInPlace(
    Iterable<String> courseWords,
  ) {
    final rawExtra = _db['extra'];
    if (rawExtra is! List || rawExtra.isEmpty) {
      return (changed: false, migrated: const <AddedWord>[]);
    }
    final courseByKey = <String, String>{};
    for (final raw in courseWords) {
      final canonical = _normalizeCanonicalWord(raw);
      if (canonical.isEmpty) continue;
      courseByKey.putIfAbsent(addedWordKey(canonical), () => canonical);
    }
    if (courseByKey.isEmpty) {
      return (changed: false, migrated: const <AddedWord>[]);
    }

    final entries = [..._readAddedWords()];
    final existingKeys = {for (final e in entries) e.key};
    final remainingExtra = <Object?>[];
    final migrated = <AddedWord>[];
    var changed = false;
    final nowMs = _now();
    final addedAt = nowMs < 0 ? 0 : nowMs;

    for (final item in rawExtra) {
      if (item is! String) {
        remainingExtra.add(item);
        continue;
      }
      final key = addedWordKey(item);
      if (key.isNotEmpty && courseByKey.containsKey(key)) {
        changed = true;
        if (!existingKeys.contains(key)) {
          final canonical = courseByKey[key]!;
          final added = AddedWord(
            word: canonical,
            source: AddedWordSource.migrated,
            addedAt: addedAt,
          );
          entries.add(added);
          existingKeys.add(key);
          migrated.add(added);
          _scheduleAddedWordRecord(canonical, nowMs);
        }
      } else {
        remainingExtra.add(item);
      }
    }

    if (!changed) {
      return (changed: false, migrated: const <AddedWord>[]);
    }

    if (remainingExtra.isEmpty) {
      _db.remove('extra');
    } else {
      _db['extra'] = remainingExtra;
    }
    if (entries.isNotEmpty) {
      _db['addedWords'] = [for (final e in entries) e.toJson()];
    }
    return (changed: true, migrated: migrated);
  }

  /// The learner's current CEFR level (`'A1'`..`'C2'`), defaulting to [defaultCefrLevel].
  @override
  String get cefrLevel => _storedCefr();

  /// Whether the learner has unlocked A2 or higher (via [markA1Done] or a higher [presume] level).
  @override
  bool get a1Done => _cefrRank(_storedCefr()) >= _cefrRank('A2');

  /// Records that the learner completed A1 (such as passing the A1 stage exam):
  /// upgrades `db.nivel['cefr']` to at least `'A2'` without lowering a higher level,
  /// records `db.nivel['a1Done']` if not yet set, and saves. Idempotent.
  @override
  void markA1Done() {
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

  Map<dynamic, dynamic>? _checksSubMap(String key) {
    final checks = _db['checks'];
    if (checks is! Map) return null;
    final sub = checks[key];
    return sub is Map ? sub : null;
  }

  static T? _decodeForSkill<T>(
    CheckSkill skill,
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
    CheckSkill Function(T) skillOf,
  ) {
    if (raw is! Map) return null;
    try {
      final decoded = fromJson(Map<String, dynamic>.from(raw));
      return skillOf(decoded) == skill ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults {
    final skills = _checksSubMap('skills');
    if (skills == null) return const {};
    final results = <CheckSkill, SkillCheckResult>{};
    for (final skill in CheckSkill.values) {
      final decoded = _decodeForSkill(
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

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) {
    final skills = _checksSubMap('skills');
    if (skills == null) return null;
    return _decodeForSkill(
      skill,
      skills[skill.name],
      SkillCheckResult.fromJson,
      (r) => r.skill,
    );
  }

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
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

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) {
    final inProgress = _checksSubMap('inProgress');
    if (inProgress == null) return null;
    return _decodeForSkill(
      skill,
      inProgress[skill.name],
      SkillCheckInProgress.fromJson,
      (p) => p.skill,
    );
  }

  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    final inProgress = _ensureChecksSubMap('inProgress');
    inProgress[progress.skill.name] = progress.toJson();
    _save();
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    if (_removeInProgressKey(skill)) {
      _save();
    }
  }

  @override
  List<StageExamResult> get stageExamResults {
    final checks = _db['checks'];
    if (checks is! Map) return const [];
    final rawList = checks['stageExams'];
    if (rawList is! List) return const [];
    final results = <StageExamResult>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      try {
        results.add(StageExamResult.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // Ignore malformed stage exam entries.
      }
    }
    return List<StageExamResult>.unmodifiable(results);
  }

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    StageExamResult? latest;
    for (final result in stageExamResults) {
      if (result.stage != stage) continue;
      if (latest == null || result.completedAtMs >= latest.completedAtMs) {
        latest = result;
      }
    }
    return latest;
  }

  @override
  bool stageExamPassed(CheckLevel stage) =>
      stageExamResults.any((r) => r.stage == stage && r.passed);

  @override
  void saveStageExamResult(StageExamResult result) {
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

  /// The stored `nivel` (written by [presume] or initialized with default
  /// CEFR level `'A1'`), or null when `palabrasJsLevel: true` and [presume]
  /// has not run. app.html yo: `db().nivel?"Done: "+db().nivel.historias`.
  @override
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

  /// The text palabras.js would keep under [storageKey]: `JSON.stringify(db)`.
  @override
  String export() => jsonStringify(_db);

  /// Replaces the store with [json], read as palabras.js reads its stored text when it starts
  /// (the defaults, then every key of [json] over them; `cuentos` and `ajustes` made whole),
  /// and saves. Text that is not JSON throws a [FormatException] and the store is left as it was.
  ///
  /// New behaviour: the old code has no import. Its load, which this reuses, ignores text that is
  /// not JSON and starts with an empty store, which would wipe the store here (order 43 uses it).
  @override
  void import(String json) {
    final parsed = jsonDecode(json);
    _db = _emptyDb();
    jsAssign(_db, parsed);
    _fixLoaded();
    if (_courseWords != null) {
      _migrateLegacyExtraInPlace(_courseWords);
    }
    _save();
  }
}
