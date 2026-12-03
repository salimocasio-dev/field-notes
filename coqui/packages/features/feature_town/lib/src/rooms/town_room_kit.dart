// The Town room kit: one per bake. It builds a room as a stage set on the Pixel Plays engine: a back wall facing the
// camera, two side walls that splay out towards the viewer, and a floor, all real world planes (`PpBuild.planeFace`)
// with the z-buffer, so blocks, sprites and characters sort against them. Wall and floor patterns are painted in
// one-point perspective (a vanishing point above the picture) so dado, skirting, tile and plank lines converge.
//
// Room coordinates: u right, v towards the camera, z up. World x = (u + v) / sqrt2, y = (v - u) / sqrt2.
// S = 26: 1u = 26 px, 1v = 13 px down, 1z = 22.5 px up. v = 0, z = 0 is the back wall's foot, at screen y = [y0].
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:coqui_pixel/coqui_pixel.dart';

/// A colour as `[r, g, b]`.
typedef TownRgb = List<num>;

/// The light of one time block: `c' = c * m + a` per channel.
final class TownLight {
  const TownLight(this.m, this.a);

  final List<double> m;
  final List<double> a;

  /// The same light on one `0xAABBGGRR` pixel.
  int apply(int c) {
    int ch(int v, int i) => (v * m[i] + a[i]).round().clamp(0, 255);
    return 0xFF000000 |
        (ch((c >> 16) & 255, 2) << 16) |
        (ch((c >> 8) & 255, 1) << 8) |
        ch(c & 255, 0);
  }

  static TownLight of(TownTimeBlock b) => switch (b) {
    TownTimeBlock.morning => const TownLight([1, .98, .94], [4, 2, -2]),
    TownTimeBlock.midday => const TownLight([1.02, 1.01, .99], [0, 0, 0]),
    TownTimeBlock.afternoon => const TownLight([1.04, .95, .82], [6, 2, -4]),
    TownTimeBlock.evening => const TownLight([.80, .70, .78], [8, 2, 10]),
    TownTimeBlock.night => const TownLight([.50, .54, .76], [0, 2, 14]),
  };
}

/// What a piece of the picture owns, so it can be cut out of the bake and drawn in front of walking characters.
final class TownCutout {
  TownCutout({
    required this.name,
    required this.baseY,
    required this.x,
    required this.y,
    required this.sprite,
  });

  final String name;

  /// The ground y (picture px) the piece stands on: a character with a smaller foot y walks behind it.
  final double baseY;
  final int x;
  final int y;
  final Sprite sprite;
}

/// A rectangle of the picture a character walks through to reach another room.
final class TownDoorway {
  const TownDoorway(this.id, this.x, this.y, this.w, this.h);

  final String id;
  final int x;
  final int y;
  final int w;
  final int h;
}

class _Part {
  _Part(this.name, this.baseY, int n) : mask = Uint8List(n);

  final String name;
  final double baseY;
  final Uint8List mask;
}

/// One room bake in progress. See the file header for the frame.
class TownRoomKit {
  TownRoomKit(
    this.block, {
    this.y0 = 176,
    this.xl = 34,
    this.xr = 182,
    this.vpY = -260,
    this.topY = 52,
    this.shadowX = 1.3,
    this.shadowY = -.12,
  }) : e = PpEngine(
         w: W,
         h: H,
         s: 26,
         originY: y0 - H / 2,
         shadowX: shadowX,
         shadowY: shadowY,
       ),
       light = TownLight.of(block) {
    b = PpBuild(e);
    reset();
  }

  static const int W = 216, H = 384;
  static const double vpX = 108;

  /// Screen px of one unit of v and of z.
  static const double pxV = 13.0;
  static const double pxZ = 22.516660498395403; // 26 * cos(30 deg)

  final TownTimeBlock block;
  final TownLight light;
  final PpEngine e;
  late final PpBuild b;

  /// The back wall's foot (screen y), its corners (screen x), the vanishing point's y and the wall tops' y.
  final double y0, xl, xr, vpY, topY;
  final double shadowX, shadowY;

  /// Pixels that give light (lit windows, bulbs, sky): the light pass leaves them.
  final Uint8List glow = Uint8List(W * H);

  /// Wall pixels and their depth, so a shadow can be laid on a wall (the engine's own shadows fall on the ground only).
  final Uint8List wallMask = Uint8List(W * H);
  final Float32List wallZ = Float32List(W * H);

  final List<TownCutout> cutouts = [];
  final List<TownDoorway> doorways = [];

  /// The floor chevrons drawn: centre x, centre y, direction (0 up, 1 right, 2 down, 3 left).
  final List<({double x, double y, int dir})> chevrons = [];
  final Map<String, _Part> _parts = {};

  bool get isNight => block == TownTimeBlock.night;
  bool get isEvening => block == TownTimeBlock.evening;
  bool get isDay => !isNight && !isEvening;

  void reset() {
    e.zb.fillRange(0, e.zb.length, -1e9);
    e.bakedZ.fillRange(0, e.bakedZ.length, -1e9);
    e.groundZ.fillRange(0, e.groundZ.length, -1e9);
    e.pix.fillRange(0, e.pix.length, 0);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.ground.fillRange(0, e.ground.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.tufts.clear();
    e.leaves.clear();
    e.pendingShadows.clear();
    glow.fillRange(0, glow.length, 0);
    wallMask.fillRange(0, wallMask.length, 0);
    cutouts.clear();
    doorways.clear();
    chevrons.clear();
    _parts.clear();
  }

  // ---------- screen <-> room ----------

  /// u under screen x.
  double uAt(num sx) => (sx - e.OX) / 26;

  /// v under screen y for a point on the floor (or on a surface [zPx] px above it).
  double vAt(num sy, [num zPx = 0]) => (sy + zPx - e.OY) / pxV;

  /// z of a height in screen px.
  double zOf(num px) => px / pxZ;

  /// A room point as the engine's world point.
  List<double> wp(num u, num v, num z) => [
    (u + v) / e.R2,
    (v - u) / e.R2,
    z.toDouble(),
  ];

  /// A room vector (du, dv, dz) as an engine vector.
  List<double> wd(num du, num dv, num dz) => [
    (du + dv) / e.R2,
    (dv - du) / e.R2,
    dz.toDouble(),
  ];

  /// The depth the z-buffer holds for a point of the room.
  double depthOf(num v, num z) => v * e.COS + z * e.SIN;

  int rgb(TownRgb c) => e.rgb(c[0], c[1], c[2]);

  // ---------- perspective ----------

  /// The left wall's foot line: the x it has at screen row [y].
  double lx(num y) => vpX + (xl - vpX) * (y - vpY) / (y0 - vpY);
  double rx(num y) => vpX + (xr - vpX) * (y - vpY) / (y0 - vpY);

  /// The scale at screen row [y] of the floor against the back wall's foot (1 at the wall).
  double mFloor(num y) => (y - vpY) / (y0 - vpY);

  /// Where the floor point (x, y) is at the back wall's depth: x there, and the depth fraction 0..1 (0 at the wall).
  ({double xb, double d}) floorAt(num x, num y) {
    final m = mFloor(y);
    return (xb: vpX + (x - vpX) / m, d: 1 - 1 / m);
  }

  /// The depth fraction of a tile of height ratio [r] (its screen height over its width at the back wall's foot) and
  /// width [wc] px at the back wall: rows are [rowD] deep.
  double rowD(double wc, [double r = .5]) => wc * r / (y0 - vpY);

  /// The left (or right) wall pixel's coordinates: the scale m (1 at the back corner, up to the picture edge), the
  /// wall's own depth fraction [d] (0 at the corner) and the height [hb] in px at the back corner's scale.
  ({double m, double d, double hb}) wallAt(bool left, num x, num y) {
    final m = left ? (vpX - x) / (vpX - xl) : (x - vpX) / (xr - vpX);
    final yc = vpY + (y - vpY) / m;
    return (m: m, d: 1 - 1 / m, hb: y0 - yc);
  }

  // ---------- planes ----------

  void _plane(
    List<double> o,
    List<double> du,
    List<double> dv,
    int Function(double u, double v, int ix, int iy) f, {
    bool ground = false,
    int kind = 0,
  }) => b.planeFace(o, du, dv, f, markGround: ground, kind: kind);

  /// Paints the back wall, x in [xl, xr), y from [topY]: `f(x, hb, ix, iy)` gives a colour or 0 (a hole in the wall).
  void backWall(int Function(double x, double hb, int ix, int iy) f) {
    final zMax = y0 / pxZ;
    _plane(wp(uAt(0), 0, 0), wd(W / 26, 0, 0), wd(0, 0, zMax), (u, v, ix, iy) {
      if (ix < xl || ix >= xr || iy < topY || iy >= y0) return 0;
      var c = f(ix + .5, y0 - iy - .5, ix, iy);
      if (c == 0) return 0;
      // the corners are dim: ambient occlusion where two walls meet
      final edge = math.min(ix - xl, xr - 1 - ix);
      if (edge < 7) {
        final k = (1 - edge / 7) * .34;
        c = mul(c, 1 - k * (e.bayerAt(ix, iy) > .35 ? 1 : .5));
      }
      final i = iy * W + ix;
      wallMask[i] = 1;
      return c;
    });
  }

  /// Paints a side wall: `f(d, hb, m, ix, iy)`: [d] the depth fraction, [hb] the height in px at the corner's scale.
  void sideWall(
    bool left,
    int Function(double d, double hb, double m, int ix, int iy) f,
  ) {
    final vMax = (H - y0) / pxV;
    final xEnd = left ? lx(H) : rx(H);
    final x0 = left ? xl : xr;
    final du = uAt(xEnd) - uAt(x0);
    _plane(wp(uAt(x0), 0, 0), wd(du, vMax, 0), wd(0, 0, 26), (u, v, ix, iy) {
      if (iy < topY) return 0;
      if (left ? ix >= xl : ix < xr) return 0;
      final w = wallAt(left, ix + .5, iy + .5);
      if (w.hb < 0) return 0;
      final c = f(w.d, w.hb, w.m, ix, iy);
      if (c == 0) return 0;
      final i = iy * W + ix;
      wallMask[i] = 1;
      return c;
    });
  }

  /// Paints the floor between the walls: `f(xb, d, m, ix, iy)`: the x at the back wall's depth, the depth fraction.
  /// When [wide] the floor takes the whole picture width below the back wall (an open place).
  void floor(
    int Function(double xb, double d, double m, int ix, int iy) f, {
    bool wide = false,
    double? fromY,
  }) {
    final from = fromY ?? y0;
    _plane(
      wp(uAt(0), 0, 0),
      wd(W / 26, 0, 0),
      wd(0, (H - y0) / pxV, 0),
      (u, v, ix, iy) {
        if (iy < from) return 0;
        if (!wide && (ix < lx(iy + .5) || ix >= rx(iy + .5))) return 0;
        final m = mFloor(iy + .5);
        final xb = vpX + (ix + .5 - vpX) / m;
        return f(xb, 1 - 1 / m, m, ix, iy);
      },
      ground: true,
      kind: 4,
    );
  }

  /// A face standing square to the camera at depth v (its foot at screen y [yBase]): x0..x1, rising [hPx].
  /// `f(a, h, ix, iy)`: px across from [x0] and px above the foot.
  void front(
    num x0,
    num x1,
    num yBase,
    num hPx,
    int Function(double a, double h, int ix, int iy) f, {
    double zPx = 0,
  }) {
    final v = vAt(yBase, zPx);
    _plane(
      wp(uAt(x0), v, zOf(zPx)),
      wd((x1 - x0) / 26, 0, 0),
      wd(0, 0, zOf(hPx)),
      (u, vv, ix, iy) {
        return f(u * (x1 - x0), vv * hPx, ix, iy);
      },
    );
  }

  /// A horizontal face (a top) at [zPx] px above the floor, x0..x1, its front edge at screen row [yFront] (the face
  /// is [depthPx] px high on screen). `f(a, depthFraction, ix, iy)`: a across, 0 at the back .. 1 at the front.
  void top(
    num x0,
    num x1,
    num yFront,
    num depthPx,
    num zPx,
    int Function(double a, double t, int ix, int iy) f,
  ) {
    final vFront = vAt(yFront, zPx);
    final vBack = vFront - depthPx / pxV;
    _plane(
      wp(uAt(x0), vBack, zOf(zPx)),
      wd((x1 - x0) / 26, 0, 0),
      wd(0, vFront - vBack, 0),
      (u, v, ix, iy) {
        return f(u * (x1 - x0), v, ix, iy);
      },
    );
  }

  // ---------- colour ----------

  /// Dithered pick from the colour's 5-tone ramp: [t] 0 (dark) .. 4 (light).
  int tone(TownRgb c, double t, int ix, int iy, [double dither = .6]) {
    final ramp = e.rampOf(c);
    return ramp[e.clamp((t + (e.bayerAt(ix, iy) - .5) * dither).floor(), 0, 4)];
  }

  /// A mottled surface: the ramp tone [base] plus soft noise (cells of [cell] px) and a Bayer dither.
  int mottle(
    TownRgb c,
    double base,
    int ix,
    int iy, {
    double cell = 3.1,
    double amp = 1.1,
    double seed = 0,
  }) {
    final n = e.noise(ix / cell + seed, iy / cell - seed) - .5;
    return tone(c, base + n * amp, ix, iy, .55);
  }

  /// A colour from two ends, mixed by [t] 0..1 with Bayer dither (a banded gradient).
  int gradient(
    TownRgb a,
    TownRgb c,
    double t,
    int ix,
    int iy, {
    int steps = 6,
  }) {
    final q =
        (t * steps + (e.bayerAt(ix, iy) - .5) * .9).floor().clamp(0, steps) /
        steps;
    return e.rgb(
      a[0] + (c[0] - a[0]) * q,
      a[1] + (c[1] - a[1]) * q,
      a[2] + (c[2] - a[2]) * q,
    );
  }

  int mix(int c1, int c2, double t) {
    int ch(int s) => ((c1 >> s & 255) * (1 - t) + (c2 >> s & 255) * t).round();
    return e.rgb(ch(0), ch(8), ch(16));
  }

  int mul(int c, double k, [double add = 0]) => e.rgb(
    (c & 255) * k + add,
    (c >> 8 & 255) * k + add,
    (c >> 16 & 255) * k + add,
  );

  int rgbOf(int r, int g, int c) => e.rgb(r, g, c);

  void markGlow(int ix, int iy) {
    if (ix >= 0 && iy >= 0 && ix < W && iy < H) glow[iy * W + ix] = 1;
  }

  // ---------- 3D boxes in screen terms ----------

  /// A box standing on the floor: front face x0..x1 from [yFront] up [hPx], a top that is [depthPx] px high on screen.
  /// `face(a, h, ix, iy)` and `topF(a, t, ix, iy)` give the colours; the visible left or right end is [endW] px wide.
  void box(
    num x0,
    num x1,
    num yFront,
    num hPx,
    num depthPx,
    int Function(double a, double h, int ix, int iy) face,
    int Function(double a, double t, int ix, int iy) topF, {
    double zFloor = 0,
  }) {
    front(x0, x1, yFront, hPx, face, zPx: zFloor);
    top(x0, x1, yFront - hPx, depthPx, hPx + zFloor, topF);
  }

  /// The engine's cast shadow of a box that stands on the floor (front face x0..x1 at screen row [yFront], its top
  /// [depthPx] px deep, [hPx] tall): the light is up and to the left, so it falls to the right and the front.
  void shadowOfBox(
    num x0,
    num x1,
    num yFront,
    num depthPx,
    num hPx, {
    double r = .5,
  }) {
    final vF = vAt(yFront), vB = vF - depthPx / pxV;
    for (var u = uAt(x0) + .1; u <= uAt(x1) - .1 + 1e-6; u += .4) {
      for (var v = vB + .1; v <= vF - .1 + 1e-6; v += .4) {
        for (var z = .2; z <= zOf(hPx) + 1e-6; z += .45) {
          final w = wp(u, v, 0);
          e.castShadow(w[0], w[1], z, r);
        }
      }
    }
  }

  // ---------- shadows on walls ----------

  /// Darkens wall pixels in a screen rectangle (dithered at the edges): a shelf's or a beam's cast shadow.
  void wallShade(
    int x0,
    int y0r,
    int x1,
    int y1r,
    double strength, {
    double soft = 0,
  }) {
    for (var iy = math.max(0, y0r); iy <= math.min(H - 1, y1r); iy++) {
      for (var ix = math.max(0, x0); ix <= math.min(W - 1, x1); ix++) {
        final i = iy * W + ix;
        if (wallMask[i] == 0 || (e.zb[i] - wallZ[i]).abs() > 1e-4) continue;
        var k = strength;
        if (soft > 0) {
          final edge = math
              .min(math.min(ix - x0, x1 - ix), math.min(iy - y0r, y1r - iy))
              .toDouble();
          final f = (edge / soft).clamp(0.0, 1.0);
          if (e.bayerAt(ix, iy) > f * .9 + .1 && f < 1) continue;
          k = strength;
        }
        e.tint(i, 1 - .26 * k, 1 - .26 * k, 1 - .16 * k);
      }
    }
  }

  // ---------- parts, sprites ----------

  /// Runs [draw] (3D geometry) and remembers the pixels it wrote as the part [name] with ground y [baseY].
  void part(String name, double baseY, void Function() draw) {
    final before = Float32List.fromList(e.zb);
    draw();
    final p = _parts.putIfAbsent(name, () => _Part(name, baseY, W * H));
    for (var i = 0; i < p.mask.length; i++) {
      if (e.zb[i] != before[i]) p.mask[i] = 1;
    }
  }

  /// Blits [s] with its bottom-centre at ([cx], [baseY]). A sprite is a standing plane: its depth is the depth of its
  /// foot (on a surface [surfacePx] px above the floor) plus the height each row has. [part] joins it to a 3D part.
  /// Returns the picture rectangle the sprite covers (x, y top-left, w, h).
  ({int x, int y}) blit(
    Sprite s,
    double cx,
    double baseY, {
    double surfacePx = 0,
    String? part,
    String? cutout,
    bool flip = false,
    double depthBias = 0,
    bool glowAll = false,
    int Function(int c, int ix, int iy)? recolor,
  }) {
    final x0 = (cx - s.w / 2).round();
    final y0s = baseY.round() - s.h;
    final vFoot = vAt(baseY, surfacePx);
    final dFoot = depthOf(vFoot, zOf(surfacePx)) + .02 + depthBias;
    final mask = Uint8List(s.w * s.h);
    for (var y = 0; y < s.h; y++) {
      final iy = y0s + y;
      if (iy < 0 || iy >= H) continue;
      final d = dFoot + (s.h - 1 - y) / pxZ * e.SIN;
      for (var x = 0; x < s.w; x++) {
        final ix = x0 + x;
        if (ix < 0 || ix >= W) continue;
        final c = s.px[y * s.w + (flip ? s.w - 1 - x : x)];
        if ((c >> 24) & 255 < 128) continue;
        final i = iy * W + ix;
        if (d <= e.zb[i]) continue;
        e.zb[i] = d;
        e.pix[i] = recolor == null
            ? (c | 0xFF000000)
            : recolor(c | 0xFF000000, ix, iy);
        glow[i] = glowAll ? 1 : 0;
        mask[y * s.w + x] = 1;
      }
    }
    if (part != null) {
      final p = _parts[part];
      if (p != null) {
        for (var y = 0; y < s.h; y++) {
          for (var x = 0; x < s.w; x++) {
            if (mask[y * s.w + x] == 0) continue;
            final ix = x0 + x, iy = y0s + y;
            if (ix >= 0 && iy >= 0 && ix < W && iy < H) p.mask[iy * W + ix] = 1;
          }
        }
      }
    }
    if (cutout != null) {
      _pendingCuts.add((
        name: cutout,
        baseY: baseY,
        x: x0,
        y: y0s,
        w: s.w,
        h: s.h,
        mask: mask,
      ));
    }
    return (x: x0, y: y0s);
  }

  final List<
    ({String name, double baseY, int x, int y, int w, int h, Uint8List mask})
  >
  _pendingCuts = [];

  /// A soft shadow under something standing at ([cx], [baseY]) that is [widthPx] wide and [heightPx] tall: dithered,
  /// thrown a little to the right and towards the camera (the light is up and to the left), only on bare ground.
  void contactShadow(
    double cx,
    double baseY,
    double widthPx, {
    double heightPx = 0,
    double strength = .34,
  }) {
    final rx = widthPx / 2 + heightPx * .16 + 1.5;
    final ry = math.max(2.4, widthPx * .17 + heightPx * .05);
    final px = cx + 1.5 + heightPx * .16;
    final py = baseY - ry * .15 + heightPx * .035;
    for (var iy = (py - ry - 1).floor(); iy <= (py + ry + 1).ceil(); iy++) {
      if (iy < 0 || iy >= H) continue;
      for (var ix = (px - rx - 1).floor(); ix <= (px + rx + 1).ceil(); ix++) {
        if (ix < 0 || ix >= W) continue;
        final i = iy * W + ix;
        if (e.ground[i] == 0 || e.zb[i] != e.groundZ[i]) continue;
        final nx = (ix + .5 - px) / rx, ny = (iy + .5 - py) / ry;
        final q = nx * nx + ny * ny;
        if (q > 1) continue;
        final k = strength * (1 - q * .5);
        if (q > .5 && e.bayerAt(ix, iy) < (q - .5) * 1.1) continue;
        e.tint(i, 1 - k * .62, 1 - k * .66, 1 - k * .38);
      }
    }
  }

  // ---------- the pipeline ----------

  /// The engine's shadows and edges on the 3D shell: flush, occlusion, apply, edges.
  void shellDone() {
    e.flushShadows();
    e.pendingShadows.clear();
    e.bakeOcclusion();
    e.staticShadow.setAll(0, e.shadowMask);
    e.applyShadows(e.groundZ);
    e.shadeEdges();
  }

  /// The light of the hour on everything drawn (not on glowing pixels), then the pixels no geometry reached are filled.
  void lightPass({int void_ = 0}) {
    for (var i = 0; i < W * H; i++) {
      if (e.zb[i] < -1e8 || glow[i] != 0) continue;
      e.pix[i] = light.apply(e.pix[i]);
    }
  }

  /// A warm light pool on the floor and walls (a lamp or a bulb): centre ([cx], [cy]) radius [r] px, with a vertical
  /// squash [squash], tinted [warm] ([r,g,b] added at full strength). Dithered falloff. Added after the light pass.
  void pool(
    double cx,
    double cy,
    double r,
    TownRgb warm, {
    double squash = .6,
    double strength = 1,
    bool onFloorOnly = false,
  }) {
    final ry = r * squash;
    for (var iy = (cy - ry).floor(); iy <= (cy + ry).ceil(); iy++) {
      if (iy < 0 || iy >= H) continue;
      for (var ix = (cx - r).floor(); ix <= (cx + r).ceil(); ix++) {
        if (ix < 0 || ix >= W) continue;
        final i = iy * W + ix;
        if (e.zb[i] < -1e8) continue;
        if (onFloorOnly && e.ground[i] == 0) continue;
        final nx = (ix + .5 - cx) / r, ny = (iy + .5 - cy) / ry;
        final q = nx * nx + ny * ny;
        if (q >= 1) continue;
        final f = (1 - q) * strength;
        if (f < e.bayerAt(ix, iy) * .85) continue;
        final c = e.pix[i];
        final k = f.clamp(0.0, 1.0);
        // a warm gain (not an add): bright goods keep their colour instead of washing to white
        e.pix[i] = e.rgb(
          (c & 255) * (1 + k * 1.0 * warm[0] / 255) + warm[0] * k * .04,
          (c >> 8 & 255) * (1 + k * .8 * warm[1] / 255) + warm[1] * k * .03,
          (c >> 16 & 255) * (1 + k * .5 * warm[2] / 255) + warm[2] * k * .02,
        );
      }
    }
  }

  /// A patch of sun on the floor: the quad under an opening whose top edge runs x [xa]..[xb] at screen row [yTop],
  /// thrown [dx], [dy] px. `bars(s, t)` says whether a window bar's shadow falls at that spot (s across 0..1, t down
  /// 0..1). Added after the light pass, warm and dithered; it fades with distance.
  void sunPatch(
    double xa,
    double xb,
    double yTop,
    double dx,
    double dy,
    bool Function(double s, double t) bars, {
    double strength = .8,
    bool cool = false,
  }) {
    final minX = math.min(xa, xa + dx).floor() - 1,
        maxX = math.max(xb, xb + dx).ceil() + 1;
    for (var iy = yTop.floor(); iy <= (yTop + dy).ceil(); iy++) {
      if (iy < 0 || iy >= H) continue;
      final t = (iy + .5 - yTop) / dy;
      if (t < 0 || t > 1) continue;
      for (var ix = minX; ix <= maxX; ix++) {
        if (ix < 0 || ix >= W) continue;
        final i = iy * W + ix;
        if (e.ground[i] == 0 || e.zb[i] != e.groundZ[i]) continue;
        final xTop = ix + .5 - dx * t;
        final s = (xTop - xa) / (xb - xa);
        if (s < 0 || s > 1 || bars(s, t)) continue;
        final f = strength * (1 - t * .55);
        // dithered edge
        final edge = math.min(
          math.min(s, 1 - s) * (xb - xa),
          math.min(t * dy, (1 - t) * dy),
        );
        if (edge < 3 && e.bayerAt(ix, iy) * 3 > edge) continue;
        if (f * 1.2 < e.bayerAt(ix, iy) * .7) continue;
        final c = e.pix[i];
        e.pix[i] = cool
            ? e.rgb(
                (c & 255) * 1.12 + 6,
                (c >> 8 & 255) * 1.18 + 12,
                (c >> 16 & 255) * 1.32 + 30,
              )
            : e.rgb(
                (c & 255) * 1.28 + 22,
                (c >> 8 & 255) * 1.22 + 16,
                (c >> 16 & 255) * 1.06 + 2,
              );
      }
    }
  }

  /// A soft gold chevron on the floor, point [dir] (0 up, 1 right, 2 down, 3 left), centre ([cx], [cy]).
  void chevron(double cx, double cy, int dir) {
    chevrons.add((x: cx, y: cy, dir: dir));
    const gold = [255, 209, 102];
    for (var k = 0; k < 3; k++) {
      for (var j = -4; j <= 4; j++) {
        // two arms of a V: depth along the point's axis, spread across
        final along = (j.abs() * .62 - k * 2.6).round();
        final pts = switch (dir) {
          0 => (cx.round() + j, cy.round() + along),
          2 => (cx.round() + j, cy.round() - along),
          1 => (cx.round() - along, cy.round() + j),
          _ => (cx.round() + along, cy.round() + j),
        };
        final ix = pts.$1, iy = pts.$2;
        if (ix < 0 || iy < 0 || ix >= W || iy >= H) continue;
        final i = iy * W + ix;
        if (e.ground[i] == 0) continue;
        final fade = k == 0 ? .78 : (k == 1 ? .6 : .42);
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * (1 - fade) + gold[0] * fade,
          (c >> 8 & 255) * (1 - fade) + gold[1] * fade,
          (c >> 16 & 255) * (1 - fade) + gold[2] * fade,
        );
      }
    }
  }

  /// Marks a rectangle of pixels as light-giving (a lit window pane, a bulb).
  void glowRect(int x0, int y0r, int x1, int y1r) {
    for (var iy = y0r; iy <= y1r; iy++) {
      for (var ix = x0; ix <= x1; ix++) {
        markGlow(ix, iy);
      }
    }
  }

  /// Remembers the wall pixels' depth. Call once the walls are painted and before anything else is drawn.
  void snapWalls() {
    for (var i = 0; i < W * H; i++) {
      if (wallMask[i] != 0) wallZ[i] = e.zb[i];
    }
  }

  /// Finishes: cuts the recorded pieces out of the final picture. Call after the light pass and pools.
  void cutAll() {
    for (final p in _parts.values) {
      _addCut(p.name, p.baseY, p.mask, W, 0, 0, W, H);
    }
    for (final c in _pendingCuts) {
      _addCutLocal(c);
    }
    cutouts.sort((a, b) => a.baseY.compareTo(b.baseY));
  }

  void _addCutLocal(
    ({String name, double baseY, int x, int y, int w, int h, Uint8List mask}) c,
  ) {
    final px = Uint32List(c.w * c.h);
    var any = false;
    for (var y = 0; y < c.h; y++) {
      for (var x = 0; x < c.w; x++) {
        if (c.mask[y * c.w + x] == 0) continue;
        final ix = c.x + x, iy = c.y + y;
        if (ix < 0 || iy < 0 || ix >= W || iy >= H) continue;
        px[y * c.w + x] = e.pix[iy * W + ix] | 0xFF000000;
        any = true;
      }
    }
    if (any) {
      cutouts.add(
        TownCutout(
          name: c.name,
          baseY: c.baseY,
          x: c.x,
          y: c.y,
          sprite: Sprite(c.w, c.h, px),
        ),
      );
    }
  }

  void _addCut(
    String name,
    double baseY,
    Uint8List mask,
    int mw,
    int ox,
    int oy,
    int w,
    int h,
  ) {
    var x0 = w, y0c = h, x1 = -1, y1c = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (mask[y * mw + x] == 0) continue;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0c) y0c = y;
        if (y > y1c) y1c = y;
      }
    }
    if (x1 < 0) return;
    final cw = x1 - x0 + 1, ch = y1c - y0c + 1;
    final px = Uint32List(cw * ch);
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        if (mask[(y0c + y) * mw + x0 + x] == 0) continue;
        px[y * cw + x] = e.pix[(y0c + y) * W + x0 + x] | 0xFF000000;
      }
    }
    cutouts.add(
      TownCutout(
        name: name,
        baseY: baseY,
        x: x0,
        y: y0c,
        sprite: Sprite(cw, ch, px),
      ),
    );
  }

  /// The baked state: the picture and its depth are put into `bakedPix` / `bakedZ`, then captured.
  BakedSet capture() {
    e.bakedPix.setAll(0, e.pix);
    e.bakedZ.setAll(0, e.zb);
    return BakedSet.capture(e);
  }
}
