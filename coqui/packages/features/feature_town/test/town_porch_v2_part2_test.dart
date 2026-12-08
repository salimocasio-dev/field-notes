import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_doorway_signs.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

({int minX, int maxX, int minY, int maxY})? _opaqueBounds(Sprite s) {
  var minX = s.w;
  var maxX = -1;
  var minY = s.h;
  var maxY = -1;
  for (var y = 0; y < s.h; y++) {
    final row = y * s.w;
    for (var x = 0; x < s.w; x++) {
      if ((s.px[row + x] >>> 24) == 0) continue;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  return maxY < minY ? null : (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
}

int _pixelDiff(Uint32List a, Uint32List b) {
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) n++;
  }
  return n;
}

final class _ProbeRoomScript implements RoomScript {
  _ProbeRoomScript({this.npcs = const {}, this.propStates = const {}});

  @override
  String get companionId => 'mama';
  @override
  final Map<String, NpcStageView> npcs;
  @override
  final Map<String, String> propStates;
  @override
  String? get playerSeatId => null;

  @override
  String get roomId => 'family_house_front';
  @override
  List<QuestCard> get quests => const [];
  @override
  HeldItemView? get heldItem => null;
  @override
  Set<String> get playerCosmetics => const {};
  @override
  Set<String> get hiddenDoorwayIds => const {};
  @override
  String? get highlightTargetId => null;
  @override
  Map<String, RoomTarget> get targets => const {};
  @override
  void onEnter(RoomCtx c) {}
  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;
  @override
  bool onTapProp(RoomCtx c, String propId) => false;
  @override
  bool onTapChair(RoomCtx c, String chairId) => false;
  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;
  @override
  bool onTapSelf(RoomCtx c) => false;
  @override
  bool onDrinkHeld(RoomCtx c) => false;
  @override
  bool onPutDownHeld(RoomCtx c) => false;
  @override
  void onIdle(RoomCtx c) {}
  @override
  void restore(Map<String, Object?> data) {}
  @override
  Map<String, Object?> save() => const {};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack esPack;
  late TownRoomLayout frontLayout;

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
    frontLayout = esPack.rooms['family_house_front']!;
  });

  TownRoomVisualBundle buildFrontBundle() => TownRoomVisualBundle.build(
    layout: frontLayout,
    pack: esPack,
    isHomeBuilding: true,
    worldSprites: world,
    pointPack: pointPack,
    angledPropPack: angledProps,
    initialBlock: TownTimeBlock.morning,
  );

  group('1. Abuela-in-window quad clipping & cutaway suppression', () {
    test('Abuela clips strictly inside 30-deg window quad with zero stucco spill and cutawayBox suppressed in NW/NE', () {
      final scene =
          createTown3dRoomScene(
                'family_house_front',
                pointPack: pointPack,
                angledPropPack: angledProps,
              )!
              as Town3dSpecRoomScene;
      expect(familyHouseFront3dSpec.windowOpening!.cutawayBox, isNull);

      for (final hiddenCorner in const [TownRoomCorner.nw, TownRoomCorner.ne]) {
        final bake = scene.bakeFor(TownTimeBlock.morning, hiddenCorner);
        expect(bake.touchRects['ta_fh_front_window'], isNull);
      }

      final abuela = esPack.npcs['abuela']!;
      final guestRaw = TownRoomArt.composeNpcSprite8(
        spritePack: angledCreators,
        appearance: abuela.appearance,
        frameIndex: 0,
        direction: CharacterDirection8.front,
      );
      final guest = TownRoomFx.cropAndSmoothScale(
        guestRaw,
        'test_win_guest',
        factor: 1.0,
      );

      for (final corner in const [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        final e = bake.engine;

        bake.baked.restoreInto(e);
        scene.renderDynamicPreActors(
          e,
          bake,
          const {},
          0,
          propStates: const {'porch_shutters': 'open'},
        );
        final withoutGuest = Uint32List.fromList(e.pix);

        bake.baked.restoreInto(e);
        scene.setWindowGuestSprite(guest);
        scene.renderDynamicPreActors(
          e,
          bake,
          const {},
          0,
          propStates: const {'porch_shutters': 'open'},
        );
        scene.setWindowGuestSprite(null);
        final withGuest = Uint32List.fromList(e.pix);

        // Compute inverse affine mapping of the exact interior glass quad.
        const minX = -2.42 + 0.04;
        const maxX = -1.24 - 0.04;
        const y = -2.6 - 0.07;
        const minZ = 1.05 + 0.04;
        const maxZ = 2.20 - 0.04;
        final s0 = e.project(minX, y, minZ);
        final s1 = e.project(maxX, y, minZ);
        final s2 = e.project(minX, y, maxZ);
        final dsxU = s1.sx - s0.sx;
        final dsyU = s1.sy - s0.sy;
        final dsxV = s2.sx - s0.sx;
        final dsyV = s2.sy - s0.sy;
        final invDet = 1.0 / (dsxU * dsyV - dsyU * dsxV);

        var changedInside = 0;
        var changedOutside = 0;
        for (var py = 0; py < e.H; py++) {
          final row = py * e.W;
          for (var px = 0; px < e.W; px++) {
            final idx = row + px;
            if (withGuest[idx] == withoutGuest[idx]) continue;
            final rx = px + 0.5 - s0.sx;
            final ry = py + 0.5 - s0.sy;
            final u = (rx * dsyV - ry * dsxV) * invDet;
            final v = (dsxU * ry - dsyU * rx) * invDet;
            if (u >= 0.0 && u <= 1.0 && v >= 0.0 && v <= 1.0) {
              changedInside++;
            } else {
              changedOutside++;
            }
          }
        }
        expect(
          changedInside,
          greaterThan(150),
          reason: '$corner guest visible',
        );
        expect(changedOutside, 0, reason: '$corner zero exterior stucco spill');
      }
    });
  });

  group('2. Real seated pose & bistro chair facingYaw', () {
    test('applySeatedPoseToSpriteCopy compresses standing figure and anchors hips on seatZ', () {
      final standing = TownRoomArt.composeCharacter8(
        spritePack: angledCreators,
        appearance: CreatorCatalog.defaultKidAppearance,
        direction: CharacterDirection8.frontRight,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      final w = angledCreators.cellWidth;
      final h = angledCreators.cellHeight;
      final standSprite = Sprite(w, h, standing);
      final seatedSprite = TownRoomArt.applySeatedPoseToSpriteCopy(
        standing,
        w: w,
        h: h,
      );
      final standBounds = _opaqueBounds(standSprite)!;
      final seatBounds = _opaqueBounds(seatedSprite)!;
      expect(
        seatBounds.maxY - seatBounds.minY,
        lessThan(standBounds.maxY - standBounds.minY),
      );

      final kidChair = familyHouseFront3dSpec.props.firstWhere(
        (p) => p.id == 'ta_fh_front_chair',
      );
      final kidSeat = familyHouseFront3dSpec.seats.firstWhere(
        (s) => s.id == 'porch_chair_kid',
      );
      expect(kidChair.facingYaw, closeTo(kidSeat.facingYaw, 1e-6));

      final mamaChair = familyHouseFront3dSpec.props.firstWhere(
        (p) => p.id == 'ta_fh_front_chair_2',
      );
      final mamaSeat = familyHouseFront3dSpec.seats.firstWhere(
        (s) => s.id == 'porch_chair_mama',
      );
      expect(mamaChair.facingYaw, closeTo(mamaSeat.facingYaw, 1e-6));

      final bundle = buildFrontBundle();
      final scene = bundle.scene3d!;
      final frame = StoryFrame(scene.width, scene.height, 1);
      final engine = PpEngine(
        w: frontLayout.sizeW,
        h: frontLayout.sizeH,
        s: 26,
      );
      final cam = [0, 0, scene.width, scene.height];

      // Render Mamá seated vs Mamá standing at seatZ=0.42 projection level.
      final seatedNpcDrawn = <String, TownDrawnFigure>{};
      final seatedBuf = Uint32List(frame.w * frame.h);
      final seatedHits = bundle.renderFrame(
        engine: engine,
        display: seatedBuf,
        frame: frame,
        cam: cam,
        snapshot: porchSnapshot(),
        pack: esPack,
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
        npcDrawnOut: seatedNpcDrawn,
        playerSeatId: 'porch_chair_kid',
        npcSeatIds: const {'mama': 'porch_chair_mama'},
      );
      final mamaSeatedFig = seatedNpcDrawn['mama']!;
      final mamaHit = seatedHits['mama']!;
      final expectedAnchor =
          (mamaSeatedFig.sprite.h * TownRoomArt.seatedHipAnchorRatio).round();
      expect(
        mamaHit.y,
        closeTo(mamaSeatedFig.y - expectedAnchor, 2.0),
        reason:
            'Seated hitRect shifts with hip anchorY so legs extend below seat',
      );

      // Verify seated sprite head is much lower than an unseated standing sprite placed on seatZ.
      final standMamaSprite = TownRoomFx.cropAndSmoothScale(
        TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: esPack.npcs['mama']!.appearance,
          frameIndex: 0,
          direction: CharacterDirection8.front,
        ),
        'test_mama_stand',
        factor: 1.32,
      );
      final seatedHeadTop = mamaSeatedFig.y - expectedAnchor;
      final standingOnCushionHeadTop = mamaSeatedFig.y - standMamaSprite.h;
      expect(seatedHeadTop, greaterThan(standingOnCushionHeadTop + 15.0));
    });
  });

  group(
    '3. Dynamic open/closed front door & Abuela anchored at holding_door',
    () {
      test('static bake omits door leaf/knob, open doorway renders warm glow & inward leaf, and Abuela stays anchored', () {
        final scene =
            createTown3dRoomScene(
                  'family_house_front',
                  pointPack: pointPack,
                  angledPropPack: angledProps,
                )!
                as Town3dSpecRoomScene;
        final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
        final e = bake.engine;

        // Sample center of closed doorway & brass knob position in static bake:
        // static bake must NOT contain brown door leaf or brass knob.
        final pDoorMid = e.project(0.0, -2.62, 1.0);
        final staticPx =
            bake.baked.pix[pDoorMid.sy.round() * e.W + pDoorMid.sx.round()];
        final staticR = staticPx & 0xFF;
        final staticG = (staticPx >> 8) & 0xFF;
        final staticB = (staticPx >> 16) & 0xFF;
        // Ambient backdrop is dark cool-brown/purple (all channels <= 50).
        expect(staticR, lessThan(60));
        expect(staticG, lessThan(60));
        expect(staticB, lessThan(60));

        // Closed state draws brown door & brass knob.
        bake.baked.restoreInto(e);
        scene.renderDynamicPreActors(
          e,
          bake,
          const {},
          0,
          propStates: const {'porch_door': 'closed'},
        );
        final closedBuf = Uint32List.fromList(e.pix);
        final pKnob = e.project(0.45, -2.56, 1.0);
        final knobPx = closedBuf[pKnob.sy.round() * e.W + pKnob.sx.round()];
        expect(knobPx & 0xFF, greaterThan(110));
        expect((knobPx >> 8) & 0xFF, greaterThan(90));
        expect((knobPx >> 16) & 0xFF, lessThan(80));

        // Open state draws warm doorway glow and no closed-door knob.
        bake.baked.restoreInto(e);
        scene.renderDynamicPreActors(
          e,
          bake,
          const {},
          0,
          propStates: const {'porch_door': 'open'},
        );
        final openBuf = Uint32List.fromList(e.pix);
        final openKnobPx = openBuf[pKnob.sy.round() * e.W + pKnob.sx.round()];
        // Warm interior glow: high R and G, moderate B.
        expect(openKnobPx & 0xFF, greaterThan(200));
        expect((openKnobPx >> 8) & 0xFF, greaterThan(170));
        expect(_pixelDiff(closedBuf, openBuf), greaterThan(5000));

        // Abuela at abuela_door_spot with location == 'holding_door' is NOT bumped
        // even when player stands directly on abuela_door_spot.
        final bundle = buildFrontBundle();
        final doorSpot = familyHouseFrontSafeSpots['abuela_door_spot']!;
        final abuelaDoorScript = _ProbeRoomScript(
          propStates: const {'porch_door': 'open'},
          npcs: {
            'mama': NpcStageView(
              npcId: 'mama',
              spotId: PorchRoomScript.mamaDoorSpotId,
            ),
            'abuela': NpcStageView(
              npcId: 'abuela',
              location: 'holding_door',
              spotId: PorchRoomScript.abuelaDoorSpotId,
            ),
          },
        );
        final frame = StoryFrame(scene.width, scene.height, 1);
        final display = Uint32List(frame.w * frame.h);
        final npcDrawn = <String, TownDrawnFigure>{};
        bundle.renderFrame(
          engine: PpEngine(w: frontLayout.sizeW, h: frontLayout.sizeH, s: 26),
          display: display,
          frame: frame,
          cam: [0, 0, scene.width, scene.height],
          snapshot: porchSnapshot(),
          pack: esPack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: doorSpot.x,
          playerY: doorSpot.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          npcDrawnOut: npcDrawn,
          roomScript: abuelaDoorScript,
        );
        final expectedProj = bundle.projectFloorPoint(doorSpot.x, doorSpot.y);
        expect(npcDrawn['abuela']!.x, closeTo(expectedProj.x, 1.0));
        expect(npcDrawn['abuela']!.y, closeTo(expectedProj.y, 1.0));
      });
    },
  );

  group('4. Mamá sprite poses, backTurned, sparkle bbox & mama_spot', () {
    test('warm sparkle & scoldingWarm keep horizontal bbox unchanged on 144x192 angled cells, kneeling drops ~30%, and mama_spot is on porch tiles', () {
      final mama = esPack.npcs['mama']!;
      for (final dir in const [
        CharacterDirection8.front,
        CharacterDirection8.frontRight,
        CharacterDirection8.frontLeft,
      ]) {
        final idle = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: mama.appearance,
          frameIndex: 0,
          direction: dir,
          pose: TownNpcPose.idle,
        );
        final waving = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: mama.appearance,
          frameIndex: 0,
          direction: dir,
          pose: TownNpcPose.waving,
          warmReaction: true,
        );
        final scolding = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: mama.appearance,
          frameIndex: 0,
          direction: dir,
          pose: TownNpcPose.scoldingWarm,
        );
        final bIdle = _opaqueBounds(idle)!;
        final bWave = _opaqueBounds(waving)!;
        final bScold = _opaqueBounds(scolding)!;
        expect(bWave.minX, bIdle.minX, reason: '$dir wave minX');
        expect(bWave.maxX, bIdle.maxX, reason: '$dir wave maxX');
        expect(bScold.minX, bIdle.minX, reason: '$dir scold minX');
        expect(bScold.maxX, bIdle.maxX, reason: '$dir scold maxX');
        expect(buffersEqual(idle.px, scolding.px), isFalse);
      }

      // Kneeling preserves ~30% vertical drop even after cropAndSmoothScale.
      final stand8 = TownRoomArt.composeNpcSprite8(
        spritePack: angledCreators,
        appearance: mama.appearance,
        frameIndex: 0,
        direction: CharacterDirection8.front,
        pose: TownNpcPose.idle,
      );
      final kneel8 = TownRoomArt.composeNpcSprite8(
        spritePack: angledCreators,
        appearance: mama.appearance,
        frameIndex: 0,
        direction: CharacterDirection8.front,
        pose: TownNpcPose.kneeling,
        warmReaction: true,
      );
      final standScaled = TownRoomFx.cropAndSmoothScale(
        stand8,
        'test_stand_scaled',
        factor: 1.32,
      );
      final kneelScaled = TownRoomFx.cropAndSmoothScale(
        kneel8,
        'test_kneel_scaled',
        factor: 1.32,
      );
      final ratio = kneelScaled.h / standScaled.h;
      expect(ratio, inInclusiveRange(0.62, 0.76));

      // mama_spot lies on the tiled porch (wy < -0.43).
      final mamaSpot = familyHouseFrontSafeSpots['mama_spot']!;
      final mamaSpotW = familyHouseFrontFloorSpace.toWorld(
        mamaSpot.x,
        mamaSpot.y,
      );
      expect(mamaSpotW.y, lessThan(-0.43));
    });

    test('backTurned: true renders rear-facing in 3D & CreatorDirection.back in 2D', () {
      final bundle = buildFrontBundle();
      final scene = bundle.scene3d!;
      final frame = StoryFrame(scene.width, scene.height, 1);
      final cam = [0, 0, scene.width, scene.height];

      final frontScript = _ProbeRoomScript(
        npcs: const {
          'mama': NpcStageView(
            npcId: 'mama',
            spotId: 'mama_spot',
            backTurned: false,
          ),
        },
      );
      final backScript = _ProbeRoomScript(
        npcs: const {
          'mama': NpcStageView(
            npcId: 'mama',
            spotId: 'mama_spot',
            backTurned: true,
          ),
        },
      );

      final frontDrawn = <String, TownDrawnFigure>{};
      final backDrawn = <String, TownDrawnFigure>{};
      bundle.renderFrame(
        engine: PpEngine(w: frontLayout.sizeW, h: frontLayout.sizeH, s: 26),
        display: Uint32List(frame.w * frame.h),
        frame: frame,
        cam: cam,
        snapshot: porchSnapshot(),
        pack: esPack,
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
        npcDrawnOut: frontDrawn,
        roomScript: frontScript,
      );
      bundle.renderFrame(
        engine: PpEngine(w: frontLayout.sizeW, h: frontLayout.sizeH, s: 26),
        display: Uint32List(frame.w * frame.h),
        frame: frame,
        cam: cam,
        snapshot: porchSnapshot(),
        pack: esPack,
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
        npcDrawnOut: backDrawn,
        roomScript: backScript,
      );
      expect(
        buffersEqual(
          frontDrawn['mama']!.sprite.px,
          backDrawn['mama']!.sprite.px,
        ),
        isFalse,
      );

      // 2D fallback (angledSpritePack: null) uses CreatorDirection.back when backTurned is true.
      final back2dDrawn = <String, TownDrawnFigure>{};
      bundle.renderFrame(
        engine: PpEngine(w: frontLayout.sizeW, h: frontLayout.sizeH, s: 26),
        display: Uint32List(frame.w * frame.h),
        frame: frame,
        cam: cam,
        snapshot: porchSnapshot(),
        pack: esPack,
        isHomeBuilding: true,
        activeFlags: const {},
        activeHomeItemToggles: const {},
        playerX: 108,
        playerY: 332,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        angledSpritePack: null,
        npcDrawnOut: back2dDrawn,
        roomScript: backScript,
      );
      final expectedBack2d = TownRoomFx.lit(
        TownRoomArt.composeNpcSprite(
          spritePack: creators,
          appearance: esPack.npcs['mama']!.appearance,
          frameIndex: 0,
          direction: CreatorDirection.back,
        ),
        TownLight.of(TownTimeBlock.morning),
      );
      expect(
        buffersEqual(back2dDrawn['mama']!.sprite.px, expectedBack2d.px),
        isTrue,
      );
    });

    testWidgets(
      'scolding_warm from PorchRoomScript resolves to TownNpcPose.scoldingWarm',
      (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final base = fakeServices(reduceMotion: true);
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final kv = FakeKeyValueStore();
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
          townPack: esPack,
        );

        await tester.pumpWidget(
          wrapRoom(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                devicePixelRatio: 3.0,
              ),
              child: TownRoomScreen(
                services: services,
                spritePack: creators,
                angledSpritePack: angledCreators,
                worldSprites: world,
                pointPack: pointPack,
                angledPropPack: angledProps,
                lifeStage: TownSaveStore.lifeStageKid,
              ),
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final host = state.roomHost!;
        playPorchThroughThirst(host);
        // Try taking Mamá's juice while Mamá is watching -> scolding_warm!
        host.tapProp(PorchRoomScript.mamaJuiceId);
        await tester.pump();
        expect(host.script.npcs['mama']?.pose, 'scolding_warm');
        expect(state.companionPose, TownNpcPose.scoldingWarm);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('5. Enlarged drinks, grounded shadows, roof clamp, pot 2 & doorway signs', () {
    test('drinks are enlarged/non-overlapping, front_parts has no shadowBox, roof is clamped, pot 2 is in SE crop, and screenDirectionForCorner rotates all 4 corners', () {
      // Drinks hitBoxes: bottle taller than glasses, non-overlapping.
      final glassBox = familyHouseFront3dSpec.props
          .firstWhere((p) => p.id == 'ta_fh_front_drinking_glass')
          .hitBox!;
      final juiceBox = familyHouseFront3dSpec.props
          .firstWhere((p) => p.id == 'ta_fh_front_juice')
          .hitBox!;
      final bottleBox = familyHouseFront3dSpec.props
          .firstWhere((p) => p.id == 'ta_fh_front_water')
          .hitBox!;
      expect(
        bottleBox.maxZ - bottleBox.minZ,
        greaterThan(glassBox.maxZ - glassBox.minZ),
      );
      expect(
        bottleBox.maxZ - bottleBox.minZ,
        greaterThan(juiceBox.maxZ - juiceBox.minZ),
      );
      bool boxesOverlap(Town3dWorldBox a, Town3dWorldBox b) =>
          a.minX < b.maxX &&
          a.maxX > b.minX &&
          a.minY < b.maxY &&
          a.maxY > b.minY;
      expect(boxesOverlap(glassBox, juiceBox), isFalse);
      expect(boxesOverlap(glassBox, bottleBox), isFalse);
      expect(boxesOverlap(juiceBox, bottleBox), isFalse);

      // Held/poured visual diff.
      final scene =
          createTown3dRoomScene(
                'family_house_front',
                pointPack: pointPack,
                angledPropPack: angledProps,
              )!
              as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final e = bake.engine;
      bake.baked.restoreInto(e);
      scene.renderDynamicPreActors(
        e,
        bake,
        const {},
        0,
        propStates: const {
          'porch_water_bottle': 'pours:3',
          'porch_water_glass': 'empty',
        },
      );
      final fullBuf = Uint32List.fromList(e.pix);
      bake.baked.restoreInto(e);
      scene.renderDynamicPreActors(
        e,
        bake,
        const {},
        0,
        propStates: const {
          'porch_water_bottle': 'held',
          'porch_water_glass': 'water',
        },
      );
      final heldBuf = Uint32List.fromList(e.pix);
      expect(_pixelDiff(fullBuf, heldBuf), greaterThan(200));

      // No shadowBox calls remain in front_parts.dart.
      final frontPartsSrc = File('lib/src/rooms/specs/front_parts.dart')
          .readAsStringSync();
      expect(frontPartsSrc.contains('shadowBox'), isFalse);

      // Roof clamped to _halfW (-3.0..3.0): outside x=-3.12/+3.12 at z=2.48 is NOT painted roof.
      for (final ox in const [-3.12, 3.12]) {
        final pOut = e.project(ox, -2.68, 2.48);
        final ix = pOut.sx.round();
        final iy = pOut.sy.round();
        if (ix >= 0 && ix < e.W && iy >= 0 && iy < e.H) {
          final px = bake.baked.pix[iy * e.W + ix];
          final r = px & 0xFF;
          // Terracotta roof has high red (~174-198); ambient backdrop is <= 40.
          expect(
            r,
            lessThan(60),
            reason: 'Roof leaked outside _halfW at x=$ox',
          );
        }
      }

      // plant_small_pot_2 inside SE portrait camera crop and walkable standWorld.
      final pot2Rect = bake.touchRects['plant_small_pot_2']!;
      expect(pot2Rect.x, greaterThanOrEqualTo(234.0));
      expect(pot2Rect.x + pot2Rect.w, lessThanOrEqualTo(234.0 + 792.0));
      final bundle = buildFrontBundle();
      final pot2Stand = familyHouseFrontFloorSpace.toLayout(0.86, 0.55);
      expect(bundle.runtime.isWalkable(pot2Stand.x, pot2Stand.y), isTrue);
      expect(
        bundle.runtime.findPath(familyHouseFrontSafeSpots['spawn']!, pot2Stand),
        isNotEmpty,
      );

      // RoomDoorwaySigns.screenDirectionForCorner rotates all 4 corners accurately.
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.north,
          TownRoomCorner.se,
        ),
        TownDoorwayDirection.north,
      );
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.north,
          TownRoomCorner.sw,
        ),
        TownDoorwayDirection.west,
      );
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.north,
          TownRoomCorner.nw,
        ),
        TownDoorwayDirection.south,
      );
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.north,
          TownRoomCorner.ne,
        ),
        TownDoorwayDirection.east,
      );
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.east,
          TownRoomCorner.sw,
        ),
        TownDoorwayDirection.north,
      );
      expect(
        RoomDoorwaySigns.screenDirectionForCorner(
          TownDoorwayDirection.exit,
          TownRoomCorner.nw,
        ),
        TownDoorwayDirection.north,
      );
    });
  });
}
