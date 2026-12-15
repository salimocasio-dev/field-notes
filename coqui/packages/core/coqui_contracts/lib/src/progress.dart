import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/language.dart';
import 'package:coqui_contracts/src/platform.dart';

/// The three skills a word has a record for: listening (ear), speaking (mouth),
/// and reading (read).
enum Skill { ear, mouth, read }

/// One skill of one word. Field for field today's record (historia/palabras.js, skill()).
///
/// Numbers are read and written as palabras.js leaves them: `gap` and `due` can hold fractions (lines 32,
/// 33, 35) and are written back unrounded; a whole value is written as an integer (5, not 5.0), as
/// JSON.stringify does. The other fields are counters or clock readings (`ultima`, `aciertos`, `aparcada`
/// = now + 7 days, line 36) and are whole numbers.
class SkillRecord {
  SkillRecord({
    this.etapa = 0,
    this.paso = 1,
    this.seguidas = 0,
    this.fallos = 0,
    this.gap = 0,
    this.due = 0,
    List<int>? aciertos,
    this.ultima = 0,
    this.aparcada = 0,
    this.marca = 0,
    this.n = 0,
    this.bien = 0,
    this.presunta,
  }) : aciertos = aciertos ?? <int>[];

  /// A record as palabras.js stores it. A missing key takes skill()'s value.
  factory SkillRecord.fromJson(Map<String, dynamic> j) => SkillRecord(
    etapa: jsonInt(j['etapa']),
    paso: jsonInt(j['paso'], 1),
    seguidas: jsonInt(j['seguidas']),
    fallos: jsonInt(j['fallos']),
    gap: jsonDouble(j['gap']),
    due: jsonNum(j['due']),
    aciertos: [
      for (final t in (j['aciertos'] as List?) ?? const []) jsonInt(t),
    ],
    ultima: jsonInt(j['ultima']),
    aparcada: jsonInt(j['aparcada']),
    marca: jsonInt(j['marca']),
    n: jsonInt(j['n']),
    bien: jsonInt(j['bien']),
    presunta: jsonIntOrNull(j['presunta']),
  );

  int etapa, paso, seguidas, fallos, n, bien, marca;
  double gap; // days

  /// When the word comes back, ms since epoch, 0 = none. A `num`, not an int: palabras.js line 33
  /// (`e.due=t+e.gap*DAY`) can give a fraction of a ms, and the stored JSON keeps exactly what it wrote.
  num due;
  int ultima, aparcada; // ms since epoch, 0 = none
  List<int> aciertos;
  int? presunta;

  /// Whether this record is still at its untouched defaults (no attempts, no
  /// schedule, no stage, no presumption).
  bool get isUntouched =>
      etapa == 0 &&
      paso == 1 &&
      seguidas == 0 &&
      fallos == 0 &&
      gap == 0 &&
      due == 0 &&
      aciertos.isEmpty &&
      ultima == 0 &&
      aparcada == 0 &&
      marca == 0 &&
      n == 0 &&
      bien == 0 &&
      presunta == null;

  /// The keys in skill()'s order; `presunta` only when PAL.presume set it.
  Map<String, dynamic> toJson() => {
    'etapa': etapa,
    'paso': paso,
    'seguidas': seguidas,
    'fallos': fallos,
    'gap': jsonNumber(gap),
    'due': jsonNumber(due),
    'aciertos': [...aciertos],
    'ultima': ultima,
    'aparcada': aparcada,
    'marca': marca,
    'n': n,
    'bien': bien,
    'presunta': ?presunta,
  };
}

/// One word: palabras.js, rec(): {w, primera, oida, ear, mouth}.
class WordRecord {
  WordRecord({
    required this.w,
    required this.primera,
    this.oida = 0,
    SkillRecord? ear,
    SkillRecord? mouth,
    this.read,
  }) : ear = ear ?? SkillRecord(),
       mouth = mouth ?? SkillRecord();

  factory WordRecord.fromJson(Map<String, dynamic> j) => WordRecord(
    w: j['w'] as String,
    primera: jsonInt(j['primera']),
    oida: jsonInt(j['oida']),
    ear: SkillRecord.fromJson(jsonMap(j['ear'])),
    mouth: SkillRecord.fromJson(jsonMap(j['mouth'])),
    read: j['read'] == null ? null : SkillRecord.fromJson(jsonMap(j['read'])),
  );

  String w;
  int primera;
  int oida;
  SkillRecord ear;
  SkillRecord mouth;
  SkillRecord? read;

  /// The record of one skill.
  ///
  /// For [Skill.read], lazily initializes [read] when null. An untouched
  /// [read] record is still omitted from [toJson] so existing A1 JSON saves
  /// remain byte-identical.
  SkillRecord of(Skill skill) => switch (skill) {
    Skill.ear => ear,
    Skill.mouth => mouth,
    Skill.read => read ??= SkillRecord(),
  };

  Map<String, dynamic> toJson() => {
    'w': w,
    'primera': primera,
    'oida': oida,
    'ear': ear.toJson(),
    'mouth': mouth.toJson(),
    if (read != null && !read!.isUntouched) 'read': read!.toJson(),
  };
}

/// One story: palabras.js, db.cuentos[id]: {n, primera, ultima, perdido, presunto}.
/// A key the old code has not set is left out, as JSON.stringify leaves out undefined.
class StoryRecord {
  StoryRecord({
    required this.n,
    required this.primera,
    this.ultima,
    this.perdido,
    this.presunto,
  });

  factory StoryRecord.fromJson(Map<String, dynamic> j) => StoryRecord(
    n: jsonInt(j['n']),
    primera: jsonInt(j['primera']),
    ultima: jsonIntOrNull(j['ultima']),
    perdido: jsonIntOrNull(j['perdido']),
    presunto: jsonIntOrNull(j['presunto']),
  );

  int n;
  int primera;
  int? ultima;
  int? perdido;
  int? presunto;

  Map<String, dynamic> toJson() => {
    'n': n,
    'primera': primera,
    'ultima': ?ultima,
    'perdido': ?perdido,
    'presunto': ?presunto,
  };
}

/// One decision inside a story, as juego.js logs it (LOG entries: word, asked, got, ok, ms).
class Decision {
  Decision({this.word, this.asked, this.got, required this.ok, this.ms});

  factory Decision.fromJson(Map<String, dynamic> j) => Decision(
    word: j['word'] as String?,
    asked: j['asked'] as String?,
    got: j['got'] as String?,
    ok: j['ok'] == true,
    ms: jsonIntOrNull(j['ms']),
  );

  String? word;
  String? asked;
  String? got;
  bool ok;
  int? ms;

  /// juego.js writes `word` even when it is null (elige), and no `ms` in an elige.
  Map<String, dynamic> toJson() => {
    'word': word,
    'asked': asked,
    'got': got,
    'ok': ok,
    'ms': ?ms,
  };
}

/// What a played story hands to the progress store (PAL.cuento's S and LOG):
/// S.id, S.focus_words, S.back_again, S._lost, and LOG.
class StoryResult {
  StoryResult({
    required this.id,
    this.focusWords = const [],
    this.backAgain = const [],
    this.lost = 0,
    this.log = const [],
  });

  String id;
  List<String> focusWords;
  List<String> backAgain;
  int lost;
  List<Decision> log;
}

/// The learner's progress: the one shared state (palabras.js, PAL).
abstract interface class ProgressStore {
  Stream<void> get changes; // fires after every save
  Map<String, dynamic> get raw; // the whole JSON, read only
  Iterable<WordRecord> get words;
  WordRecord? word(String w);
  StoryRecord? story(String id);
  bool played(String id); // app.html: hecho
  List<String> due(Skill skill, {int? at}); // PAL.vence
  WordRecord heard(String w); // PAL.oida
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }); // PAL.responde
  void storyFinished(StoryResult r); // PAL.cuento
  void presume(
    List<String> words,
    List<String> stories,
    List<Object?> log,
  ); // PAL.presume
  void listened(String id); // PAL.oido
  bool hasRead(String id); // db.leidos
  void markRead(String id); // db.leidos
  // PAL.minutos. Adds [m] minutes and also marks today as a streak day. Use
  // `addLearningMinutes` (see [StreakDayProgressStore]) to add minutes alone.
  void addMinutes(double m);
  double get minutes; // db.minutos
  int get streak; // PAL.racha
  bool openForSpeaking(String w); // PAL.abiertaHabla
  Object? setting(String key); // db.ajustes: min, todo, bienvenida, habla
  void setSetting(String key, Object value);
  List<String> get added; // db.extra
  void add(String wordOrGoal);
  Map<String, dynamic>? get levelResult; // db.nivel
  String export();
  void import(String json);
  void reset();
}

/// Optional interface for a [ProgressStore] that tracks completed calls.
///
/// Kept separate from [ProgressStore] (same pattern as `LanguageCatalog` and
/// `RepasoCatalog`): adding an abstract member directly to [ProgressStore]
/// would break every store implemented in other packages. Stores that do not
/// implement this report `false` via [CallProgress.callDone] and treat
/// [CallProgress.markCallDone] as a no-op.
abstract interface class CallProgressStore {
  bool callDone(String callId);
  void markCallDone(String callId);
}

/// Completed-call helpers on [ProgressStore], delegating to [CallProgressStore]
/// when implemented.
extension CallProgress on ProgressStore {
  /// Returns whether [callId] has been completed when the store implements
  /// [CallProgressStore], or `false` otherwise.
  bool callDone(String callId) {
    final p = this;
    return p is CallProgressStore
        ? (p as CallProgressStore).callDone(callId)
        : false;
  }

  /// Marks [callId] as completed when the store implements [CallProgressStore],
  /// or acts as a no-op otherwise.
  void markCallDone(String callId) {
    final p = this;
    if (p is CallProgressStore) {
      (p as CallProgressStore).markCallDone(callId);
    }
  }
}

/// Optional interface for a [ProgressStore] that exposes language identity,
/// per-day study minutes, maximum mastery stage, and streak freezes.
///
/// Kept separate from [ProgressStore] (same pattern as `LanguageCatalog` and
/// `RepasoCatalog`): adding abstract members directly to [ProgressStore] would
/// break stores implemented in other packages. Stores that do not implement
/// this fall back to backward-compatible defaults via [LanguageProgress].
abstract interface class LanguageProgressStore {
  /// The language this progress store tracks.
  Language get language;

  /// Minutes logged on the civil day that [day]'s year, month and day name.
  /// Its time and UTC flag are ignored. Callers pick the date in the learner's
  /// study calendar first, then pass `DateTime.utc(y, m, d)` or a local
  /// [DateTime] with those fields.
  double minutesOn(DateTime day);

  /// Maximum mastery stage (`etapa`) for words in this store (e.g. `4`).
  int get stageMax;

  /// Available streak freezes, or `null` when streak freezes are not tracked.
  int? get streakFreezes;
}

/// Language-aware progress helpers on [ProgressStore], delegating to
/// [LanguageProgressStore] when implemented and returning backward-compatible
/// defaults otherwise.
extension LanguageProgress on ProgressStore {
  /// The language this store tracks, defaulting to [Language.spanish].
  Language get language {
    final p = this;
    return p is LanguageProgressStore
        ? (p as LanguageProgressStore).language
        : Language.spanish;
  }

  /// Minutes logged on the civil day that [day]'s year, month and day name,
  /// defaulting to `0`. Its time and UTC flag are ignored. Callers pick the
  /// date in the learner's study calendar first, then pass
  /// `DateTime.utc(y, m, d)` or a local [DateTime] with those fields.
  double minutesOn(DateTime day) {
    final p = this;
    return p is LanguageProgressStore
        ? (p as LanguageProgressStore).minutesOn(day)
        : 0;
  }

  /// Maximum mastery stage (`etapa`), defaulting to `4`.
  int get stageMax {
    final p = this;
    return p is LanguageProgressStore
        ? (p as LanguageProgressStore).stageMax
        : 4;
  }

  /// Available streak freezes, defaulting to `null`.
  int? get streakFreezes {
    final p = this;
    return p is LanguageProgressStore
        ? (p as LanguageProgressStore).streakFreezes
        : null;
  }
}

/// Optional interface for a [ProgressStore] that can hold changes in memory
/// and write them on request.
///
/// Kept separate from [ProgressStore] (same pattern as [CallProgressStore] and
/// [LanguageProgressStore]): adding an abstract member directly to
/// [ProgressStore] would break every store implemented in other packages.
abstract interface class FlushableProgressStore {
  /// Writes any changes still held in memory to storage now.
  void flush();
}

/// Flush helper on [ProgressStore], delegating to [FlushableProgressStore]
/// when implemented.
extension ProgressFlush on ProgressStore {
  /// Writes pending changes when the store implements
  /// [FlushableProgressStore].
  ///
  /// A no-op otherwise: a [ProgressStore] that does not implement
  /// [FlushableProgressStore] saves each change as it makes it
  /// ([ProgressStore.changes] fires after every save), so nothing is pending.
  void flush() {
    final p = this;
    if (p is FlushableProgressStore) {
      (p as FlushableProgressStore).flush();
    }
  }
}

/// Optional interface for a [ProgressStore] that adds study minutes and marks
/// streak days as two separate acts.
///
/// Kept separate from [ProgressStore] (same pattern as [FlushableProgressStore]
/// and [LanguageProgressStore]): adding abstract members directly to
/// [ProgressStore] would break every store implemented in other packages.
abstract interface class StreakDayProgressStore {
  /// Adds [m] minutes of any learning (Town, silent reading, Repaso, calls,
  /// videos) to the total and to today's minutes. Never marks a streak day.
  void addLearningMinutes(double m);

  /// Marks today, in the store's study calendar, as a streak day. Called when
  /// the learner has met the day's Town needs. Adds no minutes. Calling it
  /// again the same day changes nothing. In multi-language stores the streak is
  /// shared across languages.
  void recordStreakDay();
}

/// Minutes and streak-day helpers on [ProgressStore], delegating to
/// [StreakDayProgressStore] when implemented.
extension StreakDayProgress on ProgressStore {
  /// Adds [m] learning minutes without marking a streak day when the store
  /// implements [StreakDayProgressStore].
  ///
  /// Falls back to [ProgressStore.addMinutes] otherwise, so no minutes are
  /// lost. Such a store still marks the day, as it does today.
  void addLearningMinutes(double m) {
    final p = this;
    if (p is StreakDayProgressStore) {
      (p as StreakDayProgressStore).addLearningMinutes(m);
    } else {
      addMinutes(m);
    }
  }

  /// Marks today as a streak day when the store implements
  /// [StreakDayProgressStore].
  ///
  /// Falls back to `addMinutes(0)` otherwise: on such a store adding minutes is
  /// what marks the day, so adding zero marks it without changing the minutes.
  void recordStreakDay() {
    final p = this;
    if (p is StreakDayProgressStore) {
      (p as StreakDayProgressStore).recordStreakDay();
    } else {
      addMinutes(0);
    }
  }
}

/// Multi-language collection of [ProgressStore] instances sharing streak,
/// study minutes, and the active language code across languages.
abstract interface class ProgressStoreCollection {
  /// Returns the [ProgressStore] for [language].
  ProgressStore forLanguage(Language language);

  /// Language codes that currently have saved progress.
  List<String> get languagesWithProgress;

  /// Whether [languageCode] currently has saved progress.
  bool hasProgress(String languageCode);

  /// The active language code (defaulting to `'es'`).
  String get currentLanguageCode;

  /// Sets the active language code.
  set currentLanguageCode(String code);

  /// Shared day streak across all languages.
  int get streak;

  /// Shared total minutes across all languages.
  double get minutes;

  /// Shared minutes logged on the civil day that [day]'s year, month and day
  /// name, across all languages. Its time and UTC flag are ignored. Callers
  /// pick the date in the learner's study calendar first, then pass
  /// `DateTime.utc(y, m, d)` or a local [DateTime] with those fields.
  double minutesOn(DateTime day);

  /// Fires after any store save or shared-state change.
  Stream<void> get changes;
}

/// Optional interface for a [ProgressStore] that tracks Town word-meeting,
/// same-session re-checks, full spoken mastery, and spread level-check
/// presumption.
///
/// Kept separate from [ProgressStore] (same pattern as [CallProgressStore]
/// and [LanguageProgressStore]) so existing stores keep compiling unchanged.
abstract interface class TownProgressStore {
  /// True once the learner has actively acted on [w] (ambient audio and free
  /// taps never mark a word met).
  bool isMet(String w);

  /// True after [markMet] until the learner completes the initial same-session
  /// re-check before normal spacing takes over.
  bool needsSessionRecheck(String w);

  /// Records an initial interactive encounter with [w] and flags
  /// [needsSessionRecheck]. Never called on ambient [ProgressStore.heard] or
  /// free taps.
  void markMet(String w);

  /// True only when [Skill.mouth] has succeeded for [w]. Listening
  /// ([Skill.ear]), reading ([Skill.read]), and Quiet-mode replies never make
  /// a word fully learned.
  bool isFullyLearned(String w);

  /// Mirrors [ProgressStore.presume] while deterministically spreading initial
  /// due dates across [minDays]..[maxDays] using [rng] to avoid Day-2 spikes.
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  });
}

/// Town progress helpers on [ProgressStore], delegating to
/// [TownProgressStore] when implemented.
extension TownProgress on ProgressStore {
  /// Delegates to [TownProgressStore.isMet], defaulting to `false`.
  bool isMet(String w) {
    final p = this;
    return p is TownProgressStore ? (p as TownProgressStore).isMet(w) : false;
  }

  /// Delegates to [TownProgressStore.needsSessionRecheck], defaulting to `false`.
  bool needsSessionRecheck(String w) {
    final p = this;
    return p is TownProgressStore
        ? (p as TownProgressStore).needsSessionRecheck(w)
        : false;
  }

  /// Delegates to [TownProgressStore.markMet], or acts as a no-op otherwise.
  void markMet(String w) {
    final p = this;
    if (p is TownProgressStore) {
      (p as TownProgressStore).markMet(w);
    }
  }

  /// Delegates to [TownProgressStore.isFullyLearned], defaulting to `false`.
  bool isFullyLearned(String w) {
    final p = this;
    return p is TownProgressStore
        ? (p as TownProgressStore).isFullyLearned(w)
        : false;
  }

  /// Delegates to [TownProgressStore.presumeSpread], falling back to
  /// [ProgressStore.presume] on legacy stores.
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {
    final p = this;
    if (p is TownProgressStore) {
      (p as TownProgressStore).presumeSpread(
        words,
        stories,
        log,
        rng: rng,
        minDays: minDays,
        maxDays: maxDays,
      );
      return;
    }
    presume(words, stories, log);
  }
}

/// Optional interface for a [ProgressStore] that places Level Check words one
/// skill at a time.
///
/// Kept separate from [ProgressStore] and [TownProgressStore] (same pattern as
/// [CallProgressStore] and [LevelProgressStore]) so existing stores keep
/// compiling unchanged.
abstract interface class SkillPlacementProgressStore {
  /// Level Check placement of [words] for one [skill].
  ///
  /// 1. Level Check placement for one skill at a time. Only [Skill.read] and
  ///    [Skill.mouth] are accepted; [Skill.ear] throws [ArgumentError]
  ///    (listening placement stays on [TownProgressStore.presumeSpread]).
  /// 2. Throws [ArgumentError] when [minDays] is below 1 or [maxDays] is below
  ///    [minDays]. All argument checks happen before anything changes.
  /// 3. Each entry of [words] is a saved name (`wordProgressKey(word)`); a
  ///    word listed twice is placed at most once.
  /// 4. A word is placed only when its record for [skill] is untouched
  ///    ([SkillRecord.isUntouched], or no record for that skill yet). A word
  ///    with any evidence or schedule for [skill] is skipped and left exactly
  ///    as it was.
  /// 5. Placing a word changes only that word's [skill] record: it is marked
  ///    presumed known and given a cold check due `d` whole days from now,
  ///    where `d = minDays + (rng.next() * (maxDays - minDays + 1)).floor()`
  ///    (clamped to [maxDays]). It draws exactly one `rng.next()` per placed
  ///    word, in list order, and none for skipped words.
  /// 6. Nothing else on the word changes: its other skills, whether it is met
  ///    ([TownProgressStore.isMet]), and any pending same-session re-check
  ///    ([TownProgressStore.needsSessionRecheck]) stay as they were.
  /// 7. A placement records no answer: no attempt, no success, no failure. For
  ///    [Skill.mouth] it only schedules a speaking check; it never makes
  ///    [TownProgressStore.isFullyLearned] true. Only a successful spoken
  ///    answer the app heard and graded
  ///    (`ProgressStore.answer(w, Skill.mouth, ok: true)`) can award spoken
  ///    mastery.
  /// 8. Returns the words it placed, in the order given, as an unmodifiable
  ///    list. When it places nothing it changes nothing and does not save.
  List<String> presumeSkillSpread(
    Skill skill,
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  });
}

/// Skill-specific placement on [ProgressStore], delegating to
/// [SkillPlacementProgressStore] when implemented.
extension SkillPlacementProgress on ProgressStore {
  /// Delegates to [SkillPlacementProgressStore.presumeSkillSpread]. Throws
  /// [UnsupportedError] when this store does not implement it: this is a
  /// write, so it is never a quiet no-op.
  List<String> presumeSkillSpread(
    Skill skill,
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  }) {
    final p = this;
    if (p is SkillPlacementProgressStore) {
      return (p as SkillPlacementProgressStore).presumeSkillSpread(
        skill,
        words,
        rng: rng,
        minDays: minDays,
        maxDays: maxDays,
      );
    }
    throw UnsupportedError(
      'This ProgressStore does not support skill-specific placement.',
    );
  }
}

const List<String> _cefrLevels = <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
const String _defaultCefrLevel = 'A1';

String? _normalizeCefr(Object? value) {
  if (value is! String) return null;
  final upper = value.trim().toUpperCase();
  return _cefrLevels.contains(upper) ? upper : null;
}

int _cefrRank(String cefr) => _cefrLevels.indexOf(cefr);

bool _isJsonTruthy(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0 && !value.isNaN;
  if (value is String) return value.isNotEmpty;
  return true;
}

/// Optional interface for a [ProgressStore] that tracks the learner's CEFR
/// level and A1 completion state (such as passing the A1 stage exam).
///
/// Kept separate from [ProgressStore] (same pattern as [CallProgressStore],
/// [LanguageProgressStore], and [FlushableProgressStore]): adding abstract
/// members directly to [ProgressStore] would break stores implemented in other
/// packages. Stores that do not implement this fall back to reading
/// [ProgressStore.levelResult] via [LevelProgress].
abstract interface class LevelProgressStore {
  /// The learner's current CEFR level (`'A1'`..`'C2'`), defaulting to `'A1'`.
  String get cefrLevel;

  /// Whether the learner has unlocked A2 or higher (via [markA1Done] or a
  /// higher level-check result).
  bool get a1Done;

  /// Records that the learner completed A1 (upgrading `cefrLevel` to at least
  /// `'A2'` without lowering a higher level). Idempotent.
  void markA1Done();
}

/// CEFR level helpers on [ProgressStore], delegating to [LevelProgressStore]
/// when implemented and falling back to [ProgressStore.levelResult] otherwise.
extension LevelProgress on ProgressStore {
  /// The learner's current CEFR level (`'A1'`..`'C2'`), delegating to
  /// [LevelProgressStore.cefrLevel] when implemented.
  ///
  /// Otherwise falls back to the normalized `levelResult?['cefr']` (upgraded to
  /// `'A2'` when `levelResult?['a1Done']` is truthy so `cefrLevel` and `a1Done`
  /// stay consistent with `PalabrasStore`), or `'A1'`.
  String get cefrLevel {
    final p = this;
    if (p is LevelProgressStore) {
      return (p as LevelProgressStore).cefrLevel;
    }
    final nivel = levelResult;
    var level = _normalizeCefr(nivel?['cefr']) ?? _defaultCefrLevel;
    if (_isJsonTruthy(nivel?['a1Done']) && _cefrRank(level) < _cefrRank('A2')) {
      level = 'A2';
    }
    return level;
  }

  /// Whether the learner has unlocked A2 or higher, delegating to
  /// [LevelProgressStore.a1Done] when implemented.
  ///
  /// Otherwise returns `true` when `levelResult?['a1Done']` is truthy or the
  /// normalized `levelResult?['cefr']` is `'A2'` or higher.
  bool get a1Done {
    final p = this;
    if (p is LevelProgressStore) {
      return (p as LevelProgressStore).a1Done;
    }
    final nivel = levelResult;
    if (_isJsonTruthy(nivel?['a1Done'])) return true;
    final normalized = _normalizeCefr(nivel?['cefr']);
    return normalized != null && _cefrRank(normalized) >= _cefrRank('A2');
  }

  /// Records A1 completion when the store implements [LevelProgressStore], or
  /// acts as a no-op otherwise.
  void markA1Done() {
    final p = this;
    if (p is LevelProgressStore) {
      (p as LevelProgressStore).markA1Done();
    }
  }
}
