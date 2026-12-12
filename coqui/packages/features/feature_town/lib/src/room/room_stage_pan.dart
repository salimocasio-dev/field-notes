import 'package:material_ui/material_ui.dart';

/// Places the stage in the screen and takes the drags that slide it.
class RoomStagePan extends StatefulWidget {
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
    this.onTurn3d,
    this.onStageDown,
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

  /// Null where 2-finger corner turning is unavailable.
  final ValueChanged<int>? onTurn3d;
  final Widget stage;
  final VoidCallback? onStageDown;

  @override
  State<RoomStagePan> createState() => _RoomStagePanState();
}

class _RoomStagePanState extends State<RoomStagePan> {
  bool _turnTriggered = false;
  double _twoFingerAccumDx = 0.0;

  void _onScaleStart(ScaleStartDetails details) {
    _turnTriggered = false;
    _twoFingerAccumDx = 0.0;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount == 1) {
      widget.onPan3d?.call(details.focalPointDelta);
      return;
    }
    final onTurn3d = widget.onTurn3d;
    if (details.pointerCount >= 2 && onTurn3d != null && !_turnTriggered) {
      _twoFingerAccumDx += details.focalPointDelta.dx;
      if (details.rotation.abs() >= 0.45) {
        _turnTriggered = true;
        onTurn3d(details.rotation > 0 ? 1 : -1);
      } else if (_twoFingerAccumDx.abs() >= 56.0) {
        _turnTriggered = true;
        onTurn3d(_twoFingerAccumDx < 0 ? 1 : -1);
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    _turnTriggered = false;
    _twoFingerAccumDx = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final onDragSideways = widget.onDragSideways;
    final useScale = widget.onPan3d != null || widget.onTurn3d != null;
    return Positioned.fill(
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.onStageDown?.call(),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onHorizontalDragUpdate: !useScale && onDragSideways != null
              ? (details) => onDragSideways(details.delta.dx)
              : null,
          onScaleStart: useScale ? _onScaleStart : null,
          onScaleUpdate: useScale ? _onScaleUpdate : null,
          onScaleEnd: useScale ? _onScaleEnd : null,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: AnimatedBuilder(
              animation: widget.repaint,
              child: widget.stage,
              builder: (context, child) {
                final x = widget.panX();
                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    PositionedDirectional(
                      start: (widget.availW - widget.displayW) * 0.5 + x,
                      top: (widget.availH - widget.displayH) * 0.5,
                      width: widget.displayW,
                      height: widget.displayH,
                      child: child!,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
