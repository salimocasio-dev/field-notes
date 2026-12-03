import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_room_baker.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_plan.dart';
import 'package:feature_town/src/rooms/town_room_specs.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_item_sprites.dart';
import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_walkable.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';

export 'package:feature_town/src/town_room_art.dart' show TownPicRect;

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

/// Whether a pixel of [f] that is drawn (opaque) lies within [pad] px of the picture point ([px], [py]).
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
  final List<({double x, double y, int dir})> chevrons;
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

  /// The doorways of the room in layout picture px (id, rectangle).
  final List<TownDoorway> doorways;
  final double sx, sy;
  final Map<TownTimeBlock, _BlockBake> _blocks = {};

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
    TownTimeBlock initialBlock = TownTimeBlock.morning,
  }) {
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
    );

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
    return TownRoomVisualBundle._(
      layout: effective,
      sourceLayout: layout,
      isHomeBuilding: isHomeBuilding,
      runtime: TownRoomRuntime(layout: effective),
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
      [for (final c in r.chevrons) (x: c.x * fx, y: c.y * fy, dir: c.dir)],
    );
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
    bool suppressBillsNeed = false,
    Set<String> lockedTouchAreaIds = const {},
    Map<String, TownDrawnFigure>? npcDrawnOut,
  }) {
    final actors = <TownSpriteActor>[];
    // feedback (need icon, brackets, badges, sparkle, pulse) is drawn after every world thing, never behind a cut-out
    final feedback = <TownSpriteActor>[];
    final npcHitRects = <String, TownPicRect>{};
    final blk = _blockFor(snapshot.timeBlock);
    final light = blk.light;
    ShadowCast shadowAt(double fx, double fy, double r) {
      final g = engine.unproject(fx, fy);
      return (x: g.x, y: g.y, z: 0.0, r: r);
    }

    // 1. Player sprite (48x64).
    final frameIndex = playerPose == CreatorPose.walk
        ? (animTick ~/ 2) % 6
        : (animTick ~/ 3) % 2;
    final composedPlayer = TownRoomArt.composeCharacter(
      spritePack: spritePack,
      appearance: snapshot.appearance,
      direction: playerDirection,
      pose: playerPose,
      frameIndex: frameIndex,
      out: playerSpriteOut,
    );

    final slumpOffsetY = switch (snapshot.slumpTier) {
      SlumpTier.none => 0,
      SlumpTier.mild => 2,
      SlumpTier.heavy => 4,
      SlumpTier.passedOut => 6,
    };

    var playerRoomSprite = TownRoomArt.applySlumpToSpriteCopy(
      composedPlayer,
      snapshot.slumpTier,
    );
    if (TownRoomFx.isKidBody(snapshot.appearance.bodyId)) {
      playerRoomSprite = TownRoomFx.kidSprite(
        playerRoomSprite,
        'p|${_appearanceKey(snapshot.appearance)}|${playerDirection.id}|${playerPose.id}|$frameIndex|${snapshot.slumpTier.name}',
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
        // just above the head: 54 px for a 60 px body, the figure's own height plus a gap for a child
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

    // 2. NPCs present in this building (plus travelling A1 companion if set).
    final buildingNpcs =
        pack.npcs.values
            .where((n) => n.homeBuildingId == snapshot.currentBuildingId)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    final companionNpc = companionNpcId != null
        ? pack.npcs[companionNpcId]
        : null;
    final npcs = companionNpc != null
        ? <TownNpc>[
            companionNpc,
            for (final n in buildingNpcs)
              if (n.id != companionNpc.id) n,
          ]
        : buildingNpcs;

    ({double x, double y})? explicitSpotFor(TownNpc npc) =>
        layout.spots['${npc.id}_spot'] ??
        (npc.id == companionNpcId ? layout.spots['companion_spot'] : null) ??
        layout.spots[npc.id] ??
        layout.spots['npc_${npc.id}'] ??
        layout.spots[npc.role] ??
        (npc.role == 'clerk' ? layout.spots['clerk'] : null);

    var fallbackCount = 0;
    for (final npc in npcs) {
      if (npc.id == companionNpcId && companionPosition != null) continue;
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

    for (final npc in npcs) {
      final isCompanion = npc.id == companionNpcId;
      final explicitSpot = explicitSpotFor(npc);
      final ({double x, double y}) spot;
      if (isCompanion && companionPosition != null) {
        spot = runtime.clampToWalkable(
          companionPosition.x,
          companionPosition.y,
        );
      } else if (explicitSpot != null) {
        spot = explicitSpot;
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
        spot = (x: fx, y: fallbackY);
      }

      final npcFrameIdx = isCompanion && companionPose == TownNpcPose.walk
          ? (animTick ~/ 2) % 6
          : (animTick ~/ 5) % 2;
      final bodyId = npc.appearance.bodyId;
      final animal =
          bodyId.startsWith('ani_') && (world?.contains(bodyId) ?? false);
      Sprite npcSprite;
      var hop = 0.0;
      if (animal) {
        final size = TownPropCatalog.sizeOf(bodyId);
        npcSprite = world!.sprite(
          bodyId,
          height: size.height,
          width: size.width,
        )!;
        hop = (animTick % 12) < 2 ? -1.0 : 0.0;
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
      npcSprite = TownRoomFx.lit(npcSprite, light);
      npcDrawnOut?[npc.id] = (sprite: npcSprite, x: spot.x, y: spot.y + hop);
      actors.add(
        TownSpriteActor(
          id: 'npc_${npc.id}',
          sprite: npcSprite,
          x: spot.x,
          y: spot.y + hop,
          shadow: shadowAt(spot.x, spot.y, animal ? 0.3 : 0.42),
        ),
      );
      final hitW = math.min(36.0, layout.sizeW.toDouble());
      final hitH = math.min(58.0, layout.sizeH.toDouble());
      final hitRect = (
        x: TownRoomArt.clampDouble(spot.x - hitW / 2, 0.0, layout.sizeW - hitW),
        y: TownRoomArt.clampDouble(
          spot.y - (hitH - 2),
          0.0,
          layout.sizeH - hitH,
        ),
        w: hitW,
        h: hitH,
      );
      npcHitRects[npc.id] = hitRect;
      primaryNpcRect ??= hitRect;
    }

    // 2a. The baked room's foreground pieces, the things only a flag shows, the need cues and the room's life.
    final pre = <void Function()>[];
    final post = <void Function()>[];
    for (final c in blk.cuts) {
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

  /// The rim of one baked sprite: its outline at the picture's scale of 1, its scaled rectangle otherwise.
  void _rimOf(PpEngine engine, TownBakeItem it, int color) {
    if (sx == 1 && sy == 1) {
      TownRoomFx.rim(engine, it.sprite, it.x, it.y, color);
      return;
    }
    final r = it.rect;
    TownRoomFx.rectRim(engine, r.x * sx, r.y * sy, r.w * sx, r.h * sy, color);
  }

  final Map<TownBakeItem, Sprite> _openFridges = {};

  /// Pools of light, steam, turning blades, notes, glints, the need cues and the doorway pulse.
  void _addRoomLife({
    required List<TownSpriteActor> actors,
    required List<void Function()> pre,
    required List<void Function()> post,
    required PpEngine engine,
    required TownLight light,
    required List<({double x, double y, int dir})> chevrons,
    required Set<String> activeFlags,
    required int animTick,
    required ShadowCast Function(double, double, double) shadowAt,
  }) {
    // What the learner can switch shows its state; what has no switch in this layout is decor and keeps going.
    // A switch is the layout's overlay for it (`fan`, or a `light` named for a lamp): on by that overlay's flag or by
    // the item's own active toggle.
    bool toggledOn(bool Function(String) looks) =>
        activeFlags.any((f) => f.startsWith('home_item_active_') && looks(f));
    TownOverlaySpec? switchOf(bool Function(TownOverlaySpec) is_) {
      for (final o in layout.dynamicOverlays) {
        if (is_(o)) return o;
      }
      return null;
    }

    bool fanOn() {
      final sw = switchOf((o) => o.kind == 'fan');
      if (sw == null) return true;
      return activeFlags.contains(sw.stateFlag) ||
          toggledOn((f) => f.contains('fan') || f.contains('cool'));
    }

    bool lampOn() {
      final sw = switchOf(
        (o) => o.kind == 'light' && o.stateFlag.contains('lamp'),
      );
      if (sw == null) {
        // no switch: a lamp that is lit at dusk and in the night, or when the learner's item toggle says so
        return activeFlags.contains(
              TownVisualFlags.timeBlockFlag(TownTimeBlock.evening),
            ) ||
            activeFlags.contains(
              TownVisualFlags.timeBlockFlag(TownTimeBlock.night),
            ) ||
            toggledOn((f) => f.contains('lamp') || f.contains('light'));
      }
      return activeFlags.contains(sw.stateFlag) ||
          toggledOn((f) => f.contains('lamp') || f.contains('light'));
    }

    bool radioOn() => activeFlags.any(
      (f) =>
          f.startsWith('home_item_active_') &&
          (f.contains('radio') || f.contains('music')),
    );
    bool bedOwned = false;
    for (final it in plan.flagged) {
      if (it.flag != null && activeFlags.contains(it.flag)) {
        actors.add(
          TownSpriteActor(
            id: 'flag_${it.flag}',
            sprite: TownRoomFx.lit(it.sprite, light),
            x: it.x * sx,
            y: it.y * sy + .5,
            shadow: it.surface == 0
                ? shadowAt(it.x * sx, it.y * sy, 0.3)
                : null,
          ),
        );
        if (it.flag == TownVisualFlags.needTired) bedOwned = true;
      }
    }
    for (final it in plan.items) {
      final r0 = it.rect;
      final r = (x: r0.x * sx, y: r0.y * sy, w: r0.w * sx, h: r0.h * sy);
      final ix = it.x * sx, iy = it.y * sy;
      switch (it.animation) {
        case 'lamp':
          if (lampOn()) {
            pre.add(
              () => TownRoomFx.pool(
                engine,
                ix,
                iy - it.sprite.h * sy * .4,
                46,
                const [255, 200, 120],
                strength: .9,
              ),
            );
          }
        case 'spin':
          // the blades turn while the fan is on; a fan with no switch in this room is decor and always turns
          post.add(
            () => TownRoomFx.fanBlades(
              engine,
              ix,
              r.y + r.h * .34,
              r.w * .3,
              fanOn() ? animTick : 0,
            ),
          );
        case 'steam':
          post.add(() => TownRoomFx.steam(engine, ix, r.y, animTick));
        case 'notes':
          if (radioOn()) {
            post.add(() => TownRoomFx.notes(engine, ix, r.y, animTick));
          }
        case 'fridge':
          if (activeFlags.contains(TownVisualFlags.needHungry)) {
            final open = _openFridges.putIfAbsent(
              it,
              () => TownRoomFx.openEmptyFridge(it.sprite),
            );
            actors.add(
              TownSpriteActor(
                id: 'fridge_open',
                sprite: TownRoomFx.lit(open, light),
                x: ix,
                y: iy + .5,
              ),
            );
          }
      }
      if (it.spriteId == 'ext_plaza_fountain') {
        post.add(
          () => TownRoomFx.glints(
            engine,
            r.x + r.w * .1,
            r.y + r.h * .3,
            r.w * .8,
            r.h * .5,
            animTick,
          ),
        );
      }
      if (it.spriteId == 'prop_bed' &&
          !bedOwned &&
          activeFlags.contains(TownVisualFlags.needTired) &&
          world != null) {
        final blanket = world!.sprite('prop_blanket_folded', width: 28);
        if (blanket != null) {
          actors.add(
            TownSpriteActor(
              id: 'bed_blanket',
              sprite: TownRoomFx.lit(blanket, light),
              x: ix,
              y: iy - 4,
            ),
          );
          final glint = TownRoomFx.moonGlint();
          final bob = (animTick % 10) < 5 ? 0.0 : -1.0;
          actors.add(
            TownSpriteActor(
              id: 'bed_moon',
              sprite: glint,
              x: ix + 10,
              y: iy - it.sprite.h * sy - 3 + bob,
            ),
          );
        }
      }
    }
    for (final c in chevrons) {
      post.add(
        () => TownRoomFx.chevronPulse(
          engine,
          c.x * sx,
          c.y * sy,
          c.dir,
          animTick,
        ),
      );
    }
  }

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
}
