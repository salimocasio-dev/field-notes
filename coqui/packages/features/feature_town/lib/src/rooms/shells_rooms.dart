// Shells of the rooms of a home: kitchen, bathroom, the apartment's living room and kitchen.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/interior_builder.dart';
import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/shells_home.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

// ------------------------------------------------------------------------------------------------ kitchens

/// A counter run: base cupboards from [x0] to [x1], front at [yFront], with a sink or without.
void _counterRun(
  TownRoomKit k,
  String name,
  double x0,
  double x1,
  double yFront,
  double h, {
  bool sink = false,
  double? sinkX,
  TownRgb wood = const [186, 134, 84],
  TownRgb top = const [236, 232, 220],
}) {
  k.part(name, yFront, () {
    k.box(
      x0,
      x1,
      yFront,
      h,
      12,
      (a, hh, ix, iy) {
        final w = x1 - x0;
        if (hh < 3) return k.tone(const [74, 46, 32], 1.2, ix, iy, .3);
        if (hh > h - 2.5) return k.tone(top, 3.6, ix, iy, .3);
        final pw = math.max(16.0, w / (w / 20).round());
        final fa = a % pw;
        if (fa < 1.1 || fa > pw - 1.1) return k.tone(wood, .9, ix, iy, .3);
        if (fa > 3 && fa < pw - 3 && hh > 5 && hh < h - 6) {
          final edge = math.min(
            math.min(fa - 3, pw - 3 - fa),
            math.min(hh - 5, h - 6 - hh),
          );
          if (edge < 1.1) return k.tone(wood, 1.3, ix, iy, .3);
          if ((fa - pw / 2).abs() < 1 && (hh - h * .55).abs() < 1) {
            return k.tone(const [236, 196, 100], 3.4, ix, iy, .3);
          }
        }
        return k.mottle(wood, 2.5, ix, iy, cell: 3, amp: .5);
      },
      (a, t, ix, iy) {
        if (sink) {
          final cx = (sinkX ?? (x0 + x1) / 2) - x0;
          final nx = (a - cx) / 14, ny = (t - .5) / .32;
          if (nx * nx + ny * ny < 1) {
            return k.tone(
              const [150, 164, 176],
              1.6 + (nx < 0 ? .5 : 0),
              ix,
              iy,
              .4,
            );
          }
          if ((a - cx).abs() < 1 && t < .2) {
            return k.tone(const [210, 216, 220], 3.6, ix, iy, .3);
          }
        }
        return k.tone(top, 3.2 + (t > .9 ? .5 : 0), ix, iy, .3);
      },
    );
  });
  k.shadowOfBox(x0, x1, yFront, 12, h);
}

void kitchenShell(TownRoomKit k, {bool compact = false}) {
  const win = WallOpening(
    a0: 124,
    a1: 164,
    h0: 56,
    h1: 106,
    frame: 3,
    jamb: 1,
    reveal: 3,
  );
  const blue = [150, 196, 222];
  buildInterior(
    k,
    InteriorConfig(
      style: WallStyle(
        plaster: compact ? const [236, 226, 196] : const [244, 232, 200],
        dado: blue,
        dadoKind: DadoKind.tile,
        dadoH: 62,
        skirting: const [236, 232, 214],
        crown: trim,
        litBack: 2.5,
        litLeft: 1.55,
        litRight: 2.3,
      ),
      floor: (xb, d, m, ix, iy) => k.checkerFloor(
        xb,
        d,
        m,
        ix,
        iy,
        const [244, 230, 196],
        const [214, 128, 92],
        tw: 16,
      ),
      exitId: compact ? 'door_to_living' : 'door_to_living',
      sign: (x: 54.0, y: 24.0, w: 108.0, h: 22.0),
      decor: const [],
      openings: [
        Opening(
          wall: 'back',
          shape: win,
          frameColour: const [246, 242, 232],
          paint: (x, hb, ix, iy) {
            final lx = x - win.a0;
            if ((lx - 20).abs() < 1.2 || (hb - 81).abs() < 1.0) {
              return k.tone(const [246, 242, 232], 2.8, ix, iy, .3);
            }
            var c = outsideView(k, hb + 6, 118, ix, iy);
            if (((x + hb * .8) % 22) < 2.5) {
              c = k.mix(c, k.e.rgb(255, 255, 255), .2);
            }
            return c;
          },
        ),
      ],
      extra: (k) {
        _counterRun(k, 'counter_l', compact ? 46 : 58, 100, 198, 34);
        _counterRun(k, 'counter_r', 128, 186, 198, 34, sink: true, sinkX: 146);
        // two open shelf planks on the left wall, for the dry goods
        for (final hb in const [66.0, 92.0]) {
          k.part('kshelf', 176, () {
            k.box(
              46,
              120,
              181.2 - hb,
              3,
              7,
              (a, h, ix, iy) =>
                  k.tone(const [176, 124, 76], h > 1.5 ? 2.3 : 1.0, ix, iy, .3),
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
          k.wallShade(
            46,
            (181.2 - hb + 1).round(),
            120,
            (181.2 - hb + 7).round(),
            .8,
            soft: 2,
          );
        }
      },
    ),
  );
}

void kitchenLights(TownRoomKit k) {
  bool bars(double s, double t) =>
      (s - .5).abs() < .03 || ((t * 2.2) % 1).abs() < .05 && t > .1;
  switch (k.block) {
    case TownTimeBlock.morning:
      k.sunPatch(124, 164, 218, -56, 80, bars, strength: .85);
    case TownTimeBlock.midday:
      k.sunPatch(124, 164, 218, -8, 56, bars, strength: .85);
    case TownTimeBlock.afternoon:
      k.pool(112, 250, 62, const [255, 210, 130], squash: .6, strength: .6);
    case TownTimeBlock.evening:
    case TownTimeBlock.night:
      k.pool(
        112,
        250,
        64,
        const [255, 206, 130],
        squash: .65,
        strength: k.isNight ? 1.0 : .85,
      );
  }
}

// ------------------------------------------------------------------------------------------------ bathroom

void bathroomShell(TownRoomKit k) {
  const teal2 = [70, 160, 156];
  buildInterior(
    k,
    InteriorConfig(
      style: const WallStyle(
        plaster: [236, 242, 242],
        dado: teal2,
        dadoKind: DadoKind.tile,
        dadoH: 46,
        skirting: [226, 232, 232],
        crown: [246, 248, 248],
        upperTile: true,
        litBack: 2.6,
        litLeft: 1.6,
        litRight: 2.3,
      ),
      floor: (xb, d, m, ix, iy) => k.checkerFloor(
        xb,
        d,
        m,
        ix,
        iy,
        const [150, 214, 200],
        const [118, 190, 180],
        tw: 7,
        grout: const [196, 226, 220],
      ),
      exitId: 'door_to_living',
      decor: const [],
      backHook: (x, hb, ix, iy) {
        // the shower head on its pipe, on the stall's back wall
        const silver = [196, 204, 212];
        if (x > 43 && x < 46 && hb > 70 && hb < 104) {
          return k.tone(silver, 2.4 + (x < 44.5 ? .8 : 0), ix, iy, .2);
        }
        if (hb > 100 && hb < 103.5 && x > 43 && x < 60) {
          return k.tone(silver, 3.0, ix, iy, .2);
        }
        final dx = (x - 60) / 6.0, dy = (hb - 96) / 3.0;
        if (dx * dx + dy * dy < 1) {
          return k.tone(silver, dy < 0 ? 3.6 : 2.0, ix, iy, .2);
        }
        return 0;
      },
      extra: (k) {
        // the vanity with its basin
        _counterRun(
          k,
          'vanity',
          78,
          158,
          198,
          30,
          sink: true,
          sinkX: 114,
          wood: const [236, 236, 228],
          top: const [246, 248, 248],
        );
        // the shower: a low tray, and a glass screen in a metal frame (see-through, with a glint)
        k.part('shower', 232, () {
          k.box(
            34,
            80,
            222,
            5,
            46,
            (a, h, ix, iy) =>
                k.tone(const [186, 206, 214], h > 3 ? 3.0 : 1.8, ix, iy, .2),
            (a, t, ix, iy) {
              final drain = (a - 23).abs() < 3 && (t - .55).abs() < .06;
              if (drain) return k.tone(const [110, 120, 130], 1.6, ix, iy, .2);
              final grid = (a % 6) < .9 || ((t * 46) % 6) < .9;
              return k.tone(
                const [120, 176, 180],
                grid ? 1.6 : 2.5 + t * .3,
                ix,
                iy,
                .2,
              );
            },
          );
          k.front(34, 80, 217, 84, (a, h, ix, iy) {
            const w = 46.0;
            final edge = a < 1.6 || a > w - 1.6 || h > 82 || h < 6;
            if (edge) {
              return k.tone(
                const [190, 198, 206],
                a > w - 1.6 ? 2.0 : 3.0,
                ix,
                iy,
                .2,
              );
            }
            if (((a + h * .8) % 24) < 2.2) {
              return k.tone(const [230, 244, 250], 3.8, ix, iy, .2);
            }
            // the glass: a light haze of cyan over the wall behind it
            return k.e.bayerAt(ix, iy) < .22
                ? k.tone(const [170, 226, 236], 3.0, ix, iy, .2)
                : 0;
          }, zPx: 5);
        });
        k.shadowOfBox(34, 80, 222, 46, 5, r: .28);
      },
    ),
  );
  hangBulb(k, 108, 52, 74, true);
}

void bathroomLights(TownRoomKit k) {
  if (k.isEvening || k.isNight) {
    k.pool(
      108,
      220,
      70,
      const [255, 232, 180],
      squash: .7,
      strength: k.isNight ? 1.0 : .8,
    );
  }
}

// ------------------------------------------------------------------------------------------------ the apartment

void homeLivingShell(TownRoomKit k) {
  const win = WallOpening(
    a0: 100,
    a1: 142,
    h0: 30,
    h1: 112,
    frame: 4,
    jamb: 1,
    reveal: 3,
  );
  WallOpening side(bool left, double x0, double x1, double h) => WallOpening(
    a0: k.aAtX(left, x0),
    a1: k.aAtX(left, x1),
    h0: 0,
    h1: h,
    frame: 9,
    jamb: -1,
    reveal: 14,
  );
  final kitchen = side(true, 30, 9, 84);
  const ochre = [226, 184, 112];
  buildInterior(
    k,
    InteriorConfig(
      style: const WallStyle(
        plaster: ochre,
        dado: [150, 98, 60],
        dadoKind: DadoKind.painted,
        dadoH: 30,
        skirting: [236, 226, 204],
        crown: [246, 236, 214],
        litBack: 2.5,
        litLeft: 1.55,
        litRight: 2.2,
      ),
      floor: (xb, d, m, ix, iy) => k.checkerFloor(
        xb,
        d,
        m,
        ix,
        iy,
        const [226, 196, 150],
        const [196, 150, 110],
        tw: 18,
      ),
      exitId: 'door_to_doorstep',
      openings: [
        Opening(
          wall: 'back',
          shape: win,
          frameColour: const [150, 98, 60],
          paint: (x, hb, ix, iy) {
            final lx = x - win.a0;
            // tall shuttered street window: open louvres at the sides, the street between
            if (lx < 9 || lx > 33) {
              final slat = (hb / 3.0) - (hb / 3.0).floor();
              return k.tone(
                const [86, 140, 110],
                slat < .35 ? 1.5 : 2.6,
                ix,
                iy,
                .3,
              );
            }
            if ((lx - 21).abs() < .8 || (hb - 74).abs() < .9) {
              return k.tone(const [236, 226, 204], 2.6, ix, iy, .3);
            }
            return streetView(k, hb, 112, ix, iy, x);
          },
        ),
        Opening(
          wall: 'left',
          shape: kitchen,
          id: 'door_to_kitchen',
          frameColour: const [246, 236, 214],
          paint: roomBeyond(k, checker: true),
        ),
      ],
      decor: const [],
    ),
  );
}

void homeLivingLights(TownRoomKit k) {
  bool bars(double s, double t) =>
      (s - .5).abs() < .03 || ((t * 3) % 1).abs() < .05 && t > .1;
  switch (k.block) {
    case TownTimeBlock.morning:
      k.sunPatch(100, 142, 180, -54, 96, bars, strength: .9);
    case TownTimeBlock.midday:
      k.sunPatch(100, 142, 180, -8, 58, bars, strength: .9);
    case TownTimeBlock.afternoon:
      k.sunPatch(100, 142, 180, 50, 90, bars, strength: .9);
    case TownTimeBlock.evening:
    case TownTimeBlock.night:
      k.pool(
        150,
        240,
        56,
        const [255, 204, 126],
        squash: .7,
        strength: k.isNight ? 1.1 : .9,
      );
  }
}

void homeKitchenShell(TownRoomKit k) => kitchenShell(k, compact: true);
