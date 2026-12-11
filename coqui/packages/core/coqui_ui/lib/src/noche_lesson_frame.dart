/// Noche lesson frame and its parts: the full-screen frame on
/// [NocheColors.lessonGround], the close and sound buttons, the small audio
/// level bars and Repaso's progress dashes.
///
/// Built solely on Noche tokens (`NocheColors`, `NocheType`, `NocheSize`,
/// `NocheIcon`, `NocheIcons`, `NocheMotion`) with directional layout APIs, no
/// red and no shake. The language of the caption comes in as the plain
/// `textDirection`, `script` and `locale` inputs.
library;

import 'dart:math' as math;

import 'package:coqui_ui/src/layout.dart';
import 'package:coqui_ui/src/lesson_frame.dart' show DashMark;
import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// 48x48 close button on the Noche lesson frame.
class NocheLessonCloseButton extends StatelessWidget {
  const NocheLessonCloseButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    rimRadius: BorderRadius.circular(NocheSize.touch / 2),
    onPressed: onPressed,
    semanticLabel: 'Close',
    builder: (context, pressed) => Container(
      width: NocheSize.touch,
      height: NocheSize.touch,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: pressed ? NocheColors.lessonPanel : null,
      ),
      child: const NocheIcon(
        NocheIcons.close,
        size: 24,
        color: NocheColors.text,
      ),
    ),
  );
}

class _MutedSlashPainter extends CustomPainter {
  const _MutedSlashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.save();
    canvas.scale(scale);
    canvas.drawLine(
      const Offset(4, 20),
      const Offset(20, 4),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MutedSlashPainter old) => old.color != color;
}

/// 48x48 sound toggle button on the Noche lesson frame.
class NocheLessonSoundButton extends StatelessWidget {
  const NocheLessonSoundButton({
    super.key,
    required this.onPressed,
    this.muted = false,
  });

  final VoidCallback? onPressed;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final iconColor = muted ? NocheColors.lessonLabel : NocheColors.text;
    return Pressable(
      rimRadius: BorderRadius.circular(NocheSize.touch / 2),
      onPressed: onPressed,
      semanticLabel: muted ? 'Sound off' : 'Sound on',
      builder: (context, pressed) => Container(
        width: NocheSize.touch,
        height: NocheSize.touch,
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pressed ? NocheColors.lessonPanel : null,
        ),
        child: Stack(
          alignment: AlignmentDirectional.center,
          children: [
            NocheIcon(NocheIcons.speaker, size: 24, color: iconColor),
            if (muted)
              SizedBox.square(
                dimension: 24,
                child: CustomPaint(painter: _MutedSlashPainter(iconColor)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen Noche lesson frame on [NocheColors.lessonGround].
class NocheLessonFrame extends StatelessWidget {
  const NocheLessonFrame({
    super.key,
    this.onClose,
    this.showClose = true,
    this.progress,
    this.onSound,
    this.muted = false,
    this.showSound = true,
    this.trailing,
    this.picture,
    this.caption,
    this.speaking = false,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.underPicture,
    this.bottom = const [],
    this.overlay,
    this.startState = false,
  });

  final VoidCallback? onClose;
  final bool showClose;
  final Widget? progress;
  final VoidCallback? onSound;
  final bool muted;
  final bool showSound;
  final Widget? trailing;
  final Widget? picture;
  final String? caption;
  final bool speaking;

  /// The caption's direction; `null` takes the one around it.
  final TextDirection? textDirection;

  /// The caption's script, an ISO 15924 code such as `Latn` or `Arab`, as
  /// [NocheType.forScript] takes it.
  final String script;

  /// The caption's locale.
  final Locale? locale;
  final Widget? underPicture;
  final List<Widget> bottom;
  final Widget? overlay;
  final bool startState;

  /// Height of the top bar.
  static const double topBar = 56.0;

  /// Widest the column of pieces under the picture grows.
  static const double columnMax = 480.0;

  /// Room kept at the foot for the bottom pieces.
  static const double footReserve = 112.0;

  /// The start disc's size.
  static const double startDisc = 72.0;

  /// Width of the hairline borders of the lesson pieces.
  static const double border = 1.5;

  /// The key of the close button.
  static const Key closeKey = Key('noche-lesson-close');

  TextStyle _captionStyle() => NocheType.forScript(
    NocheType.lessonPrompt,
    script,
  ).copyWith(color: NocheColors.text);

  Widget _captionText() => Text(
    caption ?? '',
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    textDirection: textDirection,
    locale: locale,
    style: _captionStyle(),
  );

  Widget _captionRow() {
    final hasCaption = caption != null && caption!.isNotEmpty;
    if (!hasCaption) return _captionText();
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(child: _captionText()),
        const SizedBox(width: 8),
        NocheSmallLevelBars(playing: speaking),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape = CoquiLayout.lessonLandscape(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: NocheColors.lessonGround,
      child: SafeArea(
        top: landscape,
        bottom: true,
        child: landscape ? _landscape(context) : _portrait(context, safeTop),
      ),
    );
  }

  Widget _topBar({required double safeTop, required double height}) => SizedBox(
    height: height + safeTop,
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(8, safeTop, 8, 0),
      child: Row(
        children: [
          Visibility(
            visible: showClose,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: NocheLessonCloseButton(
              key: NocheLessonFrame.closeKey,
              onPressed: onClose,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(child: progress ?? const SizedBox.shrink()),
          const SizedBox(width: 16),
          trailing ??
              Visibility(
                visible: showSound,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: NocheLessonSoundButton(onPressed: onSound, muted: muted),
              ),
        ],
      ),
    ),
  );

  Widget _stage(BuildContext context) {
    final motion = NocheMotion.of(context);
    final captionStyle = _captionStyle();
    final captionLineH =
        (captionStyle.fontSize ?? 18) * (captionStyle.height ?? 24 / 18);
    final captionMaxH = math.max(56.0, captionLineH * 2 + 8);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ?picture,
        SizedBox(
          height: 0,
          width: double.infinity,
          child: OverflowBox(
            alignment: AlignmentDirectional.topCenter,
            minHeight: 0,
            maxHeight: captionMaxH,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(top: 8),
              child: AnimatedOpacity(
                opacity: caption == null || caption!.isEmpty ? 0 : 1,
                duration: motion.quick,
                curve: motion.enter,
                child: _captionRow(),
              ),
            ),
          ),
        ),
        if (underPicture != null)
          SizedBox(
            height: 0,
            width: double.infinity,
            child: OverflowBox(
              alignment: AlignmentDirectional.topCenter,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(top: 16),
                child: Align(
                  alignment: AlignmentDirectional.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: NocheLessonFrame.columnMax,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: underPicture,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _foot({required EdgeInsetsGeometry padding}) => Padding(
    padding: padding,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < bottom.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NocheLessonFrame.columnMax,
            ),
            child: bottom[i],
          ),
        ],
      ],
    ),
  );

  Widget _portrait(BuildContext context, double safeTop) => Column(
    children: [
      _topBar(safeTop: safeTop, height: NocheLessonFrame.topBar),
      Expanded(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                bottom: NocheLessonFrame.footReserve,
              ),
              child: Center(child: _stage(context)),
            ),
            ?overlay,
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: _foot(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _landscape(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Row(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.5),
              child: picture ?? const SizedBox.shrink(),
            ),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              _topBar(safeTop: 0, height: NocheLessonFrame.topBar),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(child: _captionRow()),
                      ?overlay,
                      if (startState)
                        Center(
                          child: _foot(padding: EdgeInsetsDirectional.zero),
                        )
                      else
                        PositionedDirectional(
                          start: 0,
                          end: 0,
                          bottom: 0,
                          child: _foot(
                            padding: const EdgeInsetsDirectional.only(
                              bottom: 16,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Progress dashes for Repaso with per-item outcome marks (no red).
class NocheReviewDashes extends StatelessWidget {
  const NocheReviewDashes({
    super.key,
    required this.segments,
    this.done = 0,
    this.dense = false,
    this.marks,
    this.current,
  });

  final int segments;
  final int done;
  final bool dense;
  final List<DashMark>? marks;
  final int? current;

  /// The wait after a right answer before its dash fills.
  static final Duration fillDelay = NocheMotion.ms(300);

  /// The key of dash [i].
  static ValueKey<String> dashKey(int i) => ValueKey('noche_dash_$i');

  /// The key of the filling bar of dash [i] while it fills.
  static ValueKey<String> fillKey(int i) => ValueKey('noche_dash_fill_$i');

  DashMark _mark(int i) {
    final m = marks;
    if (m == null) return i < done ? DashMark.right : DashMark.none;
    return i < m.length ? m[i] : DashMark.none;
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (var i = 0; i < segments; i++) _mark(i)];
    final marked = all.where((m) => m != DashMark.none).length;
    final wrong = all.where((m) => m == DashMark.wrong).length;
    final gap = dense ? 1.0 : 4.0;
    final radius = dense ? 1.5 : 4.0;
    return Semantics(
      label: 'Progress',
      value: marks == null
          ? '$done of $segments'
          : wrong == 0
          ? '$marked of $segments'
          : '$marked of $segments, $wrong missed',
      excludeSemantics: true,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NocheLessonFrame.columnMax,
          ),
          child: Row(
            children: [
              for (var i = 0; i < segments; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(
                  child: _NocheReviewDash(
                    key: NocheReviewDashes.dashKey(i),
                    index: i,
                    mark: _mark(i),
                    isCurrent: current == i,
                    dense: dense,
                    radius: radius,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NocheReviewDash extends StatefulWidget {
  const _NocheReviewDash({
    super.key,
    required this.index,
    required this.mark,
    required this.isCurrent,
    required this.dense,
    required this.radius,
  });

  final int index;
  final DashMark mark;
  final bool isCurrent;
  final bool dense;
  final double radius;

  @override
  State<_NocheReviewDash> createState() => _NocheReviewDashState();
}

class _NocheReviewDashState extends State<_NocheReviewDash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_handleStatus);

  bool _animatingToRight = false;
  bool _reducedAtStart = false;
  Duration _fillDuration = NocheMotion.move;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _animatingToRight && mounted) {
      setState(() => _animatingToRight = false);
    }
  }

  @override
  void didUpdateWidget(_NocheReviewDash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mark == DashMark.none && widget.mark == DashMark.right) {
      final motion = NocheMotion.of(context);
      _animatingToRight = true;
      _reducedAtStart = motion.reduced;
      _fillDuration = motion.reduced ? motion.quick : motion.move;
      _controller.duration = NocheReviewDashes.fillDelay + _fillDuration;
      _controller.forward(from: 0.0);
    } else if (widget.mark != DashMark.right && _animatingToRight) {
      _animatingToRight = false;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final radius = BorderRadius.circular(widget.radius);
    Widget? overlay;
    if (_animatingToRight) {
      overlay = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final totalUs = (NocheReviewDashes.fillDelay + _fillDuration)
              .inMicroseconds
              .toDouble();
          final elapsedUs = _controller.value * totalUs;
          final delayUs = NocheReviewDashes.fillDelay.inMicroseconds.toDouble();
          final fillUs = _fillDuration.inMicroseconds.toDouble();
          final double raw;
          if (elapsedUs <= delayUs) {
            raw = 0.0;
          } else if (fillUs <= 0 || elapsedUs >= delayUs + fillUs) {
            raw = 1.0;
          } else {
            raw = ((elapsedUs - delayUs) / fillUs).clamp(0.0, 1.0);
          }
          final isReduced = _reducedAtStart || motion.reduced;
          final double fillWidth;
          final double fillOpacity;
          if (isReduced) {
            fillWidth = 1.0;
            fillOpacity = raw <= 0.0 ? 0.0 : motion.enter.transform(raw);
          } else {
            fillWidth = raw <= 0.0 ? 0.0 : motion.travel.transform(raw);
            fillOpacity = 1.0;
          }
          return ClipRRect(
            borderRadius: radius,
            child: ColoredBox(
              color: NocheColors.lessonLine,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  key: NocheReviewDashes.fillKey(widget.index),
                  widthFactor: fillWidth,
                  heightFactor: 1,
                  child: Opacity(
                    opacity: fillOpacity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: NocheColors.right,
                        borderRadius: radius,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    return AnimatedContainer(
      duration: motion.quick,
      curve: motion.enter,
      height: 8,
      decoration: BoxDecoration(
        color: switch (widget.mark) {
          DashMark.right => NocheColors.right,
          DashMark.wrong => NocheColors.lessonGround,
          DashMark.skipped => NocheColors.lessonBorder,
          DashMark.none => NocheColors.lessonLine,
        },
        border: widget.mark == DashMark.wrong
            ? Border.all(color: NocheColors.text, width: 1.5)
            : null,
        borderRadius: radius,
        boxShadow: widget.isCurrent
            ? [
                BoxShadow(
                  color: NocheColors.listening,
                  spreadRadius: widget.dense ? 1 : 1.5,
                ),
              ]
            : null,
      ),
      child: overlay,
    );
  }
}

/// Three small vertical audio level bars (`Noche-Motion-Cuento.dc.html` `.lvw`):
/// 4 px wide, 24 px max height, 2 px radius, 4 px gap, `NocheColors.other`.
/// Fades in/out over `quick` and loops bar heights on `NocheMotion.levelCycle`
/// (`0.15..1.0`); stands still at `0.6` under reduced motion or [still].
class NocheSmallLevelBars extends StatefulWidget {
  const NocheSmallLevelBars({
    super.key = defaultKey,
    required this.playing,
    this.still = false,
  });

  final bool playing;
  final bool still;

  static const double barWidth = 4;
  static const double maxHeight = 24;
  static const double gap = 4;
  static const double radius = 2;

  /// The key the bars have unless given another.
  static const Key defaultKey = ValueKey('noche_level_bars');

  /// The key of bar [i].
  static ValueKey<String> barKey(int i) => ValueKey('noche_level_bar_$i');

  @override
  State<NocheSmallLevelBars> createState() => _NocheSmallLevelBarsState();
}

class _NocheSmallLevelBarsState extends State<NocheSmallLevelBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: NocheMotion.levelCycle,
  );

  bool get _calm => widget.still || NocheMotion.of(context).reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NocheSmallLevelBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.playing && !_calm) {
      if (!_loop.isAnimating) _loop.repeat();
    } else {
      _loop.stop();
      _loop.value = 0;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  double _scaleFor(int i) {
    if (_calm) return 0.6;
    final phase = (_loop.value + i / 3.0) % 1.0;
    return 0.15 + 0.85 * (0.5 - 0.5 * math.cos(2 * math.pi * phase));
  }

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: widget.playing ? 1.0 : 0.0,
          duration: motion.quick,
          curve: motion.enter,
          child: SizedBox(
            height: NocheSmallLevelBars.maxHeight,
            child: AnimatedBuilder(
              animation: _loop,
              builder: (context, _) => Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: NocheSmallLevelBars.gap),
                    Transform.scale(
                      key: NocheSmallLevelBars.barKey(i),
                      scaleY: _scaleFor(i),
                      alignment: AlignmentDirectional.center,
                      child: Container(
                        width: NocheSmallLevelBars.barWidth,
                        height: NocheSmallLevelBars.maxHeight,
                        decoration: BoxDecoration(
                          color: NocheColors.other,
                          borderRadius: BorderRadius.circular(
                            NocheSmallLevelBars.radius,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
