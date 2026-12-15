import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_light.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_actor_sprite_cache.dart';
import 'package:feature_town/src/town_npc_layout.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_visuals.dart'
    show TownDrawnFigure, TownRoomVisualBundle;
import 'package:feature_town/src/town_sprite_scaler.dart';

/// Rigged pointing-arm sprite composition and script pose resolution for NPCs.
abstract final class TownNpcPoses {
  /// Canonical semantic key for [a].
  static String appearanceKey(CharacterAppearance a) =>
      TownActorSpriteCache.appearanceKey(a);

  /// Placeholder sprite for animal NPCs when world sprites are not loaded yet.
  static Sprite buildAnimalPlaceholderSprite() {
    final b = TownSpriteDrawer(16, 16);
    b.ell(8, 10, 5.5, 4, [TownRoomArt.mint, TownRoomArt.tealLight]);
    b.ell(6, 6, 2, 2, [TownRoomArt.cream]);
    b.ell(10, 6, 2, 2, [TownRoomArt.cream]);
    b.px(6, 6, TownRoomArt.outline);
    b.px(10, 6, TownRoomArt.outline);
    return b.outline(TownRoomArt.outline).done();
  }

  /// Converts a script pose string into a [TownNpcPose].
  static TownNpcPose poseFromScript(String? raw) => switch (raw) {
    'kneeling' => TownNpcPose.kneeling,
    'invite' || 'pointing' => TownNpcPose.pointing,
    'kneeling_point' => TownNpcPose.kneelingPoint,
    'waving' || 'laughing' => TownNpcPose.waving,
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

  /// Looks up a 3D hit target for [key] (resolving highlight target aliases
  /// and preferring exact `id` matches before touch-area/item/doorway matches).
  static Town3dHitTarget? find3dHitTarget(
    Town3dRoomScene scene3d,
    Town3dCornerBake bake,
    String key, {
    Map<String, String> propStates = const {},
  }) {
    final mapped = scene3d.highlightTargetAliases[key] ?? key;
    final targets = propStates.isEmpty
        ? bake.hitTargets
        : scene3d.resolveHitTargets(bake, propStates: propStates);
    for (final t in targets) {
      if (t.id == mapped || t.id == key) return t;
    }
    for (final t in targets) {
      if (t.touchAreaId == mapped ||
          t.itemId == mapped ||
          t.doorwayId == mapped) {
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
    if ((key == 'player' || key == RoomHighlight.heldItem) &&
        playerRect != null) {
      return playerRect;
    }
    final mapped = scene3d.highlightTargetAliases[key] ?? key;
    if (propStates.isNotEmpty) {
      final resolved = scene3d.resolveHitTargets(bake, propStates: propStates);
      for (final t in resolved) {
        if (t.id == mapped || t.id == key) {
          return t.screenRect(bake.width, bake.height);
        }
      }
      for (final t in resolved) {
        if (t.touchAreaId == mapped ||
            t.itemId == mapped ||
            t.doorwayId == mapped) {
          return t.screenRect(bake.width, bake.height);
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

  /// Whether [hit] resolves to [targetId] directly, via alias, or via [targets].
  static bool hitMatchesTargetId(
    TownRoomVisualBundle bundle,
    Town3dHitTarget hit,
    String targetId,
    Map<String, RoomTarget>? targets,
  ) {
    final mapped = bundle.scene3d.highlightTargetAliases[targetId] ?? targetId;
    bool matches(String? value) => value == targetId || value == mapped;
    if (matches(hit.id) ||
        matches(hit.touchAreaId) ||
        matches(hit.itemId) ||
        matches(hit.doorwayId)) {
      return true;
    }
    final tid = hit.touchAreaId;
    if (tid != null && targets != null) {
      final rt = targets[tid];
      if (rt != null && matches(rt.id)) return true;
    }
    return false;
  }

  /// Returns the priority glowing 3D hit target at picture point `([px], [py])`
  /// when [priorityHighlightTargetId] is a non-NPC prop, seat, or doorway.
  static Town3dHitTarget? hitPriority3dTarget(
    TownRoomVisualBundle bundle,
    double px,
    double py, {
    required String? priorityHighlightTargetId,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required Map<String, TownPicRect> npcHitRects,
    required Set<String> excludedTouchAreaIds,
    required Map<String, String> propStates,
    required Map<String, RoomTarget>? targets,
  }) {
    if (priorityHighlightTargetId == null ||
        npcHitRects.containsKey(priorityHighlightTargetId)) {
      return null;
    }
    final hit = bundle.hitTest3d(
      px,
      py,
      corner: corner,
      block: block,
      excludedTouchAreaIds: excludedTouchAreaIds,
      includeDoorways: true,
      propStates: propStates,
    );
    if (hit != null &&
        hitMatchesTargetId(bundle, hit, priorityHighlightTargetId, targets)) {
      return hit;
    }
    if (priorityHighlightTargetId == 'ta_fh_front_house') return null;
    final scene3d = bundle.scene3d;
    final bake = scene3d.bakeFor(block, corner);
    final pad = 4.0 * (bake.scale / 46.0);
    final resolved = propStates.isEmpty
        ? bake.hitTargets
        : scene3d.resolveHitTargets(bake, propStates: propStates);
    for (final t in resolved) {
      if (t.touchAreaId != null &&
          excludedTouchAreaIds.contains(t.touchAreaId)) {
        continue;
      }
      if (!hitMatchesTargetId(bundle, t, priorityHighlightTargetId, targets)) {
        continue;
      }
      if (t.box.frontDepthAt(px, py) != null) return t;
      final matchRect = t.isSmall;
      if (matchRect) {
        final r = t.screenRect(bake.width, bake.height);
        final effPad = t.isSmall ? pad : 0.0;
        if (px >= r.x - effPad &&
            px <= r.x + r.w + effPad &&
            py >= r.y - effPad &&
            py <= r.y + r.h + effPad) {
          return t;
        }
      }
    }
    return null;
  }

  /// Chooses a walkable spot beside [anchor] avoiding NPC overlaps and tight pockets.
  static TownPoint pickStandSpotBesideNpc({
    required TownRoomVisualBundle bundle,
    required TownPoint anchor,
    required TownPoint player,
    required List<TownPoint> avoidAnchors,
    required TownRoomCorner corner,
    required TownTimeBlock block,
  }) {
    final scene3d = bundle.scene3d;
    // A seated actor's origin lies inside a solid chair. Approach its
    // walkable side, never an arbitrary edge of the footprint.
    for (final seat in scene3d.seats) {
      final centre = scene3d.roomFloorSpace.toLayout(seat.wx, seat.wy);
      if (centre != anchor) continue;
      final stand = seat.standPoint;
      final approach = bundle.runtime.clampToWalkable(stand.x, stand.y);
      final path = bundle.runtime.findPath(player, approach);
      if (player == approach || path.isNotEmpty && path.last == approach) {
        return approach;
      }
    }
    final rawAnchor = anchor;
    anchor = bundle.runtime.clampToWalkable(anchor.x, anchor.y);
    // An actor standing where the player may not (a clerk in the staff zone
    // behind a counter, #1568) is faced across that edge: step a short way
    // out from the nearest walkable floor, so the player waits at the counter
    // front instead of out in the middle of the room.
    if (!bundle.runtime.isWalkable(rawAnchor.x, rawAnchor.y)) {
      final space = scene3d.roomFloorSpace;
      final rawW = space.toWorld(rawAnchor.x, rawAnchor.y);
      final edgeW = space.toWorld(anchor.x, anchor.y);
      final dx = edgeW.x - rawW.x;
      final dy = edgeW.y - rawW.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len > 1e-6) {
        const stepOutWorld = 0.38;
        final out = space.toLayout(
          edgeW.x + dx / len * stepOutWorld,
          edgeW.y + dy / len * stepOutWorld,
        );
        final front = bundle.runtime.clampToWalkable(out.x, out.y);
        final path = bundle.runtime.findPath(player, front);
        final reachable =
            player == front ||
            (path.isNotEmpty &&
                (path.last.x - front.x).abs() <= 1 &&
                (path.last.y - front.y).abs() <= 1);
        final clearOfOthers = avoidAnchors.every((p) {
          if (p == rawAnchor) return true;
          final ox = front.x - p.x;
          final oy = front.y - p.y;
          return ox * ox + oy * oy >= 28.0 * 28.0 &&
              !(oy.abs() < 18.0 && ox.abs() < 34.0);
        });
        if (reachable &&
            clearOfOthers &&
            !scene3d.isDisfavoredApproachPoint(front)) {
          return front;
        }
      }
    }
    final avoidProj = [
      for (final p in avoidAnchors)
        bundle.projectFloorPoint(p.x, p.y, corner: corner, block: block),
    ];
    const offsets = <(double, double)>[
      (0, 32),
      (-36, 16),
      (36, 16),
      (-38, 0),
      (38, 0),
      (0, 44),
      (-48, 20),
      (48, 20),
      (-48, 0),
      (48, 0),
      (-36, -18),
      (36, -18),
      (0, -32),
    ];
    TownPoint? bestFgBoth;
    var bestFgBothDistSq = double.infinity;
    TownPoint? bestFgFloorOnly;
    var bestFgFloorDistSq = double.infinity;
    TownPoint? bestRearBoth;
    var bestRearBothDistSq = double.infinity;
    TownPoint? bestRearFloorOnly;
    var bestRearFloorDistSq = double.infinity;
    TownPoint? bestDisplaced;
    var bestDisplacedDistSq = double.infinity;

    for (final (ox, oy) in offsets) {
      final rawX = anchor.x + ox;
      final rawY = anchor.y + oy;
      final cand = bundle.runtime.clampToWalkable(rawX, rawY);
      if (scene3d.isDisfavoredApproachPoint(cand)) {
        continue;
      }
      if (!bundle.runtime.isSegmentWalkable(anchor, cand)) continue;
      final path = bundle.runtime.findPath(player, cand);
      if (path.isEmpty ||
          (path.last.x - cand.x).abs() > 1 ||
          (path.last.y - cand.y).abs() > 1) {
        continue;
      }
      var floorClear = true;
      for (final p in avoidAnchors) {
        final dx = cand.x - p.x;
        final dy = cand.y - p.y;
        if (dx * dx + dy * dy < 28.0 * 28.0 ||
            (dy.abs() < 18.0 && dx.abs() < 34.0)) {
          floorClear = false;
          break;
        }
      }
      if (!floorClear) continue;

      final pdx = cand.x - player.x;
      final pdy = cand.y - player.y;
      final distSq = pdx * pdx + pdy * pdy;
      final clampDx = cand.x - rawX;
      final clampDy = cand.y - rawY;
      if (clampDx * clampDx + clampDy * clampDy > 36.0) {
        if (distSq < bestDisplacedDistSq) {
          bestDisplacedDistSq = distSq;
          bestDisplaced = cand;
        }
        continue;
      }

      final candProj = bundle.projectFloorPoint(
        cand.x,
        cand.y,
        corner: corner,
        block: block,
      );
      final screenClear = avoidProj.every(
        (ap) =>
            (candProj.x - ap.x).abs() >= 96.0 ||
            (candProj.y - ap.y).abs() >= 110.0,
      );
      if (oy >= 0) {
        if (screenClear && distSq < bestFgBothDistSq) {
          bestFgBothDistSq = distSq;
          bestFgBoth = cand;
        }
        if (distSq < bestFgFloorDistSq) {
          bestFgFloorDistSq = distSq;
          bestFgFloorOnly = cand;
        }
      } else {
        if (screenClear && distSq < bestRearBothDistSq) {
          bestRearBothDistSq = distSq;
          bestRearBoth = cand;
        }
        if (distSq < bestRearFloorDistSq) {
          bestRearFloorDistSq = distSq;
          bestRearFloorOnly = cand;
        }
      }
    }

    return bestFgBoth ??
        bestRearBoth ??
        bestFgFloorOnly ??
        bestRearFloorOnly ??
        bestDisplaced ??
        player;
  }

  static Uint32List _rampForId(String id) =>
      CharacterCompositor.rampFromColor(TownCharacterSwatches.byId(id)!.color);

  static bool _matchesSwatch(int c, String swatchId) {
    if ((c >>> 24) < 128) return false;
    final sw = TownCharacterSwatches.byId(swatchId)!.color;
    final sr = (sw.r * 255).round();
    final sg = (sw.g * 255).round();
    final sb = (sw.b * 255).round();
    final r = c & 0xFF;
    final g = (c >>> 8) & 0xFF;
    final b = (c >>> 16) & 0xFF;
    final chroma =
        math.max(sr, math.max(sg, sb)) - math.min(sr, math.min(sg, sb));
    if (chroma < 18) {
      final dr = r - sr;
      final dg = g - sg;
      final db = b - sb;
      return dr * dr + dg * dg + db * db <= 56 * 56;
    }
    return (r * sg - g * sr).abs() <= 20 * math.max(1, sr + sg) &&
        (g * sb - b * sg).abs() <= 20 * math.max(1, sg + sb);
  }

  static CharacterAppearance houseAppearance(CharacterAppearance raw) =>
      raw.copyWith(
        gearIds: raw.gearIds
            .where((g) => g != 'acc_tote_bag' && g != 'acc_backpack')
            .toList(),
      );

  // A seated profile's feet shift the crop centre and resampling blends
  // shirt colours. Start at the target-facing outline of the upper torso.
  static TownPoint _shoulder(
    Sprite body, {
    required bool right,
    required bool kneeling,
    required bool seated,
    required bool child,
  }) {
    // The seat and kneel transforms shorten only the legs.
    final height = child ? .48 : .30;
    final ratio = seated
        ? height / .79
        : kneeling
        ? height / .70
        : height;
    final y = (body.h * ratio).round().clamp(0, body.h - 1);
    for (var i = 0; i < body.w; i++) {
      final x = right ? body.w - 1 - i : i;
      if (body.px[y * body.w + x] >>> 24 >= 128) {
        return (x: x.toDouble(), y: y.toDouble());
      }
    }
    return (x: body.w * (right ? .68 : .32), y: y.toDouble());
  }

  /// Reserve the full arm, fingertip and outline on either side of the body.
  static int pointingPadding(int height) => (height * .33).ceil();

  static double _shoulderHeight(bool kneeling, bool seated) => seated
      ? .47
      : kneeling
      ? .44
      : .38;

  /// Renders a rigged extended pointing arm onto a standing or kneeling NPC
  /// sprite buffer using the character's own sleeve and skin color ramps.
  static Sprite applyPointingPoseToSpriteCopy(
    Uint32List src, {
    required CharacterAppearance appearance,
    int w = 48,
    int h = 64,
    bool kneeling = false,
    bool seated = false,
    bool alreadyKneeling = false,
    bool? rightShoulder,
    TownPoint? shoulder,
    bool rearFacing = false,
    double? pointAngleRad,
    bool facingLeft = false,
    bool warmReaction = false,
    void Function(TownPoint)? raisedPalm,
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
    final origCopy = kneeling ? Uint32List.fromList(baseCopy) : src;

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

    final colors = CreatorCatalog.normalizeAppearance(appearance);
    final sleeve = _rampForId(colors.primaryColorId);
    final skin = _rampForId(colors.skinToneId);
    final bodyH = maxY - minY + 1;
    final bodyW = maxX - minX + 1;
    final angle = pointAngleRad ?? (facingLeft ? math.pi - .22 : .22);
    final dx = math.cos(angle), dy = math.sin(angle);
    final side = (rightShoulder ?? dx >= 0) ? 1 : -1;
    final center = (minX + maxX) * .5;
    final radius = math.max(1.15, bodyH * .033);
    final sx = shoulder?.x ?? center + side * bodyW * .18;
    // Extend pointing upper arm slightly into the shoulder/sleeve silhouette
    // when connecting onto anti-aliased sprites without shifting fingertip reach.
    final minAlong = (shoulder != null && raisedPalm == null)
        ? -math.max(2.0, radius * 1.1)
        : 0.0;
    final sy =
        shoulder?.y ??
        minY + bodyH * _shoulderHeight(kneeling || alreadyKneeling, seated);
    // Keep the resting silhouette intact. The far arm emerges from behind
    // the torso, so it cannot paint over the face, hem or trouser seams.
    // Shade the upper arm, forearm and fingertip at native resolution.
    final length = bodyH * .245;
    final tip = length + radius * 1.65;
    final elbow = (x: sx + side * length * .56, y: sy + length * .48);
    final palm = (x: sx + side * length * .94, y: sy - length * .36);
    raisedPalm?.call(palm);
    double armDistance(double x, double y, TownPoint a, TownPoint b) {
      final vx = b.x - a.x, vy = b.y - a.y;
      final t = (((x - a.x) * vx + (y - a.y) * vy) / (vx * vx + vy * vy)).clamp(
        0.0,
        1.0,
      );
      final ex = x - a.x - t * vx, ey = y - a.y - t * vy;
      return math.sqrt(ex * ex + ey * ey);
    }

    final reach = (tip + radius + 2).ceil();
    for (
      var y = math.max(0, sy.floor() - reach);
      y <= math.min(h - 1, sy.ceil() + reach);
      y++
    ) {
      for (
        var x = math.max(0, sx.floor() - reach);
        x <= math.min(w - 1, sx.ceil() + reach);
        x++
      ) {
        final along = (x - sx) * dx + (y - sy) * dy;
        final across = ((y - sy) * dx - (x - sx) * dy) * side;
        final end = along.clamp(minAlong, length);
        final finger = along.clamp(length, tip);
        final upper = raisedPalm == null
            ? 0.0
            : armDistance(x.toDouble(), y.toDouble(), (x: sx, y: sy), elbow);
        final forearm = raisedPalm == null
            ? 0.0
            : armDistance(x.toDouble(), y.toDouble(), elbow, palm);
        final dist = raisedPalm == null
            ? math.min(
                math.sqrt(math.pow(along - end, 2) + across * across) - radius,
                math.sqrt(math.pow(along - finger, 2) + across * across) -
                    radius * .51,
              )
            : math.min(upper - radius, forearm - radius * .72);
        final i = y * w + x;
        final origPx = origCopy[i];
        final origAlpha = origPx >>> 24;
        if (origAlpha != 0) {
          final isSkinOrSleeve =
              skin.contains(origPx) ||
              sleeve.contains(origPx) ||
              _matchesSwatch(origPx, colors.skinToneId) ||
              _matchesSwatch(origPx, colors.primaryColorId);
          final isShoulderSeamEdge =
              along >= -radius &&
              along <= radius * 1.5 &&
              across.abs() <= radius * 1.15 &&
              (origAlpha < 230 ||
                  ((origPx & 0xFF) < 70 &&
                      ((origPx >>> 8) & 0xFF) < 70 &&
                      ((origPx >>> 16) & 0xFF) < 70));
          if (rearFacing ||
              y >= minY + bodyH * .55 ||
              (!isSkinOrSleeve && !isShoulderSeamEdge)) {
            continue;
          }
        }
        if (dist <= 0) {
          final sleevePixel = raisedPalm == null
              ? along < length * .43
              : upper <= forearm;
          final ramp = sleevePixel ? sleeve : skin;
          baseCopy[i] =
              ramp[across < -radius * .48
                  ? 3
                  : across > radius * .42
                  ? 1
                  : 2];
        } else if (dist <= 1 && origCopy[i] >>> 24 == 0) {
          baseCopy[i] = TownRoomArt.outline;
        }
      }
    }

    if (warmReaction) {
      final out = TownRoomArt.composeWarmAccentCopy(baseCopy, w: w, h: h);
      return out;
    }
    return Sprite(w, h, baseCopy);
  }

  /// Composes, poses, points, seats, and scales one room NPC sprite for 3D or 2D,
  /// returning both the cached [Sprite] and a deterministic semantic [cacheKey].
  static ({Sprite sprite, String cacheKey}) composeRoomNpcSpriteWithKey({
    required TownNpc npc,
    bool measuring = false,
    bool walkingGuest = false,
    bool inHouse = false,
    Map<String, TownPoint> actorSpots = const {},
    Map<String, TownPicRect> actorBodies = const {},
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
    Map<String, String> propStates = const {},
  }) {
    final appearance = inHouse
        ? houseAppearance(npc.appearance)
        : npc.appearance;
    final received = propStates['receiving'] == npc.id
        ? propStates['received']
        : null;
    final drink = _isDrink(received ?? npcStageView?.heldItemId);
    final npcPose = received != null || drink
        ? TownNpcPose.idle
        : walkingGuest
        ? (initialSpot == scene3d?.roomSafeSpots[propStates['to']]
              ? TownNpcPose.idle
              : TownNpcPose.walk)
        : resolveNpcPose(
            isCompanion: isCompanion,
            companionPose: companionPose,
            stageView: npcStageView,
          );
    final isPointing = isPointingPose(npcPose);
    final pointTargetKey = npcStageView?.pose == 'invite'
        ? 'ta_fh_patio_ball'
        : isPointing
        ? resolvePointTargetKey(
            isCompanion: isCompanion,
            stageView: npcStageView,
            guidedTargetItemId: guidedTargetItemId,
            guidedDoorwayId: guidedDoorwayId,
          )
        : null;
    final bodyId = npc.appearance.bodyId;
    final heldItemId = received ?? npcStageView?.heldItemId;
    final warm = isCompanion && companionWarmReaction;

    if (useAngled3d && scene3d != null && bake3d != null) {
      final playerW = bake3d.floorSpace.toWorld(
        clampedPlayer.x,
        clampedPlayer.y,
      );
      final npcW = npcSeat == null
          ? bake3d.floorSpace.toWorld(initialSpot.x, initialSpot.y)
          : (x: npcSeat.wx, y: npcSeat.wy);
      final pointTarget3d = pointTargetKey != null
          ? find3dHitTarget(
              scene3d,
              bake3d,
              pointTargetKey,
              propStates: propStates,
            )
          : null;
      final targetRect3d = pointTargetKey != null
          ? rect3d(
              scene3d,
              bake3d,
              pointTargetKey,
              npcHitRects: npcHitRects,
              playerRect: playerRect3d,
              propStates: propStates,
            )
          : null;
      final recipient = actorSpots[pointTargetKey];
      final double npcWorldYaw;
      final dest = scene3d.roomSafeSpots[propStates['to']];
      if (walkingGuest && dest != null) {
        final start = scene3d.roomSafeSpots[propStates['from']] ?? initialSpot;
        npcWorldYaw = math.atan2(dest.y - start.y, dest.x - start.x);
      } else if (received != null || propStates['deliveryTarget'] == npc.id) {
        npcWorldYaw = math.atan2(playerW.y - npcW.y, playerW.x - npcW.x);
      } else if (isBackTurned) {
        final awayYaw = math.atan2(npcW.y - playerW.y, npcW.x - playerW.x);
        npcWorldYaw =
            CharacterDirection8.fromWorldYaw(
              characterFacingYaw: awayYaw,
              cameraCornerYaw: corner.yaw,
            ).isRearFacing
            ? awayYaw
            : corner.yaw - 3 * math.pi / 4;
      } else if (recipient != null) {
        final world = bake3d.floorSpace.toWorld(recipient.x, recipient.y);
        npcWorldYaw = math.atan2(world.y - npcW.y, world.x - npcW.x);
      } else if (isPointing && pointTarget3d != null) {
        final other = npcStageView?.pose == 'invite'
            ? find3dHitTarget(
                scene3d,
                bake3d,
                'ta_fh_patio_ball_small',
                propStates: propStates,
              )?.worldCenter
            : null;
        final aim = pointTarget3d.worldCenter;
        npcWorldYaw = math.atan2(
          (other == null ? aim.y : (aim.y + other.y) / 2) - npcW.y,
          (other == null ? aim.x : (aim.x + other.x) / 2) - npcW.x,
        );
      } else if (isPointing && pointTargetKey == 'player') {
        npcWorldYaw = math.atan2(playerW.y - npcW.y, playerW.x - npcW.x);
      } else if (npcSeat != null) {
        npcWorldYaw = npcSeat.facingYaw;
      } else if (npc.id == 'colmado_clerk' || npc.role == 'grocer') {
        // Address the aisle across the counter. The reverse cutaway keeps
        // the clerk's face readable from its own camera.
        npcWorldYaw = corner == TownRoomCorner.se || corner == TownRoomCorner.sw
            ? math.pi / 2
            : corner.yaw + math.pi / 4;
      } else {
        npcWorldYaw = isCompanion
            ? (companionWorldYaw ??
                  math.atan2(playerW.y - npcW.y, playerW.x - npcW.x))
            : (npcWorldYaws[npc.id] ??
                  (isGuest
                      ? math.atan2(playerW.y - npcW.y, playerW.x - npcW.x)
                      : (math.pi / 2)));
      }
      var npcDir8 = CharacterDirection8.fromWorldYaw(
        characterFacingYaw: npcWorldYaw,
        cameraCornerYaw: corner.yaw,
      );
      if (!isBackTurned &&
          !isPointing &&
          npc.appearance.hairId == 'hair_ponytail' &&
          npcDir8 == CharacterDirection8.front) {
        final playerProj = bake3d.projectFloor(
          clampedPlayer.x,
          clampedPlayer.y,
        );
        final npcProjCheck = bake3d.projectFloor(initialSpot.x, initialSpot.y);
        npcDir8 = playerProj.x > npcProjCheck.x
            ? CharacterDirection8.frontRight
            : CharacterDirection8.frontLeft;
      }
      final origin = npcSeat == null
          ? bake3d.projectFloor(initialSpot.x, initialSpot.y)
          : bake3d.projectWorld(npcSeat.wx, npcSeat.wy, npcSeat.seatZ);
      final targetBody = actorBodies[pointTargetKey];
      final second = npcStageView?.pose == 'invite'
          ? rect3d(
              scene3d,
              bake3d,
              'ta_fh_patio_ball_small',
              propStates: propStates,
            )
          : null;
      final target = targetBody != null
          ? (
              x: targetBody.x,
              y: targetBody.y,
              w: targetBody.w,
              h: targetBody.h * .78,
            )
          : second != null && targetRect3d != null
          ? (
              x: (second.x + targetRect3d.x) / 2,
              y: (second.y + targetRect3d.y) / 2,
              w: (second.w + targetRect3d.w) / 2,
              h: (second.h + targetRect3d.h) / 2,
            )
          : targetRect3d;
      final right = target == null
          ? !npcDir8.isLeftFacing
          : target.x + target.w / 2 >= origin.x;
      final stance = isPointing && inHouse
          ? (right ? CharacterDirection8.right : CharacterDirection8.left)
          : null;
      final kneeling = npcPose == TownNpcPose.kneelingPoint;
      final lyingHeadLeft = npcSeat != null && npcSeat.isLying
          ? TownNpcLayout.headOnLeft(bake3d, npcSeat)
          : true;
      final seatSuffix3d = npcSeat != null
          ? (npcSeat.isLying
                ? '|lie|hl${lyingHeadLeft ? 1 : 0}'
                : '|seat|${(stance ?? npcDir8).id}')
          : '';
      final heldSuffix3d = heldItemId != null && !npcDir8.isRearFacing
          ? '|held:$heldItemId|${received != null ? 1 : 0}'
          : '';
      final bodyCacheKey =
          'n3d|${npc.id}|${appearanceKey(appearance)}|${inHouse ? 1 : 0}|${npcDir8.id}|${stance?.id ?? ''}|${npcPose.name}|$npcFrameIdx|${warm ? 1 : 0}$seatSuffix3d$heldSuffix3d';

      final cachedBody = TownActorSpriteCache.npc3dCache[bodyCacheKey];
      final Sprite body;
      final String bodyGpuKey;
      if (cachedBody != null && identical(cachedBody.pack, angledSpritePack)) {
        TownActorSpriteCache.npc3dCache.remove(bodyCacheKey);
        TownActorSpriteCache.npc3dCache[bodyCacheKey] = cachedBody;
        body = cachedBody.sprite;
        bodyGpuKey = cachedBody.cacheKey;
      } else {
        var sprite = TownRoomArt.composeNpcSprite8(
          spritePack: angledSpritePack,
          appearance: appearance,
          frameIndex: npcFrameIdx,
          direction: npcDir8,
          stance: stance,
          pose: isPointing
              ? (kneeling ? TownNpcPose.kneeling : TownNpcPose.idle)
              : npcPose,
          warmReaction: warm,
        );
        if (npcSeat != null) {
          sprite = npcSeat.isLying
              ? TownRoomArt.applyLyingPoseToSpriteCopy(
                  sprite.px,
                  headLeft: lyingHeadLeft,
                  w: sprite.w,
                  h: sprite.h,
                )
              : TownRoomArt.applySeatedPoseToSpriteCopy(
                  sprite.px,
                  direction: stance ?? npcDir8,
                  w: sprite.w,
                  h: sprite.h,
                );
        }
        if (drink && !npcDir8.isRearFacing) {
          sprite = _holdDrink(
            sprite,
            appearance,
            heldItemId!,
            left: npcDir8.isLeftFacing,
            seated: npcSeat != null,
          );
        } else if (heldItemId != null && !npcDir8.isRearFacing) {
          final frame = angledSpritePack == null
              ? null
              : CharacterCompositor.resolveBodyFrame8(
                  pack: angledSpritePack,
                  rawAppearance: appearance,
                  direction: npcDir8,
                  pose: CreatorPose.idle,
                  frameIndex: npcFrameIdx,
                );
          sprite = applyOfferedItemToSpriteCopy(
            sprite.px,
            itemId: heldItemId,
            w: sprite.w,
            h: sprite.h,
            facingLeft: npcDir8.isLeftFacing,
            handX: received != null && frame != null
                ? frame.headX +
                      (npcDir8.isLeftFacing ? -1 : 1) * frame.headRadiusPx
                : frame?.handX,
            handY: received != null && frame != null
                ? frame.headY + frame.headRadiusPx * 1.8
                : npcPose == TownNpcPose.kneeling
                ? null
                : frame?.handY,
          );
        }
        body = TownRoomFx.cropAndSmoothScale(
          sprite,
          bodyCacheKey,
          factor: TownRoomFx.isKidBody(bodyId) ? 1.02 : 1.32,
        );
        bodyGpuKey = '$bodyCacheKey|${body.w}x${body.h}';
        TownActorSpriteCache.lruInsert(
          TownActorSpriteCache.npc3dCache,
          bodyCacheKey,
          (sprite: body, cacheKey: bodyGpuKey, pack: angledSpritePack),
        );
      }

      if (measuring || !isPointing) {
        return (sprite: body, cacheKey: bodyGpuKey);
      }

      final shoulder = _shoulder(
        body,
        right: right,
        kneeling: kneeling,
        seated: npcSeat != null,
        child: TownRoomFx.isKidBody(bodyId),
      );
      final anchorY = npcSeat == null
          ? body.h
          : (body.h * TownRoomArt.seatedHipAnchorRatio).round();
      final angle = resolvePointAngleRad(
        fromX: origin.x - (body.w >> 1) + shoulder.x,
        fromY: origin.y - anchorY + shoulder.y,
        targetRect: target,
      );
      final pointCacheKey =
          '$bodyCacheKey|pt:${right ? 1 : 0}:${kneeling ? 1 : 0}:${npcSeat != null ? 1 : 0}:${angleCacheKey(angle)}';
      final cachedPoint = TownActorSpriteCache.npc3dCache[pointCacheKey];
      if (cachedPoint != null &&
          identical(cachedPoint.pack, angledSpritePack)) {
        TownActorSpriteCache.npc3dCache.remove(pointCacheKey);
        TownActorSpriteCache.npc3dCache[pointCacheKey] = cachedPoint;
        return (sprite: cachedPoint.sprite, cacheKey: cachedPoint.cacheKey);
      }

      // Pad both sides so extending a hand cannot recenter the torso.
      final pad = pointingPadding(body.h);
      final width = body.w + 2 * pad;
      final padded = Uint32List(width * body.h);
      for (var y = 0; y < body.h; y++) {
        final start = y * width + pad;
        padded.setRange(start, start + body.w, body.px, y * body.w);
      }
      final pointed = applyPointingPoseToSpriteCopy(
        padded,
        appearance: appearance,
        w: width,
        h: body.h,
        alreadyKneeling: kneeling,
        seated: npcSeat != null,
        rightShoulder: right,
        shoulder: (x: shoulder.x + pad, y: shoulder.y),
        rearFacing: npcDir8.isRearFacing,
        pointAngleRad: angle,
        facingLeft: !right,
      );
      final pointedGpuKey = '$pointCacheKey|${pointed.w}x${pointed.h}';
      TownActorSpriteCache.lruInsert(
        TownActorSpriteCache.npc3dCache,
        pointCacheKey,
        (sprite: pointed, cacheKey: pointedGpuKey, pack: angledSpritePack),
      );
      return (sprite: pointed, cacheKey: pointedGpuKey);
    }

    final seatSuffix = npcSeat != null
        ? (npcSeat.isLying ? '|lie' : '|seat')
        : '';
    final heldSuffix = heldItemId != null ? '|held:$heldItemId' : '';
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
      appearance: appearance,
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
    if (drink && !isBackTurned) {
      sprite = _holdDrink(
        sprite,
        appearance,
        heldItemId!,
        left: npcDir2d == CreatorDirection.left,
        seated: npcSeat != null,
      );
    } else if (heldItemId != null) {
      sprite = applyOfferedItemToSpriteCopy(
        sprite.px,
        itemId: heldItemId,
        w: sprite.w,
        h: sprite.h,
        facingLeft: npcDir2d == CreatorDirection.left,
      );
    }
    final key2d =
        'n|${npc.id}|${npcDir2d.id}|${npcPose.name}|${angleCacheKey(pointAngle)}|$npcFrameIdx|${warm ? 1 : 0}$seatSuffix$heldSuffix';
    if (TownRoomFx.isKidBody(bodyId)) {
      sprite = TownRoomFx.kidSprite(sprite, key2d);
    }
    return (sprite: sprite, cacheKey: '$key2d|${spritePixelHash(sprite)}');
  }

  /// Composes, poses, points, seats, and scales one room NPC sprite for 3D or 2D.
  static Sprite composeRoomNpcSprite({
    required TownNpc npc,
    bool measuring = false,
    bool walkingGuest = false,
    bool inHouse = false,
    Map<String, TownPoint> actorSpots = const {},
    Map<String, TownPicRect> actorBodies = const {},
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
    Map<String, String> propStates = const {},
  }) => composeRoomNpcSpriteWithKey(
    npc: npc,
    measuring: measuring,
    walkingGuest: walkingGuest,
    inHouse: inHouse,
    actorSpots: actorSpots,
    actorBodies: actorBodies,
    npcStageView: npcStageView,
    isCompanion: isCompanion,
    isGuest: isGuest,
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
    initialSpot: initialSpot,
    spritePack: spritePack,
    angledSpritePack: angledSpritePack,
    guidedTargetItemId: guidedTargetItemId,
    guidedDoorwayId: guidedDoorwayId,
    playerRect3d: playerRect3d,
    npcHitRects: npcHitRects,
    rect2d: rect2d,
    propStates: propStates,
  ).sprite;

  /// Composites an offered/held item into the NPC's outstretched hand inside `[w] x [h]`.
  static Sprite applyOfferedItemToSpriteCopy(
    Uint32List src, {
    required String itemId,
    int w = 48,
    int h = 64,
    bool facingLeft = false,
    double? handX,
    double? handY,
  }) {
    final copy = Uint32List.fromList(src);
    final raw = TownRoomArt.buildPorchHeldThingSprite(
      itemId: itemId,
      maxPours: null,
      liquidId: itemId == 'item_juice'
          ? 'juice'
          : (itemId == 'item_water' ? 'water' : null),
    );
    final itemScale = math.max(1, (h / 84.0).round());
    final Sprite itemSprite;
    if (itemScale <= 1) {
      itemSprite = raw;
    } else {
      final scaled = TownSpriteScaler.smoothScale(
        TownPixels(raw.w, raw.h, raw.px),
        raw.w * itemScale,
        raw.h * itemScale,
      );
      itemSprite = Sprite(scaled.w, scaled.h, scaled.px);
    }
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

    final bodyH = maxY >= minY ? (maxY - minY + 1) : (h >> 1);
    final palmX = handX ?? (facingLeft ? minX : maxX).toDouble();
    final palmY = handY ?? minY + bodyH * .57;
    final ox = (palmX - itemSprite.w * .5).round().clamp(
      0,
      math.max(0, w - itemSprite.w),
    );
    final oy = (palmY - itemSprite.h * .68).round().clamp(
      0,
      math.max(0, h - itemSprite.h),
    );
    for (var y = 0; y < itemSprite.h; y++) {
      final dstY = oy + y;
      if (dstY < 0 || dstY >= h) continue;
      for (var x = 0; x < itemSprite.w; x++) {
        final dstX = ox + x;
        if (dstX < 0 || dstX >= w) continue;
        final c = itemSprite.px[y * itemSprite.w + x];
        if ((c >>> 24) != 0) copy[(dstY * w + dstX).toInt()] = c;
      }
    }
    return Sprite(w, h, copy);
  }

  // Front-facing window guests wave on screen right. Trace the gap between
  // the hanging hand and the hip, then join it back to the raised sleeve.
  // The warm-accent sprite is a private copy, never the cached idle frame.
  static TownPoint? _liftWindowArm(Sprite raw, CharacterAppearance appearance) {
    final px = raw.px, w = raw.w;
    final first = px.indexWhere((c) => c >>> 24 != 0);
    if (first < 0) return null;
    final top = first ~/ w;
    final height = px.lastIndexWhere((c) => c >>> 24 != 0) ~/ w - top + 1;
    final shoulderY = top + (height * .32).round();
    final colors = CreatorCatalog.normalizeAppearance(appearance);
    final skin = _rampForId(colors.skinToneId);
    final sleeve = _rampForId(colors.primaryColorId);

    bool armColor(int c) =>
        skin.contains(c) ||
        sleeve.contains(c) ||
        _matchesSwatch(c, colors.skinToneId) ||
        _matchesSwatch(c, colors.primaryColorId);
    final flank = w ~/ 2 + (height * .07).round();
    if (flank >= w) return null;
    int? seam;
    for (var y = top + (height * .42).round(); y < top + height * .68; y++) {
      final row = y * w;
      // Start inside the hip, clear of the gap between the legs.
      if (px[row + flank] >>> 24 == 0) continue;
      var x = flank;
      while (x < w && px[row + x] >>> 24 != 0) {
        x++;
      }
      final gap = x;
      while (x < w && px[row + x] >>> 24 == 0) {
        x++;
      }
      if (x == w) continue;
      if (seam == null) {
        seam = gap - 1;
        final outline = px[row + seam];
        // Above the gap the sleeve touches the shirt. Taper the shoulder
        // into the existing seam, keeping the original edge colour.
        for (var sy = shoulderY; sy < y; sy++) {
          final taper = (height * .035 - (sy - shoulderY) * .4).round();
          final edge = sy * w + seam + math.max<int>(0, taper);
          final end = (sy + 1) * w;
          if (edge >= end || px[edge] >>> 24 == 0) continue;
          if (!px.getRange(edge + 1, end).any(armColor)) continue;
          px[edge] = outline;
          px.fillRange(edge + 1, end, 0);
        }
      }
      // Only the detached hand/sleeve beyond the gap. Keep the hem intact.
      px.fillRange(row + x, row + w, 0);
    }
    if (seam == null) return null;
    return (x: seam.toDouble(), y: shoulderY.toDouble());
  }

  static bool _isDrink(String? id) =>
      id == 'item_water' || id == 'item_juice' || id == 'item_drinking_glass';

  static Sprite _holdDrink(
    Sprite body,
    CharacterAppearance appearance,
    String itemId, {
    required bool left,
    bool seated = false,
  }) {
    final shoulder = !left && !seated ? _liftWindowArm(body, appearance) : null;
    TownPoint? palm;
    final reaching = applyPointingPoseToSpriteCopy(
      body.px,
      appearance: appearance,
      w: body.w,
      h: body.h,
      seated: seated,
      shoulder: shoulder,
      facingLeft: left,
      rightShoulder: !left,
      raisedPalm: (p) => palm = p,
    );
    return applyOfferedItemToSpriteCopy(
      reaching.px,
      itemId: itemId,
      w: body.w,
      h: body.h,
      facingLeft: left,
      handX: palm?.x,
      handY: palm?.y,
    );
  }

  /// Composes the guest sprite inside [scene3d.windowOpening] when visible
  /// and shutters are open, returning the sprite and its deterministic key.
  static ({Sprite sprite, String cacheKey, String npcId})?
  composeWindowGuestWithKey({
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
    Map<String, String> propStates = const {},
    bool forceWindowGuest = false,
    bool applyLight = true,
  }) {
    final w = scene3d.windowOpening;
    final script = roomScript;
    if (w == null || script == null) return null;
    final winRect = scene3d.windowOpeningScreenRect(bake);
    if (winRect == null) return null;

    final shutters = w.shuttersFixtureId != null
        ? (propStates[w.shuttersFixtureId!] ??
              script.propStates[w.shuttersFixtureId!])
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
    if ((guest == null || !guest.visible || guest.location != 'at_window') &&
        forceWindowGuest &&
        w.guestNpcId != null) {
      guest = NpcStageView(
        npcId: w.guestNpcId!,
        visible: true,
        location: 'at_window',
      );
    }
    if (guest == null || !guest.visible || guest.location != 'at_window') {
      return null;
    }
    final guestNpc = pack.npcs[guest.npcId];
    if (guestNpc == null) return null;

    final activePack = useAngled3d ? angledSpritePack : spritePack;
    final frame = CreatorAnimationTiming.npcFrameIndex(
      activePack,
      walking: false,
      animTick: animTick,
      bodyId: guestNpc.appearance.bodyId,
    );
    final held = propStates['receiving'] == guest.npcId
        ? propStates['received'] ?? guest.heldItemId
        : guest.heldItemId;
    final guestPose = _isDrink(held)
        ? TownNpcPose.idle
        : switch (poseFromScript(guest.pose)) {
            TownNpcPose.kneeling => TownNpcPose.idle,
            TownNpcPose.kneelingPoint => TownNpcPose.pointing,
            final pose => pose,
          };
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
    final winSemanticKey =
        'wg|${guest.npcId}|${appearanceKey(guestNpc.appearance)}|${corner.name}|${useAngled3d ? 1 : 0}|$frame|$held|${guestPose.name}|${angleCacheKey(pointAngleRad)}';
    final cached = !applyLight
        ? TownActorSpriteCache.windowGuestCache[winSemanticKey]
        : null;
    final Sprite unlit;
    final String gpuKey;
    if (cached != null && identical(cached.pack, activePack)) {
      TownActorSpriteCache.windowGuestCache.remove(winSemanticKey);
      TownActorSpriteCache.windowGuestCache[winSemanticKey] = cached;
      unlit = cached.sprite;
      gpuKey = cached.cacheKey;
    } else {
      var raw = useAngled3d
          ? TownRoomArt.composeNpcSprite8(
              spritePack: angledSpritePack,
              appearance: houseAppearance(guestNpc.appearance),
              frameIndex: frame,
              direction: CharacterDirection8.front,
              pose: guestPose,
              pointAngleRad: pointAngleRad,
            )
          : TownRoomArt.composeNpcSprite(
              spritePack: spritePack,
              appearance: houseAppearance(guestNpc.appearance),
              frameIndex: frame,
              direction: CreatorDirection.front,
              pose: guestPose,
              pointAngleRad: pointAngleRad,
            );
      if (_isDrink(held)) {
        raw = _holdDrink(raw, guestNpc.appearance, held!, left: false);
      } else if (held != null) {
        raw = applyOfferedItemToSpriteCopy(
          raw.px,
          itemId: held,
          w: raw.w,
          h: raw.h,
        );
      } else if (guestPose == TownNpcPose.waving) {
        final shoulder = _liftWindowArm(raw, guestNpc.appearance);
        raw = applyPointingPoseToSpriteCopy(
          raw.px,
          w: raw.w,
          h: raw.h,
          appearance: guestNpc.appearance,
          shoulder: shoulder,
          pointAngleRad: frame == 0 ? -.93 : -1.12,
        );
      }
      unlit = TownRoomFx.cropAndSmoothScale(raw, winSemanticKey, factor: 1.0);
      gpuKey = '$winSemanticKey|${unlit.w}x${unlit.h}';
      if (!applyLight) {
        TownActorSpriteCache.lruInsert(
          TownActorSpriteCache.windowGuestCache,
          winSemanticKey,
          (sprite: unlit, cacheKey: gpuKey, pack: activePack),
          maxEntries: TownActorSpriteCache.maxWindowGuestEntries,
        );
      }
    }
    final lit = applyLight ? TownRoomFx.lit(unlit, light) : unlit;
    npcHitRects[guest.npcId] = winRect;
    npcDrawnOut?[guest.npcId] = (
      sprite: lit,
      x: winRect.x + winRect.w * 0.5,
      y: winRect.y + winRect.h,
    );
    return (sprite: lit, cacheKey: gpuKey, npcId: guest.npcId);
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
    Map<String, String> propStates = const {},
    bool forceWindowGuest = false,
    bool applyLight = true,
  }) => composeWindowGuestWithKey(
    scene3d: scene3d,
    bake: bake,
    pack: pack,
    roomScript: roomScript,
    activeFlags: activeFlags,
    corner: corner,
    animTick: animTick,
    light: light,
    useAngled3d: useAngled3d,
    spritePack: spritePack,
    angledSpritePack: angledSpritePack,
    npcHitRects: npcHitRects,
    npcDrawnOut: npcDrawnOut,
    propStates: propStates,
    forceWindowGuest: forceWindowGuest,
    applyLight: applyLight,
  )?.sprite;
}
