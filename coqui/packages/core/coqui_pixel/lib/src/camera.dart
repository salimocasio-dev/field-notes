import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/src/sprite.dart';

/// The camera of page 12, section 5, as the orchestrator corrected it on Nov 19.
///
/// The old game drew a 240 × 216 picture and stretched a view rectangle of it to 196 × 216, by amounts that were not
/// whole numbers; page 11-pixel-engine, decision 3, forbids that. The old views were the 196 × 216 window (1×) or a
/// 98 × 108 rectangle (exactly 2×); the one fractional view (1.085×) is 1× now. So:
///
/// - A view is a centre (a screen point on the picture) and a `zoom` of 1 or 2. No other zoom exists: a fractional
///   scale is never drawn, not even for one frame.
/// - Zoom 1: the 196 × 216 window centred on the point, kept inside the picture. Zoom 2: a 98 × 108 region centred on
///   it, kept inside the picture, each picture pixel drawn as a 2 × 2 block: 196 × 216 again.
/// - The camera value the game keeps is the old `cam`, `[x, y, w, h]`: the top-left of the region of the picture the
///   view shows (whole pixels) and its size, 196 × 216 or 98 × 108. So `zoom = 196 / cam[2]`, as in juego.js.
///
/// Every function here takes plain values (a screen point, a size, a list of pixels), not a sheet.
///
/// Page 26 (approved Nov 29 2026) makes the frame bigger and lets a scene hold several drawn spaces. The functions above
/// keep their old values when called as before (a 196 × 216 frame, a 240 × 216 picture, zoom 1 or 2), so an old scene
/// plays exactly as today. Given a frame size (`frameW`, `frameH`: a [StoryFrame]) and a space size (`picW`, `picH`),
/// they take zoom 1, 2 or 3, whichever divides the frame into whole pixels:
///
/// - [StoryFrame.fit] is page 26's frame rule: the scale and the frame size for a screen.
/// - [viewAt], [zoomOf], [pictureToDisplay], [displayToPicture] take the frame size; [viewAt] the space size too.
/// - [CamSlide.inFrame] is a `cam` step between views of a frame-2 scene: a cut on a change of space or zoom, a pan in
///   whole pixels inside one space, and page 26 section 3's default length ([CamSlide.panFrames]).

/// The size of the display picture (juego.js: `DW`, `DH`).
const int displayW = 196, displayH = 216;

/// The size of a scene's picture (kit.js: `SW`, `SH`).
const int pictureW = 240, pictureH = 216;

/// The size of a review or level-check picture: 196 wide, 104 high.
const int reviewW = 196, reviewH = 104;

// JavaScript: Math.round
int _round(num v) => (v + 0.5).floor();

/// A [size]-wide piece of a [pic]-wide line, centred on [c], in whole pixels, kept inside the line. A piece wider than
/// the line starts at 0.
int _centred(num c, int size, int pic) {
  final at = _round(c - size / 2);
  return math.max(0, math.min(at, pic - size));
}

/// The zooms a view may have (page 26, section 3): 1, 2 and 3. A frame takes the ones that divide it into whole
/// pixels; today's 196 × 216 frame takes 1 and 2 only.
const List<int> viewZooms = [1, 2, 3];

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

/// The safe box of page 26, section 1: every phone shows at least this much of the picture, and everything a story
/// needs the learner to see goes in it.
const int safeW = 180, safeH = 288;

/// The largest frame of page 26, section 1: no phone shows more, and every drawn space is at least this big.
const int frameMaxW = 216, frameMaxH = 384;

/// The band (page 26, section 1): the last 96 rows of a frame, where the answer cards and the mic sit.
const int bandH = 96;

/// The story screen's header and the line strip under the frame, in points (page 26, section 1).
const int headerPt = 64, lineStripPt = 64;

/// The frame of the story screen (page 26, section 1): how many picture pixels it shows ([w] × [h]) and the whole
/// number of device pixels each picture pixel takes ([scale]). [w] and [h] are multiples of 6, so 2× and 3× views are
/// whole pixels.
class StoryFrame {
  const StoryFrame(this.w, this.h, this.scale);

  /// The frame rule. [w] is the screen's width in device pixels, [h] the device pixels left after the safe area, the
  /// header and the line strip. The scale is `k = min(floor(w / 180), floor(h / 288))`; the frame is
  /// `min(216, floor(w / k))` wide and `min(384, floor(h / k))` high, each rounded down to a multiple of 6.
  ///
  /// A screen smaller than the safe box (no phone the app supports) gets the safe box at scale 1, so a frame is never
  /// smaller than 180 × 288.
  factory StoryFrame.fit(num w, num h) {
    final k = math.max(1, math.min((w / safeW).floor(), (h / safeH).floor()));
    int side(num px, int most, int least) {
      final n = math.min(most, (px / k).floor());
      return math.max(least, n - n % 6);
    }

    return StoryFrame(side(w, frameMaxW, safeW), side(h, frameMaxH, safeH), k);
  }

  /// [StoryFrame.fit] for a phone held upright: [width] × [height] points at [ratio] device pixels a point, with the
  /// safe area's [top] and [bottom] insets in points. `w` is the whole width; `h` is what is left after the insets, the
  /// 64-point header and the 64-point line strip.
  factory StoryFrame.portrait({
    required num width,
    required num height,
    required num ratio,
    num top = 0,
    num bottom = 0,
  }) => StoryFrame.fit(
    width * ratio,
    (height - top - bottom - headerPt - lineStripPt) * ratio,
  );

  /// [StoryFrame.fit] for a phone on its side: the four insets taken off first, then `w` is the start half of what is
  /// left and `h` the height under the header. There is no line strip under the frame.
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
    (height - top - bottom - headerPt) * ratio,
  );

  /// Today's frame: 196 × 216, the frame of every scene that has not moved over (page 26, section 4).
  static const StoryFrame old = StoryFrame(displayW, displayH, 1);

  final int w, h;

  /// Device pixels a picture pixel.
  final int scale;

  /// The rows of the stage, where the story happens: rows 0 to `h - 97`.
  int get stageH => h - bandH;

  /// The zooms this frame takes: those of 1, 2 and 3 that divide it into whole pixels.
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

/// The view centred on the screen point ([cx], [cy]) at [zoom], kept inside the picture: the camera value
/// `[x, y, w, h]`, all whole numbers. With today's frame (the default): zoom 1 is 196 × 216, zoom 2 98 × 108. With a
/// frame of [frameW] × [frameH] and a space of [picW] × [picH] (page 26): `frameW / zoom` × `frameH / zoom`, zoom 1, 2
/// or 3, whichever divides the frame.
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
  final w = frameW ~/ zoom, h = frameH ~/ zoom;
  return [_centred(cx, w, picW), _centred(cy, h, picH), w, h];
}

/// The zoom of a camera value. With today's frame (the default): 1 for a 196-wide view, 2 for a 98-wide one. With a
/// frame of [frameW] × [frameH]: 1, 2 or 3, for a view exactly the frame divided by it. Throws for any other: a
/// fractional scale is never drawn.
int zoomOf(List<num> cam, {int frameW = displayW, int frameH = displayH}) {
  final w = cam[2], h = cam[3];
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

/// Picture point to display point: where the view shows the picture's point ([x], [y]) on the display picture, 196 ×
/// 216 or the frame's [frameW] × [frameH] (juego.js: `(p[0] - cam[0]) * z`, with `z = DW / cam[2]`; the hand sign and
/// what the old code places through the view). A whole picture pixel gives the top-left display pixel of its block.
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

/// Display point to picture point: what a tap on the display picture at ([x], [y]) touches in the picture (the inverse
/// of [pictureToDisplay]). A display pixel gives the picture pixel its block belongs to once its coordinates are cut
/// to whole numbers (`floor`).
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

// juego.js: at
/// Whether the view is at [target] (juego.js: `at(k)`, every number within a half).
bool atView(List<num> cam, List<num> target) {
  for (var i = 0; i < 4; i++) {
    if (!((target[i] - cam[i]).abs() < .5)) return false;
  }
  return true;
}

// juego.js: camGo, and its step in draw
/// A move of the view from one place to another (juego.js: `camGo(k, n)` makes `camA = {a, b, f0, n}`; `draw` moves the
/// view by it). It takes the old number of frames: [n] from frame [f0] (9 when null or 0), done when `t = (F - f0) / n`
/// reaches 1, so a story's timing and its recorded run do not change.
///
/// - Between two views of the same zoom it is a slide, in whole picture pixels: the old ease `t * t * (3 - 2 * t)`, x
///   and y rounded, and at the end exactly [to].
/// - Between views of different zoom it is a cut: the camera is at [to] from the first step. It still lasts the same
///   [n] frames.
///
/// [CamSlide.inFrame] is the same move for a frame-2 scene (page 26, section 3): views of a [StoryFrame] at zoom 1, 2
/// or 3, a cut on a change of space too, and a pan's own default length.
class CamSlide {
  CamSlide({
    required List<num> from,
    required List<num> to,
    required int f0,
    int? n,
    int frameW = displayW,
    int frameH = displayH,
    String? fromSpace,
    String? toSpace,
  }) : this._(
         _cam(from),
         _cam(to),
         f0,
         (n == null || n == 0) ? 9 : n,
         frameW,
         frameH,
         fromSpace,
         toSpace,
       );

  /// A `cam` step of a frame-2 scene (page 26, section 3): from the view [from] of space [fromSpace] to the view [to]
  /// of space [toSpace], both views of [frame]. A change of space or of zoom is a cut; the step still waits [n] frames,
  /// 9 when null or 0. Inside one space at one zoom it is a pan in whole pixels, [n] frames, or with none
  /// [panFrames] of the two views.
  factory CamSlide.inFrame({
    required List<num> from,
    required List<num> to,
    required int f0,
    required StoryFrame frame,
    required String fromSpace,
    required String toSpace,
    int? n,
  }) {
    final a = _cam(from), b = _cam(to);
    final pan = fromSpace == toSpace && a[2] == b[2] && a[3] == b[3];
    return CamSlide._(
      a,
      b,
      f0,
      (n == null || n == 0) ? (pan ? panFrames(a, b) : 9) : n,
      frame.w,
      frame.h,
      fromSpace,
      toSpace,
    );
  }

  CamSlide._(
    this.from,
    this.to,
    this.f0,
    this.n,
    this.frameW,
    this.frameH,
    this.fromSpace,
    this.toSpace,
  ) {
    zoomOf(from, frameW: frameW, frameH: frameH);
    zoomOf(to, frameW: frameW, frameH: frameH);
  }

  static List<int> _cam(List<num> v) =>
      List<int>.of([for (final x in v) _round(x)]);

  /// The default length of a pan (page 26, section 3): 9 frames, or 1 frame for every 12 picture pixels the view
  /// moves when it moves more than 108 (the straight distance between the two views' corners, in the space's pixels),
  /// at most 24 frames (1.7 s).
  static int panFrames(List<num> from, List<num> to) {
    final dx = to[0] - from[0], dy = to[1] - from[1];
    final d = math.sqrt(dx * dx + dy * dy);
    if (d <= 108) return 9;
    return math.min(24, (d / 12).ceil());
  }

  /// The view it starts from and the one it ends on, `[x, y, w, h]`.
  final List<int> from, to;

  /// The frame it began on and how many frames it takes.
  final int f0, n;

  /// The frame the views are of: 196 × 216 for an old scene.
  final int frameW, frameH;

  /// The spaces of the two views (null for an old scene, which has one picture).
  final String? fromSpace, toSpace;

  /// A cut: the two views are not of the same zoom, or not of the same space.
  bool get cut => from[2] != to[2] || from[3] != to[3] || fromSpace != toSpace;

  /// The camera at frame [F], `[x, y, w, h]`, and `done` when the move is over, so the camera is exactly [to] and
  /// whoever waits for it goes on (juego.js: `if(t>=1){cam=camA.b.slice();...res();}`).
  ({List<int> cam, bool done}) at(int F) {
    final t = math.min(1.0, (F - f0) / n), e = t * t * (3 - 2 * t);
    if (t >= 1 || cut) return (cam: List<int>.of(to), done: t >= 1);
    return (
      cam: [
        _round(from[0] + (to[0] - from[0]) * e),
        _round(from[1] + (to[1] - from[1]) * e),
        from[2],
        from[3],
      ],
      done: false,
    );
  }

  /// The cameras of frames `f0 + 1` to `f0 + n`: the ones the move goes through, the last one exactly [to].
  List<List<int>> steps() => [for (var k = 1; k <= n; k++) at(f0 + k).cam];
}

/// Where a review or level-check picture looks (decided Nov 19: a whole-number crop, `zoom` 1 or 2): the region of the
/// picture to copy, `x`, `y`, `w`, `h`. Zoom 1: the 196 × 104 window centred on ([cx], [cy]). Zoom 2: a 98 × 52 region
/// centred on it. Either way kept inside the picture, in whole pixels. It is the rule of [viewAt] with a display 104
/// high.
({int x, int y, int w, int h}) reviewRegion(
  num cx,
  num cy,
  int zoom, {
  int picW = pictureW,
  int picH = pictureH,
}) {
  if (zoom != 1 && zoom != 2) {
    throw ArgumentError.value(zoom, 'zoom', 'a review picture has zoom 1 or 2');
  }
  final w = reviewW ~/ zoom, h = reviewH ~/ zoom;
  return (x: _centred(cx, w, picW), y: _centred(cy, h, picH), w: w, h: h);
}

/// A review or level-check picture: 196 × 104, the region [reviewRegion] names copied out of [picture]
/// (`picW` × `picH`), each pixel drawn 1 × 1 at zoom 1 and 2 × 2 at zoom 2. No stretch.
Sprite reviewCrop(
  Uint32List picture,
  int picW,
  int picH,
  num cx,
  num cy,
  int zoom,
) {
  final r = reviewRegion(cx, cy, zoom, picW: picW, picH: picH);
  final out = Uint32List(reviewW * reviewH);
  for (var j = 0; j < reviewH; j++) {
    final sy = r.y + j ~/ zoom;
    for (var i = 0; i < reviewW; i++) {
      final sx = r.x + i ~/ zoom;
      out[j * reviewW + i] = (sx < picW && sy < picH)
          ? picture[sy * picW + sx]
          : 0;
    }
  }
  return Sprite(reviewW, reviewH, out);
}
