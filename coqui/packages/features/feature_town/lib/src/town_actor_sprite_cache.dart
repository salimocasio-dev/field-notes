import 'dart:collection';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_npc_layout.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// Semantic CPU sprite caches and player pose-resolution helpers for 2D/3D rooms.
abstract final class TownActorSpriteCache {
  static const int maxNpcEntries = 256;
  static const int maxPlayerEntries = 128;
  static const int maxWindowGuestEntries = 64;

  static final LinkedHashMap<
    String,
    ({
      Sprite sprite,
      int? anchorY,
      String cacheKey,
      Uint32List rawComposed,
      CreatorSpritePack? pack,
    })
  >
  _playerCache = LinkedHashMap();

  static final Expando<String> _playerOutLastKey = Expando<String>(
    'townPlayerOutLastKey',
  );

  /// Bounded LRU cache of posed 3D NPC sprites keyed by semantic inputs.
  static final LinkedHashMap<
    String,
    ({Sprite sprite, String cacheKey, CreatorSpritePack? pack})
  >
  npc3dCache = LinkedHashMap();

  /// Bounded LRU cache of unlit window-guest sprites keyed by semantic inputs.
  static final LinkedHashMap<
    String,
    ({Sprite sprite, String cacheKey, CreatorSpritePack? pack})
  >
  windowGuestCache = LinkedHashMap();

  /// Inserts or refreshes [key] -> [value] in [cache], evicting the oldest
  /// entries once [maxEntries] is exceeded.
  static void lruInsert<V>(
    LinkedHashMap<String, V> cache,
    String key,
    V value, {
    int maxEntries = maxNpcEntries,
  }) {
    cache.remove(key);
    cache[key] = value;
    while (cache.length > maxEntries) {
      cache.remove(cache.keys.first);
    }
  }

  /// Canonical semantic key for [a].
  static String appearanceKey(CharacterAppearance a) =>
      '${a.bodyId}|${a.skinToneId}|${a.hairId}|${a.hairColorId}|${a.primaryColorId}|${a.accentColorId}|${a.gearIds.join(',')}';

  /// Composes and pose-resolves the player sprite with full semantic CPU
  /// caching, avoiding per-frame pixel allocation and hashing across 60 fps ticks.
  static ({Sprite sprite, int? anchorY, String cacheKey})
  composeAndResolvePlayerSprite({
    required CharacterAppearance appearance,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required bool useAngled3d,
    required CharacterDirection8? playerDir8,
    required CreatorDirection playerDirection,
    required CreatorPose playerPose,
    required int frameIndex,
    required bool canDrawMoustache,
    required Town3dCornerBake? bake3d,
    required Town3dSeatSpec? playerSeat,
    required SlumpTier slumpTier,
    required bool tuckedIn,
    Uint32List? playerSpriteOut,
  }) {
    final activePack = useAngled3d ? angledSpritePack : spritePack;
    final appKey = appearanceKey(appearance);
    final dirId = playerDir8?.id ?? playerDirection.id;
    final jmSuffix = canDrawMoustache ? '|jm' : '';
    final lyingHeadLeft = (playerSeat != null && playerSeat.isLying)
        ? TownNpcLayout.headOnLeft(bake3d!, playerSeat)
        : true;
    final seatSuffix = playerSeat != null
        ? (playerSeat.isLying
              ? '|lie|tuck${tuckedIn ? 1 : 0}|hl${lyingHeadLeft ? 1 : 0}'
              : '|seat')
        : '';
    final cpuKey =
        'p3d|${useAngled3d ? 'a3d' : '2d'}|$appKey|$dirId|${playerPose.id}|$frameIndex|${slumpTier.name}$jmSuffix$seatSuffix';

    final cached = _playerCache[cpuKey];
    if (cached != null && identical(cached.pack, activePack)) {
      _playerCache.remove(cpuKey);
      _playerCache[cpuKey] = cached;
      if (playerSpriteOut != null &&
          playerSpriteOut.length == cached.rawComposed.length &&
          _playerOutLastKey[playerSpriteOut] != cached.cacheKey) {
        playerSpriteOut.setAll(0, cached.rawComposed);
        _playerOutLastKey[playerSpriteOut] = cached.cacheKey;
      }
      return (
        sprite: cached.sprite,
        anchorY: cached.anchorY,
        cacheKey: cached.cacheKey,
      );
    }

    final Uint32List composedPlayer;
    if (useAngled3d) {
      composedPlayer = TownRoomArt.composeCharacter8(
        spritePack: angledSpritePack,
        appearance: appearance,
        direction: playerDir8!,
        pose: playerPose,
        frameIndex: frameIndex,
        out: playerSpriteOut,
      );
    } else {
      composedPlayer = TownRoomArt.composeCharacter(
        spritePack: spritePack,
        appearance: appearance,
        direction: playerDirection,
        pose: playerPose,
        frameIndex: frameIndex,
        out: playerSpriteOut,
      );
    }
    if (canDrawMoustache) {
      final cellW = activePack?.cellWidth ?? 48;
      final cellH = activePack?.cellHeight ?? 64;
      final bodyFrame = useAngled3d
          ? CharacterCompositor.resolveBodyFrame8(
              pack: angledSpritePack!,
              rawAppearance: appearance,
              direction: playerDir8!,
              pose: playerPose,
              frameIndex: frameIndex,
            )
          : (spritePack != null && spritePack.bodies.isNotEmpty
                ? CharacterCompositor.resolveBodyFrame(
                    pack: spritePack,
                    rawAppearance: appearance,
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

    final resolved = resolvePlayerPoseSprite(
      composedPlayer: composedPlayer,
      bake3d: bake3d,
      playerSeat: playerSeat,
      slumpTier: slumpTier,
      tuckedIn: tuckedIn,
      useAngled3d: useAngled3d,
      spritePack: spritePack,
      angledSpritePack: angledSpritePack,
      appearanceKey: appKey,
      directionId: dirId,
      poseId: playerPose.id,
      frameIndex: frameIndex,
      bodyId: appearance.bodyId,
      canDrawMoustache: canDrawMoustache,
    );
    lruInsert(_playerCache, cpuKey, (
      sprite: resolved.sprite,
      anchorY: resolved.anchorY,
      cacheKey: resolved.cacheKey,
      rawComposed: Uint32List.fromList(composedPlayer),
      pack: activePack,
    ), maxEntries: maxPlayerEntries);
    if (playerSpriteOut != null) {
      _playerOutLastKey[playerSpriteOut] = resolved.cacheKey;
    }
    return resolved;
  }

  /// Applies slump and optional seat/lie pose adjustments plus 3D scaling.
  static ({Sprite sprite, int? anchorY, String cacheKey})
  resolvePlayerPoseSprite({
    required Uint32List composedPlayer,
    required Town3dCornerBake? bake3d,
    required Town3dSeatSpec? playerSeat,
    required SlumpTier slumpTier,
    required bool tuckedIn,
    required bool useAngled3d,
    CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required String appearanceKey,
    required String directionId,
    required String poseId,
    required int frameIndex,
    required String bodyId,
    required bool canDrawMoustache,
  }) {
    final activePack = useAngled3d ? angledSpritePack : spritePack;
    final lyingHeadLeft = (playerSeat != null && playerSeat.isLying)
        ? TownNpcLayout.headOnLeft(bake3d!, playerSeat)
        : true;
    var sprite = TownRoomArt.applySlumpToSpriteCopy(
      composedPlayer,
      slumpTier,
      w: activePack?.cellWidth ?? 48,
      h: activePack?.cellHeight ?? 64,
    );
    if (playerSeat != null) {
      sprite = playerSeat.isLying
          ? TownRoomArt.applyLyingPoseToSpriteCopy(
              sprite.px,
              headLeft: lyingHeadLeft,
              tuckedIn: tuckedIn,
              w: sprite.w,
              h: sprite.h,
            )
          : TownRoomArt.applySeatedPoseToSpriteCopy(
              sprite.px,
              w: sprite.w,
              h: sprite.h,
            );
    }
    final jmSuffix = canDrawMoustache ? '|jm' : '';
    final seatSuffix = playerSeat != null
        ? (playerSeat.isLying
              ? '|lie|tuck${tuckedIn ? 1 : 0}|hl${lyingHeadLeft ? 1 : 0}'
              : '|seat')
        : '';
    final cpuKey =
        'p3d|$appearanceKey|$directionId|$poseId|$frameIndex|${slumpTier.name}$jmSuffix$seatSuffix';
    if (useAngled3d) {
      sprite = TownRoomFx.cropAndSmoothScale(
        sprite,
        cpuKey,
        factor: TownRoomFx.isKidBody(bodyId) ? 1.02 : 1.32,
      );
    } else if (TownRoomFx.isKidBody(bodyId)) {
      sprite = TownRoomFx.kidSprite(sprite, cpuKey);
    }
    final anchorY = playerSeat != null
        ? (sprite.h *
                  (playerSeat.isLying
                      ? 0.55
                      : TownRoomArt.seatedHipAnchorRatio))
              .round()
        : null;
    final gpuKey = '$cpuKey|${sprite.w}x${sprite.h}';
    return (sprite: sprite, anchorY: anchorY, cacheKey: gpuKey);
  }
}
