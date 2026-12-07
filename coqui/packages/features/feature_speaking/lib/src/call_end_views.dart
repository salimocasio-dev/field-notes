/// End-of-call summary, error arrival, and outgoing live snapshot views.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_live_widgets.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/call_mic.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Frozen visual state of the live call captured right before transitioning to done/error.
class CallOutgoingLiveSnapshot {
  const CallOutgoingLiveSnapshot({
    required this.picturePair,
    required this.pictureShown,
    required this.dannyLine,
    required this.lineMuted,
    required this.heardLine,
    required this.micState,
    required this.ring,
    required this.wave,
  });

  final ReviewPair? picturePair;
  final bool pictureShown;
  final String dannyLine;
  final bool lineMuted;
  final String heardLine;
  final CallState micState;
  final double ring;
  final double wave;
}

/// Passive snapshot of the outgoing live layout rendered behind incoming end views.
class CallOutgoingLiveVisual extends StatelessWidget {
  const CallOutgoingLiveVisual({
    super.key,
    required this.snapshot,
    required this.lang,
    required this.size,
    required this.dpr,
    required this.safe,
    required this.land,
    required this.pictures,
  });

  final CallOutgoingLiveSnapshot snapshot;
  final Language lang;
  final Size size;
  final double dpr;
  final EdgeInsets safe;
  final bool land;
  final PictureSource pictures;

  @override
  Widget build(BuildContext context) {
    final courseLocale = Locale(lang.code);
    final lineStyle = snapshot.lineMuted
        ? CallText.lineMuted
        : NocheType.forScript(CallText.line, lang.script);
    final heardStyle = NocheType.forScript(CallText.heard, lang.script);
    final align = land ? TextAlign.start : TextAlign.center;
    final texts = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: CallMetrics.textMax),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: CallMetrics.lineBox),
            child: Text(
              snapshot.dannyLine,
              textAlign: align,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              locale: snapshot.lineMuted ? null : courseLocale,
              style: lineStyle,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: CallMetrics.heardBox),
            child: Text(
              snapshot.heardLine,
              textAlign: align,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              locale: courseLocale,
              style: heardStyle,
            ),
          ),
        ],
      ),
    );
    final pic = CallPictureBox(
      size: size,
      dpr: dpr,
      pair: snapshot.picturePair,
      shown: snapshot.pictureShown,
      pictures: pictures,
    );
    final passiveMic = MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: buildCallNocheMic(
        state: snapshot.micState,
        language: lang,
        ring: snapshot.ring,
        wave: snapshot.wave,
        compactLabel: true,
        labelGap: 8,
        barGroupGap: land ? 8 : NocheMic.defaultBarGroupGap,
        onPressed: null,
      ),
    );

    if (land) {
      return Row(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Center(child: pic),
          ),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 16),
                      child: texts,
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
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: passiveMic,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [pic, const SizedBox(height: 16), texts],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24 + safe.bottom),
          child: passiveMic,
        ),
      ],
    );
  }
}

/// Staggered `"Call done"` summary: title, `NocheLtr` summary line, 40-high
/// outline word pills (staggered `stagger` apart for indices 0..4; index >= 5
/// shares index 4's start), and orange Back button landing last (`nextDelay`).
class CallDoneSummary extends StatefulWidget {
  const CallDoneSummary({
    super.key,
    required this.lang,
    required this.summaryLine,
    required this.said,
    required this.speakTabName,
    required this.topPadding,
    required this.bottomSafe,
    required this.summaryAlign,
    required this.serviceReduceMotion,
    required this.onBack,
  });

  final Language lang;
  final String summaryLine;
  final List<String> said;
  final String speakTabName;
  final double topPadding;
  final double bottomSafe;
  final TextAlign summaryAlign;
  final bool serviceReduceMotion;
  final VoidCallback onBack;

  @override
  State<CallDoneSummary> createState() => _CallDoneSummaryState();
}

class _CallDoneSummaryState extends State<CallDoneSummary>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  NocheMotionData _motion = NocheMotion.normal;
  bool _started = false;
  Duration _total = Duration.zero;

  Duration _titleStart() => SpeakingMotion.doneStartAfter;

  Duration _summaryStart() => SpeakingMotion.doneStartAfter + _motion.stagger;

  Duration _wordStart(int index) =>
      SpeakingMotion.doneStartAfter +
      _motion.stagger * (2 + math.min(index, 4));

  Duration _backStart() {
    final lastRowStart = widget.said.isEmpty
        ? _summaryStart()
        : _wordStart(widget.said.length - 1);
    return lastRowStart + _motion.nextDelay;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    _total = _backStart() + _motion.move;
    if (_total <= Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.duration = _total;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(CallDoneSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_started) return;
    final motionChanged =
        widget.serviceReduceMotion != oldWidget.serviceReduceMotion;
    final saidChanged = widget.said.length != oldWidget.said.length;
    if (!motionChanged && !saidChanged) return;
    final prevElapsedUs = _controller.value * _total.inMicroseconds.toDouble();
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    final newTotal = _backStart() + _motion.move;
    _total = newTotal;
    final newTotalUs = newTotal.inMicroseconds.toDouble();
    if (newTotalUs <= 0 || prevElapsedUs >= newTotalUs) {
      _controller.value = 1.0;
    } else {
      _controller.duration = newTotal;
      _controller.forward(from: (prevElapsedUs / newTotalUs).clamp(0.0, 1.0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _progressFor(Duration start) {
    if (_controller.isCompleted) return 1.0;
    final elapsedUs = _controller.value * _total.inMicroseconds.toDouble();
    return SpeakingMotion.segmentProgressUs(
      elapsedUs: elapsedUs,
      start: start,
      duration: _motion.move,
      curve: _motion.enter,
    );
  }

  Widget _arrive({
    required Key motionKey,
    required Duration start,
    required Widget child,
  }) {
    final p = _progressFor(start);
    final dy = _motion.row * (1.0 - p);
    return Transform.translate(
      key: motionKey,
      offset: Offset(0, dy),
      child: Opacity(opacity: p, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final courseLocale = Locale(widget.lang.code);
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: CallMetrics.textMax),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            16,
            0,
            16,
            24 + widget.bottomSafe,
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsetsDirectional.only(
                        top: widget.topPadding,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _arrive(
                            motionKey: const ValueKey('call-done-title-motion'),
                            start: _titleStart(),
                            child: Text(
                              CallTexts.done,
                              textAlign: widget.summaryAlign,
                              textDirection: TextDirection.ltr,
                              style: CallText.doneTitle,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _arrive(
                            motionKey: const ValueKey(
                              'call-done-summary-motion',
                            ),
                            start: _summaryStart(),
                            child: NocheLtr(
                              child: Text(
                                widget.summaryLine,
                                textAlign: widget.summaryAlign,
                                textDirection: TextDirection.ltr,
                                style: CallText.summary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var i = 0; i < widget.said.length; i++)
                                _arrive(
                                  motionKey: ValueKey(
                                    'call-done-word-motion-$i',
                                  ),
                                  start: _wordStart(i),
                                  child: Container(
                                    key: ValueKey('call-done-word-$i'),
                                    height: 40,
                                    padding:
                                        const EdgeInsetsDirectional.symmetric(
                                          horizontal: 16,
                                        ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: NocheColors.lessonBorder,
                                        width: 1,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          CallTexts.chip(widget.said[i]),
                                          maxLines: 1,
                                          softWrap: false,
                                          locale: courseLocale,
                                          style: NocheType.forScript(
                                            NocheType.rowTitle.copyWith(
                                              fontWeight: FontWeight.w600,
                                              height: 1,
                                            ),
                                            widget.lang.script,
                                          ).copyWith(color: NocheColors.text),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _arrive(
                    motionKey: const ValueKey('call-done-back-motion'),
                    start: _backStart(),
                    child: NochePrimaryButton(
                      key: const Key('call-end-back'),
                      label: SpeakWording.backToSpeak(widget.speakTabName),
                      onPressed: widget.onBack,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Calm arrival for the plain error line after the live call fades out.
class CallErrorArrival extends StatefulWidget {
  const CallErrorArrival({
    super.key,
    required this.errorLine,
    required this.serviceReduceMotion,
    required this.onBack,
    this.backLabel,
  });

  final String errorLine;

  /// The calm back button's label, or null when the error has no button.
  final String? backLabel;
  final VoidCallback onBack;
  final bool serviceReduceMotion;

  @override
  State<CallErrorArrival> createState() => _CallErrorArrivalState();
}

class _CallErrorArrivalState extends State<CallErrorArrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  NocheMotionData _motion = NocheMotion.normal;
  bool _started = false;
  Duration _total = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    _total = SpeakingMotion.doneStartAfter + _motion.move;
    if (_total <= Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.duration = _total;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(
      widget.errorLine,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      style: CallText.error,
    );
    final backLabel = widget.backLabel;
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final elapsedUs =
                  _controller.value * _total.inMicroseconds.toDouble();
              final p = _controller.isCompleted
                  ? 1.0
                  : SpeakingMotion.segmentProgressUs(
                      elapsedUs: elapsedUs,
                      start: SpeakingMotion.doneStartAfter,
                      duration: _motion.move,
                      curve: _motion.enter,
                    );
              final dy = _motion.row * (1.0 - p);
              return Transform.translate(
                key: const ValueKey('call-error-motion'),
                offset: Offset(0, dy),
                child: Opacity(opacity: p, child: child),
              );
            },
            child: backLabel == null
                ? line
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      line,
                      const SizedBox(height: 16),
                      NochePrimaryButton(
                        key: const Key('call-error-back'),
                        label: backLabel,
                        onPressed: widget.onBack,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
