// The names of the old file are kept, Spanish ones and capitals included, so the port reads line for line against it
// (page 12, sections 4 and 6): the lints on names are off in this file and its helpers.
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

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart'
    hide hand, heart, star, spot, frogBox;
import 'package:coqui_pixel/coqui_pixel.dart'
    as px
    show hand, heart, star, spot, frogBox;
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/observer.dart';
import 'package:feature_story/src/runner/pending.dart';
import 'package:feature_story/src/runner/renderer.dart';
import 'package:feature_story/src/runner/speech_session.dart';
import 'package:feature_story/src/runner/split_story.dart';
import 'package:feature_story/src/runner/story_interaction_controller.dart';
import 'package:feature_story/src/runner/story_lifecycle_controller.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_runner_types.dart';
import 'package:feature_story/src/runner/story_speech_controller.dart';
import 'package:feature_story/src/runner/story_step_executor.dart';
import 'package:feature_story/src/runner/story_turn_controller.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/runner/timers.dart';

export 'package:feature_story/src/runner/story_runner_types.dart';
export 'package:feature_story/src/runner/story_step_executor.dart'
    show stepKind;
export 'package:feature_story/src/runner/story_turn_controller.dart'
    show heardRight;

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

    _speech = StorySpeechController(
      S: S,
      E: E,
      course: course,
      clips: clips,
      options: options,
      timers: this.timers,
      obs: obs,
      view: this.view,
      getRunId: () => runId,
      isRunning: () => running,
      getW: () => W,
      getCam: () => cam,
      bandTopOn: bandTopOn,
      sleep: sleep,
      getPendingNow: () => pendingNow,
      isTurnBusy: () => _turns.habOcupado(),
      isTurnOk: () => _turns.HAB.est == 'ok',
      isTurnGuardActive: () => _turns.HAB.guard,
      activeTurnClipId: () {
        if (_turns.HAB.log.isEmpty) return null;
        final id = _turns.HAB.log.last['id'];
        return id is String && id.isNotEmpty ? id : null;
      },
      coversCards: bubbleCoversCards,
      getMicAnchor: () => micAnchor,
      frogBox: frogBox,
      refreshSpeech: () => _turns.refreshSpeech(),
    );

    _turns = StoryTurnController(
      S: S,
      E: E,
      course: course,
      speech: speech,
      progress: progress,
      options: options,
      timers: this.timers,
      session: this.session,
      view: this.view,
      sfx: SFX,
      speechController: _speech,
      getRunId: () => runId,
      now: now,
      wait: wait,
      getW: () => W,
      getCam: () => cam,
      getPending: () => pending,
      getBubbleMetrics: () => bubbleMetrics?.call(),
      coversCards: bubbleCoversCards,
      senal: senal,
    );

    _interaction = StoryInteractionController(
      S: S,
      E: E,
      course: course,
      options: options,
      timers: this.timers,
      view: this.view,
      sfx: SFX,
      spaces: spaces,
      signs: _signs,
      band: _band,
      speechController: _speech,
      tick: TICK,
      getFrame: () => _frame,
      getCardsInBand: () => _cardsInBand,
      isAnswerCard: _isAnswerCard,
      getF: () => F,
      now: now,
      getW: () => W,
      getCam: () => cam,
      setCam: (c) => cam = c,
      getPending: () => pending,
      isRunning: () => running,
      isTurnBusy: () => _turns.habOcupado(),
      sleep: sleep,
      wait: wait,
      fx: fx,
      respBox: respBox,
      bx: bx,
    );

    _steps = StoryStepExecutor(
      storyId: storyId,
      S: S,
      wordTable: wordTable,
      E: E,
      course: course,
      rng: rng,
      options: options,
      timers: this.timers,
      obs: obs,
      sfx: SFX,
      speechController: _speech,
      turnController: _turns,
      interaction: _interaction,
      getRunId: () => runId,
      now: now,
      sleep: sleep,
      wait: wait,
      getW: () => W,
      getV: () => V,
      getRonda: () => ronda,
      getLog: () => LOG,
      getUlt: () => ULT,
      getMem: () => MEM,
      saveMemory: (k, v) => _lifecycle.saveMemory(k, v),
      getPending: () => pending,
      setPending: (p) => pending = p,
      step: step,
      bx: bx,
    );

    _lifecycle = StoryLifecycleController(
      storyId: storyId,
      S: S,
      E: E,
      course: course,
      clips: clips,
      progress: progress,
      memory: memory,
      options: options,
      timers: this.timers,
      view: this.view,
      sfx: SFX,
      startFrog: startFrog,
      spaces: spaces,
      speechController: _speech,
      turnController: _turns,
      interaction: _interaction,
      steps: _steps,
      tick: TICK,
      getRunId: () => runId,
      incrementRunId: () => ++runId,
      setRunning: (v) => running = v,
      now: now,
      sleep: sleep,
      loop: _loop,
      draw: draw,
      getW: () => W,
      setW: (v) => W = v,
      getV: () => V,
      setV: (v) => V = v,
      setPending: (p) => pending = p,
      getRonda: () => ronda,
      getLog: () => LOG,
      setLog: (v) => LOG = v,
      getUlt: () => ULT,
      setUlt: (v) => ULT = v,
      getMem: () => MEM,
      setMem: (v) => MEM = v,
      step: step,
      foot: foot,
      estado: estado,
      pantalla: _pantalla,
    );

    this.view.txtOn = txtOn;
    _lifecycle.loadMemory();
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

  late final StorySpeechController _speech;
  late final StoryTurnController _turns;
  late final StoryInteractionController _interaction;
  late final StoryStepExecutor _steps;
  late final StoryLifecycleController _lifecycle;

  // ---------- the frame, and the view of a frame-2 scene ----------

  StoryFrame _frame;
  bool _cardsInBand = true;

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
      _interaction.onFrameChanged();
    }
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
  int get SW => spaces?.space(_interaction.here.space).w ?? E.SW;
  @override
  int get SH => spaces?.space(_interaction.here.space).h ?? E.SH;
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
  Set<Object> get live => _speech.live;
  @override
  String? get TALK => _speech.TALK;
  set TALK(String? value) => _speech.TALK = value;
  @override
  final Map<String, List<String>> BUBL = newBUBL();
  @override
  late final SpriteLib lib;
  @override
  late final Sfx SFX;

  /// `pending`: the touch the story waits for, if any.
  Pending? pending;
  bool running = false;
  List<Decision> LOG = [];
  Map<String, dynamic> ULT = {};
  Map<String, dynamic> MEM = {};
  int get speaking => _speech.speaking;
  set speaking(int value) => _speech.speaking = value;

  // the voice
  Map<String, dynamic> get LINES => _speech.LINES;
  set LINES(Map<String, dynamic> value) => _speech.LINES = value;
  bool get VOICE => _speech.VOICE;
  set VOICE(bool value) => _speech.VOICE = value;
  Future<void> get voiceReady => _speech.voiceReady;
  set voiceReady(Future<void> value) => _speech.voiceReady = value;

  // the words on screen
  bool get SINLETRAS => _speech.SINLETRAS;
  set SINLETRAS(bool value) => _speech.SINLETRAS = value;
  String? get BUBQ => _speech.BUBQ;
  set BUBQ(String? value) => _speech.BUBQ = value;
  bool get MBUB => _speech.MBUB;
  set MBUB(bool value) => _speech.MBUB = value;
  TxtMode get TXT => _speech.txt;

  /// Whether captions (TXT) are currently enabled.
  bool get txtOn => _speech.txtOn;

  // speaking
  Hab get HAB => _turns.HAB;

  /// Asked by a turn's bubble: the stage's size and the bubble's, and where the mic button is, as the screen has them
  /// (juego.js measured the page's elements). Null: no screen. Then a turn's bubble never counts as covering anyone.
  BubbleMetrics? Function()? bubbleMetrics;

  /// Where the mic button is, in the stage's pixels, when the screen knows (a turn's bubble that sits above it).
  MicAnchor? micAnchor;

  // ---------- starting ----------

  /// Gets the story ready to be played: the scene's views, the progress dashes, the tick, and the voice, which loads while
  /// the start disc is shown ([run] waits for it and for the sound to be open, 6 s at most). Call once, before [start].
  Future<void> init() => _lifecycle.init();

  /// Reads the story's lines and gets their recordings ready. [VOICE] is true when every line has one.
  Future<void> loadVoice() => _speech.loadVoice();

  @override
  void fresh() => _lifecycle.fresh();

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
        _interaction.advanceCameraMove(F);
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
      _speech.tone(f0, at, dur, type, vol, f1);

  /// The sound button (juego.js: `#snd` click).
  void toggleMute() => _speech.toggleMute();

  /// The Noche TXT captions toggle pill in the story header.
  void toggleTxt() => _speech.toggleTxt();

  /// Whether the "hear it again" control can replay a clip right now.
  bool get canHearAgain => _speech.canHearAgain;

  /// Replays the current prompt/question clip when the learner taps "hear it again".
  void hearAgain() => _speech.hearAgain();

  /// How long a line lasts, seconds: its recording's length, or a guess from its words when it has none.
  double dur(String id) => _speech.dur(id);

  Future<bool> playClip(String id) => _speech.playClipPublic(id);

  /// Stops what is playing: each line ends, as not heard to its end.
  void hush() => _speech.hush();

  @override
  Future<void> say(String id, [num? gap]) => _speech.sayPublic(id, gap);

  // ---------- the words on screen: speech bubbles and captions ----------

  Partes partes(String id) => _speech.partes(id);

  @override
  List<num>? donde(String? quien) => _speech.donde(quien);

  /// The clip id of the line [muestra] showed last, or the active speaking
  /// turn's clip id while [MBUB] is up; null when none has been shown.
  String? get activeBubbleClipId => _speech.activeBubbleClipId;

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
  }) => _speech.placeBubbleFor(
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
  ) {
    final resp = W['resp'];
    if (resp is! List || resp.isEmpty) return false;
    final r = bubbleRectOf(pl, bw, bh);
    for (final k in resp) {
      final b = respBox(k as String);
      if (b != null && boxesMeet(r, stageBoxOf(b, 3, cam, cw, ch))) return true;
    }
    return false;
  }

  /// The words bubble goes away and the whole line shows in the caption instead (the screen does this when the bubble
  /// would cover the answer cards). Does nothing when no words bubble is up or a turn's bubble is.
  void wordsToCaption() => _speech.wordsToCaption();

  @override
  void muestra(String id) => _speech.muestra(id);

  void borra(num ms) => _speech.borra(ms);

  void letras(String id) => _speech.letras(id);

  void letrasFin(String id, bool done) => _speech.letrasFin(id, done);

  void callaLetras() => _speech.callaLetras();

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
  bool at(String k) => _interaction.at(k);

  @override
  Future<void> camGo(String k, [int? n]) => _interaction.camGo(k, n);

  @override
  Future<void> hopTo(num x, num y, int hops, [num? s1]) =>
      _interaction.hopTo(x, y, hops, s1);

  @override
  void bounce([num? h]) => _interaction.bounce(h);

  /// A touch that is not an answer: it reacts and gets its name. Poking around is free.
  @override
  void poke(String what, ({int x, int y}) p) => _interaction.poke(what, p);

  /// A touch on the picture at ([x], [y]) in the scene's own pixels (juego.js: `tap`). The screen maps a tap on the
  /// display picture to the scene's picture with `displayToPicture` first.
  void tap(num x, num y) => _interaction.tap(x, y);

  /// What a touch on [what] counts as while [pn] is waited for: before the door has a name, the door is the house
  /// (`loose`), and a story may let one thing stand for another (`alias`).
  String touchedAs(Pending pn, String what) => _interaction.touchedAs(pn, what);

  /// A touch on a named thing, at ([x], [y]). [tap] finds the thing by the hit test; a player with no screen names it.
  void tapThing(String what, num x, num y) => _interaction.tapThing(what, x, y);

  void senal(String t, ({int x, int y})? p, bool quieto) =>
      _interaction.senal(t, p, quieto);

  @override
  Future<void> bien([String? id]) => _interaction.bien(id);

  // ---------- the story ----------

  /// `$name` filled from the story's variables (juego.js: `sub`).
  String fill(String s) => _steps.subS(s);

  // juego.js: pasos
  @override
  Future<void> pasos(List<Object?>? list) => _steps.pasos(list);

  // juego.js: paso
  @override
  Future<void> paso(Object? st) => _steps.paso(st);

  // juego.js: espera
  @override
  Future<Map<String, dynamic>> espera(
    List<String> liveSet,
    List<Object?>? lead,
    String? line, [
    Map<String, dynamic>? o,
  ]) async => (await _steps.esperaW(
    liveSet,
    lead,
    line,
    EsperaOpts.fromMap(o),
  )).asMap();

  // juego.js: baraja
  @override
  List<T> baraja<T>(List<T> a) => _steps.barajaList(a);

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
  Future<void> start() => _lifecycle.start();

  /// Plays the story from its beginning. Completes when the end screen is up, or at once when the play was left.
  Future<void> run() => _lifecycle.run();

  /// The X: all sound stops. The caller then goes where he came from.
  void leave() => _lifecycle.leave();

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
  Map<String, dynamic> get hab => _turns.habSnapshot();

  /// Can this phone take a turn? (juego.js: `habDisp`; also what Yo asks, for its once-a-day note)
  bool habDisp() => _turns.habDisp();

  // juego.js: `MICB` click
  /// The mic button. The tap starts the recogniser inside the tap itself (the phone wants that).
  void tapMic() => _turns.tapMic();

  // juego.js: habMarca
  /// The targets of a marked clip, or null.
  List<Target>? habMarca(String id) => _turns.habMarca(id);

  /// The turns' record (juego.js: `HAB.log`).
  List<Map<String, dynamic>> get habLog => _turns.HAB.log;
}
