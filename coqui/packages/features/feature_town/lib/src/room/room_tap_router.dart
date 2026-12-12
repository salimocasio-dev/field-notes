import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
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

/// A placed home item outside the touch areas (2D rooms only).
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
    List<int> cam,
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

  /// The doorway whose sign rectangle holds ([px], [py]), nearest centre.
  static TownRoomDoorway? hitTestDoorway(
    double px,
    double py,
    TownRoomVisualBundle bundle,
  ) {
    TownRoomDoorway? best;
    var bestDist = double.infinity;
    for (final d in bundle.layout.doorways) {
      final r = bundle.doorwayRect(d);
      if (px < r.x || px >= r.x + r.w || py < r.y || py >= r.y + r.h) {
        continue;
      }
      final dx = px - (r.x + r.w / 2);
      final dy = py - (r.y + r.h / 2);
      final dist = dx * dx + dy * dy;
      if (dist <= bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    return best;
  }

  /// Classifies the tap at display pixel ([dx], [dy]).
  ///
  /// [surfacePropIds] are the ids of the script's surfaces and the things on them.
  /// [listeningOptionIds] is the item ids of a listening prompt, else `null`.
  static RoomTap classify({
    required TownRoomVisualBundle bundle,
    required int dx,
    required int dy,
    required List<int> cam,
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
  }) {
    final p = toPicture(bundle, cam, dx, dy, frameW: frameW, frameH: frameH);
    final is3d = bundle.is3dRoom;
    final drawnPad = is3d ? 6 : 2;

    RoomTapNpc? npcDrawnAt() {
      for (final e in npcDrawn.entries) {
        if (!townFigureNear(e.value, p.x, p.y, pad: drawnPad)) continue;
        final r = npcHitRects[e.key];
        if (r != null) return RoomTapNpc(e.key, r);
      }
      return null;
    }

    RoomTapNpc? npcBoxAt() {
      for (final e in npcHitRects.entries) {
        final r = e.value;
        if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
          return RoomTapNpc(e.key, r);
        }
      }
      return null;
    }

    RoomTap? resolve3dHit(Town3dHitTarget hit, {required bool allowNpcBox}) {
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
          bundle.unprojectFloor(p.x, p.y, corner: corner, block: block),
          standPoint: hit.standPoint,
        );
        if (bound != null) return bound;
      }
      if (area != null) {
        return RoomTapProp(area, standPoint: hit.standPoint);
      }
      return null;
    }

    if (is3d) {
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
      // 1b. Active glowing priority prop beats overlapping NPC boxes/sprites.
      final priorityHit = TownNpcPoses.hitPriority3dTarget(
        bundle,
        p.x,
        p.y,
        priorityHighlightTargetId: priorityHighlightTargetId,
        corner: corner,
        block: block,
        npcHitRects: npcHitRects,
        excludedTouchAreaIds: excludedTouchAreaIds,
        propStates: propStates,
        targets: targets,
      );
      if (priorityHit != null) {
        final resolved = resolve3dHit(priorityHit, allowNpcBox: false);
        if (resolved != null) return resolved;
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
      final hit = bundle.hitTest3d(
        p.x,
        p.y,
        corner: corner,
        block: block,
        excludedTouchAreaIds: excludedTouchAreaIds,
        includeDoorways: true,
        propStates: propStates,
      );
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
        if ((p.x - kid.x).abs() <= 38 &&
            p.y >= kid.y - 120 &&
            p.y <= kid.y + 8) {
          return const RoomTapSelf();
        }
      }
      // A tap on the walkable mat is an explicit doorway action too.
      final floor = bundle.unprojectFloor(
        p.x,
        p.y,
        corner: corner,
        block: block,
      );
      if (targets != null) {
        for (final door in bundle.layout.doorways) {
          if (door.targetKind == TownDoorwayTargetKind.room &&
              bundle.isInDoorwayTriggerZone(floor, door)) {
            return RoomTapDoor(door);
          }
        }
      }
      return RoomTapFloor(floor);
    }

    // 1. Listening: inside an option's touch area, nearest centre.
    if (listeningOptionIds != null) {
      TownTouchArea? pick;
      var best = double.infinity;
      for (final a in bundle.layout.touchAreas) {
        if (a.itemId == null || !listeningOptionIds.contains(a.itemId)) {
          continue;
        }
        if (p.x < a.x || p.x >= a.x + a.w || p.y < a.y || p.y >= a.y + a.h) {
          continue;
        }
        final cx = p.x - (a.x + a.w / 2), cy = p.y - (a.y + a.h / 2);
        if (cx * cx + cy * cy < best) {
          best = cx * cx + cy * cy;
          pick = a;
        }
      }
      if (pick != null) return RoomTapProp(pick, listeningPick: true);
    }
    // 2. A person, on their drawn pixels.
    final drawn = npcDrawnAt();
    if (drawn != null) return drawn;
    // 3. In-world doorways.
    final doorway = hitTestDoorway(p.x, p.y, bundle);
    if (doorway != null) return RoomTapDoor(doorway);
    // 4. Room touch areas.
    final area = bundle.hitTest(p.x, p.y);
    if (area != null) return RoomTapProp(area);
    // 5. A person, anywhere in their box.
    final box = npcBoxAt();
    if (box != null) return box;
    // 6. Placed functional home items that may sit outside the touch areas.
    if (isHome) {
      for (final e in bundle.placedItemRects.entries) {
        if (homeItemStates[e.key] != true) continue;
        final r = e.value;
        if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
          return RoomTapHomeItem(e.key, r);
        }
      }
    }
    // 7. Empty floor.
    return RoomTapFloor((x: p.x, y: p.y));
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
