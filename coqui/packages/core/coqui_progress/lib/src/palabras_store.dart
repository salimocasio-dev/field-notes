import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';
import 'package:coqui_progress/src/palabras_added_words.dart';
import 'package:coqui_progress/src/palabras_checks.dart';
import 'package:coqui_progress/src/palabras_scheduler.dart';
import 'package:coqui_progress/src/palabras_word_records.dart';
import 'package:coqui_progress/src/progress_file.dart';
import 'package:coqui_progress/src/shared_progress.dart' as shared_store;
import 'package:coqui_progress/src/study_calendar.dart';

/// The learner's progress: historia/palabras.js (the global PAL), ported rule for rule, on a
/// [KeyValueStore] and a [Clock].
///
/// The whole store is the JSON object palabras.js keeps (`db`), held as a map and changed in
/// place as palabras.js changes it, so that a key this code does not know stays where it is
/// and a record the old code left half empty stays half empty. The typed records of
/// coqui_contracts are copies made from it when asked for.
///
/// Day keys use the device's local calendar. Intro reviews are due at 04:00
/// on the next local date. An explicit `utcOffset`, including zero, selects a
/// fixed-offset calendar. `palabrasJsScheduler: true` restores the legacy
/// scheduler and UTC activity keys for the recorded replay.
class PalabrasStore
    implements
        ProgressStore,
        StreakDayProgressStore,
        CallProgressStore,
        LanguageProgressStore,
        FlushableProgressStore,
        TownProgressStore,
        SkillPlacementProgressStore,
        LevelProgressStore,
        CheckProgressStore,
        AddedWordsProgressStore,
        WordKeyMergeStore {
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
    Duration? utcOffset,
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
       _calendar = StudyCalendar(utcOffset),
       _courseWords = courseWords == null
           ? null
           : List<String>.unmodifiable(courseWords) {
    if (language != null) {
      shared_store.migrateLegacySpanish(_kv, _shared!);
    }
    final changed = _load();
    _shared?.addListener(_onSharedChanged);
    if (changed) _save();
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
    Duration? utcOffset,
  }) : _language = language,
       _storageKey = shared_store.languageStorageKey(language.code),
       _shared = shared,
       _calendar = StudyCalendar(utcOffset),
       _courseWords = courseWords == null
           ? null
           : List<String>.unmodifiable(courseWords),
       _palabrasJsIntroMiss = false,
       _palabrasJsLevel = false,
       _palabrasJsScheduler = false {
    final changed = _load();
    shared.addListener(_onSharedChanged);
    if (changed) _save();
  }

  /// The legacy key the JSON is kept under when constructed without a [Language].
  static const storageKey = shared_store.legacyStorageKey;

  /// The key cross-language shared progress (streak, minutes, active language) is kept under.
  static const sharedStorageKey = shared_store.sharedStorageKey;

  /// Maximum mastery stage (`etapa` 0..4).
  static const int maxStage = PalabrasScheduler.maxStage;

  /// Ordered CEFR levels from lowest (`'A1'`) to highest (`'C2'`).
  static const List<String> cefrLevels = PalabrasChecks.cefrLevels;

  /// Default CEFR level for a learner who has not yet unlocked a higher level.
  static const String defaultCefrLevel = PalabrasChecks.defaultCefrLevel;

  /// Storage key for a language's word/story store: `coqui.<lang>.palabras.v1`.
  static String storageKeyFor(String languageCode) =>
      shared_store.languageStorageKey(languageCode);

  final KeyValueStore _kv;
  final Clock _clock;
  final Language _language;
  final String _storageKey;
  final shared_store.SharedProgress? _shared;
  final void Function()? _onSaved;
  final List<String>? _courseWords;
  final StudyCalendar _calendar;
  static const _replayActivityCalendar = StudyCalendar(Duration.zero);

  StudyCalendar get _activityCalendar =>
      _palabrasJsScheduler ? _replayActivityCalendar : _calendar;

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

  PalabrasWordRecords get _wordRecords =>
      PalabrasWordRecords(_db, _clock, legacyScheduler: _palabrasJsScheduler);

  PalabrasScheduler get _scheduler => PalabrasScheduler(
    _wordRecords,
    _clock,
    _calendar,
    legacyIntroMiss: _palabrasJsIntroMiss,
    legacyScheduler: _palabrasJsScheduler,
  );

  PalabrasAddedWords get _addedWords =>
      PalabrasAddedWords(_db, _wordRecords, _clock);

  PalabrasChecks get _checks => PalabrasChecks(
    _db,
    _clock,
    // Keep placement and exam lookups routed through the store's public getters.
    placementStage: () => checkPlacementStage,
    readStageExams: () => stageExamResults,
  );

  // ---- palabras.js lines 17 to 23: the store, save, now, nextMorning -------------------------

  bool _load() {
    _db = _emptyDb();
    try {
      final t = _kv.read(_storageKey);
      if (t != null && t.isNotEmpty) {
        jsAssign(_db, jsonDecode(t));
      }
    } catch (_) {
      // palabras.js line 18: a store that cannot be read, or is not JSON, is ignored.
    }
    return _fixLoaded();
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

  // palabras.js line 19
  bool _fixLoaded() {
    _db['cuentos'] = jsTruthy(_db['cuentos'])
        ? _db['cuentos']
        : <String, dynamic>{};
    final ajustes = _defaultAjustes();
    jsAssign(ajustes, jsTruthy(_db['ajustes']) ? _db['ajustes'] : null);
    _db['ajustes'] = ajustes;
    if (!_palabrasJsLevel) {
      _checks.ensureNivelCefr();
    }
    if (!_palabrasJsScheduler) {
      PalabrasScheduler.clearLegacyParks(_db['palabras']);
    }
    return _addedWords
        .migrateLegacyExtra(
          _courseWords ?? const [],
          foldOnLoad: !_palabrasJsScheduler,
        )
        .changed;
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

  Map<String, dynamic> get _dias => _db['dias'] as Map<String, dynamic>;
  Map<String, dynamic> get _cuentos => _db['cuentos'] as Map<String, dynamic>;

  // db.cuentos[id] || (db.cuentos[id] = {n: 0, primera: t})
  Map<String, dynamic> _cuentoRec(String id, int t) {
    final c = _cuentos[id];
    if (jsTruthy(c)) return c as Map<String, dynamic>;
    return _cuentos[id] = <String, dynamic>{'n': 0, 'primera': t};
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
    final record = WordRecord.fromJson(_scheduler.hear(w));
    if (save) _save();
    return record;
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => SkillRecord.fromJson(_grade(w, skill, ok: ok, ms: ms, intro: intro));

  Map<String, dynamic> _grade(
    String w,
    Skill skill, {
    required bool ok,
    required int? ms,
    required bool intro,
  }) {
    final result = _scheduler.grade(w, skill, ok: ok, ms: ms, intro: intro);
    if (result.changed) _save();
    return result.record;
  }

  // ---- palabras.js lines 39 to 44: cuento -----------------------------------------------------

  // palabras.js: cuento. A finished story: every word it brings is heard; each decision is an
  // answer on the ear record.
  @override
  void storyFinished(StoryResult r) {
    final t = _now();
    bool named(Decision x) => x.word != null && x.word!.isNotEmpty;

    final ret = <String>{
      for (final x in r.log)
        if (named(x) && _scheduler.isStoryReturn(x.word!, t)) x.word!,
    };
    for (final w in [...r.focusWords, ...r.backAgain]) {
      _scheduler.hear(w);
    }
    for (final x in r.log) {
      if (named(x)) {
        _grade(
          x.word!,
          Skill.ear,
          ok: x.ok,
          ms: x.ms,
          intro: !ret.contains(x.word),
        );
      }
    }
    _db['cuentos'] = jsTruthy(_db['cuentos'])
        ? _db['cuentos']
        : <String, dynamic>{};
    final c = _cuentoRec(r.id, t);
    jsIncrement(c, 'n');
    c['ultima'] = t;
    c['perdido'] = r.lost; // S._lost||0
    final dayKey = _activityCalendar.dayKey(_palabrasJsScheduler ? _now() : t);
    if (_shared != null) {
      _shared.recordDayActivity(
        dayKey,
        increment: true,
        languageCode: _language.code,
        hasProgress: hasProgress,
        source: this,
      );
      _save(syncSharedProgress: false);
    } else {
      _dias[dayKey] = jsNumberOut(
        (jsTruthy(_dias[dayKey]) ? jsToNumber(_dias[dayKey]) : 0) + 1,
      );
      _save();
    }
  }

  @override
  void presume(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    String? cefr,
  }) {
    final t = _scheduler.presume(words);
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
    final t = _scheduler.presumeSpread(
      words,
      rng: rng,
      minDays: minDays,
      maxDays: maxDays,
    );
    _finishPresume(t, stories, log, cefr);
  }

  @override
  List<String> presumeSkillSpread(
    Skill skill,
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  }) {
    final placed = _scheduler.presumeSkillSpread(
      skill,
      words,
      rng: rng,
      minDays: minDays,
      maxDays: maxDays,
    );
    if (placed.isNotEmpty) _save();
    return List<String>.unmodifiable(placed);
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
    _checks.recordPresumedLevel(
      at: t,
      log: log,
      storyCount: stories.length,
      cefr: cefr,
      legacyLevel: _palabrasJsLevel,
    );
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

  @override
  bool isMet(String w) => _scheduler.isMet(w);

  @override
  bool needsSessionRecheck(String w) => _scheduler.needsSessionRecheck(w);

  @override
  void markMet(String w) {
    if (_scheduler.markMet(w)) _save();
  }

  @override
  bool isFullyLearned(String w) => _scheduler.isFullyLearned(w);

  // ---- palabras.js lines 53 to 57: abiertaHabla, oido, minutos, vence, racha ------------------

  @override
  bool openForSpeaking(String w) => _scheduler.openForSpeaking(w);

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
  void addMinutes(double m) => _addMinutes(m, markStreakDay: true);

  @override
  void addLearningMinutes(double m) => _addMinutes(m, markStreakDay: false);

  void _addMinutes(double m, {required bool markStreakDay}) {
    final today = _activityCalendar.dateAt(_now());
    if (_shared != null) {
      _shared.addMinutes(
        m,
        today,
        markStreakDay: markStreakDay,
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
    final d = civilDayKey(today);
    if (markStreakDay && !jsTruthy(_dias[d])) _dias[d] = 1;
    final prev = jsTruthy(_legacyMinutesByDay[d])
        ? jsToNumber(_legacyMinutesByDay[d])
        : 0.0;
    _legacyMinutesByDay[d] = jsNumberOut(prev + m);
    shared_store.pruneMinutesByDay(_legacyMinutesByDay, today);
    _save();
  }

  @override
  void recordStreakDay() {
    final dayKey = _activityCalendar.dayKey(_now());
    if (_shared != null) {
      _shared.recordStreakDay(dayKey);
      return;
    }
    if (jsTruthy(_dias[dayKey])) return;
    _dias[dayKey] = 1;
    _save();
  }

  @override
  List<String> due(Skill skill, {int? at}) => _scheduler.due(skill, at: at);

  // palabras.js: racha.
  @override
  int get streak {
    final t = _now();
    final shared = _shared;
    if (shared != null) {
      return shared.streak(
        _activityCalendar.dateAt(t),
        includeYesterday: !_palabrasJsScheduler,
      );
    }
    if (!_palabrasJsScheduler) return countStreak(_dias, _calendar.dateAt(t));

    // Replay steps by local wall time and looks up the resulting UTC labels.
    var d = DateTime.fromMillisecondsSinceEpoch(t);
    var n = 0;
    while (jsTruthy(
      _dias[_replayActivityCalendar.dayKey(d.millisecondsSinceEpoch)],
    )) {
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

  /// Minutes logged on the date labeled by [day]'s year, month, and day,
  /// within the rolling 35-day window. A standalone store without `language:`
  /// tracks daily minutes for the current session only.
  @override
  double minutesOn(DateTime day) {
    final key = civilDayKey(day);
    final shared = _shared;
    if (shared != null) return shared.minutesOn(key);
    final v = _legacyMinutesByDay[key];
    return jsTruthy(v) ? jsToNumber(v) : 0;
  }

  /// Whether this language has a saved word, story, or level check record.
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
  Iterable<WordRecord> get words => _wordRecords.words;

  @override
  WordRecord? word(String w) => _wordRecords.word(w);

  @override
  bool mergeWordKey(String from, String into) {
    if (!_wordRecords.mergeWordKey(from, into)) return false;
    _save();
    return true;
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

  @override
  List<String> get added => _addedWords.added;

  @override
  void add(String wordOrGoal) {
    if (_addedWords.add(wordOrGoal)) _save();
  }

  @override
  List<AddedWord> get addedWords => _addedWords.readAddedWords();

  @override
  AddedWord? addedWord(String word) => _addedWords.addedWord(word);

  @override
  AddedWord addAddedWord(AddedWord entry) {
    final result = _addedWords.addAddedWord(entry);
    if (result.changed) _save();
    return result.entry;
  }

  @override
  AddedWord? editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final result = _addedWords.editAddedWord(
      word,
      meaning: meaning,
      clearMeaning: clearMeaning,
      sentence: sentence,
      clearSentence: clearSentence,
    );
    if (result.changed) _save();
    return result.entry;
  }

  @override
  bool removeAddedWord(String word) {
    final changed = _addedWords.removeAddedWord(word);
    if (changed) _save();
    return changed;
  }

  /// Migrates exact course-word entries from legacy `db.extra` into
  /// `addedWords` (with [AddedWordSource.migrated]) and schedules them due
  /// today on [Skill.ear], keeping goals and non-matching entries in [added].
  ///
  /// Saves once if `db.extra` or `db.addedWords` changed, and returns the newly
  /// migrated entries (empty if none).
  List<AddedWord> migrateLegacyExtra(Iterable<String> courseWords) {
    final result = _addedWords.migrateLegacyExtra(courseWords);
    if (result.changed) _save();
    return List<AddedWord>.unmodifiable(result.migrated);
  }

  /// The learner's current CEFR level (`'A1'`..`'C2'`), defaulting to [defaultCefrLevel].
  @override
  String get cefrLevel => _checks.storedCefr();

  /// Whether the learner has unlocked A2 or higher (via [markA1Done] or a higher [presume] level).
  @override
  bool get a1Done => _checks.a1Done;

  /// Records that the learner completed A1 (such as passing the A1 stage exam):
  /// upgrades `db.nivel['cefr']` to at least `'A2'` without lowering a higher level,
  /// records `db.nivel['a1Done']` if not yet set, and saves. Idempotent.
  @override
  void markA1Done() {
    if (_checks.markA1Done()) _save();
  }

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      _checks.skillCheckResults;

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) =>
      _checks.skillCheckResult(skill);

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
    final existing = skillCheckResult(result.skill);
    if (_checks.updateSkillCheckResult(result, existing)) _save();
  }

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      _checks.skillCheckInProgress(skill);

  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    _checks.writeSkillCheckInProgress(progress);
    _save();
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    if (_checks.clearSkillCheckInProgress(skill)) _save();
  }

  @override
  List<StageExamResult> get stageExamResults => _checks.stageExamResults;

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) =>
      _checks.latestStageExamResult(stage);

  @override
  bool stageExamPassed(CheckLevel stage) => _checks.stageExamPassed(stage);

  @override
  void saveStageExamResult(StageExamResult result) {
    _checks.addStageExamResult(result);
    final savesBefore = _saveCount;
    if (result.passed) {
      if (result.stage == CheckLevel.a1) {
        markA1Done();
      } else {
        _checks.advanceAfterStageExam(result.stage);
      }
    }
    // A1 completion can save the exam and level together.
    if (_saveCount == savesBefore) _save();
  }

  /// The stored `nivel` (written by [presume] or initialized with default
  /// CEFR level `'A1'`), or null when `palabrasJsLevel: true` and [presume]
  /// has not run. app.html yo: `db().nivel?"Done: "+db().nivel.historias`.
  @override
  Map<String, dynamic>? get levelResult => _checks.levelResult;

  /// The text palabras.js would keep under [storageKey]: `JSON.stringify(db)`.
  @override
  String export() => jsonStringify(_db);

  /// Checks a language progress file without changing or saving progress.
  /// Returns null for a valid file or a short reason if it is invalid.
  static String? checkFile(String text) =>
      checkProgressFile(() => decodeLanguageProgressFile(text));

  /// Validates [json], replaces the store over the usual defaults, and saves.
  /// Invalid input throws a [FormatException] before changing the store.
  @override
  void import(String json) {
    final parsed = decodeLanguageProgressFile(json);
    _db = _emptyDb();
    jsAssign(_db, parsed);
    _fixLoaded();
    _save();
  }
}
