/// The play screen: a Noche story lesson, full screen on `NocheColors.lessonGround`
/// (`Noche-Cuento.dc.html`, `Noche-Cuento-AR.dc.html`, `Noche-Mic.dc.html`,
/// `Noche-Motion-Cuento.dc.html`, `Noche-Motion-Tocar.dc.html`,
/// `Noche-Motion-Lugar.dc.html`).
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show StoryFrame;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_story/src/motion.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/speech_session.dart';
import 'package:feature_story/src/runner/story_check.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_runner.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/frame_renderer.dart';
import 'package:feature_story/src/screen/scene_frame.dart';
import 'package:feature_story/src/screen/story_bubble.dart'
    show measureStoryBubble;
import 'package:feature_story/src/screen/story_end.dart';
import 'package:feature_story/src/screen/story_frame_layouts.dart';
import 'package:feature_story/src/screen/story_header.dart';
import 'package:feature_story/src/screen/story_lesson_text.dart';
import 'package:feature_story/src/screen/story_mic.dart';
import 'package:feature_story/src/screen/story_not_ready.dart';
import 'package:feature_story/src/screen/story_screen_layouts.dart';
import 'package:feature_story/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

export 'package:feature_story/src/screen/story_header.dart';
export 'package:feature_story/src/screen/story_lesson_text.dart'
    show StoryLessonText, StorySmallLevelBars;

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Plays [route]'s story. Full screen on `NocheColors.lessonGround`, no tab bar.
///
/// [scenes] makes the scene the story file names. [txt] is the initial TXT
/// captions setting (`TxtMode.con` unless a caller says otherwise). [session]
/// is what speaking remembers until the app is closed.
class StoryScreen extends StatefulWidget {
  const StoryScreen({
    super.key,
    required this.services,
    required this.route,
    required this.scenes,
    this.txt = TxtMode.con,
    this.session,
    this.options,
    this.onOpen,
    this.showPerf = false,
    this.utcOffset,
  });

  static const double sceneHeight = 400;
  static const double endSceneHeight = 296;
  static const double controlsBottom = 32;
  static const double startDiscSize = 72;

  /// A frame-2 scene (page 26): how far above the frame's bottom edge the mic and the start disc stand, in points
  /// (less, down to [controlsOverFrameLeast], where that keeps them inside the band), and how many picture rows above
  /// the band they stand when the answer cards are up.
  static const double controlsOverFrame = 24, controlsOverFrameLeast = 8;
  static const int controlsRowsOverBand = 8;

  final Services services;
  final StoryRoute route;
  final SceneFactory scenes;
  final TxtMode txt;
  final SpeechSession? session;

  /// The old page's address switches, for a check by machine; the route and [txt] fill in the rest.
  final StoryOptions? options;

  /// Told when the story is ready: the runner and the frame (for the dev entry and tests).
  final void Function(StoryRunner runner, FrameRenderer frame)? onOpen;

  /// Shows, in a small chip in a corner, how long the bake of the scene's state now on screen took (the app's
  /// `?perf=1`). Off by default.
  final bool showPerf;

  /// Optional fixed UTC offset for resolving "today" when querying daily
  /// minutes (`null` uses the device's local calendar, matching
  /// `coqui_progress` and `feature_profile`).
  final Duration? utcOffset;

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  StoryRunner? _runner;
  FrameRenderer? _frame;
  Ticker? _ticker;
  ui.FlutterView? _view;
  final _Repaint _repaint = _Repaint();
  Size _stage = Size.zero;
  final GlobalKey _stageKey = GlobalKey(), _micKey = GlobalKey();

  /// Animates the scene window from `400` under the header (`0.0`) to `296` at
  /// the top (`1.0`) when entering the end of the story (`pageIn` on `enter`).
  late final AnimationController _endWindowAnim = AnimationController(
    vsync: this,
    value: 0.0,
  );

  /// Holds `notYet` for [StoryMotion.missHold] (`900 ms`) before replaying the
  /// prompt line on a speaking-turn miss.
  late final AnimationController _missHoldAnim = AnimationController(
    vsync: this,
    duration: StoryMotion.missHold,
  )..addStatusListener(_onMissHoldStatus);

  /// Holds any dash fill triggered during a speaking-turn `right` state for
  /// [StoryMotion.rightDashDelay] (`600 ms`) before letting `NocheDashes` fill.
  late final AnimationController _rightDashAnim = AnimationController(
    vsync: this,
    duration: StoryMotion.rightDashDelay,
  )..addStatusListener(_onRightDashStatus);

  /// The app is not in the foreground (its lifecycle state is not `resumed`): the story's clock is held.
  bool _held = false;

  /// The story's scene is not converted yet: the screen says so (`StoryNotReady`) instead of showing the empty frame.
  bool _notConverted = false;

  /// The story needs a newer app (unsupported `minApp` or an act the scene does not have): the screen says so without starting.
  bool _needsUpdate = false;

  StoryScreenState _lastScreen = StoryScreenState.start;
  NocheMicState? _lastMic;
  bool _rightDashHolding = false;
  int _heldDotsLit = 0;

  /// Snapshot taken right before the story runs so the end screen knows which
  /// focus words are new and how many minutes were logged before the story.
  Set<String> _knownBefore = const {};
  double _beforeMinutes = 0;
  StoryEndSummary? _endSummary;
  StoryFoot? _endSummaryFoot;
  String? _endSummaryTitle;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _held = lifecycle != null && lifecycle != AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.maybeOf(context);
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        _view?.devicePixelRatio ??
        1.0;
    _applyFrameMetrics(
      size: MediaQuery.sizeOf(context),
      insets: MediaQuery.paddingOf(context),
      dpr: dpr,
      notify: false,
    );
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    final view = _view;
    if (!mounted || view == null) return;
    final mq = MediaQueryData.fromView(view);
    _applyFrameMetrics(
      size: mq.size,
      insets: mq.padding,
      dpr: mq.devicePixelRatio,
      notify: true,
    );
  }

  // The story's clock does not advance while the app is out of sight: the runner stops pumping its timers and
  // holds its virtual clock, and on the return it goes on from where it stopped.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _held = state != AppLifecycleState.resumed;
    final r = _runner;
    if (r == null) return;
    if (_held) {
      r.holdClock();
    } else {
      r.resumeClock();
    }
  }

  void _snapshotBeforeRun(Map<String, dynamic> story) {
    final focus = <String>[
      for (final w in (story['focus_words'] as List?) ?? const [])
        if (w is String && w.isNotEmpty) w,
    ];
    _knownBefore = {
      for (final w in focus)
        if ((_s.progress.word(w)?.ear.etapa ?? 0) > 0) w,
    };
    final today = localDayAt(_s.clock.nowMs(), utcOffset: widget.utcOffset);
    _beforeMinutes = _s.progress.minutesOn(today);
    _endSummary = null;
    _endSummaryFoot = null;
    _endSummaryTitle = null;
  }

  void _onMissHoldStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    final r = _runner;
    if (r == null) return;
    if (nocheMicStateOf(r.view) == NocheMicState.notYet && r.canHearAgain) {
      r.hearAgain();
    }
  }

  void _onRightDashStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    _rightDashHolding = false;
    _repaint.ping();
  }

  void _onRunnerViewChanged() {
    final r = _runner;
    if (r == null || !mounted) return;
    final v = r.view;
    final motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: _s.reduceMotion,
    );

    if (v.screen != _lastScreen) {
      final enteringEnd = v.screen == StoryScreenState.end;
      final leavingEnd = _lastScreen == StoryScreenState.end;
      _lastScreen = v.screen;
      if (enteringEnd) {
        _rightDashHolding = false;
        _rightDashAnim.stop();
        _missHoldAnim.stop();
        _endSummary = null;
        _endSummaryFoot = null;
        _endSummaryTitle = null;
        if (motion.reduced) {
          _endWindowAnim.value = 1.0;
        } else {
          _endWindowAnim.duration = motion.pageIn;
          _endWindowAnim.forward(from: _endWindowAnim.value);
        }
      } else if (leavingEnd) {
        _endSummary = null;
        _endSummaryFoot = null;
        _endSummaryTitle = null;
        if (motion.reduced) {
          _endWindowAnim.value = 0.0;
        } else {
          _endWindowAnim.duration = motion.pageOut;
          _endWindowAnim.reverse(from: _endWindowAnim.value);
        }
      }
    }

    final mic = nocheMicStateOf(v);
    if (mic != _lastMic) {
      final enteredNotYet =
          mic == NocheMicState.notYet && _lastMic != NocheMicState.notYet;
      final enteredRight =
          mic == NocheMicState.right && _lastMic != NocheMicState.right;
      _lastMic = mic;

      if (enteredNotYet) {
        _missHoldAnim.duration = StoryMotion.missHold;
        _missHoldAnim.forward(from: 0.0);
      } else if (mic != NocheMicState.notYet && _missHoldAnim.isAnimating) {
        _missHoldAnim.stop();
        _missHoldAnim.value = 0.0;
      }

      if (enteredRight && !motion.reduced) {
        _rightDashHolding = true;
        _heldDotsLit = v.dotsLit;
        _rightDashAnim.duration = StoryMotion.rightDashDelay;
        _rightDashAnim.forward(from: 0.0);
      } else if (mic != NocheMicState.right && _rightDashHolding) {
        _rightDashHolding = false;
        _rightDashAnim.stop();
      }
    }

    _repaint.ping();
  }

  Future<void> _open() async {
    try {
      await _s.course.load();
      if (storyNeedsAppUpdate(
        course: _s.course,
        storyId: widget.route.id,
        info: _s.info,
      )) {
        if (mounted) setState(() => _needsUpdate = true);
        return;
      }
      final story = await _s.course.story(widget.route.id);
      final StoryScene scene;
      try {
        scene = await widget.scenes(story['scene'] as String, _s.rng);
      } on UnimplementedError {
        // the scene is not converted yet (`registryScenes`, coqui_scenes' `loadScene`): not a fault, the screen says so
        if (mounted) setState(() => _notConverted = true);
        return;
      }
      if (storyNeedsAppUpdate(
        course: _s.course,
        storyId: widget.route.id,
        info: _s.info,
        story: story,
        scene: scene.scene,
      )) {
        if (mounted) setState(() => _needsUpdate = true);
        return;
      }
      late final StoryRunner runner;
      final frame = FrameRenderer(
        setup: scene.frame,
        spaces: scene.spaces,
        storyFrame: () => runner.frame,
        reduceMotion: _s.reduceMotion,
      );
      final base = widget.options ?? const StoryOptions();
      runner = StoryRunner(
        storyId: widget.route.id,
        story: story,
        E: scene.scene,
        course: _s.course,
        clips: _s.clips,
        speech: _s.speech,
        progress: _s.progress,
        rng: _s.rng,
        clock: _s.clock,
        memory: _s.storage('juego'),
        options: StoryOptions(
          fast: base.fast,
          listen: widget.route.listen || base.listen,
          txt: widget.txt,
          micOff: base.micOff,
          micStub: base.micStub,
          allOpen: base.allOpen,
          recordsProgress: base.recordsProgress,
          forced: base.forced,
          mem: base.mem,
        ),
        renderer: frame,
        session: widget.session,
        startFrog: scene.startFrog,
        frogShadow: scene.frogShadow,
        spaces: scene.spaces,
      );
      if (runner.isFrame2 && mounted) {
        final (:frame, :landscape) = _storyFrameOf(context);
        runner.setFrame(frame, cardsInBand: !landscape);
      }
      _snapshotBeforeRun(runner.S);
      runner.view.addListener(_onRunnerViewChanged);
      runner.bubbleMetrics = () => _metrics(runner);
      if (_held) runner.holdClock(); // opened while the app was out of sight
      await runner.init();
      if (!mounted) {
        runner.leave();
        return;
      }
      if (runner.isFrame2) {
        final (:frame, :landscape) = _storyFrameOf(context);
        final cardsInBand = !landscape;
        if (frame != runner.frame || cardsInBand != runner.cardsInBand) {
          runner.setFrame(frame, cardsInBand: cardsInBand);
          runner.draw();
        }
      }
      widget.onOpen?.call(runner, frame);
      _ticker = createTicker((_) => runner.pump())..start();
      setState(() {
        _runner = runner;
        _frame = frame;
      });
    } catch (e, st) {
      // no story, or no scene for it (any failure but a scene not converted yet): the frame stays as it is, with its way out;
      // the framework hears why
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'feature_story'),
      );
    }
  }

  // what juego.js read from the page's elements when a turn's bubble chose where to stand
  BubbleMetrics? _metrics(StoryRunner r) {
    if (_stage == Size.zero) return null;
    final turnSize = measureStoryBubble(
      kind: BubbleKind.mic,
      text: '',
      maxWidth: double.infinity,
      language: _s.course.language,
    );
    return BubbleMetrics(
      cw: _stage.width,
      ch: _stage.height,
      bw: turnSize.width,
      bh: turnSize.height,
      mic: _anchor(),
      bandTop: r.bandTopOn(_stage.height),
    );
  }

  ({StoryFrame frame, bool landscape}) _frameForMetrics({
    required Size size,
    required EdgeInsets insets,
    required double dpr,
  }) {
    final landscape = size.width > size.height && size.height <= 600;
    final frame = landscape
        ? StoryFrame.landscape(
            width: size.width,
            height: size.height,
            ratio: dpr,
            top: insets.top,
            bottom: insets.bottom,
            left: insets.left,
            right: insets.right,
          )
        : StoryFrame.portrait(
            width: size.width,
            height: size.height,
            ratio: dpr,
            top: insets.top,
            bottom: insets.bottom,
          );
    return (frame: frame, landscape: landscape);
  }

  /// A frame-2 scene's frame on this screen (page 26, section 1): from its size,
  /// its safe-area insets and which way up it is held.
  ({StoryFrame frame, bool landscape}) _storyFrameOf(BuildContext context) {
    final size = MediaQuery.sizeOf(context),
        insets = MediaQuery.paddingOf(context),
        dpr =
            MediaQuery.maybeDevicePixelRatioOf(context) ??
            View.of(context).devicePixelRatio;
    return _frameForMetrics(size: size, insets: insets, dpr: dpr);
  }

  void _applyFrameMetrics({
    required Size size,
    required EdgeInsets insets,
    required double dpr,
    required bool notify,
  }) {
    final r = _runner;
    if (r == null || !r.isFrame2) return;
    final (:frame, :landscape) = _frameForMetrics(
      size: size,
      insets: insets,
      dpr: dpr,
    );
    final cardsInBand = !landscape;
    if (frame == r.frame && cardsInBand == r.cardsInBand) return;
    final prevDisplay = _frame?.display;
    r.setFrame(frame, cardsInBand: cardsInBand);
    r.draw();
    if (notify) {
      setState(() {});
      if (identical(prevDisplay, _frame?.display)) {
        _repaint.ping();
      }
    } else if (identical(prevDisplay, _frame?.display)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _repaint.ping();
      });
    }
  }

  MicAnchor? _anchor() {
    final stage = _stageKey.currentContext?.findRenderObject(),
        mic = _micKey.currentContext?.findRenderObject();
    if (stage is! RenderBox ||
        mic is! RenderBox ||
        !stage.attached ||
        !mic.attached) {
      return null;
    }
    final sp = stage.localToGlobal(Offset.zero),
        mp = mic.localToGlobal(Offset.zero);
    final view = MediaQuery.sizeOf(context);
    return MicAnchor(
      cx: mp.dx + mic.size.width / 2 - sp.dx,
      top: mp.dy - sp.dy,
      viewLeft: -sp.dx,
      viewRight: view.width - sp.dx,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _missHoldAnim
      ..removeStatusListener(_onMissHoldStatus)
      ..dispose();
    _rightDashAnim
      ..removeStatusListener(_onRightDashStatus)
      ..dispose();
    _endWindowAnim.dispose();
    final r = _runner;
    if (r != null) {
      r.view.removeListener(_onRunnerViewChanged);
      r.leave();
    }
    _repaint.dispose();
    super.dispose();
  }

  void _close() {
    _runner?.leave();
    _s.nav.back();
  }

  void _startOrReplay(StoryRunner r) {
    _snapshotBeforeRun(r.S);
    unawaited(r.start());
  }

  void _onEndPrimary(StoryRunner r, StoryEndNextAction action) {
    switch (action.kind) {
      case StoryEndNextKind.review:
        r.leave();
        _s.nav.go(const ReviewRoute());
      case StoryEndNextKind.story:
        _s.nav.go(StoryRoute(action.storyId!));
      case StoryEndNextKind.map:
        r.leave();
        _s.nav.go(const TabRoute('map'));
    }
  }

  void _onTapMic(StoryRunner r) {
    if (_missHoldAnim.isAnimating) {
      _missHoldAnim.stop();
      _missHoldAnim.value = 0.0;
    }
    r.tapMic();
  }

  void _onHearAgain(StoryRunner r) {
    if (_missHoldAnim.isAnimating) {
      _missHoldAnim.stop();
      _missHoldAnim.value = 0.0;
    }
    r.hearAgain();
  }

  int _displayedDotsLit(StoryView v) {
    if (_rightDashHolding && v.screen != StoryScreenState.end) {
      return _heldDotsLit;
    }
    return v.dotsLit;
  }

  ({String key, Widget child}) _buildPlayTextArea(
    StoryRunner r,
    Language lang,
    NocheMicState? mic,
  ) {
    final v = r.view;
    if (v.screen != StoryScreenState.play) {
      return (key: '', child: const SizedBox.shrink());
    }
    if (mic != null) {
      final speaker = v.turnSpeaker.isNotEmpty ? v.turnSpeaker : v.speaker;
      final key = 'speak|$speaker|${v.turnLine}|${v.turnPromptWords}';
      return (
        key: key,
        child: StoryLessonText(
          key: ValueKey('story_lesson_text_$key'),
          language: lang,
          txtOn: v.txtOn,
          speaker: speaker,
          line: v.turnLine,
          promptPrefix: v.turnPromptPrefix,
          promptWords: v.turnPromptWords,
          arriveDelay: StoryMotion.lessonArriveDelay,
          reduceMotion: _s.reduceMotion,
        ),
      );
    }
    final bubbleShowingWords = v.bubbleOn && v.bubbleKind == BubbleKind.words;
    final line =
        (v.caption.isNotEmpty &&
            !bubbleShowingWords &&
            (v.captionOn || !v.txtOn))
        ? v.caption
        : '';
    final isTouchReplay =
        v.speakingNow && v.touchFeedback?.kind == TouchFeedbackKind.miss;
    final key = (v.speaker.isEmpty && line.isEmpty)
        ? ''
        : 'play|${v.speaker}|$line';
    return (
      key: key,
      child: StoryLessonText(
        key: ValueKey('story_lesson_text_$key'),
        language: lang,
        txtOn: v.txtOn,
        speaker: v.speaker,
        line: line,
        showReplayBars: isTouchReplay,
        arriveDelay: StoryMotion.lessonArriveDelay,
        reduceMotion: _s.reduceMotion,
      ),
    );
  }

  Widget? _buildPlayControls(
    StoryRunner r,
    Language lang,
    NocheMicState? mic,
    NocheMotionData motion,
  ) {
    final v = r.view;
    final controlsDelay = motion.reduced
        ? Duration.zero
        : StoryMotion.controlsArriveDelay;

    if (v.screen == StoryScreenState.start && v.startShown) {
      return StoryArriveSlot(
        key: const ValueKey('story_controls_start'),
        delay: controlsDelay,
        reduceMotion: _s.reduceMotion,
        child: NochePlayDisc(
          key: const Key('story-start-disc'),
          size: StoryScreen.startDiscSize,
          onPressed: () => _startOrReplay(r),
          semanticLabel: StoryWording.startStorySemantic,
        ),
      );
    }
    if (mic != null && v.screen == StoryScreenState.play) {
      return StoryArriveSlot(
        key: const ValueKey('story_controls_mic'),
        delay: controlsDelay,
        reduceMotion: _s.reduceMotion,
        child: KeyedSubtree(
          key: _micKey,
          child: StoryMicControls(
            state: mic,
            language: lang,
            onTapMic: () => _onTapMic(r),
            onHearAgain: r.canHearAgain ? () => _onHearAgain(r) : null,
            replayCount: v.replayCount,
            reduceMotion: _s.reduceMotion,
          ),
        ),
      );
    }
    return null;
  }

  StoryEndSummary _currentEndSummary(StoryRunner r) {
    final v = r.view;
    if (_endSummary == null ||
        _endSummaryFoot != v.foot ||
        _endSummaryTitle != v.title) {
      _endSummaryFoot = v.foot;
      _endSummaryTitle = v.title;
      _endSummary = buildStoryEndSummary(
        storyId: widget.route.id,
        story: r.S,
        foot: v.foot,
        listen: r.OIR,
        course: _s.course,
        progress: _s.progress,
        clock: _s.clock,
        knownBefore: _knownBefore,
        beforeMinutes: _beforeMinutes,
        utcOffset: widget.utcOffset,
      );
    }
    return _endSummary!;
  }

  Widget _buildEndPanel(StoryRunner r, Language lang) {
    final summary = _currentEndSummary(r);
    return StoryEndPanel(
      key: const ValueKey('story_end_panel'),
      summary: summary,
      foot: r.view.foot,
      language: lang,
      onAgain: () => _startOrReplay(r),
      onPrimary: () => _onEndPrimary(r, summary.nextAction),
      onMap: () {
        r.leave();
        _s.nav.go(const TabRoute('map'));
      },
      reduceMotion: _s.reduceMotion,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = _s.course.language;
    final media = MediaQuery.maybeOf(context);
    final disableAnimations =
        (media?.disableAnimations ?? false) || _s.reduceMotion;
    Widget directional(Widget child) {
      final dir = Directionality(
        textDirection: lang.uiTextDirection,
        child: child,
      );
      if (media == null || media.disableAnimations == disableAnimations) {
        return dir;
      }
      return MediaQuery(
        data: media.copyWith(disableAnimations: disableAnimations),
        child: dir,
      );
    }

    final r = _runner, frame = _frame;
    if (_needsUpdate) {
      return directional(
        StoryNotReady(
          onClose: _close,
          line: storyNeedsUpdateLine,
          language: lang,
        ),
      );
    }
    if (_notConverted) {
      return directional(StoryNotReady(onClose: _close, language: lang));
    }
    if (r == null || frame == null) {
      // loading, or no story: the Noche header alone, with its way out
      return directional(
        ColoredBox(
          color: NocheColors.lessonGround,
          child: SafeArea(
            child: Column(
              children: [
                StoryHeader(
                  onClose: _close,
                  language: lang,
                  dots: 5,
                  dotsLit: 0,
                  txtOn: widget.txt != TxtMode.no,
                  reduceMotion: _s.reduceMotion,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final story = ListenableBuilder(
      listenable: _repaint,
      builder: (context, _) {
        // where the mic button is, once it has been laid out
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => r.micAnchor = mounted ? _anchor() : null,
        );
        final v = r.view;
        final mic = nocheMicStateOf(v);
        final motion = StoryMotion.resolve(
          context,
          serviceReduceMotion: _s.reduceMotion,
        );
        final controls = _buildPlayControls(r, lang, mic, motion);
        final playText = _buildPlayTextArea(r, lang, mic);
        final dotsLit = _displayedDotsLit(v);

        if (CoquiLayout.lessonLandscape(context)) {
          return r.isFrame2
              ? buildStoryFrameLandscapeLayout(
                  context: context,
                  runner: r,
                  frame: frame,
                  language: lang,
                  storyId: widget.route.id,
                  reduceMotion: _s.reduceMotion,
                  repaint: _repaint,
                  stageKey: _stageKey,
                  dotsLit: dotsLit,
                  playText: playText,
                  controls: controls,
                  mic: mic,
                  motion: motion,
                  onClose: _close,
                  onStageSize: (s) => _stage = s,
                  buildEndPanel: () => _buildEndPanel(r, lang),
                )
              : buildStoryLandscapeLayout(
                  context: context,
                  runner: r,
                  frame: frame,
                  language: lang,
                  storyId: widget.route.id,
                  reduceMotion: _s.reduceMotion,
                  repaint: _repaint,
                  stageKey: _stageKey,
                  dotsLit: dotsLit,
                  playText: playText,
                  controls: controls,
                  mic: mic,
                  motion: motion,
                  onClose: _close,
                  onStageSize: (s) => _stage = s,
                  buildEndPanel: () => _buildEndPanel(r, lang),
                );
        }
        return r.isFrame2
            ? buildStoryFramePortraitLayout(
                context: context,
                runner: r,
                frame: frame,
                language: lang,
                storyId: widget.route.id,
                reduceMotion: _s.reduceMotion,
                repaint: _repaint,
                endWindowAnim: _endWindowAnim,
                stageKey: _stageKey,
                dotsLit: dotsLit,
                playText: playText,
                controls: controls,
                mic: mic,
                motion: motion,
                onClose: _close,
                onStageSize: (s) => _stage = s,
                buildEndPanel: () => _buildEndPanel(r, lang),
                endSceneHeight: StoryScreen.endSceneHeight,
                controlsOverFrame: StoryScreen.controlsOverFrame,
                controlsOverFrameLeast: StoryScreen.controlsOverFrameLeast,
                controlsRowsOverBand: StoryScreen.controlsRowsOverBand,
              )
            : buildStoryPortraitLayout(
                context: context,
                runner: r,
                frame: frame,
                language: lang,
                storyId: widget.route.id,
                reduceMotion: _s.reduceMotion,
                repaint: _repaint,
                endWindowAnim: _endWindowAnim,
                stageKey: _stageKey,
                dotsLit: dotsLit,
                playText: playText,
                controls: controls,
                mic: mic,
                motion: motion,
                onClose: _close,
                onStageSize: (s) => _stage = s,
                buildEndPanel: () => _buildEndPanel(r, lang),
                sceneHeight: StoryScreen.sceneHeight,
                endSceneHeight: StoryScreen.endSceneHeight,
                controlsBottom: StoryScreen.controlsBottom,
              );
      },
    );
    if (!widget.showPerf) return directional(story);
    return directional(
      Stack(
        fit: StackFit.expand,
        children: [
          story,
          PositionedDirectional(
            top: CoquiLayout.safeTop(context) + StoryHeader.height + 4,
            end: 4,
            child: ValueListenableBuilder<double?>(
              valueListenable: frame.currentBakeMs,
              builder: (context, ms, _) => StoryPerfChip(bakeMs: ms),
            ),
          ),
        ],
      ),
    );
  }
}

/// The corner chip of `showPerf`: the bake time of the scene's state now on screen, in ms. It takes no touch: it stands over
/// the picture, and the old page has no such chip to put a finger on.
class StoryPerfChip extends StatelessWidget {
  const StoryPerfChip({super.key, required this.bakeMs});

  /// Null before the first frame.
  final double? bakeMs;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      key: const Key('story-perf-chip'),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        borderRadius: BorderRadius.circular(NocheSize.grid),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 8,
          vertical: 4,
        ),
        child: Text(
          StoryWording.sceneBake(bakeMs),
          textDirection: TextDirection.ltr,
          style: NocheType.bodySmall.copyWith(color: NocheColors.text),
        ),
      ),
    ),
  );
}
