import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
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

/// Pre-baked pixel-art room set, dynamic overlays, item sprites, and runtime
/// for rendering a [TownRoomLayout] at 14 fps via `coqui_pixel`.
class TownRoomVisualBundle {
  TownRoomVisualBundle._({
    required this.layout,
    required this.isHomeBuilding,
    required this.baked,
    required this.overlays,
    required this.runtime,
    required this.placedItemRects,
    required this.itemSprites,
    required this.needSprites,
  });

  final TownRoomLayout layout;
  final bool isHomeBuilding;
  final BakedSet baked;
  final DynamicOverlaySet overlays;
  final TownRoomRuntime runtime;
  final Map<String, TownPicRect> placedItemRects;
  final Map<String, Sprite> itemSprites;
  final Map<NeedArea, Sprite> needSprites;

  /// Builds the baked room, dynamic overlays, and item sprites for [layout].
  factory TownRoomVisualBundle.build({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
  }) {
    final engine = PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
    final wallH = TownRoomArt.clampInt(
      (layout.sizeH * 0.42).round(),
      48,
      layout.sizeH - 48,
    );
    final archetype = TownRoomArt.classifyArchetype(
      layout: layout,
      isHomeBuilding: isHomeBuilding,
      building: pack.layout.buildingById(layout.buildingId),
    );
    Uint32List? skyOnlyPix;
    if (archetype == TownRoomArchetype.plaza) {
      TownRoomArt.paintPlazaSky(engine: engine, skyH: wallH);
      skyOnlyPix = Uint32List.fromList(
        engine.pix.sublist(0, layout.sizeW * wallH),
      );
      TownRoomArt.paintPlazaArchitecture(
        engine: engine,
        layout: layout,
        skyH: wallH,
        paintSky: false,
      );
    } else {
      TownRoomArt.paintArchitecture(
        engine: engine,
        layout: layout,
        wallH: wallH,
        isShop: archetype == TownRoomArchetype.shop,
        isHomeBuilding: isHomeBuilding,
      );
    }

    final runtime = TownRoomRuntime(layout: layout);
    TownRoomArt.markGround(engine, runtime, wallH);

    // Draw props for every touch area inside its room rectangle.
    for (final area in layout.touchAreas) {
      final item = area.itemId != null ? pack.items[area.itemId!] : null;
      final kind = TownRoomArt.classifyProp(
        id: area.id,
        itemId: area.itemId,
        item: item,
      );
      TownRoomArt.drawPropIntoEngine(
        engine: engine,
        rect: (x: area.x, y: area.y, w: area.w, h: area.h),
        kind: kind,
        seedKey: area.itemId ?? area.id,
      );
    }

    Uint8List? plazaSkyMask;
    if (skyOnlyPix != null) {
      final w = layout.sizeW;
      final mask = Uint8List(w * wallH);
      for (var y = 0; y < wallH; y++) {
        final row = y * w;
        for (var x = 0; x < w; x++) {
          final idx = row + x;
          if (engine.pix[idx] != skyOnlyPix[idx]) continue;
          if (_isInsideProtectedPlazaRect(x, y, layout)) continue;
          mask[idx] = 1;
        }
      }
      plazaSkyMask = mask;
    }

    engine.bakedPix.setAll(0, engine.pix);
    engine.bakedZ.setAll(0, engine.zb);
    final baked = BakedSet.capture(engine);

    final placedItemRects = _computePlacedItemRects(
      layout: layout,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
    );

    final itemSprites = <String, Sprite>{
      for (final entry in pack.items.entries)
        entry.key: TownRoomArt.buildItemIconSprite(entry.value),
    };

    final overlays = _buildOverlays(
      layout: layout,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
      archetype: archetype,
      wallH: wallH,
      placedItemRects: placedItemRects,
      plazaSkyMask: plazaSkyMask,
    );

    final needSprites = <NeedArea, Sprite>{
      for (final area in NeedArea.values)
        area: TownRoomArt.buildNeedIconSprite(area),
    };

    return TownRoomVisualBundle._(
      layout: layout,
      isHomeBuilding: isHomeBuilding,
      baked: baked,
      overlays: overlays,
      runtime: TownRoomRuntime(layout: layout, overlays: overlays),
      placedItemRects: placedItemRects,
      itemSprites: itemSprites,
      needSprites: needSprites,
    );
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

  static bool _isInsideProtectedPlazaRect(int x, int y, TownRoomLayout layout) {
    for (final ta in layout.touchAreas) {
      if (x >= ta.x && x < ta.x + ta.w && y >= ta.y && y < ta.y + ta.h) {
        return true;
      }
    }
    for (final anchor in layout.signAnchors) {
      if (x >= anchor.x - 2 &&
          x < anchor.x + anchor.w + 2 &&
          y >= anchor.y - 2 &&
          y < anchor.y + anchor.h + 2) {
        return true;
      }
    }
    return false;
  }

  static DynamicOverlaySet _buildOverlays({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    required TownRoomArchetype archetype,
    required int wallH,
    required Map<String, TownPicRect> placedItemRects,
    Uint8List? plazaSkyMask,
  }) {
    final set = DynamicOverlaySet();

    // Time-of-day shifts for non-morning blocks (morning stays neutral).
    if (archetype == TownRoomArchetype.home &&
        layout.sizeW >= 120 &&
        wallH >= 70) {
      final wx = (layout.sizeW * 0.14).round();
      for (final block in const [
        TownTimeBlock.midday,
        TownTimeBlock.afternoon,
        TownTimeBlock.evening,
        TownTimeBlock.night,
      ]) {
        set.add(
          SpriteOverlayLayer(
            id: 'overlay_window_${block.name}',
            stateFlag: TownVisualFlags.timeBlockFlag(block),
            sprite: TownRoomArt.buildWindowSkyOverlaySprite(block),
            x: wx,
            y: 44,
            pass: OverlayPass.underSprites,
            zOrder: 0,
          ),
        );
      }
    } else if (archetype == TownRoomArchetype.plaza) {
      for (final block in const [
        TownTimeBlock.midday,
        TownTimeBlock.afternoon,
        TownTimeBlock.evening,
        TownTimeBlock.night,
      ]) {
        set.add(
          SpriteOverlayLayer(
            id: 'overlay_plaza_sky_${block.name}',
            stateFlag: TownVisualFlags.timeBlockFlag(block),
            sprite: TownRoomArt.buildPlazaSkyOverlaySprite(
              layout.sizeW,
              wallH,
              block,
              skyMask: plazaSkyMask,
            ),
            x: 0,
            y: 0,
            pass: OverlayPass.underSprites,
            zOrder: 0,
          ),
        );
      }
    }

    set.add(
      TintOverlayLayer.rect(
        id: 'overlay_time_midday',
        stateFlag: TownVisualFlags.timeBlockFlag(TownTimeBlock.midday),
        rMul: 1.04,
        gMul: 1.04,
        bMul: 1.02,
        pass: OverlayPass.overSprites,
        zOrder: 9,
      ),
    );
    set.add(
      TintOverlayLayer.rect(
        id: 'overlay_time_afternoon',
        stateFlag: TownVisualFlags.timeBlockFlag(TownTimeBlock.afternoon),
        rMul: 1.08,
        gMul: 1.01,
        bMul: 0.90,
        pass: OverlayPass.overSprites,
        zOrder: 9,
      ),
    );
    set.add(
      TintOverlayLayer.rect(
        id: 'overlay_time_evening',
        stateFlag: TownVisualFlags.timeBlockFlag(TownTimeBlock.evening),
        rMul: 0.86,
        gMul: 0.80,
        bMul: 0.92,
        rAdd: 10,
        pass: OverlayPass.overSprites,
        zOrder: 9,
      ),
    );
    set.add(
      TintOverlayLayer.rect(
        id: 'overlay_time_night',
        stateFlag: TownVisualFlags.timeBlockFlag(TownTimeBlock.night),
        rMul: 0.64,
        gMul: 0.68,
        bMul: 0.84,
        pass: OverlayPass.overSprites,
        zOrder: 9,
      ),
    );

    if (isHomeBuilding) {
      // 1. Empty open fridge for hungry need.
      final fridgeRect = _findTouchRectByKeyword(layout, const [
        'fridge',
        'kitchen',
      ]);
      final fx = TownRoomArt.clampInt(
        (fridgeRect?.x ?? 20.0).round(),
        4,
        layout.sizeW - 28,
      );
      final fy = TownRoomArt.clampInt(
        (fridgeRect?.y ?? (layout.sizeH * 0.25)).round(),
        16,
        layout.sizeH - 38,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_hungry',
          stateFlag: TownVisualFlags.needHungry,
          sprite: TownRoomArt.buildOpenEmptyFridgeSprite(),
          x: fx,
          y: fy,
          pass: OverlayPass.underSprites,
          zOrder: 1,
        ),
      );

      // 2. Unmade rumpled bed for tired need.
      final bedRect =
          _findTouchRectByAreaOrKeyword(layout, pack, NeedArea.tired, const [
            'bed',
          ]) ??
          _spotRect(layout, 'bed', 56, 48);
      final bx = TownRoomArt.clampInt(
        (bedRect?.x ?? 24.0).round(),
        4,
        layout.sizeW - 44,
      );
      final by = TownRoomArt.clampInt(
        (bedRect?.y ?? (layout.sizeH * 0.50)).round(),
        16,
        layout.sizeH - 38,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_tired',
          stateFlag: TownVisualFlags.needTired,
          sprite: TownRoomArt.buildRumpledBedOverlaySprite(),
          x: bx,
          y: by,
          pass: OverlayPass.underSprites,
          zOrder: 2,
        ),
      );

      // 3. Piled dirty dishes for messyHome need.
      final tableRect =
          _findTouchRectByAreaOrKeyword(
            layout,
            pack,
            NeedArea.messyHome,
            const ['dish', 'table'],
          ) ??
          _spotRect(layout, 'table', 48, 36);
      final tx = TownRoomArt.clampInt(
        ((tableRect?.x ?? (layout.sizeW * 0.61)) + 6).round(),
        4,
        layout.sizeW - 26,
      );
      final ty = TownRoomArt.clampInt(
        ((tableRect?.y ?? (layout.sizeH * 0.57)) - 2).round(),
        16,
        layout.sizeH - 22,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_messy_home',
          stateFlag: TownVisualFlags.needMessyHome,
          sprite: TownRoomArt.buildDirtyDishesSprite(),
          x: tx,
          y: ty,
          pass: OverlayPass.underSprites,
          zOrder: 3,
        ),
      );

      // 4. Unopened mail stack for bills need.
      final billsRect =
          _findTouchRectByAreaOrKeyword(layout, pack, NeedArea.bills, const [
            'bill',
            'mail',
          ]) ??
          _spotRect(layout, 'door', 28, 22);
      final mx = TownRoomArt.clampInt(
        (billsRect?.x ?? (layout.sizeW * 0.65)).round(),
        4,
        layout.sizeW - 24,
      );
      final my = TownRoomArt.clampInt(
        (billsRect?.y ?? (layout.sizeH * 0.72)).round(),
        16,
        layout.sizeH - 20,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_bills',
          stateFlag: TownVisualFlags.needBills,
          sprite: TownRoomArt.buildUnopenedMailSprite(),
          x: mx,
          y: my,
          pass: OverlayPass.underSprites,
          zOrder: 4,
        ),
      );

      // 5. Cool dim room tint for lonely need.
      set.add(
        TintOverlayLayer.rect(
          id: 'overlay_need_lonely',
          stateFlag: TownVisualFlags.needLonely,
          rMul: 0.72,
          gMul: 0.76,
          bMul: 0.88,
          pass: OverlayPass.overSprites,
          zOrder: 10,
        ),
      );
    }

    // Dynamic overlays declared in layout.dynamicOverlays.
    for (final spec in layout.dynamicOverlays) {
      switch (spec.kind) {
        case 'light':
          set.add(
            TintOverlayLayer.fromSpec(
              spec,
              radius: 54,
              rMul: 1.12,
              gMul: 1.06,
              bMul: 0.92,
              rAdd: 14,
              gAdd: 10,
              bAdd: 2,
              pass: OverlayPass.overSprites,
              zOrder: 8,
            ),
          );
        case 'fan':
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: TownRoomArt.buildFanOverlaySprite(active: true),
              pass: OverlayPass.underSprites,
              zOrder: 6,
            ),
          );
        case 'door':
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: TownRoomArt.buildOpenDoorSprite(),
              pass: OverlayPass.underSprites,
              zOrder: 6,
            ),
          );
        case 'umbrella':
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: TownRoomArt.buildUmbrellaOverlaySprite(),
              pass: OverlayPass.underSprites,
              zOrder: 6,
            ),
          );
        default:
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: TownRoomArt.buildActiveGlowSprite(),
              pass: OverlayPass.overSprites,
              zOrder: 6,
            ),
          );
      }
    }

    // Placed functional home items and active toggle overlays (Home only).
    if (isHomeBuilding) {
      for (final entry in placedItemRects.entries) {
        final itemId = entry.key;
        final rect = entry.value;
        final item = pack.items[itemId];
        final kind = TownRoomArt.classifyProp(
          id: itemId,
          itemId: itemId,
          item: item,
        );
        set.add(
          SpriteOverlayLayer(
            id: 'overlay_placed_$itemId',
            stateFlag: TownVisualFlags.homeItemPlacedFlag(itemId),
            sprite: TownRoomArt.buildPlacedPropSprite(
              kind,
              rect.w.round(),
              rect.h.round(),
            ),
            x: rect.x.round(),
            y: rect.y.round(),
            pass: OverlayPass.underSprites,
            zOrder: 5,
          ),
        );
        set.add(
          SpriteOverlayLayer(
            id: 'overlay_active_$itemId',
            stateFlag: TownVisualFlags.homeItemActiveFlag(itemId),
            sprite: TownRoomArt.buildActiveGlowSprite(),
            x: TownRoomArt.clampInt(
              (rect.x + rect.w / 2 - 8).round(),
              0,
              layout.sizeW - 16,
            ),
            y: TownRoomArt.clampInt(rect.y.round() - 10, 0, layout.sizeH - 16),
            pass: OverlayPass.overSprites,
            zOrder: 7,
          ),
        );
      }
    }

    return set;
  }

  static TownPicRect? _findTouchRectByKeyword(
    TownRoomLayout layout,
    List<String> keywords,
  ) {
    for (final ta in layout.touchAreas) {
      final key = '${ta.id} ${ta.itemId ?? ''}'.toLowerCase();
      for (final kw in keywords) {
        if (key.contains(kw)) {
          return (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
        }
      }
    }
    return null;
  }

  static TownPicRect? _findTouchRectByAreaOrKeyword(
    TownRoomLayout layout,
    TownPack pack,
    NeedArea area,
    List<String> keywords,
  ) {
    for (final ta in layout.touchAreas) {
      final item = ta.itemId != null ? pack.items[ta.itemId!] : null;
      if (item?.area == area) {
        return (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
      }
    }
    return _findTouchRectByKeyword(layout, keywords);
  }

  static TownPicRect? _spotRect(
    TownRoomLayout layout,
    String spotKey,
    double w,
    double h,
  ) {
    final sp = layout.spots[spotKey];
    if (sp == null) return null;
    return (x: sp.x - w / 2, y: sp.y - h / 2, w: w, h: h);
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
  }) {
    final actors = <TownSpriteActor>[];
    final npcHitRects = <String, TownPicRect>{};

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

    final playerRoomSprite = TownRoomArt.applySlumpToSpriteCopy(
      composedPlayer,
      snapshot.slumpTier,
    );
    final clampedPlayer = runtime.clampToWalkable(playerX, playerY);

    actors.add(
      TownSpriteActor(
        id: 'player',
        sprite: playerRoomSprite,
        x: clampedPlayer.x,
        y: clampedPlayer.y + slumpOffsetY,
        shadow: (x: clampedPlayer.x, y: clampedPlayer.y, z: 0.0, r: 0.45),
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
        actors.add(
          TownSpriteActor(
            id: 'player_top_need',
            sprite: iconSprite,
            x: clampedPlayer.x,
            y: clampedPlayer.y - 54 + slumpOffsetY,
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
      final npcSprite = TownRoomArt.composeNpcSprite(
        spritePack: spritePack,
        appearance: npc.appearance,
        frameIndex: npcFrameIdx,
        direction: isCompanion ? companionDirection : CreatorDirection.front,
        pose: isCompanion ? companionPose : TownNpcPose.idle,
        warmReaction: isCompanion && companionWarmReaction,
      );
      actors.add(
        TownSpriteActor(
          id: 'npc_${npc.id}',
          sprite: npcSprite,
          x: spot.x,
          y: spot.y,
          shadow: (x: spot.x, y: spot.y, z: 0.0, r: 0.42),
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

    // 2b. Subtle locked dim brackets over A2+ touch areas in A1.
    if (lockedTouchAreaIds.isNotEmpty) {
      for (final ta in layout.touchAreas) {
        if (!lockedTouchAreaIds.contains(ta.id)) continue;
        actors.add(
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
        final bracket = TownRoomArt.buildHighlightBracketSprite(
          rect.w.round() + 4,
          rect.h.round() + 4,
          color: (animTick & 2) == 0
              ? TownRoomArt.skyHighlight
              : TownRoomArt.amberSoft,
        );
        actors.add(
          TownSpriteActor(
            id: 'listen_highlight_$itemId',
            sprite: bracket,
            x: rect.x - 2,
            y: rect.y - 2,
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
        actors.add(
          TownSpriteActor(
            id: 'correction_target_ring',
            sprite: TownRoomArt.buildHighlightBracketSprite(
              targetRect.w.round() + 6,
              targetRect.h.round() + 6,
              color: TownRoomArt.amber,
            ),
            x: targetRect.x - 3,
            y: targetRect.y - 3,
            anchorX: 0,
            anchorY: 0,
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
        actors.add(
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
        actors.add(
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
        actors.add(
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
        actors.add(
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

    runtime.renderTick(
      engine: engine,
      baked: baked,
      activeFlags: activeFlags,
      actors: actors,
      cam: cam,
      display: display,
      frameW: frame.w,
      frameH: frame.h,
    );

    return npcHitRects;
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
