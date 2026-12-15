import 'dart:math' as math;
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/room/room_actors_host.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/town_room_visuals.dart';

export 'package:feature_town/src/room/room_actors_host.dart';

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

  /// Where the kid stands still, or `null` while they walk.
  TownPoint? get standingAt => walkTarget == null ? playerPos : null;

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
    autoTurnOnArrival = autoTurn && !host.scriptedHouse();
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
    final scene = bundle.scene3d;
    final actor = host.npcOrigin(key);
    if (actor != null) {
      _updateWorldYaw(bundle, playerPos, actor);
      return;
    }
    final targets = scene.resolveHitTargets(
      scene.bakeFor(host.timeBlock(), camera.corner),
      propStates: host.propStates(),
    );
    for (final t in targets) {
      if (t.touchAreaId == key || t.itemId == key || t.id == key) {
        final pw = bundle.scene3d.roomFloorSpace.toWorld(playerX, playerY);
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
  void tick(TownRoomVisualBundle bundle, {double stepScale = 1.0}) {
    final prevX = playerX;
    final prevY = playerY;
    var arrived = false;
    if (walkTarget != null && stepScale > 0.0) {
      final from = playerPos;
      final step = RoomWalkStep.stepToward(
        bundle,
        from,
        walkTarget!,
        speed * stepScale,
      );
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
    if (_pendingAction != null || (walkTarget != null && facePropKey != null)) {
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

  /// The kid is at [door]: a script doorway asks the script, else they go
  /// through.
  void _arriveAtDoorway(TownRoomDoorway door, {bool react = false}) {
    if (host.isScriptDoorway(door.id)) {
      host.onScriptDoorReached(door, react: react);
      return;
    }
    disarmedDoorwayIds.add(door.id);
    _pendingAction = null;
    host.onEnterDoorway(door);
  }

  void _forgetDoorwayWalk() {
    host.cancelRoute();
    pendingDoorway = null;
    walkSuppressDoorwayId = null;
  }

  /// Programmatically starts walking the kid through [doorway] (used by the
  /// 1-tap multi-hop house floor plan router without clearing the queued route).
  void walkAlongDoorway(TownRoomDoorway doorway, TownRoomVisualBundle bundle) {
    facePropKey = null;
    _tapDoor(doorway, bundle);
  }

  /// Acts on a classified tap: starts the walk, then either acts at once or
  /// holds the action until the kid arrives.
  void dispatch(RoomTap tap, TownRoomVisualBundle bundle) {
    _pendingAction = null;
    final is3d = bundle.is3dRoom;
    switch (tap) {
      case RoomTapProp(:final area, :final standPoint):
        _forgetDoorwayWalk();
        facePropKey = area.id;
        movePlayerTo(
          standPoint ?? bundle.standSpotForTouchArea(area, from: playerPos),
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
        facePropKey = npcId;
        final dest =
            host.npcStandSpot(npcId) ?? _npcWalkDestination(bundle, rect);
        if (host.walkBeforeNpcAct()) {
          _walkThenAct(dest, bundle, () {
            aimTowardFocusedProp(bundle);
            host.onNpcTap(npcId);
          });
        } else {
          movePlayerTo(dest, bundle);
          host.onNpcTap(npcId);
        }
      case RoomTapSelf():
        _forgetDoorwayWalk();
        host.onDrinkHeld();
      case RoomTapFloor(:final point):
        _forgetDoorwayWalk();
        facePropKey = null;
        host.onFloorTap(
          is3d: is3d,
          walk: () => movePlayerTo(point, bundle, autoTurn: true),
        );
      case RoomTapDoor(:final doorway, :final facePropKey):
        _forgetDoorwayWalk();
        this.facePropKey = facePropKey;
        _tapDoor(doorway, bundle);
      case final RoomTapBound bound:
        _forgetDoorwayWalk();
        facePropKey = bound.touchAreaId;
        final tray = host.openTrayFor(bound);
        if (tray != null) {
          // The tray is on screen at once and the kid goes to its surface.
          facePropKey = tray.touchAreaId;
          final traySpot = tray.standSpotId == null
              ? null
              : host.spotById(tray.standSpotId!);
          TownTouchArea? surface;
          for (final a in bundle.layout.touchAreas) {
            if (a.id == tray.touchAreaId) surface = a;
          }
          movePlayerTo(
            traySpot ??
                (surface != null
                    ? bundle.standSpotForTouchArea(surface, from: playerPos)
                    : bound.floorPoint),
            bundle,
          );
          host.requestRender();
          return;
        }
        final spotId = bound.target.standSpotId;
        final spot = spotId == null ? null : host.spotById(spotId);
        final area = bound.area;
        final dest =
            spot ??
            bound.standPoint ??
            (area != null
                ? bundle.standSpotForTouchArea(area, from: playerPos)
                : bound.floorPoint);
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
      aimTowardFocusedProp(bundle);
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
    _pendingAction = null;
    disarmedDoorwayIds.remove(door.id);
    if (host.isScriptDoorway(door.id)) {
      pendingDoorway = null;
      walkSuppressDoorwayId = host.reduceMotion() ? null : door.id;
      disarmedDoorwayIds.add(door.id);
      _walkThenAct(
        bundle.doorwayThresholdPoint(door),
        bundle,
        () => host.onScriptDoorReached(door, react: true),
      );
      return;
    }
    _activateDoorway(door, bundle);
  }

  /// Walks to [doorway]'s threshold and goes through it on arrival.
  void activateDoorway(TownRoomDoorway doorway, TownRoomVisualBundle bundle) {
    _forgetDoorwayWalk();
    _tapDoor(doorway, bundle);
  }

  void _activateDoorway(TownRoomDoorway doorway, TownRoomVisualBundle bundle) {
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
