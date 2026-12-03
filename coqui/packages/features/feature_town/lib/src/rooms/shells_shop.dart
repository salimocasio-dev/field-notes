// Shells of the shops.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

void groceryShell(TownRoomKit k) {
  const win = WallOpening(
    a0: 70,
    a1: 215,
    h0: 34,
    h1: 100,
    frame: 6,
    aScale: 4,
    jamb: -1,
    reveal: 40,
  );
  final bulbsLit = k.isEvening || k.isNight;

  int tealTile(double hb, double a, double m, int ix, int iy, double lit) {
    // glazed tile: a grid with a bright cap
    if (hb > 31) {
      return k.tone(
        const [236, 232, 214],
        lit + 1.1 + (hb > 33 ? .3 : -.2),
        ix,
        iy,
        .3,
      );
    }
    final gx = (a / 10) - (a / 10).floor();
    final gy = (hb / 10) - (hb / 10).floor();
    var t = lit + .15;
    if (gx * 10 * m < .9 || gy * 10 < .9) t -= .7;
    return k.mottle(teal, t, ix, iy, cell: 5, amp: .35);
  }

  k.backWall((x, hb, ix, iy) {
    if (hb < 34) return tealTile(hb, x, 1, ix, iy, 2.5);
    if (hb > 117) {
      final t = hb - 117;
      return k.tone(
        const [236, 232, 214],
        t < 2 ? 3.6 : (t < 4.5 ? 2.7 : 1.5),
        ix,
        iy,
        .3,
      );
    }
    // a painted terracotta band high on the wall
    if (hb > 104 && hb < 111) {
      return k.tone(
        const [214, 132, 98],
        2.4 + (hb > 108 ? .5 : -.2),
        ix,
        iy,
        .3,
      );
    }
    return k.plaster(mint, 2.55, ix, iy);
  });

  void side(bool left) {
    k.sideWall(left, (d, hb, m, ix, iy) {
      final a = d * k.wallK;
      final lit = left ? 1.55 : 2.5;
      if (left) {
        final z = win.zone(a, hb);
        if (z != WallOpening.outside) {
          if (z == WallOpening.frameZone) {
            return k.tone(const [244, 238, 220], 2.2, ix, iy, .35);
          }
          if (z == WallOpening.revealZone) {
            return k.tone(const [244, 238, 220], 1.0, ix, iy, .3);
          }
          if (z == WallOpening.sillZone) {
            return k.tone(const [250, 244, 226], 2.9, ix, iy, .3);
          }
          final bar = ((a - 142).abs() < 7 || (hb - 66).abs() < 1.6);
          if (bar) return k.tone(const [244, 238, 220], 1.9, ix, iy, .3);
          var c = streetView(k, hb, 100, ix, iy, a);
          if (((a * .7 + hb) % 40) < 5) {
            c = k.mix(c, k.e.rgb(255, 255, 255), .2);
          }
          return c;
        }
      }
      if (hb > 117) {
        final t = hb - 117;
        return k.tone(
          const [236, 232, 214],
          (t < 2 ? 3.2 : (t < 4.5 ? 2.2 : 1.1)) - (left ? .7 : 0),
          ix,
          iy,
          .3,
        );
      }
      if (hb < 34) return tealTile(hb, a, m, ix, iy, lit);
      return k.plaster(mint, lit, ix, iy);
    });
  }

  side(true);
  side(false);
  k.snapWalls();

  k.floor(
    (xb, d, m, ix, iy) => k.checkerFloor(
      xb,
      d,
      m,
      ix,
      iy,
      const [244, 230, 196],
      const [214, 128, 92],
      tw: 16,
    ),
  );

  // the wall shelving: base cupboard, three planks, two uprights
  k.woodBox(
    'shelves',
    38,
    138,
    184,
    22,
    8,
    shelfWood,
    topWood: const [208, 160, 106],
    doors: 4,
  );
  for (final hb in const [24.0, 52.0, 80.0]) {
    final yb = 181.2 - hb;
    k.part('shelf_plank', 176, () {
      k.box(
        38,
        138,
        yb,
        3,
        6,
        (a, h, ix, iy) => k.tone(shelfWood, h > 1.5 ? 2.3 : 1.0, ix, iy, .3),
        (a, t, ix, iy) => k.mottle(
          const [214, 166, 110],
          3.2 - t * .4,
          ix,
          iy,
          cell: 3,
          amp: .5,
        ),
        zFloor: hb,
      );
    });
    k.wallShade(38, (yb + 1).round(), 138, (yb + 6).round(), .85, soft: 2);
  }
  for (final x in const [36.0, 136.0]) {
    k.part('shelf_post', 176, () {
      k.box(
        x,
        x + 4,
        181.2 - 0,
        98,
        6,
        (a, h, ix, iy) => k.tone(
          shelfWood,
          a < 1.2 ? 3.2 : (a > 2.8 ? 1.0 : 2.1),
          ix,
          iy,
          .3,
        ),
        (a, t, ix, iy) => k.tone(const [214, 166, 110], 3.3, ix, iy, .3),
      );
    });
  }
  // the glass cooler
  k.part('cooler', 200, () {
    k.box(141, 182, 200, 86, 12, (a, h, ix, iy) {
      final w = 41.0;
      final edge = math.min(a, w - a);
      if (h > 80) {
        return k.tone(
          const [255, 246, 214],
          3.6 + (h > 83 ? .3 : 0),
          ix,
          iy,
          .3,
        );
      }
      // the frame: a white cabinet with a thick rim, a split between two glass doors, and two handles
      if (edge < 2.6 || h < 3.5) {
        return k.tone(
          const [240, 244, 238],
          edge < 1 ? 1.2 : (edge < 1.8 ? 3.0 : 2.4),
          ix,
          iy,
          .3,
        );
      }
      if ((a - w / 2).abs() < 1.2) {
        return k.tone(const [226, 232, 228], 2.2, ix, iy, .3);
      }
      if (((a - w / 2).abs() - 3.4).abs() < .7 && (h - 44).abs() < 9) {
        return k.tone(
          const [150, 160, 166],
          (a < w / 2) ? 3.0 : 1.6,
          ix,
          iy,
          .3,
        );
      }
      // the lit inside: pale and bright, with glass shelves
      for (final sh in const [20.0, 46.0, 72.0]) {
        if ((h - sh).abs() < 1.6) {
          return k.tone(const [226, 246, 246], 3.6, ix, iy, .3);
        }
      }
      k.markGlow(ix, iy);
      return k.mottle(
        const [156, 206, 214],
        2.7 + (h / 86) * .7,
        ix,
        iy,
        cell: 3,
        amp: .3,
      );
    }, (a, t, ix, iy) => k.tone(const [236, 240, 232], 3.4, ix, iy, .3));
    // the header light strip gives light
    k.glowRect(143, 111, 180, 114);
  });
  k.shadowOfBox(141, 182, 200, 12, 86);
  // the counter, in front of the clerk's aisle
  k.part('counter', 226, () {
    k.box(
      50,
      152,
      226,
      22,
      10,
      (a, h, ix, iy) {
        const w = 102.0;
        if (h < 3) return k.tone(const [74, 46, 32], 1.2, ix, iy, .3);
        if (h > 19) return k.tone(const [226, 176, 112], 3.8, ix, iy, .3);
        if (h > 17) return k.tone(counterWood, 1.0, ix, iy, .3);
        final pw = w / 5;
        final fa = a % pw;
        if (fa < 1.1 || fa > pw - 1.1) {
          return k.tone(counterWood, .9, ix, iy, .3);
        }
        if (fa > 2.8 && fa < pw - 2.8 && h > 5 && h < 16) {
          final edge = math.min(
            math.min(fa - 2.8, pw - 2.8 - fa),
            math.min(h - 5, 16 - h),
          );
          if (edge < 1.1) return k.tone(counterWood, 1.3, ix, iy, .3);
          if ((fa - pw / 2).abs() < 1 && (h - 10).abs() < 1) {
            return k.tone(const [236, 196, 100], 3.4, ix, iy, .3);
          }
          return k.mottle(counterWood, 2.5, ix, iy, cell: 3, amp: .5);
        }
        return k.mottle(counterWood, 2.3, ix, iy, cell: 3, amp: .5);
      },
      (a, t, ix, iy) {
        if (t > .86) return k.tone(const [236, 190, 126], 3.9, ix, iy, .3);
        return k.mottle(
          const [226, 176, 112],
          3.3 - t * .3,
          ix,
          iy,
          cell: 4,
          amp: .5,
        );
      },
    );
  });
  k.shadowOfBox(50, 152, 226, 10, 22);
  // two produce crates
  for (final yf in const [254.0, 286.0]) {
    k.part('crate', yf, () {
      k.box(
        22,
        98,
        yf,
        13,
        15,
        (a, h, ix, iy) {
          final slat = (h / 4.3) - (h / 4.3).floor();
          if (slat * 4.3 < .9) {
            return k.tone(const [88, 56, 36], 1.0, ix, iy, .3);
          }
          if (a < 1.8 || a > 74) {
            return k.tone(const [190, 138, 86], 2.7, ix, iy, .3);
          }
          return k.mottle(const [200, 150, 94], 2.5, ix, iy, cell: 3, amp: .6);
        },
        (a, t, ix, iy) {
          if (t < .1 || t > .92 || a < 2 || a > 74) {
            return k.tone(const [200, 150, 94], 3.2, ix, iy, .3);
          }
          return k.mottle(const [120, 86, 60], 1.7, ix, iy, cell: 3, amp: .5);
        },
      );
    });
    k.shadowOfBox(22, 98, yf, 15, 13, r: .4);
  }
  // the hanging bulbs
  for (final x in const [76.0, 118.0, 160.0]) {
    hangBulb(k, x, 52, 66, bulbsLit);
  }
  k.doorways.add(const TownDoorway('door_to_town_map', 84, 346, 48, 38));
  k.chevron(108, 336, 2);
  doorMat(k, 108, 372);
  k.soffit(const [(x: 44, y: 22, w: 128, h: 24)]);
  k.voidFill(const [26, 20, 34]);
}

/// The window light on the colmado's floor by day; warm bulb pools at dusk and night.
void groceryLights(TownRoomKit k) {
  bool bars(double s, double t) =>
      (s - .5).abs() < .03 || ((t * 2.4) % 1).abs() < .05 && t > .1;
  final dayDx = switch (k.block) {
    TownTimeBlock.morning => 64.0,
    TownTimeBlock.midday => 30.0,
    _ => 52.0,
  };
  if (k.isDay) {
    k.sunPatch(22, 52, 236, dayDx, 70, bars, strength: .85);
  }
  if (k.isEvening || k.isNight) {
    for (final x in const [76.0, 118.0, 160.0]) {
      k.pool(
        x,
        186,
        44,
        const [255, 206, 130],
        squash: .55,
        strength: k.isNight ? 1.0 : .85,
      );
    }
    k.pool(160, 160, 28, const [160, 220, 210], squash: .9, strength: .3);
  }
}

/// The cooler's glass over its goods, and its reflections: drawn after the sprites inside it.
void groceryGlass(TownRoomKit k) {
  final e = k.e;
  for (var iy = 118; iy < 198; iy++) {
    for (var ix = 144; ix < 180; ix++) {
      final i = iy * TownRoomKit.W + ix;
      if (e.zb[i] < -1e8) continue;
      final c = e.pix[i];
      final streak = ((ix - 144) * 1.0 + (iy - 118) * .8) % 22 < 3.5;
      final mixk = streak ? .3 : .12;
      e.pix[i] = e.rgb(
        (c & 255) * (1 - mixk) + 190 * mixk,
        (c >> 8 & 255) * (1 - mixk) + 236 * mixk,
        (c >> 16 & 255) * (1 - mixk) + 244 * mixk,
      );
    }
  }
}

// ---------------------------------------------------------------------------------------------------------------
// La plaza
