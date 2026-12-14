import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// What a tap on a Town room picture means. Typed, so the screen decides
/// nothing from raw pixels.
sealed class RoomTap {
  const RoomTap();
}

/// A touch area (a prop); [listeningPick] when it picks a prompt option.
final class RoomTapProp extends RoomTap {
  const RoomTapProp(this.area, {this.listeningPick = false, this.standPoint});
  final TownTouchArea area;
  final bool listeningPick;
  final TownPoint? standPoint;
}

/// A placed home item outside static 3D touch areas.
final class RoomTapHomeItem extends RoomTap {
  const RoomTapHomeItem(this.itemId, this.rect);
  final String itemId;
  final TownPicRect rect;
}

/// A touch area the room script has a target for.
sealed class RoomTapBound extends RoomTap {
  const RoomTapBound(
    this.touchAreaId,
    this.target,
    this.area,
    this.floorPoint, {
    this.standPoint,
  });
  final String touchAreaId;
  final RoomTarget target;

  /// The room's touch area for the hit, when it has one.
  final TownTouchArea? area;

  /// The tapped point on the floor, a walk target when nothing else is.
  final TownPoint floorPoint;

  /// Authored stand point for this target, when available.
  final TownPoint? standPoint;
}

/// A target that is a chair: a seat.
final class RoomTapSeat extends RoomTapBound {
  const RoomTapSeat(
    super.touchAreaId,
    super.target,
    super.area,
    super.floorPoint, {
    super.standPoint,
  });
}

/// A target that is a prop.
final class RoomTapScript extends RoomTapBound {
  const RoomTapScript(
    super.touchAreaId,
    super.target,
    super.area,
    super.floorPoint, {
    super.standPoint,
  });
}

/// A person, by their drawn pixels or their hit box.
final class RoomTapNpc extends RoomTap {
  const RoomTapNpc(this.npcId, this.rect);
  final String npcId;
  final TownPicRect rect;
}

/// A doorway; [facePropKey] is the prop the kid turns to on arrival.
final class RoomTapDoor extends RoomTap {
  const RoomTapDoor(this.doorway, {this.facePropKey});
  final TownRoomDoorway doorway;
  final String? facePropKey;
}

/// The kid's own sprite, while the room script says something is held.
final class RoomTapSelf extends RoomTap {
  const RoomTapSelf();
}

/// Empty floor.
final class RoomTapFloor extends RoomTap {
  const RoomTapFloor(this.point);
  final TownPoint point;
}

/// Turns a tapped pixel into a [RoomTap]. Pure: no widget or state access.
abstract final class RoomTapRouter {
  /// The picture point of display pixel ([dx], [dy]).
  static TownPoint toPicture(
    TownRoomVisualBundle bundle,
    List<num> cam,
    int dx,
    int dy, {
    required int frameW,
    required int frameH,
  }) => bundle.is3dRoom
      ? (
          x: cam[0] + (dx + 0.5) * cam[2] / frameW,
          y: cam[1] + (dy + 0.5) * cam[3] / frameH,
        )
      : displayToPicture(cam, dx, dy, frameW: frameW, frameH: frameH);

  /// The doorway of the layout with [id], or `null`.
  static TownRoomDoorway? doorwayById(TownRoomVisualBundle bundle, String? id) {
    if (id == null) return null;
    for (final d in bundle.layout.doorways) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// The touch area a 3D hit belongs to (synthesizing a transient area for
  /// 3D-only V3 targets not authored in `layout.touchAreas`).
  static TownTouchArea? touchAreaForHit(
    TownRoomVisualBundle bundle,
    Town3dHitTarget hit,
  ) {
    if (hit.touchAreaId != null) {
      for (final a in bundle.layout.touchAreas) {
        if (a.id == hit.touchAreaId) return a;
      }
    }
    if (hit.itemId != null && hit.touchAreaId == null) {
      for (final a in bundle.layout.touchAreas) {
        if (a.itemId == hit.itemId) return a;
      }
    }
    final id = hit.touchAreaId ?? hit.id;
    if (id.isEmpty) return null;
    final stand = hit.standPoint;
    final x = stand != null ? stand.x - 12.0 : bundle.layout.sizeW * 0.5 - 12.0;
    final y = stand != null ? stand.y - 24.0 : bundle.layout.sizeH * 0.5 - 24.0;
    return TownTouchArea(
      id: id,
      itemId: hit.itemId ?? id,
      x: x,
      y: y,
      w: 24.0,
      h: 24.0,
    );
  }

  /// Classifies the tap at display pixel ([dx], [dy]).
  ///
  /// [surfacePropIds] are the ids of the script's surfaces and the things on them.
  /// [listeningOptionIds] is the item ids of a listening prompt, else `null`.
  static RoomTap classify({
    required TownRoomVisualBundle bundle,
    required int dx,
    required int dy,
    required List<num> cam,
    required int frameW,
    required int frameH,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required Map<String, TownDrawnFigure> npcDrawn,
    required Map<String, TownPicRect> npcHitRects,
    required Set<String>? listeningOptionIds,
    required Map<String, RoomTarget>? targets,
    required bool holdingThing,
    required TownPoint kidPos,
    required bool isHome,
    required Map<String, bool> homeItemStates,
    Set<String> excludedTouchAreaIds = const {},
    Set<String> surfacePropIds = const {},
    Map<String, String> propStates = const {},
    String? priorityHighlightTargetId,
    bool preferSelfTap = false,
    String? overlayNpcId,
    TownPoint? priorityPoint,
    TownPoint? picturePoint,
    bool? Function(String id, double x, double y)? windowGuestHit,
  }) {
    final p =
        picturePoint ??
        toPicture(bundle, cam, dx, dy, frameW: frameW, frameH: frameH);
    bool hitsFigure(String id, TownDrawnFigure figure) =>
        windowGuestHit?.call(id, p.x, p.y) ??
        townFigureNear(figure, p.x, p.y, pad: 6);

    RoomTapNpc? npcDrawnAt() {
      for (final e in npcDrawn.entries) {
        if (!hitsFigure(e.key, e.value)) continue;
        final r = npcHitRects[e.key];
        if (r != null) return RoomTapNpc(e.key, r);
      }
      return null;
    }

    RoomTapNpc? npcBoxAt() {
      for (final e in npcHitRects.entries) {
        final r = e.value;
        if (windowGuestHit?.call(e.key, p.x, p.y) == false) continue;
        if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
          return RoomTapNpc(e.key, r);
        }
      }
      return null;
    }

    RoomTap? resolve3dHit(
      Town3dHitTarget hit, {
      required bool allowNpcBox,
      TownPoint? at,
    }) {
      final hitDoor = doorwayById(bundle, hit.doorwayId);
      if (hitDoor != null) return RoomTapDoor(hitDoor);
      final area = touchAreaForHit(bundle, hit);
      final touchId = hit.touchAreaId;
      final target = touchId == null ? null : targets?[touchId];
      // A person standing in front of a fixture (Abuela in the window) is
      // tapped, not the fixture under her. Surfaces, chair empty glasses, and
      // the active glowing priority prop keep their own taps.
      if (allowNpcBox &&
          target != null &&
          target.kind == RoomTargetKind.prop &&
          !surfacePropIds.contains(target.id) &&
          !target.id.endsWith('_empty_glass') &&
          (priorityHighlightTargetId == null ||
              !TownNpcPoses.hitMatchesTargetId(
                bundle,
                hit,
                priorityHighlightTargetId,
                targets,
              ))) {
        final box = npcBoxAt();
        if (box != null) return box;
      }
      if (target != null) {
        final bound = _bound(
          bundle,
          touchId!,
          target,
          area,
          bundle.unprojectFloor(
            at?.x ?? p.x,
            at?.y ?? p.y,
            corner: corner,
            block: block,
          ),
          standPoint: hit.standPoint,
        );
        if (bound != null) return bound;
      }
      if (area != null) {
        return RoomTapProp(area, standPoint: hit.standPoint);
      }
      return null;
    }

    // 1. Listening: front-to-back hit test restricted to prompt options.
    if ((targets == null || targets.isEmpty) && listeningOptionIds != null) {
      final hit = bundle.hitTest3d(
        p.x,
        p.y,
        corner: corner,
        block: block,
        allowedItemIds: listeningOptionIds,
        excludedTouchAreaIds: excludedTouchAreaIds,
        includeDoorways: false,
        propStates: propStates,
      );
      final pick = hit != null ? touchAreaForHit(bundle, hit) : null;
      if (pick != null) return RoomTapProp(pick, listeningPick: true);
    }
    Town3dHitTarget? priorityHitAt(TownPoint point) =>
        TownNpcPoses.hitPriority3dTarget(
          bundle,
          point.x,
          point.y,
          priorityHighlightTargetId: priorityHighlightTargetId,
          corner: corner,
          block: block,
          npcHitRects: npcHitRects,
          excludedTouchAreaIds: excludedTouchAreaIds,
          propStates: propStates,
          targets: targets,
        );

    if (priorityPoint != null) {
      final hit = priorityHitAt(priorityPoint);
      if (hit != null && hit.touchAreaId == priorityHighlightTargetId) {
        final tap = resolve3dHit(hit, allowNpcBox: false, at: priorityPoint);
        if (tap is RoomTapScript) return tap;
      }
    }

    // 1b. Active glowing priority prop beats overlapping NPC boxes/sprites.
    final priorityHit = priorityHitAt(p);
    if (priorityHit != null) {
      final resolved = resolve3dHit(priorityHit, allowNpcBox: false);
      if (resolved != null) return resolved;
    }
    late final hit = bundle.hitTest3d(
      p.x,
      p.y,
      corner: corner,
      block: block,
      excludedTouchAreaIds: excludedTouchAreaIds,
      includeDoorways: true,
      propStates: propStates,
    );
    final overlayRect = npcHitRects[overlayNpcId];
    if (overlayNpcId != null &&
        overlayRect != null &&
        windowGuestHit?.call(overlayNpcId, p.x, p.y) != false) {
      final figure = npcDrawn[overlayNpcId];
      if (figure == null || hitsFigure(overlayNpcId, figure) || hit == null) {
        return RoomTapNpc(overlayNpcId, overlayRect);
      }
    }
    // 2. People, by their drawn pixels.
    final drawn = npcDrawnAt();
    if (drawn != null) return drawn;
    // 2b. Preferred self-tap (e.g. eating held banana with no drop targets)
    // beats overlapping props like the kitchen table.
    if (holdingThing && preferSelfTap) {
      final kid = bundle.projectFloorPoint(
        kidPos.x,
        kidPos.y,
        corner: corner,
        block: block,
      );
      if ((p.x - kid.x).abs() <= 44 &&
          p.y >= kid.y - 124 &&
          p.y <= kid.y + 12) {
        return const RoomTapSelf();
      }
    }
    // 3. Projected props and doorways, front to back.
    if (hit != null) {
      final resolved = resolve3dHit(hit, allowNpcBox: true);
      if (resolved != null) return resolved;
    }
    // 4. A person, anywhere in their box.
    final box = npcBoxAt();
    if (box != null) return box;
    // 5. The kid's own sprite while holding something, only when nothing
    // else is under the tap: a prop, surface or person beats it.
    if (holdingThing) {
      final kid = bundle.projectFloorPoint(
        kidPos.x,
        kidPos.y,
        corner: corner,
        block: block,
      );
      if ((p.x - kid.x).abs() <= 38 && p.y >= kid.y - 120 && p.y <= kid.y + 8) {
        return const RoomTapSelf();
      }
    }
    // 6. Placed functional home items (projected 3D sprite rect first),
    // doorway walk-through mat, then floor-slot fallback.
    if (isHome && bundle.placedItemRects.isNotEmpty) {
      String? bestId;
      TownPicRect? bestSlot;
      var bestDistSq = double.infinity;
      for (final e in bundle.placedItemRects.entries) {
        if (homeItemStates[e.key] != true) continue;
        final projRect = bundle.projectedPlacedHomeItemRect(
          e.key,
          corner: corner,
          block: block,
        );
        if (projRect == null) continue;
        if (p.x >= projRect.x &&
            p.x < projRect.x + projRect.w &&
            p.y >= projRect.y &&
            p.y < projRect.y + projRect.h) {
          final dx = p.x - (projRect.x + projRect.w * 0.5);
          final dy = p.y - (projRect.y + projRect.h * 0.5);
          final d2 = dx * dx + dy * dy;
          if (d2 < bestDistSq) {
            bestDistSq = d2;
            bestId = e.key;
            bestSlot = e.value;
          }
        }
      }
      if (bestId != null && bestSlot != null) {
        return RoomTapHomeItem(bestId, bestSlot);
      }
    }
    final floor = bundle.unprojectFloor(p.x, p.y, corner: corner, block: block);
    if (targets != null) {
      for (final door in bundle.layout.doorways) {
        if (door.targetKind == TownDoorwayTargetKind.room &&
            bundle.isInDoorwayTriggerZone(floor, door)) {
          return RoomTapDoor(door);
        }
      }
    }
    if (isHome) {
      for (final e in bundle.placedItemRects.entries) {
        if (homeItemStates[e.key] != true) continue;
        final r = e.value;
        if (floor.x >= r.x &&
            floor.x < r.x + r.w &&
            floor.y >= r.y &&
            floor.y < r.y + r.h) {
          return RoomTapHomeItem(e.key, r);
        }
      }
    }
    return RoomTapFloor(floor);
  }

  /// The tap for [target]; `null` for a door the layout does not have.
  static RoomTap? _bound(
    TownRoomVisualBundle bundle,
    String touchId,
    RoomTarget target,
    TownTouchArea? area,
    TownPoint floor, {
    TownPoint? standPoint,
  }) {
    switch (target.kind) {
      case RoomTargetKind.door:
        final door = doorwayById(bundle, target.id);
        return door == null ? null : RoomTapDoor(door, facePropKey: touchId);
      case RoomTargetKind.chair:
        return RoomTapSeat(
          touchId,
          target,
          area,
          floor,
          standPoint: standPoint,
        );
      case RoomTargetKind.prop:
        return RoomTapScript(
          touchId,
          target,
          area,
          floor,
          standPoint: standPoint,
        );
    }
  }
}
