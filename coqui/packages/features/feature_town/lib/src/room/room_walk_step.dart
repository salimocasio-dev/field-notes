import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Pure walking and navigation math for a Town room. The screen keeps the
/// side effects.
abstract final class RoomWalkStep {
  /// One tick from [from] toward [target]: lands on the target once within
  /// 2.5 px of it, else moves [speed] along the walkable floor.
  static ({TownPoint pos, bool arrived}) stepToward(
    TownRoomVisualBundle bundle,
    TownPoint from,
    TownPoint target,
    double speed,
  ) {
    final dx = target.x - from.x;
    final dy = target.y - from.y;
    if (math.sqrt(dx * dx + dy * dy) <= 2.5) {
      return (
        pos: bundle.runtime.clampToWalkable(target.x, target.y),
        arrived: true,
      );
    }
    return (
      pos: bundle.runtime.moveTowards(from, target, speed),
      arrived: false,
    );
  }

  /// The way the player faces on screen for a step, seen from [corner].
  static CreatorDirection directionForStep(
    TownRoomVisualBundle bundle,
    TownPoint from,
    TownPoint to, {
    required TownRoomCorner corner,
  }) {
    if (bundle.is3dRoom) {
      final p0 = bundle.projectFloorPoint(from.x, from.y, corner: corner);
      final p1 = bundle.projectFloorPoint(to.x, to.y, corner: corner);
      return _fourWay(p1.x - p0.x, p1.y - p0.y);
    }
    return _fourWay(to.x - from.x, to.y - from.y);
  }

  /// World yaw of a step in a 3D room; `null` in a 2D room or when the step is
  /// shorter than 1e-3 m.
  static double? worldYawForStep(
    TownRoomVisualBundle bundle,
    TownPoint from,
    TownPoint to,
  ) {
    if (!bundle.is3dRoom) return null;
    final w0 = bundle.scene3d!.roomFloorSpace.toWorld(from.x, from.y);
    final w1 = bundle.scene3d!.roomFloorSpace.toWorld(to.x, to.y);
    final dwx = w1.x - w0.x;
    final dwy = w1.y - w0.y;
    if (dwx * dwx + dwy * dwy > 1e-6) return math.atan2(dwy, dwx);
    return null;
  }

  /// Faces the touch area holding [itemId] from [from], else the front.
  static CreatorDirection directionTowardItemOrFront(
    TownRoomLayout layout,
    String? itemId,
    TownPoint from,
  ) {
    if (itemId == null) return CreatorDirection.front;
    for (final ta in layout.touchAreas) {
      if (ta.itemId != itemId) continue;
      return _fourWay((ta.x + ta.w / 2) - from.x, (ta.y + ta.h / 2) - from.y);
    }
    return CreatorDirection.front;
  }

  /// The companion's four-way facing for a step of `(stepDx, stepDy)`.
  static CreatorDirection companionDirectionForStep(
    double stepDx,
    double stepDy,
  ) => _fourWay(stepDx, stepDy);

  /// Whether walking into [doorway] can lead anywhere.
  static bool isActionableDoorway(
    TownRoomDoorway doorway, {
    required bool canOpenMap,
  }) => switch (doorway.targetKind) {
    TownDoorwayTargetKind.townMap => canOpenMap,
    TownDoorwayTargetKind.room =>
      doorway.targetRoomId != null && doorway.targetRoomId!.isNotEmpty,
  };

  /// The disarmed doorways the player has left, which can arm again.
  static List<String> doorwaysToRearm(
    TownRoomVisualBundle bundle,
    Set<String> disarmedIds,
    TownPoint playerPos,
  ) {
    final rearm = <String>[];
    for (final id in disarmedIds) {
      TownRoomDoorway? match;
      for (final d in bundle.layout.doorways) {
        if (d.id == id) {
          match = d;
          break;
        }
      }
      if (match == null ||
          !bundle.isInDoorwayTriggerZone(playerPos, match, margin: 8.0)) {
        rearm.add(id);
      }
    }
    return rearm;
  }

  static CreatorDirection _fourWay(double dx, double dy) {
    if (dx.abs() > dy.abs()) {
      return dx >= 0 ? CreatorDirection.right : CreatorDirection.left;
    }
    return dy >= 0 ? CreatorDirection.front : CreatorDirection.back;
  }
}
