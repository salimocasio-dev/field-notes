import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

/// Counts what the controller asks of its screen.
class _Log {
  var reduceMotion = false;
  var locked = true;
  String? gatedId;
  int acks = 0;
  int acts = 0;
  int entered = 0;
  int opened = 0;
  final blocked = <bool>[];
  final props = <String>[];
  int npcs = 0;
  int drinks = 0;
  int floors = 0;
  final order = <String>[];

  RoomActorsHost host() => RoomActorsHost(
    reduceMotion: () => reduceMotion,
    canOpenMap: () => true,
    timeBlock: () => TownTimeBlock.morning,
    gatedDoorwayId: () => gatedId,
    gatedDoorUnlocked: () => !locked,
    onTapAck: () => acks++,
    onScriptAct: (_) => acts++,
    onPropTap: (id, item) => props.add(id),
    onNpcTap: (_) => npcs++,
    onDrinkHeld: () => drinks++,
    onFloorTap: ({required is3d, required walk}) {
      floors++;
      walk();
    },
    onGatedDoorBlocked: (door, {required react}) => blocked.add(react),
    onGatedDoorOpened: (_) {
      opened++;
      order.add('opened');
    },
    onEnterDoorway: (_) {
      entered++;
      order.add('entered');
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownRoomVisualBundle bundle;
  const binding = TownRoomTouchBinding(
    kind: TownRoomTouchKind.thing,
    targetId: 'thing',
  );

  setUpAll(() {
    final content = TownShotContent.load('es');
    final room = content.rooms['family_house_front']!;
    bundle = TownRoomVisualBundle.build(
      layout: room,
      pack: content.castPack(room, const ['mama']),
      isHomeBuilding: true,
      worldSprites: TownWorldSpritePack.decode(
        File('assets/town_world_manifest.json').readAsStringSync(),
        File('assets/town_world_sprites.bin').readAsBytesSync(),
      ),
    );
  });

  late _Log log;
  late RoomActorsController ctrl;
  late TownPoint far;

  setUp(() {
    log = _Log();
    ctrl = RoomActorsController(
      host: log.host(),
      camera: RoomCameraController()..resetForRoom(is3d: true),
    );
    final spawn = bundle.layout.spots['spawn']!;
    ctrl.playerX = spawn.x;
    ctrl.playerY = spawn.y;
    far = bundle.runtime.clampToWalkable(
      familyHouseFront3dSpec.safeSpots[TownPorchScript.mamaFlowersSpotId]!.x,
      familyHouseFront3dSpec.safeSpots[TownPorchScript.mamaFlowersSpotId]!.y,
    );
  });

  RoomTap scriptTap([TownPoint? at]) =>
      RoomTapScript('ta_test', binding, null, at ?? far);

  /// Ticks until the kid has stopped, at most [max] frames.
  int walkToEnd({int max = 400}) {
    var n = 0;
    while (ctrl.walkTarget != null && n < max) {
      ctrl.tick(bundle);
      n++;
    }
    return n;
  }

  group('arrive-then-act', () {
    test('a script tap waits for the kid and plays the ack once', () {
      ctrl.dispatch(scriptTap(), bundle);
      expect(log.acts, 0);
      expect(log.acks, 1);
      expect(ctrl.hasPendingAction, isTrue);
      expect(ctrl.walkTarget, isNotNull);

      final ticks = walkToEnd();
      expect(ticks, greaterThan(1));
      expect(log.acts, 1);
      expect(log.acks, 1);
      expect(ctrl.hasPendingAction, isFalse);
      // it ran once; later frames do not run it again
      ctrl.tick(bundle);
      ctrl.tick(bundle);
      expect(log.acts, 1);
    });

    test('a seat tap is held the same way', () {
      final seat = RoomTapSeat('ta_seat', binding, null, far);
      ctrl.dispatch(seat, bundle);
      expect(log.acts, 0);
      expect(log.acks, 1);
      walkToEnd();
      expect(log.acts, 1);
    });

    test('with reduce motion the action is at once and silent', () {
      log.reduceMotion = true;
      ctrl.dispatch(scriptTap(), bundle);
      expect(log.acts, 1);
      expect(log.acks, 0);
      expect(ctrl.hasPendingAction, isFalse);
      expect(ctrl.playerX, closeTo(far.x, 1e-6));
    });

    test('a kid who is already there acts at once and silent', () {
      ctrl.playerX = far.x;
      ctrl.playerY = far.y;
      ctrl.dispatch(scriptTap(), bundle);
      expect(log.acts, 1);
      expect(log.acks, 0);
      expect(ctrl.hasPendingAction, isFalse);
    });

    test('a second tap before arrival cancels the first action', () {
      ctrl.dispatch(scriptTap(), bundle);
      for (var i = 0; i < 3; i++) {
        ctrl.tick(bundle);
      }
      expect(ctrl.hasPendingAction, isTrue);
      ctrl.dispatch(RoomTapFloor(bundle.layout.spots['spawn']!), bundle);
      expect(ctrl.hasPendingAction, isFalse);
      walkToEnd();
      expect(log.acts, 0);
      expect(log.floors, 1);
    });

    test('a second script tap replaces the first', () {
      ctrl.dispatch(scriptTap(), bundle);
      ctrl.tick(bundle);
      ctrl.dispatch(scriptTap(), bundle);
      walkToEnd();
      expect(log.acts, 1);
      expect(log.acks, 2);
    });

    test('leaving the room drops the waiting action', () {
      ctrl.dispatch(scriptTap(), bundle);
      ctrl.resetForRoom();
      expect(ctrl.hasPendingAction, isFalse);
      walkToEnd();
      expect(log.acts, 0);
    });

    test('reduce motion turning on lands the kid and runs the action', () {
      ctrl.dispatch(scriptTap(), bundle);
      log.reduceMotion = true;
      ctrl.snapToTarget();
      expect(log.acts, 1);
      expect(ctrl.walkTarget, isNull);
    });
  });

  group('immediate on tap', () {
    TownTouchArea area() =>
        bundle.layout.touchAreas.firstWhere((a) => a.itemId != null);

    test('a prop or a listening pick acts at once while the kid walks', () {
      ctrl.dispatch(RoomTapProp(area()), bundle);
      expect(log.props, [area().id]);
      expect(log.acks, 0);
      expect(ctrl.hasPendingAction, isFalse);
      expect(ctrl.walkTarget, isNotNull);
      ctrl.dispatch(RoomTapProp(area(), listeningPick: true), bundle);
      expect(log.props, hasLength(2));
      expect(log.acks, 0);
    });

    test('a person, the self tap and a floor tap act at once', () {
      ctrl.dispatch(
        const RoomTapNpc('mama', (x: 100, y: 100, w: 20, h: 40)),
        bundle,
      );
      expect(log.npcs, 1);
      ctrl.dispatch(const RoomTapSelf(), bundle);
      expect(log.drinks, 1);
      ctrl.dispatch(RoomTapFloor(far), bundle);
      expect(log.floors, 1);
      expect(log.acks, 0);
      expect(ctrl.hasPendingAction, isFalse);
    });

    test('a tap that acts at once clears an earlier waiting action', () {
      ctrl.dispatch(scriptTap(), bundle);
      ctrl.dispatch(RoomTapProp(area()), bundle);
      walkToEnd();
      expect(log.acts, 0);
    });
  });

  group('doors', () {
    late TownRoomDoorway door;
    setUp(() => door = bundle.layout.doorways.first);

    test('a doorway tap goes through on arrival, with an ack', () {
      ctrl.dispatch(RoomTapDoor(door), bundle);
      expect(log.entered, 0);
      expect(log.acks, 1);
      expect(ctrl.pendingDoorway, door);
      walkToEnd();
      for (var i = 0; i < 3; i++) {
        ctrl.tick(bundle);
      }
      expect(log.entered, 1);
      expect(ctrl.pendingDoorway, isNull);
    });

    test('a doorway tap with reduce motion goes through at once, silent', () {
      log.reduceMotion = true;
      ctrl.dispatch(RoomTapDoor(door), bundle);
      expect(log.entered, 1);
      expect(log.acks, 0);
    });

    test('a locked gated door reacts on arrival, once', () {
      log.gatedId = door.id;
      ctrl.dispatch(RoomTapDoor(door), bundle);
      expect(log.blocked, isEmpty);
      expect(log.acks, 1);
      walkToEnd();
      for (var i = 0; i < 5; i++) {
        ctrl.tick(bundle);
      }
      expect(log.blocked, [true]);
      expect(log.entered, 0);
    });

    test('a locked gated door with reduce motion reacts at once', () {
      log.gatedId = door.id;
      log.reduceMotion = true;
      ctrl.dispatch(RoomTapDoor(door), bundle);
      expect(log.blocked, [true]);
      expect(log.acks, 0);
    });

    test('an open gated door opens, then goes through, on arrival', () {
      log.gatedId = door.id;
      log.locked = false;
      ctrl.dispatch(RoomTapDoor(door), bundle);
      expect(log.opened, 0);
      walkToEnd();
      for (var i = 0; i < 3; i++) {
        ctrl.tick(bundle);
      }
      expect(log.order, ['opened', 'entered']);
    });

    test('walking into a locked gated door by the floor reacts quietly', () {
      log.gatedId = door.id;
      final threshold = bundle.doorwayThresholdPoint(door);
      ctrl.dispatch(RoomTapFloor(threshold), bundle);
      for (var i = 0; i < 400 && log.blocked.isEmpty; i++) {
        ctrl.tick(bundle);
      }
      expect(log.blocked, [false]);
      expect(log.entered, 0);
    });
  });
}
