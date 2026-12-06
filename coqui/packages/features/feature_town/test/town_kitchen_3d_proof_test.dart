import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_kitchen_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

class _TestPointBundle extends CachingAssetBundle {
  _TestPointBundle({this.fail = false});

  final bool fail;

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw FlutterError('missing asset: $key');
    final bytes = File('assets/town_props.tpp').readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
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
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  group('1. TPP1 Asset & 4-Corner 3D Kitchen Baking', () {
    test('town_props.tpp loads 79 props under 1.5 MB and loader caches & recovers on failure', () async {
      final file = File('assets/town_props.tpp');
      expect(file.lengthSync(), lessThan(1500000));
      expect(pointPack.assetIds.length, 79);

      TownPointPackLoader.resetCacheForTest();
      expect(TownPointPackLoader.loadedOrNull, isNull);

      Object? err;
      try {
        await TownPointPackLoader.loadCachedForTest(
          _TestPointBundle(fail: true),
        );
      } on Object catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(TownPointPackLoader.loadedOrNull, isNull);

      final good = _TestPointBundle();
      final loaded = await TownPointPackLoader.loadCachedForTest(good);
      expect(loaded.assetIds.length, 79);
      expect(TownPointPackLoader.loadedOrNull, same(loaded));
      expect(
        await TownPointPackLoader.loadCachedForTest(
          _TestPointBundle(fail: true),
        ),
        same(loaded),
      );
      TownPointPackLoader.resetCacheForTest();
    });

    test('all 4 corner views render rich 288x384 pictures with non-empty prop rects and disjoint solid obstacles', () {
      final scene = TownKitchen3dScene(pointPack: pointPack);
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
      );
      expect(bundle.is3dRoom, isTrue);
      expect(bundle.hasPointPack, isTrue);
      expect(bundle.pictureW, 288);
      expect(bundle.pictureH, 384);

      // Verify solid obstacle footprints are mutually non-overlapping.
      final obs = scene.obstacles;
      for (var i = 0; i < obs.length; i++) {
        for (var j = i + 1; j < obs.length; j++) {
          final a = obs[i];
          final b = obs[j];
          final overlapX =
              math.min(a.right, b.right) - math.max(a.left, b.left);
          final overlapY =
              math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
          final overlapArea = (overlapX > 0 && overlapY > 0)
              ? overlapX * overlapY
              : 0.0;
          expect(
            overlapArea,
            lessThan(1.0),
            reason: '${a.id} overlaps ${b.id}',
          );
        }
      }

      // Verify spawn and doorway threshold are outside every solid obstacle.
      final spawn = bundle.layout.spots['spawn']!;
      final door = bundle.layout.doorways.firstWhere(
        (d) => d.id == 'door_to_living',
      );
      final threshold = bundle.doorwayThresholdPoint(door);
      for (final pt in [spawn, threshold]) {
        for (final o in obs) {
          final inside =
              pt.x >= o.left &&
              pt.x <= o.right &&
              pt.y >= o.top &&
              pt.y <= o.bottom;
          expect(inside, isFalse, reason: '$pt inside obstacle ${o.id}');
        }
      }

      for (final corner in TownRoomCorner.values) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        expect(distinctColours(bake.baked.pix), greaterThan(120));
        expect(bake.doorwayRects['door_to_living'], isNotNull);
        final northWallVisible =
            corner == TownRoomCorner.se || corner == TownRoomCorner.sw;
        for (final ta in room.touchAreas) {
          final r = bake.touchRects[ta.id];
          if (ta.id == 'ta_fh_kitchen_kitchen' && !northWallVisible) {
            expect(
              r,
              isNull,
              reason:
                  'Culled North wall window should be omitted in ${corner.name}',
            );
            continue;
          }
          expect(r, isNotNull, reason: 'Missing ${ta.id} in ${corner.name}');
          expect(r!.w, greaterThan(0));
          expect(r.h, greaterThan(0));
        }
      }

      // Verify pot sits flush on stoveTopZ, tabletop items sit flush on tableTopZ,
      // and the 3 separated cutlery props have distinct non-overlapping projected 3D boxes.
      final stoveProp = pointPack['prop_stove']!;
      final stoveTopZ = (stoveProp.bounds.maxY - stoveProp.bounds.minY) * 1.08;
      final tableProp = pointPack['prop_dining_table']!;
      final tableTopZ =
          (tableProp.bounds.maxY - tableProp.bounds.minY) * 1.38 - 0.02;
      final seBake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final potTarget = seBake.hitTargets.firstWhere(
        (t) => t.itemId == 'item_pot',
      );
      expect((potTarget.worldCenter.z - stoveTopZ).abs(), lessThan(0.03));

      const tableItemIds = [
        'item_plate',
        'item_cup',
        'item_fork',
        'item_knife',
        'item_spoon',
        'item_bread',
        'item_butter',
      ];
      for (final id in tableItemIds) {
        final t = seBake.hitTargets.firstWhere((e) => e.itemId == id);
        expect(
          (t.worldCenter.z - tableTopZ).abs(),
          lessThan(0.03),
          reason: '$id not flush on tableTopZ',
        );
      }
      final utensilRects = [
        for (final id in const ['item_fork', 'item_knife', 'item_spoon'])
          seBake.hitTargets
              .firstWhere((e) => e.itemId == id)
              .screenRect(scene.width, scene.height),
      ];
      for (var i = 0; i < utensilRects.length; i++) {
        for (var j = i + 1; j < utensilRects.length; j++) {
          final a = utensilRects[i];
          final b = utensilRects[j];
          final ox = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x);
          final oy = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y);
          expect(
            ox > 0 && oy > 0,
            isFalse,
            reason: 'Utensil 3D boxes $i and $j overlapped',
          );
        }
      }
    });
  });

  group('2. 3D Box Hit-Testing & Floor Unprojection Across All 4 Corners', () {
    test('front-to-back hitTest resolves tall props & tabletop props over table, and unprojectFloor recovers walkable spots in all 4 yaws', () {
      final scene = TownKitchen3dScene(pointPack: pointPack);
      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
      );

      for (final corner in TownRoomCorner.values) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);

        // Tall & shelf & tabletop props resolve to themselves at their projected center
        // (for the tall fridge in NE view where the upper shelf coffee bag sits in front,
        // probe the lower unoccluded fridge door at 72% height).
        for (final key in const [
          'ta_fh_kitchen_fridge',
          'ta_fh_kitchen_pot',
          'ta_fh_kitchen_rice',
          'ta_fh_kitchen_egg',
          'ta_fh_kitchen_plate',
          'ta_fh_kitchen_bread',
          'door_to_living',
        ]) {
          final target = bake.hitTargets.firstWhere((t) => t.id == key);
          final r = target.screenRect(scene.width, scene.height);
          final px =
              (key == 'ta_fh_kitchen_plate' && corner == TownRoomCorner.sw)
              ? r.x + r.w * 0.72
              : r.x + r.w * 0.5;
          final py =
              (key == 'ta_fh_kitchen_fridge' && corner == TownRoomCorner.ne)
              ? r.y + r.h * 0.72
              : r.y + r.h * 0.5;
          final hit = bake.hitTest(px, py);
          expect(
            hit?.id,
            key,
            reason: 'Corner ${corner.name}: expected $key, got ${hit?.id}',
          );
        }

        // Open floor spot unprojects cleanly back to canonical floor coordinates.
        for (final spot in const [(x: 108.0, y: 260.0), (x: 68.0, y: 286.0)]) {
          final proj = bake.projectFloor(spot.x, spot.y);
          final unproj = bake.unprojectFloor(proj.x, proj.y);
          expect((unproj.x - spot.x).abs(), lessThan(0.25));
          expect((unproj.y - spot.y).abs(), lessThan(0.25));
          expect(bundle.runtime.isWalkable(unproj.x, unproj.y), isTrue);
        }
      }
    });
  });

  group('3. TownRoomScreen 3D Camera Follow, Zoom, Orbit, Hysteresis & Collision', () {
    testWidgets(
      'camera follow, whole-number 1x/2x zoom, integer stageScale*dpr, 4-corner orbit, hysteresis, collision, and doorway walk',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final room = content.rooms['family_house_kitchen']!;
        final pack = content.castPack(room, const ['abuela', 'mama']);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_kitchen',
            learnerLevel: CefrLevel.a1,
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              pointPack: pointPack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
            surfaceSize: const Size(420, 900),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        expect(bundle.is3dRoom, isTrue);
        expect(state.activeRoomCorner, TownRoomCorner.se);
        expect(state.cameraZoom, 1);

        // In A1 kid mode, Mamá's guidance spot for a kitchen prop resolves to the
        // 3D prop's walkable stand point rather than the legacy 2D touch rect.
        final guidedItemId = state.activeGuidanceBeat?.targetItemId;
        expect(guidedItemId, isNotNull);
        final expected3dSpot = bundle.standSpotFor3dItem(guidedItemId!);
        expect(expected3dSpot, isNotNull);
        final companionGoal = state.companionTarget ?? state.companionPosition;
        expect(companionGoal, isNotNull);
        expect((companionGoal!.x - expected3dSpot!.x).abs(), lessThan(0.1));
        expect((companionGoal.y - expected3dSpot.y).abs(), lessThan(0.1));
        expect(
          bundle.runtime.isWalkable(companionGoal.x, companionGoal.y),
          isTrue,
        );

        // Verify integer device pixels per art pixel (no fractional scaling).
        final stageSize = tester.getSize(
          find.byKey(TownRoomScreen.stagePixelViewKey),
        );
        final stageScale = stageSize.width / state.currentFrame.w;
        final devicePixelsPerArtPixel = stageScale * 1.0;
        expect(
          (devicePixelsPerArtPixel - devicePixelsPerArtPixel.round()).abs(),
          lessThan(1e-6),
        );

        // Camera follow tracks player movement across the 288px 3D room
        // while staying within the SE corner hysteresis comfort zone.
        final initialCam = state.currentCamera;
        final openFloorSpot = bundle.projectFloorPoint(
          68,
          320,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, openFloorSpot.x, openFloorSpot.y);
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(state.currentCamera[0], isNot(initialCam[0]));
        expect(state.activeRoomCorner, TownRoomCorner.se);

        // Zoom toggle switches cleanly between 1x and 2x whole-number zoom.
        expect(find.byKey(TownRoomScreen.cameraZoomButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomScreen.cameraOrbitButtonKey), findsOneWidget);
        expect(state.cameraZoom, 1);
        await tester.tap(find.byKey(TownRoomScreen.cameraZoomButtonKey));
        await tester.pump();
        expect(state.cameraZoom, 2);
        expect(state.currentCamera[2], state.currentFrame.w ~/ 2);
        expect(state.currentCamera[3], state.currentFrame.h ~/ 2);

        await tester.tap(find.byKey(TownRoomScreen.cameraZoomButtonKey));
        await tester.pump();
        expect(state.cameraZoom, 1);
        expect(state.currentCamera[2], state.currentFrame.w);

        // Tapping a 3D prop walks up and auto-zooms to 2x; tapping empty floor returns to 1x.
        state.setCameraZoom(1, pin: false);
        await tester.pump();
        final plateRect = bundle.projectedRectForItemOrTouchArea(
          'ta_fh_kitchen_plate',
          corner: state.activeRoomCorner,
        )!;
        await tapScenePixel(
          tester,
          plateRect.x + plateRect.w * 0.5,
          plateRect.y + plateRect.h * 0.5,
        );
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(state.cameraZoom, 2);
        final nearTableOpen = bundle.projectFloorPoint(
          162,
          340,
          corner: state.activeRoomCorner,
        );
        await tapScenePixel(tester, nearTableOpen.x, nearTableOpen.y);
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(state.cameraZoom, 1);

        // 4-corner orbit cycles through all 4 corners cleanly.
        state.setRoomCorner(TownRoomCorner.se, pin: false);
        await tester.pump();
        for (final expected in [
          TownRoomCorner.sw,
          TownRoomCorner.nw,
          TownRoomCorner.ne,
          TownRoomCorner.se,
        ]) {
          await tester.tap(find.byKey(TownRoomScreen.cameraOrbitButtonKey));
          await tester.pump();
          expect(state.activeRoomCorner, expected);
          await tester.pump(const Duration(milliseconds: 300));
          expect(state.isCornerTransitioning, isFalse);
        }

        // Spatial hysteresis keeps current corner inside center deadband and switches near far corners.
        final scene = bundle.scene3d!;
        expect(
          scene.suggestCornerForPlayer(108, 280, TownRoomCorner.se),
          TownRoomCorner.se,
        );
        expect(
          scene.suggestCornerForPlayer(108, 280, TownRoomCorner.sw),
          TownRoomCorner.sw,
        );
        expect(
          scene.suggestCornerForPlayer(182, 240, TownRoomCorner.se),
          TownRoomCorner.sw,
        );
        expect(
          scene.suggestCornerForPlayer(176, 358, TownRoomCorner.se),
          TownRoomCorner.nw,
        );
        expect(
          scene.suggestCornerForPlayer(38, 358, TownRoomCorner.sw),
          TownRoomCorner.ne,
        );

        // Solid furniture footprint blocks walking through the dining table center.
        final tableCenter = TownKitchen3dScene.floorSpace.toLayout(1.18, 0.68);
        expect(
          bundle.runtime.isWalkable(tableCenter.x, tableCenter.y),
          isFalse,
        );

        // Tapping door_to_living walks to doorway and dispatches TravelTo family_house_living.
        state.setCameraZoom(1, pin: false);
        state.setRoomCorner(TownRoomCorner.se, pin: true);
        await tester.pump(const Duration(milliseconds: 300));
        final door = bundle.layout.doorways.firstWhere(
          (d) => d.id == 'door_to_living',
        );
        final doorRect = bundle.doorwayRect(
          door,
          corner: state.activeRoomCorner,
        );
        engine.commands.clear();
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w * 0.5,
          doorRect.y + doorRect.h * 0.5,
        );
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 75));
          if (engine.commands.whereType<TravelTo>().isNotEmpty) break;
        }
        expect(
          engine.commands.whereType<TravelTo>().map((c) => c.roomId),
          contains('family_house_living'),
        );
      },
    );
  });

  group('4. Visual Proof PNG Export Hook', () {
    test('exports 4-corner and zoom-2x PNG renders when EXPORT_KITCHEN_3D_SHOTS is set', () {
      const defineDir = String.fromEnvironment('EXPORT_KITCHEN_3D_SHOTS');
      final envDir = Platform.environment['EXPORT_KITCHEN_3D_SHOTS'] ?? '';
      final outDir = defineDir.isNotEmpty ? defineDir : envDir;

      final room = content.rooms['family_house_kitchen']!;
      final pack = content.castPack(room, const ['abuela', 'mama']);
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        initialBlock: TownTimeBlock.morning,
      );
      final snap = TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_kitchen',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        money: 25,
        appearance: CreatorCatalog.defaultKidAppearance,
        areaNeeds: const {},
        unlockedBuildingIds: const {'family_house'},
      );
      final flags = TownVisualFlags.computeFlags(
        layout: bundle.layout,
        snapshot: snap,
        isHomeBuilding: true,
        activeHomeItemToggles: const {},
      );
      final engine = PpEngine(w: 288, h: 384, s: 32);
      final spawn = bundle.layout.spots['spawn']!;
      final fullFrame = const StoryFrame(288, 384, 1);

      for (final corner in TownRoomCorner.values) {
        final buf = Uint32List(288 * 384);
        bundle.renderFrame(
          engine: engine,
          display: buf,
          frame: fullFrame,
          cam: const [0, 0, 288, 384],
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
          isA1KidMode: true,
          companionNpcId: 'mama',
          corner: corner,
        );
        expect(distinctColours(buf), greaterThan(140));
        if (outDir.isNotEmpty) {
          Directory(outDir).createSync(recursive: true);
          File('$outDir/kitchen_3d_${corner.name}.png')
              .writeAsBytesSync(encodePng(buf, 288, 384, scale: 2));
        }
      }

      // Close-up zoom=2 render into 216x384 display buffer.
      const zoomFrame = StoryFrame(216, 384, 1);
      final tableStand = bundle.standSpotForTouchArea(
        bundle.layout.touchAreas.firstWhere(
          (t) => t.id == 'ta_fh_kitchen_plate',
        ),
      );
      final plateRect = bundle.projectedRectForItemOrTouchArea(
        'ta_fh_kitchen_plate',
        corner: TownRoomCorner.se,
      )!;
      final playerProj = bundle.projectFloorPoint(
        tableStand.x,
        tableStand.y,
        corner: TownRoomCorner.se,
      );
      final zoomCam = bundle.cameraAt(
        tableStand.x,
        tableStand.y,
        zoom: 2,
        frame: zoomFrame,
        corner: TownRoomCorner.se,
        focusPicX: (playerProj.x + plateRect.x + plateRect.w * 0.5) * 0.5,
        focusPicY:
            (playerProj.y - 16.0 + plateRect.y + plateRect.h * 0.5) * 0.5,
      );
      final zoomBuf = Uint32List(216 * 384);
      bundle.renderFrame(
        engine: engine,
        display: zoomBuf,
        frame: zoomFrame,
        cam: zoomCam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: true,
        activeFlags: flags,
        activeHomeItemToggles: const {},
        playerX: tableStand.x,
        playerY: tableStand.y,
        playerDirection: CreatorDirection.back,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        isA1KidMode: true,
        companionNpcId: 'mama',
        companionPosition: (x: tableStand.x - 36, y: tableStand.y),
        companionPose: TownNpcPose.kneeling,
        guidedTargetItemId: 'item_plate',
        corner: TownRoomCorner.se,
      );
      expect(distinctColours(zoomBuf), greaterThan(100));
      if (outDir.isNotEmpty) {
        Directory(outDir).createSync(recursive: true);
        File('$outDir/kitchen_3d_closeup_zoom2.png')
            .writeAsBytesSync(encodePng(zoomBuf, 216, 384, scale: 2));
      }
    });
  });
}
