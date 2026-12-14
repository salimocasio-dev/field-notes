import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_sprite.dart';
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
  late CreatorSpritePack angledCreators;
  final packs = <String, TownShotContent>{};

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    for (final l in const ['es', 'fr', 'ar']) {
      packs[l] = TownShotContent.load(l);
    }
  });

  Future<RenderedRoom> render(
    String id,
    TownTimeBlock block, {
    List<String>? cast,
    int tick = 0,
    Set<String> flags = const {},
    TownRoomVisualBundle? reuse,
    CharacterAppearance? kid,
  }) {
    final c = packs['es']!;
    return renderRoomAsync(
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
    test('authored and generic 3D rooms build non-empty 3D scenes', () {
      final c = packs['es']!;
      for (final room in c.rooms.values) {
        final isHome =
            room.buildingId == 'family_house' || room.buildingId == 'home';
        final archetype = TownRoomArt.classifyArchetype(
          layout: room,
          isHomeBuilding: isHome,
        );
        final scene = createTown3dRoomScene(
          room.id,
          layout: room,
          archetype: archetype,
        );
        final bake = scene.bakeFor(TownTimeBlock.midday, TownRoomCorner.se);
        expect(bake.canvasScene.interior, isNotEmpty, reason: room.id);
      }
      final layout = c.rooms['family_house_living']!;
      for (final arch in TownRoomArchetype.values) {
        final spec = generic3dRoomSpec(layout, arch);
        expect(spec.props, isNotEmpty, reason: arch.name);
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

    test('every touch area of the es, fr and ar rooms has 3D geometry and valid layout bounds', () {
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
          final bake = b.scene3d.bakeFor(
            TownTimeBlock.midday,
            TownRoomCorner.se,
          );
          for (final ta in b.layout.touchAreas) {
            final why = '$lang ${room.id} ${ta.id}';
            expect(ta.x, greaterThanOrEqualTo(0), reason: why);
            expect(ta.y, greaterThanOrEqualTo(0), reason: why);
            expect(ta.x + ta.w, lessThanOrEqualTo(room.sizeW), reason: why);
            expect(ta.y + ta.h, lessThanOrEqualTo(room.sizeH), reason: why);
            expect(ta.w, greaterThanOrEqualTo(24), reason: why);
            expect(ta.h, greaterThanOrEqualTo(24), reason: why);
            final r = bake.touchRects[ta.id];
            expect(r, isNotNull, reason: '$why has no 3D art');
            expect(r!.w, greaterThan(0), reason: '$why has no rectangle');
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

    test('every room of the three packs builds at its own size in all five blocks without throwing', () async {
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
            final r = await renderRoomAsync(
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

    test('a compact layout and a bundle built before the sprites arrived both still render', () async {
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
        final r = await renderRoomAsync(
          content: c,
          room: tiny,
          world: w,
          creators: creators,
          block: TownTimeBlock.midday,
          reuse: b,
          frame: const StoryFrame(90, 120, 1),
        );
        expect(distinctColours(r.pix), greaterThan(10));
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
        '$id has many colours, varied depth ops, and its named props in the 3D frame',
        () async {
          final c = packs['es']!;
          final room = c.rooms[id]!;
          final b = TownRoomVisualBundle.build(
            layout: room,
            pack: c.castPack(room, const []),
            isHomeBuilding: room.buildingId == 'home',
            worldSprites: world,
            initialBlock: TownTimeBlock.midday,
          );
          expect(b.is3dRoom, isTrue);
          b.renderFrame(
            frame: StoryFrame(b.pictureW, b.pictureH, 1),
            cam: [0, 0, b.pictureW, b.pictureH],
            snapshot: TownSnapshot(
              currentBuildingId: room.buildingId,
              currentRoomId: room.id,
              timeBlock: TownTimeBlock.midday,
              townDay: 1,
              money: 1,
              appearance: CreatorCatalog.defaultKidAppearance,
            ),
            pack: c.castPack(room, const []),
            isHomeBuilding: room.buildingId == 'home',
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: b.layout.spots['spawn']!.x,
            playerY: b.layout.spots['spawn']!.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
          );
          final pix = await rasterize3dFrameForTest(b.last3dFrame!);
          expect(distinctColours(pix), greaterThan(700));
          final bake3d = b.scene3d.bakeFor(
            TownTimeBlock.midday,
            TownRoomCorner.se,
          );
          final depths = <double>{
            for (final op in bake3d.canvasScene.interior)
              double.parse(op.sortDepth.toStringAsFixed(2)),
          };
          expect(depths.length, greaterThan(15));
          for (final ta in room.touchAreas) {
            final rect = bake3d.touchRects[ta.id];
            expect(rect, isNotNull, reason: '$id missing ${ta.id}');
            expect(rect!.w, greaterThan(4));
            expect(rect.h, greaterThan(4));
          }
        },
      );
    }

    test('the clerk stands behind the counter: the lower body is occluded by the counter, the chest shows', () async {
      final c = packs['es']!;
      final room = c.rooms['colmado_interior']!;
      final packWith = c.castPack(room, const ['colmado_clerk']);
      final b = TownRoomVisualBundle.build(
        layout: room,
        pack: packWith,
        isHomeBuilding: false,
        worldSprites: world,
        initialBlock: TownTimeBlock.midday,
      );
      Future<Uint32List> shot(List<String> cast) {
        final p = c.castPack(room, cast);
        b.renderFrame(
          frame: StoryFrame(b.pictureW, b.pictureH, 1),
          cam: [0, 0, b.pictureW, b.pictureH],
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 1,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: p,
          isHomeBuilding: false,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: b.layout.spots['spawn']!.x,
          playerY: b.layout.spots['spawn']!.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
        );
        return rasterize3dFrameForTest(b.last3dFrame!);
      }

      final with_ = await shot(const ['colmado_clerk']);
      final without = await shot(const []);
      final spot = b.scene3d.roomSafeSpots['colmado_clerk']!;
      final proj = b.projectFloorPoint(
        spot.x,
        spot.y,
        block: TownTimeBlock.midday,
      );
      final cx = proj.x.round();
      final cy = proj.y.round();
      // Feet behind the 3D counter are occluded; head/upper chest above counter top shows.
      expect(
        _diff(
          with_,
          without,
          x0: cx - 10,
          x1: cx + 10,
          y0: cy - 12,
          y1: cy + 2,
          stride: b.pictureW,
        ),
        0,
      );
      expect(
        _diff(
          with_,
          without,
          x0: cx - 16,
          x1: cx + 16,
          y0: cy - 155,
          y1: cy - 95,
          stride: b.pictureW,
        ),
        greaterThan(30),
      );
    });

    test('solid sofa blocks feet and player depth-sorts behind/in front of furniture in 3D', () {
      final c = packs['es']!;
      final room = c.rooms['home_living']!;
      final pack = c.castPack(room, const []);
      final b = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        initialBlock: TownTimeBlock.midday,
      );
      final sofaObs = b.runtime.obstacles.firstWhere(
        (o) => o.id == 'prop_sofa',
      );
      final sofaCx = (sofaObs.left + sofaObs.right) * 0.5;
      final sofaCy = (sofaObs.top + sofaObs.bottom) * 0.5;
      expect(b.runtime.isWalkable(sofaCx, sofaCy), isFalse);
      final clamped = b.runtime.clampToWalkable(sofaCx, sofaCy);
      expect(b.runtime.isWalkable(clamped.x, clamped.y), isTrue);

      final tableObs = b.runtime.obstacles.firstWhere(
        (o) => o.id == 'prop_dining_table',
      );
      final testX = (tableObs.left + tableObs.right) * 0.5;
      final behindTableY = tableObs.top - 8.0;
      final inFrontTableY = tableObs.bottom + 8.0;
      expect(b.runtime.isWalkable(testX, behindTableY), isTrue);
      expect(b.runtime.isWalkable(testX, inFrontTableY), isTrue);

      final behindDepth = b.scene3d
          .projectFloor(testX, behindTableY, TownRoomCorner.se)
          .d;
      final inFrontDepth = b.scene3d
          .projectFloor(testX, inFrontTableY, TownRoomCorner.se)
          .d;
      expect(inFrontDepth, greaterThan(behindDepth));
    });
  });

  group('time, light and life', () {
    test('five time blocks give five different pictures', () async {
      final seen = <int>{};
      for (final block in TownTimeBlock.values) {
        final r = await render('family_house_living', block, cast: const []);
        seen.add(Object.hashAll(r.pix));
      }
      expect(seen.length, 5);
    });

    test('the lamp lights a warm pool when it is on', () async {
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
      Future<Uint32List> renderLamp({required Set<String> flags}) {
        bundle.renderFrame(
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
          angledSpritePack: angledCreators,
        );
        return rasterize3dFrameForTest(bundle.last3dFrame!);
      }

      final offPix = await renderLamp(flags: const {});
      final onPix = await renderLamp(flags: {lampFlag});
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
      final c = packs['es']!;
      final realHome = c.rooms['home_living']!;
      final home2d = TownRoomLayout(
        id: 'test_2d_home_living',
        buildingId: realHome.buildingId,
        level: realHome.level,
        sizeW: realHome.sizeW,
        sizeH: realHome.sizeH,
        spots: realHome.spots,
        touchAreas: realHome.touchAreas,
        signAnchors: realHome.signAnchors,
        walkablePolygon: realHome.walkablePolygon,
        dynamicOverlays: realHome.dynamicOverlays,
      );
      final first = renderRoom(
        content: c,
        room: home2d,
        world: world,
        creators: creators,
        block: TownTimeBlock.midday,
      );
      final times = <double>[];
      for (var t = 0; t < 100; t++) {
        final sw = Stopwatch()..start();
        renderRoom(
          content: c,
          room: home2d,
          world: world,
          creators: creators,
          block: TownTimeBlock.midday,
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

    test('coqui_mascota draws the Meshy coqui', () async {
      final c = packs['es']!;
      final room = c.rooms['family_house_patio']!;
      final withFrog = await render(
        'family_house_patio',
        TownTimeBlock.morning,
        cast: const ['coqui_mascota'],
      );
      final without = await render(
        'family_house_patio',
        TownTimeBlock.morning,
        cast: const [],
        reuse: withFrog.bundle,
      );
      var found = 0;
      for (var i = 0; i < withFrog.pix.length; i++) {
        final px = withFrog.pix[i];
        if (px != without.pix[i]) {
          final r = px & 0xFF;
          final g = (px >> 8) & 0xFF;
          final b = (px >> 16) & 0xFF;
          if (g > r + 10 && g > b + 10) found++;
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
        expect(heightOf(kid), closeTo(heightOf(kidCell) * .8, 2.0));
        expect(
          identical(TownRoomFx.kidSprite(kidCell, 'test|kid'), kid),
          isTrue,
        );
        expect(heightOf(adultCell), greaterThan(heightOf(kid)));
      },
    );
  });
}
