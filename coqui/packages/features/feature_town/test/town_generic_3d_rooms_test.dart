import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_floor_navigation.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

int _pixelHash(Uint32List pix) {
  var h = 0x811c9dc5;
  for (var i = 0; i < pix.length; i += 17) {
    h = ((h ^ pix[i]) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

double _nonBackdropRatio(Uint32List buf) {
  var nonBackdrop = 0;
  for (final px in buf) {
    final r = px & 0xFF;
    final g = (px >> 8) & 0xFF;
    final b = (px >> 16) & 0xFF;
    final isBackdrop = r <= 42 && g <= 38 && b <= 42;
    if (!isBackdrop) nonBackdrop++;
  }
  return nonBackdrop / buf.length;
}

bool _obstaclesOverlap(TownObstacleRect a, TownObstacleRect b) {
  const eps = 1e-6;
  return a.left < b.right - eps &&
      a.right > b.left + eps &&
      a.top < b.bottom - eps &&
      a.bottom > b.top + eps;
}

bool _pointInObstacle(TownPoint p, TownObstacleRect o) =>
    p.x >= o.left && p.x <= o.right && p.y >= o.top && p.y <= o.bottom;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late TownShotContent content;

  setUpAll(() {
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  group('1. All 14 Generic 3D Rooms', () {
    test('registry resolves all 14 generic rooms and falls back to generic Town3dSpecRoomScene for unknown rooms', () {
      expect(generic3dTownRoomIds.length, 14);
      for (final roomId in generic3dTownRoomIds) {
        final room = content.rooms[roomId]!;
        final scene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: room,
          itemsById: content.pack.items,
        );
        expect(scene, isA<Town3dSpecRoomScene>(), reason: roomId);
      }
      expect(
        createTown3dRoomScene('corner_shop_interior'),
        isA<Town3dSpecRoomScene>(),
      );
    });

    test('all 14 rooms bake validly in 4 corners with non-overlapping obstacles, reachable spots, touchAreas, and doorways', () async {
      for (final roomId in generic3dTownRoomIds) {
        final room = content.rooms[roomId]!;
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: content.pack,
          isHomeBuilding: false,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );

        expect(bundle.is3dRoom, isTrue, reason: roomId);
        final scene = bundle.scene3d;

        // All solid obstacles must be mutually non-overlapping.
        for (var i = 0; i < scene.obstacles.length; i++) {
          for (var j = i + 1; j < scene.obstacles.length; j++) {
            expect(
              _obstaclesOverlap(scene.obstacles[i], scene.obstacles[j]),
              isFalse,
              reason:
                  '$roomId obstacles ${scene.obstacles[i].id} and ${scene.obstacles[j].id} overlap',
            );
          }
        }

        // Spawn and all spots are strictly walkable, obstacle-free, and reachable from spawn.
        final spawn = bundle.layout.spots['spawn'];
        expect(spawn, isNotNull, reason: '$roomId must have spawn');
        for (final entry in bundle.layout.spots.entries) {
          final pt = entry.value;
          expect(
            bundle.runtime.isWalkable(pt.x, pt.y),
            isTrue,
            reason: '$roomId spot ${entry.key} ($pt) must be walkable',
          );
          for (final obs in scene.obstacles) {
            expect(
              _pointInObstacle(pt, obs),
              isFalse,
              reason:
                  '$roomId spot ${entry.key} ($pt) collides with obstacle ${obs.id}',
            );
          }
          expect(
            bundle.runtime.findPath(spawn!, pt),
            isNotEmpty,
            reason:
                '$roomId spot ${entry.key} ($pt) must be reachable from spawn',
          );
        }

        // All 4 corners bake cleanly, deterministically, and hit-test every touchArea & doorway.
        final cornerHashes = <TownRoomCorner, int>{};
        for (final corner in TownRoomCorner.values) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          final pix = await rasterize3dBakeForTest(bake, scene);
          expect(
            _nonBackdropRatio(pix),
            greaterThan(0.15),
            reason: '$roomId $corner non-backdrop ratio',
          );
          cornerHashes[corner] = _pixelHash(pix);

          for (final ta in bundle.layout.touchAreas) {
            final rect = bake.touchRects[ta.id];
            expect(
              rect,
              isNotNull,
              reason: '$roomId $corner missing touchRect for ${ta.id}',
            );
            final cx = rect!.x + rect.w * 0.5;
            final cy = rect.y + rect.h * 0.5;
            final hit = bake.hitTest(cx, cy, includeDoorways: false);
            expect(
              hit?.touchAreaId,
              ta.id,
              reason:
                  '$roomId $corner center hitTest for ${ta.id} returned ${hit?.touchAreaId}',
            );
          }

          for (final d in room.doorways) {
            final rect = bake.doorwayRects[d.id];
            expect(
              rect,
              isNotNull,
              reason: '$roomId $corner missing doorwayRect for ${d.id}',
            );
            final cx = rect!.x + rect.w * 0.5;
            final cy = rect.y + rect.h * 0.5;
            final hit = bake.hitTest(cx, cy, includeDoorways: true);
            expect(
              hit?.doorwayId,
              d.id,
              reason:
                  '$roomId $corner center hitTest for doorway ${d.id} returned ${hit?.doorwayId}',
            );
          }
        }

        // Verify deterministic bake on a fresh scene instance.
        final repeatScene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: room,
          itemsById: content.pack.items,
        );
        final seRepeat = repeatScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        expect(
          _pixelHash(await rasterize3dBakeForTest(seRepeat, repeatScene)),
          cornerHashes[TownRoomCorner.se],
          reason: '$roomId SE bake must be deterministic',
        );

        // Verify stand spots for touchAreas & doorway threshold/arrival spots are walkable & reachable.
        for (final ta in bundle.layout.touchAreas) {
          final stand = bundle.standSpotForTouchArea(ta, from: spawn);
          expect(
            bundle.runtime.isWalkable(stand.x, stand.y),
            isTrue,
            reason: '$roomId touchArea ${ta.id} stand spot $stand not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn!, stand),
            isNotEmpty,
            reason:
                '$roomId touchArea ${ta.id} stand spot $stand not reachable',
          );
        }
        for (final d in room.doorways) {
          final threshold = bundle.doorwayThresholdPoint(d);
          final arrival = bundle.doorwayArrivalSpot(d);
          expect(
            bundle.runtime.isWalkable(threshold.x, threshold.y),
            isTrue,
            reason: '$roomId doorway ${d.id} threshold $threshold not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn!, threshold),
            isNotEmpty,
            reason:
                '$roomId doorway ${d.id} threshold $threshold not reachable',
          );
          expect(
            bundle.runtime.isWalkable(arrival.x, arrival.y),
            isTrue,
            reason: '$roomId doorway ${d.id} arrival $arrival not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn, arrival),
            isNotEmpty,
            reason: '$roomId doorway ${d.id} arrival $arrival not reachable',
          );
        }
      }
    });
  });

  group('2. Archetype Templates, Multi-Doorways, Overrides & Custom Sizes', () {
    test('generic3dTemplateKind and generic3dRoomSpec support all 3 archetypes, multi-direction doorways, propIdOverrides, and custom dimensions', () async {
      final homeLayout = TownRoomLayout(
        id: 'custom_home_study',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 324,
        sizeH: 576,
        spots: const {'spawn': (x: 162.0, y: 490.0)},
        touchAreas: const [
          TownTouchArea(
            id: 'ta_lamp',
            itemId: 'item_lamp',
            x: 20,
            y: 100,
            w: 40,
            h: 30,
          ),
          TownTouchArea(
            id: 'ta_custom_override',
            itemId: 'item_sky',
            x: 70,
            y: 100,
            w: 40,
            h: 30,
          ),
          TownTouchArea(
            id: 'ta_portrait',
            itemId: 'item_mom',
            x: 120,
            y: 100,
            w: 40,
            h: 30,
          ),
        ],
        doorways: [
          TownRoomDoorway(
            id: 'door_n',
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'hall',
            x: 90,
            y: 80,
            w: 40,
            h: 40,
            direction: TownDoorwayDirection.north,
          ),
          TownRoomDoorway(
            id: 'door_s',
            targetKind: TownDoorwayTargetKind.townMap,
            x: 90,
            y: 520,
            w: 40,
            h: 40,
            direction: TownDoorwayDirection.south,
          ),
          TownRoomDoorway(
            id: 'door_w',
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'west_room',
            x: 10,
            y: 280,
            w: 30,
            h: 40,
            direction: TownDoorwayDirection.west,
          ),
          TownRoomDoorway(
            id: 'door_e',
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'east_room',
            x: 280,
            y: 280,
            w: 30,
            h: 40,
            direction: TownDoorwayDirection.east,
          ),
          TownRoomDoorway(
            id: 'door_exit',
            targetKind: TownDoorwayTargetKind.townMap,
            x: 150,
            y: 520,
            w: 40,
            h: 40,
            direction: TownDoorwayDirection.exit,
          ),
        ],
      );

      expect(
        generic3dTemplateKind(homeLayout, TownRoomArchetype.home),
        Town3dShellKind.home,
      );
      expect(
        generic3dTemplateKind(homeLayout, TownRoomArchetype.shop),
        Town3dShellKind.shop,
      );
      expect(
        generic3dTemplateKind(homeLayout, TownRoomArchetype.plaza),
        Town3dShellKind.outdoor,
      );

      final hashes = <TownRoomArchetype, int>{};
      for (final arch in TownRoomArchetype.values) {
        final spec = generic3dRoomSpec(
          homeLayout,
          arch,
          itemsById: content.pack.items,
          propIdOverrides: const {'ta_custom_override': 'prop_mug'},
        );
        expect(spec.floorSpace.minLx, closeTo(20.0 * 1.5, 1e-6));
        expect(spec.floorSpace.maxLx, closeTo(196.0 * 1.5, 1e-6));
        expect(spec.floorSpace.minLy, closeTo(194.0 * 1.5, 1e-6));
        expect(spec.floorSpace.maxLy, closeTo(368.0 * 1.5, 1e-6));

        final overrideProp = spec.props.firstWhere(
          (p) => p.id == 'ta_custom_override',
        );
        expect(overrideProp.propId, 'prop_mug');

        final scene = Town3dSpecRoomScene(
          spec: spec,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        for (final corner in TownRoomCorner.values) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          if (corner == TownRoomCorner.se) {
            hashes[arch] = _pixelHash(
              await rasterize3dBakeForTest(bake, scene),
            );
          }
          for (final d in homeLayout.doorways) {
            final rect = bake.doorwayRects[d.id]!;
            final hit = bake.hitTest(
              rect.x + rect.w * 0.5,
              rect.y + rect.h * 0.5,
              includeDoorways: true,
            );
            expect(hit?.doorwayId, d.id, reason: '$arch $corner ${d.id}');
          }
          for (final ta in homeLayout.touchAreas) {
            final rect = bake.touchRects[ta.id]!;
            final hit = bake.hitTest(
              rect.x + rect.w * 0.5,
              rect.y + rect.h * 0.5,
              includeDoorways: false,
            );
            expect(hit?.touchAreaId, ta.id, reason: '$arch $corner ${ta.id}');
          }
        }
      }

      // Each archetype produces visually distinct geometry.
      expect(hashes.values.toSet().length, 3);
    });
  });

  group('3. Proof PNG Export (gated on TOWN_GENERIC_3D_PROOF_DIR)', () {
    test(
      'exports archetype proof PNGs when TOWN_GENERIC_3D_PROOF_DIR is set',
      () async {
        final outDir = Platform.environment['TOWN_GENERIC_3D_PROOF_DIR'] ?? '';
        if (outDir.isEmpty) return;
        Directory(outDir).createSync(recursive: true);

        // 1. Home archetype (SE & SW)
        final homeLayout = TownRoomLayout(
          id: 'generic_home_proof',
          buildingId: 'family_house',
          level: CefrLevel.a1,
          sizeW: 216,
          sizeH: 384,
          spots: const {'spawn': (x: 108.0, y: 334.0)},
          touchAreas: const [
            TownTouchArea(
              id: 'ta_lamp',
              itemId: 'item_lamp',
              x: 20,
              y: 90,
              w: 30,
              h: 24,
            ),
            TownTouchArea(
              id: 'ta_radio',
              itemId: 'item_music',
              x: 60,
              y: 90,
              w: 30,
              h: 24,
            ),
            TownTouchArea(
              id: 'ta_coffee',
              itemId: 'item_coffee',
              x: 100,
              y: 90,
              w: 30,
              h: 24,
            ),
            TownTouchArea(
              id: 'ta_flower',
              itemId: 'item_flower',
              x: 140,
              y: 90,
              w: 30,
              h: 24,
            ),
            TownTouchArea(
              id: 'ta_mom',
              itemId: 'item_mom',
              x: 180,
              y: 90,
              w: 30,
              h: 24,
            ),
          ],
          doorways: [
            TownRoomDoorway(
              id: 'exit_to_town_map',
              targetKind: TownDoorwayTargetKind.townMap,
              x: 70,
              y: 348,
              w: 76,
              h: 36,
              direction: TownDoorwayDirection.exit,
            ),
          ],
        );
        final homeScene = Town3dSpecRoomScene(
          spec: generic3dRoomSpec(
            homeLayout,
            TownRoomArchetype.home,
            itemsById: content.pack.items,
          ),
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        for (final pair in const [
          ('home_archetype_se.png', TownRoomCorner.se),
          ('home_archetype_sw.png', TownRoomCorner.sw),
        ]) {
          final bake = homeScene.bakeFor(TownTimeBlock.morning, pair.$2);
          final pix = await rasterize3dBakeForTest(bake, homeScene);
          File(
            '$outDir/${pair.$1}',
          ).writeAsBytesSync(encodePng(pix, homeScene.width, homeScene.height));
        }

        // 2. Real generic rooms rendered via TownRoomVisualBundle (overview 1260x1080)
        Future<void> exportRoomShot(
          String filename,
          String roomId,
          TownRoomCorner corner,
        ) async {
          final room = content.rooms[roomId]!;
          final castIds = [
            for (final k in room.spots.keys)
              if (k != 'spawn' &&
                  k != 'mama_spot' &&
                  content.npcs.containsKey(k))
                k,
          ];
          final pack = content.castPack(room, castIds);
          final bundle = TownRoomVisualBundle.build(
            layout: room,
            pack: pack,
            isHomeBuilding: false,
            pointPack: pointPack,
            angledPropPack: angledProps,
          );
          final snap = TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            areaNeeds: const {},
            buildingNeeds: const {},
            slumpTier: SlumpTier.none,
            money: 100,
            appearance: CreatorCatalog.defaultKidAppearance,
          );
          const frame = StoryFrame(1260, 1080, 1);
          final cam = [0, 0, bundle.pictureW, bundle.pictureH];
          final spawn = bundle.layout.spots['spawn']!;
          bundle.renderFrame(
            frame: frame,
            cam: cam,
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: const {'time_morning'},
            activeHomeItemToggles: const {},
            playerX: spawn.x,
            playerY: spawn.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
            angledSpritePack: angledCreators,
            playerWorldYaw: corner.yaw + math.pi * 0.5,
            isA1KidMode: true,
            corner: corner,
          );
          final buf = await rasterize3dFrameForTest(bundle.last3dFrame!);
          File('$outDir/$filename')
              .writeAsBytesSync(encodePng(buf, frame.w, frame.h));
        }

        await exportRoomShot(
          'shop_diner_se.png',
          'diner_interior',
          TownRoomCorner.se,
        );
        await exportRoomShot(
          'shop_diner_nw.png',
          'diner_interior',
          TownRoomCorner.nw,
        );
        await exportRoomShot(
          'shop_bank_se.png',
          'bank_lobby',
          TownRoomCorner.se,
        );
        await exportRoomShot(
          'outdoor_beach_shade_se.png',
          'beach_shade',
          TownRoomCorner.se,
        );
        await exportRoomShot(
          'outdoor_park_path_se.png',
          'park_path',
          TownRoomCorner.se,
        );
        await exportRoomShot(
          'outdoor_fort_approach_se.png',
          'fort_approach',
          TownRoomCorner.se,
        );
        await exportRoomShot(
          'outdoor_bus_stop_se.png',
          'bus_stop_platform',
          TownRoomCorner.se,
        );
      },
    );
  });
}
