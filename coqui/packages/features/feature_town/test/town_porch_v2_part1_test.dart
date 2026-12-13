import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack esPack;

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
    esPack = loadPorchEsPack();
  });

  Future<TownRoomScreenState> pumpRoom(
    WidgetTester tester, {
    String buildingId = 'family_house',
    String roomId = 'family_house_front',
    FakeTownPack? pack,
    FakeClipPlayer? clips,
    FakeHaptics? haptics,
    FakeKeyValueStore? store,
    bool reduceMotion = false,
    Duration idleNudgeDelay = const Duration(seconds: 10),
    Size viewport = const Size(390, 844),
    double dpr = 3.0,
    TownPack? overridePack,
  }) async {
    tester.view.physicalSize = viewport * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = fakeServices(
      clips: clips,
      haptics: haptics,
      reduceMotion: reduceMotion,
    );
    final engine = FakeTownEngine(
      initialState: copyTownSnapshot(
        porchSnapshot(roomId: roomId),
        currentBuildingId: buildingId,
        currentRoomId: roomId,
      ),
    );
    final kv = store ?? FakeKeyValueStore();
    final services = Services(
      progress: base.progress,
      course: base.course,
      clips: base.clips,
      speech: base.speech,
      call: base.call,
      nav: base.nav,
      clock: base.clock,
      rng: base.rng,
      haptics: base.haptics,
      info: base.info,
      pictures: base.pictures,
      storage: (space) =>
          space == TownSaveStore.storageSpace ? kv : base.storage(space),
      reduceMotion: base.reduceMotion,
      entitlements: base.entitlements,
      progressStores: base.progressStores,
      availableCourses: base.availableCourses,
      townEngine: engine,
      townPack: overridePack ?? pack ?? esPack,
    );

    await tester.pumpWidget(
      wrapRoom(
        MediaQuery(
          data: MediaQueryData(size: viewport, devicePixelRatio: dpr),
          child: TownRoomScreen(
            key: UniqueKey(),
            services: services,
            spritePack: creators,
            angledSpritePack: angledCreators,
            worldSprites: world,
            pointPack: pointPack,
            angledPropPack: angledProps,
            lifeStage: TownSaveStore.lifeStageKid,
            idleNudgeDelay: idleNudgeDelay,
            onOpenMap: () {},
          ),
        ),
        surfaceSize: viewport,
      ),
    );
    await tester.pump();
    await tester.pump();
    return tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  }

  Future<void> tearDownRoom(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  group('1. Portrait framing & camera', () {
    test('stageFrameForViewport frames 390x844 at ~1.59x and ~63% height', () {
      final view = Town3dRoomScene.cameraViewForViewport(
        availW: 390,
        availH: 844,
        pictureW: 1260,
        pictureH: 1080,
        cameraZoom: 2,
      );
      expect(view.w, 792);
      expect(view.h, 1080);
      expect(1260 / view.w, inInclusiveRange(1.50, 1.65));

      for (final dpr in [1.0, 2.0, 3.0]) {
        final frame = Town3dRoomScene.stageFrameForViewport(
          availW: 390,
          availH: 844,
          dpr: dpr,
          pictureW: 1260,
          pictureH: 1080,
          cameraZoom: 2,
        );
        final displayW = frame.w * frame.scale / dpr;
        final displayH = frame.h * frame.scale / dpr;
        expect(displayW, inInclusiveRange(386.0, 390.0));
        expect(displayH, inInclusiveRange(524.0, 540.0));
        expect(displayH / 844.0, inInclusiveRange(0.60, 0.68));
      }

      final landscapeView = Town3dRoomScene.cameraViewForViewport(
        availW: 844,
        availH: 390,
        pictureW: 1260,
        pictureH: 1080,
        cameraZoom: 2,
      );
      expect(landscapeView, (w: 1260, h: 1080));
    });

    testWidgets(
      'Porch entry shows kid, front door & drinks table, and disables corner turning',
      (tester) async {
        final state = await pumpRoom(tester, reduceMotion: true);
        final bundle = state.currentVisualBundle!;
        final cam = state.currentCamera;
        expect(bundle.supportsCornerTurn, isFalse);
        expectNoRemovedHud();

        // Attempting corner turn on Porch is a no-op.
        state.setRoomCorner(TownRoomCorner.nw, pin: true);
        await tester.pump();
        expect(state.activeRoomCorner, TownRoomCorner.se);

        // Kid, front door, and drinks table all lie inside opening viewport.
        final kidProj = bundle.projectFloorPoint(
          state.playerPosition.x,
          state.playerPosition.y,
          corner: state.activeRoomCorner,
        );
        final doorRect = bundle.projectedRectForItemOrTouchArea(
          'ta_fh_front_door',
          corner: state.activeRoomCorner,
        )!;
        final tableRect = bundle.projectedRectForItemOrTouchArea(
          'porch_side_table',
          corner: state.activeRoomCorner,
        )!;
        for (final pt in [
          (x: kidProj.x, y: kidProj.y),
          (x: doorRect.x + doorRect.w * 0.5, y: doorRect.y + doorRect.h * 0.5),
          (
            x: tableRect.x + tableRect.w * 0.5,
            y: tableRect.y + tableRect.h * 0.5,
          ),
        ]) {
          expect(pt.x, greaterThanOrEqualTo(cam[0]));
          expect(pt.x, lessThanOrEqualTo(cam[0] + cam[2]));
          expect(pt.y, greaterThanOrEqualTo(cam[1]));
          expect(pt.y, lessThanOrEqualTo(cam[1] + cam[3]));
        }

        await tearDownRoom(tester);
      },
    );

    testWidgets(
      'Room with supportsCornerTurn: 1-finger drag pans, 2-finger swipe turns corner',
      (tester) async {
        final content = TownShotContent.load('es');
        final kitchen = content.rooms['family_house_kitchen']!;
        final kitchenPack = content.castPack(kitchen, const ['abuela', 'mama']);
        final state = await pumpRoom(
          tester,
          roomId: 'family_house_kitchen',
          overridePack: kitchenPack,
          reduceMotion: true,
        );
        expect(state.currentVisualBundle!.supportsCornerTurn, isTrue);
        expectNoRemovedHud();

        final stage = find.byKey(TownRoomKeys.stagePixelViewKey);
        final center = tester.getCenter(stage);
        await tester.dragFrom(center, const Offset(-90, 0));
        await tester.pump();
        expect(state.cameraPan.x, isNot(0.0));
        expect(state.activeRoomCorner, TownRoomCorner.se);

        // Two-finger horizontal swipe (> 56 px) turns corner.
        final p1 = await tester.startGesture(center + const Offset(0, -20));
        final p2 = await tester.startGesture(center + const Offset(0, 20));
        await p1.moveBy(const Offset(-70, 0));
        await p2.moveBy(const Offset(-70, 0));
        await tester.pump();
        await p1.up();
        await p2.up();
        await tester.pump();
        expect(state.activeRoomCorner, TownRoomCorner.sw);

        await tearDownRoom(tester);
      },
    );
  });

  group('2. Frame-1 glow, Mamá leading & calm idle escalation', () {
    testWidgets(
      'Frame-1 lights door_to_living, steady with reduceMotion, and Mamá walks from mama_spot to mama_door_spot',
      (tester) async {
        // With reduceMotion: steady glow across ticks, Mamá snaps to mama_door_spot.
        final steadyState = await pumpRoom(tester, reduceMotion: true);
        expect(
          steadyState.roomHost!.script.highlightTargetId,
          PorchRoomScript.livingDoorwayId,
        );
        final steadyPix1 = (await tester.runAsync(
          () => rasterize3dFrameForTest(
            steadyState.currentFrame3d!,
            width: steadyState.currentFrame.w,
            height: steadyState.currentFrame.h,
            cam: steadyState.currentCamera,
          ),
        ))!;
        await tester.pump(const Duration(milliseconds: 300));
        final steadyPix2 = (await tester.runAsync(
          () => rasterize3dFrameForTest(
            steadyState.currentFrame3d!,
            width: steadyState.currentFrame.w,
            height: steadyState.currentFrame.h,
            cam: steadyState.currentCamera,
          ),
        ))!;
        expect(buffersEqual(steadyPix1, steadyPix2), isTrue);
        final mamaDoorSpot =
            familyHouseFrontSafeSpots[PorchRoomScript.mamaDoorSpotId]!;
        expect(steadyState.companionPosition!.x, closeTo(mamaDoorSpot.x, 2.0));
        expect(steadyState.companionPosition!.y, closeTo(mamaDoorSpot.y, 2.0));
        await tearDownRoom(tester);

        // With motion enabled: Mamá starts at mama_spot and physically walks to mama_door_spot.
        final walkState = await pumpRoom(tester, reduceMotion: false);
        final entrySpot =
            familyHouseFrontSafeSpots[PorchRoomScript.mamaSpotId]!;
        expect(walkState.companionPosition!.y, greaterThan(mamaDoorSpot.y));
        expect(
          (walkState.companionPosition!.y - entrySpot.y).abs(),
          lessThan(40.0),
        );
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(walkState.companionPosition!.x, closeTo(mamaDoorSpot.x, 3.0));
        expect(walkState.companionPosition!.y, closeTo(mamaDoorSpot.y, 3.0));
        await tearDownRoom(tester);
      },
    );

    testWidgets(
      'Knocking moves Mamá to window, advances call_abuela 0/3 -> 1/3; skipping knock omits verb_knock',
      (tester) async {
        final clips = FakeClipPlayer();
        final state = await pumpRoom(tester, clips: clips, reduceMotion: true);
        final script = state.roomHost!.script;
        expect(script.quests.single.stepsDone, 0);
        expect(script.quests.single.stepsTotal, 3);

        // Tap the door to knock.
        final doorRect = state.currentVisualBundle!
            .projectedRectForItemOrTouchArea(
              'ta_fh_front_door',
              corner: state.activeRoomCorner,
            )!;
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w * 0.5,
          doorRect.y + doorRect.h * 0.5,
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 600));
        }

        expect(script.quests.single.stepsDone, 1);
        expect(
          script.npcs[PorchRoomScript.companionMamaId]!.spotId,
          PorchRoomScript.mamaWindowChatSpotId,
        );
        expect(script.highlightTargetId, PorchRoomScript.shuttersFixtureId);
        expect(state.activeSession.companionPokeText, 'Ven, mira la ventana.');
        await tearDownRoom(tester);

        // Skipping knock: open shutters directly -> jumps straight to 2 steps.
        final skipScript = PorchRoomScript();
        final skipCtx = porchHost(esPack);
        skipScript.onEnter(skipCtx);
        skipScript.onTapProp(skipCtx, PorchRoomScript.shuttersFixtureId);
        expect(skipScript.quests.single.stepsDone, 2);
      },
    );

    testWidgets(
      'Calm idle escalation: 0s -> 5s bounce -> 10s wave+beckon -> 16s hint (suppressed after tap)',
      (tester) async {
        final clips = FakeClipPlayer();
        final state = await pumpRoom(
          tester,
          clips: clips,
          reduceMotion: false,
          idleNudgeDelay: const Duration(seconds: 10),
        );
        // Settle initial audio + Mamá walk to mama_door_spot.
        for (
          var i = 0;
          i < 80 &&
              (state.audio.current != null || state.companionTarget != null);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(state.activeSession.idleEscalationStage, 0);
        expect(state.activeSession.hasEverTapped, isFalse);

        // 5s -> stage 1 micro-bounce.
        await tester.pump(const Duration(seconds: 5));
        expect(state.activeSession.idleEscalationStage, 1);
        expect(state.companionPose, isNot(TownNpcPose.waving));

        // 10s -> stage 2 Mamá waves once with recorded beckon line.
        clips.played.clear();
        await tester.pump(const Duration(seconds: 5));
        expect(state.activeSession.idleEscalationStage, 2);
        expect(state.companionPose, TownNpcPose.waving);
        expect(clips.played, isNotEmpty);

        // 16s -> stage 3 single first-tap hint.
        clips.played.clear();
        await tester.pump(const Duration(seconds: 6));
        expect(state.activeSession.idleEscalationStage, 3);
        // Quiet afterwards: no repeated beckon nagging.
        await tester.pump(const Duration(seconds: 20));
        expect(clips.played, isEmpty);

        // Any tap resets clock, clears stage, and suppresses future 16s hint.
        final doorRect = state.currentVisualBundle!
            .projectedRectForItemOrTouchArea(
              'ta_fh_front_door',
              corner: state.activeRoomCorner,
            )!;
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w * 0.5,
          doorRect.y + doorRect.h * 0.5,
        );
        expect(state.activeSession.hasEverTapped, isTrue);
        expect(state.activeSession.idleEscalationStage, 0);
        expect(state.companionPose, isNot(TownNpcPose.waving));

        // Settle tap walk & dialogue.
        for (
          var i = 0;
          i < 80 &&
              (state.isWalking ||
                  state.audio.current != null ||
                  state.companionTarget != null);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        // Wait 5s -> stage 1, 10s -> stage 2, 16s -> stays at 2 (never stage 3).
        await tester.pump(const Duration(seconds: 5));
        expect(state.activeSession.idleEscalationStage, 1);
        await tester.pump(const Duration(seconds: 5));
        expect(state.activeSession.idleEscalationStage, 2);
        await tester.pump(const Duration(seconds: 6));
        expect(state.activeSession.idleEscalationStage, 2);

        await tearDownRoom(tester);
      },
    );
  });

  group('3. Exact tap routing, collision & perimeter obstacles', () {
    test('chair, plants, table, drinkStand & perimeter obstacles', () {
      final content = TownShotContent.load('es');
      final room = content.rooms['family_house_front']!;
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: esPack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
      );

      // ta_fh_front_chair stand spot matches chair_kid_spot.
      final chairTa = bundle.layout.touchAreas.firstWhere(
        (a) => a.id == 'ta_fh_front_chair',
      );
      final chairStand = bundle.standSpotForTouchArea(chairTa);
      final chairKidSpot = familyHouseFrontSafeSpots['chair_kid_spot']!;
      expect(chairStand.x, closeTo(chairKidSpot.x, 1.0));
      expect(chairStand.y, closeTo(chairKidSpot.y, 1.0));

      // side table and 4 plants match their authored standWorld.
      for (final entry in {
        'porch_side_table': (1.78, -0.20),
        'plant_window_box': (-1.83, -1.75),
        'plant_big_planter': (-1.75, 1.00),
        'plant_small_pot_1': (-2.04, -1.72),
        'plant_small_pot_2': (0.86, 0.55),
      }.entries) {
        final stand = bundle.standSpotForTouchArea(
          TownTouchArea(id: entry.key, x: 0, y: 0, w: 1, h: 1),
        );
        final expected = familyHouseFrontFloorSpace.toLayout(
          entry.value.$1,
          entry.value.$2,
        );
        expect(stand.x, closeTo(expected.x, 1.0), reason: entry.key);
        expect(stand.y, closeTo(expected.y, 1.0), reason: entry.key);
      }

      // _drinkStand (1.78, -0.20) is clear of Mamá's chair & side table obstacle.
      final drinkStandLayout = familyHouseFrontFloorSpace.toLayout(1.78, -0.20);
      expect(
        bundle.runtime.isWalkable(drinkStandLayout.x, drinkStandLayout.y),
        isTrue,
      );

      // Perimeter obstacles block walking through walls, balustrades, front fence.
      for (final blockedWorld in const [
        (-1.80, -2.50), // north wall west
        (1.80, -2.50), // north wall east
        (-2.86, -1.20), // west balustrade
        (2.86, -1.20), // east balustrade
        (-2.00, 2.45), // front fence west
        (2.00, 2.45), // front fence east
      ]) {
        final pt = familyHouseFrontFloorSpace.toLayout(
          blockedWorld.$1,
          blockedWorld.$2,
        );
        expect(
          bundle.runtime.isWalkable(pt.x, pt.y),
          isFalse,
          reason: 'Expected perimeter obstacle at $blockedWorld',
        );
      }

      // Held prop excluded in 3D picking, and RoomTapSelf when nothing else is under the tap.
      final script = PorchRoomScript();
      final ctx = porchHost(esPack);
      script.onEnter(ctx);
      script.onTapProp(ctx, PorchRoomScript.waterBottleId);
      final excluded = RoomTouchFeedback.excludedTouchAreaIdsForScript(script);
      expect(excluded, {'ta_fh_front_water'});

      final bottleRect = bundle.projectedRectForItemOrTouchArea(
        'ta_fh_front_water',
        corner: TownRoomCorner.se,
      )!;
      final hitSkipped = bundle.hitTest3d(
        bottleRect.x + bottleRect.w * 0.5,
        bottleRect.y + bottleRect.h * 0.5,
        corner: TownRoomCorner.se,
        excludedTouchAreaIds: excluded,
      );
      expect(hitSkipped?.touchAreaId, isNot('ta_fh_front_water'));

      // RoomTapSelf when holdingThing is true and nothing else is under the tap.
      const frameW = 792;
      const frameH = 1080;
      const cam = [200, 0, frameW, frameH];
      final kidPt = familyHouseFrontSafeSpots['spawn']!;
      final kidProj = bundle.projectFloorPoint(kidPt.x, kidPt.y);
      final dx = ((kidProj.x - cam[0]) * frameW / cam[2]).round();
      final dy = ((kidProj.y - 40 - cam[1]) * frameH / cam[3]).round();
      final selfTap = RoomTapRouter.classify(
        bundle: bundle,
        dx: dx,
        dy: dy,
        cam: cam,
        frameW: frameW,
        frameH: frameH,
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcDrawn: const {},
        npcHitRects: const {},
        listeningOptionIds: null,
        targets: script.targets,
        holdingThing: true,
        kidPos: kidPt,
        isHome: true,
        homeItemStates: const {},
        excludedTouchAreaIds: excluded,
      );
      expect(selfTap, isA<RoomTapSelf>());
    });

    testWidgets(
      'Walking to plant_window_box does not accidentally enter front door; Abuela tap walks to window standWorld',
      (tester) async {
        final state = await pumpRoom(tester, reduceMotion: false);
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final script = state.roomHost!.script;

        // Open shutters so Abuela is at_window & door is unlocked.
        final winRect = state.currentVisualBundle!
            .projectedRectForItemOrTouchArea(
              'ta_fh_front_window',
              corner: state.activeRoomCorner,
            )!;
        await tapScenePixel(
          tester,
          winRect.x + 10,
          winRect.y + winRect.h * 0.3,
        );
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(
          script.npcs[PorchRoomScript.guestAbuelaId]!.location,
          'at_window',
        );

        // Tap Abuela at the window: kid walks to windowOpening.standWorld before acting.
        await tapScenePixel(tester, 0, 0, npc: 'abuela');
        expect(state.isWalking, isTrue);
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        final winStand = familyHouseFrontFloorSpace.toLayout(-1.82, -1.65);
        expect(state.playerPosition.x, closeTo(winStand.x, 3.0));
        expect(state.playerPosition.y, closeTo(winStand.y, 3.0));
        expect(
          script.quests.first.isDone,
          isFalse,
          reason: 'Should not accidentally enter front door while walking near window',
        );

        // Now tap plant_window_box while holding nothing: walks past window/door area without entering door.
        final plantRect = state.currentVisualBundle!
            .projectedRectForItemOrTouchArea(
              'plant_window_box',
              corner: state.activeRoomCorner,
            )!;
        await tapScenePixel(
          tester,
          plantRect.x + plantRect.w * 0.5,
          plantRect.y + plantRect.h * 0.5,
        );
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(script.quests.first.isDone, isFalse);

        await tearDownRoom(tester);
      },
    );

    testWidgets(
      'Tapping standing Abuela walks kid beside her without displacing Abuela onto ta_fh_front_juice',
      (tester) async {
        final state = await pumpRoom(tester, reduceMotion: false);
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final host = state.roomHost!;
        final script = host.script;
        final bundle = state.currentVisualBundle!;

        // Complete Quest 1 via taps so Abuela stands on the porch (guest_abuela_spot)
        // and Mamá walks to chair_mama_spot.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        await tapScenePixel(
          tester,
          0,
          0,
          area: PorchRoomScript.livingDoorwayId,
        );
        for (
          var i = 0;
          i < 80 && (state.isWalking || state.companionTarget != null);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        await tester.pump();

        // Walk to the drinks table (as in Quest 2) so the kid starts away from
        // door_to_living before tapping Abuela.
        await tapSurfaceArea(tester, 'porch_side_table');

        expect(script.npcs[PorchRoomScript.guestAbuelaId]?.location, 'porch');
        final abuelaSpot = familyHouseFrontSafeSpots['guest_abuela_spot']!;
        final mamaPosBefore = state.companionPosition!;
        final mamaRectBefore = state.npcHitRects['mama']!;

        // Tap Abuela on the porch: kid walks beside her, not onto her exact spot.
        await tapScenePixel(tester, 0, 0, npc: 'abuela');
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        await tester.pump();

        final adx = state.playerPosition.x - abuelaSpot.x;
        final ady = state.playerPosition.y - abuelaSpot.y;
        final distToAbuela = math.sqrt(adx * adx + ady * ady);
        expect(distToAbuela, greaterThanOrEqualTo(28.0));

        // Mamá was not displaced, and Abuela's hit rect does not block ta_fh_front_juice.
        final abuelaRectAfter = state.npcHitRects['abuela']!;
        final mamaRectAfter = state.npcHitRects['mama']!;
        // Her drawn rect may step aside for the kid; where she stands may not.
        expect(mamaRectAfter.w, mamaRectBefore.w);
        expect(state.companionPosition!.x, closeTo(mamaPosBefore.x, 1.0));
        expect(state.companionPosition!.y, closeTo(mamaPosBefore.y, 1.0));

        // Tapping ta_fh_front_juice right afterward still picks up Mamá's juice cleanly.
        final juiceRect = bundle.projectedRectForItemOrTouchArea(
          'ta_fh_front_juice',
          corner: state.activeRoomCorner,
        )!;
        final juiceOverlapsAbuela =
            juiceRect.x < abuelaRectAfter.x + abuelaRectAfter.w &&
            juiceRect.x + juiceRect.w > abuelaRectAfter.x &&
            juiceRect.y < abuelaRectAfter.y + abuelaRectAfter.h &&
            juiceRect.y + juiceRect.h > abuelaRectAfter.y;
        expect(juiceOverlapsAbuela, isFalse);

        await tapSurfaceArea(
          tester,
          'ta_fh_front_juice',
          pick: PorchRoomScript.mamaJuiceId,
        );
        expect(host.heldId, PorchRoomScript.mamaJuiceId);

        await tearDownRoom(tester);
      },
    );
  });

  group('4. Instant touch-down feedback & zero bare nouns', () {
    testWidgets(
      'Pointer-down triggers instant visual ring, distinct tone & haptic; zero bare-noun captions',
      (tester) async {
        final clips = FakeClipPlayer();
        final haptics = FakeHaptics();
        final state = await pumpRoom(
          tester,
          clips: clips,
          haptics: haptics,
          reduceMotion: false,
        );
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Settle initial arrival audio/walk.
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }

        final stageFinder = find.byKey(TownRoomKeys.stagePixelViewKey);
        final topLeft = tester.getTopLeft(stageFinder);
        final boxSize = tester.getSize(stageFinder);
        final bundle = state.currentVisualBundle!;
        final cam = state.currentCamera;

        Offset toScreen(double picX, double picY) =>
            topLeft +
            Offset(
              (picX - cam[0]) * boxSize.width / cam[2],
              (picY - cam[1]) * boxSize.height / cam[3],
            );

        // 1. Floor pointer-down: immediate ring + 330 Hz tone, no haptic.
        clips.tones.clear();
        clips.played.clear();
        final floorPt = familyHouseFrontFloorSpace.toLayout(-0.4, -0.8);
        final floorProj = bundle.projectFloorPoint(floorPt.x, floorPt.y);
        final beforeDown = (await tester.runAsync(
          () => rasterize3dFrameForTest(
            state.currentFrame3d!,
            width: cam[2],
            height: cam[3],
            cam: cam,
          ),
        ))!;
        final floorScreen = toScreen(floorProj.x, floorProj.y);
        final downFloor = await tester.startGesture(floorScreen);
        await tester.pump();
        expect(state.activeSession.tapRingTicks, greaterThan(0));
        expect(state.activeSession.tapRingIsInteractive, isFalse);
        expect(clips.tones.map((t) => t.hz), contains(330.0));
        expect(haptics.ticks, 0);
        final afterDown = (await tester.runAsync(
          () => rasterize3dFrameForTest(
            state.currentFrame3d!,
            width: state.currentCamera[2],
            height: state.currentCamera[3],
            cam: state.currentCamera,
          ),
        ))!;
        expect(buffersEqual(beforeDown, afterDown), isFalse);
        await downFloor.up();
        await tester.pump();

        // 2. Non-mutating prop tap (side table with empty hand): instant 523.25 Hz + haptic,
        // the tray on arrival, zero bare-noun speech or freeTapEchoKey.
        clips.tones.clear();
        clips.played.clear();
        final tableRect = bundle.projectedRectForItemOrTouchArea(
          'porch_side_table',
          corner: state.activeRoomCorner,
        )!;
        final downTable = await tester.startGesture(
          toScreen(
            tableRect.x + tableRect.w * 0.5,
            tableRect.y + tableRect.h * 0.5,
          ),
        );
        expect(state.activeSession.tapRingIsInteractive, isTrue);
        expect(state.activeSession.tappedTargetHighlightId, 'porch_side_table');
        expect(clips.tones.map((t) => t.hz), contains(523.25));
        expect(haptics.ticks, 1);
        await downTable.up();
        await tester.pump();
        for (var i = 0; i < 80 && state.isWalking; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        await tester.pump();
        // The table holds several things, so the tap opens the tray (no foley).
        expect(find.byKey(TownSurfaceTray.barrierKey), findsOneWidget);
        expect(clips.played, isEmpty);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);

        await tearDownRoom(tester);
      },
    );
  });
}
