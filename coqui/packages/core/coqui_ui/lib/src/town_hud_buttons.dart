/// The round corner buttons of the minimal Town room HUD, and the measures the
/// whole HUD shares.
library;

import 'dart:math' as math;

import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:material_ui/material_ui.dart';

/// Measures and fills shared by the Town room HUD pieces.
abstract final class TownHud {
  /// The drawn diameter of a round corner button.
  static const double disc = 44;

  /// The least height (and width) a tappable caption word takes.
  static const double captionWordHeight = 44;

  /// The side of a surface tray tile.
  static const double trayTile = 56;

  /// The least space between a HUD popover and the edge of its area.
  static const double margin = 12;

  /// The fill of a round corner button: the panel at 92%.
  static final Color discFill = NocheColors.panel.withValues(alpha: 0.92);

  /// The fill of the surface tray: the panel at 95%.
  static final Color trayFill = NocheColors.panel.withValues(alpha: 0.95);
}

/// The 44 px disc in its 48 px box.
Widget _hudDisc({required Widget child, Color border = NocheColors.line}) =>
    SizedBox.square(
      dimension: NocheSize.touch,
      child: Center(
        child: Container(
          width: TownHud.disc,
          height: TownHud.disc,
          alignment: AlignmentDirectional.center,
          decoration: BoxDecoration(
            color: TownHud.discFill,
            shape: BoxShape.circle,
            border: Border.all(color: border),
          ),
          child: child,
        ),
      ),
    );

/// A round Town HUD button, such as Map or Replay: a 44 px disc inside a
/// 48 px touch target. With a null [onPressed] it is a picture with a label.
class TownRoomRoundButton extends StatelessWidget {
  const TownRoomRoundButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.onPressed,
  });

  final NocheIconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final disc = _hudDisc(
      child: NocheIcon(icon, size: 24, color: NocheColors.text),
    );
    if (onPressed != null) {
      return Pressable(
        onPressed: onPressed,
        disc: true,
        rimInset: 2,
        semanticLabel: semanticLabel,
        builder: (context, _) => disc,
      );
    }
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: disc),
    );
  }
}

/// The goal button: [child] inside a ring of [totalSteps] segments, of which
/// the first [completedSteps] are lit. When [completed] turns true a green halo
/// plays once (never with reduced motion).
class TownGoalRingButton extends StatefulWidget {
  const TownGoalRingButton({
    super.key,
    required this.child,
    required this.completedSteps,
    required this.totalSteps,
    required this.semanticLabel,
    this.completed = false,
    this.onPressed,
  }) : assert(totalSteps >= 1),
       assert(completedSteps >= 0 && completedSteps <= totalSteps);

  /// How long the completion halo plays.
  static const Duration flash = NocheMotion.settle;

  /// On the halo's [CustomPaint], which is there only while it plays.
  static const haloKey = ValueKey('nocheTownGoalHalo');

  /// The picture drawn inside the ring, in a 28 x 28 box.
  final Widget child;
  final int completedSteps;
  final int totalSteps;
  final String semanticLabel;
  final bool completed;
  final VoidCallback? onPressed;

  /// The colour of each segment, clockwise from 12 o'clock.
  @visibleForTesting
  static List<Color> segmentColors({
    required bool completed,
    required int completedSteps,
    required int totalSteps,
  }) {
    final total = math.max(1, totalSteps);
    final done = completedSteps.clamp(0, total);
    return [
      for (var i = 0; i < total; i++)
        completed
            ? NocheColors.right
            : i < done
            ? NocheColors.next
            : NocheColors.line,
    ];
  }

  @override
  State<TownGoalRingButton> createState() => _TownGoalRingButtonState();
}

class _TownGoalRingButtonState extends State<TownGoalRingButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: TownGoalRingButton.flash,
  );

  @override
  void didUpdateWidget(TownGoalRingButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.completed) {
      _flash.reset();
    } else if (!oldWidget.completed && !NocheMotion.of(context).reduced) {
      _flash.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = NocheMotion.of(context).reduced;
    final disc = _hudDisc(
      border: widget.completed ? NocheColors.right : NocheColors.line,
      child: CustomPaint(
        painter: _GoalRingPainter(
          TownGoalRingButton.segmentColors(
            completed: widget.completed,
            completedSteps: widget.completedSteps,
            totalSteps: widget.totalSteps,
          ),
        ),
        child: SizedBox.square(
          dimension: TownHud.disc - 2,
          child: Center(
            child: SizedBox.square(
              dimension: 28,
              child: Center(child: widget.child),
            ),
          ),
        ),
      ),
    );
    final face = Stack(
      clipBehavior: Clip.none,
      children: [
        disc,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (context, _) => _flash.isAnimating && !reduced
                  ? CustomPaint(
                      key: TownGoalRingButton.haloKey,
                      foregroundPainter: _GoalHaloPainter(
                        NocheMotion.enter.transform(_flash.value),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
    final value = '${widget.completedSteps}/${widget.totalSteps}';
    if (widget.onPressed != null) {
      return Semantics(
        container: true,
        value: value,
        child: Pressable(
          onPressed: widget.onPressed,
          disc: true,
          rimInset: 2,
          semanticLabel: widget.semanticLabel,
          builder: (context, _) => face,
        ),
      );
    }
    return Semantics(
      container: true,
      label: widget.semanticLabel,
      value: value,
      child: ExcludeSemantics(child: face),
    );
  }
}

/// Equal arcs clockwise from 12 o'clock, 6 degrees apart.
class _GoalRingPainter extends CustomPainter {
  const _GoalRingPainter(this.colors);

  static const double _radius = 18.5;
  static const double _stroke = 3;
  static const double _gap = 6 * math.pi / 180;

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: _radius,
    );
    final step = 2 * math.pi / colors.length;
    final gap = colors.length == 1 ? 0.0 : _gap;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < colors.length; i++) {
      paint.color = colors[i];
      canvas.drawArc(rect, -math.pi / 2 + i * step, step - gap, false, paint);
    }
  }

  @override
  bool shouldRepaint(_GoalRingPainter oldDelegate) =>
      !listEquals(oldDelegate.colors, colors);
}

/// One green circle that grows and fades; it draws past its box on purpose.
class _GoalHaloPainter extends CustomPainter {
  const _GoalHaloPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      size.center(Offset.zero),
      22 + 8 * t,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = NocheColors.right.withValues(alpha: 0.8 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_GoalHaloPainter oldDelegate) => oldDelegate.t != t;
}
