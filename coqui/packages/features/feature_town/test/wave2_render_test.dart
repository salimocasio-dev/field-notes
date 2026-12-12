import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_art.dart';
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
          expect(drawn['mama']!.sprite.w, greaterThan(100));
        } else if (room == 'kitchen') {
          expect(drawn, contains('abuela'));
          expect(script.propStates['kitchen_guineo_bunch'], '0');
        }
      }
    });
  }
}
