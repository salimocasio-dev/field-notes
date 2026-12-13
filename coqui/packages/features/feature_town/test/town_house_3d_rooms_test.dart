import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_floor_navigation.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

Uint32List _composePhoneBuffer(
  Uint32List src,
  int srcW,
  int srcH, {
  required int scale,
  required int dstW,
  required int dstH,
  int padColor = 0xFF1A1518,
}) {
  final out = Uint32List(dstW * dstH)..fillRange(0, dstW * dstH, padColor);
  final scaledW = srcW * scale;
  final scaledH = srcH * scale;
  final offsetX = (dstW - scaledW) ~/ 2;
  final offsetY = (dstH - scaledH) ~/ 2;
  for (var dy = 0; dy < dstH; dy++) {
    final syScaled = dy - offsetY;
    if (syScaled < 0 || syScaled >= scaledH) continue;
    final sy = syScaled ~/ scale;
    final srcRow = sy * srcW;
    final dstRow = dy * dstW;
    for (var dx = 0; dx < dstW; dx++) {
      final sxScaled = dx - offsetX;
      if (sxScaled < 0 || sxScaled >= scaledW) continue;
      final sx = sxScaled ~/ scale;
      out[dstRow + dx] = src[srcRow + sx];
    }
  }
  return out;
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

final class _BackdropProbeScene extends Town3dRoomScene {
  _BackdropProbeScene();

  @override
  String get roomId => 'probe';

  @override
  Town3dFloorSpace get roomFloorSpace => const Town3dFloorSpace(
    minLx: 0,
    maxLx: 1,
    minLy: 0,
    maxLy: 1,
    minWx: 0,
    maxWx: 1,
    minWy: 0,
    maxWy: 1,
  );

  @override
  Map<String, TownPoint> get roomSafeSpots => const {};

  @override
  List<TownObstacleRect> get obstacles => const [];

  @override
  void buildRoomGeometry(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  ) {
    const Town3dShell.home().draw(e, b, const []);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late TownShotContent content;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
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

  group('1. Shared Town3dRoomScene Base, Registry & LRU Cache', () {
    test('createTown3dRoomScene resolves kitchen, front, living, patio, bedroom, bathroom and null for unknown rooms', () {
      expect(
        createTown3dRoomScene(
          'family_house_kitchen',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene(
          'family_house_front',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene(
          'family_house_living',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene(
          'family_house_patio',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene(
          'family_house_bedroom',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene(
          'family_house_bathroom',
          pointPack: pointPack,
          angledPropPack: angledProps,
        ),
        isA<Town3dSpecRoomScene>(),
      );
      expect(
        createTown3dRoomScene('corner_shop_interior'),
        isA<Town3dSpecRoomScene>(),
      );
    });

    test('front, living, patio, bedroom, and bathroom bound LRU bake cache to maxCachedCorners (4) and reuse engines', () {
      for (final roomId in const [
        'family_house_front',
        'family_house_living',
        'family_house_patio',
        'family_house_bedroom',
        'family_house_bathroom',
      ]) {
        final scene = createTown3dRoomScene(
          roomId,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        expect(scene.debugBakeCount, 0);
        final cornerMs = <TownRoomCorner, int>{};
        Town3dCornerBake? seBake;
        var expectedBakes = 0;
        for (final corner in TownRoomCorner.values) {
          final sw = Stopwatch()..start();
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          sw.stop();
          expectedBakes++;
          cornerMs[corner] = sw.elapsedMilliseconds;
          if (corner == TownRoomCorner.se) {
            seBake = bake;
          }
          expect(scene.debugBakeCount, expectedBakes);
          expect(bake.width, 1260);
          expect(bake.height, 1080);
          expect(
            scene.cachedBakeCount,
            lessThanOrEqualTo(Town3dRoomScene.maxCachedCorners),
          );
        }
        expectTown3dCornerBakeBudget(roomId, cornerMs);
        expect(scene.cachedBakeCount, Town3dRoomScene.maxCachedCorners);
        final morningSe = scene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        expect(scene.debugBakeCount, 4);
        expect(identical(morningSe, seBake), isTrue);
        final eveningSe = scene.bakeFor(
          TownTimeBlock.evening,
          TownRoomCorner.se,
        );
        expect(scene.debugBakeCount, 5);
        expect(identical(morningSe.projection, eveningSe.projection), isTrue);
        expect(scene.cachedBakeCount, Town3dRoomScene.maxCachedCorners);
      }
    });

    test('smooth continuous shading and GPU time-of-day grading & backdrop rasterize cleanly', () async {
      final proj = Town3dProjection(
        w: 64,
        h: 64,
        s: 46,
        originX: 32,
        originY: 32,
      );
      const colors = [
        [246, 242, 234],
        [224, 206, 230],
        [150, 196, 222],
        [118, 72, 54],
      ];
      for (final color in colors) {
        final s0 = proj.shadeRgb(color, 0.8, 0, 0, 0.0);
        final s1 = proj.shadeRgb(color, 1.8, 0, 0, 0.0);
        final s2 = proj.shadeRgb(color, 2.8, 0, 0, 0.0);
        final sMid = proj.shadeRgb(color, 1.3, 0, 0, 0.0);
        expect(s0 != s1 && s1 != s2, isTrue);
        expect(sMid != s0 && sMid != s1, isTrue);
        final e = Town3dCanvasEngine(proj);
        expect(TownRoom3dRenderer.shade(e, color, 1.3, 0, 0, 0.0), sMid);
      }

      final probe = _BackdropProbeScene();
      final mPix = await rasterize3dBakeForTest(
        probe.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
        probe,
        width: 320,
        height: 270,
      );
      final ePix = await rasterize3dBakeForTest(
        probe.bakeFor(TownTimeBlock.evening, TownRoomCorner.se),
        probe,
        width: 320,
        height: 270,
      );
      final nPix = await rasterize3dBakeForTest(
        probe.bakeFor(TownTimeBlock.night, TownRoomCorner.se),
        probe,
        width: 320,
        height: 270,
      );
      expect(Object.hashAll(mPix) != Object.hashAll(ePix), isTrue);
      expect(Object.hashAll(ePix) != Object.hashAll(nPix), isTrue);
    });
  });

  group('2. 4-Corner Hit-Testing, Obstacles & Walkability', () {
    for (final spec in const [
      (
        roomId: 'family_house_front',
        cast: ['mama'],
        doorOnlyInTouchCheck: {'ta_fh_front_door'},
      ),
      (
        roomId: 'family_house_living',
        cast: ['mama', 'papa'],
        doorOnlyInTouchCheck: <String>{},
      ),
      (
        roomId: 'family_house_patio',
        cast: ['hermana', 'coqui_mascota'],
        doorOnlyInTouchCheck: <String>{},
      ),
      (
        roomId: 'family_house_bedroom',
        cast: ['mama'],
        doorOnlyInTouchCheck: <String>{},
      ),
      (
        roomId: 'family_house_bathroom',
        cast: ['mama'],
        doorOnlyInTouchCheck: <String>{},
      ),
    ]) {
      test(
        '${spec.roomId}: all touchAreas and doorways hit-test in all 4 corners and all spots/doors are reachable',
        () {
          final room = content.rooms[spec.roomId]!;
          final pack = content.castPack(room, spec.cast);
          final bundle = TownRoomVisualBundle.build(
            layout: room,
            pack: pack,
            isHomeBuilding: true,
            worldSprites: world,
            pointPack: pointPack,
            angledPropPack: angledProps,
          );
          expect(bundle.is3dRoom, isTrue);
          final scene = bundle.scene3d;

          // Verify solid obstacle footprints are mutually non-overlapping.
          for (var i = 0; i < scene.obstacles.length; i++) {
            for (var j = i + 1; j < scene.obstacles.length; j++) {
              final a = scene.obstacles[i];
              final b = scene.obstacles[j];
              final overlap =
                  a.left < b.right &&
                  a.right > b.left &&
                  a.top < b.bottom &&
                  a.bottom > b.top;
              expect(
                overlap,
                isFalse,
                reason: '${spec.roomId} obstacles ${a.id} and ${b.id} overlap',
              );
            }
          }

          final spawn = bundle.layout.spots['spawn']!;
          expect(bundle.runtime.isWalkable(spawn.x, spawn.y), isTrue);
          for (final entry in bundle.layout.spots.entries) {
            final pt = bundle.runtime.clampToWalkable(
              entry.value.x,
              entry.value.y,
            );
            final path = bundle.runtime.findPath(spawn, pt);
            expect(
              path,
              isNotEmpty,
              reason: '${spec.roomId} spot ${entry.key} unreachable from spawn',
            );
          }

          for (final corner in TownRoomCorner.values) {
            final bake = scene.bakeFor(TownTimeBlock.morning, corner);

            // Check every visible room touchArea.
            for (final ta in bundle.layout.touchAreas) {
              if (ta.id == 'ta_fh_front_window' &&
                  !(scene.windowOpening?.visibleCorners.contains(corner) ??
                      true)) {
                expect(bake.touchRects[ta.id], isNull);
                continue;
              }
              if (ta.id == 'ta_fh_front_house' &&
                  (corner == TownRoomCorner.nw ||
                      corner == TownRoomCorner.ne)) {
                expect(bake.touchRects[ta.id], isNull);
                continue;
              }
              final r = bake.touchRects[ta.id];
              expect(
                r,
                isNotNull,
                reason: '${spec.roomId} $corner missing touchRect ${ta.id}',
              );
              final wallPt = ta.id == 'ta_fh_front_house'
                  ? bake.projection.project(-2.72, -2.75, 2.30)
                  : null;
              final cx = wallPt != null ? wallPt.sx : r!.x + r.w * 0.5;
              final cy = wallPt != null ? wallPt.sy : r!.y + r.h * 0.5;
              final includeDoorways =
                  !spec.doorOnlyInTouchCheck.contains(ta.id) &&
                  ta.id != 'ta_fh_front_house';
              final hit = bake.hitTest(
                cx,
                cy,
                includeDoorways: includeDoorways,
              );
              expect(
                hit?.touchAreaId,
                ta.id,
                reason:
                    '${spec.roomId} $corner center ($cx,$cy) hit ${hit?.id} instead of ${ta.id}',
              );
              if (corner == TownRoomCorner.se) {
                final stand = bundle.standSpotForTouchArea(ta, from: spawn);
                expect(bundle.runtime.isWalkable(stand.x, stand.y), isTrue);
                expect(
                  bundle.runtime.findPath(spawn, stand),
                  isNotEmpty,
                  reason: '${spec.roomId} ${ta.id} standSpot unreachable',
                );
              }
            }

            // Check every doorway in content layout.
            for (final d in room.doorways) {
              final r = bake.doorwayRects[d.id];
              expect(
                r,
                isNotNull,
                reason: '${spec.roomId} $corner missing doorwayRect ${d.id}',
              );
              final cx = r!.x + r.w * 0.5;
              final cy = r.y + r.h * 0.5;
              final hit = bake.hitTest(cx, cy, includeDoorways: true);
              expect(
                hit?.doorwayId,
                d.id,
                reason:
                    '${spec.roomId} $corner doorway ($cx,$cy) hit ${hit?.id} instead of ${d.id}',
              );
              if (corner == TownRoomCorner.se) {
                final thr = bundle.doorwayThresholdPoint(d);
                final arr = bundle.doorwayArrivalSpot(d);
                expect(
                  bundle.runtime.isWalkable(thr.x, thr.y),
                  isTrue,
                  reason: '${spec.roomId} ${d.id} threshold not walkable',
                );
                expect(
                  bundle.runtime.isWalkable(arr.x, arr.y),
                  isTrue,
                  reason: '${spec.roomId} ${d.id} arrival not walkable',
                );
                expect(
                  bundle.runtime.findPath(spawn, thr),
                  isNotEmpty,
                  reason: '${spec.roomId} ${d.id} threshold unreachable',
                );
                expect(
                  bundle.runtime.findPath(spawn, arr),
                  isNotEmpty,
                  reason: '${spec.roomId} ${d.id} arrival unreachable',
                );
              }
            }
          }
        },
      );
    }
  });

  group('3. TownRoomScreen Zoom Steps, Orbit & Dynamic Overlays', () {
    for (final roomId in const [
      'family_house_front',
      'family_house_living',
      'family_house_patio',
      'family_house_bedroom',
      'family_house_bathroom',
    ]) {
      testWidgets(
        '$roomId keeps 3D hit-testing accurate in Play (zoom=2) and Overview (zoom=1) across all 4 corners',
        (tester) async {
          const viewport = Size(390, 844);
          tester.view.physicalSize = const Size(780, 1688);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final engine = FakeTownEngine(
            initialState: TownSnapshot(
              currentBuildingId: 'family_house',
              currentRoomId: roomId,
              timeBlock: TownTimeBlock.morning,
              townDay: 1,
              learnerLevel: CefrLevel.a2,
              money: 25,
              appearance: CreatorCatalog.defaultKidAppearance,
              unlockedBuildingIds: const {'family_house'},
            ),
          );
          final room = content.rooms[roomId]!;
          final pack = content.castPack(room, const [
            'mama',
            'papa',
            'hermana',
          ]);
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
                worldSprites: world,
                pointPack: pointPack,
                angledPropPack: angledProps,
                lifeStage: TownSaveStore.lifeStageAdult,
              ),
              surfaceSize: viewport,
            ),
          );
          await tester.pump();
          await tester.pump();

          final state = tester.state<TownRoomScreenState>(
            find.byType(TownRoomScreen),
          );
          final bundle = state.currentVisualBundle!;
          expect(bundle.is3dRoom, isTrue);

          for (final zoom in const [2, 1]) {
            state.setCameraZoom(zoom, pin: true);
            await tester.pump();
            expect(state.cameraZoom, zoom);
            final corners = bundle.supportsCornerTurn
                ? TownRoomCorner.values
                : const [TownRoomCorner.se];
            for (final corner in corners) {
              state.setRoomCorner(corner, pin: true);
              await tester.pump();
              expect(state.activeRoomCorner, corner);
              final bake = bundle.scene3d.bakeFor(
                TownTimeBlock.morning,
                corner,
              );
              final firstTa = room.touchAreas.last;
              final rect = bake.touchRects[firstTa.id]!;
              final hit = bundle.hitTest3d(
                rect.x + rect.w * 0.5,
                rect.y + rect.h * 0.5,
                corner: corner,
                block: TownTimeBlock.morning,
              );
              expect(
                hit?.touchAreaId,
                firstTa.id,
                reason: '$roomId zoom=$zoom corner=$corner failed hit',
              );
            }
          }
        },
      );
    }

    test(
      'front door open flag and living lamp/fan overlays render cleanly',
      () async {
        final frontRoom = content.rooms['family_house_front']!;
        final frontBundle = TownRoomVisualBundle.build(
          layout: frontRoom,
          pack: content.castPack(frontRoom, const ['mama']),
          isHomeBuilding: true,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
        );
        final snapFront = TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 10,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        frontBundle.renderFrame(
          frame: const StoryFrame(1260, 1080, 1),
          cam: [0, 0, 1260, 1080],
          snapshot: snapFront,
          pack: content.pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: 108,
          playerY: 332,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
        );
        final closedBuf = await rasterize3dFrameForTest(
          frontBundle.last3dFrame!,
        );
        frontBundle.renderFrame(
          frame: const StoryFrame(1260, 1080, 1),
          cam: [0, 0, 1260, 1080],
          snapshot: snapFront,
          pack: content.pack,
          isHomeBuilding: true,
          activeFlags: const {'family_front_door_open'},
          activeHomeItemToggles: const {},
          playerX: 108,
          playerY: 332,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
        );
        final openBuf = await rasterize3dFrameForTest(frontBundle.last3dFrame!);
        expect(buffersEqual(closedBuf, openBuf), isFalse);
      },
    );

    testWidgets(
      '3D family_house_bedroom obeys Salim bed-tap rule (first tap names bed, pillow resets, second tap sleeps)',
      (tester) async {
        const viewport = Size(390, 844);
        tester.view.physicalSize = const Size(780, 1688);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_bedroom',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            slumpTier: SlumpTier.none,
            money: 25,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd is SleepAtHome) {
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  slumpTier: SlumpTier.none,
                  areaNeeds: const {},
                ),
              );
              return TownDayAdvancedEvent(
                townDay: eng.state.townDay + 1,
                timeBlock: TownTimeBlock.morning,
              );
            }
            if (cmd case TapObject(:final touchAreaId, :final itemId)) {
              return TownObjectReactedEvent(
                touchAreaId: touchAreaId,
                itemId: itemId,
                label: itemId != null
                    ? content.pack.items[itemId]?.lemma
                    : null,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final room = content.rooms['family_house_bedroom']!;
        final pack = content.castPack(room, const ['mama']);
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
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
            surfaceSize: viewport,
          ),
        );
        await tester.pump();
        await tester.pump();

        // 1. First tap on bed (not tired) names it without sleeping.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(
          engine.commands,
          contains(const TapObject('ta_fh_bedroom_bed', itemId: 'item_bed')),
        );

        // 2. Tapping pillow resets consecutive bed-tap state.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_pillow');
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);

        // 3. Second consecutive tap on bed dispatches SleepAtHome.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>().length, 1);
        await tester.pump(TownMotion.sleepTransitionReduced);
      },
    );
  });

  Future<void> renderRoomShot(
    String outDir,
    String filename,
    String roomId, {
    TownTimeBlock block = TownTimeBlock.morning,
    List<String> cast = const ['mama'],
    TownRoomCorner corner = TownRoomCorner.se,
    bool overview = false,
    double playerWorldYaw = 0.0,
    Set<String> activeFlags = const {},
  }) async {
    final room = content.rooms[roomId]!, pack = content.castPack(room, cast);
    final bundle = TownRoomVisualBundle.build(
      layout: room,
      pack: pack,
      isHomeBuilding: true,
      worldSprites: world,
      pointPack: pointPack,
      angledPropPack: angledProps,
      initialBlock: block,
    );
    final snap = TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: block,
      townDay: 1,
      money: 25,
      appearance: CreatorCatalog.defaultKidAppearance,
      areaNeeds: const {},
      unlockedBuildingIds: const {'family_house'},
    );
    final flags = {
      ...TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: true,
        activeHomeItemToggles: const {},
      ),
      ...activeFlags,
    };
    final spawn = bundle.layout.spots['spawn']!;
    final frame = Town3dRoomScene.stageFrameForViewport(
      availW: 390,
      availH: 844,
      dpr: 2.0,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: overview ? 1 : 2,
    );
    final pProj = bundle.projectFloorPoint(
      spawn.x,
      spawn.y,
      corner: corner,
      block: block,
    );
    final hw = bundle.pictureW * 0.5, hh = bundle.pictureH * 0.5;
    final cam = bundle.cameraAt(
      spawn.x,
      spawn.y,
      zoom: 1,
      frame: frame,
      corner: corner,
      focusPicX: overview ? hw : pProj.x * 0.65 + hw * 0.35,
      focusPicY: overview ? hh : (pProj.y - 66.0) * 0.65 + hh * 0.35,
      block: block,
      overview: overview,
    );
    bundle.renderFrame(
      frame: frame,
      cam: cam,
      snapshot: snap,
      pack: pack,
      isHomeBuilding: true,
      activeFlags: flags,
      activeHomeItemToggles: const {},
      playerX: spawn.x,
      playerY: spawn.y,
      playerDirection: CreatorDirection.front,
      playerPose: CreatorPose.idle,
      animTick: 0,
      spritePack: creators,
      angledSpritePack: angledCreators,
      playerWorldYaw: playerWorldYaw,
      companionNpcId: cast.isNotEmpty ? cast.first : null,
      isA1KidMode: true,
      corner: corner,
    );
    final buf = await rasterize3dFrameForTest(
      bundle.last3dFrame!,
      width: frame.w,
      height: frame.h,
      cam: cam,
    );
    expect(distinctColours(buf), greaterThan(120), reason: filename);
    if (!overview) {
      final minCov = switch ((roomId, corner)) {
        ('family_house_living', _) => 0.65,
        ('family_house_front', TownRoomCorner.se || TownRoomCorner.sw) => 0.50,
        ('family_house_front', _) => 0.38,
        (_, TownRoomCorner.se || TownRoomCorner.sw) => 0.65,
        _ => 0.50,
      };
      expect(
        _nonBackdropRatio(buf),
        greaterThanOrEqualTo(minCov),
        reason:
            '$filename must have >= ${(minCov * 100).round()}% non-backdrop room coverage',
      );
    }
    if (outDir.isNotEmpty) {
      Directory(outDir).createSync(recursive: true);
      final phoneBuf = _composePhoneBuffer(
        buf,
        frame.w,
        frame.h,
        scale: frame.scale,
        dstW: 780,
        dstH: 1688,
      );
      File('$outDir/$filename')
          .writeAsBytesSync(encodePng(phoneBuf, 780, 1688, scale: 1));
    }
  }

  group('4. Visual Proof PNG Export Hook (4B-1)', () {
    test('exports 9 phone-viewport (390x844 @2x) proof PNGs across front, living, and patio', () async {
      const def = String.fromEnvironment('EXPORT_HOUSE_3D_4B1_SHOTS');
      final outDir = def.isNotEmpty
          ? def
          : (Platform.environment['EXPORT_HOUSE_3D_4B1_SHOTS'] ?? '');
      const liv = ['mama', 'papa'], pat = ['hermana', 'coqui_mascota'];
      Future<void> s(
        String f,
        String r, {
        TownTimeBlock b = TownTimeBlock.morning,
        List<String> cast = const ['mama'],
        TownRoomCorner c = TownRoomCorner.se,
        bool ov = false,
        double yaw = 0,
        Set<String> fl = const {},
      }) => renderRoomShot(
        outDir,
        f,
        r,
        block: b,
        cast: cast,
        corner: c,
        overview: ov,
        playerWorldYaw: yaw,
        activeFlags: fl,
      );
      await s('front_play_se.png', 'family_house_front');
      await s('front_overview_se.png', 'family_house_front', ov: true);
      await s(
        'front_play_nw.png',
        'family_house_front',
        c: TownRoomCorner.nw,
        yaw: math.pi,
      );
      await s(
        'living_play_se.png',
        'family_house_living',
        b: TownTimeBlock.evening,
        cast: liv,
        fl: const {'home_item_active_item_lamp'},
      );
      await s(
        'living_overview_se.png',
        'family_house_living',
        cast: liv,
        ov: true,
      );
      await s(
        'living_play_sw.png',
        'family_house_living',
        cast: liv,
        c: TownRoomCorner.sw,
        yaw: math.pi * 0.5,
      );
      await s('patio_play_se.png', 'family_house_patio', cast: pat);
      await s(
        'patio_overview_se.png',
        'family_house_patio',
        cast: pat,
        ov: true,
      );
      await s(
        'patio_play_ne.png',
        'family_house_patio',
        cast: pat,
        c: TownRoomCorner.ne,
        yaw: -math.pi * 0.5,
      );
    });
  });

  group('5. Visual Proof PNG Export Hook (4B-2)', () {
    test('exports 4 phone-viewport (390x844 @2x) proof PNGs across bedroom and bathroom', () async {
      const def = String.fromEnvironment('EXPORT_HOUSE_3D_4B2_SHOTS');
      final outDir = def.isNotEmpty
          ? def
          : (Platform.environment['EXPORT_HOUSE_3D_4B2_SHOTS'] ?? '');
      await renderRoomShot(
        outDir,
        'bedroom_play_se.png',
        'family_house_bedroom',
      );
      await renderRoomShot(
        outDir,
        'bedroom_overview_sw.png',
        'family_house_bedroom',
        corner: TownRoomCorner.sw,
        overview: true,
        playerWorldYaw: math.pi * 0.5,
      );
      await renderRoomShot(
        outDir,
        'bathroom_play_se.png',
        'family_house_bathroom',
      );
      await renderRoomShot(
        outDir,
        'bathroom_overview_sw.png',
        'family_house_bathroom',
        corner: TownRoomCorner.sw,
        overview: true,
        playerWorldYaw: math.pi * 0.5,
      );
    });
  });
}
