import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

int _pixelDiff(Uint32List a, Uint32List b) {
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) n++;
  }
  return n;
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

  TownRoomVisualBundle buildFrontBundle() {
    final room = content.rooms['family_house_front']!;
    final pack = content.castPack(room, const ['mama']);
    return TownRoomVisualBundle.build(
      layout: room,
      pack: pack,
      isHomeBuilding: true,
      worldSprites: world,
      pointPack: pointPack,
      angledPropPack: angledProps,
      initialBlock: TownTimeBlock.morning,
    );
  }

  group('Town3dRoomSpec & Town3dSpecRoomScene', () {
    test('4-corner bakes, deterministic pixel hashes, and dynamic propStates without rebake', () {
      Town3dRoomScene.resetBackdropCacheForTest();
      final sceneA =
          createTown3dRoomScene(
                'family_house_front',
                pointPack: pointPack,
                angledPropPack: angledProps,
              )!
              as Town3dSpecRoomScene;
      Town3dRoomScene.resetBackdropCacheForTest();
      final sceneB =
          createTown3dRoomScene(
                'family_house_front',
                pointPack: pointPack,
                angledPropPack: angledProps,
              )!
              as Town3dSpecRoomScene;

      final cornerMs = <TownRoomCorner, int>{};
      for (final corner in TownRoomCorner.values) {
        final sw = Stopwatch()..start();
        final bakeA = sceneA.bakeFor(TownTimeBlock.morning, corner);
        sw.stop();
        cornerMs[corner] = sw.elapsedMilliseconds;
        final bakeB = sceneB.bakeFor(TownTimeBlock.morning, corner);
        expect(
          Object.hashAll(bakeA.baked.pix),
          Object.hashAll(bakeB.baked.pix),
          reason: 'Deterministic pixel hash mismatch for $corner',
        );
      }
      expectTown3dCornerBakeBudget('family_house_front_spec', cornerMs);
      expect(sceneA.debugBakeCount, 4);

      final seBake = sceneA.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final e = seBake.engine;
      seBake.baked.restoreInto(e);
      sceneA.renderDynamicPreActors(
        e,
        seBake,
        const {},
        0,
        propStates: const {'porch_door': 'closed', 'porch_shutters': 'open'},
      );
      final frameOpen = Uint32List.fromList(e.pix);

      seBake.baked.restoreInto(e);
      sceneA.renderDynamicPreActors(
        e,
        seBake,
        const {},
        0,
        propStates: const {'porch_door': 'open', 'porch_shutters': 'closed'},
      );
      final frameClosed = Uint32List.fromList(e.pix);

      expect(_pixelDiff(frameOpen, frameClosed), greaterThan(200));
      expect(sceneA.debugBakeCount, 4);
    });

    test('non-interactive decor registers ZERO Town3dHitTargets', () {
      final frontScene = createTown3dRoomScene(
        'family_house_front',
        pointPack: pointPack,
        angledPropPack: angledProps,
      )!;
      final bake = frontScene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final ids = bake.hitTargets.map((t) => t.id).toSet();
      expect(ids, isNot(contains('decor_mailbox')));
      expect(ids, isNot(contains('decor_umbrella_stand')));

      final customSpec = Town3dRoomSpec(
        roomId: 'custom_decor_test',
        floorSpace: familyHouseFrontFloorSpace,
        safeSpots: familyHouseFrontSafeSpots,
        shell: const Town3dShell.home(),
        props: const [
          Town3dPropSpec(
            id: 'decor_only_prop',
            propId: 'prop_mailbox',
            wx: 0.0,
            wy: 0.0,
          ),
          Town3dPropSpec(
            id: 'interactive_prop',
            touchAreaId: 'ta_test',
            itemId: 'item_chair',
            propId: 'prop_bistro_chair',
            wx: 1.0,
            wy: 0.0,
          ),
        ],
      );
      final customScene = Town3dSpecRoomScene(
        spec: customSpec,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );
      final customBake = customScene.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      expect(customBake.hitTargets.map((t) => t.id), ['interactive_prop']);
    });

    test('Town3dShell home, shop, and outdoor presets bake cleanly across all 4 corners', () {
      for (final kind in const [
        ('home', Town3dShell.home()),
        ('shop', Town3dShell.shop()),
        ('outdoor', Town3dShell.outdoor()),
      ]) {
        final scene = Town3dSpecRoomScene(
          spec: Town3dRoomSpec(
            roomId: 'shell_${kind.$1}',
            floorSpace: familyHouseFrontFloorSpace,
            safeSpots: familyHouseFrontSafeSpots,
            shell: kind.$2,
          ),
        );
        for (final corner in TownRoomCorner.values) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          expect(distinctColours(bake.baked.pix), greaterThan(10));
        }
        expect(scene.debugBakeCount, 4);
      }
    });

    test('seated actors bypass clampToWalkable and project to elevated seat coords', () {
      final bundle = buildFrontBundle();
      final scene = bundle.scene3d!;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final kidSeat = scene.seatById('porch_chair_kid')!;
      final mamaSeat = scene.seatById('porch_chair_mama')!;

      // Chair world coords map inside solid chair obstacles, so clampToWalkable moves them out.
      final kidLayout = bake.floorSpace.toLayout(kidSeat.wx, kidSeat.wy);
      final clampedKid = bundle.runtime.clampToWalkable(
        kidLayout.x,
        kidLayout.y,
      );
      expect(
        (clampedKid.x - kidLayout.x).abs() + (clampedKid.y - kidLayout.y).abs(),
        greaterThan(1.0),
      );

      final placed = Town3dSpecRoomScene.resolveActorPlacement(
        bake: bake,
        floorPos: clampedKid,
        seat: kidSeat,
      );
      final expectedSeatProj = bake.projectWorld(
        kidSeat.wx,
        kidSeat.wy,
        kidSeat.seatZ,
      );
      expect(placed.seated, isTrue);
      expect(placed.sx, closeTo(expectedSeatProj.x, 1e-6));
      expect(placed.sy, closeTo(expectedSeatProj.y, 1e-6));
      expect(placed.facingYaw, kidSeat.facingYaw);
      expect(placed.shadowR, 0.0);

      // Verify renderFrame supports both explicit playerSeatId/npcSeatIds and roomPlaySnapshot seats.
      final room = content.rooms['family_house_front']!;
      final pack = content.castPack(room, const ['mama']);
      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final frame = StoryFrame(scene.width, scene.height, 1);
      final cam = bundle.cameraAt(
        kidSeat.standPoint.x,
        kidSeat.standPoint.y,
        zoom: 1,
        frame: frame,
      );
      final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);

      final seatedExplicitDisplay = Uint32List(frame.w * frame.h);
      final drawnExplicit = <String, TownDrawnFigure>{};
      bundle.renderFrame(
        engine: engine,
        display: seatedExplicitDisplay,
        frame: frame,
        cam: cam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: true,
        activeFlags: const {},
        activeHomeItemToggles: const {},
        playerX: kidSeat.standPoint.x,
        playerY: kidSeat.standPoint.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: angledCreators,
        npcDrawnOut: drawnExplicit,
        playerSeatId: kidSeat.id,
        npcSeatIds: {'mama': mamaSeat.id},
      );
      final expectedMamaProj = bake.projectWorld(
        mamaSeat.wx,
        mamaSeat.wy,
        mamaSeat.seatZ,
      );
      expect(drawnExplicit['mama']!.x, closeTo(expectedMamaProj.x, 1e-6));
      expect(drawnExplicit['mama']!.y, closeTo(expectedMamaProj.y, 1e-6));

      final ctrl = TownRoomPlayController(
        script: TownPorchScript.buildPorchPlayScript(),
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(42)),
      );
      ctrl.useFixture(TownPorchScript.kidChairFixtureId);
      final seatedSnapDisplay = Uint32List(frame.w * frame.h);
      bundle.renderFrame(
        engine: engine,
        display: seatedSnapDisplay,
        frame: frame,
        cam: cam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: true,
        activeFlags: const {},
        activeHomeItemToggles: const {},
        playerX: kidSeat.standPoint.x,
        playerY: kidSeat.standPoint.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: angledCreators,
        roomPlaySnapshot: ctrl.snapshot,
      );
      final standingDisplay = Uint32List(frame.w * frame.h);
      bundle.renderFrame(
        engine: engine,
        display: standingDisplay,
        frame: frame,
        cam: cam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: true,
        activeFlags: const {},
        activeHomeItemToggles: const {},
        playerX: kidSeat.standPoint.x,
        playerY: kidSeat.standPoint.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: angledCreators,
      );
      expect(_pixelDiff(seatedSnapDisplay, standingDisplay), greaterThan(100));
    });

    test(
      'occupied seat does not snap idle player or NPC back after walking away',
      () {
        final bundle = buildFrontBundle();
        final scene = bundle.scene3d!;
        final kidSeat = scene.seatById('porch_chair_kid')!;
        final mamaSeat = scene.seatById('porch_chair_mama')!;
        final room = content.rooms['family_house_front']!;
        final pack = content.castPack(room, const ['mama']);

        final occupiedCtrl = TownRoomPlayController(
          script: TownPorchScript.buildPorchPlayScript(),
          pack: pack,
          lineDeck: TownA1LineDeck(rng: FakeRng(42)),
        );
        occupiedCtrl.useFixture(TownPorchScript.kidChairFixtureId);
        occupiedCtrl.useFixture(TownPorchScript.mamaChairFixtureId);

        final vacantCtrl = TownRoomPlayController(
          script: TownPorchScript.buildPorchPlayScript(),
          pack: pack,
          lineDeck: TownA1LineDeck(rng: FakeRng(42)),
        );

        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: scene,
            playerPose: CreatorPose.idle,
            roomPlaySnapshot: occupiedCtrl.snapshot,
            playerPos: kidSeat.standPoint,
          )?.id,
          kidSeat.id,
        );
        expect(
          Town3dStagePainter.resolveNpcSeat(
            scene3d: scene,
            npcId: 'mama',
            isWalking: false,
            roomPlaySnapshot: occupiedCtrl.snapshot,
            npcPos: mamaSeat.standPoint,
          )?.id,
          mamaSeat.id,
        );

        const spawn = (x: 108.0, y: 332.0);
        expect(
          Town3dStagePainter.resolvePlayerSeat(
            scene3d: scene,
            playerPose: CreatorPose.idle,
            roomPlaySnapshot: occupiedCtrl.snapshot,
            playerPos: spawn,
          ),
          isNull,
        );
        expect(
          Town3dStagePainter.resolveNpcSeat(
            scene3d: scene,
            npcId: 'mama',
            isWalking: false,
            roomPlaySnapshot: occupiedCtrl.snapshot,
            npcPos: familyHouseFrontSafeSpots['mama_rail_spot'],
          ),
          isNull,
        );

        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 25,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final frame = StoryFrame(scene.width, scene.height, 1);
        final cam = bundle.cameraAt(spawn.x, spawn.y, zoom: 1, frame: frame);
        final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);

        final occupiedAtSpawn = Uint32List(frame.w * frame.h);
        bundle.renderFrame(
          engine: engine,
          display: occupiedAtSpawn,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          companionPosition: familyHouseFrontSafeSpots['mama_rail_spot'],
          roomPlaySnapshot: occupiedCtrl.snapshot,
        );

        final vacantAtSpawn = Uint32List(frame.w * frame.h);
        bundle.renderFrame(
          engine: engine,
          display: vacantAtSpawn,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          companionPosition: familyHouseFrontSafeSpots['mama_rail_spot'],
          roomPlaySnapshot: vacantCtrl.snapshot,
        );

        final seatedAtChairs = Uint32List(frame.w * frame.h);
        bundle.renderFrame(
          engine: engine,
          display: seatedAtChairs,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: kidSeat.standPoint.x,
          playerY: kidSeat.standPoint.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          companionPosition: mamaSeat.standPoint,
          roomPlaySnapshot: occupiedCtrl.snapshot,
        );

        expect(_pixelDiff(occupiedAtSpawn, vacantAtSpawn), 0);
        expect(_pixelDiff(occupiedAtSpawn, seatedAtChairs), greaterThan(100));
      },
    );

    test('window opening + shutter flanks hit-test cleanly in SE and SW with Abuela visible', () {
      final bundle = buildFrontBundle();
      final scene = bundle.scene3d!;
      final winSpec = scene.windowOpening!;
      final room = content.rooms['family_house_front']!;
      final pack = content.castPack(
        room,
        const ['mama'],
        extra: {'abuela': content.npcs['abuela']!},
      );
      final script = TownPorchScript.buildPorchPlayScript();
      final ctrl = TownRoomPlayController(
        script: script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(42)),
      );
      ctrl.enterRoom();
      ctrl.useFixture(TownPorchScript.shuttersFixtureId);
      expect(ctrl.snapshot.guests['abuela']!.location, 'at_window');

      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final frame = StoryFrame(scene.width, scene.height, 1);
      final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);

      for (final corner in const [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        final winRect = scene.windowOpeningScreenRect(bake)!;
        final leftCenter = winSpec.leftShutterBox.center;
        final rightCenter = winSpec.rightShutterBox.center;
        final leftProj = bake.projectWorld(
          leftCenter.x,
          leftCenter.y,
          leftCenter.z,
        );
        final rightProj = bake.projectWorld(
          rightCenter.x,
          rightCenter.y,
          rightCenter.z,
        );

        bool insideWin(double px, double py) =>
            px >= winRect.x &&
            px <= winRect.x + winRect.w &&
            py >= winRect.y &&
            py <= winRect.y + winRect.h;

        expect(
          insideWin(leftProj.x, leftProj.y),
          isFalse,
          reason: '$corner left shutter center must project outside winRect',
        );
        expect(
          insideWin(rightProj.x, rightProj.y),
          isFalse,
          reason: '$corner right shutter center must project outside winRect',
        );

        final cam = [0, 0, scene.width, scene.height];
        final display = Uint32List(frame.w * frame.h);
        final npcDrawn = <String, TownDrawnFigure>{};
        final npcHits = bundle.renderFrame(
          engine: engine,
          display: display,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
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
          npcDrawnOut: npcDrawn,
          corner: corner,
          roomPlaySnapshot: ctrl.snapshot,
        );

        // Central glass pane hits Abuela.
        final centerTap = RoomTapRouter.classify(
          bundle: bundle,
          dx: (winRect.x + winRect.w * 0.5).round(),
          dy: (winRect.y + winRect.h * 0.5).round(),
          cam: cam,
          frameW: frame.w,
          frameH: frame.h,
          corner: corner,
          block: TownTimeBlock.morning,
          npcDrawn: npcDrawn,
          npcHitRects: npcHits,
          listeningOptionIds: null,
          script: script,
          holdingThing: false,
          kidPos: const (x: 108, y: 332),
          isHome: true,
          homeItemStates: const {},
        );
        expect(centerTap, isA<RoomTapNpc>());
        expect((centerTap as RoomTapNpc).npcId, 'abuela');

        // Both flanking shutter wings hit ta_fh_front_window (porch_shutters).
        for (final flank in [leftProj, rightProj]) {
          final tap = RoomTapRouter.classify(
            bundle: bundle,
            dx: flank.x.round(),
            dy: flank.y.round(),
            cam: cam,
            frameW: frame.w,
            frameH: frame.h,
            corner: corner,
            block: TownTimeBlock.morning,
            npcDrawn: npcDrawn,
            npcHitRects: npcHits,
            listeningOptionIds: null,
            script: script,
            holdingThing: false,
            kidPos: const (x: 108, y: 332),
            isHome: true,
            homeItemStates: const {},
          );
          expect(tap, isA<RoomTapScript>(), reason: '$corner flank=$flank');
          expect((tap as RoomTapScript).touchAreaId, 'ta_fh_front_window');
        }
      }
    });

    test(
      'thought bubbles render visibly above actors without invalidating bakes',
      () {
        final bundle = buildFrontBundle();
        final scene = bundle.scene3d!;
        final juiceIcon = bundle.itemSprites['item_juice']!;
        final bubbleSprite = Town3dBubbles.buildThoughtBubbleSprite(
          itemIcon: juiceIcon,
        );
        expect(bubbleSprite.w, greaterThan(60));
        expect(bubbleSprite.h, greaterThan(60));

        final room = content.rooms['family_house_front']!;
        final pack = content.castPack(room, const ['mama']);
        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 25,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final frame = StoryFrame(scene.width, scene.height, 1);
        final cam = [0, 0, scene.width, scene.height];
        final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);

        final withoutBubbles = Uint32List(frame.w * frame.h);
        bundle.renderFrame(
          engine: engine,
          display: withoutBubbles,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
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
        final bakesBefore = scene.debugBakeCount;

        final withBubbles = Uint32List(frame.w * frame.h);
        bundle.renderFrame(
          engine: engine,
          display: withBubbles,
          frame: frame,
          cam: cam,
          snapshot: snap,
          pack: pack,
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
          actorWantItemIds: const {
            'mama': 'item_juice',
            'player': 'item_water',
          },
        );
        expect(scene.debugBakeCount, bakesBefore);
        expect(_pixelDiff(withoutBubbles, withBubbles), greaterThan(800));
      },
    );

    test(
      'safeSpots guest placement resolves Abuela when layout.spots is empty',
      () {
        final room = content.rooms['family_house_front']!;
        final emptySpotsLayout = TownRoomLayout(
          id: room.id,
          buildingId: room.buildingId,
          level: room.level,
          sizeW: room.sizeW,
          sizeH: room.sizeH,
          walkablePolygon: room.walkablePolygon,
          spots: const {},
          touchAreas: room.touchAreas,
          signAnchors: room.signAnchors,
          doorways: room.doorways,
          dynamicOverlays: room.dynamicOverlays,
        );
        final abuela = content.npcs['abuela']!;
        final scene = createTown3dRoomScene(
          'family_house_front',
          pointPack: pointPack,
          angledPropPack: angledProps,
        )!;

        final porchSpot = Town3dStagePainter.resolveNpcSpot(
          npc: abuela,
          layout: emptySpotsLayout,
          scene3d: scene,
          guest: const TownRoomGuestState(
            npcId: 'abuela',
            location: 'porch',
            visible: true,
            spotId: 'guest_abuela_spot',
          ),
        );
        expect(porchSpot, familyHouseFrontSafeSpots['guest_abuela_spot']);

        final doorSpot = Town3dStagePainter.resolveNpcSpot(
          npc: abuela,
          layout: emptySpotsLayout,
          scene3d: scene,
          guest: const TownRoomGuestState(
            npcId: 'abuela',
            location: 'holding_door',
            visible: true,
          ),
        );
        expect(doorSpot, familyHouseFrontSafeSpots['abuela_door_spot']);

        final winSpot = Town3dStagePainter.resolveNpcSpot(
          npc: abuela,
          layout: emptySpotsLayout,
          scene3d: scene,
          guest: const TownRoomGuestState(
            npcId: 'abuela',
            location: 'at_window',
            visible: true,
          ),
        );
        expect(winSpot, familyHouseFrontSafeSpots['abuela_window_spot']);

        // Also verify end-to-end via renderFrame with empty layout.spots.
        final pack = content.castPack(
          room,
          const ['mama'],
          extra: {'abuela': abuela},
        );
        final bundle = TownRoomVisualBundle.build(
          layout: emptySpotsLayout,
          pack: pack,
          isHomeBuilding: true,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          initialBlock: TownTimeBlock.morning,
        );
        final ctrl = TownRoomPlayController(
          script: TownPorchScript.buildPorchPlayScript(),
          pack: pack,
          lineDeck: TownA1LineDeck(rng: FakeRng(42)),
        );
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        // Put Abuela on porch manually in a snapshot to verify renderFrame placement.
        final porchSnap = TownRoomPlaySnapshot(
          roomId: room.id,
          heldThingId: null,
          things: ctrl.snapshot.things,
          fixtures: ctrl.snapshot.fixtures,
          guests: const {
            'abuela': TownRoomGuestState(
              npcId: 'abuela',
              location: 'porch',
              visible: true,
              spotId: 'guest_abuela_spot',
            ),
          },
          mama: ctrl.snapshot.mama,
          activeCosmetics: ctrl.snapshot.activeCosmetics,
          revealedQuestIds: ctrl.snapshot.revealedQuestIds,
          doneQuestIds: ctrl.snapshot.doneQuestIds,
          flags: ctrl.snapshot.flags,
          counters: ctrl.snapshot.counters,
          isGatedDoorwayUnlocked: ctrl.snapshot.isGatedDoorwayUnlocked,
          latestSpeech: ctrl.snapshot.latestSpeech,
          activeHighlightTargetId: ctrl.snapshot.activeHighlightTargetId,
          elapsedMs: ctrl.snapshot.elapsedMs,
        );
        final snap = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 25,
          appearance: CreatorCatalog.defaultKidAppearance,
        );
        final frame = StoryFrame(scene.width, scene.height, 1);
        final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
        final display = Uint32List(frame.w * frame.h);
        final npcDrawn = <String, TownDrawnFigure>{};
        bundle.renderFrame(
          engine: engine,
          display: display,
          frame: frame,
          cam: [0, 0, scene.width, scene.height],
          snapshot: snap,
          pack: pack,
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
          npcDrawnOut: npcDrawn,
          roomPlaySnapshot: porchSnap,
        );
        final expectedProj = bundle.projectFloorPoint(
          familyHouseFrontSafeSpots['guest_abuela_spot']!.x,
          familyHouseFrontSafeSpots['guest_abuela_spot']!.y,
        );
        expect(npcDrawn['abuela']!.x, closeTo(expectedProj.x, 1.0));
        expect(npcDrawn['abuela']!.y, closeTo(expectedProj.y, 1.0));
      },
    );

    test('new and split files stay strictly within #1005 line budgets', () {
      const caps = <String, int>{
        'lib/src/rooms/town_3d_portraits.dart': 500,
        'lib/src/rooms/town_3d_renderer.dart': 800,
        'lib/src/rooms/town_room_3d.dart': 700,
        'lib/src/rooms/town_3d_room_spec.dart': 500,
        'lib/src/rooms/town_3d_room_scene.dart': 500,
        'lib/src/town_3d_bubbles.dart': 200,
        'lib/src/town_3d_stage_painter.dart': 700,
        'lib/src/rooms/specs/front_parts.dart': 900,
        'lib/src/rooms/specs/front.dart': 900,
        'lib/src/town_room_visuals.dart': 2250,
      };
      for (final entry in caps.entries) {
        final file = File(entry.key);
        expect(file.existsSync(), isTrue, reason: 'Missing ${entry.key}');
        final lines = file.readAsStringSync().split('\n').length - 1;
        expect(
          lines,
          lessThanOrEqualTo(entry.value),
          reason: '${entry.key} has $lines lines (cap ${entry.value})',
        );
      }
      expect(File('lib/src/rooms/town_front_3d.dart').existsSync(), isFalse);
    });
  });
}
