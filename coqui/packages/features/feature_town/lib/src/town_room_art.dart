import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_npc_poses.dart';

/// Picture-space bounding rectangle (`x`, `y`, `w`, `h`).
typedef TownPicRect = ({double x, double y, double w, double h});

/// Visual room architecture archetype.
enum TownRoomArchetype { home, shop, plaza }

/// Pose for NPC sprite composition in room scenes.
enum TownNpcPose {
  idle,
  walk,
  kneeling,
  pointing,
  kneelingPoint,
  waving,
  scoldingWarm,
}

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
  /// Fraction of seated sprite height corresponding to the hip/cushion anchor.
  static const double seatedHipAnchorRatio = 0.78;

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
  static final int juiceOrange = hexColour('#F69620');
  static final int juiceOrangeLight = hexColour('#FFC44C');
  static final int juiceMoustacheDark = hexColour('#A84200');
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

  static final RegExp _tokenSplitRe = RegExp(r'[^a-z0-9]+');

  static bool _hasWordToken(String value, String token) {
    for (final part in value.split(_tokenSplitRe)) {
      if (part == token) return true;
    }
    return false;
  }

  /// Whether tapping this touch area/item is an explicit bed/sleep
  /// interaction that should trigger [SleepAtHome].
  ///
  /// Unlike [classifyProp] (which falls back to [TownPropKind.bed] for visual
  /// art when `item.area == NeedArea.tired`), this never triggers Sleep from
  /// a `NeedArea.tired` fallback or a `'bedroom'` room-prefix substring.
  static bool isSleepInteractionProp({
    required String id,
    String? itemId,
    TownItem? item,
  }) {
    final tags = item?.tags ?? const <String>{};
    if (tags.contains('bed') ||
        tags.contains('enables:rest') ||
        tags.contains('enables:sleep')) {
      return true;
    }
    if (item != null && item.kind != ItemKind.word) {
      return false;
    }
    if (itemId != null) {
      final normalizedItemId = itemId.toLowerCase();
      if (normalizedItemId.startsWith('verb_') ||
          normalizedItemId.startsWith('phrase_')) {
        return false;
      }
      if (_hasWordToken(normalizedItemId, 'bed')) {
        return true;
      }
    }
    return _hasWordToken(id.toLowerCase(), 'bed');
  }

  static const Set<String> _closetPropAndItemIds = {
    'prop_mirror_stand',
    'prop_clothes_rack',
    'item_mirror',
    'item_clothes',
    'ta_fh_bedroom_clothes',
    'ta_fh_bathroom_mirror',
    'closet',
  };

  static const Set<String> _closetItemTags = {'mirror', 'closet', 'wardrobe'};

  /// Whether tapping this touch area/item is a mirror, closet, or wardrobe
  /// prop that should offer the Mirror & closet appearance editor action.
  static bool isClosetInteractionProp({
    required String id,
    String? itemId,
    TownItem? item,
  }) {
    final tags = item?.tags ?? const <String>{};
    if (tags.any(_closetItemTags.contains)) {
      return true;
    }
    final lowerId = id.toLowerCase();
    final lowerItemId = (itemId ?? '').toLowerCase();
    return _closetPropAndItemIds.contains(lowerId) ||
        _closetPropAndItemIds.contains(lowerItemId);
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

  static Sprite buildItemIconSprite(TownItem item) {
    final b = Buf(18, 18);
    switch (item.id) {
      case 'item_door':
        b.rect(4, 2, 10, 14, cream);
        b.rect(5, 3, 8, 12, woodMid);
        b.rect(6, 4, 6, 4, woodDark);
        b.rect(6, 10, 6, 4, woodDark);
        b.rect(11, 8, 2, 2, amber);
        b.px(11, 8, amberSoft);
        return b.outline(outline).done();
      case 'item_window':
        b.rect(2, 3, 3, 12, teal);
        b.px(3, 5, tealLight);
        b.px(3, 8, tealLight);
        b.px(3, 11, tealLight);
        b.rect(13, 3, 3, 12, teal);
        b.px(14, 5, tealLight);
        b.px(14, 8, tealLight);
        b.px(14, 11, tealLight);
        b.rect(5, 3, 8, 12, cream);
        b.rect(6, 4, 6, 10, skyHighlight);
        b.rect(7, 5, 1, 2, windowGlass);
        b.rect(5, 8, 8, 1, cream);
        b.rect(8, 3, 2, 12, cream);
        return b.outline(outline).done();
      case 'item_plant':
        b.rect(5, 11, 8, 2, woodLight);
        b.rect(6, 13, 6, 3, woodMid);
        b.ell(6, 9, 2.5, 2.0, [mint, tealLight]);
        b.ell(11, 9, 2.5, 2.0, [mint, tealLight]);
        b.ell(8.5, 7.5, 2.5, 2.5, [mint, tealLight]);
        b.ell(9, 4.5, 2.4, 2.0, [rose, cream]);
        b.px(9, 4, amberSoft);
        return b.outline(outline).done();
      case 'item_house':
        for (var i = 0; i < 5; i++) {
          b.rect(7 - i, 2 + i, 4 + i * 2, 1, i == 0 ? woodLight : woodMid);
        }
        b.rect(4, 7, 10, 8, cream);
        b.rect(4, 7, 10, 1, creamShade);
        b.rect(8, 10, 3, 5, woodDark);
        b.px(10, 12, amber);
        b.rect(5, 9, 2, 2, skyHighlight);
        return b.outline(outline).done();
      case 'item_grandmother':
      case 'item_grandparent':
        b.ell(9, 4.2, 3.0, 2.2, [amber, amberSoft]);
        b.ell(9, 7.5, 4.8, 3.5, [amber, amberSoft]);
        b.ell(9, 9.5, 4.0, 3.8, [creamShade, cream]);
        b.rect(5, 8, 3, 2, teal);
        b.px(6, 8, windowGlass);
        b.rect(10, 8, 3, 2, teal);
        b.px(11, 8, windowGlass);
        b.rect(8, 8, 2, 1, teal);
        b.rect(8, 11, 2, 1, rose);
        b.rect(5, 13, 8, 3, teal);
        return b.outline(outline).done();
      case 'item_juice':
        b.rect(5, 3, 8, 12, creamShade);
        b.rect(6, 4, 6, 10, cream);
        b.rect(6, 6, 6, 8, juiceOrange);
        b.rect(6, 6, 6, 1, juiceOrangeLight);
        b.px(7, 8, juiceOrangeLight);
        b.px(7, 9, juiceOrangeLight);
        return b.outline(outline).done();
      case 'item_water':
        b.rect(7, 2, 4, 2, waterBlue);
        b.rect(7, 4, 4, 1, cream);
        b.rect(5, 5, 8, 10, creamShade);
        b.rect(6, 6, 6, 8, cream);
        b.rect(6, 8, 6, 6, waterBlue);
        b.rect(6, 8, 6, 1, waterLight);
        return b.outline(outline).done();
    }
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
        // the player never wears the NPC-only apron, beard or mustache
        rawAppearance: CreatorCatalog.normalizePlayerAppearance(appearance),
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
    double? pointAngleRad,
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

    if (pose == TownNpcPose.pointing || pose == TownNpcPose.kneelingPoint) {
      return TownNpcPoses.applyPointingPoseToSpriteCopy(
        basePx,
        appearance: appearance,
        kneeling: pose == TownNpcPose.kneelingPoint,
        pointAngleRad: pointAngleRad,
        facingLeft: direction == CreatorDirection.left,
        warmReaction: warmReaction,
      );
    }

    if (pose == TownNpcPose.scoldingWarm) {
      return applyScoldingWarmPoseToSpriteCopy(
        basePx,
        warmReaction: warmReaction,
      );
    }

    if (pose == TownNpcPose.waving || warmReaction) {
      return composeWarmAccentCopy(basePx);
    }

    return Sprite(48, 64, basePx);
  }

  static Uint32List composeCharacter8({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required CharacterDirection8 direction,
    required CreatorPose pose,
    required int frameIndex,
    Uint32List? out,
  }) {
    final w = spritePack?.cellWidth ?? 48;
    final h = spritePack?.cellHeight ?? 64;
    final dst = out ?? Uint32List(w * h);
    if (spritePack != null && spritePack.bodies.isNotEmpty) {
      return CharacterCompositor.compose8(
        pack: spritePack,
        rawAppearance: CreatorCatalog.normalizePlayerAppearance(appearance),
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

  static Sprite composeNpcSprite8({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required int frameIndex,
    CharacterDirection8 direction = CharacterDirection8.front,
    TownNpcPose pose = TownNpcPose.idle,
    CharacterDirection8? stance,
    bool warmReaction = false,
    double? pointAngleRad,
  }) {
    final w = spritePack?.cellWidth ?? 48;
    final h = spritePack?.cellHeight ?? 64;
    final Uint32List basePx;
    if (spritePack != null && spritePack.bodies.isNotEmpty) {
      basePx = CharacterCompositor.compose8(
        pack: spritePack,
        rawAppearance: appearance,
        direction: direction,
        stance: stance,
        pose: pose == TownNpcPose.walk ? CreatorPose.walk : CreatorPose.idle,
        frameIndex: frameIndex,
      );
    } else {
      basePx = drawProceduralCharacter(
        dst: Uint32List(w * h),
        isClerk: true,
        frameIndex: frameIndex,
      );
    }

    if (pose == TownNpcPose.kneeling) {
      return applyKneelingPoseToSpriteCopy(
        basePx,
        w: w,
        h: h,
        warmReaction: warmReaction,
      );
    }

    if (pose == TownNpcPose.pointing || pose == TownNpcPose.kneelingPoint) {
      return TownNpcPoses.applyPointingPoseToSpriteCopy(
        basePx,
        appearance: appearance,
        w: w,
        h: h,
        kneeling: pose == TownNpcPose.kneelingPoint,
        pointAngleRad: pointAngleRad,
        facingLeft:
            direction == CharacterDirection8.left ||
            direction == CharacterDirection8.frontLeft ||
            direction == CharacterDirection8.backLeft,
        warmReaction: warmReaction,
      );
    }

    if (pose == TownNpcPose.scoldingWarm) {
      return applyScoldingWarmPoseToSpriteCopy(
        basePx,
        w: w,
        h: h,
        warmReaction: warmReaction,
      );
    }

    if (pose == TownNpcPose.waving || warmReaction) {
      return composeWarmAccentCopy(basePx, w: w, h: h);
    }

    return Sprite(w, h, basePx);
  }

  /// Returns a copy of [px] with the warm sparkle accent painted on top.
  static Sprite composeWarmAccentCopy(Uint32List px, {int w = 48, int h = 64}) {
    final copy = Uint32List.fromList(px);
    _paintWarmSparkleAccent(copy, w, h);
    return Sprite(w, h, copy);
  }

  static ({int minX, int maxX, int minY, int maxY})? _opaqueBounds(
    Uint32List px,
    int w,
    int h,
  ) {
    var minX = w;
    var maxX = -1;
    var minY = h;
    var maxY = -1;
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if ((px[row + x] >>> 24) == 0) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    return maxY < minY
        ? null
        : (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }

  /// Transforms a standing sprite buffer into a seated pose (upper body
  /// lowered onto the seat cushion, lower legs compressed underneath).
  static Sprite applySeatedPoseToSpriteCopy(
    Uint32List src, {
    CharacterDirection8 direction = CharacterDirection8.front,
    int w = 48,
    int h = 64,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
    final b = _opaqueBounds(src, w, h);
    if (b == null) return Sprite(w, h, Uint32List.fromList(src));
    final yTop = b.minY;
    final yBot = b.maxY;
    final figH = yBot - yTop + 1;
    final upperH = math.max(1, (figH * 0.62).round());
    final hipY = yTop + upperH;
    final rawLegH = math.max(1, yBot - hipY + 1);
    final legH = math.max(1, (rawLegH * 0.45).round());
    final seatedH = upperH + legH;
    final dstTop = math.max(0, yBot + 1 - seatedH);
    final out = Uint32List(w * h);

    for (var dy = 0; dy < upperH; dy++) {
      final srcY = yTop + dy;
      final dstY = dstTop + dy;
      if (srcY > yBot || dstY >= h) break;
      final srcRow = srcY * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) out[dstRow + x] = px;
      }
    }

    for (var dy = 0; dy < legH; dy++) {
      final dstY = dstTop + upperH + dy;
      if (dstY >= h) break;
      final bend = dy / math.max(1, legH - 1);
      final knee = bend < .42 ? bend / .42 : 1 - (bend - .42) * .7;
      final srcY =
          hipY +
          ((rawLegH - 1) *
                  (bend < .42 ? bend * 1.25 : .525 + (bend - .42) * .475 / .58))
              .round();
      final srcRow = srcY * w;
      final dstRow = dstY * w;
      // In profile the knees travel together toward the seat's front.
      final forward = switch (direction) {
        CharacterDirection8.left => -(knee * figH * .10).round(),
        CharacterDirection8.right => (knee * figH * .10).round(),
        _ => null,
      };
      final spread = (knee * figH * .036).round();
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        final nx =
            x + (forward ?? (x < (b.minX + b.maxX) / 2 ? -spread : spread));
        if ((px >>> 24) != 0 && nx >= 0 && nx < w) out[dstRow + nx] = px;
      }
    }

    return Sprite(w, h, out);
  }

  /// Transforms a standing sprite buffer into a horizontal lying pose (used on beds).
  static Sprite applyLyingPoseToSpriteCopy(
    Uint32List src, {
    int w = 48,
    int h = 64,
    bool headLeft = true,
    bool tuckedIn = false,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
    final b = _opaqueBounds(src, w, h);
    if (b == null) return Sprite(w, h, Uint32List.fromList(src));
    final figW = b.maxX - b.minX + 1;
    final figH = b.maxY - b.minY + 1;
    final out = Uint32List(w * h);
    final targetLen = math.min(w - 2, math.max(12, figH));
    final targetThick = math.min(h - 2, math.max(8, figW));
    final startX = ((w - targetLen) / 2).floor();
    final startY = math.max(0, h - targetThick - 2);
    for (var lx = 0; lx < targetLen; lx++) {
      if (tuckedIn && lx >= targetLen * .51) break;
      final sy = b.minY + (lx * figH) ~/ targetLen;
      final dstX = headLeft ? startX + lx : startX + targetLen - 1 - lx;
      for (var ly = 0; ly < targetThick; ly++) {
        final sx = b.minX + (ly * figW) ~/ targetThick;
        final dstY = startY + ly;
        final px = src[sy * w + sx];
        if ((px >>> 24) != 0) {
          out[dstY * w + dstX] = px;
        }
      }
    }
    return Sprite(w, h, out);
  }

  /// Transforms a standing sprite buffer into a visibly distinct kneeling
  /// pose (upper body shifted down to kid eye level, lower legs tucked),
  /// optionally adding a warm rose/amber heart sparkle when [warmReaction] is
  /// true.
  static Sprite applyKneelingPoseToSpriteCopy(
    Uint32List src, {
    int w = 48,
    int h = 64,
    bool warmReaction = false,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
    final b = _opaqueBounds(src, w, h);
    if (b == null) return Sprite(w, h, Uint32List.fromList(src));
    final figH = b.maxY - b.minY + 1;
    final upperH = math.max(1, (figH * 0.54).round());
    final splitY = b.minY + upperH;
    final rawLegH = math.max(1, b.maxY - splitY + 1);
    final tuckH = math.max(1, (rawLegH * 0.34).round());
    final tuckEnd = b.maxY + 1;
    final tuckStart = tuckEnd - tuckH;
    final upperTop = math.max(0, tuckStart - upperH);
    final out = Uint32List(w * h);

    for (var dy = 0; dy < upperH; dy++) {
      final srcY = b.minY + dy;
      final dstY = upperTop + dy;
      if (srcY >= h || dstY >= h) break;
      final srcRow = srcY * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) out[dstRow + x] = px;
      }
    }

    for (var dy = 0; dy < tuckH; dy++) {
      final dstY = tuckStart + dy;
      if (dstY < 0 || dstY >= h) continue;
      final srcY = math.min(b.maxY, splitY + (dy * rawLegH) ~/ tuckH);
      final srcRow = srcY * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) out[dstRow + x] = px;
      }
    }

    if (warmReaction) {
      _paintWarmSparkleAccent(out, w, h);
    }
    return Sprite(w, h, out);
  }

  /// Transforms a standing sprite buffer into a warm attentive scolding pose
  /// (gentle forward lean + playful amber exclamation accent inside bounds).
  static Sprite applyScoldingWarmPoseToSpriteCopy(
    Uint32List src, {
    int w = 48,
    int h = 64,
    bool warmReaction = false,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
    final b = _opaqueBounds(src, w, h);
    if (b == null) return Sprite(w, h, Uint32List.fromList(src));
    final out = Uint32List(w * h);
    final bodyW = b.maxX - b.minX + 1;
    final bodyH = b.maxY - b.minY + 1;
    final k = math.max(1, (bodyH / 48).round().clamp(1, 2));
    final leanEnd = b.minY + (bodyH * 0.42).round();

    for (var y = leanEnd; y <= b.maxY; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final px = src[row + x];
        if ((px >>> 24) != 0) out[row + x] = px;
      }
    }
    for (var y = b.minY; y < leanEnd; y++) {
      final dstY = y + k;
      if (dstY >= h) continue;
      final srcRow = y * w;
      final dstRow = dstY * w;
      for (var x = 0; x < w; x++) {
        final px = src[srcRow + x];
        if ((px >>> 24) != 0) out[dstRow + x] = px;
      }
    }

    final minAx = b.minX + k;
    final maxAx = math.max(minAx, b.maxX - 2 * k);
    final ax = ((b.minX + b.maxX) ~/ 2 + (bodyW * 0.30).round())
        .clamp(minAx, maxAx)
        .toInt();
    final ay = (b.minY + k + (bodyH * 0.14).round())
        .clamp(3 * k, math.max(3 * k, h - 4 * k))
        .toInt();
    void mark(int dx, int dy, int color) {
      final bx = ax + dx * k;
      final by = ay + dy * k;
      for (var oy = 0; oy < k; oy++) {
        final y = by + oy;
        if (y < 0 || y >= h) continue;
        final row = y * w;
        for (var ox = 0; ox < k; ox++) {
          final x = bx + ox;
          if (x < 0 || x >= w) continue;
          if (bodyW >= 3 * k && (x < b.minX || x > b.maxX)) continue;
          out[row + x] = color;
        }
      }
    }

    mark(0, -3, outline);
    mark(-1, -2, outline);
    mark(1, -2, outline);
    mark(-1, -1, outline);
    mark(1, -1, outline);
    mark(-1, 0, outline);
    mark(1, 0, outline);
    mark(0, 1, outline);
    mark(-1, 2, outline);
    mark(1, 2, outline);
    mark(0, 3, outline);
    mark(0, -2, amberSoft);
    mark(0, -1, amber);
    mark(0, 0, amber);
    mark(0, 2, amberSoft);

    if (warmReaction) {
      _paintWarmSparkleAccent(out, w, h);
    }
    return Sprite(w, h, out);
  }

  static void _paintWarmSparkleAccent(Uint32List px, int w, int h) {
    final b = _opaqueBounds(px, w, h);
    if (b == null) return;
    final bodyW = b.maxX - b.minX + 1;
    final bodyH = b.maxY - b.minY + 1;
    final bodyCx = (b.minX + b.maxX) ~/ 2;
    final k = math.max(1, (bodyH / 48).round().clamp(1, 2));
    final minCx = b.minX + 5 * k;
    final maxCx = math.max(minCx, b.maxX - 3 * k);
    final cx = (bodyCx + (bodyW * 0.32).round()).clamp(minCx, maxCx).toInt();
    final cy = (b.minY + (bodyH * 0.14).round())
        .clamp(5 * k, math.max(5 * k, h - 2 * k))
        .toInt();
    void dot(int dx, int dy, int color) {
      final bx = cx + dx * k;
      final by = cy + dy * k;
      for (var oy = 0; oy < k; oy++) {
        final y = by + oy;
        if (y < 0 || y >= h) continue;
        final row = y * w;
        for (var ox = 0; ox < k; ox++) {
          final x = bx + ox;
          if (x < 0 || x >= w) continue;
          if (bodyW >= 8 * k && (x < b.minX || x > b.maxX)) continue;
          px[row + x] = color;
        }
      }
    }

    // Small rose heart + golden sparkle near upper shoulder/head.
    dot(-2, -1, rose);
    dot(-1, -2, rose);
    dot(1, -2, rose);
    dot(2, -1, rose);
    dot(-2, 0, rose);
    dot(-1, -1, rose);
    dot(0, -1, rose);
    dot(1, -1, rose);
    dot(2, 0, rose);
    dot(-1, 0, rose);
    dot(0, 0, rose);
    dot(1, 0, rose);
    dot(0, 1, rose);

    dot(-4, -4, amberSoft);
    dot(-5, -4, amber);
    dot(-3, -4, amber);
    dot(-4, -5, amber);
    dot(-4, -3, amber);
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

  static Sprite applySlumpToSpriteCopy(
    Uint32List src,
    SlumpTier tier, {
    int w = 48,
    int h = 64,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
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
    return Sprite(w, h, copy);
  }

  static Sprite buildHighlightBracketSprite(
    int w,
    int h, {
    required int color,
    int scale = 1,
  }) {
    final s = math.max(1, scale);
    final arm = 4 * s;
    final thick = 2 * s;
    final bw = math.max(8 * s, w);
    final bh = math.max(8 * s, h);
    final b = Buf(bw, bh);
    // Top-left, top-right, bottom-left, bottom-right L-brackets.
    b.rect(0, 0, arm, thick, color);
    b.rect(0, 0, thick, arm, color);
    b.rect(bw - arm, 0, arm, thick, color);
    b.rect(bw - thick, 0, thick, arm, color);
    b.rect(0, bh - thick, arm, thick, color);
    b.rect(0, bh - arm, thick, arm, color);
    b.rect(bw - arm, bh - thick, arm, thick, color);
    b.rect(bw - thick, bh - arm, thick, arm, color);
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

  /// Paints a playful bright-orange juice moustache across the character's
  /// upper lip inside [px] (`w` x `h` buffer) when facing the camera.
  static void paintJuiceMoustache(
    Uint32List px, {
    required int w,
    required int h,
    required double headX,
    required double headY,
    required double headRadiusPx,
    double horizontalBias = 0.0,
  }) {
    final r = math.max(4.0, headRadiusPx);
    final cx = (headX + horizontalBias * r * 0.25).round();
    final cy = (headY + r * 0.68).round();
    final hw = math.max(2, (r * 0.42).round());
    final th = math.max(1, (r * 0.14).round());

    void plot(int x, int y, int color) {
      if (x < 0 || y < 0 || x >= w || y >= h) return;
      px[y * w + x] = color;
    }

    for (var dx = -hw; dx <= hw; dx++) {
      final norm = dx.abs() / math.max(1, hw);
      // Slight handlebar curve: higher in center, curling softly at outer tips.
      final curve = norm < 0.35
          ? 0
          : (norm < 0.78 ? 1 : 0) * math.max<int>(1, (r * 0.08).round());
      final baseY = cy + curve;
      plot(cx + dx, baseY - 1, juiceMoustacheDark);
      for (var oy = 0; oy < th; oy++) {
        plot(cx + dx, baseY + oy, oy == 0 ? juiceOrangeLight : juiceOrange);
      }
      plot(cx + dx, baseY + th, juiceMoustacheDark);
    }
  }

  /// Builds a crisp pixel sprite for a porch held vessel (`item_water`,
  /// `item_drinking_glass`, or `item_juice`) reflecting [poursLeft]/[liquidId].
  static Sprite buildPorchHeldThingSprite({
    required String itemId,
    int poursLeft = 3,
    int? maxPours,
    String? liquidId,
  }) {
    if (itemId == 'item_water' && maxPours == null && liquidId == 'water') {
      final b = Buf(10, 12);
      b.rect(2, 2, 6, 8, creamShade);
      b.rect(3, 3, 4, 6, cream);
      b.rect(3, 4, 4, 5, waterBlue);
      b.rect(3, 4, 4, 1, waterLight);
      return b.outline(outline).done();
    }
    if (itemId == 'item_water') {
      final b = Buf(12, 16);
      // Cap & neck
      b.rect(4, 1, 4, 2, waterBlue);
      b.rect(4, 3, 4, 2, cream);
      // Bottle glass body
      b.rect(2, 5, 8, 9, creamShade);
      b.rect(3, 6, 6, 7, cream);
      final cap = maxPours ?? 3;
      final level = cap <= 0 ? 0 : (poursLeft / cap).clamp(0.0, 1.0);
      final fillH = (level * 7).round().clamp(0, 7);
      if (fillH > 0) {
        final top = 13 - fillH;
        b.rect(3, top, 6, fillH, waterBlue);
        b.rect(3, top, 6, 1, waterLight);
      }
      return b.outline(outline).done();
    }
    if (itemId == 'item_banana' || itemId == 'kitchen_guineo') {
      final b = Buf(12, 12);
      b.rect(3, 7, 6, 2, amberSoft);
      b.rect(2, 5, 2, 3, amberSoft);
      b.rect(8, 5, 2, 3, amberSoft);
      b.rect(4, 6, 4, 2, amber);
      b.px(9, 4, woodMid);
      return b.outline(outline).done();
    }
    if (itemId == 'item_umbrella' || itemId == 'porch_umbrella') {
      final b = Buf(12, 14);
      b.rect(2, 3, 8, 3, teal);
      b.rect(3, 2, 6, 2, tealLight);
      b.rect(5, 6, 2, 6, woodMid);
      b.rect(5, 11, 3, 2, woodDark);
      return b.outline(outline).done();
    }

    // Glass (empty, water, or orange juice)
    final b = Buf(10, 12);
    b.rect(2, 2, 6, 8, creamShade);
    b.rect(3, 3, 4, 6, cream);
    if (liquidId == 'juice') {
      b.rect(3, 4, 4, 5, juiceOrange);
      b.rect(3, 4, 4, 1, juiceOrangeLight);
    } else if (liquidId == 'water') {
      b.rect(3, 4, 4, 5, waterBlue);
      b.rect(3, 4, 4, 1, waterLight);
    }
    return b.outline(outline).done();
  }

  /// Builds a crisp pixel musical note (`♪`) for Mamá's Busy state.
  static Sprite buildMusicNoteSprite() {
    final b = Buf(10, 12);
    b.rect(5, 2, 2, 7, amberSoft);
    b.rect(7, 2, 2, 2, amber);
    b.rect(7, 3, 1, 1, cream);
    b.ell(4, 9, 2.2, 1.8, [amber, amberSoft]);
    return b.outline(outline).done();
  }
}
