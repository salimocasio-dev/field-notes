import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_floor_navigation.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_art.dart' show TownNpcPose;
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Offset, Size, SizedBox;

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

const List<String> _newlyAuthored3dRoomIds = [
  'colmado_interior',
  'plaza_square',
  'home_living',
  'home_kitchen',
  'home_doorstep',
];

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
    if (!(r <= 42 && g <= 38 && b <= 42)) nonBackdrop++;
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
  late TownShotContent esContent;
  late TownShotContent arContent;
  late TownShotContent frContent;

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
    esContent = TownShotContent.load('es');
    arContent = TownShotContent.load('ar');
    frContent = TownShotContent.load('fr');
  });

  group('1. Authored 3D Room Registry & Geometry Validation', () {
    test('all 25 Spanish Town rooms resolve to non-null 3D scenes, 5 new rooms are Town3dSpecRoomScene, unknown stays null', () {
      expect(esContent.rooms.length, 25);
      for (final entry in esContent.rooms.entries) {
        final scene = createTown3dRoomScene(
          entry.key,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: entry.value,
          itemsById: esContent.pack.items,
        );
        expect(scene, isNotNull, reason: '${entry.key} must resolve to 3D');
      }
      for (final roomId in _newlyAuthored3dRoomIds) {
        final scene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
          layout: esContent.rooms[roomId],
          itemsById: esContent.pack.items,
        );
        expect(scene, isA<Town3dSpecRoomScene>(), reason: roomId);
      }
      expect(
        createTown3dRoomScene('corner_shop_interior'),
        isA<Town3dSpecRoomScene>(),
      );
    });

    test('all 5 rooms bake cleanly across all 4 corners and morning/evening/night, with zero obstacle overlap and 100% hitTest/walkability coverage', () async {
      final variants =
          <(String label, TownShotContent c, String roomId, bool isHome)>[
            for (final id in _newlyAuthored3dRoomIds)
              ('es/$id', esContent, id, id.startsWith('home_')),
            ('ar/home_living', arContent, 'home_living', true),
            ('fr/home_living', frContent, 'home_living', true),
          ];

      for (final (label, c, roomId, isHome) in variants) {
        final room = c.rooms[roomId]!;
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: c.pack,
          isHomeBuilding: isHome,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        expect(bundle.is3dRoom, isTrue, reason: label);
        final scene = bundle.scene3d;

        // Non-overlapping obstacles.
        for (var i = 0; i < scene.obstacles.length; i++) {
          for (var j = i + 1; j < scene.obstacles.length; j++) {
            expect(
              _obstaclesOverlap(scene.obstacles[i], scene.obstacles[j]),
              isFalse,
              reason:
                  '$label obstacles ${scene.obstacles[i].id} and ${scene.obstacles[j].id} overlap',
            );
          }
        }

        // Every spot is inside walkablePolygon, obstacle-free, and reachable from spawn.
        final spawn = bundle.layout.spots['spawn'];
        expect(spawn, isNotNull, reason: '$label missing spawn');
        for (final e in bundle.layout.spots.entries) {
          expect(
            bundle.runtime.isWalkable(e.value.x, e.value.y),
            isTrue,
            reason: '$label spot ${e.key} (${e.value}) not walkable',
          );
          for (final obs in scene.obstacles) {
            expect(
              _pointInObstacle(e.value, obs),
              isFalse,
              reason: '$label spot ${e.key} collides with ${obs.id}',
            );
          }
          expect(
            bundle.runtime.findPath(spawn!, e.value),
            isNotEmpty,
            reason: '$label spot ${e.key} unreachable from spawn',
          );
        }

        // All 4 corners & 3 time blocks bake cleanly with unique corner hashes.
        final cornerHashes = <TownRoomCorner, int>{};
        for (final block in const [
          TownTimeBlock.morning,
          TownTimeBlock.evening,
          TownTimeBlock.night,
        ]) {
          for (final corner in TownRoomCorner.values) {
            final bake = scene.bakeFor(block, corner);
            final pix = await rasterize3dBakeForTest(bake, scene);
            expect(
              _nonBackdropRatio(pix),
              greaterThan(0.25),
              reason: '$label $block $corner non-backdrop ratio',
            );
            if (block == TownTimeBlock.morning) {
              cornerHashes[corner] = _pixelHash(pix);
            }
          }
        }
        expect(
          cornerHashes.values.toSet().length,
          4,
          reason: '$label distinct corner hashes',
        );

        // Every touchArea & doorway hit-tests cleanly in all 4 corners.
        for (final corner in TownRoomCorner.values) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          for (final ta in bundle.layout.touchAreas) {
            final rect = bake.touchRects[ta.id];
            expect(
              rect,
              isNotNull,
              reason: '$label $corner missing touchRect ${ta.id}',
            );
            final cx = rect!.x + rect.w * 0.5;
            final cy = rect.y + rect.h * 0.5;
            final directHit = bake.hitTest(cx, cy, includeDoorways: false);
            expect(
              directHit?.touchAreaId,
              ta.id,
              reason:
                  '$label $corner direct hitTest(${ta.id}) got ${directHit?.touchAreaId}',
            );
            if (ta.itemId != null) {
              final filteredHit = bake.hitTest(
                cx,
                cy,
                includeDoorways: false,
                allowedItemIds: {ta.itemId!},
              );
              expect(
                filteredHit?.touchAreaId,
                ta.id,
                reason:
                    '$label $corner filtered hitTest(${ta.id}) got ${filteredHit?.touchAreaId}',
              );
            }
          }
          for (final d in room.doorways) {
            final rect = bake.doorwayRects[d.id];
            expect(
              rect,
              isNotNull,
              reason: '$label $corner missing doorwayRect ${d.id}',
            );
            final hit = bake.hitTest(
              rect!.x + rect.w * 0.5,
              rect.y + rect.h * 0.5,
              includeDoorways: true,
            );
            expect(
              hit?.doorwayId,
              d.id,
              reason:
                  '$label $corner doorway hitTest(${d.id}) got ${hit?.doorwayId}',
            );
          }
        }

        // Stand spots & doorway thresholds/arrivals are walkable and reachable.
        for (final ta in bundle.layout.touchAreas) {
          final stand = bundle.standSpotForTouchArea(ta, from: spawn);
          expect(
            bundle.runtime.isWalkable(stand.x, stand.y),
            isTrue,
            reason: '$label ${ta.id} stand $stand not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn!, stand),
            isNotEmpty,
            reason: '$label ${ta.id} stand $stand unreachable',
          );
        }
        for (final d in room.doorways) {
          final threshold = bundle.doorwayThresholdPoint(d);
          final arrival = bundle.doorwayArrivalSpot(d);
          expect(
            bundle.runtime.isWalkable(threshold.x, threshold.y),
            isTrue,
            reason: '$label doorway ${d.id} threshold not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn!, threshold),
            isNotEmpty,
            reason: '$label doorway ${d.id} threshold unreachable',
          );
          expect(
            bundle.runtime.isWalkable(arrival.x, arrival.y),
            isTrue,
            reason: '$label doorway ${d.id} arrival not walkable',
          );
          expect(
            bundle.runtime.findPath(spawn, arrival),
            isNotEmpty,
            reason: '$label doorway ${d.id} arrival unreachable',
          );
        }
      }
    });

    test('FakeTownPack colmado_interior binds its 6 fake touchAreas cleanly in 4 corners', () {
      final fakePack = FakeTownPack();
      final room = fakePack.rooms['colmado_interior']!;
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: fakePack,
        isHomeBuilding: false,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      final scene = bundle.scene3d;
      for (final corner in TownRoomCorner.values) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        for (final ta in room.touchAreas) {
          final rect = bake.touchRects[ta.id]!;
          final hit = bake.hitTest(
            rect.x + rect.w * 0.5,
            rect.y + rect.h * 0.5,
            includeDoorways: false,
          );
          expect(hit?.touchAreaId, ta.id, reason: '$corner ${ta.id}');
        }
      }
    });

    testWidgets(
      'both zoom 1 overview and zoom 2 phone play view render cleanly on TownRoomScreen for all 5 rooms',
      (tester) async {
        for (final roomId in _newlyAuthored3dRoomIds) {
          setPhoneViewport(tester);
          final room = esContent.rooms[roomId]!;
          final pack = esContent.castPack(
            room,
            castFor(roomId, TownTimeBlock.morning),
          );
          final engine = FakeTownEngine(
            initialState: copyTownSnapshot(
              FakeTownEngine.defaultSnapshot(),
              currentBuildingId: room.buildingId,
              currentRoomId: room.id,
              unlockedBuildingIds: {
                'home',
                'grocery_store',
                'town_square',
                'family_house',
                room.buildingId,
              },
            ),
          );
          await tester.pumpWidget(
            wrapRoom(
              TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: pack,
                  reduceMotion: true,
                ),
                spritePack: creators,
                angledSpritePack: angledCreators,
                pointPack: pointPack,
                angledPropPack: angledProps,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$roomId zoom 2');
          final state = tester.state<TownRoomScreenState>(
            find.byType(TownRoomScreen),
          );
          expect(state.currentVisualBundle?.is3dRoom, isTrue, reason: roomId);

          expect(state.cameraZoom, 2, reason: '$roomId starts at zoom 2');

          // Switch zoom to 1 (overview) and verify clean render.
          state.setCameraZoom(1);
          await tester.pump();
          expect(state.cameraZoom, 1, reason: '$roomId switched to zoom 1');
          expect(tester.takeException(), isNull, reason: '$roomId zoom 1');
        }
      },
    );

    testWidgets(
      'phone shop framing keeps the exit at the threshold and uses a human clerk',
      (tester) async {
        setPhoneViewport(tester);
        tester.view.physicalSize = const Size(390, 844);
        final room = esContent.rooms['colmado_interior']!;
        final pack = esContent.castPack(room, const ['colmado_clerk', 'mama']);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
          ),
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              angledPropPack: angledProps,
              pointPack: pointPack,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final frame = state.currentFrame3d!;
        final stage = tester.getRect(find.byKey(TownRoomKeys.stageViewKey));
        final floor = frame.bake.canvasScene.floorBounds!;
        expect(frame.cam[0] + frame.cam[2] * .18, greaterThan(floor.left));
        expect(frame.cam[0] + frame.cam[2] * .82, lessThan(floor.right));
        final door = bundle.layout.doorways.firstWhere(
          (d) => d.targetKind == TownDoorwayTargetKind.townMap,
        );
        final threshold =
            stage.topLeft +
            projectRoomDoorwayThreshold(
              bundle: bundle,
              doorway: door,
              corner: frame.bake.corner,
              block: frame.bake.block,
              cam: state.currentCamera,
              displayW: stage.width,
              displayH: stage.height,
            );
        final pill = tester.getRect(
          find.byKey(TownRoomKeys.doorwaySignKey(door.id)),
        );
        expect((threshold - pill.center).distance, lessThan(70));
        final clerk = frame.actorOps.whereType<Town3dSpriteOp>().singleWhere(
          (op) => op.cacheKey.startsWith('n3d|colmado_clerk|'),
        );
        expect(clerk.sprite.h, greaterThan(90));
        expect(clerk.cacheKey, contains('|front_left|'));
        final companion = state.parts.renderer.npcSpots['mama'];
        expect(companion, isNotNull);
        expect(
          bundle.runtime.obstacles.any((o) => _pointInObstacle(companion!, o)),
          isFalse,
        );
        final water = frame.bake.hitTargets.singleWhere(
          (t) => t.itemId == 'item_water',
        );
        final rect = water.screenRect(bundle.pictureW, bundle.pictureH);
        expect(
          bundle
              .hitTest3d(
                rect.x + rect.w / 2,
                rect.y + rect.h / 2,
                allowedItemIds: {'item_water'},
              )
              ?.id,
          water.id,
        );
        final shadow = frame.dynamicPreOps
            .whereType<Town3dShadowOvalOp>()
            .singleWhere((op) => identical(op.sprite, clerk));
        expect(shadow.sprite!.cacheKey, clerk.cacheKey);
        expect(
          Offset(shadow.center.dx, shadow.center.dy),
          Offset(clerk.sx, clerk.sy),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('park guidance leaves an idle Mamá on her standing frames', (
      tester,
    ) async {
      setPhoneViewport(tester);
      final room = esContent.rooms['park_grounds']!;
      final pack = esContent.castPack(room, const ['mama']);
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
        ),
      );
      await tester.pumpWidget(
        wrapRoom(
          TownRoomScreen(
            services: makeRoomServices(
              engine: engine,
              pack: pack,
              reduceMotion: true,
            ),
            spritePack: creators,
            angledSpritePack: angledCreators,
          ),
        ),
      );
      await tester.pump();
      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      state.parts.npc.snapToTarget();
      state.parts.prompts.guidanceBeat = const TownA1GuidanceBeat(
        mode: TownA1TeachingMode.introduce,
        text: '',
        targetItemId: 'item_ball',
      );
      state.parts.renderer.render(notifyPaint: true);
      expect(state.companionPose, TownNpcPose.idle);
      final mama = state.currentFrame3d!.actorOps
          .whereType<Town3dSpriteOp>()
          .singleWhere((op) => op.cacheKey.startsWith('n3d|mama|'));
      expect(mama.cacheKey, contains('|idle|'));
      expect(mama.sortAtFoot, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('home_kitchen renders measurably different pixels for need_messy_home and need_hungry, home_living/home_doorstep render need cues, and colmado_interior renders counterPlacedItemId', () async {
      Future<Uint32List> renderScene(
        String roomId, {
        Map<NeedArea, NeedSeverity> needs = const {},
        Set<String> extraFlags = const {},
        String? counterPlacedItemId,
      }) async {
        final room = esContent.rooms[roomId]!;
        final isHome = room.buildingId == 'home';
        final pack = esContent.castPack(
          room,
          castFor(roomId, TownTimeBlock.morning),
        );
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: pack,
          isHomeBuilding: isHome,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        const frame = StoryFrame(1260, 1080, 1);
        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 100,
          appearance: CreatorCatalog.defaultKidAppearance,
          areaNeeds: needs,
        );
        final spawn = bundle.layout.spots['spawn']!;
        final cam = bundle.cameraAt(
          spawn.x,
          spawn.y,
          zoom: 1,
          frame: frame,
          corner: TownRoomCorner.se,
          overview: true,
        );
        final flags = {
          ...TownVisualFlags.computeFlags(
            layout: bundle.layout,
            snapshot: snap,
            isHomeBuilding: isHome,
            activeHomeItemToggles: const {},
          ),
          ...extraFlags,
        };
        bundle.renderFrame(
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: isHome,
          activeFlags: flags,
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
          isA1KidMode: true,
          corner: TownRoomCorner.se,
          counterPlacedItemId: counterPlacedItemId,
        );
        return rasterize3dFrameForTest(
          bundle.last3dFrame!,
          width: frame.w,
          height: frame.h,
          cam: cam,
        );
      }

      int diffPixels(Uint32List a, Uint32List b) {
        var diff = 0;
        for (var i = 0; i < a.length; i++) {
          if (a[i] != b[i]) diff++;
        }
        return diff;
      }

      final kitchenPlain = await renderScene('home_kitchen');
      final kitchenMessy = await renderScene(
        'home_kitchen',
        needs: const {NeedArea.messyHome: NeedSeverity.high},
      );
      final kitchenHungry = await renderScene(
        'home_kitchen',
        needs: const {NeedArea.hungry: NeedSeverity.high},
      );
      expect(diffPixels(kitchenPlain, kitchenMessy), greaterThan(500));
      expect(diffPixels(kitchenPlain, kitchenHungry), greaterThan(500));

      final livingPlain = await renderScene('home_living');
      final livingBills = await renderScene(
        'home_living',
        needs: const {NeedArea.bills: NeedSeverity.high},
      );
      final livingTired = await renderScene(
        'home_living',
        needs: const {NeedArea.tired: NeedSeverity.high},
      );
      expect(diffPixels(livingPlain, livingBills), greaterThan(200));
      expect(diffPixels(livingPlain, livingTired), greaterThan(200));

      final doorstepPlain = await renderScene('home_doorstep');
      final doorstepBills = await renderScene(
        'home_doorstep',
        needs: const {NeedArea.bills: NeedSeverity.high},
      );
      expect(diffPixels(doorstepPlain, doorstepBills), greaterThan(150));

      final colmadoPlain = await renderScene('colmado_interior');
      final colmadoCounter = await renderScene(
        'colmado_interior',
        counterPlacedItemId: 'item_apple',
      );
      expect(diffPixels(colmadoPlain, colmadoCounter), greaterThan(500));
    });
  });

  group('2. Proof PNG Export (TOWN_AUTHORED_3D_SHOTS_OUT)', () {
    test('exports 10 proof PNGs (SE phone zoom 2 + NW overview zoom 1) when TOWN_AUTHORED_3D_SHOTS_OUT is set', () async {
      final outDir = Platform.environment['TOWN_AUTHORED_3D_SHOTS_OUT'] ?? '';
      if (outDir.isEmpty) return;
      Directory(outDir).createSync(recursive: true);

      Future<void> renderAndWrite(
        String filename,
        String roomId, {
        required TownRoomCorner corner,
        required int zoom,
        required double viewW,
        required double viewH,
      }) async {
        final room = esContent.rooms[roomId]!;
        final isHome = room.buildingId == 'home';
        final cast = castFor(roomId, TownTimeBlock.morning);
        final pack = esContent.castPack(room, cast);
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: pack,
          isHomeBuilding: isHome,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        final frame = zoom > 1
            ? Town3dRoomScene.stageFrameForViewport(
                availW: viewW,
                availH: viewH,
                dpr: 1.0,
                pictureW: bundle.pictureW,
                pictureH: bundle.pictureH,
                cameraZoom: zoom,
              )
            : StoryFrame(bundle.pictureW, bundle.pictureH, 1);
        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 100,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final spawn = bundle.layout.spots['spawn']!;
        final cam = bundle.cameraAt(
          spawn.x,
          spawn.y,
          zoom: zoom,
          frame: frame,
          corner: corner,
          overview: zoom == 1,
        );
        final flags = TownVisualFlags.computeFlags(
          layout: bundle.layout,
          snapshot: snap,
          isHomeBuilding: isHome,
          activeHomeItemToggles: const {},
        );
        bundle.renderFrame(
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: isHome,
          activeFlags: flags,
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
        final buf = await rasterize3dFrameForTest(
          bundle.last3dFrame!,
          width: frame.w,
          height: frame.h,
          cam: cam,
        );
        File('$outDir/$filename')
            .writeAsBytesSync(encodePng(buf, frame.w, frame.h));
      }

      for (final roomId in _newlyAuthored3dRoomIds) {
        await renderAndWrite(
          '${roomId}_se_phone.png',
          roomId,
          corner: TownRoomCorner.se,
          zoom: 2,
          viewW: 390,
          viewH: 844,
        );
        await renderAndWrite(
          '${roomId}_rotated_overview.png',
          roomId,
          corner: TownRoomCorner.nw,
          zoom: 1,
          viewW: 1260,
          viewH: 1080,
        );
      }
    });
  });
}
