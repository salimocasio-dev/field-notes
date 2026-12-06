import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_front_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/rooms/town_room_baker.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_plan.dart';
import 'package:feature_town/src/rooms/town_room_specs.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_item_sprites.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_walkable.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';

export 'package:feature_town/src/town_room_art.dart' show TownPicRect;

part 'town_room_life.dart';

/// State flag keys and computation helpers for Town room overlays.
abstract final class TownVisualFlags {
  static const String needHungry = 'need_hungry';
  static const String needTired = 'need_tired';
  static const String needMessyHome = 'need_messy_home';
  static const String needBills = 'need_bills';
  static const String needLonely = 'need_lonely';

  /// Dynamic overlay flag for a placed functional home item.
  static String homeItemPlacedFlag(String itemId) => 'home_item_placed_$itemId';

  /// Dynamic overlay flag for an interactively toggled placed home item.
  static String homeItemActiveFlag(String itemId) => 'home_item_active_$itemId';

  /// Dynamic overlay flag for the active [TownTimeBlock].
  static String timeBlockFlag(TownTimeBlock block) => 'time_${block.name}';

  /// Returns the single highest-severity active need (tie-broken by
  /// [NeedArea.values] order), or `null` when all needs are [NeedSeverity.none].
  static NeedArea? topNeedFor(
    Map<NeedArea, NeedSeverity> areaNeeds, {
    bool suppressBillsNeed = false,
  }) {
    NeedArea? bestArea;
    var bestRank = 0;
    for (final area in NeedArea.values) {
      if (suppressBillsNeed && area == NeedArea.bills) continue;
      final severity = areaNeeds[area] ?? NeedSeverity.none;
      final rank = switch (severity) {
        NeedSeverity.none => 0,
        NeedSeverity.low => 1,
        NeedSeverity.medium => 2,
        NeedSeverity.high => 3,
      };
      if (rank > bestRank) {
        bestRank = rank;
        bestArea = area;
      }
    }
    return bestArea;
  }

  /// Whether [item] represents a functional or furniture home item.
  static bool isFunctionalHomeItem(TownItem item) {
    const specificHomeTags = {
      'bed',
      'table',
      'fridge',
      'lamp',
      'fan',
      'radio',
      'furniture',
      'home_item',
    };
    if (item.tags.any(
      (t) => specificHomeTags.contains(t) || t.startsWith('enables:'),
    )) {
      return true;
    }
    if (item.tags.contains('home') && !item.tags.contains('bills')) {
      return true;
    }
    return item.id == 'table' || item.id == 'radio' || item.id == 'fan';
  }

  /// Computes the active [DynamicOverlaySet] flags for the current room state.
  static Set<String> computeFlags({
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required bool isHomeBuilding,
    required Set<String> activeHomeItemToggles,
    bool suppressBillsNeed = false,
  }) {
    final flags = <String>{timeBlockFlag(snapshot.timeBlock)};
    final isEveningOrNight =
        snapshot.timeBlock == TownTimeBlock.evening ||
        snapshot.timeBlock == TownTimeBlock.night;

    final lonelyActive =
        isHomeBuilding &&
        (snapshot.areaNeeds[NeedArea.lonely] ?? NeedSeverity.none) !=
            NeedSeverity.none;

    if (isHomeBuilding) {
      for (final area in NeedArea.values) {
        if (suppressBillsNeed && area == NeedArea.bills) continue;
        final sev = snapshot.areaNeeds[area] ?? NeedSeverity.none;
        if (sev == NeedSeverity.none) continue;
        flags.add(switch (area) {
          NeedArea.hungry => needHungry,
          NeedArea.tired => needTired,
          NeedArea.messyHome => needMessyHome,
          NeedArea.bills => needBills,
          NeedArea.lonely => needLonely,
        });
      }
    }

    if (isHomeBuilding) {
      for (final entry in snapshot.homeItemStates.entries) {
        if (entry.value) {
          flags.add(homeItemPlacedFlag(entry.key));
        }
      }

      for (final id in activeHomeItemToggles) {
        if (snapshot.homeItemStates[id] == true ||
            layout.touchAreas.any((a) => a.itemId == id)) {
          flags.add(homeItemActiveFlag(id));
        }
      }
    }

    for (final spec in layout.dynamicOverlays) {
      final explicit = isHomeBuilding
          ? snapshot.homeItemStates[spec.stateFlag]
          : null;
      final toggled = activeHomeItemToggles.contains(spec.stateFlag);
      var active = explicit == true || toggled;
      if (!active) {
        if (spec.kind == 'light') {
          active = isEveningOrNight
              ? explicit != false
              : (explicit != false &&
                    (!lonelyActive ||
                        (isHomeBuilding &&
                            activeHomeItemToggles.any(_looksLikeLampId))));
        } else if (spec.kind == 'fan') {
          active =
              isHomeBuilding &&
              activeHomeItemToggles.any(
                (id) =>
                    _looksLikeFanId(id) &&
                    (snapshot.homeItemStates[id] ?? false),
              );
        } else if (spec.kind == 'door') {
          active = isHomeBuilding && activeHomeItemToggles.contains('door');
        } else if (spec.kind == 'umbrella') {
          active =
              explicit != false && snapshot.timeBlock != TownTimeBlock.night;
        }
      }
      if (active) {
        flags.add(spec.stateFlag);
      }
    }

    return flags;
  }

  static bool _looksLikeLampId(String id) {
    final lower = id.toLowerCase();
    return lower.contains('lamp') || lower.contains('light');
  }

  static bool _looksLikeFanId(String id) {
    final lower = id.toLowerCase();
    return lower.contains('fan') || lower.contains('cool');
  }
}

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

/// What one time block of a room needs per frame: the baked state, the foreground cut-outs and the light.
final class _BlockBake {
  _BlockBake(this.baked, this.cuts, this.light, this.chevrons);

  final BakedSet baked;
  final List<({Sprite sprite, int x, int y, double baseY})> cuts;
  final TownLight light;
  final List<({String? doorwayId, double x, double y, int dir})> chevrons;
}

/// Pre-baked pixel-art room, per time block, with its foreground pieces, effective layout and runtime for rendering a
/// [TownRoomLayout] at 14 fps via `coqui_pixel`.
class TownRoomVisualBundle {
  TownRoomVisualBundle._({
    required this.layout,
    required this.sourceLayout,
    required this.isHomeBuilding,
    required this.runtime,
    required this.placedItemRects,
    required this.itemSprites,
    required this.needSprites,
    required this.plan,
    required this.world,
    required this.doorways,
    required this.sx,
    required this.sy,
    required TownTimeBlock initialBlock,
    required _BlockBake initial,
    this.scene3d,
  }) {
    _blocks[initialBlock] = initial;
  }

  /// The layout the room is drawn and tapped with: the source layout's ids, spots and signs, with each touch area on
  /// the art that shows it and the walkable polygon cut to the real floor.
  final TownRoomLayout layout;

  /// The layout the room was built from.
  final TownRoomLayout sourceLayout;
  final bool isHomeBuilding;
  final TownRoomRuntime runtime;
  final Map<String, TownPicRect> placedItemRects;
  final TownItemIcons itemSprites;
  final Map<NeedArea, Sprite> needSprites;
  final TownRoomPlan plan;
  final TownWorldSpritePack? world;
  final Town3dRoomScene? scene3d;

  /// The doorways of the room in layout picture px (id, rectangle).
  final List<TownDoorway> doorways;
  final double sx, sy;
  final Map<TownTimeBlock, _BlockBake> _blocks = {};

  /// Whether this room renders via the true 3D 4-corner diorama pipeline.
  bool get is3dRoom => scene3d != null;

  /// Active picture width (1260 for 3D rooms, layout width for 2D rooms).
  int get pictureW => scene3d?.width ?? layout.sizeW;

  /// Active picture height (1080 for 3D rooms, layout height for 2D rooms).
  int get pictureH => scene3d?.height ?? layout.sizeH;

  /// Whether the 3D TPP1 prop pack was available when this bundle was built.
  bool get hasPointPack => scene3d?.pointPack != null;

  /// Whether the high-res 4-corner angled prop pack was available when built.
  bool get hasAngledPropPack => scene3d?.angledPropPack != null;

  /// How many time blocks have been baked.
  int get bakedBlockCount => _blocks.length;

  /// Whether the Meshy world sprites were there when this was built.
  bool get hasWorldSprites => world != null;

  /// The baked state of the block the bundle was built for (or any baked one).
  BakedSet get baked => _blocks.values.first.baked;

  /// Builds the room for [layout]. [worldSprites] null means the pack has not loaded: the 3D shell shows without props.
  factory TownRoomVisualBundle.build({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    TownWorldSpritePack? worldSprites,
    TownPointPack? pointPack,
    TownAngledPropPack? angledPropPack,
    TownTimeBlock initialBlock = TownTimeBlock.morning,
  }) {
    final effectivePointPack = pointPack ?? TownPointPackLoader.loadedOrNull;
    final effectiveAngledPropPack =
        angledPropPack ?? TownAngledPropPack.loadedOrNull;
    final scene3d = createTown3dRoomScene(
      layout.id,
      pointPack: effectivePointPack,
      angledPropPack: effectiveAngledPropPack,
    );
    final archetype = TownRoomArt.classifyArchetype(
      layout: layout,
      isHomeBuilding: isHomeBuilding,
      building: pack.layout.buildingById(layout.buildingId),
    );
    final spec = resolveSpecFor(layout, archetype, townAuthoredRoomSpecs);
    var plan = TownRoomPlan.resolve(
      spec: spec,
      layout: layout,
      world: worldSprites,
      items: pack.items,
    );
    final first = TownRoomBaker.bake(plan, initialBlock);
    plan = plan.withDoorways(first.doorways);
    final sx = layout.sizeW / TownRoomKit.W, sy = layout.sizeH / TownRoomKit.H;

    TownPicRect scaled(TownRect r) =>
        (x: r.x * sx, y: r.y * sy, w: r.w * sx, h: r.h * sy);
    TownRect fit(TownRect r) {
      final s = scaled(r);
      final w = math.min(math.max(24.0, s.w), layout.sizeW.toDouble());
      final h = math.min(math.max(24.0, s.h), layout.sizeH.toDouble());
      final cx = s.x + s.w / 2, cy = s.y + s.h / 2;
      return (
        x: TownRoomArt.clampDouble(cx - w / 2, 0, layout.sizeW - w),
        y: TownRoomArt.clampDouble(cy - h / 2, 0, layout.sizeH - h),
        w: w,
        h: h,
      );
    }

    final touch = <TownTouchArea>[
      for (final ta in layout.touchAreas)
        if (!(layout.id == 'family_house_front' &&
            ta.id == 'ta_fh_front_grandparent'))
          if (plan.touchRects[ta.id] != null && plan.touchRects[ta.id]!.w > 0)
            () {
              final r = fit(plan.touchRects[ta.id]!);
              return TownTouchArea(
                id: ta.id,
                itemId: ta.itemId,
                x: r.x,
                y: r.y,
                w: r.w,
                h: r.h,
              );
            }()
          else
            ta,
    ];
    final spots = <String, TownPoint>{
      ...layout.spots,
      for (final e in spec.spots.entries)
        e.key: (
          x: e.value.x == null
              ? (layout.spots[e.key]?.x ?? layout.sizeW / 2)
              : e.value.x! * sx,
          y: e.value.y * sy,
        ),
      if (scene3d != null) ...scene3d.roomSafeSpots,
    };
    final floor = [
      for (final p in spec.floorPolygon()) (x: p.x * sx, y: p.y * sy),
    ];
    final walk = townWalkableFor(
      layout.walkablePolygon,
      floor,
      spots['spawn'],
      layout.sizeW,
      layout.sizeH,
    );
    final doors = [
      for (final d in first.doorways)
        TownDoorway(
          d.id,
          (d.x * sx).round(),
          (d.y * sy).round(),
          math.max(1, (d.w * sx).round()),
          math.max(1, (d.h * sy).round()),
        ),
    ];
    final doorById = {for (final d in doors) d.id: d};
    final effectiveDoorways = <TownRoomDoorway>[
      for (final d in layout.doorways)
        if (doorById[d.id] case final bd?)
          TownRoomDoorway(
            id: d.id,
            targetKind: d.targetKind,
            targetRoomId: d.targetRoomId,
            x: bd.x.toDouble(),
            y: bd.y.toDouble(),
            w: bd.w.toDouble(),
            h: bd.h.toDouble(),
            direction: d.direction,
            labelKey: d.labelKey,
          )
        else
          d,
    ];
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
      doorways: effectiveDoorways,
    );

    final rawObstacles = scene3d != null
        ? scene3d.obstacles
        : <TownObstacleRect>[
            for (final obs in first.obstacles)
              TownObstacleRect(
                left: obs.left * sx,
                top: obs.top * sy,
                right: obs.right * sx,
                bottom: obs.bottom * sy,
                id: obs.id,
              ),
            for (final p in spec.placements)
              if (p.surface == 0 && p.on == null && p.flag == null && p.solid)
                if ((p.footprint ??
                        TownPropCatalog.defaultFootprint(
                          p.spriteId,
                          width: p.width,
                          height: p.height,
                        ))
                    case final rel?)
                  TownObstacleRect(
                    left: (p.x + rel.left) * sx,
                    top: (p.y + rel.top) * sy,
                    right: (p.x + rel.right) * sx,
                    bottom: (p.y + rel.bottom) * sy,
                    id: p.touchId ?? p.spriteId,
                  ),
          ];
    final spawnPt = spots['spawn'];
    final scaledObstacles = <TownObstacleRect>[
      for (final obs in rawObstacles)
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
      isHomeBuilding: isHomeBuilding,
      runtime: TownRoomRuntime(layout: effective, obstacles: scaledObstacles),
      placedItemRects: placedItemRects,
      itemSprites: itemSprites,
      needSprites: needSprites,
      plan: plan,
      world: worldSprites,
      doorways: doors,
      sx: sx,
      sy: sy,
      initialBlock: initialBlock,
      initial: _fitBlock(first, layout.sizeW, layout.sizeH),
      scene3d: scene3d,
    );
  }

  /// The block's bake fitted to a layout of [w] x [h]: the same arrays when the size is the room's own, else nearest.
  static _BlockBake _fitBlock(TownBakedRoom r, int w, int h) {
    final cuts = <({Sprite sprite, int x, int y, double baseY})>[];
    if (w == TownRoomKit.W && h == TownRoomKit.H) {
      for (final c in r.cutouts) {
        cuts.add((sprite: c.sprite, x: c.x, y: c.y, baseY: c.baseY));
      }
      return _BlockBake(r.baked, cuts, r.light, r.chevrons);
    }
    final fx = w / TownRoomKit.W, fy = h / TownRoomKit.H;
    final n = w * h;
    final pix = Uint32List(n),
        kinds = Uint8List(n),
        ground = Uint8List(n),
        shadow = Uint8List(n);
    final zb = Float32List(n), gz = Float32List(n);
    final b = r.baked;
    for (var y = 0; y < h; y++) {
      final sy = math.min(TownRoomKit.H - 1, (y / fy).floor());
      for (var x = 0; x < w; x++) {
        final sx = math.min(TownRoomKit.W - 1, (x / fx).floor());
        final si = sy * TownRoomKit.W + sx, di = y * w + x;
        pix[di] = b.pix[si];
        zb[di] = b.zb[si];
        ground[di] = b.ground[si];
        gz[di] = b.groundZ[si];
        kinds[di] = b.kinds[si];
        shadow[di] = b.staticShadow[si];
      }
    }
    for (final c in r.cutouts) {
      final tw = math.max(1, (c.sprite.w * fx).round()),
          th = math.max(1, (c.sprite.h * fy).round());
      final px = Uint32List(tw * th);
      for (var y = 0; y < th; y++) {
        for (var x = 0; x < tw; x++) {
          px[y * tw + x] =
              c.sprite.px[math.min(c.sprite.h - 1, (y / fy).floor()) *
                      c.sprite.w +
                  math.min(c.sprite.w - 1, (x / fx).floor())];
        }
      }
      cuts.add((
        sprite: Sprite(tw, th, px),
        x: (c.x * fx).round(),
        y: (c.y * fy).round(),
        baseY: c.baseY * fy,
      ));
    }
    return _BlockBake(
      BakedSet(
        pix: pix,
        zb: zb,
        ground: ground,
        groundZ: gz,
        kinds: kinds,
        staticShadow: shadow,
      ),
      cuts,
      r.light,
      [
        for (final c in r.chevrons)
          (doorwayId: c.doorwayId, x: c.x * fx, y: c.y * fy, dir: c.dir),
      ],
    );
  }

  /// Resolves the solid obstacle associated with [touchAreaId] or [itemId], if any.
  TownObstacleRect? obstacleForTouchOrItem({
    String? touchAreaId,
    String? itemId,
  }) {
    final obstacles = runtime.obstacles;
    if (obstacles.isEmpty) return null;

    TownBakeItem? item;
    if (touchAreaId != null && touchAreaId.isNotEmpty) {
      item = plan.itemFor(touchAreaId);
    }
    if (item == null && itemId != null && itemId.isNotEmpty) {
      item = plan.itemFor(itemId);
    }

    if (item != null) {
      final ix = item.x * sx;
      final iy = item.y * sy;
      if (item.on != null) {
        TownObstacleRect? bestShell;
        var bestDistSq = double.infinity;
        for (final obs in obstacles) {
          if (obs.id != item.on) continue;
          final cx = (obs.left + obs.right) * 0.5;
          final cy = (obs.top + obs.bottom) * 0.5;
          final dx = cx - ix;
          final dy = cy - iy;
          final distSq = dx * dx + dy * dy;
          if (distSq < bestDistSq) {
            bestDistSq = distSq;
            bestShell = obs;
          }
        }
        if (bestShell != null) return bestShell;
      }
      if (item.spriteId != null) {
        TownObstacleRect? bestPlacement;
        var bestDistSq = double.infinity;
        for (final obs in obstacles) {
          final matchesId =
              obs.id == item.spriteId || item.touchIds.contains(obs.id);
          if (!matchesId) continue;
          final cx = (obs.left + obs.right) * 0.5;
          final distSq =
              (cx - ix) * (cx - ix) + (obs.bottom - iy) * (obs.bottom - iy);
          if (distSq < bestDistSq) {
            bestDistSq = distSq;
            bestPlacement = obs;
          }
        }
        if (bestPlacement != null) return bestPlacement;
      }
    }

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
    if (scene3d != null) {
      final targets = scene3d!
          .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
          .hitTargets;
      for (final t in targets) {
        if (t.touchAreaId == area.id ||
            (area.itemId != null && t.itemId == area.itemId)) {
          if (t.standPoint != null) {
            return runtime.clampToWalkable(t.standPoint!.x, t.standPoint!.y);
          }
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
    if (scene3d == null) return null;
    final targets = scene3d!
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

  /// Camera view `[x, y, w, h]` in picture coordinates centered on the player (or [focusPicX], [focusPicY]).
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
  }) {
    if (scene3d == null) {
      return runtime.cameraAt(lx, ly, zoom: zoom, frame: frame);
    }
    if (overview) {
      return [0, 0, pictureW, pictureH];
    }
    final double fx;
    final double fy;
    if (focusPicX != null && focusPicY != null) {
      fx = focusPicX;
      fy = focusPicY;
    } else {
      final proj = scene3d!.projectFloor(lx, ly, corner, block: block);
      fx = proj.x;
      fy = proj.y - 48.0;
    }
    final cam = viewAt(
      fx,
      fy,
      zoom,
      picW: pictureW,
      picH: pictureH,
      frameW: frame.w,
      frameH: frame.h,
    );
    final viewW = cam[2];
    final viewH = cam[3];
    final marginX = scene3d!.marginX;
    final marginY = scene3d!.marginY;
    if (viewW < pictureW) {
      final hasMargins = pictureW - 2 * marginX >= viewW;
      final minCamX = hasMargins ? marginX : 0;
      final maxCamX = hasMargins
          ? pictureW - marginX - viewW
          : math.max(0, pictureW - viewW);
      cam[0] = cam[0].clamp(minCamX, maxCamX);
    }
    if (viewH < pictureH) {
      final hasMargins = pictureH - 2 * marginY >= viewH;
      final minCamY = hasMargins ? marginY : 0;
      final maxCamY = hasMargins
          ? pictureH - marginY - viewH
          : math.max(0, pictureH - viewH);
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
    bool includeDoorways = true,
  }) => scene3d
      ?.bakeFor(block, corner)
      .hitTest(
        picX,
        picY,
        allowedItemIds: allowedItemIds,
        includeDoorways: includeDoorways,
      );

  /// Unprojects a 3D picture point onto `z = 0` and maps back to canonical floor coordinates.
  TownPoint unprojectFloor(
    double picX,
    double picY, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    if (scene3d == null) return (x: picX, y: picY);
    return scene3d!.bakeFor(block, corner).unprojectFloor(picX, picY);
  }

  /// Projects a canonical floor point `(lx, ly)` to picture coordinates.
  ({double x, double y}) projectFloorPoint(
    double lx,
    double ly, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    if (scene3d == null) return (x: lx, y: ly);
    final p = scene3d!.projectFloor(lx, ly, corner, block: block);
    return (x: p.x, y: p.y);
  }

  /// Projected picture-space rectangle for a touch area, item, or doorway key.
  TownPicRect? projectedRectForItemOrTouchArea(
    String key, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    if (scene3d != null) {
      final bake = scene3d!.bakeFor(block, corner);
      return bake.touchRects[key] ??
          bake.itemRects[key] ??
          bake.doorwayRects[key];
    }
    return _rectForTouchAreaId(key) ?? _rectForItemOrTouchArea(key);
  }

  TownPicRect _layoutDoorwayRect(TownRoomDoorway d) {
    for (final bd in doorways) {
      if (bd.id == d.id) {
        return (
          x: bd.x.toDouble(),
          y: bd.y.toDouble(),
          w: bd.w.toDouble(),
          h: bd.h.toDouble(),
        );
      }
    }
    return (x: d.x, y: d.y, w: d.w, h: d.h);
  }

  /// Picture-space display rectangle for [d], preferring projected 3D or baked doorway bounds.
  TownPicRect doorwayRect(
    TownRoomDoorway d, {
    TownRoomCorner corner = TownRoomCorner.se,
    TownTimeBlock block = TownTimeBlock.morning,
  }) {
    if (scene3d != null) {
      final r = scene3d!.bakeFor(block, corner).doorwayRects[d.id];
      if (r != null) return r;
    }
    return _layoutDoorwayRect(d);
  }

  /// Walkable threshold spot at [d] where walking enters the doorway.
  TownPoint doorwayThresholdPoint(TownRoomDoorway d) {
    if (scene3d != null) {
      final pt = scene3d!.doorwayThresholdPoint(d.id);
      if (pt != null) {
        return runtime.clampToWalkable(pt.x, pt.y);
      }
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

  _BlockBake _blockFor(TownTimeBlock block) {
    final hit = _blocks[block];
    if (hit != null) return hit;
    final baked = TownRoomBaker.bake(plan, block);
    return _blocks[block] = _fitBlock(baked, layout.sizeW, layout.sizeH);
  }

  /// The touch area at picture point ([px], [py]): among those that contain it, the one whose centre is nearest.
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

  /// Renders the room, actors, need icons, highlights, and interactive cues
  /// into [display] and returns NPC picture-space hit rectangles.
  Map<String, TownPicRect> renderFrame({
    required PpEngine engine,
    required Uint32List display,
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
    bool? isA1KidMode,
    TownLifeStage? lifeStage,
    Map<String, Object?> worldFlags = const {},
    TownRoomCorner corner = TownRoomCorner.se,
    TownRoomPlaySnapshot? roomPlaySnapshot,
  }) {
    final effectiveFlags = <String>{...activeFlags};
    if (roomPlaySnapshot != null) {
      final doorState = roomPlaySnapshot.fixtures['porch_door']?.state;
      if (doorState == 'open') {
        effectiveFlags.add('family_front_door_open');
      } else {
        effectiveFlags.remove('family_front_door_open');
      }
      final shutterState = roomPlaySnapshot.fixtures['porch_shutters']?.state;
      if (shutterState == 'closed') {
        effectiveFlags.add('porch_shutters_closed');
      } else {
        effectiveFlags.remove('porch_shutters_closed');
      }
      for (final entry in roomPlaySnapshot.fixtures.entries) {
        if (entry.value.kind == TownFixtureKind.plant &&
            entry.value.state == 'drooping') {
          effectiveFlags.add('porch_plant_${entry.key}_drooping');
        }
      }
      for (final entry in roomPlaySnapshot.things.entries) {
        if (entry.value.isHeld) {
          effectiveFlags.add('porch_thing_held_${entry.key}');
        }
      }
      final bottle = roomPlaySnapshot.things['porch_water_bottle'];
      if (bottle != null) {
        effectiveFlags.add('porch_water_pours_${bottle.poursLeft.clamp(0, 3)}');
      }
      final waterGlass = roomPlaySnapshot.things['porch_water_glass'];
      if (waterGlass?.liquidId == 'water') {
        effectiveFlags.add('porch_water_glass_water');
      }
      final juiceGlass = roomPlaySnapshot.things['porch_mama_juice'];
      if (juiceGlass != null) {
        if (juiceGlass.liquidId == 'water') {
          effectiveFlags.add('porch_mama_juice_water');
        } else if (juiceGlass.liquidId == null) {
          effectiveFlags.add('porch_mama_juice_empty');
        }
      }
    }

    final actors = <TownSpriteActor>[];
    // feedback (need icon, brackets, badges, sparkle, pulse) is drawn after every world thing
    final feedback = <TownSpriteActor>[];
    final npcHitRects = <String, TownPicRect>{};
    final bake3d = scene3d?.bakeFor(snapshot.timeBlock, corner);
    final useAngled3d =
        bake3d != null && angledSpritePack != null && angledSpritePack.isAngled;
    final blk = bake3d == null ? _blockFor(snapshot.timeBlock) : null;
    final light = bake3d?.light ?? blk!.light;
    ShadowCast shadowAt(double fx, double fy, double r) {
      final g = engine.unproject(fx, fy);
      return (x: g.x, y: g.y, z: 0.0, r: r);
    }

    // 1. Player sprite (48x64).
    final frameIndex = playerPose == CreatorPose.walk
        ? (animTick ~/ 2) % 6
        : (animTick ~/ 3) % 2;
    final Uint32List composedPlayer;
    CharacterDirection8? playerDir8;
    if (useAngled3d) {
      playerDir8 = playerWorldYaw != null
          ? CharacterDirection8.fromWorldYaw(
              characterFacingYaw: playerWorldYaw,
              cameraCornerYaw: corner.yaw,
            )
          : CharacterDirection8.fromCardinal(playerDirection);
      composedPlayer = TownRoomArt.composeCharacter8(
        spritePack: angledSpritePack,
        appearance: snapshot.appearance,
        direction: playerDir8,
        pose: playerPose,
        frameIndex: frameIndex,
        out: playerSpriteOut,
      );
    } else {
      composedPlayer = TownRoomArt.composeCharacter(
        spritePack: spritePack,
        appearance: snapshot.appearance,
        direction: playerDirection,
        pose: playerPose,
        frameIndex: frameIndex,
        out: playerSpriteOut,
      );
    }

    final hasJuiceMoustache =
        roomPlaySnapshot?.activeCosmetics.contains('juice_moustache') ?? false;
    final canDrawMoustache =
        hasJuiceMoustache &&
        (useAngled3d
            ? !playerDir8!.isRearFacing
            : playerDirection != CreatorDirection.back);
    if (canDrawMoustache) {
      final cellW = useAngled3d ? angledSpritePack.cellWidth : 48;
      final cellH = useAngled3d ? angledSpritePack.cellHeight : 64;
      final bodyFrame = useAngled3d
          ? CharacterCompositor.resolveBodyFrame8(
              pack: angledSpritePack,
              rawAppearance: snapshot.appearance,
              direction: playerDir8!,
              pose: playerPose,
              frameIndex: frameIndex,
            )
          : (spritePack != null && spritePack.bodies.isNotEmpty
                ? CharacterCompositor.resolveBodyFrame(
                    pack: spritePack,
                    rawAppearance: snapshot.appearance,
                    direction: playerDirection,
                    pose: playerPose,
                    frameIndex: frameIndex,
                  )
                : null);
      final double bias;
      if (useAngled3d) {
        bias = switch (playerDir8!) {
          CharacterDirection8.right || CharacterDirection8.frontRight => 1.0,
          CharacterDirection8.left || CharacterDirection8.frontLeft => -1.0,
          _ => 0.0,
        };
      } else {
        bias = switch (playerDirection) {
          CreatorDirection.right => 1.0,
          CreatorDirection.left => -1.0,
          _ => 0.0,
        };
      }
      TownRoomArt.paintJuiceMoustache(
        composedPlayer,
        w: cellW,
        h: cellH,
        headX: bodyFrame?.headX ?? (cellW * 0.5),
        headY: bodyFrame?.headY ?? (cellH * 0.28),
        headRadiusPx: bodyFrame?.headRadiusPx ?? (cellH * 0.095),
        horizontalBias: bias,
      );
    }

    final slumpOffsetY = switch (snapshot.slumpTier) {
      SlumpTier.none => 0,
      SlumpTier.mild => 2,
      SlumpTier.heavy => 4,
      SlumpTier.passedOut => 6,
    };
    final effectiveSlumpOffsetY = bake3d != null
        ? slumpOffsetY * 3
        : slumpOffsetY;

    var playerRoomSprite = TownRoomArt.applySlumpToSpriteCopy(
      composedPlayer,
      snapshot.slumpTier,
      w: useAngled3d ? angledSpritePack.cellWidth : 48,
      h: useAngled3d ? angledSpritePack.cellHeight : 64,
    );
    final jmSuffix = canDrawMoustache ? '|jm' : '';
    if (useAngled3d) {
      playerRoomSprite = TownRoomFx.cropAndSmoothScale(
        playerRoomSprite,
        'p3d|${_appearanceKey(snapshot.appearance)}|${playerDir8!.id}|${playerPose.id}|$frameIndex|${snapshot.slumpTier.name}$jmSuffix',
        factor: TownRoomFx.isKidBody(snapshot.appearance.bodyId) ? 1.02 : 1.32,
      );
    } else if (TownRoomFx.isKidBody(snapshot.appearance.bodyId)) {
      playerRoomSprite = TownRoomFx.kidSprite(
        playerRoomSprite,
        'p|${_appearanceKey(snapshot.appearance)}|${playerDirection.id}|${playerPose.id}|$frameIndex|${snapshot.slumpTier.name}$jmSuffix',
      );
    }
    playerRoomSprite = TownRoomFx.lit(playerRoomSprite, light);
    final clampedPlayer = runtime.clampToWalkable(playerX, playerY);

    actors.add(
      TownSpriteActor(
        id: 'player',
        sprite: playerRoomSprite,
        x: clampedPlayer.x,
        y: clampedPlayer.y + slumpOffsetY,
        shadow: shadowAt(clampedPlayer.x, clampedPlayer.y, 0.45),
      ),
    );

    // Wordless top-need icon floating above player when any need is active.
    final topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: suppressBillsNeed,
    );
    if (topNeed != null) {
      final iconSprite = needSprites[topNeed];
      if (iconSprite != null) {
        // just above the head: 54 px for an adult, the figure's height plus 3 for a child
        final lift = TownRoomFx.isKidBody(snapshot.appearance.bodyId)
            ? playerRoomSprite.h + 3
            : 54;
        feedback.add(
          TownSpriteActor(
            id: 'player_top_need',
            sprite: iconSprite,
            x: clampedPlayer.x,
            y: clampedPlayer.y - lift + slumpOffsetY,
          ),
        );
      }
    }

    // 2. NPCs strictly present in this room (filtered by room, time block, level, lifeStage, flags).
    final resolvedKidMode = isA1KidMode ?? (companionNpcId != null);
    final npcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: resolvedKidMode,
      lifeStage: lifeStage,
      worldFlags: worldFlags,
    ).toList();
    final roomPlayGuestById = <String, TownRoomGuestState>{};
    if (roomPlaySnapshot != null) {
      for (final g in roomPlaySnapshot.guests.values) {
        roomPlayGuestById[g.npcId] = g;
        if (g.visible &&
            (g.location == 'porch' || g.location == 'holding_door') &&
            !npcs.any((n) => n.id == g.npcId)) {
          final guestNpc = pack.npcs[g.npcId];
          if (guestNpc != null) npcs.add(guestNpc);
        }
      }
    }
    final effectiveCompanionId =
        (companionNpcId != null && npcs.any((n) => n.id == companionNpcId))
        ? companionNpcId
        : null;

    ({double x, double y})? explicitSpotFor(TownNpc npc) {
      final guest = roomPlayGuestById[npc.id];
      if (guest != null) {
        if (guest.location == 'holding_door') {
          final doorSpot = layout.spots['abuela_door_spot'];
          if (doorSpot != null) return doorSpot;
        }
        if (guest.spotId != null && layout.spots[guest.spotId!] != null) {
          return layout.spots[guest.spotId!];
        }
      }
      return layout.spots['${npc.id}_spot'] ??
          (npc.id == effectiveCompanionId
              ? layout.spots['companion_spot']
              : null) ??
          layout.spots[npc.id] ??
          layout.spots['npc_${npc.id}'] ??
          layout.spots[npc.role] ??
          (npc.role == 'clerk' ? layout.spots['clerk'] : null);
    }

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

    final placedActors = <({double x, double y})>[
      (x: clampedPlayer.x, y: clampedPlayer.y),
    ];
    final placedHitRects = <TownPicRect>[];
    final actors3d =
        <
          ({
            Sprite sprite,
            double lx,
            double ly,
            double sx,
            double sy,
            double d,
            double shadowR,
          })
        >[];
    if (bake3d != null) {
      final p3d = bake3d.projectFloor(clampedPlayer.x, clampedPlayer.y);
      actors3d.add((
        sprite: playerRoomSprite,
        lx: clampedPlayer.x,
        ly: clampedPlayer.y,
        sx: p3d.x,
        sy: p3d.y + effectiveSlumpOffsetY,
        d: p3d.d,
        shadowR: 0.45,
      ));
    }

    // Carried item in kid's hands (3D & 2D).
    final heldThingId = roomPlaySnapshot?.heldThingId;
    final heldThingState = heldThingId != null
        ? roomPlaySnapshot?.things[heldThingId]
        : null;
    if (heldThingState != null) {
      final rawHeld = TownRoomArt.buildPorchHeldThingSprite(
        itemId: heldThingState.itemId,
        poursLeft: heldThingState.poursLeft,
        maxPours: heldThingState.maxPours,
        liquidId: heldThingState.liquidId,
      );
      if (bake3d != null) {
        final scaledHeld = TownRoomFx.lit(
          TownRoomFx.scaleNearest(rawHeld, 3),
          light,
        );
        final p3d = bake3d.projectFloor(clampedPlayer.x, clampedPlayer.y);
        final handSide =
            (playerDir8 == CharacterDirection8.left ||
                playerDir8 == CharacterDirection8.frontLeft ||
                playerDirection == CreatorDirection.left)
            ? -1.0
            : 1.0;
        actors3d.add((
          sprite: scaledHeld,
          lx: clampedPlayer.x,
          ly: clampedPlayer.y,
          sx: p3d.x + handSide * playerRoomSprite.w * 0.34,
          sy: p3d.y + effectiveSlumpOffsetY - playerRoomSprite.h * 0.28,
          d: p3d.d + 0.04,
          shadowR: 0.0,
        ));
      } else {
        final litHeld = TownRoomFx.lit(rawHeld, light);
        final handSide = playerDirection == CreatorDirection.left ? -1.0 : 1.0;
        actors.add(
          TownSpriteActor(
            id: 'player_held_thing',
            sprite: litHeld,
            x: clampedPlayer.x + handSide * 8.0,
            y: clampedPlayer.y + slumpOffsetY - playerRoomSprite.h * 0.28,
          ),
        );
      }
    }

    TownPicRect hitRectFor(double cx, double cy, double w, double h) => (
      x: TownRoomArt.clampDouble(cx - w / 2, 0.0, pictureW - w),
      y: TownRoomArt.clampDouble(cy - (h - 2), 0.0, pictureH - h),
      w: w,
      h: h,
    );

    bool rectsOverlap(TownPicRect a, TownPicRect b) =>
        a.x < b.x + b.w &&
        a.x + a.w > b.x &&
        a.y < b.y + b.h &&
        a.y + a.h > b.y;

    bool isSpotSeparated(double cx, double cy, double w, double h) {
      for (final other in placedActors) {
        final dx = cx - other.x;
        final dy = cy - other.y;
        if (dx * dx + dy * dy < 28.0 * 28.0) return false;
        if (dy.abs() < 18.0 && dx.abs() < 34.0) return false;
      }
      final candPos = bake3d?.projectFloor(cx, cy);
      final candRect = hitRectFor(candPos?.x ?? cx, candPos?.y ?? cy, w, h);
      for (final r in placedHitRects) {
        if (rectsOverlap(candRect, r)) return false;
      }
      return true;
    }

    const candidateOffsets = <(double, double)>[
      (38, 0),
      (-38, 0),
      (46, 0),
      (-46, 0),
      (38, 22),
      (-38, 22),
      (38, -22),
      (-38, -22),
      (0, 30),
      (0, -30),
      (56, 0),
      (-56, 0),
      (44, 32),
      (-44, 32),
      (44, -32),
      (-44, -32),
      (70, 0),
      (-70, 0),
      (0, 44),
      (0, -44),
    ];

    for (final npc in npcs) {
      final isCompanion = npc.id == effectiveCompanionId;
      final explicitSpot = explicitSpotFor(npc);
      final ({double x, double y}) initialSpot;
      if (isCompanion && companionPosition != null) {
        initialSpot = runtime.clampToWalkable(
          companionPosition.x,
          companionPosition.y,
        );
      } else if (explicitSpot != null) {
        initialSpot = explicitSpot;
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

      final npcFrameIdx = isCompanion && companionPose == TownNpcPose.walk
          ? (animTick ~/ 2) % 6
          : (animTick ~/ 5) % 2;
      final bodyId = npc.appearance.bodyId;
      final animalSpriteId = (npc.spriteId != null && npc.spriteId!.isNotEmpty)
          ? npc.spriteId!
          : (bodyId.startsWith('ani_') ? bodyId : null);
      Sprite npcSprite;
      var hop = 0.0;
      if (animalSpriteId != null) {
        if (world != null && world!.contains(animalSpriteId)) {
          final size = TownPropCatalog.sizeOf(animalSpriteId);
          npcSprite = world!.sprite(
            animalSpriteId,
            height: size.height,
            width: size.width,
          )!;
        } else {
          npcSprite = _buildAnimalPlaceholderSprite();
        }
        hop = (animTick % 12) < 2 ? (bake3d != null ? -3.0 : -1.0) : 0.0;
      } else if (useAngled3d) {
        final playerW = bake3d.floorSpace.toWorld(
          clampedPlayer.x,
          clampedPlayer.y,
        );
        final npcW = bake3d.floorSpace.toWorld(initialSpot.x, initialSpot.y);
        final npcWorldYaw = isCompanion
            ? (companionWorldYaw ??
                  math.atan2(playerW.y - npcW.y, playerW.x - npcW.x))
            : (npcWorldYaws[npc.id] ??
                  (roomPlayGuestById.containsKey(npc.id)
                      ? math.atan2(playerW.y - npcW.y, playerW.x - npcW.x)
                      : (math.pi / 2)));
        final npcDir8 = CharacterDirection8.fromWorldYaw(
          characterFacingYaw: npcWorldYaw,
          cameraCornerYaw: corner.yaw,
        );
        npcSprite = TownRoomArt.composeNpcSprite8(
          spritePack: angledSpritePack,
          appearance: npc.appearance,
          frameIndex: npcFrameIdx,
          direction: npcDir8,
          pose: isCompanion ? companionPose : TownNpcPose.idle,
          warmReaction: isCompanion && companionWarmReaction,
        );
        npcSprite = TownRoomFx.cropAndSmoothScale(
          npcSprite,
          'n3d|${npc.id}|${npcDir8.id}|${isCompanion ? companionPose.name : 'i'}|$npcFrameIdx|${companionWarmReaction ? 1 : 0}',
          factor: TownRoomFx.isKidBody(bodyId) ? 1.02 : 1.32,
        );
      } else {
        npcSprite = TownRoomArt.composeNpcSprite(
          spritePack: spritePack,
          appearance: npc.appearance,
          frameIndex: npcFrameIdx,
          direction: isCompanion ? companionDirection : CreatorDirection.front,
          pose: isCompanion ? companionPose : TownNpcPose.idle,
          warmReaction: isCompanion && companionWarmReaction,
        );
        if (TownRoomFx.isKidBody(bodyId)) {
          npcSprite = TownRoomFx.kidSprite(
            npcSprite,
            'n|${npc.id}|${isCompanion ? companionDirection.id : 'f'}|${isCompanion ? companionPose.name : 'i'}|$npcFrameIdx|${companionWarmReaction ? 1 : 0}',
          );
        }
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
      } else if (bake3d != null) {
        hitW = math.min(
          pictureW.toDouble(),
          math.max(useAngled3d ? 96.0 : 48.0, npcSprite.w.toDouble()),
        );
        hitH = math.min(
          pictureH.toDouble(),
          math.max(useAngled3d ? 138.0 : 64.0, npcSprite.h.toDouble()),
        );
      } else {
        hitW = math.min(36.0, layout.sizeW.toDouble());
        hitH = math.min(58.0, layout.sizeH.toDouble());
      }

      final isCounterClerk =
          npc.role == 'grocer' ||
          npc.role == 'clerk' ||
          npc.id == 'colmado_clerk';
      var spot = initialSpot;
      if (!isCounterClerk && !isSpotSeparated(spot.x, spot.y, hitW, hitH)) {
        ({double x, double y})? bestSpot;
        var bestDistSq = double.infinity;
        for (final offset in candidateOffsets) {
          final cand = runtime.clampToWalkable(
            initialSpot.x + offset.$1,
            initialSpot.y + offset.$2,
          );
          if (!isSpotSeparated(cand.x, cand.y, hitW, hitH)) continue;
          final dx = cand.x - initialSpot.x;
          final dy = cand.y - initialSpot.y;
          final distSq = dx * dx + dy * dy;
          if (distSq < bestDistSq) {
            bestDistSq = distSq;
            bestSpot = cand;
          }
        }
        if (bestSpot != null) {
          spot = bestSpot;
        }
      }

      npcSprite = TownRoomFx.lit(npcSprite, light);
      if (bake3d != null) {
        final np = bake3d.projectFloor(spot.x, spot.y);
        npcDrawnOut?[npc.id] = (sprite: npcSprite, x: np.x, y: np.y + hop);
        final hitRect = hitRectFor(np.x, np.y, hitW, hitH);
        placedActors.add(spot);
        placedHitRects.add(hitRect);
        npcHitRects[npc.id] = hitRect;
        primaryNpcRect ??= hitRect;
        actors3d.add((
          sprite: npcSprite,
          lx: spot.x,
          ly: spot.y,
          sx: np.x,
          sy: np.y + hop,
          d: np.d,
          shadowR: animalSpriteId != null ? 0.14 : 0.42,
        ));
      } else {
        npcDrawnOut?[npc.id] = (sprite: npcSprite, x: spot.x, y: spot.y + hop);
        actors.add(
          TownSpriteActor(
            id: 'npc_${npc.id}',
            sprite: npcSprite,
            x: spot.x,
            y: spot.y + hop,
            shadow: shadowAt(
              spot.x,
              spot.y,
              animalSpriteId != null ? 0.3 : 0.42,
            ),
          ),
        );
        final hitRect = hitRectFor(spot.x, spot.y, hitW, hitH);
        placedActors.add(spot);
        placedHitRects.add(hitRect);
        npcHitRects[npc.id] = hitRect;
        primaryNpcRect ??= hitRect;
      }
    }

    // Window guest (e.g., Abuela behind the open colonial window).
    Sprite? windowGuestSprite;
    if (bake3d != null &&
        scene3d is TownFront3dScene &&
        roomPlaySnapshot != null) {
      final abuelaGuest = roomPlaySnapshot.guests['abuela'];
      final shuttersOpen =
          roomPlaySnapshot.fixtures['porch_shutters']?.state == 'open';
      final abuelaNpc = pack.npcs['abuela'];
      if (abuelaGuest != null &&
          abuelaGuest.visible &&
          abuelaGuest.location == 'at_window' &&
          shuttersOpen &&
          abuelaNpc != null) {
        final rawWindowNpc = useAngled3d
            ? TownRoomArt.composeNpcSprite8(
                spritePack: angledSpritePack,
                appearance: abuelaNpc.appearance,
                frameIndex: (animTick ~/ 5) % 2,
                direction: CharacterDirection8.fromWorldYaw(
                  characterFacingYaw: math.pi / 2,
                  cameraCornerYaw: corner.yaw,
                ),
                pose: TownNpcPose.idle,
              )
            : TownRoomArt.composeNpcSprite(
                spritePack: spritePack,
                appearance: abuelaNpc.appearance,
                frameIndex: (animTick ~/ 5) % 2,
                direction: CreatorDirection.front,
                pose: TownNpcPose.idle,
              );
        final croppedWindowNpc = TownRoomFx.cropAndSmoothScale(
          rawWindowNpc,
          'win|abuela|${corner.name}|${(animTick ~/ 5) % 2}',
          factor: 1.0,
        );
        windowGuestSprite = TownRoomFx.lit(croppedWindowNpc, light);
        final winRect = (scene3d as TownFront3dScene).windowOpeningScreenRect(
          bake3d,
        );
        if (winRect != null) {
          npcHitRects['abuela'] = winRect;
          npcDrawnOut?['abuela'] = (
            sprite: windowGuestSprite,
            x: winRect.x + winRect.w * 0.5,
            y: winRect.y + winRect.h,
          );
        }
      }
    }

    final showMamaMusicNote =
        (roomPlaySnapshot?.mama.mode == TownMamaMode.busy &&
            roomPlaySnapshot!.mama.showsMusicNote) &&
        effectiveCompanionId != null;
    final companionHitRect = effectiveCompanionId != null
        ? npcHitRects[effectiveCompanionId]
        : null;

    if (bake3d != null) {
      _render3dFrame(
        bake: bake3d,
        display: display,
        frame: frame,
        cam: cam,
        activeFlags: effectiveFlags,
        animTick: animTick,
        actors3d: actors3d,
        clampedPlayer: clampedPlayer,
        playerRoomSprite: playerRoomSprite,
        slumpOffsetY: effectiveSlumpOffsetY,
        topNeed: topNeed,
        isKidBody: TownRoomFx.isKidBody(snapshot.appearance.bodyId),
        lockedTouchAreaIds: lockedTouchAreaIds,
        listeningOptionItemIds: listeningOptionItemIds,
        guidedTargetItemId: guidedTargetItemId,
        guidedDoorwayId: guidedDoorwayId,
        heldCorrectionItemId: heldCorrectionItemId,
        primaryNpcRect: primaryNpcRect,
        highlightTouchAreaId: highlightTouchAreaId,
        sparkleTicks: sparkleTicks,
        npcHitRects: npcHitRects,
        windowGuestSprite: windowGuestSprite,
        musicNoteRect: showMamaMusicNote ? companionHitRect : null,
      );
      return npcHitRects;
    }

    // 2a. The baked room's foreground pieces, the things only a flag shows, the need cues and the room's life.
    final pre = <void Function()>[];
    final post = <void Function()>[];
    for (final c in blk!.cuts) {
      actors.add(
        TownSpriteActor(
          id: 'cut',
          sprite: c.sprite,
          x: c.x.toDouble(),
          y: c.baseY,
          anchorX: 0,
          anchorY: (c.baseY - c.y).round(),
        ),
      );
    }
    _addRoomLife(
      actors: actors,
      pre: pre,
      post: post,
      engine: engine,
      light: light,
      chevrons: blk.chevrons,
      activeFlags: activeFlags,
      animTick: animTick,
      shadowAt: shadowAt,
      guidedDoorwayId: guidedDoorwayId,
    );

    if (isHomeBuilding && world != null) {
      for (final entry in placedItemRects.entries) {
        if (!activeFlags.contains(
          TownVisualFlags.homeItemPlacedFlag(entry.key),
        )) {
          continue;
        }
        final standing = plan.itemFor(entry.key);
        if (standing != null) {
          // already in the room: not a second copy, a warm rim says it is yours now
          final it = standing;
          post.add(() => _rimOf(engine, it, TownRoomArt.amberSoft));
          continue;
        }
        final item = pack.items[entry.key];
        final art = TownItemArt.choose(
          entry.key,
          has: world!.contains,
          tags: item?.tags ?? const {},
        );
        Sprite? ps;
        if (art.kind == TownItemArtKind.meshy) {
          final sz = TownPropCatalog.sizeOf(art.spriteId!);
          ps = world!.sprite(art.spriteId!, height: sz.height, width: sz.width);
        } else if (art.kind == TownItemArtKind.drawn) {
          ps = art.drawn;
        }
        if (ps == null) {
          final kind = TownRoomArt.classifyProp(
            id: entry.key,
            itemId: entry.key,
            item: item,
          ).name;
          final sid = TownItemSprites.forKindName(kind);
          if (sid != null && world!.contains(sid)) {
            final sz = TownPropCatalog.sizeOf(sid);
            ps = world!.sprite(sid, height: sz.height, width: sz.width);
          }
        }
        if (ps == null) continue;
        final r = entry.value;
        actors.add(
          TownSpriteActor(
            id: 'placed_${entry.key}',
            sprite: TownRoomFx.lit(ps, light),
            x: r.x + r.w / 2,
            y: r.y + r.h,
            shadow: shadowAt(r.x + r.w / 2, r.y + r.h, 0.3),
          ),
        );
      }
    }
    if (activeFlags.contains(TownVisualFlags.needLonely)) {
      post.add(() => TownRoomFx.dim(engine, .72, .76, .88));
    }

    // 2b. Subtle locked dim brackets over A2+ touch areas in A1.
    if (lockedTouchAreaIds.isNotEmpty) {
      for (final ta in layout.touchAreas) {
        if (!lockedTouchAreaIds.contains(ta.id)) continue;
        feedback.add(
          TownSpriteActor(
            id: 'locked_area_${ta.id}',
            sprite: TownRoomArt.buildHighlightBracketSprite(
              ta.w.round() + 2,
              ta.h.round() + 2,
              color: TownRoomArt.creamShade,
            ),
            x: ta.x - 1,
            y: ta.y - 1,
            anchorX: 0,
            anchorY: 0,
            alpha: 165,
          ),
        );
      }
    }

    // 3. Listening prompt option highlight brackets.
    if (listeningOptionItemIds.isNotEmpty) {
      for (final itemId in listeningOptionItemIds) {
        final rect = _rectForItemOrTouchArea(itemId);
        if (rect == null) continue;
        final color = (animTick & 2) == 0
            ? TownRoomArt.skyHighlight
            : TownRoomArt.amberSoft;
        post.add(() => _rimFor(engine, itemId, rect, color));
      }
    }

    // 3b. Active A1 teacher target item rim, bouncing pip, & guided doorway
    // bracket + floor arrow.
    if (guidedTargetItemId != null &&
        !listeningOptionItemIds.contains(guidedTargetItemId)) {
      final rect = _rectForItemOrTouchArea(guidedTargetItemId);
      if (rect != null) {
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        post.add(() => _rimFor(engine, guidedTargetItemId, rect, color));
        final bounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4];
        final pip = Buf(7, 5);
        pip.rect(2, 0, 3, 2, TownRoomArt.amberSoft);
        pip.rect(1, 2, 5, 1, color);
        pip.rect(2, 3, 3, 1, color);
        pip.px(3, 4, TownRoomArt.outline);
        feedback.add(
          TownSpriteActor(
            id: 'guided_prop_arrow_$guidedTargetItemId',
            sprite: pip.done(),
            x: TownRoomArt.clampDouble(
              rect.x + rect.w / 2 - 3.5,
              1.0,
              math.max(1.0, layout.sizeW - 8.0),
            ),
            y: TownRoomArt.clampDouble(
              rect.y - 7.0 + bounce,
              1.0,
              math.max(1.0, layout.sizeH - 6.0),
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }
    if (guidedDoorwayId != null) {
      TownPicRect? doorRect;
      for (final d in doorways) {
        if (d.id == guidedDoorwayId) {
          doorRect = (
            x: d.x.toDouble(),
            y: d.y.toDouble(),
            w: d.w.toDouble(),
            h: d.h.toDouble(),
          );
          break;
        }
      }
      if (doorRect == null) {
        for (final d in layout.doorways) {
          if (d.id == guidedDoorwayId) {
            doorRect = (x: d.x, y: d.y, w: d.w, h: d.h);
            break;
          }
        }
      }
      if (doorRect != null) {
        final bw = math.max(8, doorRect.w.round() + 2);
        final bh = math.max(8, doorRect.h.round() + 2);
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        feedback.add(
          TownSpriteActor(
            id: 'guided_doorway_$guidedDoorwayId',
            sprite: TownRoomArt.buildHighlightBracketSprite(
              bw,
              bh,
              color: color,
            ),
            x: TownRoomArt.clampDouble(
              doorRect.x - 1,
              0.0,
              math.max(0.0, layout.sizeW - bw.toDouble()),
            ),
            y: TownRoomArt.clampDouble(
              doorRect.y - 1,
              0.0,
              math.max(0.0, layout.sizeH - bh.toDouble()),
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
        final arrowBounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4];
        final arrow = Buf(9, 6);
        arrow.px(4, 0, color);
        arrow.rect(3, 1, 3, 1, TownRoomArt.amberSoft);
        arrow.rect(2, 2, 5, 1, color);
        arrow.rect(3, 3, 3, 2, color);
        arrow.rect(3, 5, 3, 1, TownRoomArt.outline);
        final arrowY = doorRect.y + doorRect.h + 2.0 <= layout.sizeH - 7.0
            ? doorRect.y + doorRect.h + 2.0 + arrowBounce
            : math.max(2.0, doorRect.y - 8.0 + arrowBounce);
        feedback.add(
          TownSpriteActor(
            id: 'guided_doorway_arrow_$guidedDoorwayId',
            sprite: arrow.done(),
            x: TownRoomArt.clampDouble(
              doorRect.x + doorRect.w / 2 - 4.5,
              1.0,
              math.max(1.0, layout.sizeW - 10.0),
            ),
            y: TownRoomArt.clampDouble(
              arrowY,
              1.0,
              math.max(1.0, layout.sizeH - 7.0),
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }

    // 4. Listening wrong-tap correction: highlight target item + NPC holds it.
    if (heldCorrectionItemId != null) {
      final targetRect = _rectForItemOrTouchArea(heldCorrectionItemId);
      if (targetRect != null) {
        post.add(
          () => _rimFor(
            engine,
            heldCorrectionItemId,
            targetRect,
            TownRoomArt.amber,
          ),
        );
      }
      final heldSprite = itemSprites[heldCorrectionItemId];
      if (heldSprite != null) {
        final hx = primaryNpcRect != null
            ? primaryNpcRect.x + primaryNpcRect.w + 2
            : layout.sizeW * 0.56;
        final hy = primaryNpcRect != null
            ? primaryNpcRect.y + 18
            : layout.sizeH * 0.42;
        feedback.add(
          TownSpriteActor(
            id: 'held_correction_badge',
            sprite: TownRoomArt.buildHeldItemBadgeSprite(heldSprite),
            x: TownRoomArt.clampDouble(hx, 4.0, layout.sizeW - 26.0),
            y: TownRoomArt.clampDouble(hy, 4.0, layout.sizeH - 26.0),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }

    // 5. Speaking wrongValidItem placed on counter.
    if (counterPlacedItemId != null) {
      final counterSprite = itemSprites[counterPlacedItemId];
      if (counterSprite != null) {
        final counterSpot =
            layout.spots['counter'] ??
            (x: layout.sizeW * 0.5, y: layout.sizeH * 0.55);
        feedback.add(
          TownSpriteActor(
            id: 'counter_placed_item',
            sprite: TownRoomArt.buildHeldItemBadgeSprite(counterSprite),
            x: TownRoomArt.clampDouble(
              counterSpot.x - 11,
              4.0,
              layout.sizeW - 26.0,
            ),
            y: TownRoomArt.clampDouble(
              counterSpot.y - 20,
              4.0,
              layout.sizeH - 26.0,
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }

    // 6. Free-tap sparkle & bounce reaction.
    if (highlightTouchAreaId != null && sparkleTicks > 0) {
      final rect =
          _rectForTouchAreaId(highlightTouchAreaId) ??
          _rectForItemOrTouchArea(highlightTouchAreaId);
      if (rect != null) {
        final sparkleW = rect.w.round() + 8;
        final sparkleH = rect.h.round() + 8;
        feedback.add(
          TownSpriteActor(
            id: 'free_tap_sparkle',
            sprite: TownRoomArt.buildSparkleBurstSprite(
              sparkleW,
              sparkleH,
              animTick: animTick,
            ),
            x: TownRoomArt.clampDouble(
              rect.x - 4,
              0.0,
              (layout.sizeW - sparkleW).toDouble(),
            ),
            y: TownRoomArt.clampDouble(
              rect.y - 4,
              0.0,
              (layout.sizeH - sparkleH).toDouble(),
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }

    // 7. Animated active home item pulse (e.g., spinning fan / radio notes).
    if (isHomeBuilding) {
      for (final activeId in activeHomeItemToggles) {
        final rect = placedItemRects[activeId];
        if (rect == null) continue;
        final pulseOffset = (animTick % 4) < 2 ? 0 : -2;
        feedback.add(
          TownSpriteActor(
            id: 'active_anim_$activeId',
            sprite: TownRoomArt.buildSparkleBurstSprite(
              16,
              16,
              animTick: animTick + 1,
            ),
            x: TownRoomArt.clampDouble(
              rect.x + rect.w / 2 - 8,
              0.0,
              layout.sizeW - 16.0,
            ),
            y: TownRoomArt.clampDouble(
              rect.y - 12 + pulseOffset,
              0.0,
              layout.sizeH - 16.0,
            ),
            anchorX: 0,
            anchorY: 0,
          ),
        );
      }
    }

    if (showMamaMusicNote && companionHitRect != null) {
      final bob = (animTick % 6) < 3 ? -1.0 : 0.0;
      feedback.add(
        TownSpriteActor(
          id: 'mama_busy_music_note',
          sprite: TownRoomArt.buildMusicNoteSprite(),
          x: companionHitRect.x + companionHitRect.w * 0.72,
          y: math.max(12.0, companionHitRect.y - 2.0 + bob),
        ),
      );
    }

    blk.baked.restoreInto(engine);
    for (final f in pre) {
      f();
    }
    for (final a in actors) {
      final sh = a.shadow;
      if (sh != null) engine.castShadow(sh.x, sh.y, sh.z, sh.r);
    }
    engine.applyShadows(engine.groundZ);
    for (final a in _stableByY(actors)) {
      final sprite = a.sprite;
      final left = (a.x + 0.5).floor() - (a.anchorX ?? (sprite.w >> 1));
      final top = (a.y + 0.5).floor() - (a.anchorY ?? sprite.h);
      TownRoomFx.blit(
        engine,
        sprite,
        left,
        top,
        alpha: a.alpha,
        flipX: a.flipX,
      );
    }
    for (final a in _stableByY(feedback)) {
      TownRoomFx.blit(
        engine,
        a.sprite,
        (a.x + 0.5).floor() - (a.anchorX ?? (a.sprite.w >> 1)),
        (a.y + 0.5).floor() - (a.anchorY ?? a.sprite.h),
        alpha: a.alpha,
        flipX: a.flipX,
      );
    }
    for (final f in post) {
      f();
    }
    copyViewToDisplay(engine, display, cam, frameW: frame.w, frameH: frame.h);

    return npcHitRects;
  }

  void _render3dFrame({
    required Town3dCornerBake bake,
    required Uint32List display,
    required StoryFrame frame,
    required List<num> cam,
    required Set<String> activeFlags,
    required int animTick,
    required List<
      ({
        Sprite sprite,
        double lx,
        double ly,
        double sx,
        double sy,
        double d,
        double shadowR,
      })
    >
    actors3d,
    required TownPoint clampedPlayer,
    required Sprite playerRoomSprite,
    required int slumpOffsetY,
    required NeedArea? topNeed,
    required bool isKidBody,
    required Set<String> lockedTouchAreaIds,
    required List<String> listeningOptionItemIds,
    required String? guidedTargetItemId,
    required String? guidedDoorwayId,
    required String? heldCorrectionItemId,
    required TownPicRect? primaryNpcRect,
    required String? highlightTouchAreaId,
    required int sparkleTicks,
    Map<String, TownPicRect> npcHitRects = const {},
    Sprite? windowGuestSprite,
    TownPicRect? musicNoteRect,
  }) {
    final e3d = bake.engine;
    bake.baked.restoreInto(e3d);

    final frontScene = scene3d is TownFront3dScene
        ? scene3d as TownFront3dScene
        : null;
    frontScene?.setWindowGuestSprite(windowGuestSprite);
    scene3d!.drawDynamicPreActors(e3d, bake, activeFlags, animTick);
    frontScene?.setWindowGuestSprite(null);

    for (final a in actors3d) {
      if (a.shadowR <= 0.0) continue;
      final w = bake.floorSpace.toWorld(a.lx, a.ly);
      e3d.castShadow(w.x, w.y, 0.0, a.shadowR);
    }
    e3d.applyShadows(e3d.groundZ);

    // Sort back-to-front by projected depth (ascending d) with index stability.
    final sorted =
        [for (var i = 0; i < actors3d.length; i++) (idx: i, actor: actors3d[i])]
          ..sort((a, b) {
            final cmp = a.actor.d.compareTo(b.actor.d);
            return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
          });
    for (final item in sorted) {
      final a = item.actor;
      TownRoom3dRenderer.blitDepthTested(e3d, a.sprite, a.sx, a.sy, a.d);
    }

    scene3d!.drawDynamicPostActors(e3d, bake, activeFlags, animTick);

    if (activeFlags.contains(TownVisualFlags.needLonely)) {
      for (var i = 0; i < e3d.pix.length; i++) {
        if (e3d.zb[i] <= -50.0) continue;
        final c = e3d.pix[i];
        e3d.pix[i] = e3d.rgb(
          (c & 255) * 0.72,
          ((c >> 8) & 255) * 0.76,
          ((c >> 16) & 255) * 0.88,
        );
      }
    }

    TownPicRect? rect3d(String key) {
      final mapped = switch (key) {
        'porch_door' => 'ta_fh_front_door',
        'porch_shutters' => 'ta_fh_front_window',
        'porch_water_bottle' => 'ta_fh_front_water',
        'porch_water_glass' => 'ta_fh_front_drinking_glass',
        'porch_mama_juice' => 'ta_fh_front_juice',
        'porch_chair_kid' => 'ta_fh_front_chair',
        _ => key,
      };
      return bake.touchRects[mapped] ??
          bake.itemRects[mapped] ??
          bake.doorwayRects[mapped] ??
          npcHitRects[mapped];
    }

    void blitFeedback(Sprite s, double x, double y, {int alpha = 255}) {
      TownRoomFx.blit(
        e3d,
        s,
        (x + 0.5).floor(),
        (y + 0.5).floor(),
        alpha: alpha,
      );
    }

    if (musicNoteRect != null) {
      final noteSprite = TownRoomFx.scaleNearest(
        TownRoomArt.buildMusicNoteSprite(),
        3,
      );
      final bob = animTick == 0 ? 0.0 : ((animTick ~/ 3) % 2 == 0 ? -3.0 : 0.0);
      blitFeedback(
        noteSprite,
        TownRoomArt.clampDouble(
          musicNoteRect.x + musicNoteRect.w * 0.65,
          3.0,
          pictureW - noteSprite.w - 3.0,
        ),
        TownRoomArt.clampDouble(
          musicNoteRect.y - noteSprite.h + 6.0 + bob,
          3.0,
          pictureH - noteSprite.h - 3.0,
        ),
      );
    }

    if (topNeed != null) {
      final rawIcon = needSprites[topNeed];
      if (rawIcon != null) {
        final iconSprite = TownRoomFx.scaleNearest(rawIcon, 3);
        final playerProj = bake.projectFloor(clampedPlayer.x, clampedPlayer.y);
        final lift = playerRoomSprite.h + 9;
        blitFeedback(
          iconSprite,
          playerProj.x - (iconSprite.w >> 1),
          playerProj.y - lift + slumpOffsetY - iconSprite.h,
        );
      }
    }

    if (lockedTouchAreaIds.isNotEmpty) {
      for (final taId in lockedTouchAreaIds) {
        final r = bake.touchRects[taId];
        if (r == null) continue;
        final bracket = TownRoomArt.buildHighlightBracketSprite(
          r.w.round() + 6,
          r.h.round() + 6,
          color: TownRoomArt.creamShade,
          scale: 3,
        );
        blitFeedback(bracket, r.x - 3, r.y - 3, alpha: 165);
      }
    }

    if (listeningOptionItemIds.isNotEmpty) {
      final color = (animTick & 2) == 0
          ? TownRoomArt.skyHighlight
          : TownRoomArt.amberSoft;
      for (final itemId in listeningOptionItemIds) {
        final r = rect3d(itemId);
        if (r == null) continue;
        TownRoomFx.rectRim(e3d, r.x, r.y, r.w, r.h, color, thickness: 3);
      }
    }

    if (guidedTargetItemId != null &&
        !listeningOptionItemIds.contains(guidedTargetItemId)) {
      final r = rect3d(guidedTargetItemId);
      if (r != null) {
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        TownRoomFx.rectRim(e3d, r.x, r.y, r.w, r.h, color, thickness: 3);
        final bounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
        final pip = TownRoomFx.scaleNearest(_buildGuidedPipSprite(color), 3);
        blitFeedback(
          pip,
          TownRoomArt.clampDouble(
            r.x + r.w / 2 - pip.w / 2,
            3.0,
            pictureW - pip.w - 3.0,
          ),
          TownRoomArt.clampDouble(
            r.y - 21.0 + bounce,
            3.0,
            pictureH - pip.h - 3.0,
          ),
        );
      }
    }

    if (guidedDoorwayId != null) {
      final doorRect = bake.doorwayRects[guidedDoorwayId];
      if (doorRect != null) {
        final bw = math.max(24, doorRect.w.round() + 6);
        final bh = math.max(24, doorRect.h.round() + 6);
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        final bracket = TownRoomArt.buildHighlightBracketSprite(
          bw,
          bh,
          color: color,
          scale: 3,
        );
        blitFeedback(
          bracket,
          TownRoomArt.clampDouble(
            doorRect.x - 3,
            0.0,
            math.max(0.0, pictureW - bw.toDouble()),
          ),
          TownRoomArt.clampDouble(
            doorRect.y - 3,
            0.0,
            math.max(0.0, pictureH - bh.toDouble()),
          ),
        );
        final arrowBounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
        final arrow = TownRoomFx.scaleNearest(
          _buildGuidedArrowSprite(color),
          3,
        );
        final arrowY = doorRect.y + doorRect.h + 6.0 <= pictureH - arrow.h - 3.0
            ? doorRect.y + doorRect.h + 6.0 + arrowBounce
            : math.max(6.0, doorRect.y - arrow.h - 6.0 + arrowBounce);
        blitFeedback(
          arrow,
          TownRoomArt.clampDouble(
            doorRect.x + doorRect.w / 2 - arrow.w / 2,
            3.0,
            math.max(3.0, pictureW - arrow.w - 3.0),
          ),
          TownRoomArt.clampDouble(
            arrowY,
            3.0,
            math.max(3.0, pictureH - arrow.h - 3.0),
          ),
        );
        for (final d in layout.doorways) {
          if (d.id != guidedDoorwayId) continue;
          final tp = doorwayThresholdPoint(d);
          final tProj = bake.projectFloor(tp.x, tp.y);
          TownRoomFx.chevronPulse(e3d, tProj.x, tProj.y, 2, animTick, scale: 3);
          break;
        }
      }
    }

    if (heldCorrectionItemId != null) {
      final targetRect = rect3d(heldCorrectionItemId);
      if (targetRect != null) {
        TownRoomFx.rectRim(
          e3d,
          targetRect.x,
          targetRect.y,
          targetRect.w,
          targetRect.h,
          TownRoomArt.amber,
          thickness: 3,
        );
      }
      final heldSprite = itemSprites[heldCorrectionItemId];
      if (heldSprite != null) {
        final badge = TownRoomFx.scaleNearest(
          TownRoomArt.buildHeldItemBadgeSprite(heldSprite),
          3,
        );
        final hx = primaryNpcRect != null
            ? primaryNpcRect.x + primaryNpcRect.w + 6
            : pictureW * 0.56;
        final hy = primaryNpcRect != null
            ? primaryNpcRect.y + 54
            : pictureH * 0.42;
        blitFeedback(
          badge,
          TownRoomArt.clampDouble(hx, 12.0, pictureW - badge.w - 12.0),
          TownRoomArt.clampDouble(hy, 12.0, pictureH - badge.h - 12.0),
        );
      }
    }

    if (highlightTouchAreaId != null && sparkleTicks > 0) {
      final r = rect3d(highlightTouchAreaId);
      if (r != null) {
        final rawSparkle = TownRoomArt.buildSparkleBurstSprite(
          math.max(12, (r.w / 3).round() + 8),
          math.max(12, (r.h / 3).round() + 8),
          animTick: animTick,
        );
        final sparkle = TownRoomFx.scaleNearest(rawSparkle, 3);
        blitFeedback(
          sparkle,
          TownRoomArt.clampDouble(
            r.x - 12,
            0.0,
            math.max(0.0, (pictureW - sparkle.w).toDouble()),
          ),
          TownRoomArt.clampDouble(
            r.y - 12,
            0.0,
            math.max(0.0, (pictureH - sparkle.h).toDouble()),
          ),
        );
      }
    }

    if (cam[2] == frame.w && cam[3] == frame.h) {
      copyViewToDisplay(e3d, display, cam, frameW: frame.w, frameH: frame.h);
    } else {
      _copyBilinearToDisplay(
        e3d,
        display,
        cam,
        frameW: frame.w,
        frameH: frame.h,
      );
    }
  }

  static void _copyBilinearToDisplay(
    PpEngine e,
    Uint32List display,
    List<num> cam, {
    required int frameW,
    required int frameH,
  }) {
    final camX = cam[0].toDouble();
    final camY = cam[1].toDouble();
    final camW = cam[2].toDouble();
    final camH = cam[3].toDouble();
    final srcW = e.W;
    final srcH = e.H;
    final pix = e.pix;
    final scaleX = camW / frameW;
    final scaleY = camH / frameH;
    for (var dy = 0; dy < frameH; dy++) {
      final sy = (camY + (dy + 0.5) * scaleY - 0.5).clamp(
        0.0,
        (srcH - 1).toDouble(),
      );
      final y0 = sy.floor();
      final y1 = math.min(srcH - 1, y0 + 1);
      final fy = sy - y0;
      final invFy = 1.0 - fy;
      final row0 = y0 * srcW;
      final row1 = y1 * srcW;
      final dstRow = dy * frameW;
      for (var dx = 0; dx < frameW; dx++) {
        final sx = (camX + (dx + 0.5) * scaleX - 0.5).clamp(
          0.0,
          (srcW - 1).toDouble(),
        );
        final x0 = sx.floor();
        final x1 = math.min(srcW - 1, x0 + 1);
        final fx = sx - x0;
        final invFx = 1.0 - fx;

        final c00 = pix[row0 + x0];
        final c10 = pix[row0 + x1];
        final c01 = pix[row1 + x0];
        final c11 = pix[row1 + x1];

        final w00 = invFx * invFy;
        final w10 = fx * invFy;
        final w01 = invFx * fy;
        final w11 = fx * fy;

        final r =
            ((c00 & 0xFF) * w00 +
                    (c10 & 0xFF) * w10 +
                    (c01 & 0xFF) * w01 +
                    (c11 & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        final g =
            (((c00 >>> 8) & 0xFF) * w00 +
                    ((c10 >>> 8) & 0xFF) * w10 +
                    ((c01 >>> 8) & 0xFF) * w01 +
                    ((c11 >>> 8) & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        final b =
            (((c00 >>> 16) & 0xFF) * w00 +
                    ((c10 >>> 16) & 0xFF) * w10 +
                    ((c01 >>> 16) & 0xFF) * w01 +
                    ((c11 >>> 16) & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        display[dstRow + dx] =
            (0xFF000000 | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
  }

  static Sprite _buildGuidedPipSprite(int color) {
    final pip = Buf(7, 5);
    pip.rect(2, 0, 3, 2, TownRoomArt.amberSoft);
    pip.rect(1, 2, 5, 1, color);
    pip.rect(2, 3, 3, 1, color);
    pip.px(3, 4, TownRoomArt.outline);
    return pip.done();
  }

  static Sprite _buildGuidedArrowSprite(int color) {
    final arrow = Buf(9, 6);
    arrow.px(4, 0, color);
    arrow.rect(3, 1, 3, 1, TownRoomArt.amberSoft);
    arrow.rect(2, 2, 5, 1, color);
    arrow.rect(3, 3, 3, 2, color);
    arrow.rect(3, 5, 3, 1, TownRoomArt.outline);
    return arrow.done();
  }

  static List<TownSpriteActor> _stableByY(List<TownSpriteActor> actors) {
    final out = List<TownSpriteActor>.of(actors);
    for (var i = 1; i < out.length; i++) {
      final a = out[i];
      var j = i - 1;
      while (j >= 0 && out[j].y > a.y) {
        out[j + 1] = out[j];
        j--;
      }
      out[j + 1] = a;
    }
    return out;
  }

  String _appearanceKey(CharacterAppearance a) =>
      '${a.bodyId}|${a.skinToneId}|${a.hairId}|${a.hairColorId}|${a.primaryColorId}|${a.accentColorId}|${a.gearIds.join(',')}';

  /// A 1 px rim round what shows [key] (a touch area id or an item id): its sprite's outline, else its rectangle.
  void _rimFor(PpEngine engine, String key, TownPicRect rect, int color) {
    final it = plan.itemFor(key);
    if (it != null) {
      _rimOf(engine, it, color);
      return;
    }
    TownRoomFx.rectRim(engine, rect.x, rect.y, rect.w, rect.h, color);
  }

  /// The rim of a baked sprite: its outline at scale 1, its scaled rectangle otherwise.
  void _rimOf(PpEngine engine, TownBakeItem it, int color) {
    if (sx == 1 && sy == 1) {
      TownRoomFx.rim(engine, it.sprite, it.x, it.y, color);
      return;
    }
    final r = it.rect;
    TownRoomFx.rectRim(engine, r.x * sx, r.y * sy, r.w * sx, r.h * sy, color);
  }

  final Map<TownBakeItem, Sprite> _openFridges = {};

  TownPicRect? _rectForTouchAreaId(String touchAreaId) {
    for (final ta in layout.touchAreas) {
      if (ta.id == touchAreaId) {
        return (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
      }
    }
    return null;
  }

  TownPicRect? _rectForItemOrTouchArea(String itemId) {
    for (final ta in layout.touchAreas) {
      if (ta.itemId == itemId || ta.id == itemId) {
        return (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
      }
    }
    return placedItemRects[itemId];
  }

  static Sprite _buildAnimalPlaceholderSprite() {
    final b = Buf(16, 16);
    b.ell(8, 10, 5.5, 4, [TownRoomArt.mint, TownRoomArt.tealLight]);
    b.ell(6, 6, 2, 2, [TownRoomArt.cream]);
    b.ell(10, 6, 2, 2, [TownRoomArt.cream]);
    b.px(6, 6, TownRoomArt.outline);
    b.px(10, 6, TownRoomArt.outline);
    return b.outline(TownRoomArt.outline).done();
  }
}
