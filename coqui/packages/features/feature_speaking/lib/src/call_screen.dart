/// The live speaking call screen, powered by [CallController] and shared Noche components.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_end_views.dart';
import 'package:feature_speaking/src/call_live_widgets.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen speaking call for one place (`CallRoute`) on [NocheColors.lessonGround].
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.services,
    required this.placeId,
    this.callId,
  });

  final Services services;
  final String placeId;
  final String? callId;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with TickerProviderStateMixin {
  late final CallController c;
  Timer? _ticker;

  late final AnimationController _enterController = AnimationController(
    vsync: this,
  );
  bool _enterStarted = false;
  NocheMotionData _enterMotion = NocheMotion.normal;
  Duration _enterTotal = Duration.zero;

  late final AnimationController _pictureSwapController = AnimationController(
    vsync: this,
    value: 1.0,
  );
  NocheMotionData _pictureSwapMotion = NocheMotion.normal;
  String? _lastPictureWord;
  bool _lastPictureShown = false;

  late final AnimationController _exitController = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_handleExitStatus);
  NocheMotionData _exitMotion = NocheMotion.normal;
  bool _prevLive = true;
  CallOutgoingLiveSnapshot? _lastLiveSnapshot;
  CallOutgoingLiveSnapshot? _outgoingSnapshot;

  String _lastDannyLine = '';
  bool _lastDannyMuted = false;
  int _dannyLineSeq = 0;
  String _lastHeardLine = '';
  int _heardLineSeq = 0;
  String _lastNote = '';
  int _noteSeq = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.services;
    c = CallController(
      session: s.call,
      clock: s.clock,
      course: s.course,
      progress: s.progress,
      placeId: widget.placeId,
      callId: widget.callId,
      entitlements: s.entitlements,
      clips: s.clips,
      onClose: s.nav.back,
    );
    c.open();
    _lastPictureWord = c.pictureWord;
    _lastPictureShown = c.pictureShown;
    _lastDannyLine = c.dannyLine;
    _lastDannyMuted = c.lineMuted;
    _lastHeardLine = c.heardLine;
    _lastNote = c.note;
    _prevLive = c.state != CallState.done && c.state != CallState.err;
    if (_prevLive) {
      _lastLiveSnapshot = _captureLiveSnapshot();
    }
    c.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_enterStarted) return;
    _enterStarted = true;
    _enterMotion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.services.reduceMotion,
    );
    final chromeEnd = SpeakingMotion.callChromeAfter + _enterMotion.quick;
    final pictureEnd = SpeakingMotion.callPictureAfter + _enterMotion.move;
    _enterTotal = chromeEnd > pictureEnd ? chromeEnd : pictureEnd;
    if (_enterTotal <= Duration.zero) {
      _enterController.value = 1.0;
    } else {
      _enterController.duration = _enterTotal;
      _enterController.forward(from: 0.0);
    }
  }

  CallOutgoingLiveSnapshot _captureLiveSnapshot() => CallOutgoingLiveSnapshot(
    picturePair: c.picturePair,
    pictureShown: c.pictureShown,
    dannyLine: c.dannyLine,
    lineMuted: c.lineMuted,
    heardLine: c.heardLine,
    micState: c.state,
    ring: c.ring,
    wave: c.wave,
  );

  void _handleExitStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _outgoingSnapshot != null &&
        mounted) {
      setState(() {
        _outgoingSnapshot = null;
      });
    }
  }

  void _changed() {
    if (!mounted) return;
    final nowLive = c.state != CallState.done && c.state != CallState.err;

    final pictureChanged =
        c.pictureWord != _lastPictureWord ||
        (c.pictureShown && !_lastPictureShown);
    _lastPictureWord = c.pictureWord;
    _lastPictureShown = c.pictureShown;
    if (pictureChanged &&
        _enterStarted &&
        nowLive &&
        c.pictureWord != null &&
        c.pictureShown) {
      _pictureSwapMotion = SpeakingMotion.resolve(
        context,
        serviceReduceMotion: widget.services.reduceMotion,
      );
      _pictureSwapController.duration = _pictureSwapMotion.move;
      _pictureSwapController.forward(from: 0.0);
    }

    if (c.dannyLine != _lastDannyLine || c.lineMuted != _lastDannyMuted) {
      _lastDannyLine = c.dannyLine;
      _lastDannyMuted = c.lineMuted;
      if (!c.lineMuted && c.dannyLine.isNotEmpty) {
        _dannyLineSeq++;
      }
    }

    if (c.heardLine != _lastHeardLine) {
      _lastHeardLine = c.heardLine;
      if (c.heardLine.isNotEmpty) {
        _heardLineSeq++;
      }
    }

    if (c.note != _lastNote) {
      _lastNote = c.note;
      if (c.note.isNotEmpty) {
        _noteSeq++;
      }
    }

    if (_prevLive && !nowLive) {
      _outgoingSnapshot = _lastLiveSnapshot;
      _exitMotion = SpeakingMotion.resolve(
        context,
        serviceReduceMotion: widget.services.reduceMotion,
      );
      _exitController.duration = _exitMotion.quick;
      _exitController.forward(from: 0.0);
    } else if (nowLive) {
      _lastLiveSnapshot = _captureLiveSnapshot();
    }
    _prevLive = nowLive;

    setState(() {});
    _syncTicker();
  }

  void _syncTicker() {
    if (c.ticking && _ticker == null) {
      _ticker = Timer.periodic(SpeakingMotion.callTick, (_) => c.tick());
    } else if (!c.ticking && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    c.removeListener(_changed);
    c.dispose();
    _enterController.dispose();
    _pictureSwapController.dispose();
    _exitController
      ..removeStatusListener(_handleExitStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final land = CallMetrics.landscape(size);
    final safe = mq.padding;
    final reduce = widget.services.reduceMotion || mq.disableAnimations;
    final motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.services.reduceMotion,
    );
    final done = c.state == CallState.done;
    final err = c.state == CallState.err;
    final live = !done && !err;
    final lang = widget.services.course.language;
    final dir = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : Directionality.of(context);
    return MediaQuery(
      data: mq.copyWith(disableAnimations: reduce),
      child: Directionality(
        textDirection: dir,
        child: Semantics(
          key: const Key('call-screen'),
          container: true,
          label: CallTexts.callPartner(lang.partnerName),
          child: ColoredBox(
            color: NocheColors.lessonGround,
            child: Padding(
              padding: EdgeInsetsDirectional.only(top: land ? 0 : safe.top),
              child: land
                  ? _landscape(context, lang, size, safe, reduce, motion, live)
                  : _portrait(context, lang, size, safe, reduce, motion, live),
            ),
          ),
        ),
      ),
    );
  }

  // ---- the pieces ----

  /// Top bar: 48x48 close button at the start, tabular mm:ss timer at the end.
  Widget _bar(Language lang) => CallTopBar(
    enterController: _enterController,
    enterTotal: _enterTotal,
    enterMotion: _enterMotion,
    lang: lang,
    timerText: c.timerText,
    showTimer: c.state != CallState.done,
    lastMinuteWarning: c.lastMinuteWarning,
    onClose: c.closeX,
  );

  /// The picture the partner shows, whole-number scaled; keeps its room when hidden.
  Widget _picture(Size size, double dpr) {
    final box = CallPictureBox(
      size: size,
      dpr: dpr,
      pair: c.picturePair,
      shown: c.pictureShown,
      pictures: widget.services.pictures,
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_enterController, _pictureSwapController]),
      builder: (context, child) {
        final double p;
        final double row;
        if (_pictureSwapController.isAnimating) {
          p = _pictureSwapMotion.enter
              .transform(_pictureSwapController.value)
              .clamp(0.0, 1.0);
          row = _pictureSwapMotion.row;
        } else {
          final elapsedUs =
              _enterController.value * _enterTotal.inMicroseconds.toDouble();
          p = _enterController.isCompleted
              ? 1.0
              : SpeakingMotion.segmentProgressUs(
                  elapsedUs: elapsedUs,
                  start: SpeakingMotion.callPictureAfter,
                  duration: _enterMotion.move,
                  curve: _enterMotion.enter,
                );
          row = _enterMotion.row;
        }
        final dy = row * (1.0 - p);
        return Transform.translate(
          key: const ValueKey('call-picture-motion'),
          offset: Offset(0, dy),
          child: Opacity(opacity: p, child: child),
        );
      },
      child: box,
    );
  }

  /// Partner's line (two lines at most) and what the app heard under it.
  Widget _texts(Language lang, {required TextAlign align}) {
    final courseLocale = Locale(lang.code);
    final lineStyle = c.lineMuted
        ? CallText.lineMuted
        : NocheType.forScript(CallText.line, lang.script);
    final heardStyle = NocheType.forScript(CallText.heard, lang.script);
    final partnerKey = (!c.lineMuted && c.dannyLine.isNotEmpty)
        ? '${_dannyLineSeq}_${c.dannyLine}'
        : null;
    final heardKey = c.heardLine.isNotEmpty
        ? '${_heardLineSeq}_${c.heardLine}'
        : null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: CallMetrics.textMax),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: CallMetrics.lineBox),
            child: CallRisingLine(
              contentKey: partnerKey,
              animateInitial: partnerKey != null,
              serviceReduceMotion: widget.services.reduceMotion,
              motionKey: const ValueKey('call-partner-line-motion'),
              child: Text(
                c.dannyLine,
                textAlign: align,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: c.lineMuted ? null : courseLocale,
                style: lineStyle,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: CallMetrics.heardBox),
            child: CallRisingLine(
              contentKey: heardKey,
              animateInitial: heardKey != null,
              serviceReduceMotion: widget.services.reduceMotion,
              motionKey: const ValueKey('call-heard-line-motion'),
              child: Text(
                c.heardLine,
                textAlign: align,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                locale: courseLocale,
                style: heardStyle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Outline Help button; keeps its room before the call connects.
  Widget _help(NocheMotionData motion) => CallHelpButton(
    show: c.state != CallState.idle && c.state != CallState.connecting,
    helpPressed: c.helpPressed,
    motion: motion,
    onPressed: c.help,
  );

  Widget _mic(
    BuildContext context,
    Language lang,
    bool reduce,
    NocheMotionData motion, {
    required bool land,
    required bool live,
  }) => CallMicHero(
    state: c.state,
    language: lang,
    ring: c.ring,
    wave: c.wave,
    label: c.label,
    reduce: reduce,
    motion: motion,
    land: land,
    live: live,
    onTap: () => unawaited(c.start()),
  );

  TextAlign _englishAlign(Language lang, TextAlign align) =>
      lang.direction == LanguageDirection.rtl && align == TextAlign.start
      ? TextAlign.end
      : align;

  Widget _note(Language lang, {required TextAlign align}) {
    final noteKey = c.note.isNotEmpty ? '${_noteSeq}_${c.note}' : null;
    return Semantics(
      liveRegion: true,
      child: ConstrainedBox(
        key: const ValueKey('call-note'),
        constraints: const BoxConstraints(minHeight: 20),
        child: CallRisingLine(
          contentKey: noteKey,
          animateInitial: noteKey != null,
          serviceReduceMotion: widget.services.reduceMotion,
          motionKey: const ValueKey('call-note-motion'),
          child: c.note.isEmpty
              ? const SizedBox.shrink()
              : Text(
                  c.note,
                  textAlign: _englishAlign(lang, align),
                  textDirection: TextDirection.ltr,
                  style: CallText.note,
                ),
        ),
      ),
    );
  }

  /// One plain error line in the middle with calm arrival.
  Widget _error(Language lang) => CallErrorArrival(
    errorLine: c.errorLine,
    backLabel: c.errorBack
        ? SpeakWording.backToSpeak(
            lang.tabNames[CoquiTabs.speakId] ?? CoquiLabels.speak,
          )
        : null,
    onBack: c.close,
    serviceReduceMotion: widget.services.reduceMotion,
  );

  /// End summary: "Call done", "N min · M words said", 40-high outline word
  /// pills, and primary back button.
  Widget _summary(
    Language lang,
    Size size,
    EdgeInsets safe, {
    required bool land,
  }) {
    final top = land ? 8.0 : size.height * .35 - 56;
    final speakTabName = lang.tabNames[CoquiTabs.speakId] ?? CoquiLabels.speak;
    return CallDoneSummary(
      lang: lang,
      summaryLine: c.summaryLine,
      said: c.said,
      speakTabName: speakTabName,
      topPadding: top < 0 ? 0 : top,
      bottomSafe: safe.bottom,
      summaryAlign: _englishAlign(lang, TextAlign.start),
      serviceReduceMotion: widget.services.reduceMotion,
      onBack: c.close,
    );
  }

  Widget _nonLiveArea(
    BuildContext context,
    Language lang,
    Size size,
    double dpr,
    EdgeInsets safe, {
    required bool land,
  }) {
    final incoming = c.state == CallState.err
        ? _error(lang)
        : _summary(lang, size, safe, land: land);
    final snap = _outgoingSnapshot;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (snap != null)
          IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _exitController,
                builder: (context, child) {
                  final opacity =
                      (1.0 - _exitMotion.exit.transform(_exitController.value))
                          .clamp(0.0, 1.0);
                  return Opacity(
                    key: const ValueKey('call-exit-fade'),
                    opacity: opacity,
                    child: child,
                  );
                },
                child: CallOutgoingLiveVisual(
                  snapshot: snap,
                  lang: lang,
                  size: size,
                  dpr: dpr,
                  safe: safe,
                  land: land,
                  pictures: widget.services.pictures,
                ),
              ),
            ),
          ),
        incoming,
      ],
    );
  }

  // ---- portrait ----

  Widget _portrait(
    BuildContext context,
    Language lang,
    Size size,
    EdgeInsets safe,
    bool reduce,
    NocheMotionData motion,
    bool live,
  ) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Column(
      children: [
        _bar(lang),
        Expanded(
          child: !live
              ? _nonLiveArea(context, lang, size, dpr, safe, land: false)
              : Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 16,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _picture(size, dpr),
                        const SizedBox(height: 16),
                        _texts(lang, align: TextAlign.center),
                      ],
                    ),
                  ),
                ),
        ),
        if (live)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              16,
              0,
              16,
              24 + safe.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _mic(context, lang, reduce, motion, land: false, live: live),
                const SizedBox(height: 4),
                _note(lang, align: TextAlign.center),
                const SizedBox(height: 12),
                _help(motion),
              ],
            ),
          ),
      ],
    );
  }

  // ---- landscape ----

  Widget _landscape(
    BuildContext context,
    Language lang,
    Size size,
    EdgeInsets safe,
    bool reduce,
    NocheMotionData motion,
    bool live,
  ) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (!live) {
      return Column(
        children: [
          _bar(lang),
          Expanded(
            child: _nonLiveArea(context, lang, size, dpr, safe, land: true),
          ),
        ],
      );
    }
    return Row(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          child: Center(child: _picture(size, dpr)),
        ),
        Expanded(
          child: Column(
            children: [
              _bar(lang),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 16),
                    child: _texts(lang, align: TextAlign.start),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  0,
                  0,
                  16,
                  16 + safe.bottom,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _mic(context, lang, reduce, motion, land: true, live: live),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _note(lang, align: TextAlign.start),
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _help(motion),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
