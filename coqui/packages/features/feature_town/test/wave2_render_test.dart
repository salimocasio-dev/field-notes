import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/room/room_stage_motion.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_porch_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = loadPorchEsPack();
  final angled = CreatorSpritePack.decode(
    File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
    File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
  );
  final world = TownWorldSpritePack.decode(
    File('assets/town_world_manifest.json').readAsStringSync(),
    File('assets/town_world_sprites.bin').readAsBytesSync(),
  );
  FamilyHouseScript at(String room, FamilyHouseStep step) {
    final script = FamilyHouseScript(roomId: 'family_house_$room', pack: pack);
    script.debugState
      ..step = step
      ..quest = step.questNumber;
    return script;
  }

  test(
    'the open door moves Abuela off the window and onto the porch on resume',
    () {
      final front = at('front', FamilyHouseStep.q2CloseDoor);
      final state = front.debugState
        ..porchDoor = 'open'
        ..abuelaAt = 'at_window'
        ..porchShutters = 'open';
      front.restore(state.toJson());
      final arrival = front.propStateOverridesForBeat(
        FamilyHouseBeats.porchArrival,
      );
      final abuela = front.npcs['abuela']!;
      expect(abuela.location, 'porch');
      expect(arrival['from'], 'abuela_threshold');
      expect(arrival['to'], abuela.spotId);
      final exit = front.propStateOverridesForBeat(
        FamilyHouseBeats.porchFarewell,
      );
      expect(exit['to'], arrival['from']);
      expect(exit['porch_door'], 'open');
    },
  );
  test(
    'Sofia invites both balls, points for practice and walks off for farewell',
    () {
      final patio = at('patio', FamilyHouseStep.q12WantPlay);
      expect(patio.npcs['hermana']!.pose, 'invite');
      expect(patio.npcs['hermana']!.pointTargetId, isNull);
      patio.debugState
        ..step = FamilyHouseStep.q12Ball3
        ..q12Draw = 'GG';
      expect(patio.npcs['hermana']!.pointTargetId, 'ta_fh_patio_ball_small');
      expect(patio.highlightTargetId, isNull);
      patio.debugState.helpShown = true;
      expect(patio.highlightTargetId, patio.npcs['hermana']!.pointTargetId);
      expect(
        patio.propStateOverridesForBeat(FamilyHouseBeats.patioFarewell)['to'],
        'patio_exit',
      );
    },
  );
  test('guest walks clear the child at the door and on patio resume', () {
    for (final front in [true, false]) {
      final script = front
          ? at('front', FamilyHouseStep.q2CloseDoor)
          : at('patio', FamilyHouseStep.q12Goodbye);
      final bundle = TownRoomVisualBundle.build(
        layout: pack.rooms[script.roomId]!,
        pack: pack,
        isHomeBuilding: true,
      );
      final scene = bundle.scene3d!;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final player = front
          ? TownNpcPoses.find3dHitTarget(
              scene,
              bake,
              'ta_fh_front_door',
            )!.standPoint!
          : scene.roomSafeSpots['spawn']!;
      final child = bake.floorSpace.toWorld(player.x, player.y);
      final beat = front
          ? FamilyHouseBeats.porchArrival
          : FamilyHouseBeats.patioFarewell;
      final motion = RoomStageMotion();
      final props = script.propStateOverridesForBeat(beat);
      for (var tick = 0; tick < 10; tick++) {
        final pos = motion
            .walk(bundle, props, beat, tick, false, player: player)
            .values
            .single;
        final guest = bake.floorSpace.toWorld(pos.x, pos.y);
        final dx = guest.x - child.x, dy = guest.y - child.y;
        expect(dx * dx + dy * dy, greaterThan(.6 * .6));
      }
      final settled = motion.walk(
        bundle,
        props,
        beat,
        10,
        false,
        player: player,
      );
      expect(
        motion.walk(bundle, props, Object(), 0, true, player: player),
        settled,
      );
      if (front) {
        expect(settled, isEmpty);
      } else {
        expect(settled['hermana'], scene.roomSafeSpots['patio_exit']);
      }
    }
  });
  test('Papi keeps the sofa while pointing to the chair', () {
    final living = at('living', FamilyHouseStep.q11SitKidChair);
    living.debugState
      ..papaLivingSpot = 'papa_sofa_spot'
      ..papaLivingSeatId = null;
    expect(living.npcs['papa']!.pose, 'pointing');
    expect(living.npcs['papa']!.seatId, 'living_papa_sofa_seat');
  });
  for (final corner in TownRoomCorner.values) {
    test(
      'Q11 seated Papi reaches past his outline toward the chair in ${corner.name}',
      () {
        final script = at('living', FamilyHouseStep.q11SitKidChair);
        script.debugState.papaLivingSpot = 'papa_sofa_spot';
        final view = script.npcs['papa']!;
        expect(view.pointTargetId, 'ta_fh_living_chair');
        final scene = TownRoomVisualBundle.build(
          layout: pack.rooms[script.roomId]!,
          pack: pack,
          isHomeBuilding: true,
          worldSprites: world,
        ).scene3d!;
        final seat = scene.seatById(view.seatId!)!;
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        final origin = bake.projectWorld(seat.wx, seat.wy, seat.seatZ);
        final chair = TownNpcPoses.rect3d(scene, bake, view.pointTargetId!)!;
        final dx = chair.x + chair.w / 2 - origin.x;
        final dy = chair.y + chair.h / 2 - origin.y;
        final npc = pack.npcs['papa']!;
        final skin = CharacterCompositor.rampFromColor(
          TownCharacterSwatches.byId(npc.appearance.skinToneId)!.color,
        );
        for (final frame in [0, 1]) {
          Sprite render({required bool measuring}) =>
              TownNpcPoses.composeRoomNpcSprite(
                npc: npc,
                measuring: measuring,
                inHouse: true,
                npcStageView: view,
                isCompanion: false,
                isGuest: true,
                companionPose: TownNpcPose.idle,
                companionWarmReaction: false,
                companionDirection: CreatorDirection.front,
                companionWorldYaw: null,
                npcWorldYaws: const {},
                isBackTurned: false,
                npcSeat: seat,
                npcFrameIdx: frame,
                useAngled3d: true,
                scene3d: scene,
                bake3d: bake,
                corner: corner,
                clampedPlayer: scene.roomSafeSpots['spawn']!,
                initialSpot: seat.standPoint,
                spritePack: null,
                angledSpritePack: angled,
                guidedTargetItemId: null,
                guidedDoorwayId: null,
                playerRect3d: null,
                npcHitRects: const {},
                rect2d: (_) => null,
              );
          final body = render(measuring: true);
          final pose = render(measuring: false);
          final pad = (pose.w - body.w) ~/ 2;
          // The chair can be almost directly above or below the shoulder.
          // Compare against the unposed outline on each row, including the head.
          int edgeAt(int y) {
            var x = dx > 0 ? body.w - 1 : 0;
            while (x >= 0 &&
                x < body.w &&
                body.px[y * body.w + x] >>> 24 == 0) {
              x += dx > 0 ? -1 : 1;
            }
            return x + pad;
          }

          final sy = (body.h * .38).round();
          final sx = edgeAt(sy);
          final tx = dx + (pose.w >> 1) - sx;
          final ty =
              dy + (body.h * TownRoomArt.seatedHipAnchorRatio).round() - sy;
          final distance = math.sqrt(tx * tx + ty * ty);
          var reach = 0.0;
          for (final (i, pixel) in pose.px.indexed) {
            if (!skin.contains(pixel)) continue;
            final x = i % pose.w, y = i ~/ pose.w;
            if ((x - edgeAt(y)) * dx.sign < 3) continue;
            final across = ((x - sx) * ty - (y - sy) * tx) / distance;
            if (across.abs() > 4) continue;
            final along = ((x - sx) * tx + (y - sy) * ty) / distance;
            reach = math.max(reach, along);
          }
          expect(reach, greaterThan(body.h * .27), reason: 'frame $frame');
        }
      },
    );
  }
  test(
    'window waves replace the resting arm and preserve the opposite hand',
    () {
      final scene = TownRoomVisualBundle.build(
        layout: pack.rooms['family_house_front']!,
        pack: pack,
        isHomeBuilding: true,
      ).scene3d!;
      const corner = TownRoomCorner.se;
      final bake = scene.bakeFor(TownTimeBlock.morning, corner);
      final small = CreatorSpritePack.decode(
        File('assets/creator_manifest.json').readAsStringSync(),
        File('assets/creator_sprites.bin').readAsBytesSync(),
      );
      for (final (id, step) in [
        ('abuela', FamilyHouseStep.q1MeetAbuela),
        ('papa', FamilyHouseStep.q8GreetPapi),
      ]) {
        final script = at('front', step);
        script.debugState
          ..abuelaAt = id == 'abuela' ? 'at_window' : 'kitchen'
          ..papaAt = id == 'papa' ? 'at_window' : 'living'
          ..porchShutters = 'open';
        final appearance = TownNpcPoses.houseAppearance(
          pack.npcs[id]!.appearance,
        );
        final skin = CharacterCompositor.rampFromColor(
          TownCharacterSwatches.byId(appearance.skinToneId)!.color,
        ).map(bake.light.apply).toSet();
        for (final hd in [true, false]) {
          for (final frame in [0, 1]) {
            final wave = TownNpcPoses.composeWindowGuest(
              scene3d: scene,
              bake: bake,
              pack: pack,
              roomScript: script,
              activeFlags: const {},
              corner: corner,
              animTick: frame * 5,
              light: bake.light,
              useAngled3d: hd,
              spritePack: small,
              angledSpritePack: angled,
              npcHitRects: {},
            )!;
            final reason = '$id hd=$hd frame=$frame';
            // The left arm still reaches the hip. Only the raised hand
            // should be visible to the right of the torso.
            final hands = [
              for (final (i, c) in wave.px.indexed)
                if (skin.contains(c)) (x: i % wave.w, y: i ~/ wave.w),
            ];
            final low = hands.where((p) => p.y > wave.h * .52);
            expect(low, isNotEmpty, reason: reason);
            expect(low.every((p) => p.x < wave.w / 2), isTrue, reason: reason);
            expect(
              hands.any((p) => p.y < wave.h * .22 && p.x > wave.w * .87),
              isTrue,
              reason: reason,
            );
            for (var y = (wave.h * .44).round(); y < wave.h * .55; y++) {
              expect(
                wave.px.getRange(
                  y * wave.w + (wave.w * .79).ceil(),
                  (y + 1) * wave.w,
                ),
                everyElement(0),
                reason: reason,
              );
            }
          }
        }
      }
    },
  );
  test(
    'cropped 1x view eases between speakers and snaps for reduced motion',
    () {
      final bundle = TownRoomVisualBundle.build(
        layout: pack.rooms['family_house_front']!,
        pack: pack,
        isHomeBuilding: true,
      );
      final scene = bundle.scene3d!;
      final player = scene
          .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
          .floorSpace
          .toLayout(0, 0);
      final camera = RoomCameraController()..setZoom(1);
      int focus(double x, {bool snap = false}) => camera
          .computeCam(
            bundle: bundle,
            frame: StoryFrame(480, scene.height, 1),
            playerX: player.x,
            playerY: player.y,
            block: TownTimeBlock.morning,
            reduceMotion: snap,
            walking: false,
            focusTargetPic: (x: x, y: scene.height / 2),
          )
          .first;
      final left = focus(0);
      final right = focus(scene.width.toDouble(), snap: true);
      expect(right, greaterThan(left));
      final moving = focus(0);
      expect(moving, inExclusiveRange(left, right));
      expect(focus(0), inExclusiveRange(left, moving));
      expect(focus(0, snap: true), left);
      expect(focus(0), left);
    },
  );
  test('only empty pillarbox pixels fade into Noche ground', () {
    final e = PpEngine(w: 48, h: 48, s: 12);
    e.zb.fillRange(0, e.zb.length, -100);
    e.zb[e.W] = 1;
    final foreground = e.rgb(90, 80, 70);
    e.pix.fillRange(0, e.pix.length, foreground);
    TownRoomFx.blendPillarboxEdges(e);
    const ground = NocheColors.ground;
    final color = e.rgb(
      (ground.r * 255).round(),
      (ground.g * 255).round(),
      (ground.b * 255).round(),
    );
    expect(e.pix.first, color);
    expect(e.pix.last, color);
    expect(e.pix[e.W], foreground);
    expect(e.pix[e.W ~/ 2], foreground);
  });
  test('floor plan and goal use the current step', () {
    final kitchen = at('kitchen', FamilyHouseStep.q10PickGuineo);
    expect(kitchen.unlockedRoomIds, contains('family_house_living'));
    expect(kitchen.unlockedRoomIds, isNot(contains('family_house_patio')));
    for (final (step, icon) in [
      (FamilyHouseStep.q10GivePapaGuineo, 'item_banana'),
      (FamilyHouseStep.q10GivePapaJuice, 'item_juice'),
      (FamilyHouseStep.q13WashHands, 'item_soap'),
      (FamilyHouseStep.q13TakeEat, 'item_banana'),
      (FamilyHouseStep.q15SleepBed, 'item_bed'),
    ]) {
      kitchen.debugState
        ..quest = step.questNumber
        ..step = step;
      expect(kitchen.quests.last.iconItemIds.first, icon);
    }
    expect(kitchen.unlockedRoomIds, contains('family_house_bedroom'));
  });
  test('foreground pixels occlude both hard and soft target outlines', () {
    final e = PpEngine(w: 48, h: 48, s: 12);
    for (final soft in [false, true]) {
      e.pix.fillRange(0, e.pix.length, 0xff101010);
      e.zb.fillRange(0, e.zb.length, 0);
      e.zb[12 * 48 + 18] = 2;
      if (soft) {
        TownRoomFx.softOutline(e, 12, 12, 24, 24, frontDepth: 1);
      } else {
        TownRoomFx.glowRim(e, 12, 12, 24, 24, breath: 1, frontDepth: 1);
      }
      expect(e.pix[12 * 48 + 18], 0xff101010);
      expect(e.pix[12 * 48 + 19], isNot(0xff101010));
    }
  });
  test('portrait camera frames both the learner and the speaking guest', () {
    final bundle = TownRoomVisualBundle.build(
      layout: pack.rooms['family_house_front']!,
      pack: pack,
      isHomeBuilding: true,
    );
    final scene = bundle.scene3d!;
    final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
    final player = bake.floorSpace.toLayout(1.78, -.20);
    final learner = bake.projectFloor(player.x, player.y);
    final guest = scene.roomSafeSpots['mama_flowers_spot']!;
    final speaker = bake.projectFloor(guest.x, guest.y);
    final view = Town3dRoomScene.cameraViewForViewport(
      availW: 430,
      availH: 932,
      pictureW: scene.width,
      pictureH: scene.height,
      cameraZoom: 2,
    );
    for (final zoom in [1, 2]) {
      final camera = RoomCameraController()..setZoom(zoom);
      final cam = camera.computeCam(
        bundle: bundle,
        frame: StoryFrame(view.w, view.h, 1),
        playerX: player.x,
        playerY: player.y,
        block: TownTimeBlock.morning,
        reduceMotion: true,
        walking: false,
        viewW: view.w,
        viewH: view.h,
        focusTargetPic: (x: speaker.x, y: speaker.y - 92),
      );
      for (final x in [speaker.x, learner.x]) {
        expect(x, inInclusiveRange(cam[0] + 48, cam[0] + cam[2] - 48));
      }
    }
  });
  test('HD body whites belong to footwear, never to sleeve or skirt gaps', () {
    var checked = 0;
    for (final id in [
      'body_casual_skirt',
      'body_kid_dress',
      'body_hoodie',
      'body_casual_tee',
      'body_child',
    ]) {
      final body = angled.bodies[id]!;
      final whites = <int>{
        for (final (index, c) in body.palette.indexed)
          if (c >>> 24 > 240 &&
              c & 255 > 240 &&
              (c >> 8) & 255 > 240 &&
              (c >> 16) & 255 > 240)
            index,
      };
      var shoes = 0;
      for (final frames in [body.idleFrames8!, body.walkFrames8!]) {
        for (final frame in frames.values.expand((cells) => cells)) {
          checked++;
          final pixels = frame.indices;
          final foot =
              pixels.lastIndexWhere((i) => body.palette[i] >>> 24 > 0) ~/
              angled.cellWidth;
          final top =
              pixels.indexWhere((i) => body.palette[i] >>> 24 > 0) ~/
              angled.cellWidth;
          for (var i = 0; i < pixels.length; i++) {
            if (!whites.contains(pixels[i])) continue;
            final row = i ~/ angled.cellWidth;
            // A rear foot lifts to knee level mid-stride.
            final shoeBand = frames == body.idleFrames8 ? .76 : .61;
            if (row < top + (foot - top) * shoeBand) {
              fail('$id has a matte pixel at row $row');
            }
            shoes++;
          }
        }
      }
      expect(shoes, greaterThan(0), reason: id);
    }
    expect(checked, 320);
  });
  test(
    'pointing leaves the lower garment intact and uses the catalog swatch',
    () {
      final appearance = pack.npcs['mama']!.appearance;
      final clean = TownNpcPoses.houseAppearance(
        appearance.copyWith(
          gearIds: ['acc_tote_bag', 'acc_backpack', 'acc_glasses'],
        ),
      );
      expect(clean.gearIds, ['acc_glasses']);
      final pixels = Uint32List(144 * 192);
      for (var y = 16; y < 176; y++) {
        pixels.fillRange(y * 144 + 50, y * 144 + 94, 0xff555555);
      }
      final posed = TownNpcPoses.applyPointingPoseToSpriteCopy(
        pixels,
        w: 144,
        h: 192,
        appearance: appearance,
        pointAngleRad: 0,
      );
      expect(posed.px.skip(104 * 144), orderedEquals(pixels.skip(104 * 144)));
      final sleeve = posed.px[77 * 144 + 96];
      expect(sleeve & 255, greaterThan((sleeve >> 16) & 255));
      expect(pixels[77 * 144 + 96], 0);
    },
  );
  for (final width in [320.0, 390.0, 430.0]) {
    test('need badge takes priority over door labels at $width', () {
      final badge = Rect.fromCenter(
        center: Offset(width / 2, 200),
        width: 68,
        height: 64,
      );
      final doors = pack.rooms['family_house_living']!.doorways;
      final plates = RoomDoorwayLayout.placeFixedHousePlates(
        anchors: [
          for (final d in doors)
            (
              doorway: d,
              screenDir: TownDoorwayDirection.north,
              cx: width / 2,
              top: 178.0,
              sx0: 0.0,
              sx1: width,
              width: RoomDoorwayLayout.pillBoxW,
            ),
        ],
        visLeft: 0,
        visRight: width,
        minTop: 60,
        maxTop: 420,
        needBadge: badge,
        characterRects: [Rect.fromLTWH(width / 2 - 36, 234, 72, 96)],
      );
      expect(plates, hasLength(doors.length));
      for (final plate in plates) {
        expect(
          Rect.fromLTWH(
            plate.left,
            plate.top,
            RoomDoorwayLayout.pillBoxW,
            RoomDoorwayLayout.housePlateH,
          ).overlaps(badge),
          isFalse,
        );
      }
    });
  }
  for (final (room, step) in [
    ('front', FamilyHouseStep.q3GiveAbuela1),
    ('living', FamilyHouseStep.q10GivePapaGuineo),
    ('bedroom', FamilyHouseStep.q15SleepBed),
    ('patio', FamilyHouseStep.q12Ball3),
    ('kitchen', FamilyHouseStep.q13TakeEat),
  ]) {
    test('House $room actors and targets align across all camera corners', () {
      final id = 'family_house_$room';
      final bundle = TownRoomVisualBundle.build(
        layout: pack.rooms[id]!,
        pack: pack,
        isHomeBuilding: true,
        worldSprites: world,
      );
      final scene = bundle.scene3d!;
      final script = FamilyHouseScript(roomId: id, pack: pack);
      script.restore(
        (FamilyHouseState()
              ..step = step
              ..quest = step.questNumber
              ..abuelaAt = (room == 'front' ? 'porch' : 'kitchen')
              ..abuelaSpot = 'guest_abuela_spot'
              ..papaLivingSpot = 'chair_living_spot'
              ..bedroomBed = room == 'bedroom' ? 'tucked_in' : 'idle'
              ..playerSeatId = room == 'bedroom' ? 'bedroom_bed_seat' : null
              ..playerSeatRoomId = room == 'bedroom' ? id : null
              ..q12Draw = 'GG'
              ..kitchenGuineo = 'offered'
              ..abuelaHeldItemId = room == 'kitchen' ? 'item_banana' : null)
            .toJson(),
      );
      for (final corner in TownRoomCorner.values) {
        final frame = StoryFrame(scene.width, scene.height, 1);
        final display = Uint32List(frame.w * frame.h);
        final drawn = <String, TownDrawnFigure>{};
        final player = room == 'bedroom'
            ? scene.roomSafeSpots['bed']!
            : scene.roomSafeSpots['spawn']!;
        final origins = <String, TownPoint>{};
        late TownPicRect learner;
        final hits = bundle.renderFrame(
          npcSpotsOut: origins,
          playerRectOut: (r) => learner = r,
          engine: PpEngine(w: 216, h: 384, s: 26),
          display: display,
          frame: frame,
          cam: [0, 0, scene.width, scene.height],
          snapshot: porchSnapshot(roomId: id),
          pack: pack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: player.x,
          playerY: player.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          angledSpritePack: angled,
          npcDrawnOut: drawn,
          roomScript: script,
          corner: corner,
          isA1KidMode: true,
          companionNpcId: 'mama',
          companionPosition:
              scene.roomSafeSpots[room == 'front'
                  ? 'mama_serving_spot'
                  : 'mama_spot'],
          companionPose: room == 'front' || room == 'living'
              ? TownNpcPose.pointing
              : TownNpcPose.idle,
          guidedTargetItemId: script.highlightTargetId,
        );
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        expect(drawn, contains('mama'));
        for (final id in drawn.keys) {
          final rect = hits[id]!;
          expect(drawn[id]!.x, closeTo(rect.x + rect.w / 2, 1));
          expect(origins, contains(id));
        }
        if (room == 'bedroom') {
          final pillow = bake.projectWorld(-1.72, -1.96, .85);
          expect(learner.x + learner.w / 2, closeTo(pillow.x, 1));
          expect(learner.y + learner.h * .55, closeTo(pillow.y, 1));
          expect(learner.w, lessThan(85));
        } else if (room == 'patio') {
          expect(drawn, contains('hermana'));
          for (final swapped in ['true', 'false']) {
            final state = {'patio_balls_swapped': swapped};
            final balls = [
              for (final key in ['ta_fh_patio_ball', 'ta_fh_patio_ball_small'])
                TownNpcPoses.find3dHitTarget(
                  scene,
                  bake,
                  key,
                  propStates: state,
                )!,
            ];
            expect(
              balls.first.worldCenter.x,
              swapped == 'true' ? -2.15 : -1.62,
            );
            expect(balls.first.standPoint, isNot(balls.last.standPoint));
            for (final target in balls) {
              final spot = target.standPoint!;
              final stand = bake.floorSpace.toWorld(spot.x, spot.y);
              for (final ball in balls) {
                final dx = stand.x - ball.worldCenter.x;
                final dy = stand.y - ball.worldCenter.y;
                expect(dx * dx + dy * dy, greaterThan(.6 * .6));
              }
              expect(bundle.runtime.clampToWalkable(spot.x, spot.y), spot);
            }
          }
        } else if (room == 'front' || room == 'living') {
          final recipient = room == 'front' ? 'abuela' : 'papa';
          final anchor = origins[recipient]!;
          final approach = TownNpcPoses.pickStandSpotBesideNpc(
            bundle: bundle,
            anchor: anchor,
            player: player,
            avoidAnchors: origins.values.toList(),
            corner: corner,
            block: TownTimeBlock.morning,
          );
          expect(approach, isNot(player));
          if (room == 'living') {
            expect(approach, scene.seatById('living_chair_seat')!.standPoint);
          } else {
            expect(bundle.runtime.isSegmentWalkable(anchor, approach), isTrue);
          }
          expect(bundle.runtime.findPath(player, approach).last, approach);
          final mama = drawn['mama']!;
          final guest = drawn[recipient]!;
          final body = mama.sprite;
          expect(body.w, greaterThan(100));
          // A side-on torso has one resting arm. A second resting arm
          // alongside the raised hand widens the silhouette considerably.
          final torsoWidth = body.w - 2 * TownNpcPoses.pointingPadding(body.h);
          expect(torsoWidth, lessThan(body.h * .34));
          if ((guest.x - mama.x).abs() > 1.2 * body.h) {
            // For a side-on view the outermost pixel is the pointing
            // fingertip. Its ray must reach the chest, not the feet.
            final right = guest.x > mama.x;
            final shoulderY = mama.y - body.h * .70;
            final chestY =
                guest.y -
                guest.sprite.h *
                    ((room == 'living' ? TownRoomArt.seatedHipAnchorRatio : 1) -
                        .39);
            final slope = (chestY - shoulderY) / (guest.x - mama.x);
            final xs = [
              for (final (index, px) in body.px.indexed)
                if (px >>> 24 != 0) index % body.w,
            ];
            final edge = xs.reduce((a, b) => (right ? a > b : a < b) ? a : b);
            final rows = [
              for (var y = 0; y < body.h; y++)
                if (body.px[y * body.w + edge] >>> 24 != 0) y,
            ];
            final tipX = mama.x + edge - body.w / 2;
            final tipY = mama.y - body.h + (rows.first + rows.last) / 2;
            expect((tipX - mama.x).abs(), greaterThan(44));
            expect(
              tipY,
              closeTo(shoulderY + slope * (tipX - mama.x), 9),
              reason: '$room $corner',
            );
          }
        } else if (room == 'kitchen') {
          expect(drawn, contains('abuela'));
          expect(script.propStates['kitchen_guineo_bunch'], '0');
        }
      }
    });
  }
}
