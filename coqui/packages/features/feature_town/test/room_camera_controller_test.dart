import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_stage_motion.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownRoomVisualBundle bundle;
  late StoryFrame frame;

  setUpAll(() {
    final content = TownShotContent.load('es');
    final room = content.rooms['family_house_kitchen']!;
    bundle = TownRoomVisualBundle.build(
      layout: room,
      pack: content.castPack(room, const ['abuela', 'mama']),
      isHomeBuilding: true,
      worldSprites: TownWorldSpritePack.decode(
        File('assets/town_world_smooth_angled_manifest.json')
            .readAsStringSync(),
        File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
      ),
    );
    frame = Town3dRoomScene.stageFrameForViewport(
      availW: 390,
      availH: 844,
      dpr: 3,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: 2,
    );
  });

  TownPoint spawn() {
    final s = bundle.layout.spots['spawn']!;
    return (x: s.x, y: s.y);
  }

  List<int> camFor(
    RoomCameraController camera, {
    TownPoint? player,
    bool walking = false,
    bool reduceMotion = false,
  }) {
    final p = player ?? spawn();
    return camera.computeCam(
      bundle: bundle,
      frame: frame,
      playerX: p.x,
      playerY: p.y,
      block: TownTimeBlock.morning,
      reduceMotion: reduceMotion,
      walking: walking,
    );
  }

  RoomCameraController roomCamera() =>
      RoomCameraController()..resetForRoom(is3d: true);

  void drag(RoomCameraController camera, double dx, double dy) => camera.dragBy(
    screenDx: dx,
    screenDy: dy,
    displayW: 390,
    cam: camFor(camera),
  );

  void expectInsideMargins(List<int> cam, {String? reason}) {
    final scene = bundle.scene3d;
    expect(cam[0], greaterThanOrEqualTo(scene.marginX), reason: reason);
    expect(cam[1], greaterThanOrEqualTo(scene.marginY), reason: reason);
    expect(
      cam[0] + cam[2],
      lessThanOrEqualTo(bundle.pictureW - scene.marginX),
      reason: reason,
    );
    expect(
      cam[1] + cam[3],
      lessThanOrEqualTo(bundle.pictureH - scene.marginY),
      reason: reason,
    );
  }

  /// Whether the follow aim point sits in the inner 60% of [cam].
  bool inDeadZone(RoomCameraController camera, List<int> cam, TownPoint p) {
    final proj = bundle.projectFloorPoint(p.x, p.y, corner: camera.corner);
    final x = proj.x;
    final y = proj.y - 66;
    return x >= cam[0] + cam[2] * 0.2 &&
        x <= cam[0] + cam[2] * 0.8 &&
        y >= cam[1] + cam[3] * 0.2 &&
        y <= cam[1] + cam[3] * 0.8;
  }

  test('a new room starts unpinned at se, 2x in 3D and 1x in 2D', () {
    final camera = RoomCameraController()
      ..setZoom(1)
      ..setCorner(TownRoomCorner.nw, pin: true)
      ..resetForRoom(is3d: true);
    expect(camera.zoom, 2);
    expect(camera.corner, TownRoomCorner.se);
    expect(camera.cornerPinnedByUser, isFalse);
    expect(camera.zoomPinnedByUser, isFalse);
    expect((camera.panPicX, camera.panPicY), (0.0, 0.0));

    camera.resetForRoom(is3d: false);
    expect(camera.zoom, 1);
  });

  test('setZoom clamps to 1 or 2, records the pin and resets the pan', () {
    final camera = roomCamera();
    drag(camera, -40, -10);
    expect(camera.panPicX, isNot(0.0));

    expect(camera.setZoom(2), isFalse);
    expect(camera.panPicX, isNot(0.0), reason: 'no change keeps the pan');

    expect(camera.setZoom(0), isTrue);
    expect(camera.zoom, 1);
    expect(camera.zoomPinnedByUser, isTrue);
    expect((camera.panPicX, camera.panPicY), (0.0, 0.0));
    expect(camFor(camera), [0, 0, bundle.pictureW, bundle.pictureH]);

    // Dragging does nothing in the overview.
    drag(camera, -40, -10);
    expect((camera.panPicX, camera.panPicY), (0.0, 0.0));

    expect(camera.setZoom(7, pin: false), isTrue);
    expect(camera.zoom, 2);
    expect(camera.zoomPinnedByUser, isFalse);
  });

  test('setCorner resets the pan, and a pinned corner never auto-turns', () {
    final camera = roomCamera();
    // A far-right spot suggests turning away from se.
    expect(camera.cornerAfterWalkStop(bundle, 182, 240), TownRoomCorner.sw);
    expect(camera.cornerAfterWalkStop(bundle, 108, 280), isNull);

    drag(camera, -40, -10);
    expect(camera.setCorner(TownRoomCorner.nw, pin: true), isTrue);
    expect(camera.cornerPinnedByUser, isTrue);
    expect((camera.panPicX, camera.panPicY), (0.0, 0.0));
    expect(camera.cornerAfterWalkStop(bundle, 38, 358), isNull);
    expect(camera.cornerAfterWalkStop(bundle, 182, 240), isNull);
  });

  test('dragging right shows what is to the left, in picture px', () {
    final camera = roomCamera();
    final before = camFor(camera);
    drag(camera, 40, 0);
    expect(camera.panPicX, closeTo(-40 * before[2] / 390, 1e-9));
    expect(camFor(camera)[0], lessThan(before[0]));
  });

  test('huge drags in all four directions never leave the margins', () {
    for (final corner in TownRoomCorner.values) {
      for (final (dx, dy) in const [
        (1e5, 0.0),
        (-1e5, 0.0),
        (0.0, 1e5),
        (0.0, -1e5),
      ]) {
        final camera = roomCamera()..setCorner(corner, pin: true);
        drag(camera, dx, dy);
        final cam = camFor(camera);
        final reason = '${corner.name} drag ($dx, $dy)';
        expectInsideMargins(cam, reason: reason);
        // The pan is held to what the margins allow, not what was dragged.
        expect(camera.panPicX.abs(), lessThan(bundle.pictureW), reason: reason);
        expect(camera.panPicY.abs(), lessThan(bundle.pictureH), reason: reason);
      }
    }
  });

  test('huge drags reach every legal edge from any floor point', () {
    // The lowest and highest the crop may start on one axis.
    (int, int) legal(int view, int picture, int margin) =>
        picture - 2 * margin >= view
        ? (margin, picture - margin - view)
        : (0, math.max(0, picture - view));

    final points = <TownPoint>[
      for (var y = 0.0; y < bundle.layout.sizeH; y += 8)
        for (var x = 0.0; x < bundle.layout.sizeW; x += 8)
          if (bundle.runtime.isWalkable(x, y)) (x: x, y: y),
    ];
    expect(points.length, greaterThanOrEqualTo(50));

    var tried = 0;
    var reached = 0;
    final missed = <String>[];
    for (final corner in TownRoomCorner.values) {
      for (final p in points) {
        // A drag moves the picture, so dragging the finger up reveals what is
        // below. Each row: drag, camera axis, whether it should hit the max.
        for (final (name, dx, dy, axis, toMax) in const [
          ('reveal down', 0.0, -1e5, 1, true),
          ('reveal up', 0.0, 1e5, 1, false),
          ('reveal right', -1e5, 0.0, 0, true),
          ('reveal left', 1e5, 0.0, 0, false),
        ]) {
          final camera = roomCamera()..setCorner(corner, pin: true);
          camera.dragBy(
            screenDx: dx,
            screenDy: dy,
            displayW: 390,
            cam: camFor(camera, player: p),
          );
          final cam = camFor(camera, player: p);
          final (min, max) = axis == 0
              ? legal(cam[2], bundle.pictureW, bundle.scene3d.marginX)
              : legal(cam[3], bundle.pictureH, bundle.scene3d.marginY);
          expect(max, greaterThan(min), reason: 'there is room to pan');
          expectInsideMargins(cam);
          tried++;
          if ((cam[axis] - (toMax ? max : min)).abs() <= 1) {
            reached++;
          } else {
            missed.add('${corner.name} (${p.x}, ${p.y}) $name: ${cam[axis]}');
          }
        }
      }
    }
    // ignore: avoid_print
    print(
      'pan reach: ${points.length} floor points per corner, '
      '$reached of $tried edges reached '
      '(${(100 * reached / tried).toStringAsFixed(1)}%)',
    );
    expect(missed.take(5), isEmpty);
    expect(reached, tried);
  });

  test('a listening prompt shows the whole room unless the zoom is pinned', () {
    final camera = roomCamera();
    drag(camera, -40, -10);
    camera.applyPromptZoom(listening: false);
    expect(camera.zoom, 2);
    expect(camera.panPicX, isNot(0.0), reason: 'no change keeps the pan');

    camera.applyPromptZoom(listening: true);
    expect(camera.zoom, 1);
    expect(camera.zoomPinnedByUser, isFalse);
    expect((camera.panPicX, camera.panPicY), (0.0, 0.0));
    expect(camFor(camera), [0, 0, bundle.pictureW, bundle.pictureH]);

    camera.applyPromptZoom(listening: false);
    expect(camera.zoom, 2);
    expect(camera.zoomPinnedByUser, isFalse);
    // The follow focus was forgotten, so the camera snaps back at once.
    expect(camFor(camera), camFor(roomCamera()));

    camera.setZoom(1);
    camera.setZoom(2);
    camera.applyPromptZoom(listening: true);
    expect(camera.zoom, 2, reason: 'a pinned 2x stays');

    camera.setZoom(1);
    camera.applyPromptZoom(listening: false);
    expect(camera.zoom, 1, reason: 'a pinned 1x stays');
  });

  test('follow easing gives the renderer a final snapped crop', () {
    final camera = roomCamera();
    final before = camFor(camera);
    const next = (x: 175.0, y: 250.0);
    var crop = camFor(camera, player: next);
    expect(camera.isSettling, isTrue);
    expect(crop, isNot(before));

    var frames = 0;
    while (camera.isSettling && frames++ < 60) {
      crop = camFor(camera, player: next);
    }
    expect(camera.isSettling, isFalse);
    expect(frames, inInclusiveRange(2, 59));
    expect(crop, camFor(roomCamera(), player: next, reduceMotion: true));
  });

  test('staged walks report activity through the destination frame', () {
    final motion = RoomStageMotion();
    final spots = bundle.scene3d.roomSafeSpots;
    final from = spots.keys.first;
    final to = spots.keys.firstWhere((key) => spots[key] != spots[from]);
    final state = {'walking': 'guest', 'from': from, 'to': to};
    expect(motion.walk(bundle, state, null, 100, false), {
      'guest': spots[from],
    });
    expect(motion.isWalking, isTrue);
    final midway = motion.walk(
      bundle,
      state,
      null,
      100,
      false,
      animTickFloat: 100.25,
    );
    expect(midway, isNot({'guest': spots[from]}));
    expect(motion.isWalking, isTrue);
    expect(motion.walk(bundle, state, null, 110, false), {'guest': spots[to]});
    expect(motion.isWalking, isFalse);
    expect(motion.walk(bundle, const {}, null, 111, false), isEmpty);
    expect(motion.walk(bundle, state, null, 112, true), {'guest': spots[to]});
    expect(motion.isWalking, isFalse);
    expect(motion.walk(bundle, state, null, 113, false), {'guest': spots[to]});
    expect(motion.isWalking, isFalse);
  });

  test('walking out of the dead zone eases the pan back', () {
    final camera = roomCamera();
    final player = spawn();
    drag(camera, -1e5, 0);
    var cam = camFor(camera, player: player);
    final startPan = camera.panPicX;
    expect(startPan, greaterThan(0));
    expect(inDeadZone(camera, cam, player), isFalse);

    // Standing still keeps the pan.
    camFor(camera, player: player);
    expect(camera.panPicX, startPan);

    camFor(camera, player: player, walking: true);
    expect(camera.panPicX, closeTo(startPan * 0.7, 1e-9));
    for (var i = 0; i < 40; i++) {
      cam = camFor(camera, player: player, walking: true);
    }
    // Eased until the player is back inside, or all the way.
    expect(camera.panPicX == 0 || inDeadZone(camera, cam, player), isTrue);
    expect(camera.panPicX, lessThan(startPan));
  });

  test('walking far from the view brings the pan all the way to 0', () {
    // A walkable spot the follow-cam cannot keep inside the dead zone, with or
    // without this drag: the margins stop the crop first.
    TownPoint? far;
    for (var y = 0.0; y < bundle.layout.sizeH && far == null; y += 4) {
      for (var x = 0.0; x < bundle.layout.sizeW && far == null; x += 4) {
        if (!bundle.runtime.isWalkable(x, y)) continue;
        final p = (x: x, y: y);
        final probe = roomCamera();
        final plain = camFor(probe, player: p, reduceMotion: true);
        if (inDeadZone(probe, plain, p)) continue;
        drag(probe, -60, -20);
        final panned = camFor(probe, player: p, reduceMotion: true);
        if (probe.panPicX != 0 && !inDeadZone(probe, panned, p)) far = p;
      }
    }
    expect(far, isNotNull);

    final eased = roomCamera();
    drag(eased, -60, -20);
    camFor(eased, player: far, reduceMotion: true);
    expect(eased.panPicX.abs() + eased.panPicY.abs(), greaterThan(0));
    for (var i = 0; i < 40; i++) {
      camFor(eased, player: far, walking: true);
    }
    expect((eased.panPicX, eased.panPicY), (0.0, 0.0));

    final still = roomCamera();
    drag(still, -60, -20);
    final cam = camFor(still, player: far, walking: true, reduceMotion: true);
    expect((still.panPicX, still.panPicY), (0.0, 0.0));
    expect(
      cam,
      camFor(roomCamera(), player: far, reduceMotion: true),
      reason: 'reduce motion drops the pan at once',
    );
  });

  test('an instant reduced-motion move out of the dead zone drops the pan', () {
    // A dragged view, then the player jumps (no walk) to a spot outside it.
    TownPoint? far;
    for (var y = 0.0; y < bundle.layout.sizeH && far == null; y += 4) {
      for (var x = 0.0; x < bundle.layout.sizeW && far == null; x += 4) {
        if (!bundle.runtime.isWalkable(x, y)) continue;
        final p = (x: x, y: y);
        final probe = roomCamera();
        camFor(probe, reduceMotion: true);
        drag(probe, -60, -20);
        final panned = camFor(probe, player: p, reduceMotion: true);
        if (probe.panPicX != 0 && !inDeadZone(probe, panned, p)) far = p;
      }
    }
    expect(far, isNotNull);

    final kept = roomCamera();
    drag(kept, -60, -20);
    camFor(kept, player: far, reduceMotion: true);
    expect(
      kept.panPicX.abs() + kept.panPicY.abs(),
      greaterThan(0),
      reason: 'without a move the pan stays',
    );

    final jumped = roomCamera();
    drag(jumped, -60, -20);
    jumped.noteInstantMove();
    final cam = camFor(jumped, player: far, reduceMotion: true);
    expect((jumped.panPicX, jumped.panPicY), (0.0, 0.0));
    expect(cam, camFor(roomCamera(), player: far, reduceMotion: true));

    // The note is used once: a later drag stays put while the player stands.
    drag(jumped, -60, -20);
    camFor(jumped, player: far, reduceMotion: true);
    expect(jumped.panPicX.abs() + jumped.panPicY.abs(), greaterThan(0));
  });
}
