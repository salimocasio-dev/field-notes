/// Repaso as games: the running session (docs/proyecto/15-repaso-juegos.md, "The session", "The games", "What is
/// written to his progress"). The plan (repaso_plan.dart) decides what is asked; this plays it and writes what page
/// 15 says: an Ear answer for ¿Cuál? and ¿Qué oyes? exactly as Repaso writes today, a Mouth answer for Dilo (right
/// when heard right, wrong when two spoken attempts fail), nothing for the other play games, and the session's time
/// to the day's minutes.
///
/// Plain Dart on the host's wait, like the old session: a test runs it on a virtual clock with no screen.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show CoquiLabels, DashMark;
import 'package:feature_review/src/logic/due_today.dart'
    show daysUntilDue, effectiveEarDueMs;
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/phone_voice.dart' show phoneVoiceText;
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/review_options.dart'
    show OptionRing, ReviewOptions, reviewSilence;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/motion.dart';
import 'package:feature_review/src/wording.dart';

export 'package:feature_review/src/wording.dart' show RepasoStrings;

/// The streak chip shows from this many right answers in a row.
const int repasoStreakFrom = 3;

/// One picture or tile of an item, as the screen shows it.
class Choice {
  Choice({this.label = '', this.clip, this.right = false});

  /// The written word of a tile ('' for a picture or a speaker).
  final String label;

  /// The clip its speaker plays, or null.
  final String? clip;

  /// Whether it is the answer.
  final bool right;

  /// While the sentence plays: shown, not yet touchable.
  bool pre = true;

  /// The one that is not it, after an answer.
  bool dim = false;
  OptionRing ring = OptionRing.none;

  /// The check badge of a right answer.
  bool check = false;

  /// The X badge of a wrong touch (the corner where the check goes).
  bool cross = false;

  /// Parejas: the number of the pair this tile is in (1 to 4, in the order matched), beside the check.
  int? number;

  /// The sign (the pointing hand): touch this one.
  bool sign = false;

  /// Arma la frase: the tile has gone onto the line (it is right, and stays). Parejas: the pair is found.
  bool done = false;

  /// Counts wrong touches, so the screen can shake the tile back.
  int shakes = 0;
}

/// The state of a Dilo turn's mic: [missed] is the mic of a turn whose two tries were not heard right (it shows the X).
enum MicState { dead, ready, listening, processing, ok, missed }

/// What the end screen lists for one word: the sentence it was asked in.
class RepasoEndRow {
  RepasoEndRow(
    this.word,
    this.clip,
    this.text, {
    required this.ok,
    this.oldStage = 0,
    this.newStage = 0,
    this.added = false,
    this.meaning,
    this.days,
  });
  final String word;
  final String clip;
  final String text;
  final bool ok;
  final int oldStage;
  final int newStage;

  /// He added the word.
  final bool added;

  /// What he typed it means: only for a word the course does not know.
  final String? meaning;

  /// Whole days until it comes back (0: later today), or null when it is not scheduled.
  final int? days;
}

/// A word of the start screen's card.
class RepasoStartRow {
  const RepasoStartRow(this.word, this.meaning, {required this.added});
  final String word;
  final String? meaning;
  final bool added;
}

/// The start screen's card: the first words of the session, and how many more there are.
class RepasoStartCard {
  const RepasoStartCard(this.rows, this.more);
  final List<RepasoStartRow> rows;
  final int more;
}

/// How many words the start card names.
const int repasoStartRows = 3;

class RepasoEndGroup {
  RepasoEndGroup(this.title, this.sub, this.rows);
  final String title;
  final String sub;
  final List<RepasoEndRow> rows;
}

class RepasoEnd {
  RepasoEnd({
    required this.right,
    required this.of,
    required this.practice,
    required this.summary,
    required this.groups,
    required this.stageMax,
  });
  final int right;
  final int of;
  final bool practice;
  final String summary;
  final List<RepasoEndGroup> groups;
  final int stageMax;
}

/// A scored answer (as the old session keeps them).
class RepasoAnswer {
  RepasoAnswer(
    this.word,
    this.kind, {
    required this.ok,
    required this.ms,
    this.auto = false,
  });
  final String word;
  final GameKind kind;
  final bool ok;
  final int ms;
  final bool auto;
}

class RepasoSession extends LessonBase {
  RepasoSession({
    required this.data,
    required Rng rng,
    required super.clock,
    required super.course,
    required this.progress,
    required super.clips,
    required super.wait,
    this.speech,
    this.storage,
    this.options = const ReviewOptions(),
    this.resolvePictures,
    this.wordAssets = const {},
    this.phoneVoice = false,
  }) : super(captions: CaptionMode.never) {
    // one seed for the session: every choice of the plan follows from it
    seed = (rng.next() * 4294967296).floor();
    _last = LastAsked(storage);
    planner = RepasoPlanner(
      data: data,
      progress: progress,
      pairs: course.pairs,
      rng: Mulberry32(seed),
      clock: clock,
      language: course.language,
      lastAsked: _last.read(),
      nextKind: _last.readKind(),
      wordAssets: wordAssets,
      phoneVoice: phoneVoice,
    );
  }

  final RepasoData data;
  final ProgressStore progress;
  final SpeechListener? speech;

  /// The feature's own storage space (the last sentence of each word).
  final KeyValueStore? storage;
  final ReviewOptions options;

  /// Widgets resolve the images they actually render. Headless sessions may omit this.
  final Future<bool> Function(QueueEntry entry, List<String> paths)?
  resolvePictures;
  static const _mediaLoadMs = 6000;
  final _stopped = Completer<void>();

  Future<bool> _awaitPictures(List<String> paths) async {
    final resolve = resolvePictures;
    if (resolve == null) return true;
    try {
      return await Future.any([
        resolve(entry!, paths),
        sleep(_mediaLoadMs).then((_) => false),
        _stopped.future.then((_) => false),
      ]);
    } catch (_) {
      return false;
    }
  }

  final Map<String, WordPictureAsset> wordAssets;

  /// Whether the phone's voice can say the course's language ([clips] then plays its ids).
  final bool phoneVoice;

  late final int seed;
  late final RepasoPlanner planner;
  late final LastAsked _last;

  // ---- the session
  List<RepasoWord> words = const [];
  bool practice = false;
  List<QueueEntry> queue = [];
  int index = 0;
  int returns = 0;
  bool running = false;
  final List<RepasoAnswer> answers = [];
  final List<RepasoAnswer> secondAnswers = [];
  RepasoEnd? end;
  final Map<String, ({int before, int after})> _stages = {};

  /// How each planned item's first answer went (the bar's colours). Set once, at the item's first answer, and kept to
  /// the end: a return answers an item that is already marked and repaints nothing.
  final Map<QueueEntry, DashMark> _marks = {};

  /// The planned items of the queue, in order (the bar has one dash for each; a return has none of its own).
  List<QueueEntry> get _planned => [
    for (final q in queue)
      if (!q.again) q,
  ];

  /// The bar's colours, one for each planned item: green when its first answer was right, red-orange when it was wrong,
  /// the neutral grey of [DashMark.skipped] when it was skipped ("Can't speak now"), the grey of "not reached" before.
  List<DashMark> get barMarks => [
    for (final q in _planned) _marks[q] ?? DashMark.none,
  ];

  /// The dash of the item on screen (a return is the item it answers again), or null when none is.
  int? get barCurrent {
    final q = entry;
    if (q == null || screen != LessonScreen.play) return null;
    final own = q.again ? q.origin : q;
    if (own == null) return null;
    final i = _planned.indexOf(own);
    return i < 0 ? null : i;
  }

  /// The item on screen has been answered for the first time: its dash takes the colour [m] and keeps it. Only the
  /// first answer counts (a wrong touch is not undone by the right one after it), and a return counts for nothing.
  void _mark(DashMark m) {
    final q = entry;
    if (q == null || q.again || _marks.containsKey(q)) return;
    _marks[q] = m;
    changed();
  }

  /// Right answers in a row (shown from three up).
  int streak = 0;

  /// How many pictures a ¿Dónde? item has: 3, or 2 when the screen has no room for three of them at 150 px wide at
  /// least (the screen says, before the session runs).
  int wherePictures = 3;

  /// Dilo is off for this session ("Can't speak now", or speaking cannot work here).
  bool sayOff = false;
  bool _speechOk = false;

  /// Every item that was played, in order (a test and the screenshots read it).
  final List<QueueEntry> played = [];

  // ---- the item on screen
  QueueEntry? entry;
  GameItem? get item => entry?.item;
  bool get again => entry?.again ?? false;

  /// The pictures (¿Cuál?, ¿Dónde?) or tiles (¿Qué oyes?, Arma la frase, Parejas' words) of the item.
  List<Choice> choices = [];

  /// Parejas' speakers.
  List<Choice> speakers = [];
  int? selectedSpeaker;

  /// Arma la frase: the choices put on the line so far, one after another (each is the next word of the sentence: a
  /// wrong one never goes on the line, and one that is on it stays).
  List<int> placed = [];

  /// Arma la frase: the words on the line so far, in order.
  List<String> get built => [for (final k in placed) choices[k].label];

  /// His turn: the sentence has ended.
  bool yourTurn = false;

  /// The sentence shows as text (with the word lit, ¿Qué oyes?), and its story picture where there is one: the
  /// reveal, once the item is answered.
  bool showText = false;

  /// The Next button is there.
  bool canNext = false;

  /// Dilo.
  MicState mic = MicState.dead;
  String heard = '';
  bool heardRight = false;

  /// Dilo: a try was made and was not heard right (what was heard shows; "Try again" if one is left).
  bool notHeard = false;

  final _loadingClips = <String, Future<bool>>{};
  final _readyClips = <String>{};

  Future<bool> _loadClip(String id) {
    if (_left || clipReady(id)) return Future.value(!_left);
    return _loadingClips.putIfAbsent(
      id,
      () => _fetchClip(id).whenComplete(() {
        _loadingClips.remove(id);
      }),
    );
  }

  Future<bool> _fetchClip(String id) async {
    try {
      final ready = await Future.any([
        clips.preload([id]).then((failed) => !failed.contains(id)),
        sleep(_mediaLoadMs).then((_) => false),
        _stopped.future.then((_) => false),
      ]);
      if (ready && !_left) _readyClips.add(id);
      return ready && !_left;
    } catch (_) {
      return false;
    }
  }

  void _preload(Iterable<String> ids) {
    for (final id in ids) {
      unawaited(_loadClip(id));
    }
  }

  @override
  bool clipReady(String id) => _readyClips.contains(id);

  String? _playingId;
  bool _playingPrompt = false;
  int _playTok = 0;
  int replayCount = 0;

  bool get sentencePlaying => _playingPrompt;
  bool get canReplay => !_left && (_replayReady?.call() ?? false);

  @override
  void hush() {
    _playTok++;
    _playingId = null;
    _playingPrompt = false;
    super.hush();
  }

  @override
  Future<bool> playClip(String id, {bool prompt = true}) async {
    if (_left || !clipReady(id)) return false;
    final mine = ++_playTok;
    _playingId = id;
    _playingPrompt = prompt && id == item?.clip;
    changed();
    var played = false;
    try {
      played = await super.playClip(id);
      return played;
    } catch (_) {
      return false;
    } finally {
      if (_playTok == mine) {
        if (!played) _readyClips.remove(id);
        _playingId = null;
        _playingPrompt = false;
        changed();
      }
    }
  }

  // touches go here
  void Function(int k)? _onChoice;
  void Function(int k)? _onSpeaker;
  void Function()? _onSentence;
  bool Function()? _replayReady;
  void Function()? _onNext;
  void Function()? _onMic;

  void touch(int k) => _onChoice?.call(k);

  /// A tile's own speaker (a word said alone in ¿Qué oyes?, a sentence in Parejas).
  void touchSpeaker(int k) => _onSpeaker?.call(k);

  /// The game's round speaker: the sentence again.
  void replay() => _onSentence?.call();
  void pressNext() => _onNext?.call();
  void pressMic() => _onMic?.call();

  int _t0 = 0;
  bool _started = false;
  bool _minutesAdded = false;
  int _lastSpeakerTap = -1;

  // ---- the start screen

  bool get _everyScoredHasAlternateSentence {
    final scored = [
      for (final q in queue)
        if (q.item case final it? when it.scored) it,
    ];
    return scored.isNotEmpty && scored.every(planner.hasAlternateSentence);
  }

  /// The card of the start screen: only when the session has a word he added.
  RepasoStartCard? get startCard {
    if (!words.any((w) => planner.isAdded(w.word))) return null;
    final shown = words.take(repasoStartRows).toList();
    return RepasoStartCard([
      for (final w in shown)
        RepasoStartRow(
          w.word,
          (w.meaning?.trim().isEmpty ?? true) ? null : w.meaning!.trim(),
          added: planner.isAdded(w.word),
        ),
    ], words.length - shown.length);
  }

  // ---- words he adds or removes while the review is open

  StreamSubscription<void>? _changes;
  Set<String> _addedKeys = const {};
  bool _left = false;

  Set<String> _keysNow() => {for (final w in progress.addedWords) w.key};

  void _addedChanged() {
    if (disposed || _left || screen == LessonScreen.end) return;
    final now = _keysNow();
    // the session's own answers fire this too
    if (now.length == _addedKeys.length && now.containsAll(_addedKeys)) return;
    final added = now.difference(_addedKeys);
    final removed = _addedKeys.difference(now);
    _addedKeys = now;
    planner.refreshAdded();
    if (screen == LessonScreen.start) {
      final inSession = {for (final w in words) addedWordKey(w.word)};
      final joins = added.any((key) {
        final w = planner.wordOf(key);
        return w != null &&
            !inSession.contains(addedWordKey(w.word)) &&
            planner.servable(w) &&
            planner.isDueToday(w.word);
      });
      if (joins || removed.isNotEmpty) {
        planner.used.clear();
        prepare();
        return;
      }
    } else if (running) {
      removed.forEach(_drop);
      added.forEach(_join);
    }
    changed();
  }

  /// A word added while he plays joins the end of the review, over the cap too.
  void _join(String key) {
    final w = planner.wordOf(key);
    if (w == null) return;
    final own = addedWordKey(w.word);
    if (words.any((x) => addedWordKey(x.word) == own)) return;
    if (!planner.servable(w) || !planner.isDueToday(w.word)) return;
    words = [...words, w];
    final item = planner.scoredItem(w);
    queue.add(QueueEntry.scored(item));
    final scored = queue
        .where((q) => !q.again && !q.slot && (q.item?.scored ?? false))
        .length;
    if (scored % repasoPlayEvery == 0) queue.add(QueueEntry.slot());
    _preload([?item.clip, ..._clipsOf(item)]);
    makeDots(_planned.length);
  }

  /// A word of his own removed while he plays is not asked: what is still to come of it goes (the item on screen
  /// stays).
  void _drop(String key) {
    if (planner.serving.courseWord(key) != null) return;
    bool about(QueueEntry q) {
      final it = q.item;
      return it != null && it.scored && addedWordKey(it.word) == key;
    }

    final current = entry;
    final from = current == null ? 0 : queue.indexOf(current) + 1;
    for (var i = queue.length - 1; i >= from; i--) {
      if (about(queue[i])) queue.removeAt(i);
    }
    final asked =
        answers.any((a) => addedWordKey(a.word) == key) ||
        (current != null && about(current));
    if (!asked) {
      words = [
        for (final w in words)
          if (addedWordKey(w.word) != key) w,
      ];
    }
    makeDots(_planned.length);
  }

  void prepare() {
    _changes ??= progress.changes.listen((_) => _addedChanged());
    planner.refreshAdded();
    _addedKeys = _keysNow();
    final ws = planner.sessionWords(
      cap: options.cap,
      only: options.only,
      all: options.all,
    );
    words = ws.words;
    practice = ws.practice;
    queue = planner.queue(words);
    makeDots(queue.length);
    setScreen(LessonScreen.start);
    final n = words.length;
    final items = queue.length;
    final m = ((items * 17 / 60) + .5).floor();
    final hint = _everyScoredHasAlternateSentence
        ? RepasoStrings.startHint
        : RepasoStrings.startHintPlain;
    if (n == 0) {
      showScreen(
        CoquiLabels.review,
        progress.supportsAddedWords
            ? [RepasoStrings.nothingYet, RepasoStrings.nothingYetSub]
            : [ReviewStrings.nothingToReview, ReviewStrings.nothingToReviewSub],
      );
    } else if (practice) {
      showScreen(CoquiLabels.review, [
        ReviewStrings.extraPracticeNotice,
        hint,
        ReviewStrings.sessionMeta(n, m, practice: true),
      ]);
    } else {
      showScreen(CoquiLabels.review, [
        hint,
        ReviewStrings.sessionMeta(n, m),
        if (ws.due > n) RepasoStrings.moreDue(ws.due, options.cap),
      ]);
    }
    _preload({
      // each scored item's sentence, and the clips of its word tiles said alone (¿Qué oyes?: a touch on a tile's speaker
      // plays one, and must not wait for a fetch)
      for (final q in queue)
        if (q.item case final it?) ...[?it.clip, ..._clipsOf(it)],
    });
  }

  // ---- running it

  Future<void> run() async {
    if (queue.isEmpty || _left || running) return;
    beginRun();
    running = true;
    _started = true;
    _t0 = clock.nowMs();
    _stages.clear();
    setScreen(LessonScreen.play);
    showScreen('');
    try {
      _speechOk = await Future.any([
        _speechAvailable(),
        _stopped.future.then((_) => false),
      ]);
      _checkActive();
      for (var i = 0; i < queue.length; i++) {
        index = i;
        final q = queue[i];
        if (q.slot) {
          final recent = _recentFirst(i);
          q.item = planner.playItem(recent, canSay: _canSay);
          if (q.item == null) {
            // no game has material for this place: it is not asked, and the bar has no dash for it
            queue.removeAt(i);
            i--;
            makeDots(_planned.length);
            continue;
          }
          _last.writeKind(planner.nextKind);
          _preload([?q.item!.clip, ..._clipsOf(q.item!)]);
        }
        final ok = await Future.any([
          _play(q),
          _stopped.future.then((_) => throw const SessionStopped()),
        ]);
        _checkActive();
        if (!q.again &&
            q.item!.scored &&
            !ok &&
            returns < repasoMaxReturns &&
            !planner.isRemoved(q.item!.word)) {
          returns++;
          final at = i + repasoReturnAfter < queue.length
              ? i + repasoReturnAfter
              : queue.length;
          final back = planner.returnItem(q.item!);
          _preload([?back.clip, ..._clipsOf(back)]);
          queue.insert(at, QueueEntry.again(back, origin: q));
          changed();
        }
      }
    } on SessionStopped {
      return;
    }
    _clear();
    running = false;
    _addMinutes();
    if (!_left) _finish();
  }

  void _checkActive() {
    if (_left) throw const SessionStopped();
  }

  Future<bool> _speechAvailable() async {
    final s = speech;
    if (s == null) return false;
    try {
      return await s.available();
    } catch (_) {
      return false;
    }
  }

  bool get _canSay => !sayOff && _speechOk && progress.setting('habla') != 0;

  // the session's words, the three asked just before slot i first
  List<RepasoWord> _recentFirst(int i) {
    final recent = <RepasoWord>[];
    for (var k = i - 1; k >= 0 && recent.length < repasoPlayEvery; k--) {
      final it = queue[k].item;
      if (it == null || !it.scored || queue[k].again) continue;
      final w = planner.wordOf(it.word);
      if (w != null && !recent.contains(w)) recent.add(w);
    }
    return [
      ...recent,
      for (final w in words)
        if (!recent.contains(w) && !planner.isRemoved(w.word)) w,
    ];
  }

  Iterable<String> _clipsOf(GameItem it) => switch (it) {
    MatchItem(:final sentences) => [for (final s in sentences) s.clip],
    HearItem(:final solo, :final speakers) => [if (speakers) ...solo.nonNulls],
    _ => const [],
  };

  void _clear() {
    choices = [];
    speakers = [];
    selectedSpeaker = null;
    placed = [];
    yourTurn = false;
    showText = false;
    canNext = false;
    mic = MicState.dead;
    heard = '';
    heardRight = false;
    notHeard = false;
    replayCount = 0;
    _onChoice = null;
    _onSpeaker = null;
    _onSentence = null;
    _replayReady = null;
    _onNext = null;
    _onMic = null;
    hideCaption();
  }

  Future<bool> _play(QueueEntry q) async {
    _checkActive();
    _clear();
    entry = q;
    played.add(q);
    changed();
    final it = q.item!;
    _preload([?it.clip, ..._clipsOf(it)]);
    return switch (it) {
      CualItem() => _cual(it, q.again),
      HearItem() => _hear(it, q.again),
      MeaningItem() => _meaning(it, q.again),
      BuildItem() => _build(it),
      MatchItem() => _match(it),
      WhereItem() => _where(it),
      SayItem() => _say(it),
    };
  }

  void _right() {
    streak++;
    changed();
  }

  void _wrong() {
    streak = 0;
    changed();
  }

  /// Waits six seconds without an answer or a recent speaker touch.
  Future<void> _quiet(Completer<void> response) async {
    for (;;) {
      await Future.any<void>([response.future, waitMs(reviewSilence)]);
      if (response.isCompleted ||
          (_playingId == null &&
              (_lastSpeakerTap < 0 ||
                  clock.nowMs() - _lastSpeakerTap >= reviewSilence))) {
        return;
      }
    }
  }

  /// Writes a scored answer (cual.js: an Ear answer; intro when the word is not due, as in a practice session).
  void _score(
    GameItem it, {
    required bool ok,
    required int ms,
    required bool auto,
    required bool heardPrompt,
  }) {
    // a word of his own removed while its item is on screen: nothing is written (a record would bring it back) and
    // it is not listed at the end
    _checkActive();
    if (planner.isRemoved(it.word)) return;
    final key = planner.recordKey(it.word);
    final before = progress.word(key)?.ear.etapa ?? 0;
    final due = planner.isDueToday(it.word);
    final rec = progress.answer(key, Skill.ear, ok: ok, ms: ms, intro: !due);
    _stages[it.word] = (before: before, after: rec.etapa);
    if (heardPrompt && it.clip != null) _last.write(it.word, it.clip!);
    answers.add(RepasoAnswer(it.word, it.kind, ok: ok, ms: ms, auto: auto));
  }

  /// A wrong touch: the red-orange ring and, at the corner where a right one has its check, the round X badge. It
  /// stays until the item is over.
  void _markWrong(Choice c) {
    c
      ..ring = OptionRing.bad
      ..cross = true;
  }

  /// The right one is marked with the sign (the pointing hand) and he must touch it. It has no ring until he does:
  /// a green ring before the touch would read as a hit. When he touches it, it gets the green ring and the check.
  Future<void> _touchShown(int k) async {
    choices[k].sign = true;
    changed();
    final p = Completer<void>();
    _onChoice = (j) {
      if (j == k && !p.isCompleted) p.complete();
    };
    await p.future;
    _checkActive();
    if (speaking > 0) hush();
    choices[k]
      ..sign = false
      ..ring = OptionRing.ok
      ..check = true;
    _onChoice = null;
    changed();
  }

  /// Waits for the Next button.
  Future<void> _waitNext() async {
    canNext = true;
    changed();
    final p = Completer<void>();
    _onNext = () {
      if (!p.isCompleted) p.complete();
    };
    await p.future;
    _checkActive();
    canNext = false;
    _onNext = null;
  }

  /// The item is answered: its reveal (the sentence as text, its story picture where it has one) and the Next button
  /// show at once, and the item waits for Next. No praise line plays, by Salim's word; the right-answer sound and the
  /// sign are the game's own. Next still cuts any replay that is playing.
  Future<void> _revealAndNext() async {
    showText = true;
    canNext = true;
    if (item?.clip case final clip? when item!.scored) {
      _replayWith(clip, () => canNext);
    }
    changed();
    final p = Completer<void>();
    _onNext = () {
      if (!p.isCompleted) p.complete();
    };
    await p.future;
    _checkActive();
    hush();
    canNext = false;
    _onNext = null;
  }

  void _replayWith(
    String clip,
    bool Function() ready, {
    void Function()? onFailed,
    bool silence = false,
  }) {
    _replayReady = () => clipReady(clip) && !sentencePlaying && ready();
    _onSentence = () {
      if (!canReplay) return;
      if (silence) _lastSpeakerTap = clock.nowMs();
      hush();
      unawaited(_playReplay(clip, onFailed: onFailed));
    };
  }

  Future<void> _playReplay(String clip, {void Function()? onFailed}) async {
    final owner = entry;
    final playback = playClip(clip);
    final token = _playTok;
    final played = await playback;
    if (_left || !identical(owner, entry) || token != _playTok) return;
    if (played) {
      replayCount++;
    } else {
      onFailed?.call();
    }
    changed();
  }

  Future<bool> _cual(CualItem it, bool again) async {
    final asset = it.asset;
    if (asset == null || !asset.isUsable) return _skipItem();
    choices = [for (var k = 0; k < 2; k++) Choice(right: k == it.rightPanel)];
    final ready = _awaitPictures([asset.yesAsset.trim(), asset.noAsset.trim()]);
    changed();
    if (!await ready) return _skipItem();
    return _playScoredChoices(it, again: again, answer: it.rightPanel);
  }

  Future<bool> _hear(HearItem it, bool again) {
    choices = [
      for (var k = 0; k < it.tiles.length; k++)
        Choice(
          label: it.tiles[k],
          clip: it.speakers ? it.solo[k] : null,
          right: k == it.answer,
        ),
    ];
    return _playScoredChoices(it, again: again, answer: it.answer);
  }

  Future<bool> _meaning(MeaningItem it, bool again) async {
    final paths = it.pictures;
    if (paths != null &&
        (paths.length != it.words.length ||
            paths.toSet().length != paths.length ||
            !paths.every(isDedicatedWordAssetPath))) {
      return _skipItem();
    }
    choices = [
      for (var k = 0; k < it.words.length; k++)
        Choice(label: it.meanings[k], right: k == it.answer),
    ];
    if (paths != null) {
      final ready = _awaitPictures(paths);
      changed();
      if (!await ready) return _skipItem();
    }
    return _playScoredChoices(it, again: again, answer: it.answer);
  }

  bool _skipItem() {
    _checkActive();
    _mark(DashMark.skipped);
    return true; // Do not queue a return.
  }

  Future<bool> _playScoredChoices(
    GameItem it, {
    required bool again,
    required int answer,
  }) async {
    _checkActive();
    final clip = it.clip!;
    final textCanStandAlone =
        it is MeaningItem && !it.usePictures && phoneVoiceText(clip) != null;
    changed();
    await waitMs(500);
    final loaded = clipReady(clip) || await _loadClip(clip);
    _checkActive();
    final played = loaded && await playClip(clip);
    _checkActive();
    if (!played && !textCanStandAlone) return _skipItem();

    var audible = played;
    int? got;
    var ms = 0;
    final tEnd = clock.nowMs();
    final response = Completer<void>();
    void audioFailed() {
      audible = false;
      if (!textCanStandAlone && !response.isCompleted) response.complete();
    }

    _onChoice = (k) {
      if (response.isCompleted ||
          (!textCanStandAlone && !clipReady(clip)) ||
          k < 0 ||
          k >= choices.length) {
        return;
      }
      got = k;
      ms = clock.nowMs() - tEnd;
      response.complete();
    };
    _lastSpeakerTap = -1;
    _onSpeaker = (k) {
      if (response.isCompleted ||
          sentencePlaying ||
          k < 0 ||
          k >= choices.length) {
        return;
      }
      final id = choices[k].clip;
      if (id == null || !clipReady(id)) return;
      _lastSpeakerTap = clock.nowMs();
      hush();
      unawaited(playClip(id, prompt: false));
    };
    _replayWith(
      clip,
      () => audible && !response.isCompleted,
      onFailed: audioFailed,
      silence: true,
    );
    for (final c in choices) {
      c.pre = false;
    }
    yourTurn = true;
    changed();

    if (audible) {
      await _quiet(response);
      if (audible && !response.isCompleted) {
        await Future.any([
          response.future,
          _playReplay(clip, onFailed: audioFailed),
        ]);
        if (audible && !response.isCompleted) await _quiet(response);
      }
    }
    if (!audible && textCanStandAlone) await response.future;
    _checkActive();
    if (!audible && got == null) return _skipItem();
    final auto = got == null;
    if (auto) ms = clock.nowMs() - tEnd;
    if (_playingId != null) hush();
    _onChoice = null;
    _onSpeaker = null;
    _onSentence = null;
    _replayReady = null;

    final right = !auto && got == answer;
    _mark(right ? DashMark.right : DashMark.wrong);
    if (!again) {
      _score(it, ok: right, ms: ms, auto: auto, heardPrompt: played);
    } else if (!planner.isRemoved(it.word)) {
      if (played) _last.write(it.word, clip);
      secondAnswers.add(RepasoAnswer(it.word, it.kind, ok: right, ms: ms));
    }
    if (right) {
      _right();
      choices[answer]
        ..ring = OptionRing.ok
        ..check = true;
      for (var k = 0; k < choices.length; k++) {
        if (k != answer) choices[k].dim = true;
      }
      changed();
    } else {
      _wrong();
      if (!auto) {
        sfxBonk();
        _markWrong(choices[got!]);
        if (clipReady(clip)) unawaited(_playReplay(clip));
        await waitMs(500);
      }
      await _touchShown(answer);
      for (var k = 0; k < choices.length; k++) {
        if (k != answer && k != got) choices[k].dim = true;
      }
    }
    sfxRight();
    await _revealAndNext();
    return right;
  }

  // ---- Arma la frase (play)

  Future<bool> _build(BuildItem it) async {
    choices = [for (final t in it.pool) Choice(label: t)];
    placed = [];
    changed();
    var wrongs = 0;
    var listening = true;
    _replayWith(it.clip, () => !listening);
    final p = Completer<void>();
    _onChoice = (k) {
      if (listening || p.isCompleted) return;
      final c = choices[k];
      // a tile that is on the line is right, and stays: it cannot be taken back
      if (c.done) return;
      if (c.label == it.order[placed.length]) {
        // the next word of the sentence: it goes onto the line, with the green border at once
        c
          ..done = true
          ..ring = OptionRing.ok;
        placed.add(k);
        sfxBlip();
        changed();
        if (placed.length == it.order.length) p.complete();
      } else {
        // any other tile stays in the bank, red-orange with the X badge for about a second, then clears; the item
        // counts as missed, and he goes on
        wrongs++;
        _mark(DashMark.wrong);
        c
          ..shakes += 1
          ..ring = OptionRing.bad
          ..cross = true;
        sfxBonk();
        changed();
        final mine = c.shakes;
        unawaited(
          waitMs(1000).then((_) {
            if (c.shakes == mine && c.cross) {
              c
                ..cross = false
                ..ring = OptionRing.none;
              changed();
            }
          }, onError: (Object _) {}),
        );
      }
    };
    await waitMs(300);
    await _loadClip(it.clip);
    _checkActive();
    await say(it.clip, 0);
    _checkActive();
    listening = false;
    for (final c in choices) {
      c.pre = false;
    }
    yourTurn = true;
    changed();
    await p.future;
    _checkActive();
    _onChoice = null;
    _onSentence = null;
    _mark(wrongs == 0 ? DashMark.right : DashMark.wrong);
    if (wrongs == 0) {
      _right();
    } else {
      _wrong();
    }
    sfxRight();
    await _revealAndNext();
    return wrongs == 0;
  }

  // ---- Parejas (play)

  Future<bool> _match(MatchItem it) async {
    final clips = it.sentences.map((sentence) => sentence.clip).toList();
    await Future.wait(clips.map(_loadClip));
    _checkActive();
    if (!clips.every(clipReady)) return _skipItem();

    speakers = [
      for (var i = 0; i < it.words.length; i++)
        Choice(clip: it.sentences[i].clip),
    ];
    choices = [for (final k in it.wordOrder) Choice(label: it.words[k])];
    for (final c in [...speakers, ...choices]) {
      c.pre = false;
    }
    yourTurn = true;
    changed();
    var wrongs = 0;
    var found = 0;
    var flash = 0;
    final p = Completer<void>();
    // a wrong pair shows red-orange with the X on both tiles for about a second, then clears (a touch clears it too);
    // the sound stays chosen, so he can try another word
    void clearWrong() {
      for (var i = 0; i < speakers.length; i++) {
        if (speakers[i].cross) {
          speakers[i]
            ..cross = false
            ..ring = selectedSpeaker == i ? OptionRing.sel : OptionRing.none;
        }
      }
      for (final c in choices) {
        if (c.cross) {
          c
            ..cross = false
            ..ring = OptionRing.none;
        }
      }
    }

    _onSpeaker = (i) {
      if (speakers[i].done || p.isCompleted) return;
      clearWrong();
      selectedSpeaker = i;
      for (var j = 0; j < speakers.length; j++) {
        if (!speakers[j].done) {
          speakers[j].ring = j == i ? OptionRing.sel : OptionRing.none;
        }
      }
      changed();
      hush();
      unawaited(playClip(speakers[i].clip!));
    };
    _onChoice = (k) {
      final s = selectedSpeaker;
      if (s == null || choices[k].done || p.isCompleted) return;
      clearWrong();
      if (it.wordOrder[k] == s) {
        hush();
        found++;
        speakers[s]
          ..done = true
          ..ring = OptionRing.ok
          ..check = true
          ..number = found;
        choices[k]
          ..done = true
          ..ring = OptionRing.ok
          ..check = true
          ..number = found;
        selectedSpeaker = null;
        sfxRight();
        changed();
        if (found == it.words.length) p.complete();
      } else {
        // a slip resets the "in a row" count at once, like any wrong answer
        wrongs++;
        streak = 0;
        _mark(DashMark.wrong);
        speakers[s]
          ..ring = OptionRing.bad
          ..cross = true;
        choices[k]
          ..shakes += 1
          ..ring = OptionRing.bad
          ..cross = true;
        sfxBonk();
        changed();
        final mine = ++flash;
        unawaited(
          waitMs(1000).then((_) {
            if (mine == flash) {
              clearWrong();
              changed();
            }
          }, onError: (Object _) {}),
        );
      }
    };
    await p.future;
    _checkActive();
    _onChoice = null;
    _onSpeaker = null;
    _mark(wrongs == 0 ? DashMark.right : DashMark.wrong);
    if (wrongs == 0) _right();
    await _revealAndNext();
    return wrongs == 0;
  }

  // ---- ¿Dónde? (play)

  Future<bool> _where(WhereItem it) async {
    // as many pictures as the screen has room for (page 15: never three small ones; two big ones instead)
    final pics = it.picturesFor(wherePictures);
    if (pics.isEmpty || pics.any((p) => !isDedicatedWordAssetPath(p))) {
      _mark(DashMark.skipped);
      return true;
    }
    final answer = pics.indexOf(it.pictures[it.answer]);
    choices = [
      for (var k = 0; k < pics.length; k++)
        Choice(label: pics[k], right: k == answer),
    ];
    changed();
    var listening = true;
    _replayWith(it.clip, () => !listening);
    int? got;
    final p = Completer<void>();
    _onChoice = (k) {
      if (listening || got != null) return;
      got = k;
      if (!p.isCompleted) p.complete();
    };
    await waitMs(500);
    await _loadClip(it.clip);
    _checkActive();
    await say(it.clip, 0);
    _checkActive();
    listening = false;
    for (final c in choices) {
      c.pre = false;
    }
    yourTurn = true;
    changed();
    await p.future;
    _checkActive();
    _onChoice = null;
    if (speaking > 0) hush();
    final right = choices[got!].right;
    _mark(right ? DashMark.right : DashMark.wrong);
    if (right) {
      _right();
      choices[got!]
        ..ring = OptionRing.ok
        ..check = true;
      for (var k = 0; k < choices.length; k++) {
        if (k != got) choices[k].dim = true;
      }
      changed();
      sfxRight();
      await _revealAndNext();
    } else {
      _wrong();
      sfxBonk();
      _markWrong(choices[got!]);
      if (clipReady(it.clip)) unawaited(_playReplay(it.clip));
      await waitMs(500);
      await _touchShown(answer);
      for (var k = 0; k < choices.length; k++) {
        if (k != answer && k != got) choices[k].dim = true;
      }
      sfxRight();
      await _revealAndNext();
    }
    _onSentence = null;
    return right;
  }

  // ---- Dilo (play): only a word open for speaking, a line with decided forms, the mic working, "Speak in
  // stories" on. Heard right: a Mouth answer right. Two spoken attempts not heard right: a Mouth miss. Mic
  // errors, silent/empty captures, and "Can't speak now" write nothing.

  /// "Can't speak now": no more Dilo this session; the item on screen ends.
  void cantSpeak() {
    if (_cancelDilo == null) return;
    sayOff = true;
    _cancelDilo?.call();
  }

  void Function()? _cancelDilo;
  SpeechTurn? _activeSpeech;

  void _releaseSpeech() {
    final turn = _activeSpeech;
    _activeSpeech = null;
    turn?.cancel();
  }

  Future<bool> _say(SayItem it) async {
    final done = Completer<void>();
    void cancel() {
      if (!done.isCompleted) done.complete();
      _releaseSpeech();
    }

    _cancelDilo = cancel;
    var listening = true;
    _replayWith(it.line.clip, () => !listening && mic == MicState.ready);
    Future<void> turn() async {
      mic = MicState.dead;
      changed();
      await waitMs(300);
      await _loadClip(it.line.clip);
      if (done.isCompleted) return;
      _checkActive();
      await say(it.line.clip, 0);
      if (done.isCompleted) return;
      listening = false;
      var spokenAttempts = 0;
      for (var attempt = 1; attempt <= 2 && !done.isCompleted; attempt++) {
        mic = MicState.ready;
        yourTurn = true;
        changed();
        final tap = Completer<void>();
        _onMic = () {
          if (mic == MicState.ready && !tap.isCompleted) tap.complete();
        };
        await Future.any<void>([tap.future, done.future]);
        _onMic = null;
        if (done.isCompleted || _left) return;
        listening = true;
        hush();
        // the last try's line goes while the app listens again
        heard = '';
        notHeard = false;
        mic = MicState.listening;
        changed();
        if (done.isCompleted || _left) return;
        SpeechResult r;
        final t = speech!.listen(
          locale: course.language.recognitionLocale,
          limit: ReviewMotion.speechListenLimit,
          maxAlternatives: 5,
        );
        _activeSpeech = t;
        unawaited(
          t.speechEnd.then((_) {
            if (!_left &&
                !done.isCompleted &&
                identical(_activeSpeech, t) &&
                mic == MicState.listening) {
              mic = MicState.processing;
              changed();
            }
          }, onError: (Object _) {}),
        );
        try {
          r = await Future.any<SpeechResult>([
            t.result,
            done.future.then((_) => SpeechResult(alternatives: const [])),
          ]);
        } catch (_) {
          r = SpeechResult(alternatives: const [], error: 'aborted');
        }
        if (done.isCompleted || _left) return;
        _activeSpeech = null;
        listening = false;
        if (_nodisp.contains(r.error)) {
          // speaking cannot work here: no more Dilo this session, nothing written; the item is skipped
          sayOff = true;
          return;
        }
        final heardSpeech =
            r.error == null && r.alternatives.any((a) => a.trim().isNotEmpty);
        if (heardSpeech) spokenAttempts++;
        heard = r.alternatives.isEmpty ? '' : r.alternatives.first;
        if (heardSpeech &&
            repasoHeardRight(
              r.alternatives,
              it.line.forms,
              language: course.language,
            )) {
          heardRight = true;
          mic = MicState.ok;
          if (!planner.isRemoved(it.word)) {
            progress.answer(
              planner.recordKey(it.word),
              Skill.mouth,
              ok: true,
              ms: r.msToSound ?? 0,
              intro: false,
            );
          }
          _mark(DashMark.right);
          _right();
          sfxRight();
          changed();
          return;
        }
        // not heard right: what the app heard shows, and "Try again" under the mic (with the X badge beside it) if a
        // try is left (the mic is ready again at once); after the second try the mic shows the X and rests a moment
        // before the model plays
        notHeard = true;
        if (attempt == 2) {
          if (spokenAttempts == 2 && !planner.isRemoved(it.word)) {
            progress.answer(
              planner.recordKey(it.word),
              Skill.mouth,
              ok: false,
              ms: r.msToSound ?? 0,
              intro: false,
            );
          }
          mic = MicState.missed;
          _mark(DashMark.wrong);
          changed();
          await waitMs(600);
        } else {
          changed();
        }
      }
      if (done.isCompleted) return;
      _checkActive();
      // two tries and not heard right: the line itself, the model (the mic keeps its X), and on
      await say(it.line.clip, 0);
    }

    await Future.any<void>([turn(), done.future]);
    _checkActive();
    _cancelDilo = null;
    _onMic = null;
    _onSentence = null;
    _replayReady = null;
    if (done.isCompleted || sayOff) {
      // "Can't speak now" (or speaking cannot work here): the item is skipped, neither right nor wrong
      hush();
      _mark(DashMark.skipped);
      return false;
    }
    showText = true;
    changed();
    await _waitNext();
    return heardRight;
  }

  // ---- the end

  void _finish() {
    final ups = <RepasoEndRow>[];
    final soon = <RepasoEndRow>[];
    final extraClips = <String>[];
    final nowMs = clock.nowMs();
    for (final w in words) {
      RepasoAnswer? a;
      for (final x in answers) {
        if (x.word == w.word) {
          a = x;
          break;
        }
      }
      if (a == null) continue;
      GameItem? it;
      for (final q in played) {
        if (!q.again && q.item?.scored == true && q.item!.word == w.word) {
          it = q.item;
          break;
        }
      }
      final example = it is MeaningItem ? planner.exampleSentence(w) : null;
      if (example != null) extraClips.add(example.clip);
      final clip = example?.clip ?? it!.clip!;
      final text = example?.text ?? it!.text!;
      final st = _stages[w.word];
      final ear = progress.word(planner.recordKey(w.word))?.ear;
      final fallbackStage = ear?.etapa ?? 0;
      final row = RepasoEndRow(
        w.word,
        clip,
        text,
        ok: a.ok,
        oldStage: st?.before ?? fallbackStage,
        newStage: st?.after ?? fallbackStage,
        added: planner.isAdded(w.word),
        meaning: planner.isOwn(w) ? w.meaning : null,
        days: ear == null
            ? null
            : daysUntilDue(effectiveEarDueMs(ear, nowMs), nowMs),
      );
      (a.ok ? ups : soon).add(row);
    }
    if (extraClips.isNotEmpty) {
      _preload(extraClips);
    }
    final pr = practice;
    final total = ups.length + soon.length;
    final missedDays = <int>[for (final r in soon) ?r.days];
    final missedSub = missedDays.isNotEmpty && missedDays.length == soon.length
        ? RepasoStrings.missedComingBack(missedDays, count: soon.length)
        : (pr ? '' : ReviewStrings.comingBackSub);
    end = RepasoEnd(
      right: ups.length,
      of: total,
      practice: pr,
      summary: RepasoStrings.rightFirst(ups.length, total),
      stageMax: progress.stageMax,
      // the words he missed come first: they are what the end screen is for
      groups: [
        if (soon.isNotEmpty)
          RepasoEndGroup(
            pr ? ReviewStrings.missedHeading : ReviewStrings.comingBackHeading,
            missedSub,
            soon,
          ),
        if (ups.isNotEmpty)
          RepasoEndGroup(
            pr ? ReviewStrings.rightHeading : RepasoStrings.gotItFirst,
            pr ? '' : ReviewStrings.movingUpSub,
            ups,
          ),
      ],
    );
    _clear();
    entry = null;
    setScreen(LessonScreen.end);
    showScreen(RepasoStrings.doneTitle, [end!.summary]);
  }

  /// A row of the end screen touched: its sentence plays.
  void playRow(RepasoEndRow r) {
    hush();
    unawaited(() async {
      if (await _loadClip(r.clip) && !_left) await playClip(r.clip);
    }());
  }

  void _addMinutes() {
    if (_minutesAdded || !_started) return;
    _minutesAdded = true;
    progress.addMinutes((clock.nowMs() - _t0) / 6e4);
  }

  void _stop() {
    if (_left) return;
    _left = true;
    running = false;
    _stopped.complete();
    _cancelDilo?.call();
    _cancelDilo = null;
    entry = null;
    _clear();
    _addMinutes();
  }

  @override
  void leave() {
    _stop();
    super.leave();
  }

  @override
  void dispose() {
    _stop();
    unawaited(_changes?.cancel());
    _changes = null;
    super.dispose();
  }
}

/// The errors that say speaking cannot work here (juego.js: `NODISP`).
const List<String> _nodisp = [
  'not-allowed',
  'service-not-allowed',
  'network',
  'audio-capture',
  'language-not-supported',
];

/// Heard right (docs/hablar/01-decisiones.md, "What counts as heard right"): one of the accepted [forms] is inside
/// one of the alternatives, whole words, accents/marks and case ignored through [language].
bool repasoHeardRight(
  List<String> alts,
  List<String> forms, {
  Language? language,
}) {
  final lang = language ?? Language.spanish;
  final ns = [for (final a in alts) lang.normalize(a)];
  return forms.any((f) {
    final g = lang.normalize(f).trim();
    return g.isNotEmpty && ns.any((a) => a.contains(' $g '));
  });
}
