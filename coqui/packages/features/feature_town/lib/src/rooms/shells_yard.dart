// Shells of the open-air places around a home: the porch, the patio and the apartment's doorstep.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/outdoor_common.dart';
import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

/// Louvred shutter slats at height [h]: the colour [c] in light and dark bands.
int _shutter(TownRoomKit k, double h, int ix, int iy, TownRgb c) {
  final slat = (h / 2.8) - (h / 2.8).floor();
  return k.tone(c, slat < .35 ? 1.5 : 2.7, ix, iy, .3);
}

int _glassPane(
  TownRoomKit k,
  double a,
  double h,
  int ix,
  int iy,
  double x0,
  double x1,
  double h0,
  double h1, {
  bool lit = false,
}) {
  final bar = (a - (x0 + x1) / 2).abs() < .8 || (h - (h0 + h1) / 2).abs() < .8;
  if (bar) return k.tone(const [244, 238, 220], 2.6, ix, iy, .3);
  if (lit) {
    k.markGlow(ix, iy);
    return k.tone(const [255, 214, 130], 3.5, ix, iy, .3);
  }
  var c = k.tone(
    const [70, 104, 134],
    2.0 + (h - h0) / (h1 - h0) * .8,
    ix,
    iy,
    .4,
  );
  if (((a + h) % 9) < 2) c = k.mix(c, k.e.rgb(220, 240, 255), .3);
  return c;
}

// ------------------------------------------------------------------------------------------------ the porch

void frontShell(TownRoomKit k) {
  final e = k.e;
  final lit = k.isNight || k.isEvening;
  const wall = [240, 176, 140];
  k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
    if (a < 20 || a > 196 || iy < 52) {
      // the garden beyond the porch: a hedge along the ground
      if (h < 24 && (a < 20 || a > 196)) {
        final n = e.noise(ix * .5, iy * .8);
        return k.tone(const [64, 128, 66], 1.6 + n * 1.6, ix, iy, .5);
      }
      return 0;
    }
    final lx = a - 20;
    // the recessed front door
    if (a > 82 && a < 134 && h < 84) {
      final rl = a - 82, rr = 134 - a;
      if (h > 80) return k.tone(const [246, 232, 206], 3.0, ix, iy, .3);
      if (rl < 4) return k.tone(wall, 1.0, ix, iy, .3);
      if (rr < 4) return k.tone(wall, 1.4, ix, iy, .3);
      if (a > 90 && a < 126 && h < 76) {
        final dl = math.min(a - 90, 126 - a);
        if (dl < 1.4 || h > 74) {
          return k.tone(const [236, 214, 170], 2.8, ix, iy, .3);
        }
        if (h > 60) {
          // the fan-light
          if (lit) {
            k.markGlow(ix, iy);
            return k.tone(const [255, 214, 130], 3.5, ix, iy, .3);
          }
          return k.tone(
            const [96, 130, 154],
            2.2 + (a % 5 < 1 ? .6 : 0),
            ix,
            iy,
            .4,
          );
        }
        if ((a - 108).abs() < .7) {
          return k.tone(const [70, 44, 30], 1.0, ix, iy, .3);
        }
        final panel = ((h > 8 && h < 52) && ((a - 108).abs() > 3 && dl > 4))
            ? .35
            : -.15;
        if ((a - 120).abs() < 1.3 && (h - 34).abs() < 1.3) {
          return k.tone(const [236, 196, 100], 3.4, ix, iy, .3);
        }
        return k.mottle(
          const [130, 84, 52],
          2.3 + panel,
          ix,
          iy,
          cell: 3,
          amp: .5,
        );
      }
      return k.tone(wall, 1.2, ix, iy, .3);
    }
    // shuttered windows
    for (final wx in const [(28.0, 58.0), (158.0, 188.0)]) {
      if (a > wx.$1 && a < wx.$2 && h > 24 && h < 80) {
        if (a < wx.$1 + 8 || a > wx.$2 - 8) {
          return _shutter(k, h, ix, iy, const [74, 140, 120]);
        }
        if (h < 27 || h > 77) {
          return k.tone(const [246, 238, 216], 2.7, ix, iy, .3);
        }
        return _glassPane(
          k,
          a,
          h,
          ix,
          iy,
          wx.$1 + 8,
          wx.$2 - 8,
          27,
          77,
          lit: lit,
        );
      }
    }
    if (h < 8) {
      return k.tone(
        const [168, 90, 66],
        2.0 + (lx % 8 < 1 ? -.6 : 0),
        ix,
        iy,
        .3,
      );
    }
    if (h < 10) return k.tone(const [230, 200, 170], 3.0, ix, iy, .3);
    final n = e.noise(ix / 4.0, iy / 3.5);
    return k.tone(wall, 2.5 + (n - .5) * .5, ix, iy, .34);
  });
  k.snapWalls();
  const tileA = [222, 152, 112], tileB = [206, 134, 98];
  k.floor((xb, d, m, ix, iy) {
    if (iy >= 326) {
      // steps down to the street
      if (iy < 370) {
        final r = (iy - 326) % 14;
        if (r < 4) return k.tone(const [150, 140, 128], 1.6, ix, iy, .3);
        return k.mottle(
          const [214, 204, 186],
          3.0 - (r > 11 ? .5 : 0),
          ix,
          iy,
          cell: 4,
          amp: .4,
        );
      }
      final road = curbAndRoad(k, ix, iy, 376);
      return road != 0
          ? road
          : k.mottle(const [196, 188, 172], 2.5, ix, iy, cell: 4, amp: .4);
    }
    if (xb < 22 || xb > 194) return grassAt(k, ix, iy);
    return k.checkerFloor(
      xb,
      d,
      m,
      ix,
      iy,
      tileA,
      tileB,
      tw: 12,
      grout: const [150, 100, 78],
    );
  }, wide: true);
  // two square porch pillars
  for (final x in const [22.0, 184.0]) {
    k.part('pillar', 264, () {
      k.box(x, x + 11, 264, 212, 8, (a, h, ix, iy) {
        if (h < 8) {
          return k.tone(const [140, 120, 100], a < 2 ? 2.4 : 1.4, ix, iy, .3);
        }
        if (h > 202) return k.tone(const [246, 232, 206], 3.0, ix, iy, .3);
        return k.mottle(
          const [240, 226, 196],
          a < 2.5 ? 3.2 : (a > 8 ? 1.6 : 2.6),
          ix,
          iy,
          cell: 4,
          amp: .4,
        );
      }, (a, t, ix, iy) => k.tone(const [246, 232, 206], 3.4, ix, iy, .3));
    });
    k.shadowOfBox(x, x + 11, 264, 8, 212, r: .5);
  }
  k.doorways.addAll([
    const TownDoorway('door_to_living', 88, 100, 40, 76),
    const TownDoorway('exit_to_town_map', 76, 352, 64, 32),
  ]);
  k.chevron(108, 196, 0, doorwayId: 'door_to_living');
  k.chevron(108, 362, 2, doorwayId: 'exit_to_town_map');
  k.soffit(const [], wood: const [150, 100, 64]);
  hangBulb(k, 108, 52, 72, lit);
  k.voidFill(const [30, 40, 30]);
  fillSkyAndHills(k, hillBase: 62);
}

void frontLights(TownRoomKit k) {
  if (k.isEvening || k.isNight) {
    k.pool(
      108,
      200,
      52,
      const [255, 206, 128],
      squash: .7,
      strength: k.isNight ? 1.15 : .9,
    );
  }
  if (k.block == TownTimeBlock.morning) {
    k.sunPatch(40, 80, 190, 90, 50, (s, t) => false, strength: .35);
  }
}

// ------------------------------------------------------------------------------------------------ the patio

void patioShell(TownRoomKit k) {
  final e = k.e;
  final lit = k.isNight || k.isEvening;
  const wall = [244, 226, 190];
  k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
    if (a < 150) {
      // the house wall with its open door and a tile roof edge
      if (h > 112) {
        final t = h - 112;
        if (t > 14) return 0;
        final row = (t / 3.2) - (t / 3.2).floor();
        return k.tone(
          const [206, 108, 74],
          2.6 - (row < .28 ? 1.0 : 0),
          ix,
          iy,
          .4,
        );
      }
      if (h > 108) return k.tone(const [244, 232, 206], 3.2, ix, iy, .3);
      if (a > 16 && a < 52 && h < 74) {
        final dl = math.min(a - 16, 52 - a);
        if (dl < 3 || h > 70) {
          return k.tone(const [246, 238, 216], 2.8, ix, iy, .3);
        }
        // the open door: warm dark inside, a bit of floor
        if (h < 10) return k.tone(const [150, 96, 62], 1.8, ix, iy, .4);
        if (lit) k.markGlow(ix, iy);
        return k.tone(
          const [96, 66, 48],
          lit ? 3.2 : 1.6 + (h / 70),
          ix,
          iy,
          .4,
        );
      }
      if (a > 99 && a < 139 && h > 38 && h < 90) {
        if (a < 107 || a > 131) {
          return _shutter(k, h, ix, iy, const [74, 140, 120]);
        }
        return _glassPane(k, a, h, ix, iy, 107, 131, 40, 88, lit: lit);
      }
      if (h < 7) return k.tone(const [168, 150, 128], 2.0, ix, iy, .3);
      final n = e.noise(ix / 4.0, iy / 3.5);
      return k.tone(wall, 2.5 + (n - .5) * .5, ix, iy, .34);
    }
    // the garden wall of stone and a hedge behind it
    if (h < 34) {
      final row = (h / 7).floor();
      final off = (row % 2) * 9;
      final bx = ((a + off) % 18);
      if (bx < .9 || (h % 7) < .9) {
        return k.tone(const [120, 112, 100], 1.4, ix, iy, .3);
      }
      return k.mottle(
        const [196, 188, 170],
        2.5 + (e.hash(((a + off) / 18).floor() * 1.0, row * 1.0) - .5) * .8,
        ix,
        iy,
        cell: 3,
        amp: .5,
      );
    }
    if (h < 40) return k.tone(const [226, 220, 204], 3.2, ix, iy, .3);
    if (h < 66) {
      final n = e.noise(ix * .5, iy * .8);
      if (e.hash(ix * 3.0, iy * 1.0) > .94) {
        return k.tone(const [250, 140, 160], 3, ix, iy, .3);
      }
      return k.tone(const [64, 132, 70], 1.6 + n * 1.8, ix, iy, .5);
    }
    return 0;
  });
  k.snapWalls();
  k.floor((xb, d, m, ix, iy) {
    if (xb < 20 || xb > 198) return grassAt(k, ix, iy);
    final road = curbAndRoad(k, ix, iy, 362);
    if (road != 0) return road;
    return pavingAt(
      k,
      xb,
      d,
      m,
      ix,
      iy,
      const [214, 138, 100],
      const [198, 120, 86],
      tw: 16,
    );
  }, wide: true);
  k.doorways.add(const TownDoorway('door_to_living', 84, 346, 48, 38));
  k.chevron(108, 336, 2, doorwayId: 'door_to_living');
  fillSkyAndHills(k, hillBase: 86, sunX: 150, sunY: 36);
}

void patioLights(TownRoomKit k) {
  if (k.isEvening || k.isNight) {
    k.pool(
      52,
      190,
      36,
      const [255, 206, 130],
      squash: .6,
      strength: .8,
      onFloorOnly: true,
    );
  }
}

// ------------------------------------------------------------------------------------------------ the doorstep

void doorstepShell(TownRoomKit k) {
  final e = k.e;
  final lit = k.isNight || k.isEvening;
  const wall = [240, 216, 156];
  k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
    if (iy < 40) return 0;
    if (h > 134) {
      // a flat roof with a parapet
      if (h > 140) return 0;
      return k.tone(const [236, 226, 204], h > 138 ? 3.4 : 2.4, ix, iy, .3);
    }
    // the entry door
    if (a > 116 && a < 156 && h < 70) {
      final dl = math.min(a - 116, 156 - a);
      if (dl < 2.4 || h > 66) {
        return k.tone(const [246, 238, 216], 2.8, ix, iy, .3);
      }
      if (h > 50) {
        if (lit) {
          k.markGlow(ix, iy);
          return k.tone(const [255, 214, 130], 3.5, ix, iy, .3);
        }
        return k.tone(const [96, 130, 154], 2.2, ix, iy, .4);
      }
      if ((a - 148).abs() < 1.3 && (h - 30).abs() < 1.3) {
        return k.tone(const [236, 196, 100], 3.4, ix, iy, .3);
      }
      return k.mottle(
        const [96, 130, 110],
        2.3 + ((a - 136).abs() > 3 && h > 6 ? .3 : -.1),
        ix,
        iy,
        cell: 3,
        amp: .5,
      );
    }
    // the balcony above: a door, and an iron railing
    if (h > 84 && h < 112 && a > 34 && a < 182) {
      final rail =
          h < 88 || (h > 104 && h < 108) || (a.floor() % 5 == 0 && h < 106);
      if (rail) return k.tone(const [40, 40, 46], 1.6, ix, iy, .3);
    }
    if (h > 90 && h < 130 && a > 122 && a < 150) {
      return _glassPane(k, a, h, ix, iy, 122, 150, 94, 130, lit: lit);
    }
    if (h > 96 && h < 124) {
      for (final wx in const [(30.0, 58.0), (160.0, 188.0)]) {
        if (a > wx.$1 && a < wx.$2) {
          if (a < wx.$1 + 6 || a > wx.$2 - 6) {
            return _shutter(k, h, ix, iy, const [74, 140, 120]);
          }
          return _glassPane(
            k,
            a,
            h,
            ix,
            iy,
            wx.$1 + 6,
            wx.$2 - 6,
            96,
            124,
            lit: lit,
          );
        }
      }
    }
    if (h < 8) return k.tone(const [190, 170, 140], 2.0, ix, iy, .3);
    final n = e.noise(ix / 4.0, iy / 3.5);
    return k.tone(wall, 2.5 + (n - .5) * .5, ix, iy, .34);
  });
  k.snapWalls();
  k.floor((xb, d, m, ix, iy) {
    final road = curbAndRoad(k, ix, iy, 352);
    if (road != 0) return road;
    if (iy > 214 && iy < 300 && xb < 114) {
      // the carport's concrete
      return pavingAt(
        k,
        xb,
        d,
        m,
        ix,
        iy,
        const [186, 182, 174],
        const [172, 168, 160],
        tw: 26,
      );
    }
    return pavingAt(
      k,
      xb,
      d,
      m,
      ix,
      iy,
      const [226, 218, 200],
      const [212, 204, 186],
      tw: 20,
    );
  }, wide: true);
  // concrete steps up to the door
  for (var n = 0; n < 3; n++) {
    final yf = 200.0 - n * 8;
    k.part('step', yf, () {
      k.box(
        110 + n * 3.0,
        162 - n * 3.0,
        yf,
        6,
        8,
        (a, h, ix, iy) =>
            k.tone(const [200, 192, 176], h > 4 ? 3.2 : 1.8, ix, iy, .3),
        (a, t, ix, iy) =>
            k.mottle(const [226, 218, 200], 3.2, ix, iy, cell: 4, amp: .4),
        zFloor: n * 6.0,
        solid: false,
      );
    });
  }
  // a low stucco wall beside the steps, for the phone, the keys and the bill
  k.part('ledge', 226, () {
    k.box(
      162,
      196,
      226,
      14,
      8,
      (a, h, ix, iy) {
        if (h > 12) return k.tone(const [236, 226, 204], 3.4, ix, iy, .3);
        return k.mottle(const [226, 214, 186], 2.6, ix, iy, cell: 4, amp: .4);
      },
      (a, t, ix, iy) =>
          k.mottle(const [238, 230, 210], 3.4, ix, iy, cell: 4, amp: .3),
    );
  });
  // the carport: a flat roof leaning on the house, above and behind the car, on two posts beyond the car's ends
  k.part('carport', 247, () {
    k.box(
      2,
      112,
      171.5,
      6,
      44,
      (a, h, ix, iy) =>
          k.tone(const [120, 112, 104], h > 4 ? 2.4 : 1.2, ix, iy, 0),
      (a, t, ix, iy) => k.tone(
        const [176, 188, 196],
        ((a / 6).floor() % 2 == 0) ? 3.0 : 2.0,
        ix,
        iy,
        0,
      ),
      zFloor: 76,
    );
    for (final x in const [2.0, 107.0]) {
      k.box(
        x,
        x + 5,
        247,
        72,
        5,
        (a, h, ix, iy) =>
            k.tone(const [220, 214, 200], a < 1.5 ? 3.0 : 1.8, ix, iy, .3),
        (a, t, ix, iy) => k.tone(const [236, 232, 220], 3.2, ix, iy, .3),
        solid: false,
      );
    }
  });
  k.doorways.addAll([
    const TownDoorway('door_to_living', 116, 110, 40, 66),
    const TownDoorway('exit_to_town_map', 70, 346, 76, 38),
  ]);
  k.chevron(136, 214, 0, doorwayId: 'door_to_living');
  k.chevron(108, 364, 2, doorwayId: 'exit_to_town_map');
  fillSkyAndHills(k, hillBase: 44);
}

void doorstepLights(TownRoomKit k) {
  if (k.isEvening || k.isNight) {
    k.pool(
      108,
      214,
      46,
      const [255, 206, 128],
      squash: .6,
      strength: k.isNight ? 1.1 : .85,
    );
    k.pool(
      170,
      296,
      54,
      const [255, 204, 128],
      squash: .6,
      strength: k.isNight ? 1.1 : .8,
      onFloorOnly: true,
    );
  }
}
