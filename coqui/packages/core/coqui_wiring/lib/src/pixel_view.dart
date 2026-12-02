/// `PixelView`: shows a pixel picture at a whole-number scale with no smoothing
/// (page 12, section 3; page 11-pixel-engine, decision 3).
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Scope allowing [PixelView] descendants to opt enclosing pressable targets
/// out of fractional press scaling so pixel art always keeps whole-number
/// device-pixel scaling.
class PressablePixelScope extends InheritedWidget {
  const PressablePixelScope({
    super.key,
    required this.owner,
    required this.onAttach,
    required this.onDetach,
    required this.parent,
    required super.child,
  });

  final Object owner;
  final VoidCallback onAttach;
  final VoidCallback onDetach;
  final PressablePixelScope? parent;

  void attach() {
    onAttach();
    parent?.attach();
  }

  void detach() {
    onDetach();
    parent?.detach();
  }

  static PressablePixelScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PressablePixelScope>();

  @override
  bool updateShouldNotify(PressablePixelScope oldWidget) => false;
}

/// Device pixels per picture pixel:
/// `max(1, floor(availableWidth * devicePixelRatio / width))`.
///
/// [availableWidth] is in logical pixels. A hair (1e-6) is added before the floor
/// so that a width that is exactly a whole multiple, such as 980 device pixels
/// for 196 picture pixels, is not lost to floating point noise (373.333... *
/// 2.625 is 979.99999...).
int pixelViewScale({
  required double availableWidth,
  required double devicePixelRatio,
  required int width,
}) {
  final s = (availableWidth * devicePixelRatio / width + 1e-6).floor();
  return s < 1 ? 1 : s;
}

/// Timing metrics for a single uploaded frame in [PixelView].
final class PixelFrameMetrics {
  const PixelFrameMetrics({
    required this.tickMs,
    required this.uploadMs,
    this.droppedFrames = 0,
  });

  /// Milliseconds elapsed between the previous upload trigger and this
  /// frame's upload trigger (`0.0` for the initial upload).
  final double tickMs;

  /// Milliseconds spent copying the RGBA buffer and decoding it via
  /// `ui.decodeImageFromPixels` until the decoded [ui.Image] arrived.
  final double uploadMs;

  /// Number of stale repaint/update triggers coalesced (dropped) while an
  /// earlier upload was still in flight before this frame began uploading.
  final int droppedFrames;

  @override
  bool operator ==(Object other) =>
      other is PixelFrameMetrics &&
      other.tickMs == tickMs &&
      other.uploadMs == uploadMs &&
      other.droppedFrames == droppedFrames;

  @override
  int get hashCode => Object.hash(tickMs, uploadMs, droppedFrames);

  @override
  String toString() =>
      'PixelFrameMetrics(tickMs: $tickMs, uploadMs: $uploadMs, droppedFrames: $droppedFrames)';
}

/// Callback invoked when a [PixelView] finishes uploading a decoded frame.
typedef PixelFrameMetricsCallback = void Function(PixelFrameMetrics metrics);

/// Shows a picture: [pixels] is `width * height` values, each `0xAABBGGRR` (the
/// engine's `rgb()`), so the bytes in memory are R, G, B, A.
///
/// The picture is drawn at a whole number of device pixels per picture pixel,
/// [pixelViewScale], from the width the parent allows (the available width; with
/// no limit, the picture's own width in logical pixels). It is not smoothed
/// (`FilterQuality.none`). It is laid out at that size divided by the device pixel
/// ratio, and drawn on whole device pixels (its position is snapped to the pixel
/// grid). If the parent forces a box smaller than scale 1 needs, the picture is
/// clipped to the box, not shrunk.
///
/// It repaints when [repaint] fires (the game ticks it) and not otherwise: the
/// pixels are read and uploaded at that moment, and when they arrive the new
/// picture is drawn. A still picture never repaints. A different [pixels] list (or
/// size) is a new picture and is uploaded at once. If new ticks arrive while an
/// upload is already in flight, they are coalesced so at most one decode runs at
/// a time and only the latest frame is uploaded next.
///
/// [onTapPixel] gets the picture pixel (x, y), counted from the top left, under a
/// tap.
class PixelView extends StatefulWidget {
  const PixelView({
    super.key,
    required this.pixels,
    required this.width,
    required this.height,
    this.repaint,
    this.onTapPixel,
    this.semanticLabel,
    this.onFrameMetrics,
    this.debugDecodeImage,
    this.debugNowMicros,
  }) : assert(width > 0 && height > 0);

  final Uint32List pixels;
  final int width;
  final int height;
  final Listenable? repaint;
  final void Function(int x, int y)? onTapPixel;

  /// What a screen reader says about the picture, if anything.
  final String? semanticLabel;

  /// Optional callback receiving timing metrics when a frame finishes uploading.
  final PixelFrameMetricsCallback? onFrameMetrics;

  @visibleForTesting
  final void Function(
    Uint8List pixels,
    int width,
    int height,
    ui.PixelFormat format,
    ui.ImageDecoderCallback callback,
  )?
  debugDecodeImage;

  @visibleForTesting
  final int Function()? debugNowMicros;

  @override
  State<PixelView> createState() => _PixelViewState();
}

class _PixelViewState extends State<PixelView> {
  ui.Image? _image;
  Uint8List? _uploadBuffer;
  bool _inFlight = false;
  bool _dirty = false;
  bool _draining = false;
  bool _inLifecycleBuild = false;
  int _pendingTriggers = 0;
  int _resetToken = 0;
  Stopwatch? _stopwatch;
  int? _lastTickStartUs;
  final _paintKey = GlobalKey();
  PressablePixelScope? _pixelScope;

  @override
  void initState() {
    super.initState();
    widget.repaint?.addListener(_scheduleUpload);
    _inLifecycleBuild = true;
    try {
      _scheduleUpload();
    } finally {
      _inLifecycleBuild = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PressablePixelScope.maybeOf(context);
    if (next?.owner != _pixelScope?.owner) {
      _pixelScope?.detach();
      _pixelScope = next;
      _pixelScope?.attach();
    }
  }

  @override
  void didUpdateWidget(PixelView old) {
    super.didUpdateWidget(old);
    if (old.repaint != widget.repaint) {
      old.repaint?.removeListener(_scheduleUpload);
      widget.repaint?.addListener(_scheduleUpload);
    }
    if ((old.onFrameMetrics == null) != (widget.onFrameMetrics == null)) {
      _lastTickStartUs = null;
    }
    final sizeChanged =
        old.width != widget.width || old.height != widget.height;
    final pixelsChanged = !identical(old.pixels, widget.pixels);
    if (sizeChanged || pixelsChanged) {
      _resetToken++;
      if (sizeChanged) {
        _image?.dispose();
        _image = null;
      }
      _inLifecycleBuild = true;
      try {
        _scheduleUpload();
      } finally {
        _inLifecycleBuild = false;
      }
    }
  }

  @override
  void dispose() {
    _pixelScope?.detach();
    _pixelScope = null;
    widget.repaint?.removeListener(_scheduleUpload);
    _resetToken++;
    _dirty = false;
    _pendingTriggers = 0;
    _image?.dispose();
    _image = null;
    _uploadBuffer = null;
    _stopwatch?.stop();
    _stopwatch = null;
    _lastTickStartUs = null;
    super.dispose();
  }

  int _nowMicros() {
    final override = widget.debugNowMicros;
    if (override != null) return override();
    return (_stopwatch ??= Stopwatch()..start()).elapsedMicroseconds;
  }

  void _scheduleUpload() {
    if (_inFlight || _draining) {
      _dirty = true;
      _pendingTriggers++;
      return;
    }
    _startUpload();
  }

  /// Copies the pixels into the reusable RGBA buffer and decodes them into a
  /// GPU image, coalescing any triggers that arrive while a decode is active.
  void _startUpload() {
    if (_draining) return;
    _draining = true;
    try {
      while (mounted && !_inFlight) {
        final w = widget.width;
        final h = widget.height;
        final src = widget.pixels;
        final byteLength = w * h * 4;
        final existing = _uploadBuffer;
        final buffer = (existing != null && existing.length == byteLength)
            ? existing
            : (_uploadBuffer = Uint8List(byteLength));
        buffer.setRange(
          0,
          byteLength,
          src.buffer.asUint8List(src.offsetInBytes, byteLength),
        );
        final dropped = _pendingTriggers > 1 ? _pendingTriggers - 1 : 0;
        _dirty = false;
        _pendingTriggers = 0;

        double tickMs = 0.0;
        int? uploadStartUs;
        if (widget.onFrameMetrics != null) {
          final nowUs = _nowMicros();
          uploadStartUs = nowUs;
          if (_lastTickStartUs != null) {
            final dt = nowUs - _lastTickStartUs!;
            tickMs = dt > 0 ? dt / 1000.0 : 0.0;
          }
          _lastTickStartUs = nowUs;
        }

        final token = _resetToken;
        final decode = widget.debugDecodeImage ?? ui.decodeImageFromPixels;
        var completedSync = false;
        _inFlight = true;
        try {
          decode(buffer, w, h, ui.PixelFormat.rgba8888, (image) {
            completedSync = true;
            _handleDecoded(
              image: image,
              token: token,
              uploadStartUs: uploadStartUs,
              tickMs: tickMs,
              droppedFrames: dropped,
              insideDrainLoop: _draining,
            );
          });
        } catch (_) {
          _inFlight = false;
          rethrow;
        }
        if (!completedSync || !_dirty) break;
      }
    } finally {
      _draining = false;
    }
  }

  void _handleDecoded({
    required ui.Image image,
    required int token,
    required int? uploadStartUs,
    required double tickMs,
    required int droppedFrames,
    required bool insideDrainLoop,
  }) {
    _inFlight = false;
    if (!mounted || token != _resetToken) {
      image.dispose();
      if (mounted && _dirty && !insideDrainLoop) {
        _startUpload();
      }
      return;
    }

    if (_inLifecycleBuild) {
      _image?.dispose();
      _image = image;
    } else {
      setState(() {
        _image?.dispose();
        _image = image;
      });
    }

    final onMetrics = widget.onFrameMetrics;
    if (onMetrics != null && uploadStartUs != null) {
      final elapsedUs = _nowMicros() - uploadStartUs;
      final uploadMs = elapsedUs > 0 ? elapsedUs / 1000.0 : 0.0;
      onMetrics(
        PixelFrameMetrics(
          tickMs: tickMs,
          uploadMs: uploadMs,
          droppedFrames: droppedFrames,
        ),
      );
    }

    if (mounted && _dirty && !_inFlight && !insideDrainLoop) {
      _startUpload();
    }
  }

  void _tap(TapUpDetails d) {
    final cb = widget.onTapPixel;
    if (cb == null) return;
    final box = _paintKey.currentContext?.findRenderObject();
    if (box is! RenderPixelView) return;
    final p = box.pixelAt(d.localPosition);
    if (p != null) cb(p.dx.toInt(), p.dy.toInt());
  }

  @override
  Widget build(BuildContext context) {
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.of(context).devicePixelRatio;
    Widget view = _PixelPaint(
      key: _paintKey,
      image: _image,
      width: widget.width,
      height: widget.height,
      devicePixelRatio: dpr,
    );
    if (widget.onTapPixel != null) {
      view = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _tap,
        child: view,
      );
    }
    return Semantics(
      image: true,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      child: view,
    );
  }
}

class _PixelPaint extends LeafRenderObjectWidget {
  const _PixelPaint({
    super.key,
    required this.image,
    required this.width,
    required this.height,
    required this.devicePixelRatio,
  });

  final ui.Image? image;
  final int width;
  final int height;
  final double devicePixelRatio;

  @override
  RenderPixelView createRenderObject(BuildContext context) => RenderPixelView(
    image: image,
    pictureWidth: width,
    pictureHeight: height,
    devicePixelRatio: devicePixelRatio,
  );

  @override
  void updateRenderObject(BuildContext context, RenderPixelView ro) {
    ro
      ..image = image
      ..pictureWidth = width
      ..pictureHeight = height
      ..devicePixelRatio = devicePixelRatio;
  }
}

/// The render object of [PixelView].
@visibleForTesting
class RenderPixelView extends RenderBox {
  RenderPixelView({
    this._image,
    required int pictureWidth,
    required int pictureHeight,
    required double devicePixelRatio,
  }) : _w = pictureWidth,
       _h = pictureHeight,
       _dpr = devicePixelRatio;

  ui.Image? _image;
  int _w;
  int _h;
  double _dpr;
  int _scale = 1;

  /// How many times [paint] ran (for tests: a picture that nothing asked to be
  /// redrawn is not redrawn).
  int paintCount = 0;

  /// Device pixels per picture pixel as laid out.
  int get scale => _scale;

  /// The picture's size in device pixels as laid out (the picture's size times
  /// [scale]); the box may be smaller if the parent forced it.
  Size get deviceSize =>
      Size((_w * _scale).toDouble(), (_h * _scale).toDouble());

  /// The picture being drawn: null until the first upload has arrived (for tests, which wait for it).
  ui.Image? get image => _image;

  set image(ui.Image? v) {
    if (identical(v, _image)) return;
    _image = v;
    markNeedsPaint();
  }

  set pictureWidth(int v) {
    if (v == _w) return;
    _w = v;
    markNeedsLayout();
  }

  set pictureHeight(int v) {
    if (v == _h) return;
    _h = v;
    markNeedsLayout();
  }

  set devicePixelRatio(double v) {
    if (v == _dpr) return;
    _dpr = v;
    markNeedsLayout();
  }

  Size _desired(BoxConstraints c) {
    final avail = c.maxWidth.isFinite ? c.maxWidth : _w.toDouble();
    final scale = pixelViewScale(
      availableWidth: avail,
      devicePixelRatio: _dpr,
      width: _w,
    );
    return Size(_w * scale / _dpr, _h * scale / _dpr);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_desired(constraints));

  @override
  void performLayout() {
    final avail = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _w.toDouble();
    _scale = pixelViewScale(
      availableWidth: avail,
      devicePixelRatio: _dpr,
      width: _w,
    );
    size = constraints.constrain(Size(_w * _scale / _dpr, _h * _scale / _dpr));
  }

  /// The picture pixel under [local] (a point in this box, logical pixels), or
  /// null outside the picture.
  Offset? pixelAt(Offset local) {
    final dx = (local.dx * _dpr / _scale).floor();
    final dy = (local.dy * _dpr / _scale).floor();
    if (dx < 0 || dy < 0 || dx >= _w || dy >= _h) return null;
    return Offset(dx.toDouble(), dy.toDouble());
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    paintCount++;
    final image = _image;
    if (image == null) return;
    final canvas = context.canvas;
    // Snap the origin to a whole device pixel: where the box lands on the screen
    // is rounded, so every picture pixel covers whole device pixels.
    var snapX = 0.0;
    var snapY = 0.0;
    try {
      final origin = localToGlobal(Offset.zero);
      snapX = ((origin.dx * _dpr).roundToDouble() - origin.dx * _dpr) / _dpr;
      snapY = ((origin.dy * _dpr).roundToDouble() - origin.dy * _dpr) / _dpr;
    } on Object {
      // Not attached to a render view (a bare test harness): no snapping.
    }
    canvas.save();
    final full = Size(_w * _scale / _dpr, _h * _scale / _dpr);
    if (size.width < full.width - 1e-9 || size.height < full.height - 1e-9) {
      canvas.clipRect(offset & size, doAntiAlias: false);
    }
    canvas.translate(offset.dx + snapX, offset.dy + snapY);
    canvas.scale(1 / _dpr);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, _w.toDouble(), _h.toDouble()),
      Rect.fromLTWH(0, 0, (_w * _scale).toDouble(), (_h * _scale).toDouble()),
      Paint()
        ..filterQuality = FilterQuality.none
        ..isAntiAlias = false,
    );
    canvas.restore();
  }
}
