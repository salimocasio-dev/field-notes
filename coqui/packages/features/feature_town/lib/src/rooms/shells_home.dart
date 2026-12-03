// Shells of the rooms of a home: living room, bedroom, kitchen, bathroom, the apartment's living room and kitchen.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/interior_builder.dart';
import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

/// The wide splay of the rooms with side doors: back corners x 48 and 168, vanishing point high in the picture.
const double kSplayXl = 48, kSplayXr = 168, kSplayVpY = 8;

/// A room with a rug on planks: [rug] is `[cx, cd, hw, hd]` (centre x and depth fraction, half width, half depth).
int plankRugFloor(
  TownRoomKit k,
  double xb,
  double d,
  double m,
  int ix,
  int iy,
  List<double> rug, {
  List<TownRgb> woods = const [
    [214, 162, 108],
    [200, 146, 96],
    [226, 174, 120],
  ],
}) {
  final r = k.rugAt(xb, d, rug[0], rug[1], rug[2], rug[3]);
  if (r != null) {
    final edge = math.max(r.u.abs(), r.v.abs());
    const brick = [150, 52, 48], cream = [232, 214, 176], teal = [64, 130, 126];
    if (edge > .94) return k.tone(const [96, 40, 36], 1.8, ix, iy, .4);
    if (edge > .86) return k.tone(cream, 2.8, ix, iy, .4);
    if (edge > .74) return k.tone(brick, 2.3, ix, iy, .4);
    final dia = r.u.abs() + r.v.abs() * 2.2;
    if (dia < .5) return k.tone(dia < .22 ? brick : teal, 2.7, ix, iy, .4);
    final band = ((r.v * 6).floor()).isEven;
    return k.tone(
      cream,
      band ? 2.9 : 2.3 + k.e.noise(ix * .5, iy * .5) * .3,
      ix,
      iy,
      .45,
    );
  }
  return k.plankFloor(xb, d, m, ix, iy, pw: 13, woods: woods);
}

/// The door seen from a side wall: the next room's floor and wall, lit a little.
int Function(double, double, int, int) roomBeyond(
  TownRoomKit k, {
  bool checker = false,
  double dark = .62,
  TownRgb wall = const [214, 188, 150],
}) {
  return (a, hb, ix, iy) =>
      beyond(k, hb * .8, ix, iy, checker: checker, dark: dark, wall: wall);
}

// ------------------------------------------------------------------------------------------------ living room

void livingShell(TownRoomKit k) {
  const door = WallOpening(
    a0: 122,
    a1: 164,
    h0: 0,
    h1: 86,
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
  final hall1 = side(false, 172, 192, 84);
  final hall2 = side(false, 196, 216, 80);
  buildInterior(
    k,
    InteriorConfig(
      style: const WallStyle(),
      floor: (xb, d, m, ix, iy) =>
          plankRugFloor(k, xb, d, m, ix, iy, const [100, .335, 44, .058]),
      sign: (x: 54.0, y: 24.0, w: 108.0, h: 22.0),
      exitId: 'door_to_front',
      openings: [
        Opening(
          wall: 'back',
          shape: door,
          id: 'door_to_patio',
          frameColour: trim,
          paint: (x, hb, ix, iy) {
            final lx = x - door.a0;
            final bar =
                (lx - 21).abs() < 1.6 ||
                (lx - 10.5).abs() < .9 ||
                (lx - 31.5).abs() < .9 ||
                (hb - 27).abs() < .9 ||
                (hb - 54).abs() < .9 ||
                (hb - 68).abs() < 1.1;
            if (bar) return k.tone(trim, 2.7, ix, iy, .3);
            var c = patioView(k, hb, 86, ix, iy);
            if (((x + hb * .7) % 26) < 3) {
              c = k.mix(c, k.e.rgb(255, 255, 255), .22);
            }
            return c;
          },
        ),
        Opening(
          wall: 'left',
          shape: kitchen,
          id: 'door_to_kitchen',
          frameColour: trim,
          paint: roomBeyond(k, checker: true),
        ),
        Opening(
          wall: 'right',
          shape: hall1,
          id: 'door_to_bedroom',
          frameColour: trim,
          paint: roomBeyond(k, dark: .5),
        ),
        Opening(
          wall: 'right',
          shape: hall2,
          id: 'door_to_bathroom',
          frameColour: trim,
          paint: roomBeyond(k, dark: .5, wall: const [200, 214, 214]),
        ),
      ],
      decor: const [],
      backHook: (x, hb, ix, iy) {
        // cream curtains either side of the glass door, and their rod
        if (hb > 94 && hb < 99 && x > 112 && x < 176) {
          return k.tone(const [170, 130, 70], hb > 96 ? 3.4 : 2.0, ix, iy, .3);
        }
        if (hb > 18 &&
            hb < 95 &&
            ((x > 112 && x < 122) || (x > 164 && x < 174))) {
          return curtain(k, x, ix, iy, const [236, 226, 196]);
        }
        // framed family portraits above the sofa
        const sk = [
          [236, 190, 150],
          [210, 150, 110],
          [244, 204, 170],
        ];
        if (x >= 52 && x < 74 && hb >= 56 && hb < 86) {
          return portrait(
            k,
            (x - 52).floor(),
            (86 - hb).floor(),
            22,
            30,
            ix,
            iy,
            sk[0],
            const [60, 40, 30],
            const [90, 130, 190],
            const [170, 200, 170],
            oval: true,
          );
        }
        if (x >= 78 && x < 92 && hb >= 62 && hb < 84) {
          return portrait(
            k,
            (x - 78).floor(),
            (84 - hb).floor(),
            14,
            22,
            ix,
            iy,
            sk[1],
            const [30, 24, 24],
            const [220, 120, 110],
            const [236, 220, 170],
          );
        }
        if (x >= 95 && x < 110 && hb >= 52 && hb < 76) {
          return portrait(
            k,
            (x - 95).floor(),
            (76 - hb).floor(),
            15,
            24,
            ix,
            iy,
            sk[2],
            const [170, 110, 60],
            const [240, 230, 200],
            const [150, 180, 214],
          );
        }
        return 0;
      },
      extra: (k) {
        k.woodBox(
          'sidetable',
          122,
          166,
          228,
          20,
          12,
          const [186, 134, 84],
          topWood: const [216, 168, 108],
          doors: 2,
        );
        // the television's media console against the left side
        k.woodBox(
          'tvconsole',
          28,
          62,
          254,
          16,
          12,
          const [186, 134, 84],
          topWood: const [216, 168, 108],
          doors: 2,
        );
      },
    ),
  );
}

void livingLights(TownRoomKit k) {
  bool bars(double s, double t) =>
      (s - .5).abs() < .035 ||
      (s - .25).abs() < .018 ||
      (s - .75).abs() < .018 ||
      ((t * 3.2) % 1).abs() < .045 && t > .12;
  switch (k.block) {
    case TownTimeBlock.morning:
      k.sunPatch(122, 164, 180, -58, 96, bars, strength: .95);
    case TownTimeBlock.midday:
      k.sunPatch(122, 164, 180, -8, 58, bars, strength: .9);
    case TownTimeBlock.afternoon:
      k.sunPatch(122, 164, 180, 54, 90, bars, strength: .9);
    case TownTimeBlock.evening:
    case TownTimeBlock.night:
      k.pool(
        150,
        222,
        58,
        const [255, 200, 120],
        squash: .75,
        strength: k.isNight ? 1.15 : .95,
      );
  }
}

// ------------------------------------------------------------------------------------------------ bedroom

void bedroomShell(TownRoomKit k) {
  const lilac = [214, 196, 226];
  const cream = [244, 232, 208];
  const white = [246, 242, 232];
  const curtainC = [196, 124, 160];
  const win = WallOpening(
    a0: 106,
    a1: 142,
    h0: 50,
    h1: 112,
    frame: 3,
    jamb: 1,
    reveal: 3,
  );
  buildInterior(
    k,
    InteriorConfig(
      style: const WallStyle(
        plaster: lilac,
        dado: cream,
        dadoKind: DadoKind.painted,
        skirting: white,
        crown: white,
        litBack: 2.5,
        litLeft: 1.55,
        litRight: 2.3,
        stripe: true,
      ),
      floor: (xb, d, m, ix, iy) {
        final r = k.rugAt(xb, d, 118, .15, 40, .05, round: true);
        if (r != null) {
          final q = math.sqrt(r.u * r.u + r.v * r.v);
          const pink = [208, 120, 150],
              cr = [244, 228, 200],
              plum = [128, 76, 120];
          if (q > .93) return k.tone(plum, 1.8, ix, iy, .4);
          if (q > .84) return k.tone(cr, 2.9, ix, iy, .4);
          if (q > .64) {
            return k.tone(
              pink,
              2.4 + (((q * 22).floor()).isEven ? .3 : 0),
              ix,
              iy,
              .4,
            );
          }
          if (q > .52) return k.tone(cr, 2.8, ix, iy, .4);
          return k.tone(q > .26 ? plum : pink, 2.5, ix, iy, .4);
        }
        return k.boardFloor(
          xb,
          d,
          m,
          ix,
          iy,
          bw: 11,
          woods: const [
            [214, 176, 128],
            [200, 160, 112],
            [226, 190, 142],
          ],
        );
      },
      exitId: 'door_to_living',
      decor: const [],
      backHook: (x, hb, ix, iy) {
        if (hb > 109 && hb < 114 && x > 94 && x < 154) {
          return k.tone(const [170, 130, 70], hb > 111 ? 3.4 : 2.0, ix, iy, .3);
        }
        if (hb > 36 &&
            hb < 111 &&
            ((x > 97 && x < 108) || (x > 140 && x < 152))) {
          return curtain(k, x, ix, iy, curtainC);
        }
        final z = win.zone(x, hb);
        if (z != WallOpening.outside) {
          if (z == WallOpening.frameZone) {
            return k.tone(white, 3.1, ix, iy, .35);
          }
          if (z == WallOpening.revealZone) {
            return k.tone(white, 1.5, ix, iy, .3);
          }
          if (z == WallOpening.sillZone) return k.tone(white, 3.4, ix, iy, .3);
          final lx = x - win.a0;
          if ((lx - 18).abs() < 1.2 || (hb - 92).abs() < 1.0) {
            return k.tone(white, 2.8, ix, iy, .3);
          }
          var c = outsideView(k, hb, 112, ix, iy);
          if (((x + hb * .8) % 22) < 2.5) {
            c = k.mix(c, k.e.rgb(255, 255, 255), .2);
          }
          return c;
        }
        return 0;
      },
      extra: (k) {
        k.woodBox(
          'nightstand',
          132,
          156,
          214,
          24,
          11,
          const [196, 150, 104],
          topWood: const [230, 190, 136],
          doors: 0,
        );
        // a wall shelf over the bed with books, and the wardrobe in the corner
        k.part('wallshelf', 176, () {
          k.box(
            40,
            110,
            181.2 - 70,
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
            zFloor: 70,
          );
        });
        k.wallShade(
          40,
          (181.2 - 70 + 1).round(),
          110,
          (181.2 - 70 + 7).round(),
          .8,
          soft: 2,
        );
        k.part('wardrobe', 196, () {
          k.box(
            158,
            182,
            196,
            92,
            12,
            (a, h, ix, iy) {
              const w = 24.0;
              if (h < 3) return k.tone(const [96, 64, 44], 1.2, ix, iy, .3);
              if (h > 89) return k.tone(const [236, 204, 150], 3.6, ix, iy, .3);
              if (a < 1.2 || a > w - 1.2 || (a - w / 2).abs() < .7) {
                return k.tone(const [120, 80, 52], 1.0, ix, iy, .3);
              }
              if (((a - w / 2).abs() - 3).abs() < 1.1 && (h - 46).abs() < 4) {
                return k.tone(const [226, 190, 100], 3.4, ix, iy, .3);
              }
              final panel =
                  (h > 8 &&
                      h < 84 &&
                      (a % (w / 2)) > 2 &&
                      (a % (w / 2)) < w / 2 - 2)
                  ? .25
                  : -.1;
              return k.mottle(
                const [170, 120, 76],
                2.4 + panel,
                ix,
                iy,
                cell: 3.4,
                amp: .5,
              );
            },
            (a, t, ix, iy) =>
                k.mottle(const [214, 166, 110], 3.4, ix, iy, cell: 4, amp: .5),
          );
        });
        k.shadowOfBox(158, 182, 196, 12, 92);
      },
    ),
  );
}

void bedroomLights(TownRoomKit k) {
  bool bars(double s, double t) =>
      (s - .5).abs() < .04 || ((t * 2.6) % 1).abs() < .05 && t > .1;
  switch (k.block) {
    case TownTimeBlock.morning:
      k.sunPatch(106, 142, 188, 30, 80, bars, strength: .95);
    case TownTimeBlock.midday:
      k.sunPatch(106, 142, 188, 4, 56, bars, strength: .9);
    case TownTimeBlock.afternoon:
      k.sunPatch(106, 142, 188, -40, 84, bars, strength: .9);
    case TownTimeBlock.evening:
      k.pool(144, 220, 54, const [255, 196, 118], squash: .85, strength: 1.1);
    case TownTimeBlock.night:
      k.sunPatch(106, 142, 188, 24, 78, bars, strength: .5, cool: true);
      k.pool(144, 220, 66, const [255, 190, 110], squash: .85, strength: 1.5);
  }
}
