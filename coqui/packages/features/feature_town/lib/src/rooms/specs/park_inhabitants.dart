import 'dart:collection';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_actor_sprite_cache.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;

/// Smooth character definitions and stage actor builders for the 4 park
/// inhabitants (`item_man`, `item_woman`, `item_sir_gentleman`,
/// `item_madam_lady`), replacing legacy blocky box-sculpts.
abstract final class ParkInhabitants {
  static const int _maxCacheEntries = 64;
  static final LinkedHashMap<
    String,
    ({Sprite sprite, String cacheKey, CreatorSpritePack? pack})
  >
  _spriteCache = LinkedHashMap();

  /// Dignified catalog [CharacterAppearance] presets keyed by `itemId`.
  static final Map<String, CharacterAppearance> appearancesByItemId =
      Map.unmodifiable({
        'item_man': CharacterAppearance(
          sex: CharacterSex.male,
          bodyId: 'body_work_shirt',
          skinToneId: 'skin_tan',
          hairId: 'hair_fade',
          hairColorId: 'hair_espresso',
          primaryColorId: 'shirt_teal',
          accentColorId: 'accent_navy',
          gearIds: const [],
        ),
        'item_woman': CharacterAppearance(
          sex: CharacterSex.female,
          bodyId: 'body_casual_skirt',
          skinToneId: 'skin_warm',
          hairId: 'hair_wavy_mid',
          hairColorId: 'hair_chestnut',
          primaryColorId: 'shirt_coral',
          accentColorId: 'accent_navy',
          gearIds: const [],
        ),
        'item_sir_gentleman': CharacterAppearance(
          sex: CharacterSex.male,
          bodyId: 'body_formal_suit',
          skinToneId: 'skin_light',
          hairId: 'hair_side_part',
          hairColorId: 'hair_black',
          primaryColorId: 'shirt_indigo',
          accentColorId: 'accent_charcoal',
          gearIds: const ['acc_mustache', 'acc_sunhat'],
        ),
        'item_madam_lady': CharacterAppearance(
          sex: CharacterSex.female,
          bodyId: 'body_formal_dress',
          skinToneId: 'skin_brown',
          hairId: 'hair_bun',
          hairColorId: 'hair_espresso',
          primaryColorId: 'shirt_sage',
          accentColorId: 'accent_plum',
          gearIds: const ['acc_sunhat'],
        ),
      });

  /// Returns `true` when [itemId] belongs to one of the 4 park inhabitants.
  static bool isInhabitantItemId(String? itemId) =>
      itemId != null && appearancesByItemId.containsKey(itemId);

  /// Appends smooth 3D [Town3dStageActor]s for every park inhabitant present
  /// in [scene3d] and returns whether any inhabitant was added.
  static bool appendActors({
    required List<Town3dStageActor> out,
    required Town3dRoomScene scene3d,
    required Town3dCornerBake bake,
    required TownRoomCorner corner,
    required int animTick,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required bool useAngled3d,
    TownPoint? playerFloor,
  }) {
    final activePack = useAngled3d ? angledSpritePack : spritePack;
    var added = false;
    for (final target in bake.hitTargets) {
      final appearance = appearancesByItemId[target.itemId];
      if (appearance == null) continue;
      added = true;
      final wx = target.worldCenter.x;
      final wy = target.worldCenter.y;
      final floorPos = bake.floorSpace.toLayout(wx, wy);
      final frameIdx = CreatorAnimationTiming.npcFrameIndex(
        activePack,
        walking: false,
        animTick: animTick,
        bodyId: appearance.bodyId,
      );
      final playerW = playerFloor == null
          ? null
          : bake.floorSpace.toWorld(playerFloor.x, playerFloor.y);
      final yaw = playerW == null
          ? math.pi / 2
          : math.atan2(playerW.y - wy, playerW.x - wx);
      final dir8 = CharacterDirection8.fromWorldYaw(
        characterFacingYaw: yaw,
        cameraCornerYaw: corner.yaw,
      );
      final resolved = _composeSprite(
        id: target.id,
        appearance: appearance,
        dir8: dir8,
        frameIdx: frameIdx,
        useAngled3d: useAngled3d,
        spritePack: spritePack,
        angledSpritePack: angledSpritePack,
      );
      final placement = Town3dSpecRoomScene.resolveActorPlacement(
        bake: bake,
        floorPos: floorPos,
        fallbackYaw: yaw,
        shadowR: 0.40,
      );
      out.add(
        Town3dStageActor.fromPlacement(
          resolved.sprite,
          floorPos,
          placement,
          cacheKey: resolved.cacheKey,
          slotKey: 'actor:park_inhabitant:${target.id}',
        ),
      );
    }
    return added;
  }

  static ({Sprite sprite, String cacheKey}) _composeSprite({
    required String id,
    required CharacterAppearance appearance,
    required CharacterDirection8 dir8,
    required int frameIdx,
    required bool useAngled3d,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
  }) {
    final activePack = useAngled3d ? angledSpritePack : spritePack;
    final key =
        'park3d|$id|${TownActorSpriteCache.appearanceKey(appearance)}|${useAngled3d ? 1 : 0}|${dir8.id}|$frameIdx';
    final hit = _spriteCache[key];
    if (hit != null && identical(hit.pack, activePack)) {
      _spriteCache.remove(key);
      _spriteCache[key] = hit;
      return (sprite: hit.sprite, cacheKey: hit.cacheKey);
    }
    final raw = useAngled3d
        ? TownRoomArt.composeNpcSprite8(
            spritePack: angledSpritePack,
            appearance: appearance,
            frameIndex: frameIdx,
            direction: dir8,
            pose: TownNpcPose.idle,
          )
        : TownRoomArt.composeNpcSprite(
            spritePack: spritePack,
            appearance: appearance,
            frameIndex: frameIdx,
            direction: dir8.toCardinal(),
            pose: TownNpcPose.idle,
          );
    final scaled = TownRoomFx.cropAndSmoothScale(
      raw,
      key,
      factor: useAngled3d ? 1.32 : 1.0,
    );
    final gpuKey = '$key|${scaled.w}x${scaled.h}';
    TownActorSpriteCache.lruInsert(_spriteCache, key, (
      sprite: scaled,
      cacheKey: gpuKey,
      pack: activePack,
    ), maxEntries: _maxCacheEntries);
    return (sprite: scaled, cacheKey: gpuKey);
  }
}
