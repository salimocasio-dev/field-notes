import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_npc_layout.dart';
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

  /// She was just put somewhere at once and no frame has shown her there
  /// yet, so she may still be drawn aside without a visible jump.
  bool _landed = false;

  /// Where her body is drawn, when that is not [position]: she made room
  /// for the kid standing on her spot, so the two bodies do not stack. Her
  /// spot itself ([position], which seats and the script read) stays put.
  /// It never jumps with what the kid does; it becomes her real spot the
  /// moment she walks somewhere for real (#1564).
  TownPoint? _aside;

  /// The [target] of a walk that only moves where she is drawn ([_aside]).
  TownPoint? _asideWalkTo;

  /// Where she stands, if she is in the room.
  TownPoint? get position => (x != null && y != null) ? (x: x!, y: y!) : null;

  /// Where she is drawn, if she is in the room.
  TownPoint? get drawnAt => _aside ?? position;

  void _land(TownPoint p) {
    x = p.x;
    y = p.y;
    target = null;
    _aside = null;
    _asideWalkTo = null;
    _landed = true;
  }

  /// She sets off for a real spot: she starts from where she is drawn.
  void _leaveAside() {
    final aside = _aside;
    if (aside != null) {
      x = aside.x;
      y = aside.y;
    }
    _aside = null;
    _asideWalkTo = null;
  }

  /// She is not in the room.
  void clear() {
    x = null;
    y = null;
    target = null;
    _aside = null;
    _asideWalkTo = null;
    lastSpotId = null;
  }

  /// The kid landed somewhere at once (reduce motion): like a fresh
  /// placement, the next frame may draw her aside without a visible jump.
  void kidLanded() => _landed = true;

  /// Puts her at [p] at once, facing front.
  void placeAt(TownPoint p) {
    _land(p);
    direction = CreatorDirection.front;
    lastSpotId = null;
  }

  /// Reduce motion turned on: she lands on her target.
  void snapToTarget() {
    final t = target;
    if (t == null) return;
    if (t == _asideWalkTo) {
      _aside = t;
      target = null;
      _asideWalkTo = null;
      return;
    }
    _land(t);
  }

  /// One tick toward [target]; faces [faceItemId] (or the front) on arrival.
  void step(
    TownRoomVisualBundle bundle, {
    String? faceItemId,
    double stepScale = 1.0,
  }) {
    final t = target;
    if (t == null || x == null || y == null || stepScale <= 0.0) return;
    final asideWalk = t == _asideWalkTo;
    if (!asideWalk) _leaveAside();
    final from = asideWalk ? drawnAt! : (x: x!, y: y!);
    final step = RoomWalkStep.stepToward(bundle, from, t, speed * stepScale);
    if (asideWalk) {
      _aside = step.pos;
    } else {
      x = step.pos.x;
      y = step.pos.y;
    }
    final negligibleMove =
        (step.pos.x - from.x).abs() < 1e-4 &&
        (step.pos.y - from.y).abs() < 1e-4;
    if (step.arrived || negligibleMove) {
      target = null;
      _asideWalkTo = null;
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
    _leaveAside();
    final dx = dest.x - x!;
    final dy = dest.y - y!;
    if (reduceMotion || math.sqrt(dx * dx + dy * dy) <= 2.5) {
      _land(dest);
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

  /// Where her body is drawn this frame; returns where she stands. While the
  /// kid stands still ([standingKid]) on top of her, she makes room: drawn
  /// aside at once if no frame has shown her yet (she was just put there) or
  /// [reduceMotion] is on, else she walks aside at [speed]. Seated companions
  /// stay in their seat. Drawing never jumps her (#1564).
  TownPoint? standClear(
    TownRoomVisualBundle bundle,
    TownPoint? standingKid, {
    bool reduceMotion = false,
    String? companionNpcId,
    RoomScript? roomScript,
  }) {
    final here = position;
    final drawn = drawnAt;
    if (here != null && drawn != null && standingKid != null) {
      final seated =
          companionNpcId != null &&
          bundle.is3dRoom &&
          Town3dStagePainter.resolveNpcSeat(
                scene3d: bundle.scene3d,
                npcId: companionNpcId,
                isWalking: target != null,
                roomScript: roomScript,
                npcPos: here,
              ) !=
              null;
      if (!seated &&
          target == null &&
          !TownNpcLayout.floorSeparated(drawn, standingKid)) {
        if (_landed) {
          _aside = asideSpot(bundle, here, standingKid);
        } else {
          stepAsideFrom(bundle, standingKid, reduceMotion: reduceMotion);
        }
      }
    }
    _landed = false;
    return here;
  }

  /// The kid stands at [kid], too close to where she is drawn: her body
  /// walks calmly aside, at [speed], from there while her spot ([position])
  /// stays put. Never a jump, except with [reduceMotion] on. Returns whether
  /// she was sent aside; she stays put while already walking or when she is
  /// already clear of the kid.
  bool stepAsideFrom(
    TownRoomVisualBundle bundle,
    TownPoint kid, {
    required bool reduceMotion,
  }) {
    final from = drawnAt;
    if (from == null || target != null) return false;
    if (TownNpcLayout.floorSeparated(from, kid)) return false;
    final spot = asideSpot(bundle, from, kid);
    if (spot == null) return false;
    if (reduceMotion) {
      _aside = spot;
      return true;
    }
    _aside = from;
    target = spot;
    _asideWalkTo = spot;
    worldYaw = RoomWalkStep.worldYawForStep(bundle, from, spot) ?? worldYaw;
    direction = RoomWalkStep.companionDirectionForStep(
      spot.x - from.x,
      spot.y - from.y,
    );
    return true;
  }

  /// The nearest floor spot next to [from] that she reaches in a straight
  /// line, clear of [kid] and of the room's hidden pockets.
  static TownPoint? asideSpot(
    TownRoomVisualBundle bundle,
    TownPoint from,
    TownPoint kid,
  ) {
    final runtime = bundle.runtime;
    TownPoint? best;
    var bestDistSq = double.infinity;
    for (final (ox, oy) in TownNpcLayout.separationOffsets) {
      final cand = runtime.clampToWalkable(from.x + ox, from.y + oy);
      if (!runtime.isSegmentWalkable(from, cand)) continue;
      if (bundle.is3dRoom && bundle.scene3d.isDisfavoredApproachPoint(cand)) {
        continue;
      }
      if (!TownNpcLayout.floorSeparated(cand, kid)) continue;
      final dx = cand.x - from.x;
      final dy = cand.y - from.y;
      final distSq = dx * dx + dy * dy;
      if (distSq < bestDistSq) {
        bestDistSq = distSq;
        best = cand;
      }
    }
    return best;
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
      _land(trail);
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
