// Shells of the open-air places.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/outdoor_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

/// A house window with shutters at wall x [ax] across, [ah] up: returns 0 outside it. [lit] windows give light.
int houseWindow(
  TownRoomKit k,
  double a,
  double h,
  int ix,
  int iy,
  double x0,
  double x1,
  double h0,
  double h1,
  TownRgb shutter, {
  bool lit = false,
  bool arched = false,
}) {
  final e = k.e;
  const sh = 5.0;
  if (a < x0 - sh || a > x1 + sh || h < h0 - 2 || h > h1 + 2) return 0;
  if (a < x0 - 1 || a > x1 + 1) {
    // the shutters: slatted
    if (h < h0 - 1 || h > h1 + 1) return 0;
    final slat = (h / 2.6) - (h / 2.6).floor();
    return k.tone(shutter, slat < .35 ? 1.6 : 2.7, ix, iy, .3);
  }
  if (h < h0 - 1 || h > h1 + 1 || a < x0 || a > x1) {
    return k.tone(const [244, 238, 220], 2.8, ix, iy, .3);
  }
  if (arched &&
      h > h1 - (x1 - x0) / 2 &&
      math.pow((a - (x0 + x1) / 2) / ((x1 - x0) / 2), 2) +
              math.pow((h - (h1 - (x1 - x0) / 2)) / ((x1 - x0) / 2), 2) >
          1) {
    return k.tone(const [244, 238, 220], 2.8, ix, iy, .3);
  }
  if (lit) {
    k.markGlow(ix, iy);
    final bar =
        (a - (x0 + x1) / 2).abs() < .6 || (h - (h0 + h1) / 2).abs() < .6;
    return bar
        ? k.rgb(const [186, 120, 60])
        : k.tone(
            const [255, 214, 130],
            3.6 + e.noise(ix * .5, iy * .5) * .3,
            ix,
            iy,
            .3,
          );
  }
  final bar = (a - (x0 + x1) / 2).abs() < .6 || (h - (h0 + h1) / 2).abs() < .6;
  if (bar) return k.tone(const [244, 238, 220], 2.4, ix, iy, .3);
  var c = k.tone(
    const [70, 100, 130],
    2.0 + (h - h0) / (h1 - h0) * .8,
    ix,
    iy,
    .4,
  );
  if (((a + h) % 9) < 2) c = k.mix(c, k.e.rgb(220, 240, 255), .3);
  return c;
}

/// One house front across the back: wall colour, its two storeys' openings, cornice, balcony and tile roof.
int houseAt(
  TownRoomKit k,
  int kind,
  double x0,
  double x1,
  double hTop,
  TownRgb wall,
  double a,
  double h,
  int ix,
  int iy,
) {
  final e = k.e;
  final w = x1 - x0;
  final lx = a - x0;
  final cx = (x0 + x1) / 2;
  final roofH = 15.0;
  final lampLit = k.block == TownTimeBlock.night
      ? .7
      : (k.block == TownTimeBlock.evening ? .4 : 0.0);
  bool lit(int n) => e.hash(x0 + n, 5) < lampLit;
  if (h >= hTop) {
    // the hip roof: tiles in rows, narrowing as it rises
    final rh = h - hTop;
    if (rh > roofH) return 0;
    final inset = rh * .75;
    if (lx < inset || lx > w - inset) return 0;
    final row = (rh / 3.2) - (rh / 3.2).floor();
    final col =
        ((lx + ((rh / 3.2).floor() % 2) * 2.5) / 5) -
        ((lx + ((rh / 3.2).floor() % 2) * 2.5) / 5).floor();
    var t = 2.7 - rh * .03;
    if (row < .28) t -= 1.1;
    if (col < .12) t -= .5;
    return k.tone(const [206, 108, 74], t, ix, iy, .4);
  }
  if (h > hTop - 4) {
    // the cornice
    final t = hTop - h;
    return k.tone(
      const [244, 232, 206],
      t < 1.2 ? 3.8 : (t < 2.4 ? 2.6 : 1.3),
      ix,
      iy,
      .3,
    );
  }
  var base = 2.6;
  switch (kind) {
    case 0:
      // ground floor: door and window; upper floor: balcony with a railing
      if (h > 4 && h < 40) {
        final d = houseWindow(k, a, h, ix, iy, x0 + 8, x0 + 18, 14, 34, const [
          74,
          140,
          120,
        ], lit: lit(1));
        if (d != 0) return d;
        if (lx > w - 20 && lx < w - 6 && h < 36) {
          final dd = math.min(lx - (w - 20), (w - 6) - lx);
          if (dd < 1.5 || h > 34) {
            return k.tone(const [244, 238, 220], 2.6, ix, iy, .3);
          }
          return k.tone(
            const [120, 76, 52],
            2.2 + (lx % 4 < 1 ? -.4 : 0),
            ix,
            iy,
            .4,
          );
        }
      }
      if (h > 46 && h < 66) {
        // a balcony door and railing
        if (lx > w / 2 - 7 && lx < w / 2 + 7) {
          final d = houseWindow(k, a, h, ix, iy, cx - 5, cx + 5, 46, 64, const [
            74,
            140,
            120,
          ], lit: lit(2));
          if (d != 0) return d;
        }
      }
      if (h > 38 && h < 46 && lx > 4 && lx < w - 4) {
        if (h < 40) return k.tone(const [120, 76, 52], 1.6, ix, iy, .3);
        if (lx.floor() % 4 == 0 || h > 44) {
          return k.tone(const [244, 238, 220], 2.8, ix, iy, .3);
        }
        return 0 == 1 ? 0 : k.tone(wall, 1.2, ix, iy, .3);
      }
    case 1:
      // an arcade on the ground floor
      if (h < 30) {
        final pw = w / 3;
        final fa = lx % pw;
        final ai = lx ~/ pw;
        final dx = fa - pw / 2, ry = pw * .36;
        final archTop = 18 + math.sqrt(math.max(0, ry * ry - dx * dx));
        if (dx.abs() < ry && h < archTop && h > 0) {
          final edge = math.min(ry - dx.abs(), archTop - h);
          if (edge < 1.8) return k.tone(const [244, 232, 206], 3.0, ix, iy, .3);
          // the shaded shop inside
          if (h < 4) return k.tone(const [120, 96, 84], 1.2, ix, iy, .3);
          if (lit(ai + 7) && lampLit > 0) {
            k.markGlow(ix, iy);
            return k.tone(const [255, 200, 120], 3.0 - h * .03, ix, iy, .3);
          }
          return k.tone(const [64, 52, 56], 1.6 + h * .02, ix, iy, .4);
        }
        if (dx.abs() >= ry - 1 && dx.abs() < ry + 3 && h < 24) {
          return k.tone(
            const [244, 232, 206],
            2.9 - (dx > 0 ? .8 : 0),
            ix,
            iy,
            .3,
          );
        }
      }
      for (var n = 0; n < 3; n++) {
        final wx = x0 + (n + .5) * w / 3;
        if (h > 40 && h < 64) {
          final d = houseWindow(k, a, h, ix, iy, wx - 4, wx + 4, 42, 62, const [
            64,
            126,
            90,
          ], lit: lit(n + 3));
          if (d != 0) return d;
        }
      }
    case 2:
      // a big double door with a fan-light, and two tall windows
      if (lx > w / 2 - 12 && lx < w / 2 + 12 && h < 38) {
        final dx = (lx - w / 2).abs();
        if (dx > 10.5 || h > 36) {
          return k.tone(const [244, 238, 220], 2.8, ix, iy, .3);
        }
        if (h > 28) {
          // the fan-light
          return lit(9) && lampLit > 0
              ? (() {
                  k.markGlow(ix, iy);
                  return k.rgb(const [255, 212, 130]);
                })()
              : k.tone(
                  const [96, 128, 150],
                  2.2 + (lx % 3 < 1 ? .6 : 0),
                  ix,
                  iy,
                  .4,
                );
        }
        if (dx < .7) return k.tone(const [60, 40, 30], 1.0, ix, iy, .3);
        final panel = (h > 5 && h < 25 && dx > 2 && dx < 9.5) ? .4 : -.2;
        return k.tone(const [86, 128, 164], 2.2 + panel, ix, iy, .4);
      }
      for (final off in const [-.34, .34]) {
        final wx = cx + w * off;
        final d = houseWindow(
          k,
          a,
          h,
          ix,
          iy,
          wx - 4,
          wx + 4,
          12,
          40,
          const [220, 190, 120],
          lit: lit(off > 0 ? 4 : 3),
          arched: true,
        );
        if (d != 0) return d;
      }
      if (h > 46 && h < 60 && lx > 6 && lx < w - 6 && ((lx - 6) % 12) < 8) {
        final d = houseWindow(
          k,
          a,
          h,
          ix,
          iy,
          x0 + 6 + (lx - 6) ~/ 12 * 12 + 1,
          x0 + 6 + (lx - 6) ~/ 12 * 12 + 7,
          48,
          58,
          const [220, 190, 120],
          lit: lit(5),
        );
        if (d != 0) return d;
      }
      base = 2.7;
    default:
      for (var n = 0; n < 2; n++) {
        final wx = x0 + (n + .5) * w / 2;
        for (final hy in const [(10.0, 32.0), (44.0, 66.0)]) {
          final d = houseWindow(
            k,
            a,
            h,
            ix,
            iy,
            wx - 4.5,
            wx + 4.5,
            hy.$1,
            hy.$2,
            const [150, 90, 70],
            lit: lit(n * 2 + (hy.$1 > 20 ? 1 : 0) + 11),
          );
          if (d != 0) return d;
        }
      }
      if (h > 30 && h < 34 && lx > 3 && lx < w - 3) {
        return k.tone(const [60, 56, 64], 1.8, ix, iy, .3);
      }
  }
  // stucco, with a lighter band at the foot and the sun on its top
  var t = base + (h > hTop - 14 ? .1 : 0) - (h < 6 ? .5 : 0);
  if (h < 2) t -= .6;
  final n = e.noise(ix / 4.0 + x0, iy / 3.5);
  return k.tone(wall, t + (n - .5) * .5, ix, iy, .36);
}

/// The five house fronts of the plaza's back row: kind, x0, x1, height, wall colour.
const List<(int, double, double, double, List<int>)> kSquareHouses = [
  (0, 0.0, 52.0, 74.0, [232, 144, 112]),
  (1, 52.0, 102.0, 88.0, [246, 212, 124]),
  (2, 102.0, 152.0, 66.0, [156, 200, 218]),
  (3, 152.0, 202.0, 80.0, [240, 172, 172]),
  (0, 202.0, 252.0, 70.0, [180, 214, 170]),
];

void squareShell(TownRoomKit k) {
  final e = k.e;
  // the sky and the far hills fill what nothing covers, after the houses
  const houses = kSquareHouses;
  // the houses' base is at the back line; fastest as one front plane across the picture
  k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
    for (final hs in houses) {
      if (a >= hs.$2 && a < hs.$3) {
        return houseAt(k, hs.$1, hs.$2, hs.$3, hs.$4, hs.$5, a, h, ix, iy);
      }
    }
    return 0;
  });
  for (final hs in houses) {
    k.wallShade(hs.$2.round(), 0, hs.$2.round() + 1, 0, 0);
  }
  k.snapWalls();
  // the paving: sandstone tiles, terracotta rings round the fountain, a curb and the road at the bottom
  const stoneA = [236, 220, 184],
      stoneB = [226, 206, 168],
      clay = [206, 128, 92];
  const cx = 108.0, cdp = .0238;
  k.floor(
    (xb, d, m, ix, iy) {
      if (iy > 360) {
        // the road
        if (iy < 363) return k.tone(const [190, 182, 168], 2.6, ix, iy, .3);
        if (iy < 365) return k.tone(const [120, 112, 108], 1.2, ix, iy, .3);
        final dash = (iy > 372 && iy < 375 && ((ix ~/ 14) % 2 == 0));
        return dash
            ? k.tone(const [240, 206, 96], 3.0, ix, iy, .3)
            : k.mottle(const [96, 96, 108], 1.8, ix, iy, cell: 3, amp: .6);
      }
      final gx = xb - cx;
      final gy = (d - cdp) * k.wallK;
      final r = math.sqrt(gx * gx + gy * gy);
      final ang = math.atan2(gy, gx);
      if (r < 120) {
        if (r > 50 && r < 55) {
          return k.tone(clay, 2.6 - (r < 51.2 ? .9 : 0), ix, iy, .3);
        }
        if (r > 55 && r < 57) return k.tone(stoneA, 3.3, ix, iy, .3);
        if (r >= 57 && r < 86) {
          // radial joints in sandstone wedges
          final seg = ang / (math.pi / 12);
          final f = seg - seg.floor();
          if (f * r * math.pi / 12 * m < .9) {
            return k.tone(stoneB, 1.2, ix, iy, .3);
          }
          return k.mottle(
            ((seg.floor() + (r ~/ 14)) % 2 == 0) ? stoneA : stoneB,
            2.6,
            ix,
            iy,
            cell: 4,
            amp: .5,
          );
        }
        if (r > 86 && r < 92) {
          return k.tone(clay, 2.4 - (r < 87.4 ? .9 : 0), ix, iy, .3);
        }
        if (r > 92 && r < 94) return k.tone(stoneA, 3.2, ix, iy, .3);
      }
      // plain tiles between
      final tw = 18.0;
      final col = (xb + tw * 40) / tw;
      final ci = col.floor();
      final fx = col - ci;
      final rd = k.rowD(tw);
      final row = d / rd;
      final ri = row.floor();
      final fy = row - ri;
      final rowPx = rd * (k.y0 - k.vpY) * m * m;
      if (fx * tw * m < .9 || fy * rowPx < .9) {
        return k.tone(stoneB, 1.4, ix, iy, .3);
      }
      final even = (ci + ri) % 2 == 0;
      return k.mottle(even ? stoneA : stoneB, 2.55, ix, iy, cell: 4, amp: .5);
    },
    wide: true,
    fromY: k.y0,
  );
  // low stone planters along the back line, with shrubs
  for (final x in const [6.0, 62.0, 130.0]) {
    k.part('planter', 160, () {
      k.box(
        x,
        x + 34,
        160,
        9,
        8,
        (a, h, ix, iy) => h > 7
            ? k.tone(const [226, 214, 190], 3.7, ix, iy, .3)
            : k.mottle(const [196, 180, 150], 2.4, ix, iy, cell: 3, amp: .6),
        (a, t, ix, iy) =>
            k.mottle(const [96, 64, 44], 1.8, ix, iy, cell: 3, amp: .5),
      );
      for (var n = 0; n < 4; n++) {
        final w = k.wp(k.uAt(x + 5 + n * 8.0), k.vAt(156), k.zOf(9 + 4));
        e.sphere(w[0], w[1], w[2], .42, const [78, 142, 70], 'rough');
      }
    });
    k.shadowOfBox(x, x + 34, 160, 8, 9, r: .4);
  }
  k.doorways.add(const TownDoorway('exit_to_town_map', 70, 348, 76, 36));
  k.chevron(108, 340, 2);
  // the hanging sign at the top: two ropes and a plank
  for (var iy = 0; iy < 24; iy++) {
    for (final x in const [70, 146]) {
      e.pix[iy * TownRoomKit.W + x] = k.rgb(const [86, 66, 50]);
      e.zb[iy * TownRoomKit.W + x] = 40;
    }
  }
  k.front(64, 152, 24 + 120, 120, (a, h, ix, iy) {
    if (iy < 24 || iy >= 46) return 0;
    final edge = math.min(
      math.min(ix - 64, 151 - ix),
      math.min(iy - 24, 45 - iy),
    );
    if (edge < 1) return k.tone(const [60, 40, 30], 1.0, ix, iy, .3);
    if (edge < 2) return k.tone(const [196, 144, 84], 3.4, ix, iy, .3);
    return k.mottle(const [92, 62, 44], 2.0, ix, iy, cell: 5, amp: .5);
  });
  // a notice board on two posts, where the week's notice hangs
  k.part('noticeboard', 258, () {
    k.box(8, 34, 258, 40, 5, (a, h, ix, iy) {
      if (h < 14) {
        return a < 3 || a > 22
            ? k.tone(const [92, 64, 44], 1.8, ix, iy, .3)
            : 0;
      }
      final edge = a < 1.5 || a > 24.5 || h > 38.5 || h < 15.5;
      if (edge) {
        return k.tone(const [150, 100, 64], h > 38 ? 3.4 : 2.0, ix, iy, .3);
      }
      // a cork board with a paper calendar pinned on it: a header band and a grid of days
      if (a > 3.5 && a < 22.5 && h > 17.5 && h < 37) {
        if (h > 33) return k.tone(const [70, 140, 150], 2.6, ix, iy, .3);
        final gx = (a - 3.5) % 3.2, gy = (h - 17.5) % 2.6;
        if (gx < .8 || gy < .7) {
          return k.tone(const [150, 140, 120], 2.0, ix, iy, .3);
        }
        final day = ((a - 3.5) ~/ 3.2) + 6 * ((h - 17.5) ~/ 2.6);
        if (day % 7 == 3) return k.tone(const [240, 170, 70], 3.0, ix, iy, .3);
        return k.tone(const [246, 240, 222], 3.4, ix, iy, .3);
      }
      return k.mottle(const [206, 164, 112], 2.6, ix, iy, cell: 3, amp: .4);
    }, (a, t, ix, iy) => k.tone(const [176, 124, 76], 3.2, ix, iy, .3));
  });
  fillSkyAndHills(k, hillBase: 92, sunX: 150, sunY: 36);
  paintCloud(k, 28, 38);
}

/// The street lamp's head glows at dusk and at night: a halo and a bright lantern, drawn after the sprites.
void squareOverlay(TownRoomKit k) {
  if (!(k.isEvening || k.isNight)) return;
  const cx = 188.0, cy = 96.0;
  final e = k.e;
  for (var iy = (cy - 16).round(); iy <= (cy + 16).round(); iy++) {
    for (var ix = (cx - 16).round(); ix <= (cx + 16).round(); ix++) {
      final i = iy * TownRoomKit.W + ix;
      final r = math.sqrt(
        (ix + .5 - cx) * (ix + .5 - cx) + (iy + .5 - cy) * (iy + .5 - cy),
      );
      if (r > 15) continue;
      final f = (1 - r / 15);
      if (r < 4.5 && (e.pix[i] != 0)) {
        e.pix[i] = k.rgb(const [255, 238, 168]);
        k.glow[i] = 1;
        continue;
      }
      if (f * 1.1 < e.bayerAt(ix, iy) * .8) continue;
      final c = e.pix[i];
      e.pix[i] = e.rgb(
        (c & 255) * .7 + 255 * .3 * f * 1.6,
        (c >> 8 & 255) * .7 + 206 * .3 * f * 1.6,
        (c >> 16 & 255) * .7 + 120 * .3 * f * 1.6,
      );
      k.glow[i] = 1;
    }
  }
}

void squareLights(TownRoomKit k) {
  if (k.isEvening || k.isNight) {
    const lampX = 186.0;
    k.pool(
      lampX - 10,
      190,
      64,
      const [255, 204, 128],
      squash: .6,
      strength: k.isNight ? 1.15 : .8,
      onFloorOnly: true,
    );
    k.pool(
      30,
      190,
      30,
      const [255, 204, 128],
      squash: .5,
      strength: .5,
      onFloorOnly: true,
    );
  }
}
