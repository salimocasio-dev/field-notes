import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/specs/park_inhabitants.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_actor_sprite_cache.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_npc_layout.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_runtime.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:feature_town/src/town_visual_flags.dart';
import 'package:feature_town/src/town_walkable.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

export 'package:feature_town/src/town_room_art.dart' show TownPicRect;
export 'package:feature_town/src/town_visual_flags.dart' show TownVisualFlags;

/// A person as drawn: the sprite, with its bottom centre at ([x], [y]) in picture px.
typedef TownDrawnFigure = ({Sprite sprite, double x, double y});

/// Whether a drawn pixel of [f] lies within [pad] px of ([px], [py]).
bool townFigureNear(TownDrawnFigure f, double px, double py, {int pad = 2}) {
  final s = f.sprite;
  final left = (f.x + .5).floor() - (s.w >> 1);
  final top = (f.y + .5).floor() - s.h;
  final cx = px.floor() - left, cy = py.floor() - top;
  for (var y = cy - pad; y <= cy + pad; y++) {
    if (y < 0 || y >= s.h) continue;
    for (var x = cx - pad; x <= cx + pad; x++) {
      if (x < 0 || x >= s.w) continue;
      if ((s.px[y * s.w + x] >> 24) != 0) return true;
    }
  }
  return false;
}

/// GPU 3D room bundle holding the effective [TownRoomLayout], navigation
/// [runtime], [scene3d], and per-frame state builder for rendering a room.
class TownRoomVisualBundle {
  TownRoomVisualBundle._({
    required this.layout,
    required this.sourceLayout,
    required this.pack,
    required this.isHomeBuilding,
    required this.runtime,
    required this.placedItemRects,
    required this.itemSprites,
    required this.needSprites,
    required this.world,
    required this.scene3d,
  });

  /// The layout the room is drawn and tapped with: the source layout's ids,
  /// spots and signs, with the walkable polygon cut to the 3D room floor.
  final TownRoomLayout layout;

  /// The layout the room was built from.
  final TownRoomLayout sourceLayout;
  final TownPack pack;
  final bool isHomeBuilding;
  final TownRoomRuntime runtime;
  final Map<String, TownPicRect> placedItemRects;
  final TownItemIcons itemSprites;
  final Map<NeedArea, Sprite> needSprites;
  final TownWorldSpritePack? world;
  final Town3dRoomScene scene3d;

  Town3dFrameState? last3dFrame;

  /// Whether this room renders via the true 3D 4-corner diorama pipeline.
  bool get is3dRoom => true;

  /// Whether this room supports turning to other isometric corners.
  bool get supportsCornerTurn => scene3d.supportsCornerTurn;

  /// Park cues keep the companion standing while they wait for a response.
  bool get standingCompanionGuidance =>
      layout.id == 'park_grounds' || layout.id == 'park_path';

  /// Active picture width (1260 for 3D rooms).
  int get pictureW => scene3d.width;

  /// Active picture height (1080 for 3D rooms).
  int get pictureH => scene3d.height;

  /// Whether the high-res 4-corner angled prop pack was available when built.
  bool get hasAngledPropPack => scene3d.angledPropPack != null;

  /// Whether the Meshy world sprites were there when this was built.
  bool get hasWorldSprites => world != null;

  /// Builds the GPU 3D room bundle for [layout].
  factory TownRoomVisualBundle.build({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    TownWorldSpritePack? worldSprites,
    TownAngledPropPack? angledPropPack,
    TownTimeBlock initialBlock = TownTimeBlock.morning,
  }) {
    final effectiveAngledPropPack =
        angledPropPack ?? TownAngledPropPack.loadedOrNull;
    final archetype = TownRoomArt.classifyArchetype(
      layout: layout,
      isHomeBuilding: isHomeBuilding,
      building: pack.layout.buildingById(layout.buildingId),
    );
    final scene3d = createTown3dRoomScene(
      layout.id,
      angledPropPack: effectiveAngledPropPack,
      layout: layout,
      archetype: archetype,
      itemsById: pack.items,
    );

    TownTouchArea fitTouchArea(TownTouchArea ta) {
      final w = math.min(math.max(24.0, ta.w), layout.sizeW.toDouble());
      final h = math.min(math.max(24.0, ta.h), layout.sizeH.toDouble());
      final cx = ta.x + ta.w / 2;
      final cy = ta.y + ta.h / 2;
      return TownTouchArea(
        id: ta.id,
        itemId: ta.itemId,
        x: TownRoomArt.clampDouble(cx - w / 2, 0.0, layout.sizeW - w),
        y: TownRoomArt.clampDouble(cy - h / 2, 0.0, layout.sizeH - h),
        w: w,
        h: h,
      );
    }

    final touch = <TownTouchArea>[
      for (final ta in layout.touchAreas)
        if (!(layout.id == 'family_house_front' &&
            ta.id == 'ta_fh_front_grandparent'))
          fitTouchArea(ta),
    ];
    final spots = <String, TownPoint>{
      ...layout.spots,
      ...scene3d.roomSafeSpots,
    };
    final floor = <TownPoint>[
      (x: scene3d.roomFloorSpace.minLx, y: scene3d.roomFloorSpace.minLy),
      (x: scene3d.roomFloorSpace.maxLx, y: scene3d.roomFloorSpace.minLy),
      (x: scene3d.roomFloorSpace.maxLx, y: scene3d.roomFloorSpace.maxLy),
      (x: scene3d.roomFloorSpace.minLx, y: scene3d.roomFloorSpace.maxLy),
    ];
    final walk = townWalkableFor(
      layout.walkablePolygon,
      floor,
      spots['spawn'],
      layout.sizeW,
      layout.sizeH,
    );
    final effective = TownRoomLayout(
      id: layout.id,
      buildingId: layout.buildingId,
      level: layout.level,
      sizeW: layout.sizeW,
      sizeH: layout.sizeH,
      spots: spots,
      touchAreas: touch,
      signAnchors: layout.signAnchors,
      walkablePolygon: walk,
      dynamicOverlays: layout.dynamicOverlays,
      doorways: layout.doorways,
    );

    final spawnPt = spots['spawn'];
    final scaledObstacles = <TownObstacleRect>[
      for (final obs in scene3d.obstacles)
        if (spawnPt == null ||
            spawnPt.x < obs.left ||
            spawnPt.x > obs.right ||
            spawnPt.y < obs.top ||
            spawnPt.y > obs.bottom)
          obs,
    ];

    final placedItemRects = _computePlacedItemRects(
      layout: effective,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
    );
    final itemSprites = TownItemIcons(pack.items, worldSprites);
    final needSprites = <NeedArea, Sprite>{
      for (final area in NeedArea.values)
        area: TownRoomArt.buildNeedIconSprite(area),
    };
    return TownRoomVisualBundle._(
      layout: effective,
      sourceLayout: layout,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
      runtime: TownRoomRuntime(layout: effective, obstacles: scaledObstacles),
      placedItemRects: placedItemRects,
      itemSprites: itemSprites,
      needSprites: needSprites,
      world: worldSprites,
      scene3d: scene3d,
    );
  }

  /// Resolves the solid obstacle associated with [touchAreaId] or [itemId], if any.
  TownObstacleRect? obstacleForTouchOrItem({
    String? touchAreaId,
    String? itemId,
  }) {
    final obstacles = runtime.obstacles;
    if (obstacles.isEmpty) return null;

    TownPicRect? areaRect;
    if (touchAreaId != null && touchAreaId.isNotEmpty) {
      areaRect = _rectForTouchAreaId(touchAreaId);
    }
    if (areaRect == null && itemId != null && itemId.isNotEmpty) {
      areaRect = _rectForItemOrTouchArea(itemId);
    }
    if (areaRect == null) return null;

    final bottomCenterX = areaRect.x + areaRect.w / 2;
    final bottomCenterY = areaRect.y + areaRect.h;
    final centerX = areaRect.x + areaRect.w / 2;
    final centerY = areaRect.y + areaRect.h / 2;

    TownObstacleRect? bestFallback;
    var bestScore = double.infinity;
    for (final obs in obstacles) {
      bool near(double px, double py) =>
          px >= obs.left - 4.0 &&
          px <= obs.right + 4.0 &&
          py >= obs.top - 4.0 &&
          py <= obs.bottom + 4.0;
      if (!near(bottomCenterX, bottomCenterY) && !near(centerX, centerY)) {
        continue;
      }
      final cx = (obs.left + obs.right) * 0.5;
      final cy = (obs.top + obs.bottom) * 0.5;
      final dx = cx - centerX;
      final dy = cy - centerY;
      final score = dx * dx + dy * dy;
      if (score < bestScore) {
        bestScore = score;
        bestFallback = obs;
      }
    }
    return bestFallback;
  }

  /// Walkable stand spot beside [area], avoiding solid furniture footprints.
  TownPoint standSpotForTouchArea(TownTouchArea area, {TownPoint? from}) {
    final targets = scene3d
        .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
        .hitTargets;
    for (final t in targets) {
      if (t.touchAreaId == area.id && t.standPoint != null) {
        return runtime.clampToWalkable(t.standPoint!.x, t.standPoint!.y);
      }
    }
    if (area.itemId != null) {
      for (final t in targets) {
        if (t.itemId == area.itemId && t.standPoint != null) {
          return runtime.clampToWalkable(t.standPoint!.x, t.standPoint!.y);
        }
      }
    }
    final obs = obstacleForTouchOrItem(
      touchAreaId: area.id,
      itemId: area.itemId,
    );
    if (obs != null) {
      final spot = runtime.standSpotForObstacle(obs, from: from);
      if (spot != null) return spot;
    }
    return runtime.clampToWalkable(area.x + area.w / 2, area.y + area.h);
  }

  /// Walkable stand spot for a 3D room item matching [itemId], or null when unavailable.
  TownPoint? standSpotFor3dItem(String itemId, {TownPoint? from}) {
    final targets = scene3d
        .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
        .hitTargets;
    for (final t in targets) {
      if (t.itemId == itemId && t.standPoint != null) {
        return runtime.clampToWalkable(t.standPoint!.x, t.standPoint!.y);
      }
    }
    return null;
  }

  /// Walkable stand spot beside a placed home item [itemId].
  TownPoint standSpotForItem(
    String itemId,
    TownPicRect fallbackRect, {
    TownPoint? from,
  }) {
    final obs = obstacleForTouchOrItem(itemId: itemId);
    if (obs != null) {
      final spot = runtime.standSpotForObstacle(obs, from: from);
      if (spot != null) return spot;
    }
    return runtime.clampToWalkable(
      fallbackRect.x + fallbackRect.w / 2,
      fallbackRect.y + fallbackRect.h,
    );
  }

  /// Camera view `[x, y, w, h]` in picture coordinates centered on the player
  /// (or [focusPicX], [focusPicY]).
  List<int> cameraAt(
    double lx,
    double ly, {
    int zoom = 1,
    required StoryFrame frame,
    TownRoomCorner corner = TownRoomCorner.se,
    double? focusPicX,
    double? focusPicY,
    TownTimeBlock block = TownTimeBlock.morning,
    bool overview = false,
    int? viewW,
    int? viewH,
  }) {
    if (overview) {
      return [0, 0, pictureW, pictureH];
    }
    final double fx;
    final double fy;
    if (focusPicX != null && focusPicY != null) {
      fx = focusPicX;
      fy = focusPicY;
    } else {
      final proj = scene3d.projectFloor(lx, ly, corner, block: block);
      fx = proj.x;
      fy = proj.y - 48.0;
    }
    int roundDown6(int v) => math.max(6, (v ~/ 6) * 6);
    final reqW = viewW != null ? roundDown6(viewW) : frame.w;
    final reqH = viewH != null ? roundDown6(viewH) : frame.h;
    final cam = viewAt(
      fx,
      fy,
      zoom,
      picW: pictureW,
      picH: pictureH,
      frameW: reqW,
      frameH: reqH,
    );
    final camW = cam[2];
    final camH = cam[3];
    final marginX = scene3d.marginX;
    final marginY = scene3d.marginY;
    if (camW < pictureW) {
      final hasMargins = pictureW - 2 * marginX >= camW;
      final minCamX = hasMargins ? marginX : 0;
      final maxCamX = hasMargins
          ? pictureW - marginX - camW
          : math.max(0, pictureW - camW);
      cam[0] = cam[0].clamp(minCamX, maxCamX);
    }
    if (camH < pictureH) {
      final hasMargins = pictureH - 2 * marginY >= camH;
      final minCamY = hasMargins ? marginY : 0;
      final maxCamY = hasMargins
          ? pictureH - marginY - camH
          : math.max(0, pictureH - camH);
      cam[1] = cam[1].clamp(minCamY, maxCamY);
    }
    return cam;
  }

  /// Resolves a 3D projected bounding-box hit test in picture coordinates.
  Town3dHitTarget? hitTest3d(
    double picX,
    double picY, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
    Set<String>? allowedItemIds,
    Set<String>? excludedTouchAreaIds,
    bool includeDoorways = true,
    Map<String, String> propStates = const {},
    String? preferredTargetId,
  }) {
    final bake = scene3d.bakeFor(block, corner);
    return bake.hitTest(
      picX,
      picY,
      allowedItemIds: allowedItemIds,
      excludedTouchAreaIds: excludedTouchAreaIds,
      includeDoorways: includeDoorways,
      preferredTargetId: preferredTargetId,
      overrideHitTargets: propStates.isEmpty
          ? null
          : scene3d.resolveHitTargets(bake, propStates: propStates),
    );
  }

  /// Unprojects a 3D picture point onto `z = 0` and maps back to canonical floor coordinates.
  TownPoint unprojectFloor(
    double picX,
    double picY, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) => scene3d.bakeFor(block, corner).unprojectFloor(picX, picY);

  /// Projects a canonical floor point `(lx, ly)` to picture coordinates.
  ({double x, double y}) projectFloorPoint(
    double lx,
    double ly, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    final p = scene3d.projectFloor(lx, ly, corner, block: block);
    return (x: p.x, y: p.y);
  }

  /// Projected picture-space rectangle for a touch area, item, or doorway key.
  TownPicRect? projectedRectForItemOrTouchArea(
    String key, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    final bake = scene3d.bakeFor(block, corner);
    return bake.touchRects[key] ??
        bake.itemRects[key] ??
        bake.doorwayRects[key];
  }

  Sprite? _placedHomeItemSprite(String itemId, TownPack pack) {
    final item = pack.items[itemId];
    final choice = TownItemArt.choose(
      itemId,
      has: world?.contains ?? (_) => false,
      tags: item?.tags ?? const <String>{},
    );
    return switch (choice.kind) {
      TownItemArtKind.meshy when choice.spriteId != null =>
        world?.sprite(choice.spriteId!) ?? itemSprites[itemId],
      TownItemArtKind.drawn => choice.drawn ?? itemSprites[itemId],
      _ => itemSprites[itemId] ?? choice.drawn,
    };
  }

  ({double dstW, double dstH}) _placedHomeItemDisplaySize(Sprite? sprite) {
    const dstH = 68.0;
    final dstW = (sprite != null && sprite.h > 0)
        ? (dstH * sprite.w / sprite.h).clamp(44.0, 96.0).toDouble()
        : dstH;
    return (dstW: dstW, dstH: dstH);
  }

  /// Projected picture-space bounding box of a dynamically placed home item
  /// (outside static 3D `itemRects`), matching its rendered 3D sprite rect.
  TownPicRect? projectedPlacedHomeItemRect(
    String itemId, {
    required TownRoomCorner corner,
    required TownTimeBlock block,
  }) {
    final r = placedItemRects[itemId];
    if (r == null) return null;
    final bake = scene3d.bakeFor(block, corner);
    if (bake.itemRects.containsKey(itemId)) return null;
    final sprite = _placedHomeItemSprite(itemId, pack);
    final size = _placedHomeItemDisplaySize(sprite);
    final proj = bake.projectFloor(r.x + r.w * 0.5, r.y + r.h * 0.5);
    return (
      x: proj.x - size.dstW * 0.5,
      y: proj.y - size.dstH,
      w: size.dstW,
      h: size.dstH,
    );
  }

  TownPicRect _layoutDoorwayRect(TownRoomDoorway d) =>
      (x: d.x, y: d.y, w: d.w, h: d.h);

  /// Picture-space display rectangle for [d], preferring projected 3D bounds.
  TownPicRect doorwayRect(
    TownRoomDoorway d, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    final r = scene3d.bakeFor(block, corner).doorwayRects[d.id];
    return r ?? _layoutDoorwayRect(d);
  }

  /// Walkable threshold spot at [d] where walking enters the doorway.
  TownPoint doorwayThresholdPoint(TownRoomDoorway d) {
    final pt = scene3d.doorwayThresholdPoint(d.id);
    if (pt != null) {
      return runtime.clampToWalkable(pt.x, pt.y);
    }
    final r = _layoutDoorwayRect(d);
    return switch (d.direction) {
      TownDoorwayDirection.north => runtime.clampToWalkable(
        r.x + r.w / 2,
        r.y + r.h + 4.0,
      ),
      TownDoorwayDirection.south ||
      TownDoorwayDirection.exit => runtime.clampToWalkable(
        r.x + r.w / 2,
        math.min(layout.sizeH - 4.0, r.y + r.h * 0.5),
      ),
      TownDoorwayDirection.west => runtime.clampToWalkable(
        r.x + r.w + 2.0,
        r.y + r.h * 0.55,
      ),
      TownDoorwayDirection.east => runtime.clampToWalkable(
        r.x - 2.0,
        r.y + r.h * 0.65,
      ),
    };
  }

  /// Walkable arrival spot inside the room when entering through [d], clear of
  /// [d]'s trigger zone so arrival never bounces immediately back.
  TownPoint doorwayArrivalSpot(TownRoomDoorway d) {
    final override = scene3d.doorwayArrivalPoint(d.id);
    if (override != null) {
      return runtime.clampToWalkable(override.x, override.y);
    }
    final t = doorwayThresholdPoint(d);
    return switch (d.direction) {
      TownDoorwayDirection.north => runtime.clampToWalkable(t.x, t.y + 18.0),
      TownDoorwayDirection.south ||
      TownDoorwayDirection.exit => runtime.clampToWalkable(t.x, t.y - 20.0),
      TownDoorwayDirection.west => runtime.clampToWalkable(t.x + 18.0, t.y),
      TownDoorwayDirection.east => runtime.clampToWalkable(t.x - 18.0, t.y),
    };
  }

  /// Whether [pos] lies inside [d]'s walk-through trigger zone (expanded by [margin]).
  bool isInDoorwayTriggerZone(
    TownPoint pos,
    TownRoomDoorway d, {
    double margin = 0.0,
  }) {
    final t = doorwayThresholdPoint(d);
    final r = _layoutDoorwayRect(d);
    return switch (d.direction) {
      TownDoorwayDirection.north =>
        (pos.x - t.x).abs() <= math.max(16.0, r.w * 0.42) + margin &&
            pos.y <= t.y + 8.0 + margin,
      TownDoorwayDirection.south || TownDoorwayDirection.exit =>
        (pos.x - t.x).abs() <= math.max(18.0, r.w * 0.45) + margin &&
            pos.y >= t.y - 8.0 - margin,
      TownDoorwayDirection.west =>
        pos.x <= t.x + 8.0 + margin && (pos.y - t.y).abs() <= 16.0 + margin,
      TownDoorwayDirection.east =>
        pos.x >= t.x - 8.0 - margin && (pos.y - t.y).abs() <= 16.0 + margin,
    };
  }

  /// The touch area at picture point ([px], [py]): among those that contain it,
  /// the one whose centre is nearest.
  TownTouchArea? hitTest(num px, num py) {
    TownTouchArea? best;
    var bestD = double.infinity;
    for (final a in layout.touchAreas) {
      if (px < a.x || px >= a.x + a.w || py < a.y || py >= a.y + a.h) continue;
      final dx = px - (a.x + a.w / 2), dy = py - (a.y + a.h / 2);
      final d = dx * dx + dy * dy;
      if (d <= bestD) {
        bestD = d;
        best = a;
      }
    }
    return best;
  }

  static ({double x, double y})? _spotForHomeItem(
    TownRoomLayout layout,
    TownItem item,
  ) {
    final direct = layout.spots[item.id];
    if (direct != null) return direct;

    for (final tag in item.tags) {
      final tagSpot = layout.spots[tag];
      if (tagSpot != null) return tagSpot;
      if (tag.startsWith('enables:')) {
        final suffix = tag.substring('enables:'.length);
        final suffixSpot = layout.spots[suffix];
        if (suffixSpot != null) return suffixSpot;
      }
    }

    final kindKey = TownRoomArt.classifyProp(
      id: item.id,
      itemId: item.id,
      item: item,
    ).name;
    return layout.spots[kindKey];
  }

  static Map<String, TownPicRect> _computePlacedItemRects({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
  }) {
    if (!isHomeBuilding) return const {};
    final result = <String, TownPicRect>{};
    final w = layout.sizeW.toDouble();
    final h = layout.sizeH.toDouble();
    final slotW = math.min(28.0, math.max(12.0, w - 8.0));
    final slotH = math.min(24.0, math.max(12.0, h - 8.0));
    final fallbackSlots = <TownPicRect>[
      (x: w * 0.15, y: h * 0.71, w: slotW, h: slotH),
      (x: w * 0.39, y: h * 0.71, w: slotW, h: slotH),
      (x: w * 0.70, y: h * 0.71, w: slotW, h: slotH),
      (x: w * 0.15, y: h * 0.81, w: slotW, h: slotH),
      (x: w * 0.70, y: h * 0.81, w: slotW, h: slotH),
    ];
    var fallbackIdx = 0;

    for (final item in pack.items.values) {
      if (!TownVisualFlags.isFunctionalHomeItem(item)) continue;
      TownPicRect? rect;
      for (final ta in layout.touchAreas) {
        if (ta.itemId == item.id || ta.id == item.id) {
          rect = (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
          break;
        }
      }
      if (rect == null) {
        final sp = _spotForHomeItem(layout, item);
        if (sp != null) {
          rect = (
            x: TownRoomArt.clampDouble(sp.x - slotW / 2, 4.0, w - slotW - 4.0),
            y: TownRoomArt.clampDouble(sp.y - slotH / 2, 4.0, h - slotH - 4.0),
            w: slotW,
            h: slotH,
          );
        }
      }
      if (rect == null) {
        final rawSlot = fallbackSlots[fallbackIdx % fallbackSlots.length];
        fallbackIdx++;
        rect = (
          x: TownRoomArt.clampDouble(rawSlot.x, 4.0, w - rawSlot.w - 4.0),
          y: TownRoomArt.clampDouble(rawSlot.y, 4.0, h - rawSlot.h - 4.0),
          w: rawSlot.w,
          h: rawSlot.h,
        );
      }
      result[item.id] = rect;
    }

    return Map.unmodifiable(result);
  }

  /// Builds the GPU 3D frame state for [scene3d] and returns NPC picture-space
  /// hit rectangles.
  Map<String, TownPicRect> renderFrame({
    required StoryFrame frame,
    required List<num> cam,
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isHomeBuilding,
    required Set<String> activeFlags,
    required Set<String> activeHomeItemToggles,
    required double playerX,
    required double playerY,
    required CreatorDirection playerDirection,
    required CreatorPose playerPose,
    required int animTick,
    CreatorSpritePack? spritePack,
    CreatorSpritePack? angledSpritePack,
    Uint32List? playerSpriteOut,
    String? highlightTouchAreaId,
    int sparkleTicks = 0,
    List<String> listeningOptionItemIds = const [],
    String? heldCorrectionItemId,
    String? counterPlacedItemId,
    String? companionNpcId,
    TownPoint? companionPosition,

    /// Where a live companion's body is drawn when it is not
    /// [companionPosition] (she was drawn aside from the standing kid).
    TownPoint? companionDrawnAt,
    CreatorDirection companionDirection = CreatorDirection.front,
    TownNpcPose companionPose = TownNpcPose.idle,
    bool companionWarmReaction = false,
    double? playerWorldYaw,
    double? companionWorldYaw,
    Map<String, double> npcWorldYaws = const {},
    bool suppressBillsNeed = false,
    Set<String> lockedTouchAreaIds = const {},
    String? guidedTargetItemId,
    String? guidedDoorwayId,
    Map<String, TownDrawnFigure>? npcDrawnOut,
    Map<String, TownPoint>? npcSpotsOut,
    void Function(TownPicRect rect)? playerRectOut,
    bool? isA1KidMode,
    TownLifeStage? lifeStage,
    Map<String, Object?> worldFlags = const {},
    TownRoomCorner corner = TownRoomCorner.se,
    RoomScript? roomScript,
    String? playerSeatId,
    Map<String, String> npcSeatIds = const {},
    Map<String, String> actorWantItemIds = const {},
    Set<String> goldActorIds = const {},
    bool reduceMotion = false,
    int idleEscalationStage = 0,
    TownPoint? tapRingPicPos,
    bool tapRingIsInteractive = false,
    int tapRingTicks = 0,
    String? tapBounceTargetId,
    int tapBounceTicks = 0,
    double? tapRingProgress,
    double? tapBounceProgress,
    String? tappedTargetHighlightId,
    Set<String> softOutlineTargetIds = const {},
    Map<String, String> propStates = const {},
    bool forceWindowGuest = false,
    void Function(TownPicRect)? needBounds,
    Map<String, TownPoint> walkingGuests = const {},
    void Function(Town3dFrameState)? on3dFrame,
    double animTimeSeconds = 0.0,
    double topClearPicY = 0.0,
  }) {
    final effectivePropStates = propStates.isNotEmpty
        ? propStates
        : Town3dStagePainter.buildPropStates(roomScript);
    final effectiveFlags = <String>{...activeFlags};
    Town3dStagePainter.applyRoomPlayFlags(
      effectiveFlags,
      roomScript,
      propStates: effectivePropStates,
    );
    final npcHitRects = <String, TownPicRect>{};
    final bake3d = scene3d.bakeFor(snapshot.timeBlock, corner);
    final effectiveAngledPack =
        (angledSpritePack != null && angledSpritePack.isAngled)
        ? angledSpritePack
        : (spritePack != null && spritePack.isAngled ? spritePack : null);
    final useAngled3d = effectiveAngledPack != null;
    final light = bake3d.light;
    final playerSeat = Town3dStagePainter.resolvePlayerSeat(
      scene3d: scene3d,
      playerPose: playerPose,
      explicitSeatId: playerSeatId,
      roomScript: roomScript,
      playerPos: (x: playerX, y: playerY),
    );
    final tuckedIn = effectivePropStates['bedroom_bed'] == 'tucked_in';
    final effectivePlayerYaw = playerSeat?.facingYaw ?? playerWorldYaw;

    final activeCreatorPack = useAngled3d ? effectiveAngledPack : spritePack;
    final frameIndex = CreatorAnimationTiming.playerFrameIndex(
      activeCreatorPack,
      pose: playerPose,
      animTick: animTick,
      bodyId: snapshot.appearance.bodyId,
    );
    final playerDir8 = useAngled3d
        ? (playerSeat?.isLying == true
              ? CharacterDirection8.front
              : effectivePlayerYaw != null
              ? CharacterDirection8.fromWorldYaw(
                  characterFacingYaw: effectivePlayerYaw,
                  cameraCornerYaw: corner.yaw,
                )
              : CharacterDirection8.fromCardinal(playerDirection))
        : null;
    final hasJuiceMoustache =
        roomScript?.playerCosmetics.contains('juice_moustache') ?? false;
    final canDrawMoustache =
        hasJuiceMoustache &&
        (useAngled3d
            ? !playerDir8!.isRearFacing
            : playerDirection != CreatorDirection.back);

    final slumpOffsetY = switch (snapshot.slumpTier) {
      SlumpTier.none => 0,
      SlumpTier.mild => 2,
      SlumpTier.heavy => 4,
      SlumpTier.passedOut => 6,
    };
    final effectiveSlumpOffsetY = slumpOffsetY * 3;

    final resolvedPlayer = TownActorSpriteCache.composeAndResolvePlayerSprite(
      appearance: snapshot.appearance,
      spritePack: spritePack,
      angledSpritePack: effectiveAngledPack,
      useAngled3d: useAngled3d,
      playerDir8: playerDir8,
      playerDirection: playerDirection,
      playerPose: playerPose,
      frameIndex: frameIndex,
      canDrawMoustache: canDrawMoustache,
      bake3d: bake3d,
      playerSeat: playerSeat,
      slumpTier: snapshot.slumpTier,
      tuckedIn: tuckedIn,
      playerSpriteOut: playerSpriteOut,
    );
    final playerRoomSprite = resolvedPlayer.sprite;
    final playerCacheKey = resolvedPlayer.cacheKey;
    final playerAnchorY = resolvedPlayer.anchorY;
    final clampedPlayer = playerSeat != null
        ? (x: playerX, y: playerY)
        : runtime.clampToWalkable(playerX, playerY);

    final showMicBubble =
        roomScript?.speechPrompt?.showEmptyKidMicBubble == true;
    final topNeed = (roomScript == null && !showMicBubble)
        ? TownVisualFlags.topNeedFor(
            snapshot.areaNeeds,
            suppressBillsNeed: suppressBillsNeed,
          )
        : null;

    final resolvedKidMode = isA1KidMode ?? (companionNpcId != null);
    final npcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: resolvedKidMode,
      lifeStage: lifeStage,
      worldFlags: worldFlags,
      houseLoopActive: roomScript != null,
    ).toList();
    final roomPlayGuestById = <String, NpcStageView>{};
    if (roomScript != null) {
      for (final g in roomScript.npcs.values) {
        if (g.npcId == roomScript.companionId) continue;
        roomPlayGuestById[g.npcId] = g;
        if (g.visible &&
            (g.location == 'porch' || g.location == 'holding_door') &&
            !npcs.any((n) => n.id == g.npcId)) {
          final guestNpc = pack.npcs[g.npcId];
          if (guestNpc != null) npcs.add(guestNpc);
        }
      }
    }
    if (roomScript?.routesAllDoors == true && companionNpcId != null) {
      final guide = npcs.indexWhere((npc) => npc.id == companionNpcId);
      if (guide >= 0) npcs.add(npcs.removeAt(guide));
    }
    if (layout.id == 'family_house_patio' &&
        roomScript?.routesAllDoors == true &&
        !roomPlayGuestById.containsKey('hermana')) {
      npcs.removeWhere((n) => n.id == 'hermana');
    }
    final effectiveCompanionId =
        (companionNpcId != null && npcs.any((n) => n.id == companionNpcId))
        ? companionNpcId
        : null;

    ({double x, double y})? explicitSpotFor(TownNpc npc) =>
        Town3dStagePainter.resolveNpcSpot(
          npc: npc,
          layout: layout,
          scene3d: scene3d,
          guest: roomPlayGuestById[npc.id],
          effectiveCompanionId: effectiveCompanionId,
        );

    var fallbackCount = 0;
    for (final npc in npcs) {
      if (npc.id == effectiveCompanionId && companionPosition != null) continue;
      if (explicitSpotFor(npc) == null) fallbackCount++;
    }

    TownPicRect? primaryNpcRect;
    var fallbackIdx = 0;
    final npcPadX = math.min(20.0, layout.sizeW * 0.25);
    final npcMinX = npcPadX;
    final npcMaxX = math.max(npcMinX, layout.sizeW - npcPadX);
    final fallbackY = TownRoomArt.clampDouble(
      layout.sizeH * 0.44,
      20.0,
      layout.sizeH - 12.0,
    );

    final actors3d = <Town3dStageActor>[];
    final playerPlace = Town3dSpecRoomScene.resolveActorPlacement(
      bake: bake3d,
      floorPos: clampedPlayer,
      seat: playerSeat,
      tuckedIn: tuckedIn,
      fallbackYaw: effectivePlayerYaw ?? math.pi / 2,
      shadowR: 0.45,
    );
    actors3d.add(
      Town3dStageActor.fromPlacement(
        playerRoomSprite,
        clampedPlayer,
        playerPlace,
        syOffset: effectiveSlumpOffsetY.toDouble(),
        anchorY: playerAnchorY,
        cacheKey: playerCacheKey,
        slotKey: 'actor:player',
      ),
    );

    final held = roomScript?.heldItem;
    if (held != null) {
      final rawHeld = TownRoomArt.buildPorchHeldThingSprite(
        itemId: held.itemId,
        poursLeft: held.poursLeft ?? 0,
        maxPours: held.maxPours,
        liquidId: held.liquidId,
      );
      final handSide =
          (playerDir8 == CharacterDirection8.left ||
              playerDir8 == CharacterDirection8.frontLeft ||
              playerDirection == CreatorDirection.left)
          ? -1.0
          : 1.0;
      actors3d.add(
        Town3dStageActor.fromPlacement(
          rawHeld,
          clampedPlayer,
          playerPlace,
          sxOffset: handSide * playerRoomSprite.w * 0.34,
          syOffset: effectiveSlumpOffsetY - playerRoomSprite.h * 0.28,
          d: playerPlace.d + 0.04,
          shadowR: 0.0,
          seated: true,
          dstW: rawHeld.w * 3.0,
          dstH: rawHeld.h * 3.0,
          cacheKey:
              'held3d|${held.itemId}|${held.poursLeft}|${held.maxPours}|${held.liquidId}',
          slotKey: 'actor:player_held',
        ),
      );
    }

    TownPicRect hitRectFor(
      double cx,
      double cy,
      double w,
      double h, {
      double? anchorY,
    }) => (
      x: TownRoomArt.clampDouble(cx - w / 2, 0.0, pictureW - w),
      y: TownRoomArt.clampDouble(cy - (anchorY ?? (h - 2)), 0.0, pictureH - h),
      w: w,
      h: h,
    );
    final playerRect3d = hitRectFor(
      playerPlace.sx,
      playerPlace.sy,
      playerRoomSprite.w.toDouble(),
      playerRoomSprite.h.toDouble(),
      anchorY: playerAnchorY?.toDouble(),
    );
    playerRectOut?.call(playerRect3d);

    final positions = TownNpcLayout(this, bake3d, clampedPlayer);
    final paintActors = <void Function()>[];
    var hasIdleNpcFrames = false;
    var hasAnimalHops = false;
    for (final npc in npcs) {
      final isCompanion = npc.id == effectiveCompanionId;
      final walkingGuest = walkingGuests.containsKey(npc.id);
      final isWalkingNpc =
          walkingGuest || (isCompanion && companionPose == TownNpcPose.walk);
      final explicitSpot = walkingGuests[npc.id] ?? explicitSpotFor(npc);
      final npcFloorPos = isCompanion && companionPosition != null
          ? companionPosition
          : explicitSpot;
      final npcSeat = Town3dStagePainter.resolveNpcSeat(
        scene3d: scene3d,
        npcId: npc.id,
        isWalking: isWalkingNpc,
        explicitNpcSeatIds: npcSeatIds,
        roomScript: roomScript,
        npcPos: npcFloorPos,
      );
      final ({double x, double y}) initialSpot;
      if (npcSeat != null) {
        initialSpot = npcSeat.standPoint;
      } else if (isCompanion && companionPosition != null) {
        final drawn = companionDrawnAt ?? companionPosition;
        initialSpot = runtime.clampToWalkable(drawn.x, drawn.y);
      } else if (explicitSpot != null) {
        initialSpot = isCompanion && layout.id == 'colmado_interior'
            ? runtime.clampToWalkable(explicitSpot.x, explicitSpot.y)
            : explicitSpot;
      } else {
        final double fx;
        if (fallbackCount <= 1) {
          fx = TownRoomArt.clampDouble(layout.sizeW * 0.5, npcMinX, npcMaxX);
        } else {
          final span = math.min(
            (fallbackCount - 1) * 40.0,
            math.max(0.0, npcMaxX - npcMinX),
          );
          final step = span / (fallbackCount - 1);
          final startX = layout.sizeW * 0.5 - span * 0.5;
          fx = TownRoomArt.clampDouble(
            startX + fallbackIdx * step,
            npcMinX,
            npcMaxX,
          );
        }
        fallbackIdx++;
        initialSpot = (x: fx, y: fallbackY);
      }

      final usesWalkFrames =
          isWalkingNpc &&
          (!walkingGuest ||
              explicitSpot != scene3d.roomSafeSpots[effectivePropStates['to']]);
      final npcFrameIdx = CreatorAnimationTiming.npcFrameIndex(
        activeCreatorPack,
        walking: usesWalkFrames,
        animTick: animTick,
        bodyId: npc.appearance.bodyId,
      );
      final bodyId = npc.appearance.bodyId;
      final isCounterClerk =
          npc.role == 'grocer' ||
          npc.role == 'clerk' ||
          npc.id == 'colmado_clerk';
      final animalSpriteId = isCounterClerk
          ? null
          : (npc.spriteId?.isNotEmpty == true
                ? npc.spriteId
                : (bodyId.startsWith('ani_') ? bodyId : null));
      final npcStageView = roomScript?.npcs[npc.id];
      final isBackTurned =
          !isWalkingNpc &&
          npcSeat == null &&
          (npcStageView?.backTurned ?? false);
      ({Sprite sprite, String cacheKey}) composeWithKey(
        TownPoint origin, {
        bool measuring = false,
      }) => TownNpcPoses.composeRoomNpcSpriteWithKey(
        measuring: measuring,
        walkingGuest: walkingGuest,
        actorSpots: positions.spots,
        actorBodies: positions.bodies,
        inHouse: useAngled3d && layout.id.startsWith('family_house_'),
        npc: npc,
        npcStageView: npcStageView,
        isCompanion: isCompanion,
        isGuest: roomPlayGuestById.containsKey(npc.id),
        companionPose: companionPose,
        companionWarmReaction: companionWarmReaction,
        companionDirection: companionDirection,
        companionWorldYaw: companionWorldYaw,
        npcWorldYaws: npcWorldYaws,
        isBackTurned: isBackTurned,
        npcSeat: npcSeat,
        npcFrameIdx: npcFrameIdx,
        useAngled3d: useAngled3d,
        scene3d: scene3d,
        bake3d: bake3d,
        corner: corner,
        clampedPlayer: clampedPlayer,
        initialSpot: origin,
        spritePack: spritePack,
        angledSpritePack: effectiveAngledPack,
        guidedTargetItemId: guidedTargetItemId,
        guidedDoorwayId: guidedDoorwayId,
        playerRect3d: playerRect3d,
        npcHitRects: npcHitRects,
        rect2d: (k) => _rectForItemOrTouchArea(k) ?? _rectForTouchAreaId(k),
        propStates: effectivePropStates,
      );
      Sprite npcSprite;
      String npcCacheKey;
      var hop = 0.0;
      if (animalSpriteId != null) {
        hasAnimalHops = true;
        if (world != null && world!.contains(animalSpriteId)) {
          final size = TownPropCatalog.sizeOf(animalSpriteId);
          npcSprite = world!.sprite(
            animalSpriteId,
            height: size.height ?? (animalSpriteId == 'ani_coqui' ? 24 : null),
            width: size.width,
          )!;
        } else {
          npcSprite = TownNpcPoses.buildAnimalPlaceholderSprite();
        }
        npcCacheKey =
            'npc3d|${npc.id}|$animalSpriteId|${spritePixelHash(npcSprite)}';
        hop = (animTick % 12) < 2 ? -3.0 : 0.0;
      } else {
        hasIdleNpcFrames |= !usesWalkFrames;
        final composed = composeWithKey(initialSpot, measuring: useAngled3d);
        npcSprite = composed.sprite;
        npcCacheKey = composed.cacheKey;
      }
      final double hitW;
      final double hitH;
      if (animalSpriteId != null) {
        hitW = math.min(
          layout.sizeW.toDouble(),
          math.max(24.0, npcSprite.w.toDouble()),
        );
        hitH = math.min(
          layout.sizeH.toDouble(),
          math.max(24.0, npcSprite.h.toDouble()),
        );
      } else {
        hitW = math.min(
          pictureW.toDouble(),
          math.max(useAngled3d ? 96.0 : 48.0, npcSprite.w.toDouble()),
        );
        hitH = math.min(
          pictureH.toDouble(),
          math.max(useAngled3d ? 138.0 : 64.0, npcSprite.h.toDouble()),
        );
      }

      final guestView = roomPlayGuestById[npc.id];
      final isAnchoredScriptGuest =
          guestView != null &&
          (guestView.location == 'holding_door' ||
              (guestView.location == 'porch' && guestView.spotId != null));
      // A live companion (tracked by `RoomNpcRoutine`, so [companionPosition]
      // is set) is never moved at render time: a render-time reservation
      // jumped her in one frame the moment the kid stopped walking (#1564).
      // `RoomNpcRoutine.standClear` makes room for the kid instead.
      final spot = positions.reserve(
        initialSpot,
        hitW,
        hitH,
        fixed:
            npcSeat != null ||
            isCounterClerk ||
            isAnchoredScriptGuest ||
            npcStageView?.spotId == 'mama_crossing_spot' ||
            walkingGuest ||
            isWalkingNpc ||
            (isCompanion &&
                (companionPosition != null || playerPose == CreatorPose.walk)),
      );

      final npcAnchorY = npcSeat != null
          ? (npcSprite.h *
                    (npcSeat.isLying ? 0.55 : TownRoomArt.seatedHipAnchorRatio))
                .round()
          : null;
      final npcPlace = Town3dSpecRoomScene.resolveActorPlacement(
        bake: bake3d,
        floorPos: spot,
        seat: npcSeat,
        fallbackYaw: npcWorldYaws[npc.id] ?? (math.pi / 2),
        shadowR: animalSpriteId != null ? 0.14 : 0.42,
      );
      final hitRect = hitRectFor(
        npcPlace.sx,
        npcPlace.sy,
        hitW,
        hitH,
        anchorY: npcAnchorY?.toDouble(),
      );
      positions.placedActors.add(spot);
      positions.placedHitRects.add(hitRect);
      npcHitRects[npc.id] = hitRect;
      primaryNpcRect ??= hitRect;
      positions.spots[npc.id] = npcSeat == null
          ? spot
          : bake3d.floorSpace.toLayout(npcSeat.wx, npcSeat.wy);
      positions.bodies[npc.id] = (
        x: npcPlace.sx - npcSprite.w / 2,
        y: npcPlace.sy - (npcAnchorY ?? npcSprite.h),
        w: npcSprite.w.toDouble(),
        h: npcSprite.h.toDouble(),
      );
      paintActors.add(() {
        if (useAngled3d &&
            animalSpriteId == null &&
            (spot != initialSpot ||
                TownNpcPoses.isPointingPose(
                  TownNpcPoses.resolveNpcPose(
                    isCompanion: isCompanion,
                    companionPose: companionPose,
                    stageView: npcStageView,
                  ),
                ))) {
          final finalComposed = composeWithKey(spot);
          npcSprite = finalComposed.sprite;
          npcCacheKey = finalComposed.cacheKey;
        }
        npcDrawnOut?[npc.id] = (
          sprite: npcSprite,
          x: npcPlace.sx,
          y: npcPlace.sy + hop,
        );
        actors3d.add(
          Town3dStageActor.fromPlacement(
            npcSprite,
            spot,
            npcPlace,
            syOffset: hop,
            anchorY: npcAnchorY,
            cacheKey: npcCacheKey,
            slotKey: 'actor:${npc.id}',
          ),
        );
      });
    }

    final windowGuest = TownNpcPoses.composeWindowGuestWithKey(
      scene3d: scene3d,
      bake: bake3d,
      pack: pack,
      roomScript: roomScript,
      activeFlags: effectiveFlags,
      corner: corner,
      animTick: animTick,
      light: light,
      useAngled3d: useAngled3d,
      spritePack: spritePack,
      angledSpritePack: effectiveAngledPack,
      npcHitRects: npcHitRects,
      npcDrawnOut: npcDrawnOut,
      propStates: effectivePropStates,
      forceWindowGuest: forceWindowGuest,
      applyLight: false,
    );

    npcSpotsOut?.addAll(positions.spots);
    for (final paint in paintActors) {
      paint();
    }
    if (layout.id == 'park_path' || layout.id == 'park_grounds') {
      final hasInhabitants = ParkInhabitants.appendActors(
        out: actors3d,
        scene3d: scene3d,
        bake: bake3d,
        corner: corner,
        animTick: animTick,
        spritePack: spritePack,
        angledSpritePack: effectiveAngledPack,
        useAngled3d: useAngled3d,
        playerFloor: clampedPlayer,
      );
      hasIdleNpcFrames |= hasInhabitants;
    }

    final activePlacedItems =
        <({String itemId, TownPropKind kind, TownPicRect rect})>[];
    if (isHomeBuilding && placedItemRects.isNotEmpty) {
      final sortedIds = placedItemRects.keys.toList()..sort();
      for (final itemId in sortedIds) {
        if (snapshot.homeItemStates[itemId] != true) continue;
        if (bake3d.itemRects.containsKey(itemId)) continue;
        final r = placedItemRects[itemId]!;
        final sprite = _placedHomeItemSprite(itemId, pack);
        if (sprite == null) continue;
        final cx = r.x + r.w * 0.5;
        final cy = r.y + r.h * 0.5;
        final wPos = bake3d.floorSpace.toWorld(cx, cy);
        final proj = bake3d.projectFloor(cx, cy);
        final size = _placedHomeItemDisplaySize(sprite);
        actors3d.add(
          Town3dStageActor(
            sprite: sprite,
            lx: cx,
            ly: cy,
            sx: proj.x,
            sy: proj.y,
            d: proj.d,
            shadowR: 0.24,
            worldX: wPos.x,
            worldY: wPos.y,
            worldZ: 0.0,
            dstW: size.dstW,
            dstH: size.dstH,
            cacheKey: 'placed_home|$itemId|${spritePixelHash(sprite)}',
            slotKey: 'prop:placed_home:$itemId',
          ),
        );
        final isActive =
            activeHomeItemToggles.contains(itemId) ||
            effectiveFlags.contains(TownVisualFlags.homeItemActiveFlag(itemId));
        if (isActive) {
          activePlacedItems.add((
            itemId: itemId,
            kind: TownRoomArt.classifyProp(
              id: itemId,
              itemId: itemId,
              item: pack.items[itemId],
            ),
            rect: (
              x: proj.x - size.dstW * 0.5,
              y: proj.y - size.dstH,
              w: size.dstW,
              h: size.dstH,
            ),
          ));
        }
      }
    }

    final showMamaMusicNote =
        effectiveCompanionId != null &&
        (roomScript?.npcs[roomScript.companionId]?.showsMusicNote ?? false);
    final companionHitRect = npcHitRects[effectiveCompanionId];

    final frame3d = Town3dStagePainter.build3dFrame(
      scene3d: scene3d,
      layout: layout,
      doorwayThresholdPoint: doorwayThresholdPoint,
      needSprites: needSprites,
      itemSprites: itemSprites,
      bake: bake3d,
      cam: cam,
      topClearPicY: topClearPicY,
      activeFlags: effectiveFlags,
      propStates: effectivePropStates,
      animTick: animTick,
      animTimeSeconds: animTimeSeconds,
      actors3d: actors3d,
      playerProjX: playerPlace.sx,
      playerProjY: playerPlace.sy,
      playerRoomSprite: playerRoomSprite,
      slumpOffsetY: effectiveSlumpOffsetY,
      topNeed: topNeed,
      lockedTouchAreaIds: lockedTouchAreaIds,
      listeningOptionItemIds: listeningOptionItemIds,
      guidedTargetItemId: guidedTargetItemId,
      guidedDoorwayId: guidedDoorwayId,
      heldCorrectionItemId: heldCorrectionItemId,
      counterPlacedItemId: counterPlacedItemId,
      primaryNpcRect: primaryNpcRect,
      highlightTouchAreaId: highlightTouchAreaId,
      sparkleTicks: sparkleTicks,
      npcHitRects: npcHitRects,
      playerRect: playerRect3d,
      actorWantItemIds: actorWantItemIds,
      goldActorIds: goldActorIds,
      windowGuestSprite: windowGuest?.sprite,
      hasIdleNpcFrames: hasIdleNpcFrames || windowGuest != null,
      hasAnimalHops: hasAnimalHops,
      windowGuestCacheKey: windowGuest?.cacheKey,
      windowGuestNpcId: windowGuest?.npcId,
      musicNoteRect: showMamaMusicNote ? companionHitRect : null,
      reduceMotion: reduceMotion,
      idleEscalationStage: idleEscalationStage,
      tapRingPicPos: tapRingPicPos,
      tapRingIsInteractive: tapRingIsInteractive,
      tapRingTicks: tapRingTicks,
      tapBounceTargetId: tapBounceTargetId,
      tapBounceTicks: tapBounceTicks,
      smoothTapRingProgress: tapRingProgress,
      smoothTapBounceProgress: tapBounceProgress,
      tappedTargetHighlightId: tappedTargetHighlightId,
      activeNeedCue: roomScript?.activeNeedCue,
      needBounds: needBounds,
      showEmptyKidMicBubble: showMicBubble,
      softOutlineTargetIds: softOutlineTargetIds,
      activePlacedItems: activePlacedItems,
    );
    last3dFrame = frame3d;
    on3dFrame?.call(frame3d);
    return npcHitRects;
  }

  TownPicRect? _rectForTouchAreaId(String touchAreaId) => layout.touchAreas
      .where((ta) => ta.id == touchAreaId)
      .map<TownPicRect>((ta) => (x: ta.x, y: ta.y, w: ta.w, h: ta.h))
      .firstOrNull;

  TownPicRect? _rectForItemOrTouchArea(String itemId) =>
      layout.touchAreas
          .where((ta) => ta.itemId == itemId || ta.id == itemId)
          .map<TownPicRect>((ta) => (x: ta.x, y: ta.y, w: ta.w, h: ta.h))
          .firstOrNull ??
      placedItemRects[itemId];
}
