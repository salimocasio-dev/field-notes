import 'dart:async' show unawaited;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart'
    show Town3dRoomScene, TownRoomCorner;
import 'package:material_ui/material_ui.dart';

/// Callback returning GPU prewarm entries for a newly entered room frame.
typedef Town3dPrewarmCollector =
    Iterable<
      ({String key, int width, int height, Uint32List pixels, String? slotKey})
    >
    Function(Town3dFrameState frame);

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
    this.prewarmEntries,
  });

  final Town3dFrameState? Function() frame3d;
  final double width;
  final double height;
  final Listenable repaint;
  final String semanticLabel;
  final Town3dPrewarmCollector? prewarmEntries;

  @override
  State<Town3dRoomCanvasView> createState() => _Town3dRoomCanvasViewState();
}

class _Town3dRoomCanvasViewState extends State<Town3dRoomCanvasView> {
  final Town3dGpuImageCache _imageCache = Town3dGpuImageCache();
  Town3dRoomScene? _prewarmedScene;
  TownRoomCorner? _prewarmedCorner;
  late Listenable _mergedRepaint = Listenable.merge([
    widget.repaint,
    _imageCache,
  ]);

  @override
  void initState() {
    super.initState();
    widget.repaint.addListener(_maybePrewarm);
    _maybePrewarm();
  }

  @override
  void didUpdateWidget(covariant Town3dRoomCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repaint, widget.repaint)) {
      oldWidget.repaint.removeListener(_maybePrewarm);
      widget.repaint.addListener(_maybePrewarm);
      _mergedRepaint = Listenable.merge([widget.repaint, _imageCache]);
    }
    _maybePrewarm();
  }

  void _maybePrewarm() {
    final frame = widget.frame3d();
    if (frame == null) return;
    if (identical(_prewarmedScene, frame.scene3d) &&
        _prewarmedCorner == frame.bake.corner) {
      return;
    }
    _prewarmedScene = frame.scene3d;
    _prewarmedCorner = frame.bake.corner;
    final entries =
        widget.prewarmEntries?.call(frame) ?? frame.requiredGpuImageEntries;
    unawaited(_imageCache.prewarmSlots(entries));
  }

  @override
  void dispose() {
    widget.repaint.removeListener(_maybePrewarm);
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
