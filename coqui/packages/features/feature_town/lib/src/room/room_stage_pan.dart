import 'package:material_ui/material_ui.dart';

/// Places the stage in the screen and takes the drags that slide it.
class RoomStagePan extends StatelessWidget {
  const RoomStagePan({
    super.key,
    required this.availW,
    required this.availH,
    required this.displayW,
    required this.displayH,
    required this.repaint,
    required this.panX,
    required this.onDragSideways,
    required this.onPan3d,
    required this.stage,
  });

  final double availW;
  final double availH;
  final double displayW;
  final double displayH;
  final Listenable repaint;

  /// Read again on every repaint.
  final double Function() panX;

  /// Null where a sideways drag does nothing.
  final ValueChanged<double>? onDragSideways;

  /// Null where the camera cannot be dragged.
  final ValueChanged<Offset>? onPan3d;
  final Widget stage;

  @override
  Widget build(BuildContext context) {
    final onDragSideways = this.onDragSideways;
    final onPan3d = this.onPan3d;
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: onDragSideways != null
            ? (details) => onDragSideways(details.delta.dx)
            : null,
        onPanUpdate: onPan3d != null
            ? (details) => onPan3d(details.delta)
            : null,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AnimatedBuilder(
            animation: repaint,
            child: stage,
            builder: (context, child) {
              final x = panX();
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  PositionedDirectional(
                    start: (availW - displayW) * 0.5 + x,
                    top: (availH - displayH) * 0.5,
                    width: displayW,
                    height: displayH,
                    child: child!,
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
