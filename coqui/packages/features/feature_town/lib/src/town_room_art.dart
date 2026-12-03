import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';

/// Picture-space bounding rectangle (`x`, `y`, `w`, `h`).
typedef TownPicRect = ({double x, double y, double w, double h});

/// Visual room architecture archetype.
enum TownRoomArchetype { home, shop, plaza }

/// Pose for NPC sprite composition in room scenes.
enum TownNpcPose { idle, walk, kneeling, waving }

/// Prop visual category for room touch areas and placed home furniture.
enum TownPropKind {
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
  bench,
  tree,
  flower,
  fountain,
  cart,
  guitar,
  umbrella,
  generic,
}

/// Pixel palette constants, room architecture painters, and sprite builders
/// for [TownRoomVisualBundle].
abstract final class TownRoomArt {
  // Palette constants converted once to 0xFFBBGGRR.
  static final int outline = hexColour('#10182A');
  static final int homeWallTop = hexColour('#D8C7B0');
  static final int homeWallBot = hexColour('#CBB79C');
  static final int homeTrim = hexColour('#6F4C33');
  static final int homeFloorA = hexColour('#9D6D49');
  static final int homeFloorB = hexColour('#916341');
  static final int shopWallTop = hexColour('#DCE4DA');
  static final int shopWallBot = hexColour('#CBD7C7');
  static final int shopTrim = hexColour('#3E5B4E');
  static final int shopFloorA = hexColour('#D7C9AE');
  static final int shopFloorB = hexColour('#CBBBA0');
  static final int woodDark = hexColour('#523522');
  static final int woodMid = hexColour('#7E5336');
  static final int woodLight = hexColour('#A6734E');
  static final int woodTop = hexColour('#BD8B61');
  static final int signFrame = hexColour('#473021');
  static final int signBacking = hexColour('#23384C');
  static final int windowSky = hexColour('#8BC4E6');
  static final int windowGlass = hexColour('#BDE2F5');
  static final int cream = hexColour('#F3ECE0');
  static final int creamShade = hexColour('#D4C9B8');
  static final int fridgeCold = hexColour('#B7D4E3');
  static final int fridgeRim = hexColour('#7F9CAD');
  static final int teal = hexColour('#3E8B8A');
  static final int tealLight = hexColour('#6EB7B4');
  static final int amber = hexColour('#E69F00');
  static final int amberSoft = hexColour('#FFD166');
  static final int skyHighlight = hexColour('#56B4E9');
  static final int mint = hexColour('#009E73');
  static final int rose = hexColour('#CC79A7');
  static final int breadCrust = hexColour('#D08A3C');
  static final int breadLight = hexColour('#ECC078');
  static final int waterBlue = hexColour('#4C9BD6');
  static final int waterLight = hexColour('#8CD0F5');
  static final int ceramic = hexColour('#E6E2D8');
  static final int ceramicShade = hexColour('#B6B0A4');
  static final int soupOrange = hexColour('#D89238');
  static final int mailWhite = hexColour('#F7F1E3');
  static final int plazaSkyTop = hexColour('#72B7DF');
  static final int plazaSkyBot = hexColour('#C8E8F8');
  static final int plazaStoneA = hexColour('#B7AEA0');
  static final int plazaStoneB = hexColour('#A79E90');
  static final int plazaTreeDark = hexColour('#2E6636');
  static final int plazaTreeMid = hexColour('#428749');
  static final int plazaTreeLight = hexColour('#62A865');
  static final int plazaSunsetTop = hexColour('#332C5C');
  static final int plazaSunsetBot = hexColour('#9E6B94');
  static final int plazaNightTop = hexColour('#111830');
  static final int plazaNightBot = hexColour('#23325A');
  static final int plazaAfternoonTop = hexColour('#B88B4A');
  static final int plazaAfternoonBot = hexColour('#F3C184');
  static final int plazaMiddayTop = hexColour('#3D94DC');
  static final int plazaMiddayBot = hexColour('#9AD4F8');
  static final int _skinFallback = hexColour('#C98F6B');
  static final int _pantsFallback = hexColour('#2B3F56');

  /// Classifies a [TownRoomLayout] into `home`, `shop`, or `plaza`.
  static TownRoomArchetype classifyArchetype({
    required TownRoomLayout layout,
    required bool isHomeBuilding,
    TownBuilding? building,
  }) {
    if (isHomeBuilding) return TownRoomArchetype.home;
    final lowerId = layout.id.toLowerCase();
    if (building?.primaryArea == NeedArea.lonely ||
        layout.spots.containsKey('fountain') ||
        layout.spots.containsKey('bench') ||
        lowerId.contains('plaza') ||
        lowerId.contains('park') ||
        lowerId.contains('square')) {
      return TownRoomArchetype.plaza;
    }
    return TownRoomArchetype.shop;
  }

  /// Clamps [value] to `[minVal, maxVal]`, returning [minVal] if bounds invert.
  static int clampInt(int value, int minVal, int maxVal) {
    if (maxVal <= minVal) return minVal;
    if (value < minVal) return minVal;
    if (value > maxVal) return maxVal;
    return value;
  }

  /// Clamps [value] to `[minVal, maxVal]`, returning [minVal] if bounds invert.
  static double clampDouble(double value, double minVal, double maxVal) {
    if (maxVal <= minVal) return minVal;
    if (value < minVal) return minVal;
    if (value > maxVal) return maxVal;
    return value;
  }

  /// Deterministic FNV-1a 32-bit hash for stable visual variation.
  static int stableHash(String input) {
    var h = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      h = imul(h ^ input.codeUnitAt(i), 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Paints walls, trim, floors, windows/shelves, counters, doors, and sign
  /// plaques into [engine].
  static void paintArchitecture({
    required PpEngine engine,
    required TownRoomLayout layout,
    required int wallH,
    required bool isShop,
    required bool isHomeBuilding,
  }) {
    final w = engine.W;
    final h = engine.H;
    final wallTop = isShop ? shopWallTop : homeWallTop;
    final wallBot = isShop ? shopWallBot : homeWallBot;
    final trim = isShop ? shopTrim : homeTrim;
    final floorA = isShop ? shopFloorA : homeFloorA;
    final floorB = isShop ? shopFloorB : homeFloorB;

    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (y < wallH) {
          final grad = (y / wallH) + (engine.bayerAt(x, y) - 0.5) * 0.25;
          engine.pix[row + x] = grad > 0.55 ? wallBot : wallTop;
          engine.zb[row + x] = 0.0;
        } else if (y < wallH + 6) {
          engine.pix[row + x] = y == wallH ? outline : trim;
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
      fillRect(engine, wx - 2, wy - 2, ww + 4, wh + 4, woodDark);
      fillRect(engine, wx, wy, ww, wh, windowSky);
      fillRect(engine, wx + 3, wy + 4, 10, 12, windowGlass);
      fillRect(engine, wx + ww ~/ 2 - 1, wy, 2, wh, woodDark);
      fillRect(engine, wx, wy + wh ~/ 2 - 1, ww, 2, woodDark);

      // Cozy floor rug near center of home room.
      final rugW = (w * 0.44).round();
      const rugH = 44;
      final rx = (w - rugW) ~/ 2;
      final ry = clampInt((h * 0.65).round(), wallH + 16, h - rugH - 16);
      fillRect(engine, rx - 1, ry - 1, rugW + 2, rugH + 2, woodDark);
      fillRect(engine, rx, ry, rugW, rugH, teal);
      fillRect(engine, rx + 4, ry + 4, rugW - 8, rugH - 8, tealLight);
      fillRect(engine, rx + 8, ry + 8, rugW - 16, rugH - 16, teal);
    }

    if (isShop) {
      // Back wall shelf behind clerk.
      final shelfX = (w * 0.14).round();
      final shelfW = (w * 0.72).round();
      final shelfY = clampInt(wallH - 54, 52, wallH - 22);
      fillRect(engine, shelfX, shelfY, shelfW, 5, woodDark);
      fillRect(engine, shelfX + 2, shelfY + 1, shelfW - 4, 3, woodLight);
      fillRect(engine, shelfX, shelfY + 24, shelfW, 5, woodDark);
      fillRect(engine, shelfX + 2, shelfY + 25, shelfW - 4, 3, woodLight);

      // Shop counter near counter spot.
      final counterSpot = layout.spots['counter'];
      final cy = counterSpot != null
          ? (counterSpot.y - 12).round()
          : (wallH + 28);
      final cw = (w * 0.76).round();
      final cx = clampInt(
        ((counterSpot?.x ?? w / 2) - cw / 2).round(),
        8,
        w - cw,
      );
      fillRect(engine, cx - 1, cy - 1, cw + 2, 24, outline);
      fillRect(engine, cx, cy, cw, 6, woodTop);
      fillRect(engine, cx, cy + 6, cw, 16, woodMid);
      fillRect(engine, cx + 4, cy + 8, cw - 8, 10, woodDark);
    }

    // Door frame at door spot.
    final doorSpot = layout.spots['door'];
    if (doorSpot != null) {
      final dx = clampInt((doorSpot.x - 14).round(), 4, w - 32);
      final dy = clampInt((doorSpot.y - 14).round(), wallH, h - 22);
      fillRect(engine, dx - 2, dy - 2, 32, 18, outline);
      fillRect(engine, dx, dy, 28, 14, woodDark);
      fillRect(engine, dx + 3, dy + 2, 22, 10, woodMid);
    }

    // Sign plaque backing behind each sign anchor.
    for (final anchor in layout.signAnchors) {
      final sx = clampInt(anchor.x.round(), 0, w - 4);
      final sy = clampInt(anchor.y.round(), 0, h - 4);
      final sw = clampInt(anchor.w.round(), 4, w - sx);
      final sh = clampInt(anchor.h.round(), 4, h - sy);
      fillRect(engine, sx - 2, sy - 2, sw + 4, sh + 4, outline);
      fillRect(engine, sx - 1, sy - 1, sw + 2, sh + 2, signFrame);
      fillRect(engine, sx, sy, sw, sh, signBacking);
    }
  }

  /// Paints the morning sky band (`0..skyH`) for an outdoor plaza scene.
  static void paintPlazaSky({required PpEngine engine, required int skyH}) {
    final w = engine.W;
    final clampedSkyH = clampInt(skyH, 0, engine.H);
    for (var y = 0; y < clampedSkyH; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final grad =
            (y / math.max(1, skyH)) + (engine.bayerAt(x, y) - 0.5) * 0.3;
        engine.pix[row + x] = grad > 0.52 ? plazaSkyBot : plazaSkyTop;
        engine.zb[row + x] = 0.0;
      }
    }
  }

  /// Paints outdoor plaza sky, cobblestone floor, central fountain, shade
  /// trees, lamp posts, and sign plaque backings into [engine].
  static void paintPlazaArchitecture({
    required PpEngine engine,
    required TownRoomLayout layout,
    required int skyH,
    bool paintSky = true,
  }) {
    final w = engine.W;
    final h = engine.H;
    if (paintSky) {
      paintPlazaSky(engine: engine, skyH: skyH);
    }
    for (var y = math.max(0, skyH); y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (y < skyH + 6) {
          engine.pix[row + x] = (y == skyH) ? plazaTreeDark : plazaTreeMid;
          engine.zb[row + x] = 0.0;
        } else {
          final tileX = x ~/ 10;
          final tileY = (y - skyH) ~/ 8;
          final alt = ((tileX + tileY) & 1) == 0;
          engine.pix[row + x] = alt ? plazaStoneA : plazaStoneB;
          engine.zb[row + x] = 0.0;
        }
      }
    }

    // Perimeter shade hedges/trees & lamp posts.
    final treeSpot = Buf(28, 34);
    treeSpot.rect(11, 20, 6, 12, woodDark);
    treeSpot.ell(14, 14, 12, 11, [plazaTreeDark, plazaTreeMid, plazaTreeLight]);
    final treeSprite = treeSpot.outline(outline).done();
    blitSprite(engine, treeSprite, 8, math.max(4, skyH - 18));
    blitSprite(engine, treeSprite, math.max(8, w - 36), math.max(4, skyH - 18));

    // Lamp posts flanking plaza center.
    final lxLeft = clampInt((w * 0.32).round(), 8, w - 12);
    final lxRight = clampInt((w * 0.68).round(), 8, w - 12);
    final lampY = clampInt(skyH + 6, 12, h - 24);
    fillRect(engine, lxLeft, lampY - 14, 2, 16, woodDark);
    fillRect(engine, lxLeft - 1, lampY - 17, 4, 4, amberSoft);
    fillRect(engine, lxRight, lampY - 14, 2, 16, woodDark);
    fillRect(engine, lxRight - 1, lampY - 17, 4, 4, amberSoft);

    // Central pixel fountain when spot exists.
    final fountainSpot = layout.spots['fountain'];
    if (fountainSpot != null) {
      final fb = Buf(40, 28);
      fb.ell(20, 17, 17, 9, [ceramicShade, ceramic]);
      fb.ell(20, 15, 13, 6, [waterBlue, waterLight]);
      fb.rect(17, 6, 6, 10, ceramicShade);
      fb.ell(20, 5, 7, 3, [waterLight, cream]);
      final fs = fb.outline(outline).done();
      blitSprite(
        engine,
        fs,
        clampInt((fountainSpot.x - 20).round(), 4, w - 44),
        clampInt((fountainSpot.y - 16).round(), 4, h - 32),
      );
    }

    // Sign plaque backing behind each sign anchor.
    for (final anchor in layout.signAnchors) {
      final sx = clampInt(anchor.x.round(), 0, w - 4);
      final sy = clampInt(anchor.y.round(), 0, h - 4);
      final sw = clampInt(anchor.w.round(), 4, w - sx);
      final sh = clampInt(anchor.h.round(), 4, h - sy);
      fillRect(engine, sx - 2, sy - 2, sw + 4, sh + 4, outline);
      fillRect(engine, sx - 1, sy - 1, sw + 2, sh + 2, signFrame);
      fillRect(engine, sx, sy, sw, sh, signBacking);
    }
  }

  /// Marks walkable ground pixels in [engine] below [wallH].
  static void markGround(PpEngine engine, TownRoomRuntime runtime, int wallH) {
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

  /// Fills a clamped rectangle in [engine.pix].
  static void fillRect(PpEngine engine, int x, int y, int w, int h, int color) {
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

  /// Resolves the visual prop category from tags, IDs, and need area.
  static TownPropKind classifyProp({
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
      return TownPropKind.bed;
    }
    if (tags.contains('bills') || tags.contains('mail')) {
      return TownPropKind.bills;
    }
    if (tags.contains('fridge')) {
      return TownPropKind.fridge;
    }
    if (tags.contains('dishes') || tags.contains('dish')) {
      return TownPropKind.dishes;
    }
    if (tags.contains('lamp') ||
        tags.contains('light') ||
        tags.contains('enables:light')) {
      return TownPropKind.lamp;
    }
    if (tags.contains('fan') ||
        tags.contains('cooling') ||
        tags.contains('enables:cooling')) {
      return TownPropKind.fan;
    }
    if (tags.contains('radio') ||
        tags.contains('music') ||
        tags.contains('enables:music')) {
      return TownPropKind.radio;
    }
    if (tags.contains('table')) {
      return TownPropKind.table;
    }
    if (tags.contains('bench')) {
      return TownPropKind.bench;
    }
    if (tags.contains('tree')) {
      return TownPropKind.tree;
    }
    if (tags.contains('flower')) {
      return TownPropKind.flower;
    }
    if (tags.contains('fountain')) {
      return TownPropKind.fountain;
    }
    if (tags.contains('cart')) {
      return TownPropKind.cart;
    }
    if (tags.contains('guitar')) {
      return TownPropKind.guitar;
    }
    if (tags.contains('umbrella')) {
      return TownPropKind.umbrella;
    }
    if (tags.contains('drink')) {
      return TownPropKind.drink;
    }
    if (tags.contains('food')) {
      return (stableHash(id) % 2 == 0)
          ? TownPropKind.bread
          : TownPropKind.foodBowl;
    }

    // 2. Fall back to id / itemId tokens.
    if (lower.contains('bed')) return TownPropKind.bed;
    if (lower.contains('bill') || lower.contains('mail')) {
      return TownPropKind.bills;
    }
    if (lower.contains('lamp') || lower.contains('light')) {
      return TownPropKind.lamp;
    }
    if (lower.contains('fridge')) return TownPropKind.fridge;
    if (lower.contains('dish')) return TownPropKind.dishes;
    if (lower.contains('radio')) return TownPropKind.radio;
    if (lower.contains('fan')) return TownPropKind.fan;
    if (lower.contains('table')) return TownPropKind.table;
    if (lower.contains('bench')) return TownPropKind.bench;
    if (lower.contains('tree')) return TownPropKind.tree;
    if (lower.contains('flower')) return TownPropKind.flower;
    if (lower.contains('fountain')) return TownPropKind.fountain;
    if (lower.contains('cart') ||
        lower.contains('shaved_ice') ||
        lower.contains('ice_cream')) {
      return TownPropKind.cart;
    }
    if (lower.contains('guitar')) return TownPropKind.guitar;
    if (lower.contains('umbrella')) return TownPropKind.umbrella;

    // 3. Fall back to area, then broader home/furniture tags, then generic.
    switch (item?.area) {
      case NeedArea.tired:
        return TownPropKind.bed;
      case NeedArea.bills:
        return TownPropKind.bills;
      case NeedArea.messyHome:
        return TownPropKind.table;
      case NeedArea.hungry:
        return TownPropKind.bread;
      case NeedArea.lonely:
      case null:
        break;
    }

    if (tags.contains('furniture') ||
        tags.contains('home_item') ||
        tags.any((t) => t.startsWith('enables:'))) {
      return TownPropKind.table;
    }
    if (tags.contains('home')) {
      return TownPropKind.generic;
    }
    return TownPropKind.generic;
  }

  /// Draws a static prop of [kind] inside [rect] on [engine].
  static void drawPropIntoEngine({
    required PpEngine engine,
    required TownPicRect rect,
    required TownPropKind kind,
    required String seedKey,
  }) {
    final rw = math.max(12, rect.w.round());
    final rh = math.max(12, rect.h.round());
    final b = Buf(rw, rh);

    switch (kind) {
      case TownPropKind.bed:
        b.rect(1, 2, rw - 2, rh - 4, woodDark);
        b.rect(2, 3, rw - 4, rh - 6, woodMid);
        b.rect(4, 5, rw - 8, 9, cream);
        b.rect(4, 15, rw - 8, rh - 20, teal);
        b.rect(5, 16, rw - 10, 4, tealLight);
      case TownPropKind.table:
        b.rect(2, 3, rw - 4, 9, woodTop);
        b.rect(2, 12, rw - 4, 4, woodMid);
        b.rect(4, 16, 4, rh - 18, woodDark);
        b.rect(rw - 8, 16, 4, rh - 18, woodDark);
      case TownPropKind.lamp:
        final cx = rw ~/ 2;
        b.rect(cx - 5, 2, 10, 8, amberSoft);
        b.rect(cx - 4, 3, 8, 6, amber);
        b.rect(cx - 1, 10, 2, rh - 14, woodDark);
        b.rect(cx - 4, rh - 5, 8, 3, woodMid);
      case TownPropKind.bills:
        b.rect(2, 3, rw - 5, rh - 6, creamShade);
        b.rect(4, 2, rw - 6, rh - 6, mailWhite);
        b.rect(6, 5, rw - 10, 2, amber);
      case TownPropKind.fridge:
        b.rect(2, 1, rw - 4, rh - 2, fridgeRim);
        b.rect(3, 2, rw - 6, rh - 4, cream);
        b.rect(4, rh ~/ 2, rw - 8, 2, fridgeRim);
      case TownPropKind.dishes:
        b.ell(rw / 2, rh / 2 + 2, rw * 0.36, rh * 0.28, [
          ceramicShade,
          ceramic,
        ]);
        b.ell(rw / 2 - 2, rh / 2 - 2, rw * 0.28, rh * 0.2, [
          ceramicShade,
          ceramic,
        ]);
      case TownPropKind.radio:
        b.rect(2, 4, rw - 4, rh - 7, woodDark);
        b.rect(4, 6, rw - 8, rh - 11, teal);
        b.rect(6, 8, 6, 6, amberSoft);
        b.line(rw - 5, 4, rw - 3, 1, creamShade);
      case TownPropKind.fan:
        final cx = rw / 2;
        final cy = rh * 0.42;
        b.ell(cx, cy, rw * 0.32, rh * 0.3, [fridgeRim, cream]);
        b.rect(rw ~/ 2 - 1, (rh * 0.72).round(), 2, rh ~/ 5, woodDark);
        b.rect(rw ~/ 2 - 4, rh - 4, 8, 2, woodDark);
      case TownPropKind.bread:
        b.ell(rw / 2, rh / 2 + 1, rw * 0.36, rh * 0.32, [
          breadCrust,
          breadLight,
        ]);
        b.line(rw * 0.36, rh * 0.38, rw * 0.48, rh * 0.54, woodDark);
        b.line(rw * 0.54, rh * 0.38, rw * 0.66, rh * 0.54, woodDark);
      case TownPropKind.drink:
        final bw = math.max(8, (rw * 0.42).round());
        final bx = (rw - bw) ~/ 2;
        b.rect(bx + 2, 2, math.max(4, bw - 4), 4, cream);
        b.rect(bx, 6, bw, rh - 9, waterBlue);
        b.rect(bx + 2, 8, math.max(2, bw - 4), 4, waterLight);
      case TownPropKind.foodBowl:
        b.ell(rw / 2, rh * 0.56, rw * 0.38, rh * 0.3, [ceramicShade, ceramic]);
        b.ell(rw / 2, rh * 0.46, rw * 0.28, rh * 0.18, [soupOrange, amberSoft]);
      case TownPropKind.bench:
        b.rect(2, 5, rw - 4, 6, woodLight);
        b.rect(2, 12, rw - 4, 5, woodTop);
        b.rect(4, 17, 4, rh - 19, woodDark);
        b.rect(rw - 8, 17, 4, rh - 19, woodDark);
      case TownPropKind.tree:
        b.rect(rw ~/ 2 - 3, rh ~/ 2, 6, rh ~/ 2 - 2, woodDark);
        b.ell(rw / 2, rh * 0.36, rw * 0.38, rh * 0.32, [
          plazaTreeDark,
          plazaTreeMid,
          plazaTreeLight,
        ]);
      case TownPropKind.flower:
        b.rect(rw ~/ 2 - 1, rh ~/ 2, 2, rh ~/ 2 - 2, plazaTreeMid);
        b.ell(rw / 2, rh * 0.38, rw * 0.28, rh * 0.24, [rose, amberSoft]);
      case TownPropKind.fountain:
        b.ell(rw / 2, rh * 0.60, rw * 0.40, rh * 0.28, [ceramicShade, ceramic]);
        b.ell(rw / 2, rh * 0.52, rw * 0.30, rh * 0.18, [waterBlue, waterLight]);
        b.rect(
          rw ~/ 2 - 2,
          (rh * 0.25).round(),
          4,
          (rh * 0.26).round(),
          ceramic,
        );
      case TownPropKind.cart:
        b.rect(3, 5, rw - 6, rh - 10, cream);
        b.rect(3, 5, rw - 6, 6, teal);
        b.rect(5, 7, 6, 3, amberSoft);
        b.ell(6, rh - 4, 3, 3, [woodDark]);
        b.ell(rw - 7, rh - 4, 3, 3, [woodDark]);
      case TownPropKind.guitar:
        b.rect(rw ~/ 2 - 1, 2, 2, rh ~/ 2, woodDark);
        b.ell(rw / 2, rh * 0.62, rw * 0.28, rh * 0.24, [
          breadCrust,
          breadLight,
        ]);
        b.ell(rw / 2, rh * 0.60, 2, 2, [woodDark]);
      case TownPropKind.umbrella:
        b.rect(rw ~/ 2 - 1, rh ~/ 2, 2, rh ~/ 2 - 2, woodDark);
        b.ell(rw / 2, rh * 0.36, rw * 0.42, rh * 0.22, [amber, amberSoft]);
      case TownPropKind.generic:
        final palette = switch (stableHash(seedKey) % 4) {
          0 => [amber, amberSoft],
          1 => [teal, tealLight],
          2 => [waterBlue, waterLight],
          _ => [breadCrust, breadLight],
        };
        b.ell(rw / 2, rh / 2, rw * 0.32, rh * 0.32, palette);
    }

    final sprite = b.outline(outline).done();
    blitSprite(engine, sprite, rect.x.round(), rect.y.round());
  }

  /// Window sky sprite (`34x38`) for Home's window during non-morning blocks.
  static Sprite buildWindowSkyOverlaySprite(TownTimeBlock block) {
    const ww = 34;
    const wh = 38;
    final b = Buf(ww, wh);
    final (top, bot) = switch (block) {
      TownTimeBlock.morning => (windowSky, windowGlass),
      TownTimeBlock.midday => (plazaMiddayTop, plazaMiddayBot),
      TownTimeBlock.afternoon => (plazaAfternoonTop, plazaAfternoonBot),
      TownTimeBlock.evening => (plazaSunsetTop, plazaSunsetBot),
      TownTimeBlock.night => (plazaNightTop, plazaNightBot),
    };
    b.grad(0, 0, ww, wh, [top, bot]);
    if (block == TownTimeBlock.night) {
      b.px(7, 8, cream);
      b.px(25, 11, cream);
      b.ell(22, 10, 3, 3, [amberSoft, cream]);
    } else if (block == TownTimeBlock.evening) {
      b.ell(24, 24, 4, 4, [amber, amberSoft]);
    } else {
      b.rect(3, 4, 10, 10, windowGlass);
    }
    b.rect(ww ~/ 2 - 1, 0, 2, wh, woodDark);
    b.rect(0, wh ~/ 2 - 1, ww, 2, woodDark);
    return b.done();
  }

  /// Outdoor sky sprite for Plaza scenes across non-morning time blocks.
  ///
  /// When [skyMask] is provided (row-major `width * height`, `1` for exposed
  /// sky pixels and `0` for baked props/signs), masked-out pixels remain
  /// transparent (`0x00000000`) so baked clouds, wind, trees, and signs stay
  /// visible beneath time-block transitions.
  static Sprite buildPlazaSkyOverlaySprite(
    int width,
    int height,
    TownTimeBlock block, {
    Uint8List? skyMask,
  }) {
    final sw = math.max(16, width);
    final sh = math.max(16, height);
    final b = Buf(sw, sh);
    final (top, bot) = switch (block) {
      TownTimeBlock.morning => (plazaSkyTop, plazaSkyBot),
      TownTimeBlock.midday => (plazaMiddayTop, plazaMiddayBot),
      TownTimeBlock.afternoon => (plazaAfternoonTop, plazaAfternoonBot),
      TownTimeBlock.evening => (plazaSunsetTop, plazaSunsetBot),
      TownTimeBlock.night => (plazaNightTop, plazaNightBot),
    };
    b.grad(0, 0, sw, sh, [top, bot]);
    if (block == TownTimeBlock.night) {
      for (var i = 0; i < 14; i++) {
        final sx = (i * 31 + 9) % math.max(4, sw - 4);
        final sy = 4 + (i * 17 + 3) % math.max(4, sh - 8);
        b.px(sx, sy, cream);
      }
      b.ell(sw - 24, 16, 5, 5, [amberSoft, cream]);
    } else if (block == TownTimeBlock.evening) {
      b.ell(sw * 0.78, math.max(10, sh - 14), 7, 7, [amber, amberSoft]);
    } else {
      b.ell(sw * 0.25, 16, 6, 6, [amber, amberSoft]);
    }
    final sprite = b.done();
    if (skyMask != null) {
      for (var y = 0; y < sh; y++) {
        for (var x = 0; x < sw; x++) {
          final maskIdx = y * width + x;
          final keep =
              x < width &&
              y < height &&
              maskIdx < skyMask.length &&
              skyMask[maskIdx] != 0;
          if (!keep) {
            sprite.px[y * sw + x] = 0x00000000;
          }
        }
      }
    }
    return sprite;
  }

  /// Striped cart umbrella sprite for Plaza overlays.
  static Sprite buildUmbrellaOverlaySprite() {
    final b = Buf(34, 24);
    b.rect(16, 10, 2, 12, woodDark);
    b.ell(17, 8, 15, 6, [teal, amberSoft]);
    b.rect(6, 5, 4, 6, cream);
    b.rect(15, 5, 4, 6, amber);
    b.rect(24, 5, 4, 6, cream);
    return b.outline(outline).done();
  }

  /// Alpha-blends [sprite] onto [engine.pix] at `(x, y)`.
  static void blitSprite(PpEngine engine, Sprite sprite, int x, int y) {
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

  static Sprite buildOpenEmptyFridgeSprite() {
    final b = Buf(24, 34);
    b.rect(1, 1, 14, 32, fridgeRim);
    b.rect(2, 2, 12, 30, fridgeCold);
    b.rect(3, 12, 10, 1, fridgeRim);
    b.rect(3, 21, 10, 1, fridgeRim);
    // Swung-open door to the side.
    b.rect(15, 2, 7, 30, cream);
    b.rect(16, 4, 5, 26, creamShade);
    return b.outline(outline).done();
  }

  static Sprite buildRumpledBedOverlaySprite() {
    final b = Buf(40, 26);
    b.rect(2, 4, 36, 18, teal);
    // Rumpled blanket folds.
    b.rect(4, 6, 14, 7, cream);
    b.rect(10, 11, 22, 8, tealLight);
    b.rect(22, 7, 12, 6, creamShade);
    return b.outline(outline).done();
  }

  static Sprite buildDirtyDishesSprite() {
    final b = Buf(22, 18);
    b.ell(11, 12, 8, 4, [ceramicShade, ceramic]);
    b.ell(9, 8, 7, 3.5, [ceramicShade, ceramic]);
    b.ell(13, 5, 6, 3, [soupOrange, ceramic]);
    return b.outline(outline).done();
  }

  static Sprite buildUnopenedMailSprite() {
    final b = Buf(20, 16);
    b.rect(1, 4, 15, 10, creamShade);
    b.rect(3, 2, 15, 10, mailWhite);
    b.line(3, 2, 10, 7, fridgeRim);
    b.line(18, 2, 10, 7, fridgeRim);
    b.rect(9, 6, 3, 3, amber);
    return b.outline(outline).done();
  }

  static Sprite buildOpenDoorSprite() {
    final b = Buf(24, 18);
    b.rect(2, 2, 20, 14, skyHighlight);
    b.rect(16, 2, 6, 14, woodMid);
    return b.outline(outline).done();
  }

  static Sprite buildFanOverlaySprite({required bool active}) {
    final b = Buf(22, 22);
    b.ell(11, 10, 8, 8, [fridgeRim, cream]);
    if (active) {
      b.line(5, 10, 17, 10, skyHighlight);
      b.line(11, 4, 11, 16, skyHighlight);
    }
    return b.outline(outline).done();
  }

  static Sprite buildActiveGlowSprite() {
    final b = Buf(16, 16);
    b.px(7, 2, amberSoft);
    b.px(8, 2, amberSoft);
    b.px(4, 6, amber);
    b.px(11, 6, amber);
    b.px(7, 10, amberSoft);
    b.rect(5, 4, 6, 5, amberSoft);
    return b.done();
  }

  static Sprite buildPlacedPropSprite(TownPropKind kind, int w, int h) {
    final bw = clampInt(w, 16, 48);
    final bh = clampInt(h, 16, 40);
    final b = Buf(bw, bh);
    switch (kind) {
      case TownPropKind.radio:
        b.rect(2, 4, bw - 4, bh - 7, woodDark);
        b.rect(4, 6, bw - 8, bh - 11, teal);
        b.rect(6, 8, 6, 6, amberSoft);
        b.line(bw - 5, 4, bw - 3, 1, cream);
      case TownPropKind.fan:
        b.ell(bw / 2, bh * 0.42, bw * 0.34, bh * 0.32, [fridgeRim, cream]);
        b.rect(bw ~/ 2 - 1, (bh * 0.72).round(), 2, bh ~/ 4, woodDark);
        b.rect(bw ~/ 2 - 4, bh - 4, 8, 2, woodDark);
      case TownPropKind.lamp:
        b.rect(bw ~/ 2 - 5, 2, 10, 8, amberSoft);
        b.rect(bw ~/ 2 - 1, 10, 2, bh - 13, woodDark);
        b.rect(bw ~/ 2 - 4, bh - 4, 8, 2, woodMid);
      case TownPropKind.table:
        b.rect(2, 3, bw - 4, 8, woodTop);
        b.rect(2, 11, bw - 4, 4, woodMid);
        b.rect(4, 15, 3, bh - 17, woodDark);
        b.rect(bw - 7, 15, 3, bh - 17, woodDark);
      default:
        b.rect(2, 3, bw - 4, bh - 6, teal);
        b.rect(4, 5, bw - 8, bh - 10, tealLight);
    }
    return b.outline(outline).done();
  }

  static Sprite buildItemIconSprite(TownItem item) {
    final b = Buf(18, 18);
    final kind = classifyProp(id: item.id, itemId: item.id, item: item);
    switch (kind) {
      case TownPropKind.bread:
        b.ell(9, 10, 6, 4.5, [breadCrust, breadLight]);
      case TownPropKind.drink:
        b.rect(6, 3, 6, 12, waterBlue);
        b.rect(7, 4, 4, 3, waterLight);
      case TownPropKind.foodBowl:
        b.ell(9, 11, 6, 4, [ceramicShade, ceramic]);
        b.ell(9, 9, 4.5, 2.5, [soupOrange, amberSoft]);
      case TownPropKind.radio:
        b.rect(3, 5, 12, 9, teal);
        b.rect(5, 7, 4, 4, amberSoft);
      case TownPropKind.fan:
        b.ell(9, 8, 5, 5, [fridgeRim, cream]);
        b.rect(8, 13, 2, 3, woodDark);
      default:
        b.ell(9, 9, 5.5, 5.5, [amber, amberSoft]);
    }
    return b.outline(outline).done();
  }

  static Sprite buildNeedIconSprite(NeedArea area) {
    final b = Buf(14, 14);
    switch (area) {
      case NeedArea.hungry:
        b.ell(7, 9, 5, 3, [amber, amberSoft]);
        b.px(5, 3, cream);
        b.px(9, 3, cream);
      case NeedArea.tired:
        for (var py = 2; py <= 11; py++) {
          for (var px = 2; px <= 11; px++) {
            final d1 = (px - 6) * (px - 6) + (py - 7) * (py - 7);
            final d2 = (px - 8) * (px - 8) + (py - 5.5) * (py - 5.5);
            if (d1 <= 20 && d2 > 12) {
              b.px(px, py, skyHighlight);
            }
          }
        }
      case NeedArea.messyHome:
        b.line(3, 11, 10, 3, woodLight);
        b.rect(2, 9, 5, 3, amberSoft);
      case NeedArea.bills:
        b.rect(2, 4, 10, 7, mailWhite);
        b.line(2, 4, 7, 8, amber);
        b.line(12, 4, 7, 8, amber);
      case NeedArea.lonely:
        b.ell(7, 7, 5, 4.5, [rose, cream]);
        b.rect(6, 6, 2, 2, rose);
    }
    return b.outline(outline).done();
  }

  static Uint32List composeCharacter({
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
    return drawProceduralCharacter(
      dst: dst,
      isClerk: false,
      frameIndex: frameIndex,
    );
  }

  static Sprite composeNpcSprite({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required int frameIndex,
    CreatorDirection direction = CreatorDirection.front,
    TownNpcPose pose = TownNpcPose.idle,
    bool warmReaction = false,
  }) {
    final Uint32List basePx;
    if (spritePack != null && spritePack.bodies.isNotEmpty) {
      basePx = CharacterCompositor.compose(
        pack: spritePack,
        rawAppearance: appearance,
        direction: direction,
        pose: pose == TownNpcPose.walk ? CreatorPose.walk : CreatorPose.idle,
        frameIndex: frameIndex,
      );
    } else {
      basePx = drawProceduralCharacter(
        dst: Uint32List(48 * 64),
        isClerk: true,
        frameIndex: frameIndex,
      );
    }

    if (pose == TownNpcPose.kneeling) {
      return applyKneelingPoseToSpriteCopy(basePx, warmReaction: warmReaction);
    }

    if (pose == TownNpcPose.waving || warmReaction) {
      final copy = Uint32List.fromList(basePx);
      _paintWarmSparkleAccent(copy, 48, 64);
      return Sprite(48, 64, copy);
    }

    return Sprite(48, 64, basePx);
  }

  /// Transforms a standing 48x64 sprite buffer into a visibly distinct kneeling
  /// pose (upper body shifted 8px down to kid eye level, lower legs tucked),
  /// optionally adding a warm rose/amber heart sparkle when [warmReaction] is
  /// true.
  static Sprite applyKneelingPoseToSpriteCopy(
    Uint32List src, {
    bool warmReaction = false,
  }) {
    const w = 48;
    const h = 64;
    final out = Uint32List(w * h);

    // Shift upper body (y < 36) down by 8px to kid eye level.
    for (var y = 0; y < 36; y++) {
      final dstY = y + 8;
      if (dstY >= h) continue;
      final srcRow = y * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) {
          out[dstRow + x] = px;
        }
      }
    }

    // Tuck lower legs (y = 36..59) compactly into rows 44..55.
    for (var dstY = 44; dstY < 56; dstY++) {
      final srcY = 36 + ((dstY - 44) * 2);
      if (srcY >= h) break;
      final srcRow = srcY * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) {
          out[dstRow + x] = px;
        }
      }
    }

    if (warmReaction) {
      _paintWarmSparkleAccent(out, w, h);
    }
    return Sprite(w, h, out);
  }

  static void _paintWarmSparkleAccent(Uint32List px, int w, int h) {
    void dot(int x, int y, int color) {
      if (x >= 0 && x < w && y >= 0 && y < h) {
        px[y * w + x] = color;
      }
    }

    // Small rose heart + golden sparkle near upper shoulder/head.
    const cx = 37;
    const cy = 15;
    dot(cx - 2, cy - 1, rose);
    dot(cx - 1, cy - 2, rose);
    dot(cx + 1, cy - 2, rose);
    dot(cx + 2, cy - 1, rose);
    dot(cx - 2, cy, rose);
    dot(cx - 1, cy - 1, rose);
    dot(cx, cy - 1, rose);
    dot(cx + 1, cy - 1, rose);
    dot(cx + 2, cy, rose);
    dot(cx - 1, cy, rose);
    dot(cx, cy, rose);
    dot(cx + 1, cy, rose);
    dot(cx, cy + 1, rose);

    dot(cx - 4, cy - 4, amberSoft);
    dot(cx - 5, cy - 4, amber);
    dot(cx - 3, cy - 4, amber);
    dot(cx - 4, cy - 5, amber);
    dot(cx - 4, cy - 3, amber);
  }

  static Uint32List drawProceduralCharacter({
    required Uint32List dst,
    required bool isClerk,
    required int frameIndex,
  }) {
    final b = Buf(48, 64);
    final bob = frameIndex % 2 == 1 ? 1 : 0;
    final shirt = isClerk ? mint : teal;
    final hair = isClerk ? creamShade : woodDark;

    b.ell(24, 18 + bob, 6, 6, [_skinFallback]);
    b.ell(24, 14 + bob, 6.5, 4, [hair]);
    b.px(22, 18 + bob, outline);
    b.px(26, 18 + bob, outline);
    b.rect(18, 25 + bob, 12, 16, shirt);
    if (isClerk) {
      b.rect(20, 29 + bob, 8, 12, cream);
    }
    b.rect(19, 41, 4, 14, _pantsFallback);
    b.rect(25, 41, 4, 14, _pantsFallback);
    b.rect(18, 55, 5, 3, woodDark);
    b.rect(25, 55, 5, 3, woodDark);

    final sprite = b.outline(outline).done();
    dst.setAll(0, sprite.px);
    return dst;
  }

  static Sprite applySlumpToSpriteCopy(Uint32List src, SlumpTier tier) {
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

  static Sprite buildHighlightBracketSprite(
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

  static Sprite buildHeldItemBadgeSprite(Sprite itemSprite) {
    final b = Buf(22, 22);
    b.ell(11, 11, 10, 10, [amberSoft, cream]);
    final out = b.outline(outline).done();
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

  static Sprite buildSparkleBurstSprite(int w, int h, {required int animTick}) {
    final bw = math.max(12, w);
    final bh = math.max(12, h);
    final b = Buf(bw, bh);
    final phase = animTick % 2;
    void star(int cx, int cy) {
      b.px(cx, cy, cream);
      b.px(cx - 1, cy, amberSoft);
      b.px(cx + 1, cy, amberSoft);
      b.px(cx, cy - 1, amberSoft);
      b.px(cx, cy + 1, amberSoft);
      if (phase == 1) {
        b.px(cx - 2, cy, amber);
        b.px(cx + 2, cy, amber);
        b.px(cx, cy - 2, amber);
        b.px(cx, cy + 2, amber);
      }
    }

    star(3, 3 + phase);
    star(bw - 4, 4 - phase);
    star(bw ~/ 2, bh - 4 - phase);
    return b.done();
  }
}
