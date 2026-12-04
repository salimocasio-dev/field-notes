import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/src/fake_platform.dart';

/// A progress store in memory, holding today's JSON shape (palabras.js, `db`).
///
/// It is NOT the scheduler (that is order 16, coqui_progress). What it does:
/// - Loads and resets as palabras.js does: the defaults
///   `{palabras:{}, dias:{}, cuentos:{}, ajustes:{min:30,todo:0,bienvenida:0,habla:1}, minutos:0, v:1, nivel:{cefr:'A1'}}`,
///   with a given JSON laid over them; unknown keys are kept, on every key of the store and of each record.
/// - [heard]: makes the record if new (primera = now), `oida` + 1, ear `etapa` at least 1.
/// - [answer]: `n` + 1, `bien` + 1 when right, `ultima` = now; `etapa` at least 2 when right, at least 1 when not.
/// - [storyFinished]: [heard] for its focus and back-again words, [answer] (ear) for each decision with a word,
///   the story's record (`n` + 1, `primera`, `ultima`, `perdido` = lost), and the day's count + 1.
/// - [presume]: each word's ear at `etapa` 3 (`paso` at least 2, `presunta` 1) when it was lower; each story
///   with no plays counted as played once (`presunto` 1); `nivel` = {t, log, historias, cefr} (optional `cefr`
///   defaults to `'A1'`, never lowering a higher stored CEFR level and preserving `a1Done` and extra fields).
/// - [LevelProgressStore]: exposes [cefrLevel], [a1Done], and [markA1Done].
/// - [AddedWordsProgressStore]: exposes [addedWords], [addedWord], [addAddedWord], [editAddedWord], and
///   [removeAddedWord]; adding a word schedules it due today on [Skill.ear] (preserving existing progress
///   if already tracked) and removing an added-only word takes it out of Repaso.
/// - [CheckProgressStore]: keeps level-check results, resumable mid-skill state, and stage-exam results under
///   `db.checks` as `{skills: {<skill>: result}, inProgress: {<skill>: progress}, stageExams: [result, ...]}`,
///   the shape coqui_progress writes, so saves are interchangeable. `checks` is absent until something is
///   written; the level ([cefrLevel]) also counts the placement from four skills and passed stage exams, on
///   load and import as well as on save, and never goes down.
/// - [due] is PAL.vence over the records as they stand; [openForSpeaking] is PAL.abiertaHabla.
/// - [listened] (`oidos`), [markRead] (`leidos`: the time, once), [add] (`extra`),
///   settings (`ajustes`), [export], [import], [reset], as palabras.js and app.html keep them.
/// - [StreakDayProgressStore]: [addLearningMinutes] adds total and daily minutes, and [recordStreakDay]
///   marks today as active once. The legacy [addMinutes] does both.
/// - Day keys use the local calendar date of [Clock.nowMs]. [minutesOn] uses the supplied date fields
///   directly. [streak] counts consecutive active dates ending today or, before today's activity, yesterday.
/// - [hasProgress] checks for stored words, stories, or valid check attempts.
///
/// What it does NOT do: no gaps, no `due` dates, no steps (`paso` on answers), no runs (`seguidas`, `fallos`),
/// no `aciertos`, no parking or flag, and no "next morning at 4 am" scheduling. A test that
/// needs a word due seeds it with [put] or adds it via [addAddedWord]. Nothing is written to a [KeyValueStore].
class FakeProgressStore
    implements
        ProgressStore,
        CallProgressStore,
        LanguageProgressStore,
        LevelProgressStore,
        AddedWordsProgressStore,
        CheckProgressStore,
        StreakDayProgressStore {
  FakeProgressStore({
    Clock? clock,
    String? json,
    Language? language,
    this.streakFreezes,
  }) : clock = clock ?? FakeClock(),
       _language = language ?? Language.spanish {
    _db = _load(json);
  }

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

  final Clock clock;
  final Language _language;
  final Map<String, double> _minutesByDay = <String, double>{};
  late Map<String, dynamic> _db;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// How many times it saved (one a change).
  int saves = 0;

  @override
  Language get language => _language;

  @override
  int get stageMax => 4;

  @override
  int? streakFreezes;

  static Map<String, dynamic> _defaults() => {
    'palabras': <String, dynamic>{},
    'dias': <String, dynamic>{},
    'cuentos': <String, dynamic>{},
    'ajustes': _defaultSettings(),
    'minutos': 0,
    'v': 1,
    'nivel': <String, dynamic>{'cefr': defaultCefrLevel},
  };

  static Map<String, dynamic> _defaultSettings() => {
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

  static bool _isTruthy(Object? value) => switch (value) {
    null => false,
    bool b => b,
    num n => n != 0 && !n.isNaN,
    String s => s.isNotEmpty,
    _ => true,
  };

  static Map<String, dynamic> _ensureNivelCefrOn(Map<String, dynamic> db) {
    final existing = db['nivel'];
    final Map<String, dynamic> nivel;
    if (existing is Map<String, dynamic>) {
      nivel = existing;
    } else if (existing is Map) {
      nivel = Map<String, dynamic>.from(existing);
    } else {
      nivel = <String, dynamic>{};
    }
    nivel['cefr'] = _higherCefr(
      _higherCefr(
        _normalizeCefr(nivel['cefr']) ?? defaultCefrLevel,
        _isTruthy(nivel['a1Done']) ? 'A2' : defaultCefrLevel,
      ),
      _derivedCheckCefrOn(db),
    );
    db['nivel'] = nivel;
    return nivel;
  }

  // palabras.js: db=Object.assign(db,JSON.parse(t)); db.cuentos=db.cuentos||{}; db.ajustes=Object.assign({...},db.ajustes||{})
  static Map<String, dynamic> _load(String? json) {
    final db = _defaults();
    if (json != null) db.addAll(jsonDecode(json) as Map<String, dynamic>);
    db['cuentos'] ??= <String, dynamic>{};
    db['ajustes'] = {
      ..._defaultSettings(),
      ...?(db['ajustes'] as Map?)?.cast<String, dynamic>(),
    };
    _ensureNivelCefrOn(db);
    return db;
  }

  void _save() {
    saves++;
    _changes.add(null);
  }

  int get _now => clock.nowMs();

  static String _dayKey(DateTime day) {
    final year = day.year.toString().padLeft(4, '0');
    final month = day.month.toString().padLeft(2, '0');
    final date = day.day.toString().padLeft(2, '0');
    return '$year-$month-$date';
  }

  static DateTime _previousDay(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day - 1);

  bool _markDayActive(String key) {
    final days = _sub('dias');
    if (_isTruthy(days[key])) return false;
    days[key] = 1;
    return true;
  }

  Map<String, dynamic> _sub(String key) =>
      (_db[key] ??= <String, dynamic>{}) as Map<String, dynamic>;

  Map<String, dynamic> get _words => _sub('palabras');

  WordRecord _rec(String w) {
    final j = _words[w];
    if (j != null) return WordRecord.fromJson(j as Map<String, dynamic>);
    final r = WordRecord(w: w, primera: _now);
    _words[w] = r.toJson();
    return r;
  }

  static Map<String, dynamic> _merge(
    Map<String, dynamic>? old,
    Map<String, dynamic> now,
  ) {
    final out = {...?old};
    now.forEach(
      (k, v) => out[k] = v is Map<String, dynamic> && old?[k] is Map
          ? _merge(old![k] as Map<String, dynamic>, v)
          : v,
    );
    return out;
  }

  /// Writes a record into the store as it is (keys the record does not know are kept). For seeding tests.
  void put(WordRecord r) {
    _words[r.w] = _merge(_words[r.w] as Map<String, dynamic>?, r.toJson());
    _save();
  }

  void _write(WordRecord r) =>
      _words[r.w] = _merge(_words[r.w] as Map<String, dynamic>?, r.toJson());

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Map<String, dynamic> get raw => UnmodifiableMapView(_db);

  /// Whether the store contains saved progress for [language].
  bool get hasProgress {
    final words = _db['palabras'];
    if (words is Map && words.values.any(_isTruthy)) return true;
    final stories = _db['cuentos'];
    if (stories is Map && stories.values.any(_isTruthy)) return true;
    return _hasSavedChecks();
  }

  @override
  Iterable<WordRecord> get words => [
    for (final j in _words.values)
      WordRecord.fromJson(j as Map<String, dynamic>),
  ];

  @override
  WordRecord? word(String w) {
    final j = _words[w];
    return j == null ? null : WordRecord.fromJson(j as Map<String, dynamic>);
  }

  @override
  StoryRecord? story(String id) {
    final j = _sub('cuentos')[id];
    return j == null ? null : StoryRecord.fromJson(j as Map<String, dynamic>);
  }

  // app.html: hecho=id=>!!(db().cuentos[id]&&db().cuentos[id].n)
  @override
  bool played(String id) => (story(id)?.n ?? 0) != 0;

  // palabras.js: vence
  @override
  List<String> due(Skill skill, {int? at}) {
    final t = (at == null || at == 0) ? _now : at;
    final rs = words.map((r) => r.of(skill)).toList();
    final ws = words.toList();
    final idx = [
      for (var i = 0; i < rs.length; i++)
        if (rs[i].etapa > 0 &&
            rs[i].due != 0 &&
            rs[i].due <= t &&
            !(rs[i].aparcada > t))
          i,
    ];
    // JavaScript's sort is stable: equal dues keep the store's order.
    idx.sort((a, b) {
      final c = rs[a].due.compareTo(rs[b].due);
      return c != 0 ? c : a.compareTo(b);
    });
    return [for (final i in idx) ws[i].w];
  }

  @override
  WordRecord heard(String w) {
    final r = _rec(w);
    r.oida++;
    if (r.ear.etapa < 1) r.ear.etapa = 1;
    _write(r);
    _asRecordMap(w)
      ?..remove('agregada')
      ..remove('earAgregada');
    _save();
    return r;
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final r = _rec(w);
    final e = r.of(skill);
    e.n++;
    if (ok) e.bien++;
    e.ultima = _now;
    if (ok && e.etapa < 2) e.etapa = 2;
    if (e.etapa < 1) e.etapa = 1;
    _write(r);
    _save();
    return e;
  }

  @override
  void storyFinished(StoryResult r) {
    final t = _now;
    for (final w in [...r.focusWords, ...r.backAgain]) {
      heard(w);
    }
    for (final d in r.log) {
      final w = d.word;
      if (w != null) answer(w, Skill.ear, ok: d.ok, ms: d.ms, intro: true);
    }
    final dias = _sub('dias');
    final k = _dayKey(DateTime.fromMillisecondsSinceEpoch(t));
    final activity = dias[k];
    final prior = activity is num && _isTruthy(activity)
        ? activity
        : (_isTruthy(activity) ? 1 : 0);
    dias[k] = prior + 1;
    final cuentos = _sub('cuentos');
    final c =
        (cuentos[r.id] ??= <String, dynamic>{'n': 0, 'primera': t})
            as Map<String, dynamic>;
    c['n'] = ((c['n'] as num?) ?? 0) + 1;
    c['ultima'] = t;
    c['perdido'] = r.lost;
    _save();
  }

  @override
  void presume(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    String? cefr,
  }) {
    final t = _now;
    for (final w in words) {
      final r = _rec(w);
      final e = r.ear;
      if (e.etapa < 3) {
        e.etapa = 3;
        if (e.paso < 2) e.paso = 2;
        e.presunta = 1;
      }
      _write(r);
      _asRecordMap(w)
        ?..remove('agregada')
        ..remove('earAgregada');
    }
    final cuentos = _sub('cuentos');
    for (final id in stories) {
      final c =
          (cuentos[id] ??= <String, dynamic>{'n': 0, 'primera': t})
              as Map<String, dynamic>;
      if (((c['n'] as num?) ?? 0) == 0) {
        c['n'] = 1;
        c['ultima'] = t;
        c['presunto'] = 1;
      }
    }
    final existingNivel = _db['nivel'];
    final resolvedCefr = _higherCefr(
      _storedCefr(),
      _normalizeCefr(cefr) ?? defaultCefrLevel,
    );
    final nextNivel = <String, dynamic>{
      't': t,
      'log': [...log],
      'historias': stories.length,
      'cefr': resolvedCefr,
    };
    if (existingNivel is Map) {
      for (final entry in existingNivel.entries) {
        final key = entry.key;
        if (key is String && !nextNivel.containsKey(key)) {
          nextNivel[key] = entry.value;
        }
      }
    }
    _db['nivel'] = nextNivel;
    _markDayActive(_dayKey(DateTime.fromMillisecondsSinceEpoch(t)));
    _save();
  }

  @override
  void listened(String id) {
    final o = _sub('oidos');
    o[id] = ((o[id] as num?) ?? 0) + 1;
    _save();
  }

  @override
  bool hasRead(String id) {
    final v = (_db['leidos'] as Map?)?[id];
    return v != null && v != 0;
  }

  // app.html: marcaLeido
  @override
  void markRead(String id) {
    final l = _sub('leidos');
    if (l[id] == null || l[id] == 0) {
      l[id] = _now;
      _save();
    }
  }

  @override
  bool callDone(String callId) {
    if (callId.trim().isEmpty) return false;
    final llamadas = _db['llamadas'];
    if (llamadas is! Map) return false;
    final v = llamadas[callId];
    return v != null && v != 0 && v != false;
  }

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
    final v = llamadas[callId];
    if (v == null || v == 0 || v == false) {
      final t = _now;
      llamadas[callId] = t == 0 ? 1 : t;
      _save();
    }
  }

  @override
  void addMinutes(double m) {
    final dayKey = _todayKey;
    _addMinutesOn(dayKey, m);
    _markDayActive(dayKey);
    _save();
  }

  @override
  void addLearningMinutes(double m) {
    _addMinutesOn(_todayKey, m);
    _save();
  }

  @override
  void recordStreakDay() {
    if (_markDayActive(_todayKey)) _save();
  }

  String get _todayKey => _dayKey(DateTime.fromMillisecondsSinceEpoch(_now));

  void _addMinutesOn(String dayKey, double minutes) {
    _db['minutos'] = ((_db['minutos'] as num?) ?? 0) + minutes;
    _minutesByDay[dayKey] = (_minutesByDay[dayKey] ?? 0) + minutes;
  }

  @override
  double get minutes => ((_db['minutos'] as num?) ?? 0).toDouble();

  @override
  double minutesOn(DateTime day) => _minutesByDay[_dayKey(day)] ?? 0;

  @override
  int get streak {
    final dias = _sub('dias');
    var day = DateTime.fromMillisecondsSinceEpoch(_now);
    if (!_isTruthy(dias[_dayKey(day)])) day = _previousDay(day);
    var count = 0;
    while (_isTruthy(dias[_dayKey(day)])) {
      count++;
      day = _previousDay(day);
    }
    return count;
  }

  // palabras.js: abiertaHabla
  @override
  bool openForSpeaking(String w) {
    final r = word(w);
    return r != null && (r.ear.etapa >= 3 || r.mouth.n > 0);
  }

  @override
  Object? setting(String key) => _sub('ajustes')[key];

  @override
  void setSetting(String key, Object value) {
    _sub('ajustes')[key] = value;
    _save();
  }

  @override
  List<String> get added => [
    for (final x in (_db['extra'] as List?) ?? const []) x as String,
  ];

  @override
  void add(String wordOrGoal) {
    ((_db['extra'] ??= <Object?>[]) as List).add(wordOrGoal);
    _save();
  }

  static double _numAt(Map<Object?, Object?> map, String key) {
    final v = map[key];
    return v is num && !v.isNaN ? v.toDouble() : 0;
  }

  Map<String, dynamic>? _asRecordMap(String storageKey) {
    final raw = _words[storageKey];
    if (raw == null) return null;
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      final copy = Map<String, dynamic>.from(raw);
      _words[storageKey] = copy;
      return copy;
    }
    return null;
  }

  static Map<String, dynamic> _ensureSkillMap(
    Map<String, dynamic> r,
    String skillName,
  ) {
    final existing = r[skillName];
    if (existing is Map<String, dynamic>) return existing;
    if (existing is Map) {
      final copy = Map<String, dynamic>.from(existing);
      r[skillName] = copy;
      return copy;
    }
    final created = SkillRecord().toJson();
    r[skillName] = created;
    return created;
  }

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
      final exactRaw = _asRecordMap(rawWord);
      if (exactRaw != null) {
        return (key: rawWord, record: exactRaw);
      }
    }
    final exact = _asRecordMap(key);
    if (exact != null) {
      return (key: key, record: exact);
    }
    for (final storageKey in _words.keys) {
      if (addedWordKey(storageKey) != key) continue;
      final record = _asRecordMap(storageKey);
      if (record != null) {
        return (key: storageKey, record: record);
      }
    }
    return null;
  }

  static bool _hasEarProgress(Map<String, dynamic> r) {
    final ear = r['ear'];
    if (ear is! Map<Object?, Object?>) return false;
    return _numAt(ear, 'etapa') > 0 ||
        _isTruthy(ear['due']) ||
        _numAt(ear, 'n') > 0 ||
        _isTruthy(ear['presunta']);
  }

  static bool _isAddedOnlyRecord(Map<String, dynamic> r) =>
      _isTruthy(r['agregada']) &&
      _numAt(r, 'oida') == 0 &&
      !_isTruthy(r['met']) &&
      !(r['ear'] is Map && _isTruthy((r['ear'] as Map)['presunta']));

  void _scheduleAddedWordRecord(String word, int nowMs) {
    final existing = _findWordRecordByKey(addedWordKey(word), rawWord: word);
    if (existing == null) {
      _rec(word);
      final raw = _asRecordMap(word)!;
      raw['agregada'] = 1;
      final ear = _ensureSkillMap(raw, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
      return;
    }
    if (!_hasEarProgress(existing.record) &&
        _numAt(existing.record, 'oida') == 0) {
      existing.record['earAgregada'] = 1;
      final ear = _ensureSkillMap(existing.record, 'ear');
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
    _scheduleAddedWordRecord(entry.word, _now);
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
    for (final storageKey in [..._words.keys]) {
      if (addedWordKey(storageKey) != key) continue;
      final rawRecord = _asRecordMap(storageKey);
      if (rawRecord == null) continue;
      if (_isAddedOnlyRecord(rawRecord)) {
        _words.remove(storageKey);
      } else if (_isTruthy(rawRecord['earAgregada'])) {
        rawRecord.remove('earAgregada');
        rawRecord['ear'] = SkillRecord().toJson();
      }
    }
    _save();
    return true;
  }

  // ---- CheckProgressStore (db.checks) ---------------------------------------------------------

  static String _nextStageAfter(CheckLevel stage) => CheckLevel
      .values[(stage.index + 1).clamp(CheckLevel.a1.index, CheckLevel.c2.index)]
      .stageCode;

  static Map<dynamic, dynamic>? _checksSubMapOn(
    Map<String, dynamic> db,
    String key,
  ) {
    final checks = db['checks'];
    if (checks is! Map) return null;
    final sub = checks[key];
    return sub is Map ? sub : null;
  }

  static T? _decodeCheck<T>(
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! Map) return null;
    try {
      return fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  static T? _decodeForSkill<T>(
    CheckSkill skill,
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
    CheckSkill Function(T) skillOf,
  ) {
    final decoded = _decodeCheck(raw, fromJson);
    return decoded != null && skillOf(decoded) == skill ? decoded : null;
  }

  static Map<CheckSkill, SkillCheckResult> _skillResultsOn(
    Map<String, dynamic> db,
  ) {
    final skills = _checksSubMapOn(db, 'skills');
    if (skills == null) return const {};
    final results = <CheckSkill, SkillCheckResult>{};
    for (final skill in CheckSkill.values) {
      final decoded = _decodeForSkill(
        skill,
        skills[skill.name],
        SkillCheckResult.fromJson,
        (r) => r.skill,
      );
      if (decoded != null) results[skill] = decoded;
    }
    return results;
  }

  static Iterable<Object?> _stageExamEntriesOn(Map<String, dynamic> db) {
    final checks = db['checks'];
    final entries = checks is Map ? checks['stageExams'] : null;
    return entries is List ? entries : const [];
  }

  static List<StageExamResult> _stageExamsOn(Map<String, dynamic> db) {
    final results = <StageExamResult>[];
    for (final entry in _stageExamEntriesOn(db)) {
      final decoded = _decodeCheck(entry, StageExamResult.fromJson);
      if (decoded != null) results.add(decoded);
    }
    return results;
  }

  // The decoders can fill in absent fields. Require explicit evidence of an
  // attempt for visibility, including an explicitly stored zero score.
  bool _hasSavedChecks() {
    final skills = _checksSubMapOn(_db, 'skills');
    final inProgress = _checksSubMapOn(_db, 'inProgress');
    for (final skill in CheckSkill.values) {
      final result = skills?[skill.name];
      if (result is Map &&
          result['points'] is num &&
          result['completedAtMs'] is num &&
          _decodeForSkill(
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
        final decoded = _decodeForSkill(
          skill,
          checkpoint,
          SkillCheckInProgress.fromJson,
          (p) => p.skill,
        );
        if (decoded != null && decoded.testId.trim().isNotEmpty) return true;
      }
    }

    return _stageExamEntriesOn(_db).any(
      (entry) =>
          entry is Map &&
          entry['completedAtMs'] is num &&
          CheckSkill.values.every((skill) {
            final paper = entry[skill.name];
            return paper is Map && paper['points'] is num;
          }) &&
          _decodeCheck(entry, StageExamResult.fromJson) != null,
    );
  }

  static CheckLevel? _placementOn(Map<String, dynamic> db) {
    final results = _skillResultsOn(db);
    if (results.length != CheckSkill.values.length) return null;
    return placementStageForSkills({
      for (final e in results.entries) e.key: e.value.level,
    });
  }

  static String _derivedCheckCefrOn(Map<String, dynamic> db) {
    if (db['checks'] is! Map) return defaultCefrLevel;
    var level = defaultCefrLevel;
    final placement = _placementOn(db);
    if (placement != null) level = _higherCefr(level, placement.stageCode);
    for (final exam in _stageExamsOn(db)) {
      if (exam.passed) level = _higherCefr(level, _nextStageAfter(exam.stage));
    }
    return level;
  }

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

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      Map<CheckSkill, SkillCheckResult>.unmodifiable(_skillResultsOn(_db));

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) {
    final skills = _checksSubMapOn(_db, 'skills');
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
      _ensureChecksSubMap('skills')[result.skill.name] = kept.toJson();
    }

    final clearedInProgress = _removeInProgressKey(result.skill);

    var cefrChanged = false;
    final placement = _placementOn(_db);
    if (placement != null) {
      final targetCefr = _higherCefr(_storedCefr(), placement.stageCode);
      final currentNivel = _db['nivel'];
      final currentCefr = currentNivel is Map ? currentNivel['cefr'] : null;
      if (currentCefr != targetCefr) {
        _ensureNivelCefrOn(_db)['cefr'] = targetCefr;
        cefrChanged = true;
      }
    }

    if (skillChanged || clearedInProgress || cefrChanged) _save();
  }

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) {
    final inProgress = _checksSubMapOn(_db, 'inProgress');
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
    _ensureChecksSubMap('inProgress')[progress.skill.name] = progress.toJson();
    _save();
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    if (_removeInProgressKey(skill)) _save();
  }

  @override
  List<StageExamResult> get stageExamResults =>
      List<StageExamResult>.unmodifiable(_stageExamsOn(_db));

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    StageExamResult? latest;
    for (final result in _stageExamsOn(_db)) {
      if (result.stage != stage) continue;
      if (latest == null || result.completedAtMs >= latest.completedAtMs) {
        latest = result;
      }
    }
    return latest;
  }

  @override
  bool stageExamPassed(CheckLevel stage) =>
      _stageExamsOn(_db).any((r) => r.stage == stage && r.passed);

  @override
  void saveStageExamResult(StageExamResult result) {
    final checks = _ensureChecksMap();
    final existing = checks['stageExams'];
    final stageExams = existing is List
        ? List<Object?>.from(existing)
        : <Object?>[];
    stageExams.add(result.toJson());
    checks['stageExams'] = stageExams;

    final savesBefore = saves;
    if (result.passed) {
      if (result.stage == CheckLevel.a1) {
        markA1Done();
      } else {
        _ensureNivelCefrOn(_db)['cefr'] = _higherCefr(
          _storedCefr(),
          _nextStageAfter(result.stage),
        );
      }
    }
    if (saves == savesBefore) _save();
  }

  String _storedCefr() => _storedCefrOn(_db);

  static String _storedCefrOn(Map<String, dynamic> db) {
    final nivel = db['nivel'];
    var level = defaultCefrLevel;
    if (nivel is Map) {
      level = _normalizeCefr(nivel['cefr']) ?? defaultCefrLevel;
      if (_isTruthy(nivel['a1Done'])) {
        level = _higherCefr(level, 'A2');
      }
    }
    return _higherCefr(level, _derivedCheckCefrOn(db));
  }

  @override
  String get cefrLevel => _storedCefr();

  @override
  bool get a1Done => _cefrRank(_storedCefr()) >= _cefrRank('A2');

  @override
  void markA1Done() {
    final targetCefr = _higherCefr(_storedCefr(), 'A2');
    final existing = _db['nivel'];
    if (existing is Map<String, dynamic> &&
        _isTruthy(existing['a1Done']) &&
        existing['cefr'] == targetCefr) {
      return;
    }
    final nivel = _ensureNivelCefrOn(_db);
    nivel['cefr'] = targetCefr;
    if (!_isTruthy(nivel['a1Done'])) {
      final t = _now;
      nivel['a1Done'] = t == 0 ? 1 : t;
    }
    _save();
  }

  @override
  Map<String, dynamic>? get levelResult {
    final n = _db['nivel'];
    if (n is! Map) return null;
    final map = n is Map<String, dynamic> ? n : Map<String, dynamic>.from(n);
    final log = map['log'];
    if (log is List) {
      return UnmodifiableMapView<String, dynamic>(<String, dynamic>{
        ...map,
        'log': List<Object?>.unmodifiable(log),
      });
    }
    return UnmodifiableMapView<String, dynamic>(map);
  }

  @override
  String export() => jsonEncode(_db);

  @override
  void import(String json) {
    _db = _load(json);
    _minutesByDay.clear();
    _save();
  }

  @override
  void reset() {
    _db = _defaults();
    _minutesByDay.clear();
    _save();
  }
}
