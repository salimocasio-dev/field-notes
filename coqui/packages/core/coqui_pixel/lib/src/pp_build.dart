// The names of the old file are kept, capitals included, so the port reads line for line against it (page 12,
// section 6): the lints on names are off in this file.
// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/src/pp_engine.dart';

/// The palette (mapa.js: `C`). Every colour is [r, g, b]; `sand`, `sea`, `pond`, `path`, `pave` and `asphalt`
/// are four tones of one colour, dark to light.
class PpPalette {
  const PpPalette();

  final List<List<int>> sand = const [
    [206, 186, 140],
    [222, 204, 160],
    [234, 218, 178],
    [244, 232, 198],
  ];
  final List<List<int>> sea = const [
    [28, 74, 112],
    [34, 98, 128],
    [44, 126, 140],
    [70, 160, 156],
  ];
  final List<List<int>> pond = const [
    [40, 96, 120],
    [52, 124, 138],
    [74, 152, 150],
    [104, 178, 164],
  ];
  final List<List<int>> path = const [
    [176, 150, 112],
    [194, 170, 130],
    [210, 188, 148],
    [224, 206, 168],
  ];
  final List<List<int>> pave = const [
    [186, 178, 164],
    [204, 196, 180],
    [220, 212, 196],
    [234, 228, 212],
  ];
  final List<List<int>> asphalt = const [
    [70, 70, 78],
    [82, 82, 90],
    [94, 94, 102],
    [104, 104, 112],
  ];
  final List<int> stone = const [216, 206, 184],
      dark = const [40, 36, 46],
      white = const [244, 240, 228],
      wood = const [140, 96, 60],
      woodD = const [96, 64, 40];
  final List<int> teal = const [96, 196, 190],
      pink = const [236, 150, 160],
      yellow = const [244, 206, 96],
      lilac = const [170, 140, 210],
      peach = const [244, 178, 120];
  final List<int> red = const [206, 56, 44],
      orange = const [240, 140, 52],
      green = const [70, 140, 70],
      leaf = const [74, 134, 62],
      palm = const [164, 130, 86];
  final List<int> glass = const [70, 110, 150],
      lamp = const [255, 226, 130],
      grey = const [150, 150, 156],
      fort = const [214, 196, 150];
}

/// Port of the palette and "building helpers" in pixel/mapa.js: C, toneOf, ST, shade, block, onWall, windowOn,
/// gable, flatRoof, shadowBox, bush, palm, person. Plus any helper a set reference adds (order 07 and 30a to 39a).
///
/// The helpers draw into the engine [e] they are made with. mapa.js's globals `C`, `ST` and `FACE` are fields.
/// A helper that mapa.js defines with a default that reads `C` (`windowOn`, `bush`) takes null for that default.
class PpBuild {
  PpBuild(this.e) : ST = .36 / e.S, FACE = math.pi / 4 + e.yaw;

  final PpEngine e;

  /// mapa.js: C
  final PpPalette C = const PpPalette();

  /// mapa.js: ST. The helpers step at 0.36 / S: at S = 26 a fixed step left holes in walls.
  final double ST;

  /// mapa.js: FACE. Facing the viewer.
  final double FACE;

  // mapa.js: toneOf
  int toneOf(List<List<num>> tones, num t, int ix, int iy) {
    final c =
        tones[e.clamp(
          (t * 4 + (e.bayerAt(ix, iy) - .5) * .8).floor(),
          0,
          tones.length - 1,
        )];
    return e.rgb(c[0], c[1], c[2]);
  }

  // mapa.js: shade
  int shade(List<num> c, num base, [num a = 0, num b = 0, num grain = .35]) {
    return e.rampOf(c)[e.clamp(
      (base +
              (e.noise(a * 3, b * 3) - .5) * grain +
              (e.hash((a * 40).truncate(), (b * 40).truncate()) - .5) * .25)
          .floor(),
      0,
      4,
    )];
  }

  // mapa.js: block. A solid block with its two visible walls and top.
  void block(
    num x0,
    num y0,
    num z0,
    num x1,
    num y1,
    num z1,
    List<num> c, [
    List<num>? top,
  ]) {
    final topC = top ?? c;
    final frontY = e.cameraFacing(0, 1) >= 0 ? y1 : y0;
    final frontX = e.cameraFacing(1, 0) >= 0 ? x1 : x0;
    for (num a = x0; a <= x1; a += ST) {
      for (num b = y0; b <= y1; b += ST) {
        e.plot(a, b, z1, shade(topC, 3.4, a, b));
      }
    }
    for (num a = x0; a <= x1; a += ST) {
      for (num z = z0; z <= z1; z += ST) {
        e.plot(a, frontY, z, shade(c, 2.4, a, z));
      }
    }
    for (num b = y0; b <= y1; b += ST) {
      for (num z = z0; z <= z1; z += ST) {
        e.plot(frontX, b, z, shade(c, 1.3, b, z));
      }
    }
  }

  /// Scanline-rasterizes the world-space parallelogram `[p0, p0 + du, p0 + du + dv, p0 + dv]` directly into `e`.
  ///
  /// For each covered pixel center, [colorAt] receives normalized `(u, v)` in `[0, 1]` and screen pixel `(ix, iy)`.
  /// A returned colour of `0` is skipped as transparent.
  void planeFace(
    List<num> p0,
    List<num> du,
    List<num> dv,
    int Function(double u, double v, int ix, int iy) colorAt, {
    bool markGround = false,
    int kind = 0,
  }) {
    final s0 = e.project(p0[0], p0[1], p0[2]);
    final s1 = e.project(p0[0] + du[0], p0[1] + du[1], p0[2] + du[2]);
    final s2 = e.project(p0[0] + dv[0], p0[1] + dv[1], p0[2] + dv[2]);

    final dsxU = s1.sx - s0.sx;
    final dsyU = s1.sy - s0.sy;
    final ddU = s1.d - s0.d;
    final dsxV = s2.sx - s0.sx;
    final dsyV = s2.sy - s0.sy;
    final ddV = s2.d - s0.d;

    final det = dsxU * dsyV - dsyU * dsxV;
    if (det.abs() < 1e-9) return;

    final s3x = s1.sx + dsxV;
    final s3y = s1.sy + dsyV;
    final minSx = math.min(math.min(s0.sx, s1.sx), math.min(s2.sx, s3x));
    final maxSx = math.max(math.max(s0.sx, s1.sx), math.max(s2.sx, s3x));
    final minSy = math.min(math.min(s0.sy, s1.sy), math.min(s2.sy, s3y));
    final maxSy = math.max(math.max(s0.sy, s1.sy), math.max(s2.sy, s3y));

    final w = e.W;
    final h = e.H;
    final x0 = math.max(0, minSx.floor());
    final x1 = math.min(w - 1, maxSx.ceil());
    final y0 = math.max(0, minSy.floor());
    final y1 = math.min(h - 1, maxSy.ceil());
    if (x0 > x1 || y0 > y1) return;

    if (markGround || kind != 0) {
      e.invalidateBakedState();
    }

    final invDet = 1.0 / det;
    final dudx = dsyV * invDet;
    final dudy = -dsxV * invDet;
    final dvdx = -dsyU * invDet;
    final dvdy = dsxU * invDet;
    final dddx = ddU * dudx + ddV * dvdx;

    const eps = 1e-6;
    final zb = e.zb;
    final pix = e.pix;
    final ground = e.ground;
    final groundZ = e.groundZ;
    final kinds = e.kinds;
    final dx0 = x0 + 0.5 - s0.sx;

    for (var iy = y0; iy <= y1; iy++) {
      final dy = iy + 0.5 - s0.sy;
      var u = dx0 * dudx + dy * dudy;
      var v = dx0 * dvdx + dy * dvdy;
      var d = s0.d + ddU * u + ddV * v;
      var i = iy * w + x0;
      for (var ix = x0; ix <= x1; ix++) {
        if (u >= -eps && u <= 1.0 + eps && v >= -eps && v <= 1.0 + eps) {
          if (d > zb[i]) {
            final cu = u < 0.0 ? 0.0 : (u > 1.0 ? 1.0 : u);
            final cv = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
            final col = colorAt(cu, cv, ix, iy);
            if (col != 0) {
              zb[i] = d;
              pix[i] = col;
              if (markGround) {
                ground[i] = 1;
                groundZ[i] = d;
              }
              if (kind != 0) {
                kinds[i] = kind;
              }
            }
          }
        }
        u += dudx;
        v += dvdx;
        d += dddx;
        i++;
      }
    }
  }

  /// Fast scanline-rasterized solid block using [planeFace] for its top
  /// and the two walls facing the camera.
  void fastBlock(
    num x0,
    num y0,
    num z0,
    num x1,
    num y1,
    num z1,
    List<num> c, [
    List<num>? top,
  ]) {
    final topC = top ?? c;
    final dx = x1 - x0;
    final dy = y1 - y0;
    final dz = z1 - z0;
    final frontY = e.cameraFacing(0, 1) >= 0 ? y1 : y0;
    final frontX = e.cameraFacing(1, 0) >= 0 ? x1 : x0;
    planeFace([x0, y0, z1], [dx, 0, 0], [
      0,
      dy,
      0,
    ], (u, v, _, _) => shade(topC, 3.4, x0 + u * dx, y0 + v * dy));
    planeFace([x0, frontY, z0], [dx, 0, 0], [
      0,
      0,
      dz,
    ], (u, v, _, _) => shade(c, 2.4, x0 + u * dx, z0 + v * dz));
    planeFace([frontX, y0, z0], [0, dy, 0], [
      0,
      0,
      dz,
    ], (u, v, _, _) => shade(c, 1.3, y0 + u * dy, z0 + v * dz));
  }

  // set-kit.js: faceBase
  double _faceBase(num nx, num ny) =>
      e.clamp<double>(1.3 + 1.1 * math.atan2(ny, nx) / (math.pi / 2), 1, 2.9);

  // set-kit.js: turnedBox
  /// A box at [ang] radians, with half-width [hw] and half-depth [hd].
  /// [fn] receives local width and depth coordinates, world Z, and the face
  /// ('top', 'front' at +depth, 'back', 'right', or 'left'). A zero colour
  /// uses the face's shaded base colour.
  void turnedBox(
    num cx,
    num cy,
    num z0,
    num z1,
    num hw,
    num hd,
    num ang,
    List<num> c, [
    int Function(num s, num t, num z, String face)? fn,
  ]) {
    final ax = math.cos(ang), ay = math.sin(ang), bx = -ay, by = ax;
    void put(num s, num t, num z, String face, num base, num g1, num g2) {
      final col = fn?.call(s, t, z, face) ?? 0;
      e.plot(
        cx + ax * s + bx * t,
        cy + ay * s + by * t,
        z,
        col != 0 ? col : shade(c, base, g1, g2),
      );
    }

    final step = ST * .7;
    const end = 1e-9;
    for (num s = -hw; s <= hw + end; s += step) {
      for (num t = -hd; t <= hd + end; t += step) {
        put(s, t, z1, 'top', 3.4, cx + s, cy + t);
      }
    }
    final sides = <(String, double, double, (num, num) Function(num), num)>[
      ('front', bx, by, (s) => (s, hd), hw),
      ('back', -bx, -by, (s) => (s, -hd), hw),
      ('right', ax, ay, (t) => (hw, t), hd),
      ('left', -ax, -ay, (t) => (-hw, t), hd),
    ];
    for (final (face, nx, ny, at, half) in sides) {
      if (e.cameraFacing(nx, ny) < -1e-6) continue;
      final base = _faceBase(nx, ny);
      for (num k = -half; k <= half + end; k += step) {
        final (s, t) = at(k);
        for (num z = z0; z <= z1 + end; z += step) {
          put(s, t, z, face, base, k + cx, z);
        }
      }
    }
  }

  // set-kit.js: drum
  /// An upright cylinder with a top disc and the side facing the camera.
  /// An optional [top] colour uses local disc coordinates. Zero uses shading.
  void drum(
    num cx,
    num cy,
    num z0,
    num z1,
    num r,
    List<num> c, [
    int Function(num dx, num dy)? top,
  ]) {
    final step = ST * .7;
    for (num a = -r; a <= r; a += step) {
      for (num b = -r; b <= r; b += step) {
        if (a * a + b * b > r * r) continue;
        final col = top?.call(a, b) ?? 0;
        e.plot(
          cx + a,
          cy + b,
          z1,
          col != 0 ? col : shade(c, 3.4, cx + a, cy + b),
        );
      }
    }
    final n = math.max(12, (2 * math.pi * r / (ST * .6)).ceil());
    for (var k = 0; k < n; k++) {
      final f = k / n * 2 * math.pi, nx = math.cos(f), ny = math.sin(f);
      if (e.cameraFacing(nx, ny) < -.3) continue;
      final base = _faceBase(nx, ny);
      for (num z = z0; z <= z1 + 1e-9; z += step) {
        e.plot(cx + nx * r, cy + ny * r, z, shade(c, base, f * 3, z));
      }
    }
  }

  late final Float32List _quadDepth = Float32List(1);

  // set-kit.js: planeQuad
  /// Draws a flat parallelogram p0 + a * e1 + b * e2. [colorAt] receives
  /// a and b in [0, 1] where a pixel center hits it and wins the depth test.
  /// Zero is transparent and leaves depth untouched. Edge-on quads draw nothing.
  void planeQuad(
    List<num> p0,
    List<num> e1,
    List<num> e2,
    int Function(double a, double b) colorAt,
  ) {
    final origin = e.project(p0[0], p0[1], p0[2]);
    Projected delta(List<num> v) {
      final p = e.project(p0[0] + v[0], p0[1] + v[1], p0[2] + v[2]);
      return (sx: p.sx - origin.sx, sy: p.sy - origin.sy, d: p.d - origin.d);
    }

    final u = delta(e1), v = delta(e2);
    final det = u.sx * v.sy - u.sy * v.sx;
    if (det.abs() < 1e-6) return;
    final xs = [0.0, u.sx, v.sx, u.sx + v.sx].map((x) => origin.sx + x);
    final ys = [0.0, u.sy, v.sy, u.sy + v.sy].map((y) => origin.sy + y);
    final ix0 = math.max(0, xs.reduce(math.min).floor());
    final ix1 = math.min(e.W - 1, xs.reduce(math.max).ceil());
    final iy0 = math.max(0, ys.reduce(math.min).floor());
    final iy1 = math.min(e.H - 1, ys.reduce(math.max).ceil());
    for (var iy = iy0; iy <= iy1; iy++) {
      for (var ix = ix0; ix <= ix1; ix++) {
        final dx = ix + .5 - origin.sx, dy = iy + .5 - origin.sy;
        final a = (dx * v.sy - dy * v.sx) / det;
        final b = (u.sx * dy - u.sy * dx) / det;
        if (a < 0 || a > 1 || b < 0 || b > 1) continue;
        // Round before comparison as the set kit does, so an equal-depth
        // second pass cannot overwrite an already drawn pixel.
        _quadDepth[0] = origin.d + a * u.d + b * v.d;
        final d = _quadDepth[0], i = iy * e.W + ix;
        if (d <= e.zb[i]) continue;
        final color = colorAt(a, b);
        if (color == 0) continue;
        e.zb[i] = d;
        e.pix[i] = color;
      }
    }
  }

  // mapa.js: onWall. A rectangle painted on a wall: face 'y' sits on y = at, face 'x' on x = at
  void onWall(String face, num at, num a0, num a1, num z0, num z1, int color) {
    for (num a = a0; a <= a1; a += ST * .8) {
      for (num z = z0; z <= z1; z += ST * .8) {
        if (face == 'y') {
          e.plot(a, at + .02, z, color);
        } else {
          e.plot(at + .02, a, z, color);
        }
      }
    }
  }

  // mapa.js: windowOn
  void windowOn(
    String face,
    num at,
    num ca,
    num cz,
    num w,
    num h, [
    List<num>? frame,
    List<num>? glass,
    bool lit = false,
  ]) {
    final frameC = frame ?? C.white, glassC = glass ?? C.glass;
    onWall(
      face,
      at,
      ca - w / 2 - .08,
      ca + w / 2 + .08,
      cz - h / 2 - .08,
      cz + h / 2 + .08,
      e.rampOf(frameC)[face == 'y' ? 3 : 2],
    );
    final g = lit
        ? e.rgb(C.lamp[0], C.lamp[1], C.lamp[2])
        : e.rampOf(glassC)[face == 'y' ? 1 : 0];
    for (num a = ca - w / 2; a <= ca + w / 2; a += ST * .8) {
      for (num z = cz - h / 2; z <= cz + h / 2; z += ST * .8) {
        final bar = (a - ca).abs() < .05 || (z - cz).abs() < .05;
        final col = bar ? e.rampOf(frameC)[face == 'y' ? 3 : 2] : g;
        if (face == 'y') {
          e.plot(a, at + .03, z, col);
        } else {
          e.plot(at + .03, a, z, col);
        }
      }
    }
  }

  // mapa.js: gable. A gable roof whose ridge runs along x
  void gable(
    num x0,
    num y0,
    num x1,
    num y1,
    num z,
    num rise,
    List<num> c,
    List<num> wall,
  ) {
    final yc = (y0 + y1) / 2, half = (y1 - y0) / 2;
    for (num x = x0; x <= x1; x += ST * .9) {
      for (num y = y0; y <= y1; y += ST * .9) {
        final q = (y - yc).abs() / half,
            row = (q * half * 4).floor().remainder(2);
        e.plot(
          x,
          y,
          z + rise * (1 - q),
          e.rampOf(c)[e.clamp(
            (y > yc ? 3 : 1) +
                row -
                (e.hash((x * 4).truncate(), (y * 9).truncate()) > .86 ? 1 : 0),
            0,
            4,
          )],
        );
      }
    }
    for (num y = y0 + .15; y <= y1 - .15; y += ST) {
      final q = (y - yc).abs() / half;
      for (num h = 0; h <= rise * (1 - q); h += ST) {
        e.plot(x1 - .15, y, z + h, shade(wall, 1.3, y, h));
      }
    }
  }

  // mapa.js: flatRoof. A flat roof with a low parapet, the Caribbean concrete house
  void flatRoof(num x0, num y0, num x1, num y1, num z, List<num> c) {
    block(x0 - .08, y0 - .08, z, x1 + .08, y1 + .08, z + .14, c, [
      for (final v in c) v * .9,
    ]);
    block(x0 - .08, y0 - .08, z + .14, x1 + .08, y0 + .1, z + .34, c);
    block(x0 - .08, y0 - .08, z + .14, x0 + .1, y1 + .08, z + .34, c);
    block(x0 - .08, y1 - .1, z + .14, x1 + .08, y1 + .08, z + .34, c);
    block(x1 - .1, y0 - .08, z + .14, x1 + .08, y1 + .08, z + .34, c);
  }

  // mapa.js: shadowBox
  void shadowBox(num x0, num y0, num x1, num y1, num z1, [num r = .5]) {
    for (num x = x0; x <= x1; x += .4) {
      for (num y = y0; y <= y1; y += .4) {
        for (num z = .2; z <= z1; z += .5) {
          e.castShadow(x, y, z, r);
        }
      }
    }
  }

  // mapa.js: bush
  void bush(num x, num y, num r, [List<num>? c]) {
    final col = c ?? C.leaf;
    e.sphere(x, y, r * .7, r, col, 'rough');
    e.sphere(x + r * .5, y - r * .3, r * .55, r * .7, col, 'rough');
    e.castShadow(x, y, r, r * .9);
  }

  // mapa.js: palm
  void palm(num x, num y, [num h = 3.4, num lean = .5, num seed = 0]) {
    final top = [x + lean * .7, y - lean * .5, h];
    e.capsule(
      [x, y, 0],
      [x + lean * .25, y - lean * .15, h * .5],
      .16,
      .13,
      (_) => C.palm,
      'rough',
    );
    e.capsule(
      [x + lean * .25, y - lean * .15, h * .5],
      top,
      .13,
      .11,
      (_) => C.palm,
      'rough',
    );
    for (var f = 0; f < 8; f++) {
      final a = f / 8 * 6.283 + seed,
          dx = math.cos(a),
          dy = math.sin(a),
          len = 1.25 + e.hash(f, seed) * .4;
      for (num t = 0; t <= 1; t += .035) {
        final px = top[0] + dx * len * t,
            py = top[1] + dy * len * t,
            pz = top[2] + .25 * t - 1.05 * t * t;
        final w = .2 * math.sin(t * math.pi) + .04;
        for (final s in const [-1, 0, 1]) {
          final qx = px - dy * w * s * .9, qy = py + dx * w * s * .9;
          e.plot(
            qx,
            qy,
            pz - s.abs() * .05,
            e.rampOf(C.leaf)[e.clamp(
              _round(2 + (dx + dy) * .7 + (s == 0 ? .6 : -.2) - t * .6),
              0,
              4,
            )],
          );
        }
      }
      for (num t = 0; t <= 1; t += .2) {
        e.castShadow(
          top[0] + dx * len * t,
          top[1] + dy * len * t,
          top[2] - .5 * t,
          .22,
        );
      }
    }
    e.sphere(top[0], top[1], top[2] - .12, .18, const [120, 92, 48], 'rough');
    for (num z = .4; z < h; z += .5) {
      e.castShadow(x + lean * z / h * .6, y - lean * z / h * .4, z, .14);
    }
  }

  // mapa.js: bakeAdd
  void bakeAdd(List<num> a, List<num> b, num r0, num r1, ColorOf f) {
    e.capsule(a, b, r0, r1, f, 'solid');
    e.pendingShadows.addAll([a, r0, b, r1]);
  }

  // mapa.js: person
  void person(
    num x,
    num y,
    num yaw,
    FigurePalette palette, [
    Pose pose = const {},
  ]) {
    e.figure(x, y, yaw, {'scale': .62, ...pose}, palette, bakeAdd);
  }
}

// Math.round (page 12, section 6)
int _round(num x) => (x + .5).floor();
