import 'dart:math' as math;

/// Display picture dimensions.
const int displayW = 196, displayH = 216;

/// Default scene picture dimensions.
const int pictureW = 240, pictureH = 216;

/// Minimum safe viewport box in logical picture pixels.
const int safeW = 180, safeH = 288;

/// Maximum viewport frame dimensions in logical picture pixels.
const int frameMaxW = 216, frameMaxH = 384;

const int _bandH = 96;
const int _headerPt = 64;
const int _lineStripPt = 64;

/// Supported whole-number view zoom multipliers.
const List<int> viewZooms = [1, 2, 3];

int _round(num v) => (v + 0.5).floor();

int _centred(num c, int size, int pic) {
  final at = _round(c - size / 2);
  return math.max(0, math.min(at, pic - size));
}

bool _zoomFits(int zoom, int frameW, int frameH) =>
    viewZooms.contains(zoom) && frameW % zoom == 0 && frameH % zoom == 0;

void _checkZoom(int zoom, int frameW, int frameH) {
  if (!_zoomFits(zoom, frameW, frameH)) {
    throw ArgumentError.value(
      zoom,
      'zoom',
      frameW == displayW && frameH == displayH
          ? 'a view has zoom 1 or 2'
          : 'a view of a $frameW x $frameH frame has zoom 1, 2 or 3, '
                'one that divides the frame into whole pixels',
    );
  }
}

/// Fitted viewport dimensions ([w] × [h]) and integer [scale] factor.
class StoryFrame {
  const StoryFrame(this.w, this.h, this.scale);

  /// Computes a frame fitting inside device pixels `w` × `h` with sides
  /// rounded down to multiples of 6.
  factory StoryFrame.fit(num w, num h) {
    final k = math.max(1, math.min((w / safeW).floor(), (h / safeH).floor()));
    int side(num px, int most, int least) {
      final n = math.min(most, (px / k).floor());
      return math.max(least, n - n % 6);
    }

    return StoryFrame(side(w, frameMaxW, safeW), side(h, frameMaxH, safeH), k);
  }

  /// Fits a frame for a portrait phone screen.
  factory StoryFrame.portrait({
    required num width,
    required num height,
    required num ratio,
    num top = 0,
    num bottom = 0,
  }) => StoryFrame.fit(
    width * ratio,
    (height - top - bottom - _headerPt - _lineStripPt) * ratio,
  );

  /// Fits a frame for a landscape phone screen.
  factory StoryFrame.landscape({
    required num width,
    required num height,
    required num ratio,
    num top = 0,
    num bottom = 0,
    num left = 0,
    num right = 0,
  }) => StoryFrame.fit(
    (width - left - right) / 2 * ratio,
    (height - top - bottom - _headerPt) * ratio,
  );

  static const StoryFrame old = StoryFrame(displayW, displayH, 1);

  final int w;
  final int h;
  final int scale;

  int get stageH => h - _bandH;

  List<int> get zooms => [
    for (final z in viewZooms)
      if (_zoomFits(z, w, h)) z,
  ];

  @override
  bool operator ==(Object other) =>
      other is StoryFrame &&
      other.w == w &&
      other.h == h &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(w, h, scale);

  @override
  String toString() => 'StoryFrame($w x $h at $scale)';
}

/// Returns a clamped camera rectangle `[x, y, w, h]` centered on `([cx], [cy])`.
List<int> viewAt(
  num cx,
  num cy,
  int zoom, {
  int picW = pictureW,
  int picH = pictureH,
  int frameW = displayW,
  int frameH = displayH,
}) {
  _checkZoom(zoom, frameW, frameH);
  final w = frameW ~/ zoom;
  final h = frameH ~/ zoom;
  return [_centred(cx, w, picW), _centred(cy, h, picH), w, h];
}

/// Returns the integer zoom of camera rectangle [cam] for [frameW] × [frameH].
int zoomOf(List<num> cam, {int frameW = displayW, int frameH = displayH}) {
  final w = cam[2];
  final h = cam[3];
  for (final z in viewZooms) {
    if (_zoomFits(z, frameW, frameH) && w == frameW ~/ z && h == frameH ~/ z) {
      return z;
    }
  }
  if (frameW == displayW && frameH == displayH) {
    throw ArgumentError('a view is 196 x 216 or 98 x 108, not $w x $h');
  }
  throw ArgumentError(
    'a view of a $frameW x $frameH frame is that frame divided by 1, 2 or 3, '
    'not $w x $h',
  );
}

/// Converts picture coordinates `([x], [y])` to display coordinates under [cam].
({double x, double y}) pictureToDisplay(
  List<num> cam,
  num x,
  num y, {
  int frameW = displayW,
  int frameH = displayH,
}) {
  final z = zoomOf(cam, frameW: frameW, frameH: frameH);
  return (x: ((x - cam[0]) * z).toDouble(), y: ((y - cam[1]) * z).toDouble());
}

/// Converts display coordinates `([x], [y])` to picture coordinates under [cam].
({double x, double y}) displayToPicture(
  List<num> cam,
  num x,
  num y, {
  int frameW = displayW,
  int frameH = displayH,
}) {
  final z = zoomOf(cam, frameW: frameW, frameH: frameH);
  return (x: cam[0] + x / z, y: cam[1] + y / z);
}

/// Whether [cam] matches [target] within half a pixel on all 4 components.
bool atView(List<num> cam, List<num> target) {
  for (var i = 0; i < 4; i++) {
    if (!((target[i] - cam[i]).abs() < 0.5)) return false;
  }
  return true;
}
