// Painters and colours shared by the room shells.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

const TownRgb sand = [236, 210, 166];

const TownRgb walnut = [112, 72, 48];

const TownRgb walnutHi = [150, 100, 64];

const TownRgb trim = [240, 230, 208];

/// A framed picture: a wood frame, a cream mat and a little painted bust. Returns the colour at ([px], [py]) in the
/// frame's own pixels (0 outside), size [w] x [h]; [skin], [hair], [shirt] colour the bust.
int portrait(
  TownRoomKit k,
  int px,
  int py,
  int w,
  int h,
  int ix,
  int iy,
  TownRgb skin,
  TownRgb hair,
  TownRgb shirt,
  TownRgb bg, {
  bool oval = false,
}) {
  if (px < 0 || py < 0 || px >= w || py >= h) return 0;
  if (oval) {
    final nx = (px + .5 - w / 2) / (w / 2), ny = (py + .5 - h / 2) / (h / 2);
    if (nx * nx + ny * ny > 1) return 0;
  }
  final edge = oval
      ? (() {
          final nx = (px + .5 - w / 2) / (w / 2),
              ny = (py + .5 - h / 2) / (h / 2);
          return (1 - math.sqrt(nx * nx + ny * ny)) * (w / 2);
        })()
      : math.min(math.min(px, w - 1 - px), math.min(py, h - 1 - py)).toDouble();
  if (edge < 1.2) return k.tone(const [96, 62, 40], 1.2, ix, iy, .3);
  if (edge < 2.4) {
    return k.tone(const [190, 140, 80], 3.2 - (px + py) % 2 * .6, ix, iy, .3);
  }
  if (edge < 3.4) return k.tone(const [234, 222, 196], 2.6, ix, iy, .3);
  final cx = w / 2, fy = h * .46;
  final dx = px + .5 - cx, dy = py + .5 - fy;
  final headR = w * .2;
  if (dx * dx / (headR * headR) + dy * dy / ((headR * 1.18) * (headR * 1.18)) <
      1) {
    if (dy < -headR * .45) return k.tone(hair, 2.2, ix, iy, .3);
    return k.tone(skin, 2.7 + (dx < 0 ? .4 : -.1), ix, iy, .4);
  }
  if (dy < -headR * 1.1 &&
      dx * dx + (dy + headR * .2) * (dy + headR * .2) < headR * headR * 1.7) {
    return k.tone(hair, 2.0, ix, iy, .3);
  }
  if (py > h * .62 && dx.abs() < w * .34 - (py - h * .62) * .2) {
    return k.tone(shirt, 2.5, ix, iy, .4);
  }
  return k.tone(bg, 2.4, ix, iy, .4);
}

/// The green patio seen through glass: sky above, a hedge, a wall, flowers, a tile edge.
int patioView(TownRoomKit k, double hb, double hbMax, int ix, int iy) {
  final t = hb / hbMax;
  final e = k.e;
  if (t > .5) {
    k.markGlow(ix, iy);
    return k.skyAt(
      ix,
      iy,
      k.y0 - hbMax - 4,
      k.y0 - hbMax * .4,
      sunX: 150,
      sunY: 70,
    );
  }
  if (t > .3) {
    // hedge with a few light leaves
    final n = e.noise(ix * .55, iy * .9);
    final lit = n > .62 ? 3.4 : (n > .38 ? 2.5 : 1.5);
    if (e.hash(ix * 1.0, iy * 3.0) > .93) {
      return k.tone(const [250, 120, 150], 3, ix, iy, .3);
    }
    return k.tone(const [64, 132, 70], lit, ix, iy, .5);
  }
  if (t > .12) {
    final n = e.noise(ix * .4, iy * .7 + 4);
    if (e.hash(ix * 3.0, iy * 1.0) > .94) {
      return k.tone(const [250, 218, 90], 3.2, ix, iy, .3);
    }
    return k.tone(const [88, 160, 74], n > .5 ? 3.2 : 2.2, ix, iy, .5);
  }
  return k.tone(const [206, 150, 112], 2.4 - (t < .04 ? 1.0 : 0), ix, iy, .4);
}

/// What shows through a doorway to another room: its floor below, its wall above, dark, with a bulb's gleam.
int beyond(
  TownRoomKit k,
  double hb,
  int ix,
  int iy, {
  TownRgb floor = const [150, 98, 64],
  TownRgb wall = const [190, 160, 124],
  double dark = .5,
  bool checker = false,
}) {
  final e = k.e;
  var c = 0;
  if (hb < 16) {
    if (checker) {
      final even = ((ix ~/ 4) + (iy ~/ 3)) % 2 == 0;
      c = k.tone(
        even ? const [226, 140, 100] : const [240, 226, 190],
        2.4,
        ix,
        iy,
        .4,
      );
    } else {
      c = k.tone(floor, 2.0 + e.noise(ix * .4, iy * .8), ix, iy, .4);
    }
  } else if (hb < 22) {
    c = k.tone(const [96, 66, 48], 1.8, ix, iy, .4);
  } else {
    c = k.plaster(wall, 2.2, ix, iy);
  }
  return k.mul(c, dark);
}

/// A woven door mat at the picture's bottom edge, with the street exit's threshold.
void doorMat(TownRoomKit k, double cx, double cy) {
  for (var iy = (cy - 9).round(); iy <= (cy + 9).round(); iy++) {
    for (var ix = (cx - 22).round(); ix <= (cx + 22).round(); ix++) {
      if (iy < 0 || iy >= TownRoomKit.H || ix < 0 || ix >= TownRoomKit.W) {
        continue;
      }
      final i = iy * TownRoomKit.W + ix;
      if (k.e.ground[i] == 0) continue;
      final dx = (ix - cx).abs(), dy = (iy - cy).abs();
      final edge = math.min(22 - dx, 9 - dy);
      const c = [120, 82, 56];
      const stripe = [196, 150, 92];
      k.e.pix[i] = edge < 1
          ? k.tone(const [70, 46, 34], 1.4, ix, iy, .3)
          : edge < 3
          ? k.tone(stripe, 2.6, ix, iy, .3)
          : k.tone(c, 2.0 + ((ix + iy) % 3 == 0 ? .6 : 0), ix, iy, .3);
    }
  }
}

/// Curtain colour at wall x [x] (a pleated hanging): tone swings with the pleats.
int curtain(TownRoomKit k, double x, int ix, int iy, TownRgb c) {
  final pleat = math.sin(x * 1.35) * .9 + math.sin(x * .45 + 1) * .3;
  return k.tone(c, 2.35 + pleat, ix, iy, .45);
}

/// A far view out of a window: sky, a distant hill and roof line.
int outsideView(TownRoomKit k, double hb, double hbTop, int ix, int iy) {
  final e = k.e;
  final t = (hb - 50) / (hbTop - 50);
  final hill = 8 + e.noise(ix * .09, 3) * 10;
  if (hb - 50 < hill) {
    final roof = e.noise(ix * .2 + 9, 1) > .6 && hb - 50 > hill - 6;
    if (roof) return k.tone(const [200, 110, 80], 2.4, ix, iy, .4);
    return k.tone(
      const [74, 128, 78],
      1.8 + e.noise(ix * .5, iy * .7),
      ix,
      iy,
      .5,
    );
  }
  k.markGlow(ix, iy);
  return k.skyAt(
    ix,
    iy,
    k.y0 - hbTop - 2,
    k.y0 - 54,
    sunX: 134,
    sunY: 76 - t * 0,
  );
}

const TownRgb mint = [190, 228, 204];

const TownRgb teal = [64, 152, 144];

const TownRgb shelfWood = [176, 124, 76];

const TownRgb counterWood = [150, 96, 58];

/// The street seen through the shop window: sky, the houses across the road, the pavement.
int streetView(
  TownRoomKit k,
  double hb,
  double hbTop,
  int ix,
  int iy,
  double a,
) {
  final e = k.e;
  if (hb < 44) {
    return k.tone(
      const [190, 184, 170],
      2.3 + e.noise(ix * .3, iy * .6) * .6,
      ix,
      iy,
      .4,
    );
  }
  final houseTop = 72 + e.noise(a * .03, 4) * 14;
  if (hb < houseTop) {
    final bay = ((a / 26).floor());
    final tint = [
      const [236, 168, 140],
      const [244, 214, 132],
      const [160, 206, 196],
    ][bay.abs() % 3];
    final wx = (a % 26);
    final wy = hb - 52;
    if (wx > 6 && wx < 16 && wy > 4 && wy < 14) {
      return k.tone(const [60, 90, 124], 2.0, ix, iy, .4);
    }
    return k.tone(tint, 2.5, ix, iy, .4);
  }
  k.markGlow(ix, iy);
  return k.skyAt(ix, iy, k.y0 - hbTop - 6, k.y0 - 70, sunX: 100, sunY: 120);
}

/// A bare bulb on a cord from the beam at ([cx], [yTop]) down to its glass at [yBulb]; it gives light when lit.
void hangBulb(TownRoomKit k, double cx, double yTop, double yBulb, bool lit) {
  final e = k.e;
  final depth =
      k.depthOf(3.2, k.zOf(k.y0 + 3.2 * TownRoomKit.pxV - yBulb)) + .3;
  void px(int ix, int iy, int c, {bool glow = false}) {
    if (ix < 0 || iy < 0 || ix >= TownRoomKit.W || iy >= TownRoomKit.H) return;
    final i = iy * TownRoomKit.W + ix;
    if (depth <= e.zb[i]) return;
    e.zb[i] = depth;
    e.pix[i] = c;
    k.glow[i] = glow ? 1 : 0;
  }

  for (var iy = yTop.round(); iy < yBulb.round() - 3; iy++) {
    px(cx.round(), iy, k.rgb(const [44, 36, 36]));
  }
  px(cx.round(), (yBulb - 4).round(), k.rgb(const [110, 90, 70]));
  px(cx.round() - 1, (yBulb - 4).round(), k.rgb(const [110, 90, 70]));
  px(cx.round() + 1, (yBulb - 4).round(), k.rgb(const [110, 90, 70]));
  for (var dy = -3; dy <= 3; dy++) {
    for (var dx = -3; dx <= 3; dx++) {
      final q = dx * dx + dy * dy;
      if (q > 10) continue;
      final ix = cx.round() + dx, iy = (yBulb).round() + dy;
      if (lit) {
        px(
          ix,
          iy,
          q > 6 ? k.rgb(const [255, 214, 120]) : k.rgb(const [255, 246, 200]),
          glow: true,
        );
      } else {
        px(
          ix,
          iy,
          q > 6 ? k.rgb(const [150, 144, 128]) : k.rgb(const [214, 210, 196]),
        );
      }
    }
  }
}
