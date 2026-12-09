import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_visuals.dart' show TownDrawnFigure;

/// Rigged pointing-arm sprite composition and script pose resolution for NPCs.
abstract final class TownNpcPoses {
  /// Converts a script pose string into a [TownNpcPose].
  static TownNpcPose poseFromScript(String? raw) => switch (raw) {
    'pointing' => TownNpcPose.pointing,
    'kneeling_point' => TownNpcPose.kneelingPoint,
    'laughing' => TownNpcPose.waving,
    'scolding_warm' => TownNpcPose.scoldingWarm,
    _ => TownNpcPose.idle,
  };

  /// Whether [pose] extends a pointing arm toward a stage target.
  static bool isPointingPose(TownNpcPose pose) =>
      pose == TownNpcPose.pointing || pose == TownNpcPose.kneelingPoint;

  /// Resolves the effective [TownNpcPose] for an NPC (companion or guest).
  static TownNpcPose resolveNpcPose({
    required bool isCompanion,
    required TownNpcPose companionPose,
    NpcStageView? stageView,
  }) => isCompanion ? companionPose : poseFromScript(stageView?.pose);

  /// Resolves the target key (prop, doorway, or actor) an NPC points toward.
  static String? resolvePointTargetKey({
    required bool isCompanion,
    NpcStageView? stageView,
    String? guidedTargetItemId,
    String? guidedDoorwayId,
  }) =>
      stageView?.pointTargetId ??
      (isCompanion ? (guidedTargetItemId ?? guidedDoorwayId) : null);

  /// Computes the picture-space pointing angle (radians) from shoulder origin
  /// `(fromX, fromY)` toward the center of [targetRect].
  static double? resolvePointAngleRad({
    required double fromX,
    required double fromY,
    required TownPicRect? targetRect,
  }) {
    if (targetRect == null) return null;
    final tx = targetRect.x + targetRect.w * 0.5;
    final ty = targetRect.y + targetRect.h * 0.5;
    if ((tx - fromX).abs() < 1e-3 && (ty - fromY).abs() < 1e-3) return null;
    return math.atan2(ty - fromY, tx - fromX);
  }

  /// Quantizes [angleRad] into 16 sectors for sprite cache keys.
  static String angleCacheKey(double? angleRad) =>
      angleRad == null ? 'na' : '${((angleRad / (math.pi / 8)).round() % 16)}';

  /// Looks up a 3D hit target for [key] (resolving highlight target aliases).
  static Town3dHitTarget? find3dHitTarget(
    Town3dRoomScene scene3d,
    Town3dCornerBake bake,
    String key,
  ) {
    final mapped = scene3d.highlightTargetAliases[key] ?? key;
    for (final t in bake.hitTargets) {
      if (t.touchAreaId == mapped ||
          t.itemId == mapped ||
          t.doorwayId == mapped ||
          t.id == mapped) {
        return t;
      }
    }
    return null;
  }

  /// Resolves the screen rect of [key] in a 3D bake (props, doorways, NPCs,
  /// or `'player'`), honoring dynamic [propStates] when provided.
  static TownPicRect? rect3d(
    Town3dRoomScene scene3d,
    Town3dCornerBake bake,
    String key, {
    Map<String, TownPicRect> npcHitRects = const {},
    TownPicRect? playerRect,
    Map<String, String> propStates = const {},
  }) {
    if (key == 'player' && playerRect != null) return playerRect;
    final mapped = scene3d.highlightTargetAliases[key] ?? key;
    if (propStates.isNotEmpty) {
      for (final t in scene3d.resolveHitTargets(bake, propStates: propStates)) {
        if (t.touchAreaId == mapped ||
            t.itemId == mapped ||
            t.doorwayId == mapped ||
            t.id == mapped) {
          return t.screenRect(bake.engine.W, bake.engine.H);
        }
      }
      final wasStaticProp =
          bake.touchRects.containsKey(mapped) ||
          bake.itemRects.containsKey(mapped);
      if (wasStaticProp) {
        return null;
      }
    }
    return bake.touchRects[mapped] ??
        bake.itemRects[mapped] ??
        bake.doorwayRects[mapped] ??
        npcHitRects[mapped] ??
        npcHitRects[key];
  }

  static Uint32List _rampForId(String id, List<CharacterSwatchOption> group) {
    for (final option in group) {
      if (option.id == id) {
        return CharacterCompositor.rampFromColor(option.color);
      }
    }
    return CharacterCompositor.rampFromColor(group.first.color);
  }

  static double _normalizePointAngle(double rawAngle) {
    var angle = math.atan2(math.sin(rawAngle), math.cos(rawAngle));
    if (math.cos(angle) >= 0) {
      return angle.clamp(-0.85, 0.85);
    }
    if (angle >= 0) {
      final elev = (math.pi - angle).clamp(0.0, 0.85);
      return math.pi - elev;
    }
    final elev = (-math.pi - angle).clamp(-0.85, 0.0);
    return -math.pi - elev;
  }

  /// Renders a rigged extended pointing arm onto a standing or kneeling NPC
  /// sprite buffer using the character's own sleeve and skin color ramps.
  static Sprite applyPointingPoseToSpriteCopy(
    Uint32List src, {
    required CharacterAppearance appearance,
    int w = 48,
    int h = 64,
    bool kneeling = false,
    double? pointAngleRad,
    bool facingLeft = false,
    bool warmReaction = false,
  }) {
    assert(
      src.length == w * h,
      'Expected ${w}x$h (${w * h}) pixels, got ${src.length}',
    );
    final Uint32List baseCopy = kneeling
        ? TownRoomArt.applyKneelingPoseToSpriteCopy(
            src,
            w: w,
            h: h,
            warmReaction: false,
          ).px
        : Uint32List.fromList(src);

    var minX = w, maxX = -1, minY = h, maxY = -1;
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if ((baseCopy[row + x] >>> 24) == 0) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    if (maxY < minY) return Sprite(w, h, baseCopy);

    final sleeveRamp = _rampForId(
      appearance.primaryColorId,
      TownCharacterSwatches.primaryColors,
    );
    final skinRamp = _rampForId(
      appearance.skinToneId,
      TownCharacterSwatches.skinTones,
    );

    final scale = h / 64.0;
    final bodyW = (maxX - minX + 1).toDouble();
    final bodyH = (maxY - minY + 1).toDouble();
    final angle = _normalizePointAngle(
      pointAngleRad ?? (facingLeft ? math.pi - 0.22 : 0.22),
    );
    final dx = math.cos(angle);
    final dy = math.sin(angle);
    final pointRight = dx >= 0;
    final centerX = (minX + maxX) * 0.5;
    final sx = pointRight
        ? math.min(maxX.toDouble(), centerX + bodyW * 0.28)
        : math.max(minX.toDouble(), centerX - bodyW * 0.28);
    final sy = minY + bodyH * (kneeling ? 0.42 : 0.36);

    final armLen = (bodyH * 0.36).clamp(8.0 * scale, 18.0 * scale);
    final armR = math.max(1.25, 1.45 * scale);
    final outlineR = math.max(0.85, 0.95 * scale);
    final fingerLen = (2.8 * scale).clamp(2.0, 6.0);
    final steps = math.max(24, (armLen * 3).ceil());

    void paintDisc(double cx, double cy, double r, int color) {
      final x0 = (cx - r).floor().clamp(0, w - 1);
      final x1 = (cx + r).ceil().clamp(0, w - 1);
      final y0 = (cy - r).floor().clamp(0, h - 1);
      final y1 = (cy + r).ceil().clamp(0, h - 1);
      final r2 = r * r;
      for (var y = y0; y <= y1; y++) {
        final oy = y - cy;
        final row = y * w;
        for (var x = x0; x <= x1; x++) {
          final ox = x - cx;
          if (ox * ox + oy * oy <= r2) {
            baseCopy[row + x] = color;
          }
        }
      }
    }

    // Pass 1: dark outline along sleeve, forearm, hand, and extended finger.
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final r = (t > 0.48 && t <= 0.85) ? armR * 0.88 : armR;
      paintDisc(
        sx + dx * t * armLen,
        sy + dy * t * armLen,
        r + outlineR,
        TownRoomArt.outline,
      );
    }
    final fingerSteps = math.max(6, (fingerLen * 3).ceil());
    final fingerR = math.max(0.75, armR * 0.48);
    for (var i = 0; i <= fingerSteps; i++) {
      final d = armLen + (i / fingerSteps) * fingerLen;
      paintDisc(
        sx + dx * d,
        sy + dy * d,
        fingerR + outlineR,
        TownRoomArt.outline,
      );
    }

    // Pass 2: shaded sleeve (48%), forearm (37%), hand (15%), and index finger.
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final cx = sx + dx * t * armLen;
      final cy = sy + dy * t * armLen;
      if (t <= 0.48) {
        paintDisc(cx, cy, armR, sleeveRamp[2]);
        paintDisc(cx, cy - armR * 0.28, armR * 0.68, sleeveRamp[3]);
      } else if (t <= 0.85) {
        final fr = armR * 0.88;
        paintDisc(cx, cy, fr, skinRamp[2]);
        paintDisc(cx, cy - fr * 0.25, fr * 0.65, skinRamp[3]);
      } else {
        final hr = armR * 1.02;
        paintDisc(cx, cy, hr, skinRamp[2]);
        paintDisc(cx, cy - hr * 0.25, hr * 0.65, skinRamp[3]);
      }
    }
    for (var i = 0; i <= fingerSteps; i++) {
      final d = armLen + (i / fingerSteps) * fingerLen;
      paintDisc(sx + dx * d, sy + dy * d, fingerR, skinRamp[3]);
    }

    if (warmReaction) {
      final out = TownRoomArt.composeWarmAccentCopy(baseCopy, w: w, h: h);
      return out;
    }
    return Sprite(w, h, baseCopy);
  }

  /// Composes, poses, points, seats, and scales one room NPC sprite for 3D or 2D.
  static Sprite composeRoomNpcSprite({
    required TownNpc npc,
    required NpcStageView? npcStageView,
    required bool isCompanion,
    required bool isGuest,
    required TownNpcPose companionPose,
    required bool companionWarmReaction,
    required CreatorDirection companionDirection,
    required double? companionWorldYaw,
    required Map<String, double> npcWorldYaws,
    required bool isBackTurned,
    required Town3dSeatSpec? npcSeat,
    required int npcFrameIdx,
    required bool useAngled3d,
    required Town3dRoomScene? scene3d,
    required Town3dCornerBake? bake3d,
    required TownRoomCorner corner,
    required ({double x, double y}) clampedPlayer,
    required ({double x, double y}) initialSpot,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required String? guidedTargetItemId,
    required String? guidedDoorwayId,
    required TownPicRect? playerRect3d,
    required Map<String, TownPicRect> npcHitRects,
    required TownPicRect? Function(String key) rect2d,
  }) {
    final npcPose = resolveNpcPose(
      isCompanion: isCompanion,
      companionPose: companionPose,
      stageView: npcStageView,
    );
    final isPointing = isPointingPose(npcPose);
    final pointTargetKey = isPointing
        ? resolvePointTargetKey(
            isCompanion: isCompanion,
            stageView: npcStageView,
            guidedTargetItemId: guidedTargetItemId,
            guidedDoorwayId: guidedDoorwayId,
          )
        : null;
    final bodyId = npc.appearance.bodyId;
    final seatSuffix = npcSeat != null
        ? (npcSeat.isLying ? '|lie' : '|seat')
        : '';
    final heldItemId = npcStageView?.heldItemId;
    final heldSuffix = heldItemId != null ? '|held:$heldItemId' : '';
    final warm = isCompanion && companionWarmReaction;

    if (useAngled3d && scene3d != null && bake3d != null) {
      final playerW = bake3d.floorSpace.toWorld(
        clampedPlayer.x,
        clampedPlayer.y,
      );
      final npcW = bake3d.floorSpace.toWorld(initialSpot.x, initialSpot.y);
      final pointTarget3d = pointTargetKey != null
          ? find3dHitTarget(scene3d, bake3d, pointTargetKey)
          : null;
      final targetRect3d = pointTargetKey != null
          ? rect3d(
              scene3d,
              bake3d,
              pointTargetKey,
              npcHitRects: npcHitRects,
              playerRect: playerRect3d,
            )
          : null;
      final double npcWorldYaw;
      if (isBackTurned) {
        final awayYaw = math.atan2(npcW.y - playerW.y, npcW.x - playerW.x);
        npcWorldYaw =
            CharacterDirection8.fromWorldYaw(
              characterFacingYaw: awayYaw,
              cameraCornerYaw: corner.yaw,
            ).isRearFacing
            ? awayYaw
            : corner.yaw - 3 * math.pi / 4;
      } else if (npcSeat != null) {
        npcWorldYaw = npcSeat.facingYaw;
      } else if (isPointing && pointTarget3d != null) {
        npcWorldYaw = math.atan2(
          pointTarget3d.worldCenter.y - npcW.y,
          pointTarget3d.worldCenter.x - npcW.x,
        );
      } else if (isPointing && pointTargetKey == 'player') {
        npcWorldYaw = math.atan2(playerW.y - npcW.y, playerW.x - npcW.x);
      } else {
        npcWorldYaw = isCompanion
            ? (companionWorldYaw ??
                  math.atan2(playerW.y - npcW.y, playerW.x - npcW.x))
            : (npcWorldYaws[npc.id] ??
                  (isGuest
                      ? math.atan2(playerW.y - npcW.y, playerW.x - npcW.x)
                      : (math.pi / 2)));
      }
      final npcDir8 = CharacterDirection8.fromWorldYaw(
        characterFacingYaw: npcWorldYaw,
        cameraCornerYaw: corner.yaw,
      );
      final npcProj = bake3d.projectFloor(initialSpot.x, initialSpot.y);
      final pointAngle = isPointing
          ? resolvePointAngleRad(
              fromX: npcProj.x,
              fromY: npcProj.y - 44.0,
              targetRect: targetRect3d,
            )
          : null;
      var sprite = TownRoomArt.composeNpcSprite8(
        spritePack: angledSpritePack,
        appearance: npc.appearance,
        frameIndex: npcFrameIdx,
        direction: npcDir8,
        pose: npcPose,
        warmReaction: warm,
        pointAngleRad: pointAngle,
      );
      if (npcSeat != null) {
        sprite = npcSeat.isLying
            ? TownRoomArt.applyLyingPoseToSpriteCopy(
                sprite.px,
                w: sprite.w,
                h: sprite.h,
              )
            : TownRoomArt.applySeatedPoseToSpriteCopy(
                sprite.px,
                w: sprite.w,
                h: sprite.h,
              );
      }
      if (heldItemId != null) {
        sprite = applyOfferedItemToSpriteCopy(
          sprite.px,
          itemId: heldItemId,
          w: sprite.w,
          h: sprite.h,
          facingLeft: npcDir8.isLeftFacing,
        );
      }
      return TownRoomFx.cropAndSmoothScale(
        sprite,
        'n3d|${npc.id}|${npcDir8.id}|${npcPose.name}|${angleCacheKey(pointAngle)}|$npcFrameIdx|${warm ? 1 : 0}$seatSuffix$heldSuffix',
        factor: TownRoomFx.isKidBody(bodyId) ? 1.02 : 1.32,
      );
    }

    final targetRect2d = pointTargetKey != null ? rect2d(pointTargetKey) : null;
    final pointAngle = isPointing
        ? resolvePointAngleRad(
            fromX: initialSpot.x,
            fromY: initialSpot.y - 36.0,
            targetRect: targetRect2d,
          )
        : null;
    final npcDir2d = isBackTurned
        ? CreatorDirection.back
        : (isCompanion ? companionDirection : CreatorDirection.front);
    var sprite = TownRoomArt.composeNpcSprite(
      spritePack: spritePack,
      appearance: npc.appearance,
      frameIndex: npcFrameIdx,
      direction: npcDir2d,
      pose: npcPose,
      warmReaction: warm,
      pointAngleRad: pointAngle,
    );
    if (npcSeat != null) {
      sprite = npcSeat.isLying
          ? TownRoomArt.applyLyingPoseToSpriteCopy(
              sprite.px,
              w: sprite.w,
              h: sprite.h,
            )
          : TownRoomArt.applySeatedPoseToSpriteCopy(
              sprite.px,
              w: sprite.w,
              h: sprite.h,
            );
    }
    if (heldItemId != null) {
      sprite = applyOfferedItemToSpriteCopy(
        sprite.px,
        itemId: heldItemId,
        w: sprite.w,
        h: sprite.h,
        facingLeft: npcDir2d == CreatorDirection.left,
      );
    }
    if (TownRoomFx.isKidBody(bodyId)) {
      sprite = TownRoomFx.kidSprite(
        sprite,
        'n|${npc.id}|${npcDir2d.id}|${npcPose.name}|${angleCacheKey(pointAngle)}|$npcFrameIdx|${warm ? 1 : 0}$seatSuffix$heldSuffix',
      );
    }
    return sprite;
  }

  /// Composites an offered/held item into the NPC's outstretched hand inside `[w] x [h]`.
  static Sprite applyOfferedItemToSpriteCopy(
    Uint32List src, {
    required String itemId,
    int w = 48,
    int h = 64,
    bool facingLeft = false,
  }) {
    final copy = Uint32List.fromList(src);
    final raw = TownRoomArt.buildPorchHeldThingSprite(
      itemId: itemId,
      maxPours: null,
      liquidId: itemId == 'item_juice'
          ? 'juice'
          : (itemId == 'item_water' ? 'water' : null),
    );
    final itemScale = math.max(1, (h / 48.0).round());
    final itemSprite = TownRoomFx.scaleNearest(raw, itemScale);
    var minX = w, maxX = -1, minY = h, maxY = -1;
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if ((copy[row + x] >>> 24) == 0) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    final cx = maxX >= minX ? ((minX + maxX) >> 1) : (w >> 1);
    final bodyH = maxY >= minY ? (maxY - minY + 1) : (h >> 1);
    final handY =
        (minY < h ? minY : 0) + (bodyH * 0.48).round() - (itemSprite.h >> 1);
    final handX = facingLeft
        ? math.max(0, (minX < w ? minX : cx) - (itemSprite.w ~/ 3))
        : math.min(
            w - itemSprite.w,
            (maxX >= 0 ? maxX : cx) - (itemSprite.w * 2 ~/ 3),
          );
    final ox = handX.clamp(0, math.max(0, w - itemSprite.w)).toInt();
    final oy = handY.clamp(0, math.max(0, h - itemSprite.h)).toInt();
    for (var y = 0; y < itemSprite.h; y++) {
      final dstY = oy + y;
      if (dstY < 0 || dstY >= h) continue;
      for (var x = 0; x < itemSprite.w; x++) {
        final dstX = ox + x;
        if (dstX < 0 || dstX >= w) continue;
        final c = itemSprite.px[y * itemSprite.w + x];
        if ((c >>> 24) != 0) copy[dstY * w + dstX] = c;
      }
    }
    return Sprite(w, h, copy);
  }

  /// Composes the guest sprite inside [scene3d.windowOpening] when visible
  /// and shutters are open, including rigged pointing poses toward targets.
  static Sprite? composeWindowGuest({
    required Town3dRoomScene scene3d,
    required Town3dCornerBake bake,
    required TownPack pack,
    required RoomScript? roomScript,
    required Set<String> activeFlags,
    required TownRoomCorner corner,
    required int animTick,
    required TownLight light,
    required bool useAngled3d,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required Map<String, TownPicRect> npcHitRects,
    Map<String, TownDrawnFigure>? npcDrawnOut,
  }) {
    final w = scene3d.windowOpening;
    final script = roomScript;
    if (w == null || script == null) return null;
    final winRect = scene3d.windowOpeningScreenRect(bake);
    if (winRect == null) return null;

    final shutters = w.shuttersFixtureId != null
        ? script.propStates[w.shuttersFixtureId!]
        : null;
    final shuttersOpen = shutters != null
        ? shutters == 'open'
        : (w.shuttersFlag == null || !activeFlags.contains(w.shuttersFlag!));
    if (!shuttersOpen) return null;

    final guests = script.npcs;
    var guest = w.guestNpcId != null ? guests[w.guestNpcId!] : null;
    if (guest == null || !guest.visible || guest.location != 'at_window') {
      guest = null;
      for (final g in guests.values) {
        if (g.visible && g.location == 'at_window') {
          guest = g;
          break;
        }
      }
    }
    if (guest == null || !guest.visible || guest.location != 'at_window') {
      return null;
    }
    final guestNpc = pack.npcs[guest.npcId];
    if (guestNpc == null) return null;

    final frame = (animTick ~/ 5) % 2;
    final guestPose = poseFromScript(guest.pose);
    final isPointing = isPointingPose(guestPose);
    final pointTargetKey =
        guest.pointTargetId ??
        (isPointing
            ? (script.highlightTargetId ?? script.guidedDoorwayId)
            : null);
    final pointTargetRect = pointTargetKey != null
        ? rect3d(scene3d, bake, pointTargetKey, npcHitRects: npcHitRects)
        : null;
    final double? pointAngleRad = isPointing
        ? (resolvePointAngleRad(
                fromX: winRect.x + winRect.w * 0.5,
                fromY: winRect.y + winRect.h * 0.5,
                targetRect: pointTargetRect,
              ) ??
              0.55)
        : null;
    final raw = useAngled3d
        ? TownRoomArt.composeNpcSprite8(
            spritePack: angledSpritePack,
            appearance: guestNpc.appearance,
            frameIndex: frame,
            direction: CharacterDirection8.fromWorldYaw(
              characterFacingYaw: math.pi / 2,
              cameraCornerYaw: corner.yaw,
            ),
            pose: guestPose,
            pointAngleRad: pointAngleRad,
          )
        : TownRoomArt.composeNpcSprite(
            spritePack: spritePack,
            appearance: guestNpc.appearance,
            frameIndex: frame,
            direction: CreatorDirection.front,
            pose: guestPose,
            pointAngleRad: pointAngleRad,
          );
    final lit = TownRoomFx.lit(
      TownRoomFx.cropAndSmoothScale(
        raw,
        'win|${guest.npcId}|${corner.name}|$frame|${guestPose.name}|${angleCacheKey(pointAngleRad)}',
        factor: 1.0,
      ),
      light,
    );
    npcHitRects[guest.npcId] = winRect;
    npcDrawnOut?[guest.npcId] = (
      sprite: lit,
      x: winRect.x + winRect.w * 0.5,
      y: winRect.y + winRect.h,
    );
    return lit;
  }
}
