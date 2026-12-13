import 'package:coqui_wiring/coqui_wiring.dart' show PictureRef, PictureSource;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// A saved picture for a ref, or null to show the grey box. Order 06's frames from `coqui/ref/` plug in here.
/// [width] and [height] are what `PictureSource.of` was asked for, in picture pixels.
typedef FakeFrame = Widget? Function(
  PictureRef ref, {
  required int width,
  required int height,
});

/// Pictures of scenes, for tests and dev entries, without any scene.
///
/// [of] shows a grey box sized from `width` x `height` picture pixels (196 x 104 by default). It uses the
/// largest whole number of device pixels per picture pixel that fits the available width, with a minimum of
/// one. With unbounded width, it uses the picture's width in logical pixels to calculate the scale. The box
/// fills tight constraints. It shows the scene and camera with the ref's name above them when present.
/// When [frames] supplies a saved frame, [of] shows it in place of the grey box. It records every ref shown
/// and warmed.
///
/// What it does not do: no drawing of a scene, no state (`set`) shown, no animation.
class FakePictureSource implements PictureSource {
  FakePictureSource({this.frames});

  /// Saved frames, when there are any.
  final FakeFrame? frames;

  /// Every ref [of] was asked for, in order.
  final List<PictureRef> shown = [];

  /// Every ref [warm] was given, in order.
  final List<PictureRef> warmed = [];

  @override
  Widget of(
    PictureRef ref, {
    int width = 196,
    int height = 104,
    bool animated = false,
  }) {
    shown.add(ref);
    final saved = frames?.call(ref, width: width, height: height);
    if (saved != null) return saved;
    return _PictureBox(
      pictureWidth: width,
      pictureHeight: height,
      child: ColoredBox(
        color: const Color(0xFF9E9E9E),
        child: Center(
          // scaled down, never wrapped or overflowing, whatever the box
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ref.name != null) _label(ref.name!),
                _label('${ref.scene} ${ref.cam.join(',')}'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Future<void> warm(Iterable<PictureRef> refs) async => warmed.addAll(refs);
}

Widget _label(String text) => Text(
  text,
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
  style: const TextStyle(color: Color(0xFF212121), fontSize: 10),
);

/// Lays out a [pictureWidth] x [pictureHeight] picture at a whole-number device pixel scale. It converts
/// the scaled size to logical pixels and applies the parent's constraints.
class _PictureBox extends SingleChildRenderObjectWidget {
  const _PictureBox({
    required this.pictureWidth,
    required this.pictureHeight,
    required super.child,
  });

  final int pictureWidth;
  final int pictureHeight;

  static double _ratio(BuildContext context) =>
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.of(context).devicePixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPictureBox(
    pictureWidth: pictureWidth,
    pictureHeight: pictureHeight,
    devicePixelRatio: _ratio(context),
  );

  @override
  void updateRenderObject(BuildContext context, _RenderPictureBox ro) {
    ro
      ..pictureWidth = pictureWidth
      ..pictureHeight = pictureHeight
      ..devicePixelRatio = _ratio(context);
  }
}

class _RenderPictureBox extends RenderProxyBox {
  _RenderPictureBox({
    required int pictureWidth,
    required int pictureHeight,
    required double devicePixelRatio,
  }) : _w = pictureWidth,
       _h = pictureHeight,
       _dpr = devicePixelRatio;

  int _w;
  int _h;
  double _dpr;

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
    // The epsilon keeps exact multiples from rounding down at fractional DPRs.
    final wholePixels = (avail * _dpr / _w + 1e-6).floor();
    final scale = wholePixels < 1 ? 1 : wholePixels;
    return c.constrain(Size(_w * scale / _dpr, _h * scale / _dpr));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _desired(constraints);

  @override
  void performLayout() {
    size = _desired(constraints);
    child?.layout(BoxConstraints.tight(size));
  }
}
