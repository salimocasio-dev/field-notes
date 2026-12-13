import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Moves a room's companion. Plain state and math; the screen keeps the
/// teacher logic and decides where she goes.
class RoomNpcRoutine {
  /// Companion walking speed, in picture px per tick.
  static const double speed = 4.2;

  double? x;
  double? y;
  TownPoint? target;
  CreatorDirection direction = CreatorDirection.front;
  double? worldYaw;

  /// The last scripted spot she was sent to, so a re-sync of the same spot
  /// leaves her where she is.
  String? lastSpotId;

  /// Where she stands, if she is in the room.
  TownPoint? get position => (x != null && y != null) ? (x: x!, y: y!) : null;

  /// She is not in the room.
  void clear() {
    x = null;
    y = null;
    target = null;
    lastSpotId = null;
  }

  /// Puts her at [p] at once, facing front.
  void placeAt(TownPoint p) {
    x = p.x;
    y = p.y;
    target = null;
    direction = CreatorDirection.front;
    lastSpotId = null;
  }

  /// Reduce motion turned on: she lands on her target.
  void snapToTarget() {
    final t = target;
    if (t == null) return;
    x = t.x;
    y = t.y;
    target = null;
  }

  /// One tick toward [target]; faces [faceItemId] (or the front) on arrival.
  void step(
    TownRoomVisualBundle bundle, {
    String? faceItemId,
    double stepScale = 1.0,
  }) {
    final t = target;
    if (t == null || x == null || y == null || stepScale <= 0.0) return;
    final from = (x: x!, y: y!);
    final step = RoomWalkStep.stepToward(bundle, from, t, speed * stepScale);
    x = step.pos.x;
    y = step.pos.y;
    final negligibleMove =
        (step.pos.x - from.x).abs() < 1e-4 &&
        (step.pos.y - from.y).abs() < 1e-4;
    if (step.arrived || negligibleMove) {
      target = null;
      worldYaw = null;
      direction = RoomWalkStep.directionTowardItemOrFront(
        bundle.layout,
        faceItemId,
        step.pos,
      );
    } else {
      worldYaw =
          RoomWalkStep.worldYawForStep(bundle, from, step.pos) ?? worldYaw;
      direction = RoomWalkStep.companionDirectionForStep(
        step.pos.x - from.x,
        step.pos.y - from.y,
      );
    }
  }

  /// Sends her to [dest] (already on the walkable floor), where she turns
  /// toward [faceItemId].
  void leadTo(
    TownRoomVisualBundle bundle,
    TownPoint dest, {
    String? faceItemId,
    required bool reduceMotion,
  }) {
    final dx = dest.x - x!;
    final dy = dest.y - y!;
    if (reduceMotion || math.sqrt(dx * dx + dy * dy) <= 2.5) {
      x = dest.x;
      y = dest.y;
      target = null;
      worldYaw = null;
      direction = RoomWalkStep.directionTowardItemOrFront(
        bundle.layout,
        faceItemId,
        dest,
      );
      return;
    }
    target = dest;
    worldYaw =
        RoomWalkStep.worldYawForStep(bundle, (x: x!, y: y!), dest) ?? worldYaw;
    direction = RoomWalkStep.companionDirectionForStep(dx, dy);
  }

  /// The kid was sent to [dest]. Without a room script and without a guided
  /// target she trails them; with a script she never does (the script sends
  /// her to her spots).
  void followKid(
    TownRoomVisualBundle bundle,
    TownPoint dest,
    CreatorDirection kidDirection, {
    required bool hasScript,
    required bool guided,
    required bool reduceMotion,
  }) {
    if (hasScript || guided) return;
    final raw = TownA1Layer.trailingPosition(
      playerPos: dest,
      playerDir: kidDirection,
    );
    final trail = bundle.runtime.clampToWalkable(raw.x, raw.y);
    if (reduceMotion) {
      x = trail.x;
      y = trail.y;
      target = null;
      direction = CreatorDirection.front;
    } else {
      target = trail;
    }
  }

  /// Follows the room script: walks calmly to [spotId] only when it differs
  /// from [lastSpotId]. [snap], reduce motion, and her first placement put her
  /// there at once. Returns whether [spotId] named a spot she can stand on.
  bool syncToSpot(
    TownRoomVisualBundle bundle,
    String? spotId,
    TownPoint? Function(String spotId) resolve, {
    required bool snap,
    required bool reduceMotion,
  }) {
    if (spotId == null) return false;
    final raw = resolve(spotId);
    if (raw == null) return false;
    final clamped = bundle.runtime.clampToWalkable(raw.x, raw.y);
    if (snap || reduceMotion || x == null || y == null) {
      placeAt(clamped);
    } else if (lastSpotId != spotId) {
      target = clamped;
    }
    lastSpotId = spotId;
    return true;
  }
}
