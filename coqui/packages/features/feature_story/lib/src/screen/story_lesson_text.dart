/// Lesson text, speaking turn transition, and arrival widgets for
/// [StoryScreen].
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_story/src/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Three small `other`-coloured level bars beside a touch-turn line while the
/// line replays (`Noche-Motion-Tocar.dc.html`: 4 × 24, radius 2, gap 4).
/// Loops only while [playing] and `motion.loops`; stands still at middle height
/// under reduced motion.
class StorySmallLevelBars extends StatefulWidget {
  const StorySmallLevelBars({
    super.key,
    required this.playing,
    this.reduceMotion = false,
  });

  final bool playing;
  final bool reduceMotion;

  static const double barWidth = 4;
  static const double barHeight = 24;
  static const double barRadius = 2;
  static const double barGap = 4;

  @override
  State<StorySmallLevelBars> createState() => _StorySmallLevelBarsState();
}

class _StorySmallLevelBarsState extends State<StorySmallLevelBars>
    with TickerProviderStateMixin {
  late final AnimationController _barA = AnimationController(
    vsync: this,
    duration: StoryMotion.smallBarCycleA,
  );
  late final AnimationController _barB = AnimationController(
    vsync: this,
    duration: StoryMotion.smallBarCycleB,
  );
  late final AnimationController _barC = AnimationController(
    vsync: this,
    duration: StoryMotion.smallBarCycleC,
  );

  void _sync() {
    if (!mounted) return;
    final motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: widget.reduceMotion,
    );
    final loop = widget.playing && motion.loops;
    for (final c in [_barA, _barB, _barC]) {
      if (loop) {
        if (!c.isAnimating) c.repeat(reverse: true);
      } else if (c.isAnimating) {
        c.stop();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(StorySmallLevelBars old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _barA.dispose();
    _barB.dispose();
    _barC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: widget.reduceMotion,
    );
    return ExcludeSemantics(
      child: AnimatedOpacity(
        key: const ValueKey('story_touch_level_bars'),
        opacity: widget.playing ? 1.0 : 0.0,
        duration: motion.quick,
        curve: motion.enter,
        child: SizedBox(
          height: StorySmallLevelBars.barHeight,
          child: AnimatedBuilder(
            animation: Listenable.merge([_barA, _barB, _barC]),
            builder: (context, _) {
              final scales = motion.loops
                  ? [
                      0.15 + 0.85 * _barA.value,
                      0.15 + 0.85 * _barB.value,
                      0.15 + 0.85 * _barC.value,
                    ]
                  : const [0.6, 0.6, 0.6];
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0)
                      const SizedBox(width: StorySmallLevelBars.barGap),
                    Container(
                      key: ValueKey('story_touch_level_bar_$i'),
                      width: StorySmallLevelBars.barWidth,
                      height: StorySmallLevelBars.barHeight * scales[i],
                      decoration: BoxDecoration(
                        color: NocheColors.other,
                        borderRadius: BorderRadius.circular(
                          StorySmallLevelBars.barRadius,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Fades the TXT-controlled lines (`line` and `prompt`) over `quick` when
/// [visible] toggles, omitting them from the tree once fully faded out.
class _QuickTxtFade extends StatefulWidget {
  const _QuickTxtFade({
    required this.visible,
    required this.reduceMotion,
    required this.child,
  });

  final bool visible;
  final bool reduceMotion;
  final Widget child;

  @override
  State<_QuickTxtFade> createState() => _QuickTxtFadeState();
}

class _QuickTxtFadeState extends State<_QuickTxtFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.visible ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(_QuickTxtFade old) {
    super.didUpdateWidget(old);
    if (widget.visible != old.visible) {
      final motion = StoryMotion.resolve(
        context,
        serviceReduceMotion: widget.reduceMotion,
      );
      _controller.animateTo(
        widget.visible ? 1.0 : 0.0,
        duration: motion.quick,
        curve: motion.enter,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (!widget.visible && _controller.value <= 0.0) {
          return const SizedBox.shrink();
        }
        return Opacity(
          key: const ValueKey('story_txt_lines_opacity'),
          opacity: _controller.value.clamp(0.0, 1.0),
          child: IgnorePointer(
            ignoring: !widget.visible,
            child: ExcludeSemantics(excluding: !widget.visible, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// The text section under the 400-high scene (`Noche-Cuento.dc.html`,
/// `Noche-Cuento-AR.dc.html`, `Noche-Motion-Cuento.dc.html`,
/// `Noche-Motion-Tocar.dc.html`): speaker (`labelStrong`, `label` colour),
/// line (`lessonLine`, `text` colour, with optional small level bars during
/// touch-turn replay), and speaking prompt (`lessonPrompt` in `label` colour
/// with bold `text` for the words to say). Rows rise by `row`, `stagger` apart;
/// toggling TXT fades the lines in `quick` while keeping the speaker visible.
class StoryLessonText extends StatelessWidget {
  const StoryLessonText({
    super.key,
    required this.language,
    required this.txtOn,
    this.speaker = '',
    this.line = '',
    this.promptPrefix = '',
    this.promptWords = '',
    this.showReplayBars = false,
    this.arriveDelay = Duration.zero,
    this.reduceMotion = false,
  });

  final Language language;
  final bool txtOn;
  final String speaker;
  final String line;
  final String promptPrefix;
  final String promptWords;
  final bool showReplayBars;
  final Duration arriveDelay;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final isArab = language.script == 'Arab';
    final topPad = isArab ? 16.0 : 24.0;
    final itemGap = isArab ? 0.0 : 8.0;

    final hasSpeaker = speaker.isNotEmpty;
    final hasLine = line.isNotEmpty;
    final hasPrompt = promptWords.isNotEmpty;
    if (!hasSpeaker && !hasLine && !hasPrompt) {
      return const SizedBox.shrink();
    }

    final speakerStyle = NocheType.forScript(
      NocheType.labelStrong,
      language.script,
    ).copyWith(color: NocheColors.label);
    final lineStyle = NocheType.forScript(
      NocheType.lessonLine,
      language.script,
    ).copyWith(color: NocheColors.text);
    final promptLabelStyle = NocheType.forScript(
      NocheType.lessonPrompt,
      language.script,
    ).copyWith(color: NocheColors.label);
    final promptBoldStyle = NocheType.forScript(
      NocheType.lessonPrompt.copyWith(fontWeight: FontWeight.w700),
      language.script,
    ).copyWith(color: NocheColors.text);

    final motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: reduceMotion,
    );
    final effectiveDelay = motion.reduced ? Duration.zero : arriveDelay;

    final lineWidget = hasLine
        ? Padding(
            padding: EdgeInsetsDirectional.only(
              top: hasSpeaker && itemGap > 0 ? itemGap : 0,
            ),
            child: _QuickTxtFade(
              visible: txtOn,
              reduceMotion: reduceMotion,
              child: showReplayBars
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            line,
                            textAlign: TextAlign.start,
                            textDirection: language.uiTextDirection,
                            locale: language.uiLocale,
                            style: lineStyle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        StorySmallLevelBars(
                          playing: showReplayBars,
                          reduceMotion: reduceMotion,
                        ),
                      ],
                    )
                  : Text(
                      line,
                      textAlign: TextAlign.start,
                      textDirection: language.uiTextDirection,
                      locale: language.uiLocale,
                      style: lineStyle,
                    ),
            ),
          )
        : null;

    final promptWidget = hasPrompt
        ? Padding(
            padding: EdgeInsetsDirectional.only(
              top: (hasSpeaker || hasLine) && itemGap > 0 ? itemGap : 0,
            ),
            child: _QuickTxtFade(
              visible: txtOn,
              reduceMotion: reduceMotion,
              child: Text.rich(
                TextSpan(
                  children: [
                    if (promptPrefix.isNotEmpty)
                      TextSpan(text: promptPrefix, style: promptLabelStyle),
                    TextSpan(text: promptWords, style: promptBoldStyle),
                  ],
                ),
                textAlign: TextAlign.start,
                textDirection: language.uiTextDirection,
                locale: language.uiLocale,
              ),
            ),
          )
        : null;

    final rows = <Widget>[
      if (hasSpeaker)
        Text(
          language.script == 'Latn' ? speaker.toUpperCase() : speaker,
          textAlign: TextAlign.start,
          textDirection: language.uiTextDirection,
          locale: language.uiLocale,
          style: speakerStyle,
        ),
      ?lineWidget,
      ?promptWidget,
    ];

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(24, topPad, 24, 0),
      child: SizedBox(
        width: double.infinity,
        child: NocheArrive(
          delay: effectiveDelay,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      ),
    );
  }
}

/// Cross-transitions between turns: the outgoing turn fades out in `quick` on
/// `exit` while the incoming turn's rows rise via [NocheArrive] (`row`,
/// `stagger` apart).
class StoryTurnTransition extends StatefulWidget {
  const StoryTurnTransition({
    super.key,
    required this.turnKey,
    required this.reduceMotion,
    required this.child,
  });

  final String turnKey;
  final bool reduceMotion;
  final Widget child;

  @override
  State<StoryTurnTransition> createState() => _StoryTurnTransitionState();
}

class _StoryTurnTransitionState extends State<StoryTurnTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _out = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_onOutStatus);

  Widget? _outgoing;
  GlobalKey? _outgoingKey;
  GlobalKey _currentKey = GlobalKey();

  void _onOutStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoing != null && mounted) {
      setState(() {
        _outgoing = null;
        _outgoingKey = null;
      });
    }
  }

  @override
  void didUpdateWidget(StoryTurnTransition old) {
    super.didUpdateWidget(old);
    if (widget.turnKey != old.turnKey) {
      final motion = StoryMotion.resolve(
        context,
        serviceReduceMotion: widget.reduceMotion,
      );
      if (old.turnKey.isNotEmpty) {
        _outgoing = old.child;
        _outgoingKey = _currentKey;
        _out.duration = motion.quick;
        _out.forward(from: 0.0);
      }
      _currentKey = GlobalKey();
    }
  }

  @override
  void dispose() {
    _out
      ..removeStatusListener(_onOutStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: widget.reduceMotion,
    );
    return Stack(
      alignment: AlignmentDirectional.topStart,
      children: [
        if (_outgoing != null)
          AnimatedBuilder(
            animation: _out,
            builder: (context, child) {
              final opacity = (1.0 - motion.exit.transform(_out.value)).clamp(
                0.0,
                1.0,
              );
              return IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    key: const ValueKey('story_turn_outgoing'),
                    opacity: opacity,
                    child: child,
                  ),
                ),
              );
            },
            child: KeyedSubtree(key: _outgoingKey, child: _outgoing!),
          ),
        KeyedSubtree(key: _currentKey, child: widget.child),
      ],
    );
  }
}

/// Single-child arrival wrapper matching `NocheArrive` (`row` rise + fade in
/// `move` on `enter` after [delay]; `quick` fade in place under reduced motion)
/// while keeping `alwaysIncludeSemantics: true` so controls remain discoverable
/// to accessibility from frame 0.
class StoryArriveSlot extends StatefulWidget {
  const StoryArriveSlot({
    super.key,
    required this.delay,
    required this.reduceMotion,
    required this.child,
  });

  final Duration delay;
  final bool reduceMotion;
  final Widget child;

  @override
  State<StoryArriveSlot> createState() => _StoryArriveSlotState();
}

class _StoryArriveSlotState extends State<StoryArriveSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late NocheMotionData _motion;
  bool _started = false;
  double _totalUs = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = StoryMotion.resolve(
      context,
      serviceReduceMotion: widget.reduceMotion,
    );
    final effectiveDelay = _motion.reduced ? Duration.zero : widget.delay;
    final total = effectiveDelay + _motion.move;
    _totalUs = total.inMicroseconds.toDouble();
    if (_totalUs <= 0) {
      _controller.value = 1.0;
    } else {
      _controller.duration = total;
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
    final effectiveDelay = _motion.reduced ? Duration.zero : widget.delay;
    final delayUs = effectiveDelay.inMicroseconds.toDouble();
    final moveUs = _motion.move.inMicroseconds.toDouble();

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double p;
        if (_controller.isCompleted || _totalUs <= 0) {
          p = 1.0;
        } else {
          final elapsedUs = _controller.value * _totalUs;
          if (elapsedUs <= delayUs) {
            p = 0.0;
          } else if (moveUs <= 0 || elapsedUs >= delayUs + moveUs) {
            p = 1.0;
          } else {
            final raw = ((elapsedUs - delayUs) / moveUs).clamp(0.0, 1.0);
            p = _motion.enter.transform(raw);
          }
        }
        final dy = _motion.row * (1.0 - p);
        return Transform.translate(
          key: const ValueKey('story_arrive_controls'),
          offset: Offset(0, dy),
          child: Opacity(
            opacity: p.clamp(0.0, 1.0),
            alwaysIncludeSemantics: true,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
