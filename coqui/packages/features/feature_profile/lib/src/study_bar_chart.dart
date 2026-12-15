/// Study minutes bar chart for the Noche Me screen (`YoScreen._StatsCard`).
///
/// Renders columns with a positive minimum height and top-only rounded corners
/// so short durations (e.g. 12 min against a 120-min goal) sit cleanly on the
/// baseline instead of clipping into a thin bottom-rounded cap.
library;

import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Column bar chart for daily study minutes on the Me screen.
class MeStudyBarChart extends StatefulWidget {
  const MeStudyBarChart({
    super.key,
    required this.items,
    this.goal,
    this.barAreaHeight = 64.0,
    this.minBarHeight = defaultMinBarHeight,
    this.barTopRadius = defaultBarTopRadius,
    this.delay = Duration.zero,
    this.semanticLabel,
  });

  /// Minimum rendered height for any positive study duration so short bars
  /// (e.g. 12 min against a 120-min goal) render cleanly with rounded top
  /// corners instead of a squished 5 px cap.
  static const double defaultMinBarHeight = 12.0;

  /// Top corner radius for study bars (bottom sits flat on the baseline).
  static const double defaultBarTopRadius = 8.0;

  final List<NocheBarItem> items;
  final num? goal;
  final double barAreaHeight;
  final double minBarHeight;
  final double barTopRadius;
  final Duration delay;
  final String? semanticLabel;

  @override
  State<MeStudyBarChart> createState() => _MeStudyBarChartState();
}

class _MeStudyBarChartState extends State<MeStudyBarChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late NocheMotionData _motion;
  late Duration _barDuration;
  bool _started = false;
  double _totalUs = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = NocheMotion.of(context);
    _barDuration = _motion.reduced ? _motion.quick : _motion.settle;
    final n = widget.items.length;
    if (n == 0) {
      _totalUs = 0;
      _controller.value = 1.0;
      return;
    }
    final maxStaggerIdx = math.min(n - 1, 4);
    final total = widget.delay + _motion.stagger * maxStaggerIdx + _barDuration;
    _totalUs = total.inMicroseconds.toDouble();
    if (_totalUs <= 0) {
      _controller.value = 1.0;
    } else {
      _controller.duration = total;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(MeStudyBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_started || !_controller.isAnimating) return;
    if (widget.items.length != oldWidget.items.length ||
        widget.delay != oldWidget.delay) {
      final prevElapsedUs = _controller.value * _totalUs;
      final n = widget.items.length;
      if (n == 0) {
        _totalUs = 0;
        _controller.value = 1.0;
        return;
      }
      final maxStaggerIdx = math.min(n - 1, 4);
      final newTotal =
          widget.delay + _motion.stagger * maxStaggerIdx + _barDuration;
      _totalUs = newTotal.inMicroseconds.toDouble();
      if (_totalUs <= 0 || prevElapsedUs >= _totalUs) {
        _controller.value = 1.0;
      } else {
        _controller.duration = newTotal;
        _controller.forward(from: (prevElapsedUs / _totalUs).clamp(0.0, 1.0));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _progressForBar(int index) {
    if (_controller.isCompleted || (!_controller.isAnimating && _started)) {
      return 1.0;
    }
    if (_totalUs <= 0) return 1.0;
    final elapsedUs = _controller.value * _totalUs;
    final startUs = (widget.delay + _motion.stagger * math.min(index, 4))
        .inMicroseconds
        .toDouble();
    final durUs = _barDuration.inMicroseconds.toDouble();
    if (elapsedUs <= startUs) return 0.0;
    if (durUs <= 0 || elapsedUs >= startUs + durUs) return 1.0;
    final raw = ((elapsedUs - startUs) / durUs).clamp(0.0, 1.0);
    return _motion.enter.transform(raw);
  }

  @override
  Widget build(BuildContext context) {
    final maxBarH = widget.barAreaHeight;
    const labelLineH = 16.0;
    const gap = NocheSize.grid;
    final textScaler = MediaQuery.textScalerOf(context);
    final baseFontSize = NocheType.label.fontSize ?? 12.0;
    final scaledLabelLineH = math.max(
      labelLineH,
      (textScaler.scale(baseFontSize) * (labelLineH / baseFontSize))
          .ceilToDouble(),
    );

    num scaleMax = 0;
    for (final item in widget.items) {
      if (item.value.isFinite && item.value > scaleMax) {
        scaleMax = item.value;
      }
    }
    final goal = widget.goal;
    if (goal != null && goal.isFinite && goal > 0) {
      scaleMax = math.max(scaleMax, goal);
    }

    final floor = math.min(widget.minBarHeight, maxBarH);
    double heightForValue(num v) {
      if (maxBarH <= 0 || scaleMax <= 0 || !v.isFinite || v <= 0) return 0.0;
      final ratio = (v / scaleMax).clamp(0.0, 1.0);
      return floor + ratio * (maxBarH - floor);
    }

    final totalHeight = maxBarH + gap + scaledLabelLineH;
    final goalBottom =
        goal != null &&
            goal.isFinite &&
            goal > 0 &&
            scaleMax > 0 &&
            goal <= scaleMax
        ? scaledLabelLineH + gap + heightForValue(goal)
        : null;

    final chart = SizedBox(
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (goalBottom != null)
            PositionedDirectional(
              key: const Key('me_study_goal_line'),
              start: 0,
              end: 0,
              bottom: goalBottom,
              height: 1,
              child: const CustomPaint(
                painter: _StudyGoalDashPainter(color: NocheColors.label),
              ),
            ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < widget.items.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: maxBarH,
                            child: Align(
                              alignment: AlignmentDirectional.bottomCenter,
                              child: Builder(
                                builder: (context) {
                                  final item = widget.items[i];
                                  final targetHeight = heightForValue(
                                    item.value,
                                  );
                                  if (targetHeight <= 0) {
                                    return const SizedBox.shrink();
                                  }
                                  final p = _progressForBar(i);
                                  final animatedHeight = _motion.reduced
                                      ? targetHeight
                                      : targetHeight * p;
                                  if (animatedHeight <= 0) {
                                    return const SizedBox.shrink();
                                  }
                                  final bar = Container(
                                    key: ValueKey<String>('me_study_bar_$i'),
                                    width: double.infinity,
                                    height: animatedHeight,
                                    decoration: BoxDecoration(
                                      color: item.highlighted
                                          ? NocheColors.next
                                          : NocheColors.bar,
                                      borderRadius: BorderRadius.vertical(
                                        top: Radius.circular(
                                          widget.barTopRadius,
                                        ),
                                      ),
                                    ),
                                  );
                                  if (_motion.reduced) {
                                    return Opacity(opacity: p, child: bar);
                                  }
                                  return bar;
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: gap),
                          SizedBox(
                            height: scaledLabelLineH,
                            child: Align(
                              alignment: AlignmentDirectional.center,
                              child: Text(
                                widget.items[i].label,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NocheType.label.copyWith(
                                  letterSpacing: 0,
                                  fontWeight: widget.items[i].highlighted
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  height: labelLineH / baseFontSize,
                                  color: widget.items[i].highlighted
                                      ? NocheColors.next
                                      : NocheColors.label,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (widget.semanticLabel == null) return chart;
    return Semantics(
      label: widget.semanticLabel,
      readOnly: true,
      child: ExcludeSemantics(child: chart),
    );
  }
}

class _StudyGoalDashPainter extends CustomPainter {
  const _StudyGoalDashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    const dash = 4.0;
    const gap = 4.0;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      final end = (x + dash).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_StudyGoalDashPainter old) => old.color != color;
}
