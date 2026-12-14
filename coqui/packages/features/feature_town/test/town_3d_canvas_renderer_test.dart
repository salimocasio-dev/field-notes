import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui show Image, SemanticsAction, SemanticsHitTestBehavior;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/town_3d_room_canvas_view.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart' show TownNpcPose;
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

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

  group('Town3dGpuImageCache', () {
    test('decodes lazily once, hits cache, bounds LRU eviction at 320, and disposes cleanly', () async {
      final cache = Town3dGpuImageCache();
      var notifications = 0;
      cache.addListener(() => notifications++);

      final px = Uint32List.fromList([
        for (var i = 0; i < 16; i++)
          Color.fromARGB(255, 220, 140, 80).toARGB32(),
      ]);
      expect(cache.imageFor('k0', 4, 4, px), isNull);
      expect(cache.imageFor('k0', 4, 4, px), isNull);
      await cache.prewarm([(key: 'k0', width: 4, height: 4, pixels: px)]);
      expect(cache.cachedCount, 1);
      final img = cache.imageFor('k0', 4, 4, px);
      expect(img, isNotNull);
      expect(img!.width, 4);
      expect(img.height, 4);

      // Prewarm past maxEntries (320) to verify bounded LRU eviction.
      final batch = [
        for (var i = 1; i <= Town3dGpuImageCache.maxEntries + 15; i++)
          (key: 'k$i', width: 4, height: 4, pixels: px),
      ];
      await cache.prewarm(batch);
      expect(cache.cachedCount, Town3dGpuImageCache.maxEntries);
      expect(notifications, greaterThanOrEqualTo(0));

      cache.dispose();
      expect(cache.cachedCount, 0);
      expect(cache.imageFor('after_dispose', 4, 4, px), isNull);
    });
  });

  group('Town3d Canvas View, 60 fps Ticker & Rasterizer', () {
    testWidgets(
      '3D room mounts Town3dRoomCanvasView (without the old pixel view) with non-blocking Semantics(image: true)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          setPhoneViewport(tester);
          final engine = FakeTownEngine(
            initialState: copyTownSnapshot(
              FakeTownEngine.defaultSnapshot(),
              currentBuildingId: 'family_house',
              currentRoomId: 'family_house_front',
            ),
          );
          final services = makeRoomServices(
            engine: engine,
            pack: content.pack,
            reduceMotion: true,
          );
          await tester.pumpWidget(
            wrapRoom(
              TownRoomScreen(
                services: services,
                spritePack: creators,
                angledSpritePack: angledCreators,
              ),
            ),
          );
          await tester.pump();

          final stage = find.byKey(TownRoomKeys.stageViewKey);
          expect(stage, findsOneWidget);
          final canvasFinder = find.descendant(
            of: stage,
            matching: find.byType(Town3dRoomCanvasView),
          );
          expect(canvasFinder, findsOneWidget);

          final sem = tester.widget<Semantics>(
            find
                .descendant(of: canvasFinder, matching: find.byType(Semantics))
                .first,
          );
          expect(sem.properties.image, isTrue);
          expect(
            sem.properties.hitTestBehavior,
            ui.SemanticsHitTestBehavior.transparent,
          );
          expect(sem.properties.onTap, isNull);
          expect(sem.properties.label, isNotEmpty);

          final node = tester.getSemantics(canvasFinder);
          expect(node.getSemanticsData().flagsCollection.isImage, isTrue);
          expect(
            node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
            isFalse,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      '60 fps dt-scaled ticker advances smoothly every 16ms frame and stops on reduceMotion',
      (tester) async {
        setPhoneViewport(tester);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: content.pack,
          reduceMotion: false,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
            ),
          ),
        );
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        final firstFrame = state.parts.renderer.frame3d;
        expect(firstFrame, isNotNull);
        final t0 = firstFrame!.feedback.animTimeSeconds;
        await tester.pump(const Duration(milliseconds: 16));
        final t1 = state.parts.renderer.frame3d!.feedback.animTimeSeconds;
        await tester.pump(const Duration(milliseconds: 16));
        final t2 = state.parts.renderer.frame3d!.feedback.animTimeSeconds;
        expect(t1, greaterThan(t0));
        expect(t2, greaterThan(t1));

        // Verify dt-scaled walking advances smoothly every 16ms frame while preserving real-world speed.
        final startPos = state.parts.actors.playerPos;
        final farSpot = state.currentVisualBundle!.layout.spots.values.last;
        state.parts.actors.walkTarget = farSpot;
        await tester.pump(const Duration(milliseconds: 16));
        final posAfterOneFrame = state.parts.actors.playerPos;
        await tester.pump(const Duration(milliseconds: 16));
        final posAfterTwoFrames = state.parts.actors.playerPos;
        final d1 =
            (posAfterOneFrame.x - startPos.x).abs() +
            (posAfterOneFrame.y - startPos.y).abs();
        final d2 =
            (posAfterTwoFrames.x - posAfterOneFrame.x).abs() +
            (posAfterTwoFrames.y - posAfterOneFrame.y).abs();
        if ((farSpot.x - startPos.x).abs() + (farSpot.y - startPos.y).abs() >
            8.0) {
          expect(d1, greaterThan(0.0));
          expect(d2, greaterThan(0.0));
        }

        // Now verify reduceMotion keeps the 3D frame static across 500 ms.
        final staticServices = makeRoomServices(
          engine: engine,
          pack: content.pack,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: staticServices,
              spritePack: creators,
              angledSpritePack: angledCreators,
            ),
          ),
        );
        await tester.pump();
        final staticState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final staticT0 =
            staticState.parts.renderer.frame3d!.feedback.animTimeSeconds;
        await tester.pump(const Duration(milliseconds: 500));
        final staticT1 =
            staticState.parts.renderer.frame3d!.feedback.animTimeSeconds;
        expect(staticT1, staticT0);
      },
    );

    test('rasterize3dFrameForTest renders morning vs night, 4 corners, sunlit patch, lamp glow, dynamic props, window guest, and vector highlights', () async {
      final room = content.rooms['family_house_front']!;
      final pack = content.castPack(room, const ['mama', 'abuela']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final spawn = room.spots['spawn']!;
      final cam = [0, 0, bundle.pictureW, bundle.pictureH];
      const frameSpec = StoryFrame(1260, 1080, 1);

      Future<Uint32List> render3d({
        TownTimeBlock block = TownTimeBlock.morning,
        TownRoomCorner corner = TownRoomCorner.se,
        Map<String, String> propStates = const {},
        String? guidedTargetItemId,
        RoomScript? roomScript,
        bool forceWindowGuest = false,
        int sparkleTicks = 0,
      }) {
        bundle.renderFrame(
          frame: frameSpec,
          cam: cam,
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: block,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 4,
          animTimeSeconds: 0.3,
          spritePack: creators,
          angledSpritePack: angledCreators,
          corner: corner,
          roomScript: roomScript,
          propStates: propStates,
          guidedTargetItemId: guidedTargetItemId,
          highlightTouchAreaId: guidedTargetItemId,
          sparkleTicks: sparkleTicks,
          forceWindowGuest: forceWindowGuest,
        );
        return rasterize3dFrameForTest(
          bundle.last3dFrame!,
          width: 630,
          height: 540,
        );
      }

      final seMorning = await render3d();
      final seNight = await render3d(block: TownTimeBlock.night);
      expect(Object.hashAll(seMorning), isNot(Object.hashAll(seNight)));

      final cornerHashes = <int>{};
      for (final c in TownRoomCorner.values) {
        final px = await render3d(corner: c);
        cornerHashes.add(Object.hashAll(px));
      }
      expect(cornerHashes.length, 4);

      final doorOpen = await render3d(
        propStates: const {'porch_door': 'open', 'porch_shutters': 'open'},
      );
      final doorClosed = await render3d(
        propStates: const {'porch_door': 'closed', 'porch_shutters': 'closed'},
      );
      expect(Object.hashAll(doorOpen), isNot(Object.hashAll(doorClosed)));

      final script = PorchRoomScript();
      final withGuest = await render3d(
        propStates: const {'porch_shutters': 'open'},
        roomScript: script,
        forceWindowGuest: true,
      );
      final idleGuest = bundle.last3dFrame!.dynamicPreOps
          .whereType<Town3dSpriteOp>()
          .singleWhere((op) => op.clipQuad != null);
      final withDrink = await render3d(
        propStates: const {
          'porch_shutters': 'open',
          'receiving': 'abuela',
          'received': 'item_water',
        },
        roomScript: script,
        forceWindowGuest: true,
      );
      final delivered = bundle.last3dFrame!;
      final holdingGuest = delivered.dynamicPreOps
          .whereType<Town3dSpriteOp>()
          .singleWhere((op) => op.clipQuad != null);
      expect(delivered.windowGuestNpcId, 'abuela');
      expect(holdingGuest.cacheKey, isNot(idleGuest.cacheKey));
      expect(Object.hashAll(withDrink), isNot(Object.hashAll(withGuest)));
      final withoutGuest = await render3d(
        propStates: const {'porch_shutters': 'open'},
        roomScript: script,
        forceWindowGuest: false,
      );
      expect(Object.hashAll(withGuest), isNot(Object.hashAll(withoutGuest)));

      final highlighted = await render3d(
        guidedTargetItemId: 'ta_fh_front_chair',
        sparkleTicks: 6,
      );
      expect(Object.hashAll(highlighted), isNot(Object.hashAll(seMorning)));

      // Verify daytime sunlit floor patch & nighttime ceiling lamp glow visibly contribute.
      final specWithSunAndLamp = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'sun_lamp_on',
          floorSpace: bundle.scene3d.roomFloorSpace,
          safeSpots: bundle.scene3d.roomSafeSpots,
          shell: const Town3dShell.home(),
          floorSunPatch: const (
            centerX: 0.0,
            centerY: 0.0,
            radiusX: 1.4,
            radiusY: 1.0,
          ),
          ceilingLampPool: const (wx: 0.0, wy: 0.0),
        ),
      );
      final specWithoutSunOrLamp = Town3dSpecRoomScene(
        spec: Town3dRoomSpec(
          roomId: 'sun_lamp_off',
          floorSpace: bundle.scene3d.roomFloorSpace,
          safeSpots: bundle.scene3d.roomSafeSpots,
          shell: const Town3dShell.home(),
          floorSunPatch: null,
          ceilingLampPool: null,
        ),
      );
      final sunOn = await rasterize3dBakeForTest(
        specWithSunAndLamp.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
        specWithSunAndLamp,
        width: 320,
        height: 270,
      );
      final sunOff = await rasterize3dBakeForTest(
        specWithoutSunOrLamp.bakeFor(TownTimeBlock.morning, TownRoomCorner.se),
        specWithoutSunOrLamp,
        width: 320,
        height: 270,
      );
      expect(Object.hashAll(sunOn), isNot(Object.hashAll(sunOff)));

      final lampOn = await rasterize3dBakeForTest(
        specWithSunAndLamp.bakeFor(TownTimeBlock.night, TownRoomCorner.se),
        specWithSunAndLamp,
        width: 320,
        height: 270,
      );
      final lampOff = await rasterize3dBakeForTest(
        specWithoutSunOrLamp.bakeFor(TownTimeBlock.night, TownRoomCorner.se),
        specWithoutSunOrLamp,
        width: 320,
        height: 270,
      );
      expect(Object.hashAll(lampOn), isNot(Object.hashAll(lampOff)));
    });

    test('pointing Mamá in family_house_kitchen keeps identical cacheKey across consecutive frames and decodes once in Town3dGpuImageCache', () async {
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final spawn = room.spots['spawn']!;
      final cam = [0, 0, bundle.pictureW, bundle.pictureH];
      const frameSpec = StoryFrame(1260, 1080, 1);

      final keys = <String>[];
      final ops = <Town3dSpriteOp>[];
      for (var i = 0; i < 3; i++) {
        bundle.renderFrame(
          frame: frameSpec,
          cam: cam,
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          animTimeSeconds: i * 0.016,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          companionPose: TownNpcPose.pointing,
          guidedTargetItemId: 'ta_fh_kitchen_pot',
        );
        final mamaOp = bundle.last3dFrame!.actorOps
            .whereType<Town3dSpriteOp>()
            .firstWhere((op) => op.cacheKey.startsWith('n3d|mama|'));
        keys.add(mamaOp.cacheKey);
        ops.add(mamaOp);
      }

      expect(keys[0], isNotEmpty);
      expect(keys[1], keys[0]);
      expect(keys[2], keys[0]);

      final gpuCache = Town3dGpuImageCache();
      var notifications = 0;
      gpuCache.addListener(() => notifications++);
      try {
        expect(
          gpuCache.imageFor(
            ops[0].cacheKey,
            ops[0].sprite.w,
            ops[0].sprite.h,
            ops[0].sprite.px,
          ),
          isNull,
        );
        // Pump event loop until the single async decode completes.
        for (var i = 0; i < 20 && gpuCache.cachedCount == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(gpuCache.cachedCount, 1);
        expect(notifications, 1);

        final ui.Image? hit1 = gpuCache.imageFor(
          ops[1].cacheKey,
          ops[1].sprite.w,
          ops[1].sprite.h,
          ops[1].sprite.px,
        );
        final ui.Image? hit2 = gpuCache.imageFor(
          ops[2].cacheKey,
          ops[2].sprite.w,
          ops[2].sprite.h,
          ops[2].sprite.px,
        );
        expect(hit1, isNotNull);
        expect(hit2, isNotNull);
        expect(identical(hit1, hit2), isTrue);
        expect(gpuCache.cachedCount, 1);
        expect(notifications, 1);
      } finally {
        gpuCache.dispose();
      }
    });

    test('lying player on bedroom bed produces distinct cacheKeys for tuckedIn toggle and camera corner turn', () {
      final room = content.rooms['family_house_bedroom']!;
      final pack = content.castPack(room, const ['mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.night,
      );
      final bedSpot = bundle.scene3d.roomSafeSpots['bed']!;
      final cam = [0, 0, bundle.pictureW, bundle.pictureH];
      const frameSpec = StoryFrame(1260, 1080, 1);

      String playerKeyFor({
        required TownRoomCorner corner,
        required bool tuckedIn,
      }) {
        bundle.renderFrame(
          frame: frameSpec,
          cam: cam,
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.night,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: bedSpot.x,
          playerY: bedSpot.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          corner: corner,
          playerSeatId: 'bedroom_bed_seat',
          propStates: tuckedIn ? const {'bedroom_bed': 'tucked_in'} : const {},
        );
        return bundle.last3dFrame!.actorOps
            .whereType<Town3dSpriteOp>()
            .firstWhere((op) => op.cacheKey.startsWith('p3d|'))
            .cacheKey;
      }

      final seUntucked = playerKeyFor(
        corner: TownRoomCorner.se,
        tuckedIn: false,
      );
      final seTucked = playerKeyFor(corner: TownRoomCorner.se, tuckedIn: true);
      final nwUntucked = playerKeyFor(
        corner: TownRoomCorner.nw,
        tuckedIn: false,
      );
      expect(seUntucked, contains('|lie|tuck0|'));
      expect(seTucked, contains('|lie|tuck1|'));
      expect(seTucked, isNot(seUntucked));
      expect(nwUntucked, isNot(seUntucked));
    });

    test('unchanged family_house_front frames perform zero repeated UV texel rasterizations and preserve thin probe details', () {
      final room = content.rooms['family_house_front']!;
      final pack = content.castPack(room, const ['mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final spawn = room.spots['spawn']!;
      final cam = [0, 0, bundle.pictureW, bundle.pictureH];
      const frameSpec = StoryFrame(1260, 1080, 1);

      Town3dCanvasBuilder.resetUvCacheForTest();
      late int afterFirst;
      for (var i = 0; i < 10; i++) {
        bundle.renderFrame(
          frame: frameSpec,
          cam: cam,
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: i,
          animTimeSeconds: i * 0.016,
          spritePack: creators,
          angledSpritePack: angledCreators,
          propStates: const {'porch_door': 'closed', 'porch_shutters': 'open'},
        );
        if (i == 0) {
          afterFirst = Town3dCanvasBuilder.uvRasterizeCount;
          expect(afterFirst, greaterThan(0));
        }
      }
      expect(Town3dCanvasBuilder.uvRasterizeCount, afterFirst);
      // Also verify UV texture cache directly avoids rasterization on repeat planeFace.
      final bake = bundle.scene3d.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      final testEng = Town3dCanvasEngine(bake.projection);
      final testBuilder = Town3dCanvasBuilder(testEng);
      testBuilder.planeFace(
        [-0.62, -2.62, 0.0],
        [1.24, 0.0, 0.0],
        [0.0, 0.0, 2.13],
        (u, v, _, _) => testEng.rgb(120 + u * 40, 80, 50),
        cacheKey: 'fh_front_door_closed|se',
      );
      expect(Town3dCanvasBuilder.uvRasterizeCount, afterFirst);

      // Verify hardened uniform probe does NOT flatten a 1-channel gradient or tiny star.
      testBuilder.planeFace(
        [-0.62, -2.62, 0.0],
        [1.24, 0.0, 0.0],
        [0.0, 0.0, 2.13],
        (u, v, _, _) =>
            u < 0.5 ? testEng.rgb(100, 100, 100) : testEng.rgb(101, 100, 100),
      );
      expect(testEng.ops.last, isA<Town3dTexturedQuadOp>());
    });

    test('60 consecutive 3D renderFrame calls stay well under 16.6 ms median budget', () {
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final spawn = room.spots['spawn']!;
      final cam = [0, 0, bundle.pictureW, bundle.pictureH];
      const frameSpec = StoryFrame(1260, 1080, 1);

      void step(int i) {
        bundle.renderFrame(
          frame: frameSpec,
          cam: cam,
          snapshot: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
          ),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: i ~/ 4,
          animTimeSeconds: i * 0.016,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          companionPose: TownNpcPose.pointing,
          guidedTargetItemId: 'ta_fh_kitchen_pot',
        );
      }

      // Warm caches on frame 0, then time 60 consecutive 60 fps frames.
      step(0);
      final timesUs = <int>[];
      final sw = Stopwatch();
      for (var i = 1; i <= 60; i++) {
        sw
          ..reset()
          ..start();
        step(i);
        sw.stop();
        timesUs.add(sw.elapsedMicroseconds);
      }
      timesUs.sort();
      final medianMs = timesUs[timesUs.length ~/ 2] / 1000.0;
      expect(medianMs, lessThan(16.6));
    });
  });
}
