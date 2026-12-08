/// The ring that shows at once where a Town room was touched.
library;

import 'dart:ui' show lerpDouble;

import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// One ring at [position], in the coordinates of the parent it fills. It starts
/// at mount and starts again when [tapId] or [position] changes. It takes no
/// touch and says nothing to a screen reader. With reduced motion it neither
/// grows nor fades: a steady ring for the same time.
class TownTouchRing extends StatefulWidget {
  const TownTouchRing({
    super.key,
    required this.position,
    this.tapId = 0,
    this.color = NocheColors.text,
    this.onDone,
  });

  /// How long the ring shows.
  static const Duration expand = NocheMotion.settle;

  static const double startRadius = 12, endRadius = 28, steadyRadius = 22;

  /// On the ring's [CustomPaint].
  static const ringKey = ValueKey('nocheTownTouchRing');

  final Offset position;

  /// Change it to play the ring again at the same [position].
  final int tapId;
  final Color color;

  /// Called once each time the ring has finished.
  final VoidCallback? onDone;

  @override
  State<TownTouchRing> createState() => _TownTouchRingState();
}

class _TownTouchRingState extends State<TownTouchRing>
    with SingleTickerProviderStateMixin {
  // preserve: a phone that asks for no animations still shows the steady ring
  // for the whole time.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TownTouchRing.expand,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
    _controller.forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onDone?.call();
  }

  @override
  void didUpdateWidget(TownTouchRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tapId != oldWidget.tapId ||
        widget.position != oldWidget.position) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = NocheMotion.of(context).reduced;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox.expand(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => CustomPaint(
              key: TownTouchRing.ringKey,
              painter: _painter(reduced),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  TownTouchRingPainter _painter(bool reduced) {
    final done = _controller.isCompleted;
    final t = NocheMotion.enter.transform(_controller.value);
    final double radius;
    final double stroke;
    final double alpha;
    if (reduced) {
      radius = TownTouchRing.steadyRadius;
      stroke = 2;
      alpha = done ? 0 : 0.6;
    } else {
      radius = lerpDouble(
        TownTouchRing.startRadius,
        TownTouchRing.endRadius,
        t,
      )!;
      stroke = lerpDouble(3, 1.5, t)!;
      alpha = done ? 0 : lerpDouble(0.9, 0, t)!;
    }
    return TownTouchRingPainter(
      center: widget.position,
      radius: radius,
      strokeWidth: stroke,
      color: widget.color.withValues(alpha: alpha),
    );
  }
}

/// Paints the ring of a [TownTouchRing]; nothing once [color] is clear.
class TownTouchRingPainter extends CustomPainter {
  const TownTouchRingPainter({
    required this.center,
    required this.radius,
    required this.strokeWidth,
    required this.color,
  });

  final Offset center;
  final double radius;
  final double strokeWidth;

  /// The ring's colour, its alpha included.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a <= 0) return;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(TownTouchRingPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.color != color;
}
