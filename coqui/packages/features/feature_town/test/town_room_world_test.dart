import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_room_specs.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/rooms/town_room_baker.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

int _diff(
  Uint32List a,
  Uint32List b, {
  int x0 = 0,
  int y0 = 0,
  int x1 = 216,
  int y1 = 384,
  int stride = 216,
}) {
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (a[y * stride + x] != b[y * stride + x]) n++;
    }
  }
  return n;
}

void main() {
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  final packs = <String, TownShotContent>{};

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    for (final l in const ['es', 'fr', 'ar']) {
      packs[l] = TownShotContent.load(l);
    }
  });

  RenderedRoom render(
    String id,
    TownTimeBlock block, {
    List<String>? cast,
    int tick = 0,
    Set<String> flags = const {},
    TownRoomVisualBundle? reuse,
    CharacterAppearance? kid,
  }) {
    final c = packs['es']!;
    return renderRoom(
      content: c,
      room: c.rooms[id]!,
      world: world,
      creators: creators,
      block: block,
      cast: cast,
      tick: tick,
      extraFlags: flags,
      reuse: reuse,
      appearance: kid,
    );
  }

  group('what is on the walls and floors', () {
    test('every placement of every authored and generic room names a sprite that is in the pack', () {
      for (final spec in townAuthoredRoomSpecs.values) {
        for (final p in spec.placements) {
          expect(
            world.contains(p.spriteId),
            isTrue,
            reason: '${spec.id}: ${p.spriteId}',
          );
        }
      }
      final c = packs['es']!;
      final layout = c.rooms['family_house_living']!;
      for (final spec in [
        genericHomeSpec(layout),
        genericShopSpec(layout),
        genericOutdoorSpec(layout),
      ]) {
        for (final p in spec.placements) {
          expect(
            world.contains(p.spriteId),
            isTrue,
            reason: '${spec.id}: ${p.spriteId}',
          );
        }
      }
    });

    test('no fillRect in the room art, the visuals or the room shells', () {
      for (final f in [
        File('lib/src/town_room_art.dart'),
        File('lib/src/town_room_visuals.dart'),
        ...Directory('lib/src/rooms').listSync().whereType<File>(),
      ]) {
        expect(
          f.readAsStringSync().contains('fillRect'),
          isFalse,
          reason: f.path,
        );
      }
    });

    test('every touch area of the es, fr and ar rooms is on visible art, inside the picture, and a tap at its centre hits it and no other word', () {
      var checked = 0;
      for (final lang in packs.keys) {
        final c = packs[lang]!;
        for (final room in c.rooms.values) {
          final isHome =
              room.buildingId == 'family_house' || room.buildingId == 'home';
          final b = TownRoomVisualBundle.build(
            layout: room,
            pack: c.pack,
            isHomeBuilding: isHome,
            worldSprites: world,
          );
          for (final ta in b.layout.touchAreas) {
            final why = '$lang ${room.id} ${ta.id}';
            expect(ta.x, greaterThanOrEqualTo(0), reason: why);
            expect(ta.y, greaterThanOrEqualTo(0), reason: why);
            expect(ta.x + ta.w, lessThanOrEqualTo(room.sizeW), reason: why);
            expect(ta.y + ta.h, lessThanOrEqualTo(room.sizeH), reason: why);
            expect(ta.w, greaterThanOrEqualTo(24), reason: why);
            expect(ta.h, greaterThanOrEqualTo(24), reason: why);
            final r = b.plan.touchRects[ta.id];
            expect(r, isNotNull, reason: '$why has no art');
            expect(r!.w, greaterThan(0), reason: '$why has no rectangle');
            final cx = ta.x + ta.w / 2, cy = ta.y + ta.h / 2;
            final hit = b.hitTest(cx, cy);
            expect(hit, isNotNull, reason: why);
            expect(
              hit!.id == ta.id || hit.itemId == ta.itemId,
              isTrue,
              reason: '$why: the tap hit ${hit.id} (${hit.itemId}), not it',
            );
            checked++;
          }
          final areas = b.layout.touchAreas;
          for (var i = 0; i < areas.length; i++) {
            for (var j = i + 1; j < areas.length; j++) {
              final p = areas[i], q = areas[j];
              if (p.itemId == q.itemId) continue;
              final dx = (p.x + p.w / 2) - (q.x + q.w / 2);
              final dy = (p.y + p.h / 2) - (q.y + q.h / 2);
              expect(
                dx * dx + dy * dy,
                greaterThanOrEqualTo(64),
                reason:
                    '$lang ${room.id}: ${p.id} (${p.itemId}) and ${q.id} (${q.itemId}) share a place',
              );
            }
          }
        }
      }
      expect(checked, greaterThan(250));
    });

    test('every room of the three packs builds at its own size in all five blocks without throwing', () {
      var rooms = 0;
      for (final lang in packs.keys) {
        final c = packs[lang]!;
        for (final room in c.rooms.values) {
          final isHome =
              room.buildingId == 'family_house' || room.buildingId == 'home';
          final b = TownRoomVisualBundle.build(
            layout: room,
            pack: c.pack,
            isHomeBuilding: isHome,
            worldSprites: world,
          );
          for (final block in TownTimeBlock.values) {
            final r = renderRoom(
              content: c,
              room: room,
              world: world,
              creators: creators,
              block: block,
              reuse: b,
            );
            expect(r.pix.length, room.sizeW * room.sizeH);
            expect(
              distinctColours(r.pix),
              greaterThan(20),
              reason: '$lang ${room.id} ${block.name}',
            );
          }
          // the bundle's walkable floor is never empty and holds the spawn
          final spawn = b.layout.spots['spawn'];
          if (spawn != null) {
            expect(
              b.runtime.isWalkable(spawn.x, spawn.y),
              isTrue,
              reason: '$lang ${room.id} spawn',
            );
          }
          rooms++;
        }
      }
      expect(rooms, greaterThanOrEqualTo(23));
    });

    test('a compact layout and a bundle built before the sprites arrived both still render', () {
      final c = packs['es']!;
      final base = c.rooms['family_house_living']!;
      final tiny = TownRoomLayout(
        id: 'tiny',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 90,
        sizeH: 120,
        spots: const {'spawn': (x: 45.0, y: 100.0)},
        touchAreas: const [
          TownTouchArea(
            id: 't1',
            itemId: 'item_chair',
            x: 10,
            y: 60,
            w: 20,
            h: 20,
          ),
        ],
      );
      for (final w in [world, null]) {
        final b = TownRoomVisualBundle.build(
          layout: tiny,
          pack: c.pack,
          isHomeBuilding: true,
          worldSprites: w,
        );
        final engine = PpEngine(w: 90, h: 120, s: 26);
        final out = Uint32List(90 * 120);
        b.renderFrame(
          engine: engine,
          display: out,
          frame: const StoryFrame(90, 120, 1),
          cam: const [0, 0, 90, 120],
          snapshot: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'tiny',
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: c.pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: 45,
          playerY: 100,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
        );
        expect(distinctColours(out), greaterThan(10));
        expect(b.hasWorldSprites, w != null);
      }
      expect(base.sizeW, 216);
    });
  });

  group('what the picture holds', () {
    for (final id in const [
      'home_living',
      'colmado_interior',
      'plaza_square',
    ]) {
      test(
        '$id has many colours, a depth buffer that is not flat, and its named props in the frame at their anchors',
        () {
          final r = render(id, TownTimeBlock.midday, cast: const []);
          expect(distinctColours(r.pix), greaterThan(900));
          final b = r.bundle;
          final base = b.baked;
          final depths = <double>{};
          for (var i = 0; i < base.zb.length; i += 97) {
            depths.add(double.parse(base.zb[i].toStringAsFixed(2)));
          }
          expect(depths.length, greaterThan(60));
          final names = {
            'home_living': 'prop_sofa',
            'colmado_interior': 'prop_cash_register',
            'plaza_square': 'ext_plaza_fountain',
          }[id]!;
          final item = b.plan.items.firstWhere((i) => i.spriteId == names);
          final light = TownLight.of(TownTimeBlock.midday);
          var same = 0, total = 0;
          final left = (item.x - item.sprite.w / 2).round(),
              top = item.y.round() - item.sprite.h;
          for (var y = 0; y < item.sprite.h; y += 2) {
            for (var x = 0; x < item.sprite.w; x += 2) {
              final c = item.sprite.px[y * item.sprite.w + x];
              if ((c >> 24) == 0) continue;
              final ix = left + x, iy = top + y;
              if (ix < 0 || iy < 0 || ix >= 216 || iy >= 384) continue;
              total++;
              if (r.pix[iy * 216 + ix] == (light.apply(c) | 0xFF000000)) same++;
            }
          }
          expect(total, greaterThan(40));
          expect(
            same / total,
            greaterThan(.6),
            reason: '$names is drawn where it is anchored',
          );
        },
      );
    }

    test('the clerk stands behind the counter: the lower body is the counter, the chest is the clerk', () {
      final with_ = render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const ['colmado_clerk'],
      );
      final without = render(
        'colmado_interior',
        TownTimeBlock.midday,
        cast: const [],
        reuse: with_.bundle,
      );
      final spot = with_.bundle.layout.spots['colmado_clerk']!;
      // from the counter's top edge down to the clerk's feet nothing of the clerk shows
      expect(
        _diff(
          with_.pix,
          without.pix,
          x0: spot.x.round() - 8,
          x1: spot.x.round() + 8,
          y0: 206,
          y1: spot.y.round() + 1,
        ),
        0,
      );
      expect(
        _diff(
          with_.pix,
          without.pix,
          x0: spot.x.round() - 8,
          x1: spot.x.round() + 8,
          y0: spot.y.round() - 50,
          y1: spot.y.round() - 20,
        ),
        greaterThan(30),
      );
    });

    test(
      'solid sofa blocks feet and player y-sorts behind/in front of furniture',
      () {
        final c = packs['es']!;
        final room = c.rooms['home_living']!;
        final pack = c.castPack(room, const []);
        final b = TownRoomVisualBundle.build(
          layout: room,
          pack: pack,
          isHomeBuilding: true,
          worldSprites: world,
        );
        Uint32List shot(double? px, double py) {
          final engine = PpEngine(w: 216, h: 384, s: 26);
          final out = Uint32List(216 * 384);
          b.renderFrame(
            engine: engine,
            display: out,
            frame: const StoryFrame(216, 384, 1),
            cam: const [0, 0, 216, 384],
            snapshot: TownSnapshot(
              currentBuildingId: 'family_house',
              currentRoomId: room.id,
              timeBlock: TownTimeBlock.midday,
              townDay: 1,
              money: 1,
              appearance: CreatorCatalog.defaultKidAppearance,
            ),
            pack: pack,
            isHomeBuilding: true,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: px ?? 0,
            playerY: py,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
          );
          return out;
        }

        final sofa = b.plan.items.firstWhere((i) => i.spriteId == 'prop_sofa');
        expect(b.runtime.isWalkable(sofa.x, sofa.y - 8), isFalse);
        final clamped = b.runtime.clampToWalkable(sofa.x, sofa.y - 8);
        expect(b.runtime.isWalkable(clamped.x, clamped.y), isTrue);

        final table = b.plan.items.firstWhere(
          (i) => i.spriteId == 'prop_dining_table',
        );
        final tableCut = TownRoomBaker.bake(
          b.plan,
          TownTimeBlock.midday,
        ).cutouts.firstWhere((c) => c.name == 'prop_dining_table');
        final testX = table.x;
        final behindTableY = table.y - 20;
        final inFrontTableY = table.y + 2;
        expect(b.runtime.isWalkable(testX, behindTableY), isTrue);
        expect(b.runtime.isWalkable(testX, inFrontTableY), isTrue);

        final empty = shot(30, 330);
        final behindTable = shot(testX, behindTableY);
        final inFrontTable = shot(testX, inFrontTableY);
        var opaqueBehindDiff = 0;
        var opaqueInFrontDiff = 0;
        for (var sy = 0; sy < tableCut.sprite.h; sy++) {
          final py = tableCut.y + sy;
          for (var sx = 0; sx < tableCut.sprite.w; sx++) {
            if ((tableCut.sprite.px[sy * tableCut.sprite.w + sx] >> 24) < 128) {
              continue;
            }
            final px = tableCut.x + sx;
            if ((px - testX).abs() > 10) continue;
            final idx = py * 216 + px;
            if (behindTable[idx] != empty[idx]) opaqueBehindDiff++;
            if (inFrontTable[idx] != empty[idx]) opaqueInFrontDiff++;
          }
        }
        // Behind: opaque cutout table pixels cover the player; in front: player covers them.
        expect(opaqueBehindDiff, 0);
        expect(opaqueInFrontDiff, greaterThan(40));

        final infront = shot(sofa.x, sofa.y + 22);
        final x0 = (sofa.x - 12).round(), x1 = (sofa.x + 12).round();
        // In front of the sofa: the player covers the seat.
        final seatY0 = (sofa.y - 22).round(), seatY1 = (sofa.y - 8).round();
        expect(
          _diff(infront, empty, x0: x0, x1: x1, y0: seatY0, y1: seatY1),
          greaterThan(40),
        );
      },
    );
  });

  group('time, light and life', () {
    test('five time blocks give five different pictures', () {
      final seen = <int>{};
      for (final block in TownTimeBlock.values) {
        final r = render('family_house_living', block, cast: const []);
        seen.add(Object.hashAll(r.pix));
      }
      expect(seen.length, 5);
    });

    test('the lamp lights a warm pool when it is on', () {
      final lampFlag = TownVisualFlags.homeItemActiveFlag('item_lamp');
      final esContent = packs['es']!;
      final room = esContent.rooms['family_house_living']!;
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: esContent.pack,
        isHomeBuilding: true,
        worldSprites: world,
        initialBlock: TownTimeBlock.afternoon,
      );
      final w = bundle.pictureW;
      final h = bundle.pictureH;
      Uint32List renderLamp({required Set<String> flags}) {
        final engine = PpEngine(
          w: w,
          h: h,
          s: bundle.scene3d!.scale,
          originX: bundle.scene3d!.originX,
          originY: bundle.scene3d!.originY,
        );
        final out = Uint32List(w * h);
        bundle.renderFrame(
          engine: engine,
          display: out,
          frame: StoryFrame(w, h, 1),
          cam: [0, 0, w, h],
          snapshot: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
            timeBlock: TownTimeBlock.afternoon,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: esContent.pack,
          isHomeBuilding: true,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: room.sizeW * .5,
          playerY: room.sizeH * .9,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
        );
        return out;
      }

      final offPix = renderLamp(flags: const {});
      final onPix = renderLamp(flags: {lampFlag});
      final lamp = bundle.projectedRectForItemOrTouchArea('ta_fh_living_lamp')!;
      final x0 = (lamp.x - 40).round().clamp(0, w - 1),
          x1 = (lamp.x + lamp.w + 40).round().clamp(0, w),
          y0 = (lamp.y - 40).round().clamp(0, h - 1),
          y1 = (lamp.y + lamp.h + 120).round().clamp(0, h);
      expect(
        _diff(onPix, offPix, x0: x0, x1: x1, y0: y0, y1: y1, stride: w),
        greaterThan(60),
      );
      int lum(Uint32List p) {
        var s = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final c = p[y * w + x];
            s += (c & 255) + (c >> 8 & 255) + (c >> 16 & 255);
          }
        }
        return s;
      }

      expect(lum(onPix), greaterThan(lum(offPix)));
    });

    test('a frame is cheap: the median renderFrame tick is inside one 14 fps tick (the full budget)', () {
      final first = render('home_living', TownTimeBlock.midday);
      final times = <double>[];
      for (var t = 0; t < 100; t++) {
        final sw = Stopwatch()..start();
        render(
          'home_living',
          TownTimeBlock.midday,
          tick: t,
          reuse: first.bundle,
        );
        times.add(sw.elapsedMicroseconds / 1000);
      }
      times.sort();
      final median = times[times.length ~/ 2];
      const budget = 1000 / 14;
      // ignore: avoid_print
      print(
        'renderFrame tick: ${median.toStringAsFixed(2)} ms median over 100 ticks (budget ${budget.toStringAsFixed(1)} ms)',
      );
      // only the full budget is asserted, on the median: a busy runner does not make it flaky
      expect(median, lessThan(budget));
    });

    test('coqui_mascota draws the Meshy coqui', () {
      final c = packs['es']!;
      final room = c.rooms['family_house_patio']!;
      final withFrog = render(
        'family_house_patio',
        TownTimeBlock.morning,
        cast: const ['coqui_mascota'],
      );
      final without = render(
        'family_house_patio',
        TownTimeBlock.morning,
        cast: const [],
        reuse: withFrog.bundle,
      );
      final frog = world.sprite('ani_coqui')!;
      final light = TownLight.of(TownTimeBlock.morning);
      final greens = <int>{
        for (final c in frog.px)
          if ((c >> 24) != 0) light.apply(c) | 0xFF000000,
      };
      var found = 0;
      for (var i = 0; i < withFrog.pix.length; i++) {
        if (withFrog.pix[i] != without.pix[i] &&
            greens.contains(withFrog.pix[i])) {
          found++;
        }
      }
      expect(
        found,
        greaterThan(40),
        reason: 'pixels of ${room.id} that are the frog',
      );
    });

    test(
      'children are drawn at .8 of their baked height, adults as they are',
      () {
        Sprite cellOf(CharacterAppearance a) {
          final cell = CharacterCompositor.compose(
            pack: creators,
            rawAppearance: a,
            direction: CreatorDirection.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          return Sprite(creators.cellWidth, creators.cellHeight, cell);
        }

        int heightOf(Sprite s) {
          var y0 = s.h, y1 = -1;
          for (var y = 0; y < s.h; y++) {
            for (var x = 0; x < s.w; x++) {
              if ((s.px[y * s.w + x] >> 24) != 0) {
                y0 = y < y0 ? y : y0;
                y1 = y > y1 ? y : y1;
              }
            }
          }
          return y1 - y0 + 1;
        }

        final kidCell = cellOf(CreatorCatalog.defaultKidAppearance);
        final adultCell = cellOf(CreatorCatalog.defaultAdultAppearance);
        expect(TownRoomFx.isKidBody('body_child'), isTrue);
        expect(TownRoomFx.isKidBody('body_kid_dress'), isTrue);
        expect(TownRoomFx.isKidBody('body_casual_tee'), isFalse);
        final kid = TownRoomFx.kidSprite(kidCell, 'test|kid');
        expect(heightOf(kid), closeTo(heightOf(kidCell) * .8, 1.01));
        expect(
          identical(TownRoomFx.kidSprite(kidCell, 'test|kid'), kid),
          isTrue,
        );
        expect(heightOf(adultCell), greaterThan(heightOf(kid)));
      },
    );
  });
}
