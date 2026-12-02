import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';

/// Picture-space bounding rectangle (`x`, `y`, `w`, `h`).
typedef TownPicRect = ({double x, double y, double w, double h});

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

  /// Returns the single highest-severity active need (tie-broken by
  /// [NeedArea.values] order), or `null` when all needs are [NeedSeverity.none].
  static NeedArea? topNeedFor(Map<NeedArea, NeedSeverity> areaNeeds) {
    NeedArea? bestArea;
    var bestRank = 0;
    for (final area in NeedArea.values) {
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
  }) {
    final flags = <String>{};

    final lonelyActive =
        isHomeBuilding &&
        (snapshot.areaNeeds[NeedArea.lonely] ?? NeedSeverity.none) !=
            NeedSeverity.none;

    if (isHomeBuilding) {
      for (final area in NeedArea.values) {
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
          active =
              explicit != false &&
              (!lonelyActive ||
                  (isHomeBuilding &&
                      activeHomeItemToggles.any(_looksLikeLampId)));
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

enum _PropKind {
  bed,
  table,
  lamp,
  bills,
  fridge,
  dishes,
  radio,
  fan,
  bread,
  drink,
  foodBowl,
  generic,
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

  // Palette constants converted once to 0xFFBBGGRR.
  static final int _outline = hexColour('#10182A');
  static final int _homeWallTop = hexColour('#D8C7B0');
  static final int _homeWallBot = hexColour('#CBB79C');
  static final int _homeTrim = hexColour('#6F4C33');
  static final int _homeFloorA = hexColour('#9D6D49');
  static final int _homeFloorB = hexColour('#916341');
  static final int _shopWallTop = hexColour('#DCE4DA');
  static final int _shopWallBot = hexColour('#CBD7C7');
  static final int _shopTrim = hexColour('#3E5B4E');
  static final int _shopFloorA = hexColour('#D7C9AE');
  static final int _shopFloorB = hexColour('#CBBBA0');
  static final int _woodDark = hexColour('#523522');
  static final int _woodMid = hexColour('#7E5336');
  static final int _woodLight = hexColour('#A6734E');
  static final int _woodTop = hexColour('#BD8B61');
  static final int _signFrame = hexColour('#473021');
  static final int _signBacking = hexColour('#23384C');
  static final int _windowSky = hexColour('#8BC4E6');
  static final int _windowGlass = hexColour('#BDE2F5');
  static final int _cream = hexColour('#F3ECE0');
  static final int _creamShade = hexColour('#D4C9B8');
  static final int _fridgeCold = hexColour('#B7D4E3');
  static final int _fridgeRim = hexColour('#7F9CAD');
  static final int _teal = hexColour('#3E8B8A');
  static final int _tealLight = hexColour('#6EB7B4');
  static final int _amber = hexColour('#E69F00');
  static final int _amberSoft = hexColour('#FFD166');
  static final int _skyHighlight = hexColour('#56B4E9');
  static final int _mint = hexColour('#009E73');
  static final int _rose = hexColour('#CC79A7');
  static final int _breadCrust = hexColour('#D08A3C');
  static final int _breadLight = hexColour('#ECC078');
  static final int _waterBlue = hexColour('#4C9BD6');
  static final int _waterLight = hexColour('#8CD0F5');
  static final int _ceramic = hexColour('#E6E2D8');
  static final int _ceramicShade = hexColour('#B6B0A4');
  static final int _soupOrange = hexColour('#D89238');
  static final int _mailWhite = hexColour('#F7F1E3');

  static int _clampInt(int value, int minVal, int maxVal) {
    if (maxVal <= minVal) return minVal;
    if (value < minVal) return minVal;
    if (value > maxVal) return maxVal;
    return value;
  }

  static double _clampDouble(double value, double minVal, double maxVal) {
    if (maxVal <= minVal) return minVal;
    if (value < minVal) return minVal;
    if (value > maxVal) return maxVal;
    return value;
  }

  static int _stableHash(String input) {
    var h = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      h = imul(h ^ input.codeUnitAt(i), 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Builds the baked room, dynamic overlays, and item sprites for [layout].
  factory TownRoomVisualBundle.build({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
  }) {
    final engine = PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
    final wallH = _clampInt(
      (layout.sizeH * 0.42).round(),
      48,
      layout.sizeH - 48,
    );
    final isShop =
        !isHomeBuilding ||
        layout.spots.containsKey('counter') ||
        layout.spots.containsKey('clerk');

    _paintArchitecture(
      engine: engine,
      layout: layout,
      wallH: wallH,
      isShop: isShop,
      isHomeBuilding: isHomeBuilding,
    );

    final runtime = TownRoomRuntime(layout: layout);
    _markGround(engine, runtime, wallH);

    // Draw props for every touch area inside its room rectangle.
    for (final area in layout.touchAreas) {
      final item = area.itemId != null ? pack.items[area.itemId!] : null;
      final kind = _classifyProp(id: area.id, itemId: area.itemId, item: item);
      _drawPropIntoEngine(
        engine: engine,
        rect: (x: area.x, y: area.y, w: area.w, h: area.h),
        kind: kind,
        seedKey: area.itemId ?? area.id,
      );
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
        entry.key: _buildItemIconSprite(entry.value),
    };

    final overlays = _buildOverlays(
      layout: layout,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
      placedItemRects: placedItemRects,
    );

    final needSprites = <NeedArea, Sprite>{
      for (final area in NeedArea.values) area: _buildNeedIconSprite(area),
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

  static void _paintArchitecture({
    required PpEngine engine,
    required TownRoomLayout layout,
    required int wallH,
    required bool isShop,
    required bool isHomeBuilding,
  }) {
    final w = engine.W;
    final h = engine.H;
    final wallTop = isShop ? _shopWallTop : _homeWallTop;
    final wallBot = isShop ? _shopWallBot : _homeWallBot;
    final trim = isShop ? _shopTrim : _homeTrim;
    final floorA = isShop ? _shopFloorA : _homeFloorA;
    final floorB = isShop ? _shopFloorB : _homeFloorB;

    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (y < wallH) {
          final grad = (y / wallH) + (engine.bayerAt(x, y) - 0.5) * 0.25;
          engine.pix[row + x] = grad > 0.55 ? wallBot : wallTop;
          engine.zb[row + x] = 0.0;
        } else if (y < wallH + 6) {
          engine.pix[row + x] = y == wallH ? _outline : trim;
          engine.zb[row + x] = 0.0;
        } else {
          final tileX = x ~/ 12;
          final tileY = (y - wallH) ~/ 10;
          final alt = isShop ? ((tileX + tileY) & 1) == 0 : (tileY & 1) == 0;
          engine.pix[row + x] = alt ? floorA : floorB;
          engine.zb[row + x] = 0.0;
        }
      }
    }

    // Subtle home window or shop back shelf.
    if (isHomeBuilding && w >= 120 && wallH >= 70) {
      final wx = (w * 0.14).round();
      const wy = 44;
      const ww = 34;
      const wh = 38;
      _fillRect(engine, wx - 2, wy - 2, ww + 4, wh + 4, _woodDark);
      _fillRect(engine, wx, wy, ww, wh, _windowSky);
      _fillRect(engine, wx + 3, wy + 4, 10, 12, _windowGlass);
      _fillRect(engine, wx + ww ~/ 2 - 1, wy, 2, wh, _woodDark);
      _fillRect(engine, wx, wy + wh ~/ 2 - 1, ww, 2, _woodDark);

      // Cozy floor rug near center of home room.
      final rugW = (w * 0.44).round();
      const rugH = 44;
      final rx = (w - rugW) ~/ 2;
      final ry = _clampInt((h * 0.65).round(), wallH + 16, h - rugH - 16);
      _fillRect(engine, rx - 1, ry - 1, rugW + 2, rugH + 2, _woodDark);
      _fillRect(engine, rx, ry, rugW, rugH, _teal);
      _fillRect(engine, rx + 4, ry + 4, rugW - 8, rugH - 8, _tealLight);
      _fillRect(engine, rx + 8, ry + 8, rugW - 16, rugH - 16, _teal);
    }

    if (isShop) {
      // Back wall shelf behind clerk.
      final shelfX = (w * 0.14).round();
      final shelfW = (w * 0.72).round();
      final shelfY = _clampInt(wallH - 54, 52, wallH - 22);
      _fillRect(engine, shelfX, shelfY, shelfW, 5, _woodDark);
      _fillRect(engine, shelfX + 2, shelfY + 1, shelfW - 4, 3, _woodLight);
      _fillRect(engine, shelfX, shelfY + 24, shelfW, 5, _woodDark);
      _fillRect(engine, shelfX + 2, shelfY + 25, shelfW - 4, 3, _woodLight);

      // Shop counter near counter spot.
      final counterSpot = layout.spots['counter'];
      final cy = counterSpot != null
          ? (counterSpot.y - 12).round()
          : (wallH + 28);
      final cw = (w * 0.76).round();
      final cx = _clampInt(
        ((counterSpot?.x ?? w / 2) - cw / 2).round(),
        8,
        w - cw,
      );
      _fillRect(engine, cx - 1, cy - 1, cw + 2, 24, _outline);
      _fillRect(engine, cx, cy, cw, 6, _woodTop);
      _fillRect(engine, cx, cy + 6, cw, 16, _woodMid);
      _fillRect(engine, cx + 4, cy + 8, cw - 8, 10, _woodDark);
    }

    // Door frame at door spot.
    final doorSpot = layout.spots['door'];
    if (doorSpot != null) {
      final dx = _clampInt((doorSpot.x - 14).round(), 4, w - 32);
      final dy = _clampInt((doorSpot.y - 14).round(), wallH, h - 22);
      _fillRect(engine, dx - 2, dy - 2, 32, 18, _outline);
      _fillRect(engine, dx, dy, 28, 14, _woodDark);
      _fillRect(engine, dx + 3, dy + 2, 22, 10, _woodMid);
    }

    // Sign plaque backing behind each sign anchor.
    for (final anchor in layout.signAnchors) {
      final sx = _clampInt(anchor.x.round(), 0, w - 4);
      final sy = _clampInt(anchor.y.round(), 0, h - 4);
      final sw = _clampInt(anchor.w.round(), 4, w - sx);
      final sh = _clampInt(anchor.h.round(), 4, h - sy);
      _fillRect(engine, sx - 2, sy - 2, sw + 4, sh + 4, _outline);
      _fillRect(engine, sx - 1, sy - 1, sw + 2, sh + 2, _signFrame);
      _fillRect(engine, sx, sy, sw, sh, _signBacking);
    }
  }

  static void _markGround(PpEngine engine, TownRoomRuntime runtime, int wallH) {
    final w = engine.W;
    final h = engine.H;
    for (var y = wallH; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (runtime.isWalkable(x + 0.5, y + 0.5)) {
          engine.ground[row + x] = 1;
          engine.groundZ[row + x] = engine.zb[row + x];
        }
      }
    }
  }

  static void _fillRect(
    PpEngine engine,
    int x,
    int y,
    int w,
    int h,
    int color,
  ) {
    final x0 = math.max(0, x);
    final y0 = math.max(0, y);
    final x1 = math.min(engine.W, x + w);
    final y1 = math.min(engine.H, y + h);
    for (var py = y0; py < y1; py++) {
      final row = py * engine.W;
      for (var px = x0; px < x1; px++) {
        engine.pix[row + px] = color;
      }
    }
  }

  static _PropKind _classifyProp({
    required String id,
    String? itemId,
    TownItem? item,
  }) {
    final lower = '${id.toLowerCase()} ${(itemId ?? '').toLowerCase()}';
    final tags = item?.tags ?? const <String>{};

    // 1. Prefer explicit item.tags (including enables:* hints) before keywords/area.
    if (tags.contains('bed') ||
        tags.contains('enables:rest') ||
        tags.contains('enables:sleep')) {
      return _PropKind.bed;
    }
    if (tags.contains('bills') || tags.contains('mail')) {
      return _PropKind.bills;
    }
    if (tags.contains('fridge')) {
      return _PropKind.fridge;
    }
    if (tags.contains('dishes') || tags.contains('dish')) {
      return _PropKind.dishes;
    }
    if (tags.contains('lamp') ||
        tags.contains('light') ||
        tags.contains('enables:light')) {
      return _PropKind.lamp;
    }
    if (tags.contains('fan') ||
        tags.contains('cooling') ||
        tags.contains('enables:cooling')) {
      return _PropKind.fan;
    }
    if (tags.contains('radio') ||
        tags.contains('music') ||
        tags.contains('enables:music')) {
      return _PropKind.radio;
    }
    if (tags.contains('table')) {
      return _PropKind.table;
    }
    if (tags.contains('drink')) {
      return _PropKind.drink;
    }
    if (tags.contains('food')) {
      return (_stableHash(id) % 2 == 0) ? _PropKind.bread : _PropKind.foodBowl;
    }

    // 2. Fall back to id / itemId tokens.
    if (lower.contains('bed')) return _PropKind.bed;
    if (lower.contains('bill') || lower.contains('mail')) {
      return _PropKind.bills;
    }
    if (lower.contains('lamp') || lower.contains('light')) {
      return _PropKind.lamp;
    }
    if (lower.contains('fridge')) return _PropKind.fridge;
    if (lower.contains('dish')) return _PropKind.dishes;
    if (lower.contains('radio')) return _PropKind.radio;
    if (lower.contains('fan')) return _PropKind.fan;
    if (lower.contains('table')) return _PropKind.table;

    // 3. Fall back to area, then broader home/furniture tags, then generic.
    switch (item?.area) {
      case NeedArea.tired:
        return _PropKind.bed;
      case NeedArea.bills:
        return _PropKind.bills;
      case NeedArea.messyHome:
        return _PropKind.table;
      case NeedArea.hungry:
        return _PropKind.bread;
      case NeedArea.lonely:
      case null:
        break;
    }

    if (tags.contains('furniture') ||
        tags.contains('home_item') ||
        tags.any((t) => t.startsWith('enables:'))) {
      return _PropKind.table;
    }
    if (tags.contains('home')) {
      return _PropKind.generic;
    }
    return _PropKind.generic;
  }

  static void _drawPropIntoEngine({
    required PpEngine engine,
    required TownPicRect rect,
    required _PropKind kind,
    required String seedKey,
  }) {
    final rw = math.max(12, rect.w.round());
    final rh = math.max(12, rect.h.round());
    final b = Buf(rw, rh);

    switch (kind) {
      case _PropKind.bed:
        b.rect(1, 2, rw - 2, rh - 4, _woodDark);
        b.rect(2, 3, rw - 4, rh - 6, _woodMid);
        b.rect(4, 5, rw - 8, 9, _cream);
        b.rect(4, 15, rw - 8, rh - 20, _teal);
        b.rect(5, 16, rw - 10, 4, _tealLight);
      case _PropKind.table:
        b.rect(2, 3, rw - 4, 9, _woodTop);
        b.rect(2, 12, rw - 4, 4, _woodMid);
        b.rect(4, 16, 4, rh - 18, _woodDark);
        b.rect(rw - 8, 16, 4, rh - 18, _woodDark);
      case _PropKind.lamp:
        final cx = rw ~/ 2;
        b.rect(cx - 5, 2, 10, 8, _amberSoft);
        b.rect(cx - 4, 3, 8, 6, _amber);
        b.rect(cx - 1, 10, 2, rh - 14, _woodDark);
        b.rect(cx - 4, rh - 5, 8, 3, _woodMid);
      case _PropKind.bills:
        b.rect(2, 3, rw - 5, rh - 6, _creamShade);
        b.rect(4, 2, rw - 6, rh - 6, _mailWhite);
        b.rect(6, 5, rw - 10, 2, _amber);
      case _PropKind.fridge:
        b.rect(2, 1, rw - 4, rh - 2, _fridgeRim);
        b.rect(3, 2, rw - 6, rh - 4, _cream);
        b.rect(4, rh ~/ 2, rw - 8, 2, _fridgeRim);
      case _PropKind.dishes:
        b.ell(rw / 2, rh / 2 + 2, rw * 0.36, rh * 0.28, [
          _ceramicShade,
          _ceramic,
        ]);
        b.ell(rw / 2 - 2, rh / 2 - 2, rw * 0.28, rh * 0.2, [
          _ceramicShade,
          _ceramic,
        ]);
      case _PropKind.radio:
        b.rect(2, 4, rw - 4, rh - 7, _woodDark);
        b.rect(4, 6, rw - 8, rh - 11, _teal);
        b.rect(6, 8, 6, 6, _amberSoft);
        b.line(rw - 5, 4, rw - 3, 1, _creamShade);
      case _PropKind.fan:
        final cx = rw / 2;
        final cy = rh * 0.42;
        b.ell(cx, cy, rw * 0.32, rh * 0.3, [_fridgeRim, _cream]);
        b.rect(rw ~/ 2 - 1, (rh * 0.72).round(), 2, rh ~/ 5, _woodDark);
        b.rect(rw ~/ 2 - 4, rh - 4, 8, 2, _woodDark);
      case _PropKind.bread:
        b.ell(rw / 2, rh / 2 + 1, rw * 0.36, rh * 0.32, [
          _breadCrust,
          _breadLight,
        ]);
        b.line(rw * 0.36, rh * 0.38, rw * 0.48, rh * 0.54, _woodDark);
        b.line(rw * 0.54, rh * 0.38, rw * 0.66, rh * 0.54, _woodDark);
      case _PropKind.drink:
        final bw = math.max(8, (rw * 0.42).round());
        final bx = (rw - bw) ~/ 2;
        b.rect(bx + 2, 2, math.max(4, bw - 4), 4, _cream);
        b.rect(bx, 6, bw, rh - 9, _waterBlue);
        b.rect(bx + 2, 8, math.max(2, bw - 4), 4, _waterLight);
      case _PropKind.foodBowl:
        b.ell(rw / 2, rh * 0.56, rw * 0.38, rh * 0.3, [
          _ceramicShade,
          _ceramic,
        ]);
        b.ell(rw / 2, rh * 0.46, rw * 0.28, rh * 0.18, [
          _soupOrange,
          _amberSoft,
        ]);
      case _PropKind.generic:
        final palette = switch (_stableHash(seedKey) % 4) {
          0 => [_amber, _amberSoft],
          1 => [_teal, _tealLight],
          2 => [_waterBlue, _waterLight],
          _ => [_breadCrust, _breadLight],
        };
        b.ell(rw / 2, rh / 2, rw * 0.32, rh * 0.32, palette);
    }

    final sprite = b.outline(_outline).done();
    _blitSprite(engine, sprite, rect.x.round(), rect.y.round());
  }

  static void _blitSprite(PpEngine engine, Sprite sprite, int x, int y) {
    final xStart = math.max(0, x);
    final xEnd = math.min(engine.W, x + sprite.w);
    final yStart = math.max(0, y);
    final yEnd = math.min(engine.H, y + sprite.h);
    if (xStart >= xEnd || yStart >= yEnd) return;
    for (var py = yStart; py < yEnd; py++) {
      final srcRow = (py - y) * sprite.w;
      final dstRow = py * engine.W;
      for (var px = xStart; px < xEnd; px++) {
        final src = sprite.px[srcRow + (px - x)];
        final a = (src >> 24) & 0xFF;
        if (a == 0) continue;
        if (a == 255) {
          engine.pix[dstRow + px] =
              (0xFF000000 | (src & 0x00FFFFFF)) & 0xFFFFFFFF;
          continue;
        }
        final dst = engine.pix[dstRow + px];
        final inv = 255 - a;
        final r = ((src & 0xFF) * a + (dst & 0xFF) * inv + 127) ~/ 255;
        final g =
            (((src >> 8) & 0xFF) * a + ((dst >> 8) & 0xFF) * inv + 127) ~/ 255;
        final bb =
            (((src >> 16) & 0xFF) * a + ((dst >> 16) & 0xFF) * inv + 127) ~/
            255;
        engine.pix[dstRow + px] =
            (0xFF000000 | (bb << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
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

    final kindKey = _classifyProp(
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
            x: _clampDouble(sp.x - slotW / 2, 4.0, w - slotW - 4.0),
            y: _clampDouble(sp.y - slotH / 2, 4.0, h - slotH - 4.0),
            w: slotW,
            h: slotH,
          );
        }
      }
      if (rect == null) {
        final rawSlot = fallbackSlots[fallbackIdx % fallbackSlots.length];
        fallbackIdx++;
        rect = (
          x: _clampDouble(rawSlot.x, 4.0, w - rawSlot.w - 4.0),
          y: _clampDouble(rawSlot.y, 4.0, h - rawSlot.h - 4.0),
          w: rawSlot.w,
          h: rawSlot.h,
        );
      }
      result[item.id] = rect;
    }

    return Map.unmodifiable(result);
  }

  static DynamicOverlaySet _buildOverlays({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    required Map<String, TownPicRect> placedItemRects,
  }) {
    final set = DynamicOverlaySet();

    if (isHomeBuilding) {
      // 1. Empty open fridge for hungry need.
      final fridgeRect = _findTouchRectByKeyword(layout, const [
        'fridge',
        'kitchen',
      ]);
      final fx = _clampInt(
        (fridgeRect?.x ?? 20.0).round(),
        4,
        layout.sizeW - 28,
      );
      final fy = _clampInt(
        (fridgeRect?.y ?? (layout.sizeH * 0.25)).round(),
        16,
        layout.sizeH - 38,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_hungry',
          stateFlag: TownVisualFlags.needHungry,
          sprite: _buildOpenEmptyFridgeSprite(),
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
      final bx = _clampInt((bedRect?.x ?? 24.0).round(), 4, layout.sizeW - 44);
      final by = _clampInt(
        (bedRect?.y ?? (layout.sizeH * 0.50)).round(),
        16,
        layout.sizeH - 38,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_tired',
          stateFlag: TownVisualFlags.needTired,
          sprite: _buildRumpledBedOverlaySprite(),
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
      final tx = _clampInt(
        ((tableRect?.x ?? (layout.sizeW * 0.61)) + 6).round(),
        4,
        layout.sizeW - 26,
      );
      final ty = _clampInt(
        ((tableRect?.y ?? (layout.sizeH * 0.57)) - 2).round(),
        16,
        layout.sizeH - 22,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_messy_home',
          stateFlag: TownVisualFlags.needMessyHome,
          sprite: _buildDirtyDishesSprite(),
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
      final mx = _clampInt(
        (billsRect?.x ?? (layout.sizeW * 0.65)).round(),
        4,
        layout.sizeW - 24,
      );
      final my = _clampInt(
        (billsRect?.y ?? (layout.sizeH * 0.72)).round(),
        16,
        layout.sizeH - 20,
      );
      set.add(
        SpriteOverlayLayer(
          id: 'overlay_need_bills',
          stateFlag: TownVisualFlags.needBills,
          sprite: _buildUnopenedMailSprite(),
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
              sprite: _buildFanOverlaySprite(active: true),
              pass: OverlayPass.underSprites,
              zOrder: 6,
            ),
          );
        case 'door':
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: _buildOpenDoorSprite(),
              pass: OverlayPass.underSprites,
              zOrder: 6,
            ),
          );
        default:
          set.add(
            SpriteOverlayLayer.fromSpec(
              spec,
              sprite: _buildActiveGlowSprite(),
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
        final kind = _classifyProp(id: itemId, itemId: itemId, item: item);
        set.add(
          SpriteOverlayLayer(
            id: 'overlay_placed_$itemId',
            stateFlag: TownVisualFlags.homeItemPlacedFlag(itemId),
            sprite: _buildPlacedPropSprite(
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
            sprite: _buildActiveGlowSprite(),
            x: _clampInt(
              (rect.x + rect.w / 2 - 8).round(),
              0,
              layout.sizeW - 16,
            ),
            y: _clampInt(rect.y.round() - 10, 0, layout.sizeH - 16),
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

  static Sprite _buildOpenEmptyFridgeSprite() {
    final b = Buf(24, 34);
    b.rect(1, 1, 14, 32, _fridgeRim);
    b.rect(2, 2, 12, 30, _fridgeCold);
    b.rect(3, 12, 10, 1, _fridgeRim);
    b.rect(3, 21, 10, 1, _fridgeRim);
    // Swung-open door to the side.
    b.rect(15, 2, 7, 30, _cream);
    b.rect(16, 4, 5, 26, _creamShade);
    return b.outline(_outline).done();
  }

  static Sprite _buildRumpledBedOverlaySprite() {
    final b = Buf(40, 26);
    b.rect(2, 4, 36, 18, _teal);
    // Rumpled blanket folds.
    b.rect(4, 6, 14, 7, _cream);
    b.rect(10, 11, 22, 8, _tealLight);
    b.rect(22, 7, 12, 6, _creamShade);
    return b.outline(_outline).done();
  }

  static Sprite _buildDirtyDishesSprite() {
    final b = Buf(22, 18);
    b.ell(11, 12, 8, 4, [_ceramicShade, _ceramic]);
    b.ell(9, 8, 7, 3.5, [_ceramicShade, _ceramic]);
    b.ell(13, 5, 6, 3, [_soupOrange, _ceramic]);
    return b.outline(_outline).done();
  }

  static Sprite _buildUnopenedMailSprite() {
    final b = Buf(20, 16);
    b.rect(1, 4, 15, 10, _creamShade);
    b.rect(3, 2, 15, 10, _mailWhite);
    b.line(3, 2, 10, 7, _fridgeRim);
    b.line(18, 2, 10, 7, _fridgeRim);
    b.rect(9, 6, 3, 3, _amber);
    return b.outline(_outline).done();
  }

  static Sprite _buildOpenDoorSprite() {
    final b = Buf(24, 18);
    b.rect(2, 2, 20, 14, _skyHighlight);
    b.rect(16, 2, 6, 14, _woodMid);
    return b.outline(_outline).done();
  }

  static Sprite _buildFanOverlaySprite({required bool active}) {
    final b = Buf(22, 22);
    b.ell(11, 10, 8, 8, [_fridgeRim, _cream]);
    if (active) {
      b.line(5, 10, 17, 10, _skyHighlight);
      b.line(11, 4, 11, 16, _skyHighlight);
    }
    return b.outline(_outline).done();
  }

  static Sprite _buildActiveGlowSprite() {
    final b = Buf(16, 16);
    b.px(7, 2, _amberSoft);
    b.px(8, 2, _amberSoft);
    b.px(4, 6, _amber);
    b.px(11, 6, _amber);
    b.px(7, 10, _amberSoft);
    b.rect(5, 4, 6, 5, _amberSoft);
    return b.done();
  }

  static Sprite _buildPlacedPropSprite(_PropKind kind, int w, int h) {
    final bw = _clampInt(w, 16, 48);
    final bh = _clampInt(h, 16, 40);
    final b = Buf(bw, bh);
    switch (kind) {
      case _PropKind.radio:
        b.rect(2, 4, bw - 4, bh - 7, _woodDark);
        b.rect(4, 6, bw - 8, bh - 11, _teal);
        b.rect(6, 8, 6, 6, _amberSoft);
        b.line(bw - 5, 4, bw - 3, 1, _cream);
      case _PropKind.fan:
        b.ell(bw / 2, bh * 0.42, bw * 0.34, bh * 0.32, [_fridgeRim, _cream]);
        b.rect(bw ~/ 2 - 1, (bh * 0.72).round(), 2, bh ~/ 4, _woodDark);
        b.rect(bw ~/ 2 - 4, bh - 4, 8, 2, _woodDark);
      case _PropKind.lamp:
        b.rect(bw ~/ 2 - 5, 2, 10, 8, _amberSoft);
        b.rect(bw ~/ 2 - 1, 10, 2, bh - 13, _woodDark);
        b.rect(bw ~/ 2 - 4, bh - 4, 8, 2, _woodMid);
      case _PropKind.table:
        b.rect(2, 3, bw - 4, 8, _woodTop);
        b.rect(2, 11, bw - 4, 4, _woodMid);
        b.rect(4, 15, 3, bh - 17, _woodDark);
        b.rect(bw - 7, 15, 3, bh - 17, _woodDark);
      default:
        b.rect(2, 3, bw - 4, bh - 6, _teal);
        b.rect(4, 5, bw - 8, bh - 10, _tealLight);
    }
    return b.outline(_outline).done();
  }

  static Sprite _buildItemIconSprite(TownItem item) {
    final b = Buf(18, 18);
    final kind = _classifyProp(id: item.id, itemId: item.id, item: item);
    switch (kind) {
      case _PropKind.bread:
        b.ell(9, 10, 6, 4.5, [_breadCrust, _breadLight]);
      case _PropKind.drink:
        b.rect(6, 3, 6, 12, _waterBlue);
        b.rect(7, 4, 4, 3, _waterLight);
      case _PropKind.foodBowl:
        b.ell(9, 11, 6, 4, [_ceramicShade, _ceramic]);
        b.ell(9, 9, 4.5, 2.5, [_soupOrange, _amberSoft]);
      case _PropKind.radio:
        b.rect(3, 5, 12, 9, _teal);
        b.rect(5, 7, 4, 4, _amberSoft);
      case _PropKind.fan:
        b.ell(9, 8, 5, 5, [_fridgeRim, _cream]);
        b.rect(8, 13, 2, 3, _woodDark);
      default:
        b.ell(9, 9, 5.5, 5.5, [_amber, _amberSoft]);
    }
    return b.outline(_outline).done();
  }

  static Sprite _buildNeedIconSprite(NeedArea area) {
    final b = Buf(14, 14);
    switch (area) {
      case NeedArea.hungry:
        b.ell(7, 9, 5, 3, [_amber, _amberSoft]);
        b.px(5, 3, _cream);
        b.px(9, 3, _cream);
      case NeedArea.tired:
        for (var py = 2; py <= 11; py++) {
          for (var px = 2; px <= 11; px++) {
            final d1 = (px - 6) * (px - 6) + (py - 7) * (py - 7);
            final d2 = (px - 8) * (px - 8) + (py - 5.5) * (py - 5.5);
            if (d1 <= 20 && d2 > 12) {
              b.px(px, py, _skyHighlight);
            }
          }
        }
      case NeedArea.messyHome:
        b.line(3, 11, 10, 3, _woodLight);
        b.rect(2, 9, 5, 3, _amberSoft);
      case NeedArea.bills:
        b.rect(2, 4, 10, 7, _mailWhite);
        b.line(2, 4, 7, 8, _amber);
        b.line(12, 4, 7, 8, _amber);
      case NeedArea.lonely:
        b.ell(7, 7, 5, 4.5, [_rose, _cream]);
        b.rect(6, 6, 2, 2, _rose);
    }
    return b.outline(_outline).done();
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
  }) {
    final actors = <TownSpriteActor>[];
    final npcHitRects = <String, TownPicRect>{};

    // 1. Player sprite (48x64).
    final frameIndex = playerPose == CreatorPose.walk
        ? (animTick ~/ 2) % 6
        : (animTick ~/ 3) % 2;
    final composedPlayer = _composeCharacter(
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

    final playerRoomSprite = _applySlumpToSpriteCopy(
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
    final topNeed = TownVisualFlags.topNeedFor(snapshot.areaNeeds);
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

    // 2. NPCs present in this building.
    final npcs =
        pack.npcs.values
            .where((n) => n.homeBuildingId == snapshot.currentBuildingId)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));

    ({double x, double y})? explicitSpotFor(TownNpc npc) =>
        layout.spots[npc.id] ??
        layout.spots['npc_${npc.id}'] ??
        layout.spots[npc.role] ??
        (npc.role == 'clerk' ? layout.spots['clerk'] : null);

    var fallbackCount = 0;
    for (final npc in npcs) {
      if (explicitSpotFor(npc) == null) fallbackCount++;
    }

    TownPicRect? primaryNpcRect;
    var fallbackIdx = 0;
    final npcPadX = math.min(20.0, layout.sizeW * 0.25);
    final npcMinX = npcPadX;
    final npcMaxX = math.max(npcMinX, layout.sizeW - npcPadX);
    final fallbackY = _clampDouble(
      layout.sizeH * 0.44,
      20.0,
      layout.sizeH - 12.0,
    );

    for (final npc in npcs) {
      final explicitSpot = explicitSpotFor(npc);
      final ({double x, double y}) spot;
      if (explicitSpot != null) {
        spot = explicitSpot;
      } else {
        final double fx;
        if (fallbackCount <= 1) {
          fx = _clampDouble(layout.sizeW * 0.5, npcMinX, npcMaxX);
        } else {
          final span = math.min(
            (fallbackCount - 1) * 40.0,
            math.max(0.0, npcMaxX - npcMinX),
          );
          final step = span / (fallbackCount - 1);
          final startX = layout.sizeW * 0.5 - span * 0.5;
          fx = _clampDouble(startX + fallbackIdx * step, npcMinX, npcMaxX);
        }
        fallbackIdx++;
        spot = (x: fx, y: fallbackY);
      }

      final npcSprite = _composeNpcSprite(
        spritePack: spritePack,
        appearance: npc.appearance,
        frameIndex: (animTick ~/ 5) % 2,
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
        x: _clampDouble(spot.x - hitW / 2, 0.0, layout.sizeW - hitW),
        y: _clampDouble(spot.y - (hitH - 2), 0.0, layout.sizeH - hitH),
        w: hitW,
        h: hitH,
      );
      npcHitRects[npc.id] = hitRect;
      primaryNpcRect ??= hitRect;
    }

    // 3. Listening prompt option highlight brackets.
    if (listeningOptionItemIds.isNotEmpty) {
      for (final itemId in listeningOptionItemIds) {
        final rect = _rectForItemOrTouchArea(itemId);
        if (rect == null) continue;
        final bracket = _buildHighlightBracketSprite(
          rect.w.round() + 4,
          rect.h.round() + 4,
          color: (animTick & 2) == 0 ? _skyHighlight : _amberSoft,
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
            sprite: _buildHighlightBracketSprite(
              targetRect.w.round() + 6,
              targetRect.h.round() + 6,
              color: _amber,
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
            sprite: _buildHeldItemBadgeSprite(heldSprite),
            x: _clampDouble(hx, 4.0, layout.sizeW - 26.0),
            y: _clampDouble(hy, 4.0, layout.sizeH - 26.0),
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
            sprite: _buildHeldItemBadgeSprite(counterSprite),
            x: _clampDouble(counterSpot.x - 11, 4.0, layout.sizeW - 26.0),
            y: _clampDouble(counterSpot.y - 20, 4.0, layout.sizeH - 26.0),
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
            sprite: _buildSparkleBurstSprite(
              sparkleW,
              sparkleH,
              animTick: animTick,
            ),
            x: _clampDouble(
              rect.x - 4,
              0.0,
              (layout.sizeW - sparkleW).toDouble(),
            ),
            y: _clampDouble(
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
            sprite: _buildSparkleBurstSprite(16, 16, animTick: animTick + 1),
            x: _clampDouble(rect.x + rect.w / 2 - 8, 0.0, layout.sizeW - 16.0),
            y: _clampDouble(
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

  static Uint32List _composeCharacter({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required CreatorDirection direction,
    required CreatorPose pose,
    required int frameIndex,
    Uint32List? out,
  }) {
    final dst = out ?? Uint32List(48 * 64);
    if (spritePack != null && spritePack.bodies.isNotEmpty) {
      return CharacterCompositor.compose(
        pack: spritePack,
        rawAppearance: appearance,
        direction: direction,
        pose: pose,
        frameIndex: frameIndex,
        out: dst,
      );
    }
    return _drawProceduralCharacter(
      dst: dst,
      isClerk: false,
      frameIndex: frameIndex,
    );
  }

  static Sprite _composeNpcSprite({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required int frameIndex,
  }) {
    if (spritePack != null && spritePack.bodies.isNotEmpty) {
      final px = CharacterCompositor.compose(
        pack: spritePack,
        rawAppearance: appearance,
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: frameIndex,
      );
      return Sprite(48, 64, px);
    }
    final px = _drawProceduralCharacter(
      dst: Uint32List(48 * 64),
      isClerk: true,
      frameIndex: frameIndex,
    );
    return Sprite(48, 64, px);
  }

  static Uint32List _drawProceduralCharacter({
    required Uint32List dst,
    required bool isClerk,
    required int frameIndex,
  }) {
    final b = Buf(48, 64);
    final bob = frameIndex % 2 == 1 ? 1 : 0;
    final shirt = isClerk ? _mint : _teal;
    final hair = isClerk ? _creamShade : _woodDark;
    final skin = hexColour('#C98F6B');
    final pants = hexColour('#2B3F56');

    b.ell(24, 18 + bob, 6, 6, [skin]);
    b.ell(24, 14 + bob, 6.5, 4, [hair]);
    b.px(22, 18 + bob, _outline);
    b.px(26, 18 + bob, _outline);
    b.rect(18, 25 + bob, 12, 16, shirt);
    if (isClerk) {
      b.rect(20, 29 + bob, 8, 12, _cream);
    }
    b.rect(19, 41, 4, 14, pants);
    b.rect(25, 41, 4, 14, pants);
    b.rect(18, 55, 5, 3, _woodDark);
    b.rect(25, 55, 5, 3, _woodDark);

    final sprite = b.outline(_outline).done();
    dst.setAll(0, sprite.px);
    return dst;
  }

  static Sprite _applySlumpToSpriteCopy(Uint32List src, SlumpTier tier) {
    final copy = Uint32List.fromList(src);
    if (tier == SlumpTier.heavy || tier == SlumpTier.passedOut) {
      final mul = tier == SlumpTier.passedOut ? 170 : 205;
      for (var i = 0; i < copy.length; i++) {
        final px = copy[i];
        final a = px & 0xFF000000;
        if (a == 0) continue;
        final r = ((px & 0xFF) * mul) >> 8;
        final g = (((px >> 8) & 0xFF) * mul) >> 8;
        final b = (((px >> 16) & 0xFF) * (mul + 18)) >> 8;
        copy[i] = (a | (math.min(255, b) << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
    return Sprite(48, 64, copy);
  }

  static Sprite _buildHighlightBracketSprite(
    int w,
    int h, {
    required int color,
  }) {
    final bw = math.max(8, w);
    final bh = math.max(8, h);
    final b = Buf(bw, bh);
    const arm = 4;
    // Top-left, top-right, bottom-left, bottom-right L-brackets.
    b.rect(0, 0, arm, 2, color);
    b.rect(0, 0, 2, arm, color);
    b.rect(bw - arm, 0, arm, 2, color);
    b.rect(bw - 2, 0, 2, arm, color);
    b.rect(0, bh - 2, arm, 2, color);
    b.rect(0, bh - arm, 2, arm, color);
    b.rect(bw - arm, bh - 2, arm, 2, color);
    b.rect(bw - 2, bh - arm, 2, arm, color);
    return b.done();
  }

  static Sprite _buildHeldItemBadgeSprite(Sprite itemSprite) {
    final b = Buf(22, 22);
    b.ell(11, 11, 10, 10, [_amberSoft, _cream]);
    final out = b.outline(_outline).done();
    // Composite 18x18 itemSprite centered inside 22x22 badge.
    for (var y = 0; y < itemSprite.h && y + 2 < 22; y++) {
      for (var x = 0; x < itemSprite.w && x + 2 < 22; x++) {
        final px = itemSprite.px[y * itemSprite.w + x];
        if ((px >>> 24) != 0) {
          out.px[(y + 2) * 22 + (x + 2)] = px;
        }
      }
    }
    return out;
  }

  static Sprite _buildSparkleBurstSprite(
    int w,
    int h, {
    required int animTick,
  }) {
    final bw = math.max(12, w);
    final bh = math.max(12, h);
    final b = Buf(bw, bh);
    final phase = animTick % 2;
    void star(int cx, int cy) {
      b.px(cx, cy, _cream);
      b.px(cx - 1, cy, _amberSoft);
      b.px(cx + 1, cy, _amberSoft);
      b.px(cx, cy - 1, _amberSoft);
      b.px(cx, cy + 1, _amberSoft);
      if (phase == 1) {
        b.px(cx - 2, cy, _amber);
        b.px(cx + 2, cy, _amber);
        b.px(cx, cy - 2, _amber);
        b.px(cx, cy + 2, _amber);
      }
    }

    star(3, 3 + phase);
    star(bw - 4, 4 - phase);
    star(bw ~/ 2, bh - 4 - phase);
    return b.done();
  }
}
