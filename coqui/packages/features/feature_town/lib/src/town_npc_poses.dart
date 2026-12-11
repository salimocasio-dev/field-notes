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
import 'package:feature_town/src/town_room_visuals.dart'
    show TownDrawnFigure, TownRoomVisualBundle;

/// Rigged pointing-arm sprite composition and script pose resolution for NPCs.
abstract final class TownNpcPoses {
  /// Placeholder sprite for animal NPCs when world sprites are not loaded yet.
  static Sprite buildAnimalPlaceholderSprite() {
    final b = Buf(16, 16);
    b.ell(8, 10, 5.5, 4, [TownRoomArt.mint, TownRoomArt.tealLight]);
    b.ell(6, 6, 2, 2, [TownRoomArt.cream]);
    b.ell(10, 6, 2, 2, [TownRoomArt.cream]);
    b.px(6, 6, TownRoomArt.outline);
    b.px(10, 6, TownRoomArt.outline);
    return b.outline(TownRoomArt.outline).done();
  }

  /// Converts a script pose string into a [TownNpcPose].
  static TownNpcPose poseFromScript(String? raw) => switch (raw) {
    'pointing' => TownNpcPose.pointing,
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
          return t.screenRect(bake.engine.W, bake.engine.H);
        }
      }
      for (final t in resolved) {
        if (t.touchAreaId == mapped ||
            t.itemId == mapped ||
            t.doorwayId == mapped) {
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

  /// Whether [hit] resolves to [targetId] directly, via alias, or via [targets].
  static bool hitMatchesTargetId(
    TownRoomVisualBundle bundle,
    Town3dHitTarget hit,
    String targetId,
    Map<String, RoomTarget>? targets,
  ) {
    final mapped = bundle.scene3d?.highlightTargetAliases[targetId] ?? targetId;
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
    if (scene3d == null) return null;
    final bake = scene3d.bakeFor(block, corner);
    final pad = 4.0 * (bake.engine.S / 46.0);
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
        final r = t.screenRect(bake.engine.W, bake.engine.H);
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
      if (scene3d != null && scene3d.isDisfavoredApproachPoint(cand)) {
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
        bestFgFloorOnly ??
        bestRearBoth ??
        bestRearFloorOnly ??
        bestDisplaced ??
        anchor;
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
    final origCopy = Uint32List.fromList(baseCopy);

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
    final hairRamp = _rampForId(
      appearance.hairColorId,
      TownCharacterSwatches.hairColors,
    );

    final pxSize = math.max(1, (h / 64.0).round());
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
    final sx = centerX + (pointRight ? 1 : -1) * bodyW * 0.18;
    final sy = minY + bodyH * (kneeling ? 0.44 : 0.38);

    // 1. Suppress the resting arm on the pointing side so the character keeps
    // strictly 2 arms (1 resting + 1 pointing).
    final bandTop = math.max(0, (minY + bodyH * 0.36).floor());
    final bandBot = math.min(h - 1, (minY + bodyH * 0.72).ceil());
    final handTop = math.max(bandTop, (minY + bodyH * 0.54).floor());
    final sideMinX = pointRight
        ? math.max(minX, (centerX + bodyW * 0.16).floor() + 1)
        : minX;
    final sideMaxX = pointRight
        ? maxX
        : math.min(maxX, (centerX - bodyW * 0.16).ceil() - 1);

    bool matchesRamp(int px, Uint32List ramp) {
      if ((px >>> 24) == 0) return false;
      final r = px & 0xFF;
      final g = (px >> 8) & 0xFF;
      final b = (px >> 16) & 0xFF;
      for (final rc in ramp) {
        if ((r - (rc & 0xFF)).abs() <= 16 &&
            (g - ((rc >> 8) & 0xFF)).abs() <= 16 &&
            (b - ((rc >> 16) & 0xFF)).abs() <= 16) {
          return true;
        }
      }
      return false;
    }

    if (sideMinX <= sideMaxX && bandTop <= bandBot) {
      int? armCutX;
      // Check hip/waist torso edge below the hand band for outer arm clearance.
      final centerXi = centerX.round().clamp(minX, maxX);
      for (var y = bandTop; y <= bandBot; y++) {
        final row = y * w;
        var seenOpaque = false;
        var seenGap = false;
        if (pointRight) {
          for (var x = centerXi; x <= maxX; x++) {
            final opaque = (baseCopy[row + x] >>> 24) != 0;
            if (!seenGap) {
              if (opaque) {
                seenOpaque = true;
              } else if (seenOpaque) {
                seenGap = true;
              }
            } else if (opaque &&
                x >= sideMinX &&
                !matchesRamp(baseCopy[row + x], hairRamp)) {
              armCutX = armCutX == null ? x : math.min(armCutX, x);
              break;
            }
          }
        } else {
          for (var x = centerXi; x >= minX; x--) {
            final opaque = (baseCopy[row + x] >>> 24) != 0;
            if (!seenGap) {
              if (opaque) {
                seenOpaque = true;
              } else if (seenOpaque) {
                seenGap = true;
              }
            } else if (opaque &&
                x <= sideMaxX &&
                !matchesRamp(baseCopy[row + x], hairRamp)) {
              armCutX = armCutX == null ? x : math.max(armCutX, x);
              break;
            }
          }
        }
      }
      // Also check hand skin pixels in the lower arm band (for 3/4 views where
      // the hanging arm sits flush against the torso without a transparent gap).
      for (var y = handTop; y <= bandBot; y++) {
        final row = y * w;
        if (pointRight) {
          for (var x = sideMinX; x <= sideMaxX; x++) {
            if (matchesRamp(baseCopy[row + x], skinRamp)) {
              armCutX = armCutX == null ? x : math.min(armCutX, x);
              break;
            }
          }
        } else {
          for (var x = sideMaxX; x >= sideMinX; x--) {
            if (matchesRamp(baseCopy[row + x], skinRamp)) {
              armCutX = armCutX == null ? x : math.max(armCutX, x);
              break;
            }
          }
        }
      }
      if (armCutX != null) {
        final cutStart = pointRight ? math.max(sideMinX, armCutX) : sideMinX;
        final cutEnd = pointRight ? sideMaxX : math.min(sideMaxX, armCutX);
        final cleared = Uint8List(w * h);
        for (var y = bandTop; y <= bandBot; y++) {
          final row = y * w;
          for (var x = cutStart; x <= cutEnd; x++) {
            final px = baseCopy[row + x];
            if ((px >>> 24) == 0 || matchesRamp(px, hairRamp)) continue;
            baseCopy[row + x] = 0;
            cleared[row + x] = 1;
          }
        }
        // Seal any exposed torso edge pixel cleanly with 1-px outline.
        for (var y = bandTop; y <= bandBot; y++) {
          final row = y * w;
          for (var x = minX; x <= maxX; x++) {
            final px = baseCopy[row + x];
            if ((px >>> 24) == 0) continue;
            final touchesCleared =
                (x > 0 && cleared[row + x - 1] != 0) ||
                (x + 1 < w && cleared[row + x + 1] != 0) ||
                (y > 0 && cleared[(y - 1) * w + x] != 0) ||
                (y + 1 < h && cleared[(y + 1) * w + x] != 0);
            if (!touchesCleared) continue;
            final r = px & 0xFF;
            final g = (px >> 8) & 0xFF;
            final b = (px >> 16) & 0xFF;
            if (r > 56 || g > 56 || b > 56) {
              baseCopy[row + x] = TownRoomArt.outline;
            }
          }
        }
      }
    }

    // 2. Solid, gap-free distance-to-segment capsule rasterization.
    final armLen = (bodyH * 0.24).clamp(6.0 * scale, 12.5 * scale);
    final gw = (w + pxSize - 1) ~/ pxSize;
    final gh = (h + pxSize - 1) ~/ pxSize;
    final armGrid = Uint32List(gw * gh);
    final sxG = sx / pxSize;
    final syG = sy / pxSize;
    final armLenG = math.max(3.0, armLen / pxSize);
    final fingerLenG = (2.0 * scale / pxSize).clamp(1.0, 3.0);
    final exG = sxG + dx * armLenG;
    final eyG = syG + dy * armLenG;
    final fxG = sxG + dx * (armLenG + fingerLenG);
    final fyG = syG + dy * (armLenG + fingerLenG);

    void setTexel(int gx, int gy, int color) {
      if (gx < 0 || gx >= gw || gy < 0 || gy >= gh) return;
      armGrid[gy * gw + gx] = color;
    }

    final gMinX = math.max(0, (math.min(sxG, fxG) - 2.0).floor());
    final gMaxX = math.min(gw - 1, (math.max(sxG, fxG) + 2.0).ceil());
    final gMinY = math.max(0, (math.min(syG, fyG) - 2.0).floor());
    final gMaxY = math.min(gh - 1, (math.max(syG, fyG) + 2.0).ceil());

    for (var gy = gMinY; gy <= gMaxY; gy++) {
      for (var gx = gMinX; gx <= gMaxX; gx++) {
        final vx = gx - sxG;
        final vy = gy - syG;
        final proj = vx * dx + vy * dy;
        final perp = vx * (-dy) + vy * dx;
        final upperPerp = pointRight ? perp : -perp;

        final t = (proj / armLenG).clamp(0.0, 1.0);
        final cx1 = sxG + dx * t * armLenG;
        final cy1 = syG + dy * t * armLenG;
        final dx1 = gx - cx1;
        final dy1 = gy - cy1;
        if (dx1 * dx1 + dy1 * dy1 <= 1.15 * 1.15) {
          final color = t <= 0.45
              ? (upperPerp <= 0 ? sleeveRamp[3] : sleeveRamp[2])
              : (upperPerp <= 0 ? skinRamp[3] : skinRamp[2]);
          setTexel(gx, gy, color);
          continue;
        }

        final u = ((proj - armLenG) / fingerLenG).clamp(0.0, 1.0);
        final cx2 = exG + dx * u * fingerLenG;
        final cy2 = eyG + dy * u * fingerLenG;
        final dx2 = gx - cx2;
        final dy2 = gy - cy2;
        if (dx2 * dx2 + dy2 * dy2 <= 0.70 * 0.70) {
          setTexel(gx, gy, skinRamp[3]);
        }
      }
    }

    void paintTexel(int gx, int gy, int color) {
      final x0 = gx * pxSize;
      final y0 = gy * pxSize;
      final x1 = math.min(w, x0 + pxSize);
      final y1 = math.min(h, y0 + pxSize);
      for (var y = y0; y < y1; y++) {
        final row = y * w;
        for (var x = x0; x < x1; x++) {
          baseCopy[row + x] = color;
        }
      }
    }

    bool isOrigTransparent(int gx, int gy) {
      final x0 = gx * pxSize;
      final y0 = gy * pxSize;
      final x1 = math.min(w, x0 + pxSize);
      final y1 = math.min(h, y0 + pxSize);
      for (var y = y0; y < y1; y++) {
        final row = y * w;
        for (var x = x0; x < x1; x++) {
          if ((origCopy[row + x] >>> 24) != 0) return false;
        }
      }
      return true;
    }

    // 3. Exterior-only 1-texel pixel-art outline around the arm fill.
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        if (armGrid[gy * gw + gx] != 0) continue;
        final touchesArm =
            (gx > 0 && armGrid[gy * gw + gx - 1] != 0) ||
            (gx + 1 < gw && armGrid[gy * gw + gx + 1] != 0) ||
            (gy > 0 && armGrid[(gy - 1) * gw + gx] != 0) ||
            (gy + 1 < gh && armGrid[(gy + 1) * gw + gx] != 0);
        if (touchesArm && isOrigTransparent(gx, gy)) {
          paintTexel(gx, gy, TownRoomArt.outline);
        }
      }
    }
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        final c = armGrid[gy * gw + gx];
        if (c != 0) paintTexel(gx, gy, c);
      }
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
    Map<String, String> propStates = const {},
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
      var npcDir8 = CharacterDirection8.fromWorldYaw(
        characterFacingYaw: npcWorldYaw,
        cameraCornerYaw: corner.yaw,
      );
      if (!isBackTurned &&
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
      final npcProj = bake3d.projectFloor(initialSpot.x, initialSpot.y);
      final pointAngle = isPointing
          ? resolvePointAngleRad(
              fromX: npcProj.x,
              fromY: npcProj.y - (TownRoomFx.isKidBody(bodyId) ? 62.0 : 104.0),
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
    Map<String, String> propStates = const {},
    bool forceWindowGuest = false,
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
            direction: CharacterDirection8.front,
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
