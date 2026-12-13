import 'dart:ui' as ui;

import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:material_ui/material_ui.dart';

/// Direct GPU Flutter [Canvas] stage view for a 3D Town room.
///
/// Owns a bounded LRU [Town3dGpuImageCache] for actor/prop sprites and custom
/// UV textures, repainting smoothly on [repaint] notifications without widget
/// rebuilds.
class Town3dRoomCanvasView extends StatefulWidget {
  const Town3dRoomCanvasView({
    super.key,
    required this.frame3d,
    required this.width,
    required this.height,
    required this.repaint,
    required this.semanticLabel,
  });

  final Town3dFrameState? Function() frame3d;
  final double width;
  final double height;
  final Listenable repaint;
  final String semanticLabel;

  @override
  State<Town3dRoomCanvasView> createState() => _Town3dRoomCanvasViewState();
}

class _Town3dRoomCanvasViewState extends State<Town3dRoomCanvasView> {
  final Town3dGpuImageCache _imageCache = Town3dGpuImageCache();
  late Listenable _mergedRepaint = Listenable.merge([
    widget.repaint,
    _imageCache,
  ]);

  @override
  void didUpdateWidget(covariant Town3dRoomCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repaint, widget.repaint)) {
      _mergedRepaint = Listenable.merge([widget.repaint, _imageCache]);
    }
  }

  @override
  void dispose() {
    _imageCache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      image: true,
      label: widget.semanticLabel,
      hitTestBehavior: ui.SemanticsHitTestBehavior.transparent,
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: CustomPaint(
            isComplex: true,
            willChange: true,
            painter: Town3dRoomCanvasPainter(
              frame3d: widget.frame3d,
              imageCache: _imageCache,
              repaint: _mergedRepaint,
            ),
          ),
        ),
      ),
    );
  }
}
