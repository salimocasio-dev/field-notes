// Shared pieces of the room shells: skies, the soffit beam, floors and wall bands painted in perspective, openings.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/town_room_kit.dart';

/// Tall tile ratio: the foot-print height of a square tile over its width, at the back wall's foot.
const double kTileRatio = .5;

extension TownShellParts on TownRoomKit {
  /// The along-wall unit of a side wall: px at the back wall's scale per unit of depth fraction.
  double get wallK => (y0 - vpY) / kTileRatio;

  // ---------- fills ----------

  /// Fills what no geometry reached with a dark colour (the cut-away void above the beam).
  void voidFill(TownRgb c) {
    for (var iy = 0; iy < TownRoomKit.H; iy++) {
      for (var ix = 0; ix < TownRoomKit.W; ix++) {
        final i = iy * TownRoomKit.W + ix;
        if (e.zb[i] > -1e8) continue;
        e.pix[i] = tone(c, 1.3 - iy / 60 + (iy < 8 ? -.6 : 0), ix, iy);
        glow[i] = 1;
      }
    }
  }

  // ---------- sky ----------

  /// The sky colour at a screen pixel, for the time block: dithered bands from [top] y to [bottom] y, a sun or moon
  /// at ([sunX], [sunY]), stars at night and a few cloud bands. Sky pixels give light (the light pass leaves them).
  int skyAt(
    int ix,
    int iy,
    double top,
    double bottom, {
    double sunX = 150,
    double sunY = 40,
    bool clouds = true,
  }) {
    final t = ((iy + .5 - top) / (bottom - top)).clamp(0.0, 1.0);
    final (TownRgb hi, TownRgb lo) = switch (block) {
      TownTimeBlock.morning => (const [118, 176, 226], const [252, 224, 190]),
      TownTimeBlock.midday => (const [64, 146, 222], const [176, 218, 246]),
      TownTimeBlock.afternoon => (const [92, 156, 212], const [250, 214, 150]),
      TownTimeBlock.evening => (const [66, 58, 126], const [244, 150, 112]),
      TownTimeBlock.night => (const [12, 14, 44], const [44, 48, 104]),
    };
    var c = gradient(hi, lo, t, ix, iy, steps: 7);
    if (block == TownTimeBlock.night) {
      final h = e.hash(ix * 3, iy * 7);
      if (h > .975) c = e.rgb(235, 235, 255);
      if (h > .992) c = e.rgb(255, 255, 255);
    }
    final dx = ix + .5 - sunX, dy = iy + .5 - sunY;
    final r2 = dx * dx + dy * dy;
    if (block == TownTimeBlock.night) {
      if (r2 < 36) {
        // the moon, with a bite out of it
        final bx = dx + 3, by = dy + 2;
        if (bx * bx + by * by > 30) c = e.rgb(246, 244, 226);
      } else if (r2 < 70 && e.bayerAt(ix, iy) > .6) {
        c = mix(c, e.rgb(150, 156, 210), .4);
      }
    } else if (block != TownTimeBlock.evening || iy > 20) {
      if (r2 < 30) {
        c = e.rgb(255, 250, 220);
      } else if (r2 < 70 && e.bayerAt(ix, iy) > .5) {
        c = mix(c, e.rgb(255, 244, 200), .5);
      }
    } else if (r2 < 24) {
      c = e.rgb(255, 214, 150);
    }
    if (clouds && block != TownTimeBlock.night) {
      final n = e.noise(ix * .045 + 3, iy * .16);
      final band = n > .62 && iy > top + 6 && iy < bottom - 4;
      if (band) {
        final lit = e.noise(ix * .09, iy * .3) > .5;
        c = mix(
          c,
          block == TownTimeBlock.evening
              ? e.rgb(250, 190, 170)
              : e.rgb(255, 255, 255),
          lit ? .75 : .5,
        );
      }
    }
    return c;
  }

  // ---------- the soffit beam ----------

  /// The dark cut-away edge and the soffit beam across the top: y 14..[topY], carrying [signs] (x, y, w, h plaques).
  void soffit(
    List<({double x, double y, double w, double h})> signs, {
    TownRgb wood = const [120, 82, 54],
  }) {
    const bandTop = 14.0;
    final dark = const <num>[26, 20, 34];
    front(0, 216, y0 + 8 * TownRoomKit.pxV, (y0 + 8 * TownRoomKit.pxV) - 0, (
      a,
      h,
      ix,
      iy,
    ) {
      if (iy < 0) return 0;
      if (iy < bandTop - 0) {
        return tone(dark, 1.4 - iy * .06, ix, iy);
      }
      if (iy >= topY) return 0;
      final t = (iy - bandTop) / (topY - bandTop);
      // a plastered beam: lit lower face line, dark upper shadow edge
      var base =
          2.5 + (t < .08 ? -1.2 : 0) + (t > .86 ? -.7 : 0) - (t > .92 ? .4 : 0);
      var c = mottle(wood, base, ix, iy, cell: 4);
      // carpentry: a lighter moulding line and planks' joints
      if (t > .14 && t < .2) c = tone(wood, 3.6, ix, iy);
      if (t > .78 && t < .84) c = tone(wood, 3.4, ix, iy);
      final jx = (ix + 18) % 54;
      if (jx == 0 && t > .2 && t < .78) c = tone(wood, .8, ix, iy);
      for (final s in signs) {
        if (ix >= s.x && ix < s.x + s.w && iy >= s.y && iy < s.y + s.h) {
          final ex = math.min(ix - s.x, s.x + s.w - 1 - ix);
          final ey = math.min(iy - s.y, s.y + s.h - 1 - iy);
          final edge = math.min(ex, ey);
          if (edge < 1) return tone(wood, .5, ix, iy);
          if (edge < 2) return tone(wood, 3.8, ix, iy);
          return mottle(const [58, 40, 32], 2.0, ix, iy, cell: 5, amp: .5);
        }
      }
      return c;
    });
    // the beam's shadow on the walls below it
    wallShade(
      xl.round(),
      topY.round(),
      xr.round() - 1,
      topY.round() + 5,
      .8,
      soft: 5,
    );
    wallShade(0, topY.round(), xl.round() - 1, topY.round() + 5, .7, soft: 5);
    wallShade(xr.round(), topY.round(), 215, topY.round() + 5, .7, soft: 5);
  }

  // ---------- floors ----------

  /// Hardwood planks running towards the camera, converging: boards [pw] px wide at the back wall, [len] times as long.
  int plankFloor(
    double xb,
    double d,
    double m,
    int ix,
    int iy, {
    List<TownRgb> woods = const [
      [176, 120, 76],
      [156, 102, 64],
      [190, 136, 88],
    ],
    double pw = 14,
    double len = 5,
    double xOff = 0,
  }) {
    final col = ((xb - xl + xOff) / pw);
    final ci = col.floor();
    final fx = col - ci;
    final px = fx * pw * m; // screen px from the plank's left joint
    final pxRight = (1 - fx) * pw * m;
    final rd = rowD(pw * len);
    final stag = (ci % 3) * .31;
    final row = d / rd + stag;
    final ri = row.floor();
    final fy = row - ri;
    final rowPx = rd * (y0 - vpY) * m * m;
    final seed = e.hash(ci * 1.0, ri * 1.0);
    final w = woods[((seed * 997).floor()) % woods.length];
    final dim = 1.0 + (e.hash(ci * 3.0, 11) - .5) * .5;
    if (px < .95 || (px < 1.6 && e.bayerAt(ix, iy) > .5)) {
      return tone(w, .4, ix, iy);
    }
    if (pxRight < .6) return tone(w, 1.2, ix, iy);
    if (fy * rowPx < .95) return tone(w, .6, ix, iy);
    // grain: long streaks along the board
    final g = e.noise(xb * .55 + ci * 3.1, d * 55 + ri * 7.3);
    final base = 2.45 * dim + (g - .5) * 1.3 + (fy * rowPx < 2.2 ? -.35 : 0);
    return tone(w, base, ix, iy, .5);
  }

  /// Boards running across the room (constant-depth joints), [bw] px wide at the back wall, ends [len] px apart.
  int boardFloor(
    double xb,
    double d,
    double m,
    int ix,
    int iy, {
    List<TownRgb> woods = const [
      [214, 176, 128],
    ],
    double bw = 9,
    double len = 60,
  }) {
    final rd = rowD(bw, .55);
    final row = d / rd;
    final ri = row.floor();
    final fy = row - ri;
    final rowPx = rd * (y0 - vpY) * m * m;
    final stag = e.hash(ri * 1.0, 3) * len;
    final col = (xb + stag) / len;
    final ci = col.floor();
    final fx = col - ci;
    final w =
        woods[((e.hash(ri * 1.0, ci * 1.0) * 997).floor()) % woods.length];
    if (fy * rowPx < .9) return tone(w, .7, ix, iy, .3);
    if (fx * len * m < .8) return tone(w, .8, ix, iy, .3);
    final g = e.noise(xb * .09 + ri * 5.0, d * 160 + ci * 3.0);
    return tone(
      w,
      2.55 +
          (g - .5) * .9 +
          (fy * rowPx < 2.0 ? -.3 : 0) +
          (fy > .85 ? -.15 : 0),
      ix,
      iy,
      .5,
    );
  }

  /// A checker of two tile colours with grout lines, tiles [tw] px wide at the back wall.
  int checkerFloor(
    double xb,
    double d,
    double m,
    int ix,
    int iy,
    TownRgb a,
    TownRgb b2, {
    double tw = 18,
    TownRgb grout = const [190, 170, 140],
  }) {
    final col = (xb - TownRoomKit.vpX + tw * 50) / tw;
    final ci = col.floor();
    final fx = col - ci;
    final rd = rowD(tw);
    final row = d / rd;
    final ri = row.floor();
    final fy = row - ri;
    final rowPx = rd * (y0 - vpY) * m * m;
    final px = fx * tw * m;
    final pxR = (1 - fx) * tw * m;
    if (px < .9 || pxR < .5 || fy * rowPx < .9) {
      return tone(grout, 1.8, ix, iy, .3);
    }
    final even = (ci + ri) % 2 == 0;
    final c = even ? a : b2;
    final n = e.noise(ix / 2.5, iy / 2.5);
    // a bevel: lit top-left edge
    final bevel = (px < 2.2 || fy * rowPx < 1.9) ? .6 : (pxR < 1.8 ? -.5 : 0);
    return tone(c, 2.45 + (n - .5) * .9 + bevel, ix, iy, .5);
  }

  /// A rug as a mask on the floor: returns null off the rug, else the colour. [cx] centre x at the back wall's scale,
  /// [cd] centre depth fraction, [hw] half width px, [hd] half depth as a depth fraction; round when [round].
  ({double u, double v})? rugAt(
    double xb,
    double d,
    double cx,
    double cd,
    double hw,
    double hd, {
    bool round = false,
  }) {
    final u = (xb - cx) / hw, v = (d - cd) / hd;
    if (round) {
      if (u * u + v * v > 1) return null;
    } else {
      if (u.abs() > 1 || v.abs() > 1) return null;
    }
    return (u: u, v: v);
  }

  // ---------- wall bands ----------

  /// The plaster of a wall at pixel (ix, iy): a mottled, dithered surface of [c] at tone [base].
  int plaster(TownRgb c, double base, int ix, int iy) {
    final n = e.noise(ix / 6.0 + 7, iy / 5.0);
    final fine = e.hash(ix * 1.0, iy * 1.0);
    var t = base + (n - .5) * .3;
    if (fine > .992) t -= .5;
    return tone(c, t, ix, iy, .24);
  }

  /// A vertical "panel" wood dado band in wall coordinates: [hb] height, [a] along; panel width [pw].
  int wainscot(
    TownRgb c,
    double base,
    double a,
    double hb,
    double top,
    int ix,
    int iy,
    double m, {
    double pw = 18,
  }) {
    final fa = (a / pw) - (a / pw).floor();
    final railTop = hb > top - 5 * 1.0;
    if (railTop) {
      // the rail: a lit moulding
      final t = hb - (top - 5);
      return tone(c, t < 1.4 ? 3.9 : (t < 3.6 ? 3.0 : 1.5), ix, iy, .3);
    }
    var t = base;
    final groove =
        fa * pw * m < 1.0 || (fa > .5 - .5 / pw && fa < .5 + .5 / pw && false);
    if (groove) t -= 1.7;
    if (fa * pw * m > 1.0 && fa * pw * m < 2.0) t += .6;
    // the panel's own recessed field
    final inField = hb > 6 && hb < top - 9 && fa > .12 && fa < .88;
    if (inField) {
      final edge = math.min(
        math.min(fa - .12, .88 - fa) * pw * m,
        math.min(hb - 6, top - 9 - hb),
      );
      if (edge < 1.2) {
        t -= 1.0;
      } else {
        t += .15;
      }
    }
    return mottle(c, t, ix, iy, cell: 4, amp: .6);
  }
}

/// A hole in a wall, in the wall's own coordinates (`a` across, `hb` up). `zone` says what a pixel is: outside, the
/// frame, the visible reveal (the inside face of the far jamb), the sill, or the opening's inside.
final class WallOpening {
  const WallOpening({
    this.aScale = 1,
    required this.a0,
    required this.a1,
    required this.h0,
    required this.h1,
    this.arch = false,
    this.frame = 3,
    this.jamb = 0,
    this.reveal = 3,
  });

  final double a0, a1, h0, h1, frame, reveal, aScale;
  final bool arch;

  /// Which jamb shows its inside face: -1 the left one, +1 the right one, 0 none.
  final int jamb;

  static const int outside = 0,
      frameZone = 1,
      revealZone = 2,
      sillZone = 3,
      inside = 4;

  bool _in(double a, double hb, double g) {
    final lo = h0 > 0 ? h0 - g : -1e9;
    final ga = g * aScale;
    if (a < a0 - ga || a > a1 + ga || hb < lo) return false;
    final top = h1 + g;
    if (!arch) return hb <= top;
    final cy = h1 - (a1 - a0) / 2;
    if (hb <= cy) return true;
    final rx = (a1 - a0) / 2 + ga, ry = (a1 - a0) / 2 + g;
    final dx = a - (a0 + a1) / 2, dy = hb - cy;
    return (dx * dx) / (rx * rx) + (dy * dy) / (ry * ry) <= 1;
  }

  int zone(double a, double hb) {
    if (!_in(a, hb, frame)) return outside;
    if (!_in(a, hb, 0)) return frameZone;
    if (jamb < 0 && a < a0 + reveal) return revealZone;
    if (jamb > 0 && a > a1 - reveal) return revealZone;
    if (h0 > 0 && hb < h0 + reveal) return sillZone;
    return inside;
  }
}

extension TownShellFurniture on TownRoomKit {
  /// A wooden table or cabinet standing against a wall as a 3D part: lit top, mid front, dark underside, a plinth.
  void woodBox(
    String part,
    num x0,
    num x1,
    num yFront,
    num hPx,
    num depthPx,
    TownRgb wood, {
    TownRgb? topWood,
    bool drawer = true,
    int doors = 0,
  }) {
    final topC = topWood ?? wood;
    this.part(part, yFront.toDouble(), () {
      box(
        x0,
        x1,
        yFront,
        hPx,
        depthPx,
        (a, h, ix, iy) {
          final w = x1 - x0;
          if (h < 3) return tone(wood, .7, ix, iy, .3);
          if (h > hPx - 2) return tone(topC, 3.8, ix, iy, .3);
          if (h > hPx - 3.2) return tone(wood, 1.0, ix, iy, .3);
          final edge = math.min(a, w - a);
          if (edge < 1.1) return tone(wood, 1.2, ix, iy, .3);
          if (doors > 1) {
            final dw = w / doors;
            final fa = (a % dw);
            if (fa < 1 || fa > dw - 1) return tone(wood, 1.0, ix, iy, .3);
            if ((fa - dw / 2).abs() < 1.6 && (h - hPx * .55).abs() < 3) {
              return tone(const [226, 184, 96], 3.4, ix, iy, .3);
            }
          } else if (drawer && h > hPx * .45 && h < hPx - 4) {
            if ((a - w / 2).abs() < 1.8 && (h - hPx * .72).abs() < 1.2) {
              return tone(const [226, 184, 96], 3.4, ix, iy, .3);
            }
            if (h < hPx * .5) return tone(wood, 1.2, ix, iy, .3);
          }
          return mottle(wood, 2.75, ix, iy, cell: 3.4, amp: .5);
        },
        (a, t, ix, iy) {
          if (t > .9) return tone(topC, 3.6, ix, iy, .3);
          return mottle(topC, 3.2 - t * .3, ix, iy, cell: 3.8, amp: .6);
        },
      );
    });
    shadowOfBox(x0, x1, yFront, depthPx, hPx);
  }
}

extension TownShellDoorways on TownRoomKit {
  /// The wall coordinate `a` of the point of a side wall's foot that is at screen x [x].
  double aAtX(bool left, double x) {
    final m = left
        ? (TownRoomKit.vpX - x) / (TownRoomKit.vpX - xl)
        : (x - TownRoomKit.vpX) / (xr - TownRoomKit.vpX);
    return wallK * (1 - 1 / m);
  }

  /// The picture rectangle a doorway cut into a side wall covers.
  TownDoorway sideDoorway(String id, bool left, WallOpening o) {
    final d0 = o.a0 / wallK, d1 = o.a1 / wallK;
    double xAt(double d) {
      final m = 1 / (1 - d);
      return left
          ? TownRoomKit.vpX - (TownRoomKit.vpX - xl) * m
          : TownRoomKit.vpX + (xr - TownRoomKit.vpX) * m;
    }

    double yAt(double d, double hb) => vpY + (y0 - hb - vpY) / (1 - d);
    final xa = xAt(d0), xb = xAt(d1);
    final top = math.min(yAt(d0, o.h1), yAt(d1, o.h1));
    final bottom = math.max(yAt(d0, 0), yAt(d1, 0));
    final x0 = math.max(0.0, math.min(xa, xb)),
        x1 = math.min(216.0, math.max(xa, xb));
    return TownDoorway(
      id,
      x0.round(),
      math.max(topY, top).round(),
      (x1 - x0).round(),
      (bottom - math.max(topY, top)).round(),
    );
  }
}
