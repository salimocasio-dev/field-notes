/// Where the speech bubble stands over the picture: juego.js's `placeBub`, as a function of numbers.
///
/// The old page measured the bubble's element and the canvas's size and set the bubble's left, top and class. Here the
/// screen measures and calls [placeBubble], and the runner calls it too for `habCubre` (does the turn's bubble cover a
/// person?). Every number is in the stage's own pixels: the picture as it is shown, the top left being its corner.
library;

import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart' show displayH, displayW;

/// Where the bubble's tail comes from.
enum BubbleSideMode {
  /// Above the point it speaks from, tail down (`#bub.on`).
  above,

  /// To the right of the frog, tail to the left (`#bub.der`).
  right,

  /// To the left of the frog, tail to the right (`#bub.izq`).
  left,
}

/// The place [placeBubble] found.
class BubblePlacement {
  const BubblePlacement({
    required this.left,
    required this.top,
    required this.mode,
    this.maxWidth,
    this.tail,
  });

  /// juego.js `bubEl.style.left` and `.top`: the anchor the bubble's transform is taken from (`translate(-50%, -100%)`
  /// for [BubbleSideMode.above], `translate(0, -50%)` for right, `translate(-100%, -50%)` for left).
  final double left, top;
  final BubbleSideMode mode;

  /// `bubEl.style.maxWidth` (px), when the bubble sits beside the frog; null: the css's 72%.
  final double? maxWidth;

  /// `--tx`: where the tail is along an above bubble, px from its left edge.
  final double? tail;
}

// JavaScript: Math.round
double _round(num v) => (v + 0.5).floorToDouble();

/// The mic button, in the stage's pixels, for a turn's bubble that sits above it (`BUBQ === "mic"`).
class MicAnchor {
  const MicAnchor({
    required this.cx,
    required this.top,
    required this.viewLeft,
    required this.viewRight,
  });

  /// The button's middle x and its top.
  final double cx, top;

  /// The window's left and right edges.
  final double viewLeft, viewRight;
}

// the lowest anchor of a bubble that stands above its point: its tail ends 1 under the anchor, so at the band's top, in
// whole pixels
double _aboveBand(double top, double? bandTop) =>
    bandTop == null ? top : math.min(top, (bandTop - 1).floorToDouble());

/// juego.js: `placeBub` for a bubble that points at the mic button. Null: there is no button to sit above. With
/// [bandTop] (a frame-2 scene, in the stage's pixels) the bubble never reaches under it.
BubblePlacement? placeAboveMic(MicAnchor? mic, double bw, {double? bandTop}) {
  if (mic == null) return null;
  final l = math.max(
    bw / 2 + 4 + mic.viewLeft,
    math.min(mic.viewRight - bw / 2 - 4, mic.cx),
  );
  return BubblePlacement(
    left: _round(l),
    top: _aboveBand(_round(mic.top - 24), bandTop),
    mode: BubbleSideMode.above,
    tail: _round(math.max(14, math.min(bw - 14, mic.cx - l + bw / 2))),
  );
}

/// juego.js: `placeBub` for a bubble that points at [at] in the picture (`donde(BUBQ)`), or beside the frog when [who]
/// is "coqui" and there is room. [cam] is the view `[x, y, w, h]`; [cw], [ch] the stage's size; [bw], [bh] the
/// bubble's. [frog] is `frogBox(W.cq)` and [frogDy] `W.cq.dy`. Null: the speaker is not seen (the bubble is hidden).
///
/// [bandTop] is where a frame-2 scene's band begins, in the stage's pixels (page 26): the bubble stays above it. Null (an
/// old scene): the whole stage, as the old function.
BubblePlacement? placeBubble({
  required String who,
  required List<num> cam,
  required double cw,
  required double ch,
  required double bw,
  required double bh,
  required ({num x, num y, num w, num h}) frog,
  required num frogDy,
  required List<num>? at,
  double? bandTop,
}) {
  if (at == null) return null;
  double x(num v) => (v - cam[0]) / cam[2] * cw;
  double y(num v) => (v - cam[1]) / cam[3] * ch;
  if (who == 'coqui') {
    // the frog talks from beside himself, so his bubble never hides abuela
    final xr = x(frog.x + frog.w) + 4,
        xl = x(frog.x) - 4,
        yy = y(frog.y + frog.h * .45 + _round(frogDy)),
        rR = cw - xr - 18,
        rL = xl - 18,
        right = rR >= rL,
        room = math.min(right ? rR : rL, cw * .72);
    if (room >= 110) {
      return BubblePlacement(
        left: _round(right ? xr + 12 : xl - 12),
        top: _round(
          math.max(bh / 2 + 4, math.min((bandTop ?? ch) - bh / 2 - 4, yy)),
        ),
        mode: right ? BubbleSideMode.right : BubbleSideMode.left,
        maxWidth: room.floorToDouble(),
      );
    }
  }
  final ax = x(at[0]), ay = y(at[1]);
  final l = math.max(bw / 2 + 4, math.min(cw - bw / 2 - 4, ax));
  return BubblePlacement(
    left: _round(l),
    top: _aboveBand(_round(math.max(bh + 4, ay)), bandTop),
    mode: BubbleSideMode.above,
    tail: _round(math.max(14, math.min(bw - 14, ax - l + bw / 2))),
  );
}

/// The bubble with its tail, as `[x, y, w, h]` in the stage's pixels, for a bubble of size [bw] by [bh] at [pl].
List<double> bubbleRectOf(BubblePlacement pl, double bw, double bh) {
  final l = pl.left, t = pl.top;
  return switch (pl.mode) {
    BubbleSideMode.right => [l - 11, t - bh / 2, bw + 11, bh],
    BubbleSideMode.left => [l - bw, t - bh / 2, bw + 11, bh],
    BubbleSideMode.above => [l - bw / 2, t - 10 - bh, bw, bh + 11],
  };
}

/// A box [b] (`[x, y, w, h]` in the scene's picture), grown by [margin] on every side, in the stage's pixels. [cam] is
/// the view `[x, y, w, h]`; [cw], [ch] the stage's size.
List<double> stageBoxOf(
  List<num> b,
  num margin,
  List<num> cam,
  double cw,
  double ch,
) {
  final zx = cw / cam[2], zy = ch / cam[3];
  return [
    (b[0] - margin - cam[0]) * zx,
    (b[1] - margin - cam[1]) * zy,
    (b[2] + 2 * margin) * zx,
    (b[3] + 2 * margin) * zy,
  ];
}

/// Do two `[x, y, w, h]` boxes in the stage's pixels overlap? Boxes that only touch do not.
bool boxesMeet(List<double> a, List<double> b) =>
    a[0] < b[0] + b[2] &&
    a[0] + a[2] > b[0] &&
    a[1] < b[1] + b[3] &&
    a[1] + a[3] > b[1];

/// What the screen measures for the runner (juego.js read these from the page's elements): the stage's size, the
/// speech bubble's size, and where the mic button is. Asked when a turn decides where its bubble sits.
class BubbleMetrics {
  const BubbleMetrics({
    required this.cw,
    required this.ch,
    required this.bw,
    required this.bh,
    this.mic,
    this.bandTop,
  });

  final double cw, ch, bw, bh;
  final MicAnchor? mic;

  /// Where a frame-2 scene's band begins, in the stage's pixels (page 26); null for an old scene.
  final double? bandTop;
}

/// The widest a bubble can be: `max-width:72%` of the stage, or the room beside the frog.
double bubbleMaxWidth(double stageWidth, BubblePlacement? p) =>
    p?.maxWidth ?? math.max(0, stageWidth * .72);

/// The stage's size `(width, height)` in logical pixels as `StoryScreen` lays
/// out the `196 × 216` picture on a portrait viewport of [viewportWidth] ×
/// [viewportHeight] at [devicePixelRatio] (default: 390 × 844 @ 3×).
({double width, double height}) storyStageSize({
  double viewportWidth = 390,
  double viewportHeight = 844,
  double devicePixelRatio = 3.0,
}) {
  final playSceneH = viewportHeight.isFinite
      ? math.min(400.0, math.max(180.0, viewportHeight - 64.0 - 200.0))
      : 400.0;
  final maxW = math.min(viewportWidth, playSceneH * displayW / displayH);
  final raw = (maxW * devicePixelRatio / displayW + 1e-6).floor();
  final scale = raw < 1 ? 1 : raw;
  return (
    width: displayW * scale / devicePixelRatio,
    height: displayH * scale / devicePixelRatio,
  );
}
