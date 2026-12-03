/// The level check. A port of historia/nivel.js (nivelRun, nivelItem, nivelPanel, nivelFrontera), the plan's
/// "The level check and the fort check".
///
/// For someone who already understands some Spanish. Touch only. A sentence; four pictures; he touches one. Items
/// run easy to hard, in the order of the stories. A right answer moves it up, a miss moves it down. It stops where
/// he starts to miss, or after 16 items. Nothing says right or wrong while it runs. What it presumes he knows
/// starts at "se queda" and opens for speaking at once (`progress.presume`, PAL.presume).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PictureRef;
import 'package:feature_review/src/logic/js_sort.dart';
import 'package:feature_review/src/logic/lesson_base.dart' hide ReviewStrings;
import 'package:feature_review/src/logic/review_options.dart' show OptionRing;
import 'package:feature_review/src/wording.dart';

/// nivel.js: CW, CH: four cells, two by two, each 96 x 106 art pixels. The picture source is asked for pictures
/// of this size (`PictureSource.of(ref, width: levelCellWidth, height: levelCellHeight)`).
const int levelCellWidth = 96;
const int levelCellHeight = 106;

/// nivel.js: the most pictures it asks, unless every item is asked (`?todo=1`).
const int levelCap = 16;

/// nivel.js: the replay of a sentence nobody has answered (ms).
const int levelReplayEvery = 9000;

/// Minimum intersection-over-smaller-area ratio for two same-scene camera crops
/// to count as visually indistinguishable in a level-check question.
const double levelCameraOverlapThreshold = 0.85;

/// Maximum upper-tail probability under uniform 4-choice guessing (`p = 0.25`)
/// allowed for a candidate frontier's answers (`story <= s`) to count as
/// genuine understanding rather than chance.
const double levelMaxGuessChance = 0.01;

/// Upper-tail binomial probability `P(X >= right)` for `X ~ Binomial(asked, p)`.
double levelGuessTail(int right, int asked, {double p = 0.25}) {
  assert(p > 0 && p < 1);
  if (right <= 0) return 1.0;
  if (asked <= 0 || right > asked) return 0.0;
  var logComb = 0.0;
  for (var i = 1; i <= right; i++) {
    logComb += math.log(asked - right + i) - math.log(i);
  }
  var pmf = math.exp(
    logComb + right * math.log(p) + (asked - right) * math.log(1.0 - p),
  );
  final ratio = p / (1.0 - p);
  var tail = pmf;
  for (var j = right; j < asked; j++) {
    pmf *= (asked - j) / (j + 1) * ratio;
    tail += pmf;
  }
  return tail;
}

/// Intersection area divided by the smaller crop area for two `[x, y, w, h]`
/// camera rectangles.
double levelCameraOverlap(List<num> a, List<num> b) {
  if (a.length < 4 || b.length < 4) return 0.0;
  final x1 = a[0].toDouble();
  final y1 = a[1].toDouble();
  final w1 = a[2].toDouble();
  final h1 = a[3].toDouble();
  final x2 = b[0].toDouble();
  final y2 = b[1].toDouble();
  final w2 = b[2].toDouble();
  final h2 = b[3].toDouble();
  if (w1 <= 0 || h1 <= 0 || w2 <= 0 || h2 <= 0) return 0.0;
  final ox = math.max(0.0, math.min(x1 + w1, x2 + w2) - math.max(x1, x2));
  final oy = math.max(0.0, math.min(y1 + h1, y2 + h2) - math.max(y1, y2));
  return (ox * oy) / math.min(w1 * h1, w2 * h2);
}

/// Whether two candidate level-check panels are too similar to appear together
/// (same word `si`/`no` minimal pair, or same scene with near-identical crop).
bool levelPicturesTooClose({
  required String wordA,
  required PictureRef refA,
  required String wordB,
  required PictureRef refB,
}) =>
    wordA == wordB ||
    (refA.scene == refB.scene &&
        levelCameraOverlap(refA.cam, refB.cam) >= levelCameraOverlapThreshold);

/// The old page's address switch (nivel.js: `?todo=`): every item, in order.
class LevelOptions {
  const LevelOptions({this.all = false});
  final bool all;
}

/// nivel.js: PAN[k]: one of the four pictures.
class LevelPanel {
  LevelPanel({required this.right, required this.ref});
  final bool right;

  /// The square crop of one picture of a pair (nivelPanel), named `nivel.<word>.<index>`.
  final PictureRef ref;
}

/// nivel.js: NQ.hecho[n]: {i, w, s, ok, ms}. `i`: the item's place in the list; `w`: the word; `s`: its story.
class LevelAnswer {
  LevelAnswer({
    required this.i,
    required this.word,
    required this.story,
    required this.ok,
    required this.ms,
  });
  final int i;
  final String word;
  final int story;
  final bool ok;
  final int ms;

  /// As PAL.presume is given it: {i, w, s, ok, ms}, in that order.
  Map<String, Object?> toJson() => {
    'i': i,
    'w': word,
    's': story,
    'ok': ok,
    'ms': ms,
  };
}

/// nivel.js: NQ.fin.
class LevelResult {
  LevelResult({
    required this.frontier,
    required this.stories,
    required this.words,
    this.rightCount = 0,
    this.totalAsked = 0,
    this.cefr = 'A1',
    this.startPlace,
    this.allStoriesDone = false,
    this.keptPrevious = false,
    int? savedFrontier,
  }) : savedFrontier = savedFrontier ?? frontier;

  /// S0: how many stories he is presumed to understand.
  final int frontier;
  final List<String> stories;
  final List<String> words;

  /// How many answers were right out of [totalAsked].
  final int rightCount;

  /// How many questions were asked in this level check.
  final int totalAsked;

  /// Learner's CEFR level label (e.g. `'A1'`).
  final String cefr;

  /// The place the learner starts at (or the last place with stories when
  /// [allStoriesDone] is true). Null only if the course has no places.
  final Place? startPlace;

  /// Whether [frontier] covers every story currently available in the course.
  final bool allStoriesDone;

  /// Whether earlier saved progress was higher than [frontier] and was kept unchanged.
  final bool keptPrevious;

  /// Effective leading-story frontier kept in saved progress after this check (`math.max(frontier, priorFrontier)`).
  final int savedFrontier;
}

class LevelCheckSession extends LessonBase {
  LevelCheckSession({
    required this.rng,
    required super.clock,
    required super.course,
    required this.progress,
    required super.clips,
    required super.wait,
    super.captions,
    this.options = const LevelOptions(),
    this.warm,
    this.distinctPictures = true,
    this.balancedPositions = true,
    this.guardGuessing = true,
  });

  final Rng rng;
  final ProgressStore progress;
  final LevelOptions options;

  /// Called with the next item's pictures while a sentence plays (PictureSource.warm).
  final void Function(List<PictureRef> refs)? warm;

  /// Replaces same-word (`si`/`no`) and overlapping same-scene distractors
  /// with distinct-scene panels. Disable only in differential tests against
  /// `level_sessions.json`.
  final bool distinctPictures;

  /// Spreads the right answer evenly across all four cells in shuffled 4-item
  /// blocks using Fisher-Yates. Disable only in differential tests against
  /// `level_sessions.json`.
  final bool balancedPositions;

  /// Requires answers up to a candidate frontier to beat 4-choice chance
  /// (`levelGuessTail(right, asked) <= levelMaxGuessChance`). Disable only in
  /// differential tests against `level_sessions.json`.
  final bool guardGuessing;

  // ---- nivel.js: NN, PASO

  List<LevelItem> get items => course.levelItems;

  /// NN: how many pictures it asks at most.
  int get total =>
      options.all ? items.length : math.min(levelCap, items.length);

  /// PASO: how far a right answer moves him up: the list grows with every scene, the check must still reach its
  /// top in about a dozen items.
  int get upStep => math.max(2, (items.length / 14).ceil());

  // ---- state (nivel.js: NQ, PAN, OPT)
  bool running = false;
  int index = 0;
  List<LevelAnswer> answers = [];
  List<LevelPanel>? panels;
  final List<OptionRing> rings = List.filled(4, OptionRing.none);
  LevelResult? result;

  /// nivel.js: `window.__cur`: the story of the item being asked (the machine checks read it).
  int? currentStory;
  int _listo = -1;
  bool get ready => _listo == index;
  void Function(int k)? _toque;
  String? _playingId;
  int _playTok = 0;
  String? _currentClip;
  void Function()? _onReplay;
  final List<int> _rightSlotBag = [];
  int _rightSlotBagSize = 0;

  /// How many times the current question's sentence has replayed.
  int replayCount = 0;

  /// Whether the current question's sentence is currently playing.
  bool get sentencePlaying => _playingId != null && _playingId == _currentClip;

  /// Nivel.toca(k)
  void touch(int k) => _toque?.call(k);

  /// Replays the current question's sentence when waiting for an answer.
  void replay() => _onReplay?.call();

  Future<bool> _trackPlaying(String id, Future<bool> Function() body) async {
    final mine = ++_playTok;
    _playingId = id;
    changed();
    try {
      return await body();
    } finally {
      if (_playTok == mine) {
        _playingId = null;
        changed();
      }
    }
  }

  @override
  Future<bool> playClip(String id) =>
      _trackPlaying(id, () => super.playClip(id));

  @override
  Future<bool> replayClip(String id) => clipReady(id)
      ? playClip(id)
      : _trackPlaying(id, () => super.replayClip(id));

  @override
  void leave() {
    _playTok++;
    _onReplay = null;
    _currentClip = null;
    _playingId = null;
    super.leave();
  }

  @override
  void dispose() {
    _playTok++;
    _onReplay = null;
    _currentClip = null;
    _playingId = null;
    super.dispose();
  }

  // ---- the start screen

  /// nivel.js: nivelArranca (the part that is logic).
  void prepare() {
    makeDots(total);
    setScreen(LessonScreen.start);
    final rounded = ((total * 11 / 60) + 0.5).floor();
    final min = rounded < 1 ? 1 : rounded; // about 11 s a picture
    showScreen(ReviewStrings.levelTitle, ['$total pictures · about $min min']);
    final ids = <String>{};
    for (final q in items) {
      final pair = _pairs[q.pictures[0][0] as String];
      if (pair != null) {
        // the sentence of the first picture's word is the one that plays
        ids.add(pair.say);
      }
    }
    loadVoice(ids);
  }

  Map<String, ReviewPair>? _byWordCache;
  Map<String, ReviewPair> get _pairs =>
      _byWordCache ??= {for (final it in course.pairs) it.word: it};

  // ---- the rings (cual.js: anillo)
  void _anillo(int? k, [OptionRing? c]) {
    for (var i = 0; i < rings.length; i++) {
      if (k == null || i == k) rings[i] = OptionRing.none;
    }
    if (k != null && c != null) rings[k] = c;
  }

  // nivel.js: nivelFrontera: which stories he is presumed to know: every story up to the highest one where he was
  // right on all its items and on three in four of everything asked up to there
  static int frontier(
    List<LevelAnswer> h,
    List<LevelItem> nv, {
    bool guardGuessing = true,
  }) {
    var s0 = 0;
    if (nv.isEmpty) return s0;
    final top = nv.map((q) => q.step).reduce(math.max);
    for (var s = 1; s <= top; s++) {
      final de = h.where((x) => x.story == s).toList();
      final hasta = h.where((x) => x.story <= s).toList();
      if (de.isEmpty) continue;
      final right = hasta.where((x) => x.ok).length;
      final bien = right / hasta.length;
      // one slip low down does not hold him back if he is right on what comes after
      if (de.every((x) => x.ok) &&
          bien >= .75 &&
          (!guardGuessing ||
              levelGuessTail(right, hasta.length) <= levelMaxGuessChance)) {
        s0 = s;
      }
    }
    return s0;
  }

  /// Highest leading-story frontier already saved in [progress]: the maximum
  /// of the stored `levelResult['historias']` and the number of leading course
  /// stories already marked played in [places] order.
  static int savedProgressFrontier(ProgressStore progress, List<Place> places) {
    final rawPrior = progress.levelResult?['historias'];
    final priorHistorias = rawPrior is num && rawPrior.isFinite && rawPrior >= 0
        ? rawPrior.truncate()
        : 0;
    final allStoryIds = [for (final l in places) ...l.stories];
    var playedLeading = 0;
    while (playedLeading < allStoryIds.length &&
        progress.played(allStoryIds[playedLeading])) {
      playedLeading++;
    }
    return math.max(priorHistorias, playedLeading);
  }

  static const List<String> _cefrOrder = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

  static String _higherCefr(String a, String b) {
    final ia = _cefrOrder.indexOf(a);
    final ib = _cefrOrder.indexOf(b);
    return ib > ia ? b : a;
  }

  /// Resolves the learner's starting place for [frontier] stories understood.
  ///
  /// Walks [places] in course order (matching how `ids` takes the first
  /// [frontier] stories across `[for (final l in course.places) ...l.stories]`):
  /// - Returns the first place with stories not all covered by [frontier]
  ///   (`allStoriesDone: false`).
  /// - If [frontier] covers every available story across all places (and at
  ///   least one story exists), returns the last place with stories
  ///   (`allStoriesDone: true`).
  /// - If no place has stories, falls back to `places.first` when non-empty
  ///   (`allStoriesDone: false`), or `null` when [places] is empty.
  static ({Place? place, bool allStoriesDone}) resolveStartPlace(
    int frontier,
    List<Place> places,
  ) {
    if (places.isEmpty) return (place: null, allStoriesDone: false);
    var remaining = math.max(0, frontier);
    Place? lastWithStories;
    for (final place in places) {
      if (place.stories.isEmpty) continue;
      lastWithStories = place;
      if (remaining < place.stories.length) {
        return (place: place, allStoriesDone: false);
      }
      remaining -= place.stories.length;
    }
    if (lastWithStories != null) {
      return (place: lastWithStories, allStoriesDone: true);
    }
    return (place: places.first, allStoriesDone: false);
  }

  /// When the adaptive staircase is about to stop with `guardGuessing == true`
  /// and `frontier == 0`, returns the highest unasked item at or below a
  /// tentative unguarded frontier that can still reach `levelMaxGuessChance`
  /// within [remainingBudget] questions; returns `null` if no candidate can
  /// qualify.
  int? _nextConfirmIndex(
    List<LevelAnswer> h,
    List<LevelItem> nv,
    Set<int> usados,
    int remainingBudget,
  ) {
    if (!guardGuessing || remainingBudget <= 0 || nv.isEmpty) return null;
    if (frontier(h, nv, guardGuessing: true) > 0) return null;
    final top = nv.map((q) => q.step).reduce(math.max);
    for (var s = top; s >= 1; s--) {
      final de = h.where((x) => x.story == s).toList();
      if (de.isEmpty || !de.every((x) => x.ok)) continue;
      final hasta = h.where((x) => x.story <= s).toList();
      final right = hasta.where((x) => x.ok).length;
      if (right / hasta.length < .75) continue;
      final unasked = [
        for (var idx = nv.length - 1; idx >= 0; idx--)
          if (!usados.contains(idx) && nv[idx].step <= s) idx,
      ];
      if (unasked.isEmpty) continue;
      final maxAdd = math.min(unasked.length, remainingBudget);
      final bestRight = right + maxAdd;
      final bestAsked = hasta.length + maxAdd;
      if (bestRight / bestAsked >= .75 &&
          levelGuessTail(bestRight, bestAsked) <= levelMaxGuessChance) {
        return unasked.first;
      }
    }
    return null;
  }

  void _fisherYates(List<int> list) {
    for (var i = list.length - 1; i > 0; i--) {
      final j = (rng.next() * (i + 1)).floor().clamp(0, i);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
  }

  List<int> _drawOrder(int count) {
    if (count <= 1) return [for (var i = 0; i < count; i++) i];
    if (!balancedPositions) {
      final orden = [for (var i = 0; i < count; i++) i];
      jsSort<int>(orden, (a, b) => rng.next() - .5);
      return orden;
    }
    if (_rightSlotBag.isEmpty || _rightSlotBagSize != count) {
      _rightSlotBagSize = count;
      _rightSlotBag
        ..clear()
        ..addAll([for (var i = 0; i < count; i++) i]);
      _fisherYates(_rightSlotBag);
    }
    final rightSlot = _rightSlotBag.removeLast();
    final distractors = [for (var i = 1; i < count; i++) i];
    _fisherYates(distractors);
    final orden = List<int>.filled(count, 0);
    var d = 0;
    for (var slot = 0; slot < count; slot++) {
      orden[slot] = slot == rightSlot ? 0 : distractors[d++];
    }
    return orden;
  }

  // nivel.js: nivelPanel: the square crop of picture [k] of item [q]: the picture's ref is coqui_ui's
  // (`PictureRef.ofLevel`)
  LevelPanel _panel(LevelItem q, int k, bool right) {
    final word = q.pictures[k][0] as String;
    if (_pairs[word] == null) {
      throw StateError('the level check has no review pair for "$word"');
    }
    return LevelPanel(
      right: right,
      ref: PictureRef.ofLevel(q, k, pairs: _pairs),
    );
  }

  /// Returns the panels for `items[place]` (index 0 is the right picture).
  List<LevelPanel> panelsForItem(int place) {
    final q = items[place];
    if (!distinctPictures) {
      return [for (var k = 0; k < q.pictures.length; k++) _panel(q, k, k == 0)];
    }
    final chosen = <({String word, LevelPanel panel})>[
      (word: q.pictures[0][0] as String, panel: _panel(q, 0, true)),
    ];
    final dropped = <({String word, LevelPanel panel})>[];
    for (var k = 1; k < q.pictures.length; k++) {
      final w = q.pictures[k][0] as String;
      final p = _panel(q, k, false);
      final tooClose = chosen.any(
        (c) => levelPicturesTooClose(
          wordA: w,
          refA: p.ref,
          wordB: c.word,
          refB: c.panel.ref,
        ),
      );
      if (!tooClose) {
        chosen.add((word: w, panel: p));
      } else {
        dropped.add((word: w, panel: p));
      }
    }
    if (chosen.length < q.pictures.length) {
      var stride = 1;
      for (final s in const [7, 5, 3, 2, 1]) {
        if (items.length.gcd(s) == 1) {
          stride = s;
          break;
        }
      }
      final usedWords = {for (final c in chosen) c.word};
      final usedScenes = {for (final c in chosen) c.panel.ref.scene};
      for (
        var step = 1;
        step < items.length && chosen.length < q.pictures.length;
        step++
      ) {
        final candIdx = (place + step * stride) % items.length;
        final candItem = items[candIdx];
        if (candItem.pictures.isEmpty) continue;
        final candWord = candItem.pictures[0][0] as String;
        if (_pairs[candWord] == null || usedWords.contains(candWord)) continue;
        final candPanel = _panel(candItem, 0, false);
        if (usedScenes.contains(candPanel.ref.scene)) continue;
        chosen.add((word: candWord, panel: candPanel));
        usedWords.add(candWord);
        usedScenes.add(candPanel.ref.scene);
      }
      for (
        var step = 1;
        step < items.length && chosen.length < q.pictures.length;
        step++
      ) {
        final candIdx = (place + step * stride) % items.length;
        final candItem = items[candIdx];
        if (candItem.pictures.isEmpty) continue;
        final candWord = candItem.pictures[0][0] as String;
        if (_pairs[candWord] == null || usedWords.contains(candWord)) continue;
        final candPanel = _panel(candItem, 0, false);
        final tooClose = chosen.any(
          (c) => levelPicturesTooClose(
            wordA: candWord,
            refA: candPanel.ref,
            wordB: c.word,
            refB: c.panel.ref,
          ),
        );
        if (tooClose) continue;
        chosen.add((word: candWord, panel: candPanel));
        usedWords.add(candWord);
      }
      for (final d in dropped) {
        if (chosen.length >= q.pictures.length) break;
        chosen.add(d);
      }
    }
    return [for (final c in chosen) c.panel];
  }

  // ---- running it

  /// nivel.js: nivelRun.
  Future<void> run() async {
    beginRun();
    running = true;
    answers = [];
    result = null;
    _listo = -1;
    index = 0;
    replayCount = 0;
    _onReplay = null;
    _currentClip = null;
    _playTok++;
    _playingId = null;
    _rightSlotBag.clear();
    _rightSlotBagSize = 0;
    setScreen(LessonScreen.play);
    showScreen('');
    await Future.any<void>([voiceReady, sleep(6000)]);
    final nv = items;
    final usados = <int>{};
    var pos = 0;
    var seguidos = 0;
    var giros = 0;
    bool? ultimo;
    var confirming = false;
    try {
      for (var n = 0; n < total; n++) {
        final int i;
        if (confirming) {
          final nextConfirm = _nextConfirmIndex(answers, nv, usados, total - n);
          if (nextConfirm == null) break;
          i = nextConfirm;
        } else {
          // the next item: the nearest one not yet asked, in the direction the last answer points
          var cand = pos;
          final dir = ultimo == false ? -1 : 1;
          while (cand >= 0 && cand < nv.length && usados.contains(cand)) {
            cand += dir;
          }
          if (cand < 0 || cand >= nv.length) {
            cand = pos;
            while (cand >= 0 && cand < nv.length && usados.contains(cand)) {
              cand -= dir;
            }
          }
          if (cand < 0 || cand >= nv.length) break;
          if (options.all) {
            cand = n; // every item in order, for checking the pictures
            if (cand >= nv.length) break;
          }
          i = cand;
        }
        usados.add(i);
        currentStory = nv[i].step;
        step(n);
        index = n;
        changed();
        final r = await _item(nv[i], i);
        answers.add(r);
        step(answers.length); // the bar fills with the items he has answered
        if (confirming) {
          if (frontier(answers, nv, guardGuessing: true) > 0) break;
          continue;
        }
        if (ultimo != null && ultimo != r.ok) giros++;
        ultimo = r.ok;
        seguidos = r.ok ? 0 : seguidos + 1;
        pos = r.ok ? i + upStep : i - 1;
        if (pos < 0) pos = 0;
        if (pos >= nv.length) pos = nv.length - 1;
        bool arriba(int k) => answers.any((h) => h.i == k && h.ok);
        // three misses in a row, it has gone up and down enough, or he is right at the very top: this is his level
        if (!options.all &&
            (seguidos >= 3 ||
                giros >= 5 ||
                (arriba(nv.length - 1) && arriba(nv.length - 2)))) {
          if (_nextConfirmIndex(answers, nv, usados, total - (n + 1)) != null) {
            confirming = true;
          } else {
            break;
          }
        }
      }
      // it can stop early: the bar then shows exactly the items he was asked, all done
      makeDots(answers.isEmpty ? 1 : answers.length);
      step(answers.length);
    } on SessionStopped {
      return;
    }
    _onReplay = null;
    _currentClip = null;
    panels = null;
    final s0 = frontier(answers, nv, guardGuessing: guardGuessing);
    final allStoryIds = [for (final l in course.places) ...l.stories];
    final priorFrontier = savedProgressFrontier(progress, course.places);
    final keptPrevious = s0 < priorFrontier;
    final effectiveFrontier = keptPrevious ? priorFrontier : s0;
    final preCefr = progress.cefrLevel;
    final List<String> ids;
    final List<String> pal;
    if (keptPrevious) {
      ids = const [];
      pal = const [];
    } else {
      ids = allStoryIds.take(s0).toList();
      pal = <String>[];
      for (final id in ids) {
        try {
          final j = await course.story(id);
          for (final w in (j['focus_words'] as List?) ?? const []) {
            if (!pal.contains(w)) pal.add(w as String);
          }
        } catch (_) {
          // a story with no file is skipped (nivel.js: try/catch around the fetch)
        }
      }
      progress.presume(pal, ids, [for (final a in answers) a.toJson()]);
    }
    final rightCount = answers.where((a) => a.ok).length;
    final cefr = keptPrevious
        ? preCefr
        : _higherCefr(preCefr, progress.cefrLevel);
    final placement = resolveStartPlace(effectiveFrontier, course.places);
    result = LevelResult(
      frontier: s0,
      stories: ids,
      words: pal,
      rightCount: rightCount,
      totalAsked: answers.length,
      cefr: cefr,
      startPlace: placement.place,
      allStoriesDone: placement.allStoriesDone,
      keptPrevious: keptPrevious,
      savedFrontier: effectiveFrontier,
    );
    running = false;
    setScreen(LessonScreen.end);
    // the title and one short line; what happens to those words is explained in the app's Yo tab
    showScreen(ReviewStrings.levelDoneTitle, [
      if (keptPrevious)
        ReviewStrings.levelRetakeKept
      else if (s0 != 0)
        ReviewStrings.levelStoriesUnderstood(s0)
      else
        ReviewStrings.levelStart,
    ]);
  }

  // nivel.js: nivelItem
  Future<LevelAnswer> _item(LevelItem q, int place) async {
    _anillo(null);
    final it = _pairs[q.pictures[0][0] as String];
    if (it == null) {
      throw StateError(
        'the level check has no review pair for "${q.pictures[0][0]}"',
      );
    }
    replayCount = 0;
    _onReplay = null;
    _currentClip = it.say;
    final base = panelsForItem(place);
    final orden = _drawOrder(base.length);
    panels = [for (final k in orden) base[k]];
    changed();
    await waitMs(450);
    final my = runId;
    int? got;
    var ms = 0;
    int? tEnd;
    var replayed = false;
    var lastReplayAt = -1;
    final p = Completer<void>();
    _toque = (k) {
      if (tEnd == null || got != null || k < 0 || k >= panels!.length) return;
      got = k;
      ms = clock.nowMs() - tEnd;
      // the ring round the picture he touched: white, it only shows which one he touched (a check never says
      // right or wrong)
      _anillo(k, OptionRing.sel);
      changed();
      p.complete();
    };
    _onReplay = () {
      if (tEnd == null || got != null || my != runId) return;
      replayed = true;
      lastReplayAt = clock.nowMs();
      replayCount++;
      if (speaking > 0) hush();
      unawaited(replayClip(it.say));
    };
    _warmNext(place);
    await say(it.say, 0);
    tEnd = clock.nowMs();
    _listo = index;
    changed();
    // the sentence plays again every 9 s while he has not answered
    var done = false;
    unawaited(() async {
      while (!done) {
        await sleep(levelReplayEvery);
        while (!done && lastReplayAt >= 0) {
          final since = clock.nowMs() - lastReplayAt;
          if (since >= levelReplayEvery) break;
          await sleep(levelReplayEvery - since);
        }
        if (done) break;
        if (got == null && speaking == 0 && my == runId && clipReady(it.say)) {
          replayCount++;
          unawaited(playClip(it.say));
        }
      }
    }());
    await p.future;
    done = true;
    _onReplay = null;
    // Stop an in-flight manual replay on answer; differential tests expect nivel.js's no-stop behaviour when only auto-replay ran.
    if (replayed && speaking > 0) hush();
    sfxBlip();
    await waitMs(350);
    _currentClip = null;
    panels = null;
    changed();
    return LevelAnswer(
      i: place,
      word: q.word,
      story: q.step,
      ok: orden[got!] == 0,
      ms: ms,
    );
  }

  // Not in the old page: the pictures of the item that can come next, made ready while the sentence plays. Which
  // one it is depends on the answer (right: `upStep` up the list; wrong: the one below), so both are made ready.
  void _warmNext(int place) {
    final w = warm;
    if (w == null) return;
    final refs = <PictureRef>[];
    for (final next in [place + upStep, place - 1]) {
      if (next < 0 || next >= items.length) continue;
      final q = items[next];
      if (q.pictures.isEmpty || _pairs[q.pictures[0][0] as String] == null) {
        continue;
      }
      final allHavePairs = q.pictures.every(
        (pic) => _pairs[pic[0] as String] != null,
      );
      if (allHavePairs) {
        for (final p in panelsForItem(next)) {
          refs.add(p.ref);
        }
      } else {
        for (var k = 0; k < q.pictures.length; k++) {
          if (_pairs[q.pictures[k][0] as String] == null) continue;
          refs.add(_panel(q, k, false).ref);
        }
      }
    }
    if (refs.isNotEmpty) w(refs);
  }
}
