import 'dart:math' as math;
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

void _noop() {}
void _noopDoor(TownRoomDoorway d) {}
void _noopBlocked(TownRoomDoorway d, {required bool react}) {}

/// What the screen does for [RoomActorsController]. Everything that is not
/// the kid's own walking stays on the screen side of this line.
final class RoomActorsHost {
  const RoomActorsHost({
    required this.reduceMotion,
    required this.canOpenMap,
    required this.timeBlock,
    this.gatedDoorwayId = _nullId,
    this.gatedDoorUnlocked = _false,
    this.spotById = _nullSpot,
    this.turnCorner = _noopCorner,
    this.requestRender = _noop,
    this.onTapAck = _noop,
    this.onPlayerMoved = _noopPoint,
    this.onPropTap = _noopProp,
    this.onNpcTap = _noopNpc,
    this.onScriptAct = _noopAct,
    this.onDrinkHeld = _noop,
    this.onFloorTap = _noopFloor,
    this.onDoorwayActivated = _noop,
    this.onGatedDoorBlocked = _noopBlocked,
    this.onGatedDoorOpened = _noopDoor,
    this.onEnterDoorway = _noopDoor,
  });

  static String? _nullId() => null;
  static bool _false() => false;
  static TownPoint? _nullSpot(String id) => null;
  static void _noopCorner(TownRoomCorner c) {}
  static void _noopPoint(TownPoint p) {}
  static void _noopProp(String touchAreaId, String? itemId) {}
  static void _noopNpc(String npcId) {}
  static void _noopAct(RoomTapBound tap) {}
  static void _noopFloor({required bool is3d, required VoidCallback walk}) =>
      walk();

  final bool Function() reduceMotion;
  final bool Function() canOpenMap;
  final TownTimeBlock Function() timeBlock;

  /// The script's gated doorway, and whether it is open.
  final String? Function() gatedDoorwayId;
  final bool Function() gatedDoorUnlocked;

  final TownPoint? Function(String spotId) spotById;
  final void Function(TownRoomCorner corner) turnCorner;
  final VoidCallback requestRender;

  /// A soft tone: the tap was heard and its action waits for the kid.
  final VoidCallback onTapAck;

  final void Function(TownPoint dest) onPlayerMoved;
  final void Function(String touchAreaId, String? itemId) onPropTap;
  final void Function(String npcId) onNpcTap;
  final void Function(RoomTapBound tap) onScriptAct;
  final VoidCallback onDrinkHeld;

  final void Function({required bool is3d, required VoidCallback walk})
  onFloorTap;
  final VoidCallback onDoorwayActivated;
  final void Function(TownRoomDoorway door, {required bool react})
  onGatedDoorBlocked;

  final void Function(TownRoomDoorway door) onGatedDoorOpened;
  final void Function(TownRoomDoorway door) onEnterDoorway;
}

/// Owns the kid: where they stand, their walk, the doorways, and what a tap
/// on the room does. Immediate taps act while the kid walks; seat, script,
/// and door taps act when the kid arrives.
class RoomActorsController {
  RoomActorsController({required this.host, required this.camera});

  static const double speed = 4.5;

  final RoomActorsHost host;
  final RoomCameraController camera;

  double playerX = 108;
  double playerY = 260;
  TownPoint? walkTarget;
  CreatorPose playerPose = CreatorPose.idle;
  CreatorDirection playerDirection = CreatorDirection.front;
  double playerWorldYaw = 0.0;

  /// Whether this walk may turn the corner when the player stops.
  bool autoTurnOnArrival = false;

  /// The tapped prop the player turns to face on arrival.
  String? facePropKey;
  TownRoomDoorway? pendingDoorway;
  final Set<String> disarmedDoorwayIds = <String>{};
  String? walkSuppressDoorwayId;
  VoidCallback? _pendingAction;

  /// Whether a tapped action waits for the kid to arrive.
  bool get hasPendingAction => _pendingAction != null;

  TownPoint get playerPos => (x: playerX, y: playerY);

  /// Forgets doorway state and any waiting action (a new room or world).
  void clearDoorwayState() {
    pendingDoorway = null;
    walkSuppressDoorwayId = null;
    disarmedDoorwayIds.clear();
    _pendingAction = null;
  }

  /// Back to the entry state of a new room.
  void resetForRoom() {
    clearDoorwayState();
    walkTarget = null;
    facePropKey = null;
    autoTurnOnArrival = false;
    playerWorldYaw = 0.0;
  }

  /// Reduce motion turned on: the kid lands where they were heading, and what
  /// they were heading for happens.
  void snapToTarget() {
    final t = walkTarget;
    if (t == null) return;
    playerX = t.x;
    playerY = t.y;
    walkTarget = null;
    playerPose = CreatorPose.idle;
    _runPending();
  }

  void _runPending() {
    final action = _pendingAction;
    _pendingAction = null;
    action?.call();
  }

  /// Walks the kid to [target]; the companion follows through the host.
  /// Returns where the kid is going (on the walkable floor).
  TownPoint movePlayerTo(
    TownPoint target,
    TownRoomVisualBundle bundle, {
    bool autoTurn = false,
  }) {
    autoTurnOnArrival = autoTurn;
    final dest = bundle.runtime.clampToWalkable(target.x, target.y);
    if (!_isAt(dest)) {
      playerDirection = RoomWalkStep.directionForStep(
        bundle,
        playerPos,
        dest,
        corner: camera.corner,
      );
      _updateWorldYaw(bundle, playerPos, dest);
    }
    if (host.reduceMotion()) {
      playerX = dest.x;
      playerY = dest.y;
      walkTarget = null;
      playerPose = CreatorPose.idle;
      camera.noteInstantMove();
      aimTowardFocusedProp(bundle);
      rearmExitedDoorways(bundle);
      if (autoTurnOnArrival) {
        autoTurnOnArrival = false;
        final turnTo = camera.cornerAfterWalkStop(bundle, playerX, playerY);
        if (turnTo != null) camera.setCorner(turnTo, pin: false);
      }
    } else {
      walkTarget = dest;
      playerPose = CreatorPose.walk;
    }
    host.onPlayerMoved(dest);
    return dest;
  }

  bool _isAt(TownPoint dest) =>
      (dest.x - playerX).abs() <= 0.5 && (dest.y - playerY).abs() <= 0.5;

  void _updateWorldYaw(
    TownRoomVisualBundle bundle,
    TownPoint from,
    TownPoint to,
  ) {
    playerWorldYaw =
        RoomWalkStep.worldYawForStep(bundle, from, to) ?? playerWorldYaw;
  }

  /// Turns the kid toward the prop they tapped (3D rooms).
  void aimTowardFocusedProp(TownRoomVisualBundle bundle) {
    final key = facePropKey;
    if (!bundle.is3dRoom || key == null) return;
    final targets = bundle.scene3d!
        .bakeFor(host.timeBlock(), camera.corner)
        .hitTargets;
    for (final t in targets) {
      if (t.touchAreaId == key || t.itemId == key || t.id == key) {
        final pw = bundle.scene3d!.roomFloorSpace.toWorld(playerX, playerY);
        final dwx = t.worldCenter.x - pw.x;
        final dwy = t.worldCenter.y - pw.y;
        if (dwx * dwx + dwy * dwy > 1e-6) playerWorldYaw = math.atan2(dwy, dwx);
        return;
      }
    }
  }

  /// Disarmed doorways the kid has walked out of arm again.
  void rearmExitedDoorways(TownRoomVisualBundle bundle) {
    if (disarmedDoorwayIds.isEmpty) return;
    disarmedDoorwayIds.removeAll(
      RoomWalkStep.doorwaysToRearm(bundle, disarmedDoorwayIds, playerPos),
    );
  }

  /// The kid's half of one frame: the walk, the doorways, a waiting action.
  void tick(TownRoomVisualBundle bundle) {
    final prevX = playerX;
    final prevY = playerY;
    var arrived = false;
    if (walkTarget != null) {
      final from = playerPos;
      final step = RoomWalkStep.stepToward(bundle, from, walkTarget!, speed);
      playerX = step.pos.x;
      playerY = step.pos.y;
      if (step.arrived) {
        arrived = true;
        walkTarget = null;
        playerPose = CreatorPose.idle;
        playerDirection = CreatorDirection.front;
        aimTowardFocusedProp(bundle);
        if (walkSuppressDoorwayId != null) {
          disarmedDoorwayIds.add(walkSuppressDoorwayId!);
          walkSuppressDoorwayId = null;
        }
        if (autoTurnOnArrival) {
          autoTurnOnArrival = false;
          final turnTo = camera.cornerAfterWalkStop(bundle, playerX, playerY);
          if (turnTo != null) host.turnCorner(turnTo);
        }
      } else {
        playerPose = CreatorPose.walk;
        playerDirection = RoomWalkStep.directionForStep(
          bundle,
          from,
          step.pos,
          corner: camera.corner,
        );
        _updateWorldYaw(bundle, from, step.pos);
      }
    }
    final moved =
        (playerX - prevX).abs() > 1e-6 || (playerY - prevY).abs() > 1e-6;
    rearmExitedDoorways(bundle);
    _tickDoorways(bundle, moved: moved);
    if (arrived) _runPending();
  }

  void _tickDoorways(TownRoomVisualBundle bundle, {required bool moved}) {
    final pending = pendingDoorway;
    if (pending != null) {
      if (walkTarget == null ||
          bundle.isInDoorwayTriggerZone(playerPos, pending)) {
        pendingDoorway = null;
        _stopAtDoorway();
        _arriveAtDoorway(pending);
      }
      return;
    }
    if (!moved) return;
    for (final d in bundle.layout.doorways) {
      if (disarmedDoorwayIds.contains(d.id) || walkSuppressDoorwayId == d.id) {
        continue;
      }
      if (!RoomWalkStep.isActionableDoorway(d, canOpenMap: host.canOpenMap())) {
        continue;
      }
      if (bundle.isInDoorwayTriggerZone(playerPos, d)) {
        _stopAtDoorway();
        disarmedDoorwayIds.add(d.id);
        _arriveAtDoorway(d, react: false);
        break;
      }
    }
  }

  void _stopAtDoorway() {
    _pendingAction = null;
    walkTarget = null;
    playerPose = CreatorPose.idle;
    playerDirection = CreatorDirection.front;
  }

  /// The kid is at [door]: the gated door may stay shut, else they go through.
  void _arriveAtDoorway(TownRoomDoorway door, {bool react = false}) {
    if (host.gatedDoorwayId() == door.id) {
      if (!host.gatedDoorUnlocked()) {
        host.onGatedDoorBlocked(door, react: react);
        return;
      }
      host.onGatedDoorOpened(door);
    }
    disarmedDoorwayIds.add(door.id);
    _pendingAction = null;
    host.onEnterDoorway(door);
  }

  void _forgetDoorwayWalk() {
    pendingDoorway = null;
    walkSuppressDoorwayId = null;
  }

  /// Acts on a classified tap: starts the walk, then either acts at once or
  /// holds the action until the kid arrives.
  void dispatch(RoomTap tap, TownRoomVisualBundle bundle) {
    _pendingAction = null;
    final is3d = bundle.is3dRoom;
    switch (tap) {
      case RoomTapProp(:final area):
        _forgetDoorwayWalk();
        facePropKey = area.id;
        movePlayerTo(
          bundle.standSpotForTouchArea(area, from: playerPos),
          bundle,
        );
        host.onPropTap(area.id, area.itemId);
      case RoomTapHomeItem(:final itemId, :final rect):
        _forgetDoorwayWalk();
        movePlayerTo(
          bundle.standSpotForItem(itemId, rect, from: playerPos),
          bundle,
        );
        host.onPropTap('home_item_$itemId', itemId);
      case RoomTapNpc(:final npcId, :final rect):
        _forgetDoorwayWalk();
        facePropKey = null;
        movePlayerTo(_npcWalkDestination(bundle, rect), bundle);
        host.onNpcTap(npcId);
      case RoomTapSelf():
        host.onDrinkHeld();
      case RoomTapFloor(:final point):
        _forgetDoorwayWalk();
        facePropKey = null;
        host.onFloorTap(
          is3d: is3d,
          walk: () => movePlayerTo(point, bundle, autoTurn: true),
        );
      case RoomTapDoor(:final doorway, :final facePropKey):
        this.facePropKey = facePropKey;
        _tapDoor(doorway, bundle);
      case final RoomTapBound bound:
        _forgetDoorwayWalk();
        facePropKey = bound.touchAreaId;
        final spotId = bound.binding.standSpotId;
        final spot = spotId == null ? null : host.spotById(spotId);
        final area = bound.area;
        final dest = area != null
            ? bundle.standSpotForTouchArea(area, from: playerPos)
            : (spot ?? bound.floorPoint);
        _walkThenAct(dest, bundle, () => host.onScriptAct(bound));
    }
  }

  /// Walks to [dest]; [act] runs on arrival (a soft tone says it was heard),
  /// or at once with reduce motion on or when the kid is already there.
  void _walkThenAct(
    TownPoint dest,
    TownRoomVisualBundle bundle,
    VoidCallback act,
  ) {
    final atDest = _isAt(bundle.runtime.clampToWalkable(dest.x, dest.y));
    movePlayerTo(dest, bundle);
    if (host.reduceMotion() || atDest) {
      act();
      return;
    }
    _pendingAction = act;
    host.onTapAck();
  }

  TownPoint _npcWalkDestination(TownRoomVisualBundle bundle, TownPicRect r) {
    if (!bundle.is3dRoom) return (x: r.x + r.w / 2, y: r.y + r.h + 10);
    return bundle.unprojectFloor(
      r.x + r.w / 2,
      r.y + r.h + 78,
      corner: camera.corner,
      block: host.timeBlock(),
    );
  }

  void _tapDoor(TownRoomDoorway door, TownRoomVisualBundle bundle) {
    final gated = host.gatedDoorwayId() == door.id;
    if (gated && !host.gatedDoorUnlocked()) {
      pendingDoorway = null;
      walkSuppressDoorwayId = host.reduceMotion() ? null : door.id;
      disarmedDoorwayIds.add(door.id);
      _walkThenAct(
        bundle.doorwayThresholdPoint(door),
        bundle,
        () => host.onGatedDoorBlocked(door, react: true),
      );
      return;
    }
    activateDoorway(door, bundle);
  }

  /// Walks to [doorway]'s threshold and goes through it on arrival.
  void activateDoorway(TownRoomDoorway doorway, TownRoomVisualBundle bundle) {
    if (!RoomWalkStep.isActionableDoorway(
      doorway,
      canOpenMap: host.canOpenMap(),
    )) {
      return;
    }
    walkSuppressDoorwayId = null;
    host.onDoorwayActivated();
    final threshold = bundle.doorwayThresholdPoint(doorway);
    if (host.reduceMotion()) {
      pendingDoorway = null;
      movePlayerTo(threshold, bundle);
      _arriveAtDoorway(doorway);
      return;
    }
    final dx = threshold.x - playerX;
    final dy = threshold.y - playerY;
    if (math.sqrt(dx * dx + dy * dy) <= 2.5 ||
        bundle.isInDoorwayTriggerZone(playerPos, doorway)) {
      pendingDoorway = null;
      _arriveAtDoorway(doorway);
      return;
    }
    pendingDoorway = doorway;
    movePlayerTo(threshold, bundle);
    host.requestRender();
    host.onTapAck();
  }
}
