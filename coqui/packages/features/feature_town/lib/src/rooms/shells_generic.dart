// Generic shells for the rooms nobody authored: a home room, a shop and the open-air places, all built from a layout.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/interior_builder.dart';
import 'package:feature_town/src/rooms/outdoor_common.dart';
import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/shells_outdoor.dart';
import 'package:feature_town/src/rooms/shells_shop.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_spec.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';

int _hash(String s) {
  var v = 7;
  for (final c in s.codeUnits) {
    v = (v * 33 + c) & 0x7fffffff;
  }
  return v;
}

/// The kind of open-air place a room id names.
enum OutdoorKind { plaza, park, beach, fort, busStop }

/// The open-air kind a room id names, by whole `_` words (`bus_stop`, not `business`; `park`, not `parking`), or null.
OutdoorKind? namedOutdoorKind(String id) {
  final t = id.toLowerCase().split('_').toSet();
  if (t.any(const {'beach', 'shore', 'sea'}.contains)) return OutdoorKind.beach;
  if (t.contains('park')) return OutdoorKind.park;
  if (t.contains('fort')) return OutdoorKind.fort;
  if (t.contains('bus')) return OutdoorKind.busStop;
  return null;
}

OutdoorKind outdoorKindOf(String id) =>
    namedOutdoorKind(id) ?? OutdoorKind.plaza;

/// A generic home room: a window, a cabinet and a wall shelf with places for loose things, pictures above.
TownRoomSpec genericHomeSpec(TownRoomLayout layout) {
  final h = _hash(layout.id);
  const palettes = <List<List<int>>>[
    [
      [236, 210, 166],
      [150, 100, 64],
    ],
    [
      [214, 196, 226],
      [244, 232, 208],
    ],
    [
      [222, 184, 118],
      [150, 98, 60],
    ],
    [
      [200, 224, 214],
      [236, 226, 204],
    ],
  ];
  final pal = palettes[h % palettes.length];
  final wood = h.isEven;
  final words = {
    ...layout.id.toLowerCase().split('_'),
    for (final t in layout.touchAreas) ...?t.itemId?.toLowerCase().split('_'),
  };
  // a room named for another kind of room is never the entry room
  final ids = layout.id.toLowerCase().split('_');
  final entry =
      ids.any(const {'living', 'home'}.contains) &&
      !ids.any(
        const {'bathroom', 'bedroom', 'kitchen', 'patio', 'doorstep'}.contains,
      );
  final wantsBed = entry || words.contains('bedroom') || words.contains('bed');
  final wantsFridge =
      entry || words.contains('kitchen') || words.contains('fridge');
  final slots = <TownSlot>[
    // the cabinet top: a back and a front row, staggered
    for (var i = 0; i < 6; i++)
      TownSlot(86.0 + i * 16, 158.0, surface: 28, on: 'cabinet'),
    for (var i = 0; i < 8; i++)
      TownSlot(52.0 + i * 15, 105.0, surface: 73, on: 'wallshelf'),
    for (var i = 0; i < 5; i++)
      TownSlot(94.0 + i * 16, 174.0, surface: 28, on: 'cabinet'),
  ];
  return TownRoomSpec(
    id: layout.id,
    slots: slots,
    frames: [for (var i = 0; i < 6; i++) TownFrameSlot(50.0 + i * 22, 94)],
    placements: [
      // a fridge for a kitchen, a bed for a bedroom, both for the entry room (so every need cue has its object)
      if (wantsFridge)
        const TownPlacement('prop_fridge', 46, 200, animation: 'fridge'),
      if (wantsBed)
        const TownPlacement(
          'prop_bed',
          72,
          268,
          facing: TownSpriteFacing.right,
        ),
      const TownPlacement(
        'prop_dirty_dishes',
        112,
        164,
        surface: 28,
        on: 'cabinet',
        flag: 'need_messy_home',
      ),
      const TownPlacement(
        'prop_bills_mail',
        150,
        164,
        surface: 28,
        on: 'cabinet',
        flag: 'need_bills',
      ),
    ],
    hotspots: const [
      TownHotspot(120, 84, 40, 60, ['item_window']),
    ],
    shell: (k) {
      const win = WallOpening(
        a0: 120,
        a1: 160,
        h0: 40,
        h1: 100,
        frame: 3,
        jamb: 1,
        reveal: 3,
      );
      buildInterior(
        k,
        InteriorConfig(
          style: WallStyle(
            plaster: pal[0],
            dado: pal[1],
            dadoKind: wood ? DadoKind.wood : DadoKind.painted,
            dadoH: 32,
            litBack: 2.5,
            litLeft: 1.55,
            litRight: 2.3,
          ),
          floor: (xb, d, m, ix, iy) => wood
              ? k.plankFloor(xb, d, m, ix, iy, pw: 13)
              : k.checkerFloor(
                  xb,
                  d,
                  m,
                  ix,
                  iy,
                  const [236, 220, 184],
                  const [206, 170, 130],
                  tw: 16,
                ),
          exitId: 'door_exit',
          decor: const [
            Decor('left', DecorKind.picture, 140, 300, 66, 106),
            Decor('right', DecorKind.clock, 160, 260, 70, 100),
          ],
          openings: [
            Opening(
              wall: 'back',
              shape: win,
              frameColour: trim,
              paint: (x, hb, ix, iy) {
                final lx = x - win.a0;
                if ((lx - 20).abs() < 1.2 || (hb - 70).abs() < 1.0) {
                  return k.tone(trim, 2.8, ix, iy, .3);
                }
                var c = outsideView(k, hb + 10, 112, ix, iy);
                if (((x + hb * .8) % 22) < 2.5) {
                  c = k.mix(c, k.e.rgb(255, 255, 255), .2);
                }
                return c;
              },
            ),
          ],
          extra: (k) {
            k.woodBox(
              'cabinet',
              80,
              176,
              200,
              28,
              12,
              const [186, 134, 84],
              topWood: const [216, 168, 108],
              doors: 4,
            );
            k.part('wallshelf', 176, () {
              k.box(
                44,
                172,
                181.2 - 70,
                3,
                7,
                (a, h, ix, iy) => k.tone(
                  const [176, 124, 76],
                  h > 1.5 ? 2.3 : 1.0,
                  ix,
                  iy,
                  .3,
                ),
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
              44,
              (181.2 - 70 + 1).round(),
              172,
              (181.2 - 70 + 7).round(),
              .8,
              soft: 2,
            );
          },
        ),
      );
    },
    lights: (k) {
      if (k.isEvening || k.isNight) {
        k.pool(
          108,
          230,
          64,
          const [255, 204, 126],
          squash: .7,
          strength: k.isNight ? 1.05 : .85,
        );
      } else {
        k.sunPatch(
          120,
          160,
          184,
          -50,
          86,
          (s, t) => (s - .5).abs() < .03,
          strength: .8,
        );
      }
    },
  );
}

/// A generic shop: the colmado's shelves, counter, cooler and crates, with places for goods.
TownRoomSpec genericShopSpec(TownRoomLayout layout) {
  final hasClerk = layout.spots.containsKey('clerk');
  final slots = <TownSlot>[
    for (var i = 0; i < 5; i++)
      TownSlot(50.0 + i * 19, 153, surface: 27, on: 'shelves'),
    for (var i = 0; i < 5; i++)
      TownSlot(52.0 + i * 19, 125, surface: 55, on: 'shelves'),
    for (var i = 0; i < 5; i++)
      TownSlot(52.0 + i * 19, 97, surface: 83, on: 'shelves'),
    for (final y in const [179.0, 153.0, 127.0])
      for (final x in const [152.0, 170.0])
        TownSlot(x, y, surface: 200 - y - 0.0, on: 'cooler'),
    for (var i = 0; i < 4; i++)
      TownSlot(60.0 + i * 20, 200, surface: 22, on: 'counter'),
    for (var i = 0; i < 5; i++)
      TownSlot(32.0 + i * 13, 237, surface: 13, on: 'crate'),
    for (var i = 0; i < 5; i++)
      TownSlot(32.0 + i * 13, 269, surface: 13, on: 'crate'),
  ];
  return TownRoomSpec(
    id: layout.id,
    shell: groceryShell,
    lights: groceryLights,
    overlay: groceryGlass,
    placements: const [],
    slots: slots,
    frames: [for (var i = 0; i < 4; i++) TownFrameSlot(48.0 + i * 24, 120)],
    spots: hasClerk ? {'clerk': (x: null, y: 208.0)} : const {},
    floor: const [
      (x: 24.0, y: 238.0),
      (x: 190.0, y: 238.0),
      (x: 200.0, y: 380.0),
      (x: 14.0, y: 380.0),
    ],
  );
}

/// The open-air shell of [kind].
void outdoorShell(TownRoomKit k, OutdoorKind kind) {
  final e = k.e;
  if (kind == OutdoorKind.plaza || kind == OutdoorKind.busStop) {
    k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
      for (final hs in kSquareHouses) {
        if (a >= hs.$2 && a < hs.$3) {
          return houseAt(k, hs.$1, hs.$2, hs.$3, hs.$4, hs.$5, a, h, ix, iy);
        }
      }
      return 0;
    });
  } else if (kind == OutdoorKind.fort) {
    k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
      if (h > 96) {
        // battlements
        if (h > 108) return 0;
        if ((a % 24) > 14) return 0;
        return k.tone(const [214, 200, 164], h > 106 ? 3.4 : 2.6, ix, iy, .3);
      }
      final row = (h / 9).floor();
      final off = (row % 2) * 12;
      final bx = ((a + off) % 24);
      if (bx < .9 || (h % 9) < .9) {
        return k.tone(const [120, 106, 84], 1.3, ix, iy, .3);
      }
      return k.mottle(
        const [206, 190, 150],
        2.4 + (e.hash(((a + off) / 24).floor() * 1.0, row * 1.0) - .5) * .8,
        ix,
        iy,
        cell: 3,
        amp: .5,
      );
    });
  } else if (kind == OutdoorKind.park) {
    k.front(0, 216, k.y0, k.y0, (a, h, ix, iy) {
      if (h < 30) {
        final n = e.noise(ix * .5, iy * .8);
        if (e.hash(ix * 3.0, iy * 1.0) > .95) {
          return k.tone(const [250, 150, 170], 3, ix, iy, .3);
        }
        return k.tone(const [60, 124, 64], 1.6 + n * 1.8, ix, iy, .5);
      }
      return 0;
    });
  }
  k.snapWalls();
  final w = k.wp(k.uAt(176), k.vAt(k.y0 + 6), 0);
  if (kind == OutdoorKind.park || kind == OutdoorKind.beach) {
    k.b.palm(w[0], w[1], 3.8, .5, 3);
    final w2 = k.wp(k.uAt(36), k.vAt(k.y0 + 8), 0);
    k.b.palm(w2[0], w2[1], 3.2, -.4, 1);
  }
  k.floor((xb, d, m, ix, iy) {
    switch (kind) {
      case OutdoorKind.beach:
        if (iy < k.y0 + 30) {
          final foam = iy > k.y0 + 22 && e.noise(ix * .2, iy * .5) > .55;
          return foam
              ? k.tone(const [236, 248, 250], 3.2, ix, iy, .3)
              : k.mottle(
                  const [60, 150, 190],
                  2.2 + (iy - k.y0) / 30,
                  ix,
                  iy,
                  cell: 4,
                  amp: .6,
                );
        }
        return k.mottle(const [236, 214, 160], 2.7, ix, iy, cell: 3, amp: .6);
      case OutdoorKind.park:
        final path = (xb - (108 + math.sin(d * 9) * 26)).abs() < 16;
        return path
            ? k.mottle(const [214, 190, 140], 2.6, ix, iy, cell: 3, amp: .5)
            : grassAt(k, ix, iy);
      case OutdoorKind.fort:
        return pavingAt(
          k,
          xb,
          d,
          m,
          ix,
          iy,
          const [190, 176, 146],
          const [176, 162, 134],
          tw: 22,
        );
      case OutdoorKind.busStop:
        final road = curbAndRoad(k, ix, iy, 330);
        if (road != 0) return road;
        return pavingAt(
          k,
          xb,
          d,
          m,
          ix,
          iy,
          const [214, 208, 192],
          const [200, 194, 178],
          tw: 18,
        );
      case OutdoorKind.plaza:
        final road = curbAndRoad(k, ix, iy, 360);
        if (road != 0) return road;
        return pavingAt(
          k,
          xb,
          d,
          m,
          ix,
          iy,
          const [236, 220, 184],
          const [226, 206, 168],
          tw: 18,
        );
    }
  }, wide: true);
  // a low stone ledge along the back, where loose things stand
  k.part('ledge', 196, () {
    k.box(
      22,
      194,
      196,
      14,
      10,
      (a, h, ix, iy) => h > 12
          ? k.tone(const [226, 214, 190], 3.7, ix, iy, .3)
          : k.mottle(const [196, 180, 150], 2.4, ix, iy, cell: 3, amp: .6),
      (a, t, ix, iy) =>
          k.mottle(const [214, 200, 170], 3.2, ix, iy, cell: 3, amp: .4),
    );
  });
  k.shadowOfBox(22, 194, 196, 10, 14, r: .4);
  k.doorways.add(const TownDoorway('exit_to_town_map', 70, 348, 76, 36));
  k.chevron(108, 340, 2, doorwayId: 'exit_to_town_map');
  fillSkyAndHills(
    k,
    hillBase: kind == OutdoorKind.beach ? 130 : 92,
    hills: kind != OutdoorKind.beach,
  );
}

/// A generic open-air place: a ledge, six pictures, and the sky, a cloud and the wind as hotspots.
TownRoomSpec genericOutdoorSpec(TownRoomLayout layout) {
  final kind = outdoorKindOf(layout.id);
  return TownRoomSpec(
    id: layout.id,
    y0: 150,
    xl: 0,
    xr: 216,
    floorTop: 190,
    placements: const [],
    slots: [
      for (var i = 0; i < 10; i++)
        TownSlot(30.0 + i * 17, 186, surface: 14, on: 'ledge'),
    ],
    frames: [for (var i = 0; i < 6; i++) TownFrameSlot(24.0 + i * 32, 40)],
    hotspots: const [
      // in the open sky, below the overflow pictures (y 2..50)
      TownHotspot(76, 56, 64, 30, ['item_sky']),
      TownHotspot(4, 58, 60, 30, ['item_cloud']),
      TownHotspot(150, 58, 60, 30, ['item_wind']),
    ],
    shell: (k) => outdoorShell(k, kind),
    lights: squareLights,
    overlay: squareOverlay,
  );
}

/// The authored spec for the layout's id, else a generic spec for its archetype. Any layout size is fine: the rooms are
/// baked at 216 x 384 and fitted to the layout by the bundle.
TownRoomSpec resolveSpecFor(
  TownRoomLayout layout,
  TownRoomArchetype archetype,
  Map<String, TownRoomSpec> authored,
) {
  final a = authored[layout.id];
  if (a != null) return a;
  final isShop = layout.id
      .split('_')
      .any(const {'shop', 'store', 'kiosk'}.contains);
  if (archetype != TownRoomArchetype.home &&
      namedOutdoorKind(layout.id) != null &&
      !isShop) {
    return genericOutdoorSpec(layout);
  }
  return switch (archetype) {
    TownRoomArchetype.home => genericHomeSpec(layout),
    TownRoomArchetype.shop => genericShopSpec(layout),
    TownRoomArchetype.plaza => genericOutdoorSpec(layout),
  };
}
