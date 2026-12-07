// The names of the old file are kept, Spanish ones and capitals included, so the port reads line for line against it
// (page 12, sections 4 and 6): the lints on names are off in this file and its parts.
// ignore_for_file: non_constant_identifier_names

/// The story game: a story file, played step by step. A port of historia/juego.js (everything that orders 12 and 18 did
/// not take: the step function and every kind of step, `decide`, `espera`, the marks, `lost`, the endings, `LOG`, the
/// story memory, `$name` filling, the speaking turns above the recogniser, the captions and bubbles' timing, the
/// fallback to timed lines when a clip is missing, `tap`).
///
/// Pure Dart: it never reads a real clock, never sleeps for real and never draws on a screen. Time is [StoryTimers],
/// moved by a host. The frame is a [StoryRenderer]. What the screen shows is a [StoryView].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart'
    hide hand, heart, star, spot, frogBox;
import 'package:coqui_pixel/coqui_pixel.dart'
    as px
    show hand, heart, star, spot, frogBox;
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/js.dart';
import 'package:feature_story/src/runner/observer.dart';
import 'package:feature_story/src/runner/pending.dart';
import 'package:feature_story/src/runner/renderer.dart';
import 'package:feature_story/src/runner/speech_session.dart';
import 'package:feature_story/src/runner/split_story.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_runner_types.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/runner/timers.dart';

export 'package:feature_story/src/runner/story_runner_types.dart';

part 'steps.dart';
part 'story_runner_interaction.dart';
part 'story_runner_lifecycle.dart';
part 'story_runner_speech.dart';
part 'turns.dart';

/// The one camera move in progress (juego.js: `camA`).
class _CamMove {
  _CamMove(this.slide) : done = Completer<void>();

  final CamSlide slide;
  final Completer<void> done;
}

/// The story game. One per play of a story. See the library comment.
class StoryRunner implements SceneHost {
  StoryRunner({
    required this.storyId,
    required Map<String, dynamic> story,
    Map<String, dynamic>? lines,
    this.wordTable = const {},
    required this.E,
    required this.course,
    required this.clips,
    required this.speech,
    required this.progress,
    required this.rng,
    required this.clock,
    required this.memory,
    this.options = const StoryOptions(),
    StoryTimers? timers,
    StoryRenderer? renderer,
    StoryObserver observer = const StoryObserver(),
    SpeechSession? session,
    Sfx? sfx,
    StoryView? view,
    this.startFrog,
    this.frogShadow = true,
    this.spaces,
  }) : _frame = spaces == null
           ? StoryFrame.old
           : const StoryFrame(frameMaxW, frameMaxH, 1),
       // `S._lost` is written on the story (juego.js: `S._lost=W.lost`): on a copy, the catalog's stays as it is
       S = assembleStory(
         story,
         lines: lines,
         wordTable: wordTable,
         expectedLang: lines != null ? course.language.code : null,
       ),
       timers = timers ?? StoryTimers(),
       renderer =
           renderer ??
           HeadlessRenderer(
             displayWidth: spaces == null ? displayW : frameMaxW,
             displayHeight: spaces == null ? displayH : frameMaxH,
           ),
       obs = observer,
       session = session ?? SpeechSession(),
       view = view ?? StoryView() {
    SFX = sfx ?? Sfx(clips);
    final sp = SpriteLib();
    lib = sp;
    E.host = this;
    if (spaces == null) {
      _signs = Signs(host: this, scene: E);
    } else {
      _signs = _band = BandSigns(
        host: this,
        scene: E,
        frame: () => _frame,
        inBand: () => _cardsInBand,
      );
      cam = [0, 0, DW, DH];
    }
    _origin = clock.nowMs() - this.timers.now;
    this.view.txtOn = txtOn;
    _loadMemory();
  }

  /// The story's id (juego.js: `CUENTO`).
  final String storyId;
  @override
  final Map<String, dynamic> S;

  /// Per-language ID-to-word fallback table (`lines/<lang>/words.json`).
  final Map<String, String> wordTable;

  /// The scene (juego.js: `E`).
  final Scene E;
  final CourseCatalog course;
  final ClipPlayer clips;
  final SpeechListener speech;
  final ProgressStore progress;
  final Rng rng;
  final Clock clock;

  /// `Services.storage('juego')`: the keys `mem` and `ult`.
  final KeyValueStore memory;
  final StoryOptions options;
  final StoryTimers timers;
  final StoryRenderer renderer;
  final StoryObserver obs;
  final SpeechSession session;
  final StoryView view;
  late final Signs _signs;

  /// [_signs] of a frame-2 scene; null for an old one.
  BandSigns? _band;
  late int _origin;

  /// The clock's time when the story's clock was held, or null while it runs ([holdClock]).
  int? _heldAt;

  /// Where the game puts the frog when a play starts (juego.js, `fresh`: `cq x 150 y 178 s 1`), as the scene's sheet says
  /// (its `code` entry for `juego.js:16`: a spot). Null: the old numbers.
  final ({int x, int y, num scale}) Function()? startFrog;

  /// Whether the frog keeps the old flat shadow juego.js's `frog()` draws under him. A converted scene (a `SetScene`) casts his
  /// shadow in the engine, so the old one is not drawn (its sheet: `shadows.dropped`).
  final bool frogShadow;

  /// The spaces of a frame-2 scene (page 26: its sheet at `frame: 2`); null for an old scene, which plays exactly as
  /// juego.js plays it.
  final SheetSpaces? spaces;

  // ---------- the frame, and the view of a frame-2 scene ----------

  StoryFrame _frame;
  bool _cardsInBand = true;

  /// The view of a frame-2 scene the camera is at or is going to; null before the first play.
  SpaceView? _view;

  /// The frame of the story screen: today's 196 × 216 for an old scene; for a frame-2 scene the screen's ([setFrame]),
  /// or the largest, 216 × 384, when nothing gives one (the no-screen player).
  StoryFrame get frame => _frame;

  bool get isFrame2 => spaces != null;

  /// Whether a frame-2 scene draws its answer cards in the frame's band (portrait and headless) or leaves them for the
  /// end-half widget (landscape).
  bool get cardsInBand => _cardsInBand;

  /// The screen's frame for a frame-2 scene. A frame change ends the camera move going on at once (whoever waits for it
  /// goes on) and cuts to the current view in the new frame. An old scene keeps today's frame.
  void setFrame(StoryFrame f, {bool? cardsInBand}) {
    if (spaces == null) return;
    final nextCards = cardsInBand ?? _cardsInBand;
    final frameChanged = f != _frame;
    final cardsChanged = nextCards != _cardsInBand;
    if (!frameChanged && !cardsChanged) return;
    _frame = f;
    _cardsInBand = nextCards;
    if (frameChanged) {
      final m = _camA;
      _camA = null;
      cam = _camOf(_here);
      m?.done.complete();
    }
  }

  SpaceView get _here => _view ?? spaces!.startView;

  List<num> _camOf(SpaceView v) =>
      List<num>.of(spaces!.space(v.space).camOf(v, _frame));

  // the story's own `cam` when it names a view (page 26: a story's start view), else the sheet's `start`. A story's map
  // of old view rectangles is nothing to a frame-2 scene: its old names reach the new views through `old_views`.
  SpaceView _startView(SheetSpaces s) {
    final k = S['cam'];
    return k is String ? s.view(k, inSpace: s.startView.space) : s.startView;
  }

  /// Where the band's top is on a stage [ch] high that shows the frame, in the stage's pixels (page 26: speech bubbles
  /// never cover the band). Null for an old scene, which has none.
  double? bandTopOn(double ch) =>
      spaces == null ? null : ch * (_frame.h - bandH) / _frame.h;

  /// Whether answer cards are up (`W.resp`).
  bool get hasAnswerCards {
    final r = W['resp'];
    return r is List && r.isNotEmpty;
  }

  bool _isAnswerCard(String k) {
    final r = W['resp'];
    return r is List && r.contains(k);
  }

  /// The answer card keys currently up (`W.resp`), or an empty list when none are up.
  List<String> get answerCards {
    final r = W['resp'];
    if (r is! List || r.isEmpty) return const [];
    return [for (final k in r) k as String];
  }

  /// The answer card currently spotted (`W.spot`), or null if none or if `W.spot` names a scene thing.
  String? get spottedAnswerCard {
    final sp = W['spot'];
    return sp is String && _isAnswerCard(sp) ? sp : null;
  }

  /// Draws answer card [k] into a `58 × 58` (`BandSigns.cardPictureSide`) context [g].
  void drawAnswerCard(String k, Ctx g) {
    final band = _band;
    if (band == null) return;
    band.drawCard(k, g, F >> 1);
  }

  /// Answers with card [k] when it is up in `W.resp` (used by off-band landscape cards).
  void tapAnswerCard(String k) {
    if (!_isAnswerCard(k)) return;
    final b = bx(k);
    tapThing(k, b[0] + b[2] / 2, b[1] + b[3] / 2);
  }

  // ---------- the globals of juego.js ----------

  /// `OIR`: told straight through, nothing to touch.
  bool get OIR => options.listen;

  @override
  num get FAST => options.fast;
  @override
  final int TICK = 70;
  @override
  int get SW => spaces?.space(_here.space).w ?? E.SW;
  @override
  int get SH => spaces?.space(_here.space).h ?? E.SH;
  @override
  int get DW => _frame.w;
  @override
  int get DH => _frame.h;
  @override
  Map<String, dynamic> W = {'fx': <dynamic>[]};
  @override
  Map<String, dynamic> V = {};

  /// The lines said since the round began (the last `dots` step): when he waits at a decision whose round holds more
  /// than one line (two people speak, or one says two things), the whole round is said again, in order (page 13,
  /// orders 58 to 61; before, only the decision's `line`).
  final List<String> ronda = [];
  @override
  int F = 0;
  @override
  List<num> cam = [0, 0, displayW, displayH];
  @override
  int runId = 0;
  @override
  final Set<Object> live = {};
  @override
  String? TALK;
  @override
  final Map<String, List<String>> BUBL = newBUBL();
  @override
  late final SpriteLib lib;
  @override
  late final Sfx SFX;

  /// `pending`: the touch the story waits for, if any.
  Pending? pending;
  bool running = false;
  _CamMove? _camA;
  List<Decision> LOG = [];
  Map<String, dynamic> ULT = {};
  Map<String, dynamic> MEM = {};
  Map<String, List<num>> _cams = {};
  int speaking = 0;
  int _inSay = 0;
  final Map<Object, void Function(bool)> _ends = {};
  int _t0 = 0;

  /// A run has started and its minutes are not in the progress store yet: [leave] (or a new [run]) adds them.
  bool _minutesOwed = false;

  // the voice
  Map<String, dynamic> LINES = {};
  final Set<String> _have = {};
  bool VOICE = false;
  Future<void> voiceReady = Future<void>.value();

  /// The sound being opened by the start disc's tap; [run] waits for it with the voice.
  Future<void> _unlocked = Future<void>.value();

  // the words on screen
  bool SINLETRAS = false;
  String? BUBQ;
  int? _capT, _bubT;
  bool MBUB = false;
  late TxtMode _txt = options.txt;
  late TxtMode _lastOnTxt = options.txt == TxtMode.no
      ? TxtMode.con
      : options.txt;
  TxtMode get TXT => _txt;

  /// Whether captions (TXT) are currently enabled.
  bool get txtOn => _txt != TxtMode.no;

  // Noche speaker, line, and "hear it again" tracking
  String? _lastLineClip;
  String _lastSpeaker = '';
  String _lastLine = '';
  String? _turnReplayClip;
  int _untimedSpeaking = 0;
  int _touchSeq = 0;

  // speaking
  final Hab HAB = Hab();
  bool _speechOk = false;

  /// Asked by a turn's bubble: the stage's size and the bubble's, and where the mic button is, as the screen has them
  /// (juego.js measured the page's elements). Null: no screen. Then a turn's bubble never counts as covering anyone.
  BubbleMetrics? Function()? bubbleMetrics;

  /// Where the mic button is, in the stage's pixels, when the screen knows (a turn's bubble that sits above it).
  MicAnchor? micAnchor;

  /// The line [muestra] showed last.
  String? _shownLine;

  // ---------- starting ----------

  /// Gets the story ready to be played: the scene's views, the progress dashes, the tick, and the voice, which loads while
  /// the start disc is shown ([run] waits for it and for the sound to be open, 6 s at most). Call once, before [start].
  Future<void> init() => _init();

  /// Reads the story's lines and gets their recordings ready. [VOICE] is true when every line has one.
  Future<void> loadVoice() => _loadVoice();

  @override
  void fresh() => _fresh();

  /// The time, in ms (juego.js: `performance.now()`).
  int now() => timers.now;

  /// The live host's tick: moves the story's time to the clock's. Call it from the frame callback and before a tap.
  /// While the clock is held ([holdClock]) it does nothing: no timer fires and the story's time stays where it is.
  void pump() {
    if (_heldAt != null) return;
    timers.advanceTo(clock.nowMs() - _origin);
  }

  /// The app has left the foreground: the story's time stops, and [pump] with it. A story is a play on a clock the
  /// app moves; time the app spent out of sight is not time of the story. Does nothing when it is held already.
  void holdClock() => _heldAt ??= clock.nowMs();

  /// The app is back: the story goes on from where it stopped, at the pace of the clock again. The time spent away
  /// is taken out of the clock's, so the first [pump] after it fires nothing that was not due before the app left
  /// (no burst of timers, no jump), and what was waiting fires in its order, as the frames go by. Does nothing when
  /// the clock is not held.
  void resumeClock() {
    final h = _heldAt;
    if (h == null) return;
    _heldAt = null;
    _origin += clock.nowMs() - h;
  }

  // ---------- one frame ----------

  void _loop() {
    F++;
    draw();
    view.changed();
  }

  // juego.js: draw
  @override
  void draw() {
    List<num>? hp = _signs.handPoint();
    if (hp != null) hp = List<num>.of(hp);
    renderer.frame(
      scene: E,
      W: W,
      F: F,
      cam: cam,
      handPoint: hp,
      overView: _band?.drawCards,
      signs: (c, a) {
        _signs.drawSigns(c, a);
        final m = _camA;
        if (m != null) {
          final r = m.slide.at(F);
          cam.setAll(0, r.cam);
          if (r.done) {
            _camA = null;
            m.done.complete();
          }
        }
        // the hand is placed with the view as it is after the move
        final h2 = hp == null ? null : _signs.handPoint();
        if (hp != null && h2 != null) {
          hp[0] = h2[0];
          hp[1] = h2[1];
        }
      },
    );
  }

  // ---------- time ----------

  // juego.js: sleep
  @override
  Future<void> sleep(num ms) {
    final c = Completer<void>();
    timers.setTimeout(c.complete, ms);
    return c.future;
  }

  // juego.js: wait
  @override
  Future<void> wait(num ms) async {
    final my = runId;
    await sleep(ms / FAST);
    if (my != runId) throw const StopSignal();
  }

  // ---------- sound ----------

  @override
  void tone(num f0, num at, num dur, [String? type, num? vol, num? f1]) =>
      _tone(f0, at, dur, type, vol, f1);

  /// The sound button (juego.js: `#snd` click).
  void toggleMute() => _toggleMute();

  /// The Noche TXT captions toggle pill in the story header.
  void toggleTxt() => _toggleTxt();

  /// Whether the "hear it again" control can replay a clip right now.
  bool get canHearAgain => _canHearAgain();

  /// Replays the current prompt/question clip when the learner taps "hear it again".
  void hearAgain() => _hearAgain();

  /// How long a line lasts, seconds: its recording's length, or a guess from its words when it has none.
  double dur(String id) => _dur(id);

  Future<bool> playClip(String id) => _playClipPublic(id);

  /// Stops what is playing: each line ends, as not heard to its end.
  void hush() => _hush();

  @override
  Future<void> say(String id, [num? gap]) => _sayPublic(id, gap);

  // ---------- the words on screen: speech bubbles and captions ----------

  Partes partes(String id) => _partes(id);

  @override
  List<num>? donde(String? quien) => _donde(quien);

  /// The clip id of the line [muestra] showed last, or the active speaking
  /// turn's clip id while [MBUB] is up; null when none has been shown.
  String? get activeBubbleClipId => _activeBubbleClipId();

  /// Where the speech bubble stands now (juego.js `placeBub`): beside or above
  /// who speaks, or above the mic button. Null: hidden (including when a words
  /// bubble would cover answer cards, in which case [onWordsCoverCards] runs —
  /// defaulting to [wordsToCaption]).
  BubblePlacement? placeBubbleFor({
    required double cw,
    required double ch,
    required double bw,
    required double bh,
    MicAnchor? mic,
    void Function()? onWordsCoverCards,
  }) => _placeBubbleFor(
    cw: cw,
    ch: ch,
    bw: bw,
    bh: bh,
    mic: mic,
    onWordsCoverCards: onWordsCoverCards,
  );

  /// Would a bubble of size [bw] by [bh] at [pl], on a stage [cw] by [ch], cover one of the answer cards? False when no
  /// cards are up.
  bool bubbleCoversCards(
    BubblePlacement pl,
    double bw,
    double bh,
    double cw,
    double ch,
  ) => _coversCards(pl, bw, bh, cw, ch);

  /// The words bubble goes away and the whole line shows in the caption instead (the screen does this when the bubble
  /// would cover the answer cards). Does nothing when no words bubble is up or a turn's bubble is.
  void wordsToCaption() => _wordsToCaption();

  @override
  void muestra(String id) => _muestra(id);

  void borra(num ms) => _borra(ms);

  void letras(String id) => _letras(id);

  void letrasFin(String id, bool done) => _letrasFin(id, done);

  void callaLetras() => _callaLetras();

  // ---------- the signs ----------

  @override
  ({num x, num y, num w, num h}) frogBox(Map<String, dynamic> q) =>
      px.frogBox(q);

  // juego.js: frog
  // `shadow: false` where the scene casts the frog's shadow in the engine (`frogShadow`): the old flat shadow is
  // then not drawn, and nothing else changes.
  @override
  void frog(Ctx g, Map<String, dynamic> q, int a) =>
      _signs.frog(g, q, a, shadow: frogShadow);

  @override
  void star(Ctx g, num x, num y, num s, [bool hot = false]) =>
      px.star(g, x, y, s, hot);

  @override
  void hand(Ctx g, num x, num y, bool down, num k) => px.hand(g, x, y, down, k);

  @override
  void heart(Ctx g, num x, num y, num s) => px.heart(g, x, y, s);

  @override
  void spot(Ctx g, List<num> b, int a) => px.spot(g, b, a, SW, SH);

  @override
  void bub(Ctx g, String k, num tx, num ty, int a) =>
      _signs.bub(g, k, tx, ty, a);

  // juego.js: respBox
  /// An answer bubble's box, or null.
  List<num>? respBox(String k) => _signs.respBox(k);

  @override
  List<num> bx(String k) => _signs.bx(k);

  // juego.js: fx
  @override
  void fx(Map<String, dynamic> e) {
    e['f0'] = F;
    (W['fx'] as List<dynamic>).add(e);
  }

  // ---------- moving things, touches, and right-move feedback ----------

  @override
  bool at(String k) => _at(k);

  @override
  Future<void> camGo(String k, [int? n]) => _camGo(k, n);

  @override
  Future<void> hopTo(num x, num y, int hops, [num? s1]) =>
      _hopTo(x, y, hops, s1);

  @override
  void bounce([num? h]) => _bounce(h);

  /// A touch that is not an answer: it reacts and gets its name. Poking around is free.
  @override
  void poke(String what, ({int x, int y}) p) => _poke(what, p);

  /// A touch on the picture at ([x], [y]) in the scene's own pixels (juego.js: `tap`). The screen maps a tap on the
  /// display picture to the scene's picture with `displayToPicture` first.
  void tap(num x, num y) => _tap(x, y);

  /// What a touch on [what] counts as while [pn] is waited for: before the door has a name, the door is the house
  /// (`loose`), and a story may let one thing stand for another (`alias`).
  String touchedAs(Pending pn, String what) => _touchedAs(pn, what);

  /// A touch on a named thing, at ([x], [y]). [tap] finds the thing by the hit test; a player with no screen names it.
  void tapThing(String what, num x, num y) => _tapThing(what, x, y);

  void senal(String t, ({int x, int y})? p, bool quieto) =>
      _senal(t, p, quieto);

  @override
  Future<void> bien([String? id]) => _bien(id);

  // ---------- the story ----------

  /// `$name` filled from the story's variables (juego.js: `sub`).
  String fill(String s) => subS(s);

  // juego.js: pasos
  @override
  Future<void> pasos(List<Object?>? list) async {
    final L = list ?? const <Object?>[];
    for (var i = 0; i < L.length; i++) {
      obs.pasosItem(L, i);
      await paso(L[i]);
    }
  }

  // juego.js: paso
  @override
  Future<void> paso(Object? st) {
    final kind = stepKind(st);
    String? id, act;
    if (kind == 'line') {
      id = subS(st);
    } else if (kind == 'say') {
      id = subS((st as Map)['say']);
    } else if (kind == 'act') {
      act = (st as Map)['act'] as String?;
    }
    return obs.step(st, kind, id, act, () => paso0(st));
  }

  // juego.js: espera
  @override
  Future<Map<String, dynamic>> espera(
    List<String> liveSet,
    List<Object?>? lead,
    String? line, [
    Map<String, dynamic>? o,
  ]) async =>
      (await _esperaW(liveSet, lead, line, EsperaOpts.fromMap(o))).asMap();

  // juego.js: baraja
  @override
  List<T> baraja<T>(List<T> a) => barajaList(a);

  // ---------- running it ----------

  // juego.js: step
  /// Lights the first [n] progress dashes.
  void step(num n) {
    // `dots.forEach((d, i) => d.classList.toggle("on", i < n))`: a dash is lit when its index is under n
    view.dotsLit = n <= 0 ? 0 : n.ceil();
    view.changed();
  }

  // juego.js: foot
  @override
  void foot(bool a, bool b, bool c, [bool d = false]) {
    view.foot = StoryFoot(next: a, again: b, home: c, map: d);
    view.changed();
  }

  // juego.js: estado
  @override
  void estado(String s, [bool nopic = false]) {
    view.screen = switch (s) {
      'play' => StoryScreenState.play,
      'end' => StoryScreenState.end,
      _ => StoryScreenState.start,
    };
    view.noPic = nopic;
    view.changed();
  }

  // juego.js: pantalla
  void _pantalla(String? h) {
    view.title = h ?? '';
    view.changed();
  }

  // juego.js: the `#go` click (`ac().resume(); run();`)
  /// The start disc. The sound is opened inside the tap (an iPhone opens it only there), and [run] waits for it to be
  /// open, with the voice, before the first beat (6 s at most for both). Unlike juego.js, which did not wait.
  Future<void> start() {
    _unlocked = clips.unlock().catchError((Object _) {});
    return run();
  }

  /// Plays the story from its beginning. Completes when the end screen is up, or at once when the play was left.
  Future<void> run() => _run();

  /// The X: all sound stops. The caller then goes where he came from.
  void leave() => _leave();

  // ---------- what a test or a player reads (juego.js: window.Story) ----------

  /// `Story.pending`: the touch the story waits for, or null.
  Pending? get pendingNow => pending != null && !pending!.done ? pending : null;

  /// `Story.cap`: the caption shown, or "".
  String get cap => view.captionOn ? view.caption : '';

  /// `Story.bub`: the bubble's words shown, or "".
  String get bubText => view.bubbleOn && view.bubbleKind == BubbleKind.words
      ? view.bubbleText
      : '';

  /// `Story.hab`: the turns' state.
  Map<String, dynamic> get hab => {
    'est': HAB.est,
    'n': HAB.n,
    'hechos': HAB.hechos.toList(),
    'log': [for (final r in HAB.log) Map<String, dynamic>.of(r)],
    'bub': view.bubbleOn
        ? (view.bubbleKind == BubbleKind.words
              ? 'texto'
              : view.bubbleKind == BubbleKind.tick
              ? 'ok'
              : 'mic')
        : '',
    'at': BUBQ,
    'mic': view.mic,
    'disp': _habDisp(),
  };

  /// Can this phone take a turn? (juego.js: `habDisp`; also what Yo asks, for its once-a-day note)
  bool habDisp() => _habDisp();

  // juego.js: `MICB` click
  /// The mic button. The tap starts the recogniser inside the tap itself (the phone wants that).
  void tapMic() {
    final C = HAB.cur;
    if (C != null && HAB.est == 'ready') habEmpieza(C);
  }

  // juego.js: habMarca
  /// The targets of a marked clip, or null.
  List<Target>? habMarca(String id) {
    final cl = LINES[id];
    final t = cl is Map ? cl['tu_turno'] : null;
    if (t is! List || t.isEmpty) return null;
    final out = <Target>[];
    for (final x in t) {
      if (x is! Map) return null;
      final p = x['palabra'], f = x['formas'];
      if (p is! String || f is! List || f.isEmpty) return null;
      out.add((palabra: p, formas: [for (final e in f) e as String]));
    }
    return out;
  }

  /// The turns' record (juego.js: `HAB.log`).
  List<Map<String, dynamic>> get habLog => HAB.log;
}
