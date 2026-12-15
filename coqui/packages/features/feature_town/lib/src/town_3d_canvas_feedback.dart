import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart' show NeedArea;
import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:feature_town/src/play/room_views.dart'
    show RoomNeedCue, RoomNeedIcon;
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_need_icons.dart';
import 'package:feature_town/src/town_room_art.dart'
    show TownPicRect, TownPropKind;
import 'package:feature_town/src/town_sprite.dart';
import 'package:material_ui/material_ui.dart';

/// Immutable UI/coaching feedback geometry & animation state for one 3D frame.
final class Town3dFeedbackState {
  const Town3dFeedbackState({
    required this.itemSprites,
    required this.needSprites,
    required this.topNeed,
    required this.playerProjX,
    required this.playerProjY,
    required this.playerSpriteH,
    required this.slumpOffsetY,
    required this.lockedRects,
    required this.listeningRects,
    required this.guidedRect,
    required this.guidedPoolCenter,
    required this.guidedPoolRadius,
    required this.guidedIsDoorway,
    required this.guidedIsGable,
    required this.guidedChevron,
    required this.tappedRect,
    required this.tappedIsGable,
    required this.softOutlineRects,
    required this.softOutlineGable,
    required this.sparkleRect,
    required this.tapBounceRect,
    required this.tapBounceProgress,
    required this.tapRingPos,
    required this.tapRingIsInteractive,
    required this.tapRingProgress,
    required this.musicNoteRect,
    required this.actorWants,
    required this.activeNeedCueBubble,
    required this.kidMicBubbleBounds,
    required this.heldCorrection,
    required this.counterPlaced,
    required this.reduceMotion,
    required this.idleEscalationStage,
    required this.animTick,
    required this.animTimeSeconds,
    this.activePlacedItems = const [],
    this.topClearPicY = 0.0,
  });

  final Map<String, Sprite> itemSprites;
  final Map<NeedArea, Sprite> needSprites;
  final NeedArea? topNeed;
  final double playerProjX;
  final double playerProjY;
  final double playerSpriteH;
  final int slumpOffsetY;
  final List<TownPicRect> lockedRects;
  final List<TownPicRect> listeningRects;
  final TownPicRect? guidedRect;
  final Offset? guidedPoolCenter;
  final double guidedPoolRadius;
  final bool guidedIsDoorway;
  final bool guidedIsGable;
  final ({double x, double y, int dir})? guidedChevron;
  final TownPicRect? tappedRect;
  final bool tappedIsGable;
  final List<TownPicRect> softOutlineRects;
  final bool softOutlineGable;
  final TownPicRect? sparkleRect;
  final TownPicRect? tapBounceRect;
  final double tapBounceProgress;
  final Offset? tapRingPos;
  final bool tapRingIsInteractive;
  final double tapRingProgress;
  final TownPicRect? musicNoteRect;
  final List<({String actorId, String itemId, TownPicRect rect, bool gold})>
  actorWants;
  final ({RoomNeedCue cue, TownPicRect bounds})? activeNeedCueBubble;
  final TownPicRect? kidMicBubbleBounds;
  final double topClearPicY;
  final ({String itemId, Offset pos, TownPicRect? highlightRect})?
  heldCorrection;
  final ({String itemId, Offset pos})? counterPlaced;
  final bool reduceMotion;
  final int idleEscalationStage;
  final int animTick;
  final double animTimeSeconds;
  final List<({String itemId, TownPropKind kind, TownPicRect rect})>
  activePlacedItems;

  bool get needsAnimation =>
      !reduceMotion &&
      ((!guidedIsGable && guidedRect != null) ||
          musicNoteRect != null ||
          listeningRects.isNotEmpty ||
          activeNeedCueBubble != null ||
          actorWants.any((want) => itemSprites.containsKey(want.itemId)) ||
          kidMicBubbleBounds != null ||
          sparkleRect != null ||
          tapRingPos != null ||
          tapBounceRect != null ||
          activePlacedItems.any(
            (item) =>
                item.kind == TownPropKind.fan ||
                item.kind == TownPropKind.radio,
          ));
}

/// Complete immutable GPU render payload for one 3D room frame.
final class Town3dFrameState {
  const Town3dFrameState({
    required this.bake,
    required this.scene3d,
    required this.cam,
    this.propStates = const {},
    this.windowGuestNpcId,
    this.windowShuttersClosed = false,
    required this.dynamicPreOps,
    required this.actorOps,
    required this.dynamicPostOps,
    required this.sortedInteriorOps,
    required this.dimLonely,
    required this.feedback,
    this.dynamicOpsDependOnTime = false,
    this.hasIdleNpcFrames = false,
    this.hasAnimalHops = false,
  });

  final Town3dCornerBake bake;
  final Town3dRoomScene scene3d;
  final List<num> cam;
  final Map<String, String> propStates;
  final String? windowGuestNpcId;
  final bool windowShuttersClosed;
  final List<Town3dDrawOp> dynamicPreOps;
  final List<Town3dDrawOp> actorOps;
  final List<Town3dDrawOp> dynamicPostOps;
  final List<Town3dDrawOp> sortedInteriorOps;
  final bool dimLonely;
  final Town3dFeedbackState feedback;
  final bool dynamicOpsDependOnTime;
  final bool hasIdleNpcFrames;
  final bool hasAnimalHops;

  /// Returns the window guest's painted hit, or null for other actors.
  bool? windowGuestHit(String id, double x, double y) {
    if (id != windowGuestNpcId) return null;
    for (final op in dynamicPreOps.whereType<Town3dSpriteOp>()) {
      final corners = op.clipQuad;
      if (corners == null) continue;
      final clip = Path()..addPolygon(corners, true);
      if (!clip.contains(Offset(x, y))) return false;
      final source =
          op.srcRect ??
          Rect.fromLTWH(0, 0, op.sprite.w.toDouble(), op.sprite.h.toDouble());
      final px =
          source.left + (x - op.sx + op.anchorX) * source.width / op.dstW;
      var v = (y - op.sy + op.anchorY) / op.dstH;
      final stretch = op.verticalStretch;
      if (stretch != null) {
        v = v < stretch.destination
            ? v * stretch.source / stretch.destination
            : stretch.source +
                  (v - stretch.destination) *
                      (1.0 - stretch.source) /
                      (1.0 - stretch.destination);
      }
      final py = source.top + v * source.height;
      if (!source.contains(Offset(px, py))) return false;
      // Keep a slightly forgiving tap around the painted head and torso.
      for (
        var sy = math.max(0, py.floor() - 2);
        sy <= math.min(op.sprite.h - 1, py.floor() + 2);
        sy++
      ) {
        for (
          var sx = math.max(0, px.floor() - 2);
          sx <= math.min(op.sprite.w - 1, px.floor() + 2);
          sx++
        ) {
          if ((op.sprite.px[sy * op.sprite.w + sx] >>> 24) != 0) return true;
        }
      }
      return false;
    }
    return false;
  }

  /// Collects every GPU image texture/sprite entry referenced by this frame
  /// (used by `rasterize3dFrameForTest` to prewarm synchronously).
  Iterable<({String key, int width, int height, Uint32List pixels})>
  get requiredGpuImages sync* {
    for (final entry in requiredGpuImageEntries) {
      yield (
        key: entry.key,
        width: entry.width,
        height: entry.height,
        pixels: entry.pixels,
      );
    }
  }

  /// Collects every GPU image texture/sprite entry referenced by this frame
  /// along with its optional [slotKey] for partitioned caching and fallbacks.
  Iterable<
    ({String key, int width, int height, Uint32List pixels, String? slotKey})
  >
  get requiredGpuImageEntries sync* {
    for (final tex in bake.canvasScene.textures) {
      yield (
        key: tex.key,
        width: tex.width,
        height: tex.height,
        pixels: tex.pixels,
        slotKey: null,
      );
    }
    for (final sp in bake.canvasScene.sprites) {
      yield (
        key: sp.cacheKey,
        width: sp.sprite.w,
        height: sp.sprite.h,
        pixels: sp.sprite.px,
        slotKey: sp.slotKey,
      );
    }
    for (final op in [...dynamicPreOps, ...actorOps, ...dynamicPostOps]) {
      if (op is Town3dTexturedQuadOp) {
        yield (
          key: op.texture.key,
          width: op.texture.width,
          height: op.texture.height,
          pixels: op.texture.pixels,
          slotKey: null,
        );
      } else if (op is Town3dSpriteOp) {
        yield (
          key: op.cacheKey,
          width: op.sprite.w,
          height: op.sprite.h,
          pixels: op.sprite.px,
          slotKey: op.slotKey,
        );
      }
    }
    for (final w in feedback.actorWants) {
      final s = feedback.itemSprites[w.itemId];
      if (s != null) {
        yield (
          key: Town3dCanvasFeedback.itemCacheKey(w.itemId, s),
          width: s.w,
          height: s.h,
          pixels: s.px,
          slotKey: null,
        );
      }
    }
    final hc = feedback.heldCorrection;
    if (hc != null) {
      final s = feedback.itemSprites[hc.itemId];
      if (s != null) {
        yield (
          key: Town3dCanvasFeedback.itemCacheKey(hc.itemId, s),
          width: s.w,
          height: s.h,
          pixels: s.px,
          slotKey: null,
        );
      }
    }
    final cp = feedback.counterPlaced;
    if (cp != null) {
      final s = feedback.itemSprites[cp.itemId];
      if (s != null) {
        yield (
          key: Town3dCanvasFeedback.itemCacheKey(cp.itemId, s),
          width: s.w,
          height: s.h,
          pixels: s.px,
          slotKey: null,
        );
      }
    }
  }
}

/// Anti-aliased GPU vector stage coaching overlays, thought clouds, and cues.
abstract final class Town3dCanvasFeedback {
  static const Color _gold = NocheColors.next;
  static final Color _goldSoft = Color.lerp(
    NocheColors.next,
    NocheColors.text,
    0.42,
  )!;
  static final Color _goldWarm = Color.lerp(
    NocheColors.next,
    NocheColors.text,
    0.45,
  )!;
  static const Color _sky = NocheColors.listening;
  static final Color _teal = Color.lerp(
    NocheColors.right,
    NocheColors.text,
    0.58,
  )!;
  static const Color _cream = NocheColors.sepiaPage;
  static const Color _creamShade = NocheColors.sepiaRule;
  static const Color _outline = NocheColors.sepiaText;

  /// Stable GPU cache key for an item icon sprite.
  static String itemCacheKey(String itemId, Sprite s) =>
      'item_icon|$itemId|${spritePixelHash(s)}';

  static double _animT(Town3dFeedbackState fb) {
    if (fb.reduceMotion) return 0.0;
    return fb.animTimeSeconds > 0
        ? fb.animTimeSeconds * 14.0
        : fb.animTick.toDouble();
  }

  /// Picture-space bounds of the active cue, after the same bob and clamp
  /// used by the GPU painter.
  static Rect? activeNeedCueRect(Town3dFrameState frame) {
    final bounds = frame.feedback.activeNeedCueBubble?.bounds;
    return bounds == null ? null : _cueRect(frame, bounds);
  }

  static Rect _cueRect(Town3dFrameState frame, TownPicRect bounds) {
    final fb = frame.feedback;
    final bob = fb.reduceMotion
        ? 0.0
        : -3.0 * (0.5 + 0.5 * math.sin(_animT(fb) * 0.9));
    final maxTop = math.max(2.0, frame.cam[1] + frame.cam[3] - bounds.h - 2.0);
    final minTop = fb.topClearPicY.clamp(2.0, maxTop);
    return Rect.fromLTWH(
      bounds.x,
      (bounds.y + bob).clamp(minTop, maxTop),
      bounds.w,
      bounds.h,
    );
  }

  static Rect actorWantRect(Town3dFrameState frame, TownPicRect actor) {
    const bw = 72.0;
    const bh = 74.0;
    return _cueRect(frame, (
      x: (actor.x + actor.w * 0.5 - bw * 0.5).clamp(
        4.0,
        math.max(4.0, frame.bake.width - bw - 4.0),
      ),
      y: actor.y - bh - 12.0,
      w: bw,
      h: bh,
    ));
  }

  static Iterable<Rect> bubbleRects(Town3dFrameState frame) sync* {
    for (final want in frame.feedback.actorWants) {
      yield actorWantRect(frame, want.rect);
    }
    if (activeNeedCueRect(frame) case final rect?) {
      yield rect;
    } else if (frame.feedback.kidMicBubbleBounds case final bounds?) {
      yield _cueRect(frame, bounds);
    }
  }

  /// Paints all un-tinted vector stage feedback above the 3D scene.
  static void paint(
    Canvas canvas,
    Town3dFrameState frame,
    Town3dGpuImageCache imageCache,
  ) {
    final fb = frame.feedback;
    final t = _animT(fb);
    final pw = frame.bake.width.toDouble();
    final ph = frame.bake.height.toDouble();

    // 1. Tap bounce flash on target rect.
    if (fb.tapBounceRect != null && fb.tapBounceProgress > 0.0) {
      final lift = math.sin(fb.tapBounceProgress * math.pi) * 7.5;
      final r = fb.tapBounceRect!;
      final rr = RRect.fromRectAndRadius(
        Rect.fromLTWH(r.x, r.y - lift, r.w, r.h),
        const Radius.circular(8.0),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = NocheColors.sepiaPage.withValues(
            alpha: (0.28 * math.sin(fb.tapBounceProgress * math.pi)).clamp(
              0.0,
              1.0,
            ),
          ),
      );
    }

    // 2. Music note bobbing above companion.
    if (fb.musicNoteRect != null) {
      final mr = fb.musicNoteRect!;
      final bob = fb.reduceMotion
          ? 0.0
          : -3.5 * (0.5 + 0.5 * math.sin(t * 1.1));
      _drawMusicNote(
        canvas,
        Offset(
          (mr.x + mr.w * 0.68).clamp(18.0, pw - 22.0),
          (mr.y - 16.0 + bob).clamp(18.0, ph - 18.0),
        ),
      );
    }

    // 3. Actor item-want thought bubbles.
    if (fb.actorWants.isNotEmpty) {
      for (final want in fb.actorWants) {
        final icon = fb.itemSprites[want.itemId];
        if (icon == null) continue;
        final img = imageCache.imageFor(
          itemCacheKey(want.itemId, icon),
          icon.w,
          icon.h,
          icon.px,
        );
        Town3dBubbles.paintThoughtCloud(
          canvas,
          actorWantRect(frame, want.rect),
          gold: want.gold,
          content: (inner) {
            if (img != null) {
              _drawFittedImage(canvas, img, inner.deflate(6.0));
            }
          },
        );
      }
    }

    // 4. Active need cue / empty kid mic thought bubble / topNeed icon.
    if (activeNeedCueRect(frame) case final rect?) {
      Town3dBubbles.paintThoughtCloud(
        canvas,
        rect,
        content: (inner) => TownNeedIcons.paintNeedIcon(
          canvas,
          fb.activeNeedCueBubble!.cue.icon,
          inner,
        ),
      );
    } else if (fb.kidMicBubbleBounds case final bounds?) {
      Town3dBubbles.paintThoughtCloud(
        canvas,
        _cueRect(frame, bounds),
        content: (inner) => TownNeedIcons.paintMicIcon(canvas, inner),
      );
    } else if (fb.topNeed != null) {
      final icon = _needIconForArea(fb.topNeed!);
      final cx = fb.playerProjX.clamp(24.0, pw - 24.0);
      final cy = (fb.playerProjY - fb.playerSpriteH - 28.0 + fb.slumpOffsetY)
          .clamp(24.0, ph - 24.0);
      TownNeedIcons.paintNeedIcon(
        canvas,
        icon,
        Rect.fromCenter(center: Offset(cx, cy), width: 38.0, height: 38.0),
      );
    }

    // 5. Locked touch-area brackets.
    for (final r in fb.lockedRects) {
      _drawCornerBrackets(
        canvas,
        Rect.fromLTWH(r.x - 3.0, r.y - 3.0, r.w + 6.0, r.h + 6.0),
        _creamShade.withValues(alpha: 0.65),
      );
    }

    // 6. Listening prompt option highlights.
    if (fb.listeningRects.isNotEmpty) {
      final blink = 0.5 + 0.5 * math.sin(t * 2.2);
      final col = Color.lerp(_sky, _goldSoft, blink)!;
      for (final r in fb.listeningRects) {
        _drawDashedRRect(
          canvas,
          Rect.fromLTWH(r.x, r.y, r.w, r.h),
          col,
          strokeWidth: 3.0,
        );
      }
    }

    // 7. Guided target / doorway glow, floor pool, pip/arrow, and chevrons.
    final breath = fb.reduceMotion
        ? 0.72
        : 0.50 + 0.50 * (0.5 + 0.5 * math.sin(t * (2 * math.pi / 22.4)));
    final bounce = fb.reduceMotion
        ? 0.0
        : -4.5 * (0.5 + 0.5 * math.sin(t * 1.4));
    final microDy = (fb.idleEscalationStage >= 1 && !fb.reduceMotion)
        ? -3.0 * (0.5 + 0.5 * math.sin(t * 0.45))
        : 0.0;
    final guidedCol = Color.lerp(_gold, _goldSoft, breath)!;

    if (fb.guidedIsGable) {
      _drawGable(canvas, frame.bake.projection, _gold);
    } else if (fb.guidedRect != null) {
      final r = fb.guidedRect!;
      if (fb.guidedPoolCenter != null) {
        _drawFloorGlowPool(
          canvas,
          fb.guidedPoolCenter!,
          fb.guidedPoolRadius,
          breath: breath,
        );
      }
      _drawGlowRim(
        canvas,
        Rect.fromLTWH(r.x, r.y + microDy, r.w, r.h),
        breath: breath,
      );
      if (!fb.guidedIsDoorway) {
        _drawDownPip(
          canvas,
          Offset(
            (r.x + r.w * 0.5).clamp(14.0, pw - 14.0),
            (r.y - 16.0 + microDy + bounce).clamp(14.0, ph - 14.0),
          ),
          guidedCol,
        );
      } else {
        final ay = r.y + r.h + 26.0 <= ph - 6.0
            ? r.y + r.h + 16.0 + microDy + bounce
            : math.max(16.0, r.y - 18.0 + microDy + bounce);
        _drawGuideArrow(
          canvas,
          Offset((r.x + r.w * 0.5).clamp(16.0, pw - 16.0), ay),
          guidedCol,
        );
        if (fb.guidedChevron != null) {
          final c = fb.guidedChevron!;
          _drawChevronPulse(
            canvas,
            Offset(c.x, c.y),
            c.dir,
            t,
            fb.reduceMotion,
          );
        }
      }
      if (fb.idleEscalationStage >= 3) {
        final phase = fb.reduceMotion ? 0.4 : (t * 0.05) % 1.0;
        final radius = (12.0 + phase * 16.0) * 2.2;
        final alpha = (0.65 * (1.0 - phase * 0.6)).clamp(0.0, 1.0);
        canvas.drawCircle(
          Offset(r.x + r.w * 0.5, r.y + r.h * 0.5),
          radius,
          Paint()
            ..color = _goldWarm.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0,
        );
      }
    }

    // 8. Tapped target highlight.
    if (fb.tappedIsGable) {
      _drawGable(canvas, frame.bake.projection, _gold);
    } else if (fb.tappedRect != null) {
      final tr = fb.tappedRect!;
      _drawGlowRim(canvas, Rect.fromLTWH(tr.x, tr.y, tr.w, tr.h), breath: 1.0);
    }

    // 9. Touch-down tap ring.
    if (fb.tapRingPos != null && fb.tapRingProgress > 0.0) {
      final p = fb.tapRingProgress.clamp(0.0, 1.0);
      final alpha = (0.85 * (1.0 - p * 0.7)).clamp(0.0, 1.0);
      final rx = (10.0 + p * 20.0) * 2.2;
      final ry = fb.tapRingIsInteractive ? rx : rx * 0.55;
      final color = (fb.tapRingIsInteractive ? _goldWarm : NocheColors.text)
          .withValues(alpha: alpha);
      canvas.drawOval(
        Rect.fromCenter(center: fb.tapRingPos!, width: rx * 2, height: ry * 2),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.2,
      );
    }

    // 10. Held correction & counter placed item badges.
    if (fb.heldCorrection != null) {
      final hc = fb.heldCorrection!;
      if (hc.highlightRect != null) {
        final hr = hc.highlightRect!;
        _drawDashedRRect(
          canvas,
          Rect.fromLTWH(hr.x, hr.y, hr.w, hr.h),
          _gold,
          strokeWidth: 3.0,
        );
      }
      final s = fb.itemSprites[hc.itemId];
      if (s != null) {
        final img = imageCache.imageFor(
          itemCacheKey(hc.itemId, s),
          s.w,
          s.h,
          s.px,
        );
        _drawItemBadge(canvas, hc.pos, img, pw, ph);
      }
    }
    if (fb.counterPlaced != null) {
      final cp = fb.counterPlaced!;
      final s = fb.itemSprites[cp.itemId];
      if (s != null) {
        final img = imageCache.imageFor(
          itemCacheKey(cp.itemId, s),
          s.w,
          s.h,
          s.px,
        );
        _drawItemBadge(canvas, cp.pos, img, pw, ph);
      }
    }

    // 11. Soft destination outlines.
    if (fb.softOutlineGable) {
      _drawGable(canvas, frame.bake.projection, _sky);
    }
    for (final sr in fb.softOutlineRects) {
      final rr = RRect.fromRectAndRadius(
        Rect.fromLTWH(sr.x, sr.y, sr.w, sr.h),
        const Radius.circular(8.0),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = _teal.withValues(alpha: 0.57)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0,
      );
    }

    // 12. Free-tap sparkle ticks.
    if (fb.sparkleRect != null) {
      _drawSparkleBurst(canvas, fb.sparkleRect!, t);
    }

    // 13. Active placed home items (lamp glow, spinning fan, radio notes, etc.).
    for (final entry in fb.activePlacedItems) {
      final r = entry.rect;
      switch (entry.kind) {
        case TownPropKind.lamp:
          final center = Offset(r.x + r.w * 0.5, r.y + r.h * 0.5);
          final radius = math.max(r.w, r.h) * 0.85;
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..shader = ui.Gradient.radial(
                center,
                radius,
                [_gold.withValues(alpha: 0.48), _gold.withValues(alpha: 0.0)],
                const [0.0, 1.0],
              ),
          );
        case TownPropKind.fan:
          final center = Offset(r.x + r.w * 0.5, r.y + r.h * 0.42);
          final bladeR = math.min(r.w, r.h) * 0.34;
          final spin = fb.reduceMotion ? 0.35 : t * 0.45;
          canvas.save();
          canvas.translate(center.dx, center.dy);
          for (var i = 0; i < 3; i++) {
            final ang = spin + i * (2.0 * math.pi / 3.0);
            canvas.save();
            canvas.rotate(ang);
            final blade = RRect.fromRectAndRadius(
              Rect.fromLTWH(2.0, -4.0, bladeR, 8.0),
              const Radius.circular(4.0),
            );
            canvas.drawRRect(
              blade,
              Paint()..color = _cream.withValues(alpha: 0.85),
            );
            canvas.drawRRect(
              blade,
              Paint()
                ..color = _sky.withValues(alpha: 0.72)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6,
            );
            canvas.restore();
          }
          canvas.drawCircle(Offset.zero, 4.2, Paint()..color = _gold);
          canvas.restore();
          final arcR = bladeR + 10.0;
          final breezeAlpha = fb.reduceMotion
              ? 0.55
              : (0.45 + 0.30 * math.sin(t * 1.4)).clamp(0.0, 1.0);
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(center.dx + bladeR * 0.5, center.dy),
              width: arcR * 1.4,
              height: arcR * 1.1,
            ),
            -0.65,
            1.30,
            false,
            Paint()
              ..color = _sky.withValues(alpha: breezeAlpha)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.6
              ..strokeCap = StrokeCap.round,
          );
        case TownPropKind.radio:
          final bobA = fb.reduceMotion
              ? 0.0
              : -4.0 * (0.5 + 0.5 * math.sin(t * 1.2));
          final bobB = fb.reduceMotion
              ? 0.0
              : -4.0 * (0.5 + 0.5 * math.cos(t * 1.1));
          _drawMusicNote(
            canvas,
            Offset(
              (r.x + r.w * 0.32).clamp(16.0, pw - 20.0),
              (r.y - 10.0 + bobA).clamp(18.0, ph - 16.0),
            ),
          );
          _drawMusicNote(
            canvas,
            Offset(
              (r.x + r.w * 0.72).clamp(16.0, pw - 20.0),
              (r.y - 18.0 + bobB).clamp(18.0, ph - 16.0),
            ),
          );
        default:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(r.x, r.y, r.w, r.h).inflate(3.0),
              const Radius.circular(10.0),
            ),
            Paint()
              ..color = _gold.withValues(alpha: 0.78)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.2,
          );
      }
    }
  }

  static void _drawFloorGlowPool(
    Canvas canvas,
    Offset center,
    double radius, {
    required double breath,
  }) {
    final r = math.max(8.0, radius);
    final ry = r * 0.56;
    final strength = 0.28 + 0.22 * breath.clamp(0.0, 1.0);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1.0, ry / r);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        r,
        [_goldWarm.withValues(alpha: strength), _goldWarm.withValues(alpha: 0)],
        const [0.0, 1.0],
      );
    canvas.drawCircle(Offset.zero, r, paint);
    canvas.restore();
  }

  static void _drawGlowRim(Canvas canvas, Rect rect, {required double breath}) {
    final b = breath.clamp(0.0, 1.0);
    final rrOuter = RRect.fromRectAndRadius(
      rect.inflate(3.0),
      const Radius.circular(10.0),
    );
    canvas.drawRRect(
      rrOuter,
      Paint()
        ..color = Color.lerp(
          _gold,
          _goldWarm,
          0.45,
        )!.withValues(alpha: (0.34 + 0.20 * b).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0,
    );
    final rrInner = RRect.fromRectAndRadius(rect, const Radius.circular(8.0));
    canvas.drawRRect(
      rrInner,
      Paint()
        ..color = Color.lerp(
          _goldWarm,
          NocheColors.text,
          0.25 * b,
        )!.withValues(alpha: (0.76 + 0.24 * b).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
  }

  static void _drawDashedRRect(
    Canvas canvas,
    Rect rect,
    Color color, {
    double strokeWidth = 3.0,
  }) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(8.0)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      const dash = 10.0;
      const gap = 6.0;
      while (dist < metric.length) {
        final next = math.min(metric.length, dist + dash);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dash + gap;
      }
    }
  }

  static void _drawCornerBrackets(Canvas canvas, Rect rect, Color color) {
    final arm = math.min(12.0, math.min(rect.width, rect.height) * 0.28);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(rect.left, rect.top + arm)
      ..lineTo(rect.left, rect.top)
      ..lineTo(rect.left + arm, rect.top)
      ..moveTo(rect.right - arm, rect.top)
      ..lineTo(rect.right, rect.top)
      ..lineTo(rect.right, rect.top + arm)
      ..moveTo(rect.left, rect.bottom - arm)
      ..lineTo(rect.left, rect.bottom)
      ..lineTo(rect.left + arm, rect.bottom)
      ..moveTo(rect.right - arm, rect.bottom)
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.right, rect.bottom - arm);
    canvas.drawPath(path, paint);
  }

  static void _drawDownPip(Canvas canvas, Offset tip, Color color) {
    final path = Path()
      ..moveTo(tip.dx, tip.dy + 6.0)
      ..lineTo(tip.dx - 10.0, tip.dy - 8.0)
      ..lineTo(tip.dx + 10.0, tip.dy - 8.0)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawGuideArrow(Canvas canvas, Offset center, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - 10.0)
      ..lineTo(center.dx + 11.0, center.dy + 2.0)
      ..lineTo(center.dx + 4.5, center.dy + 2.0)
      ..lineTo(center.dx + 4.5, center.dy + 11.0)
      ..lineTo(center.dx - 4.5, center.dy + 11.0)
      ..lineTo(center.dx - 4.5, center.dy + 2.0)
      ..lineTo(center.dx - 11.0, center.dy + 2.0)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _drawChevronPulse(
    Canvas canvas,
    Offset center,
    int dir,
    double t,
    bool reduceMotion,
  ) {
    final pulse = reduceMotion ? 0.7 : (0.5 + 0.5 * math.sin(t * 0.45));
    const halfW = 12.0;
    for (var k = 0; k < 3; k++) {
      final fade =
          (k == 0 ? 0.78 : (k == 1 ? 0.60 : 0.42)) * (0.65 + 0.35 * pulse);
      final alpha = (fade * 255).round().clamp(0, 255);
      final shift = k * 8.0;
      final path = Path();
      switch (dir) {
        case 0:
          path
            ..moveTo(center.dx - halfW, center.dy + shift + 6.0)
            ..lineTo(center.dx, center.dy + shift)
            ..lineTo(center.dx + halfW, center.dy + shift + 6.0);
        case 2:
          path
            ..moveTo(center.dx - halfW, center.dy - shift - 6.0)
            ..lineTo(center.dx, center.dy - shift)
            ..lineTo(center.dx + halfW, center.dy - shift - 6.0);
        case 1:
          path
            ..moveTo(center.dx - shift - 6.0, center.dy - halfW)
            ..lineTo(center.dx - shift, center.dy)
            ..lineTo(center.dx - shift - 6.0, center.dy + halfW);
        default:
          path
            ..moveTo(center.dx + shift + 6.0, center.dy - halfW)
            ..lineTo(center.dx + shift, center.dy)
            ..lineTo(center.dx + shift + 6.0, center.dy + halfW);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _goldSoft.withValues(alpha: (alpha / 255.0).clamp(0.0, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  static void _drawGable(
    Canvas canvas,
    Town3dProjection projection,
    Color color,
  ) {
    final path = Path();
    for (final z in const [2.31, 2.60]) {
      final p0 = projection.project(-2.4, -2.49, z);
      final p1 = projection.project(2.4, -2.49, z);
      path
        ..moveTo(p0.sx, p0.sy)
        ..lineTo(p1.sx, p1.sy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );
  }

  static void _drawSparkleBurst(Canvas canvas, TownPicRect r, double t) {
    final cx = r.x + r.w * 0.5;
    final cy = r.y + r.h * 0.5;
    final rx = r.w * 0.56 + 10.0;
    final ry = r.h * 0.56 + 10.0;
    for (var i = 0; i < 4; i++) {
      final ang = t * 0.22 + i * (math.pi * 0.5);
      final sx = cx + math.cos(ang) * rx;
      final sy = cy + math.sin(ang) * ry;
      final starR = 5.0 + 3.0 * (0.5 + 0.5 * math.sin(t * 0.8 + i));
      final p = Path()
        ..moveTo(sx, sy - starR)
        ..lineTo(sx + starR * 0.32, sy - starR * 0.32)
        ..lineTo(sx + starR, sy)
        ..lineTo(sx + starR * 0.32, sy + starR * 0.32)
        ..lineTo(sx, sy + starR)
        ..lineTo(sx - starR * 0.32, sy + starR * 0.32)
        ..lineTo(sx - starR, sy)
        ..lineTo(sx - starR * 0.32, sy - starR * 0.32)
        ..close();
      canvas.drawPath(p, Paint()..color = _goldSoft);
    }
  }

  static void _drawMusicNote(Canvas canvas, Offset pos) {
    final paint = Paint()..color = _goldWarm;
    final outline = Paint()
      ..color = _outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeJoin = StrokeJoin.round;
    final note = Path()
      ..addOval(Rect.fromCenter(center: pos, width: 10.0, height: 8.0))
      ..addRect(Rect.fromLTWH(pos.dx + 3.0, pos.dy - 16.0, 3.0, 16.0))
      ..addRect(Rect.fromLTWH(pos.dx + 3.0, pos.dy - 16.0, 9.0, 4.0));
    canvas.drawPath(note, outline);
    canvas.drawPath(note, paint);
  }

  static void _drawItemBadge(
    Canvas canvas,
    Offset topLeft,
    ui.Image? img,
    double pw,
    double ph,
  ) {
    const size = 60.0;
    final left = topLeft.dx
        .clamp(8.0, math.max(8.0, pw - size - 8.0))
        .toDouble();
    final top = topLeft.dy
        .clamp(8.0, math.max(8.0, ph - size - 8.0))
        .toDouble();
    final rr = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, size, size),
      const Radius.circular(14.0),
    );
    canvas.drawRRect(
      rr.shift(const Offset(0.0, 2.0)),
      Paint()..color = NocheColors.ground.withValues(alpha: 0.31),
    );
    canvas.drawRRect(rr, Paint()..color = _cream);
    canvas.drawRRect(
      rr,
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    if (img != null) {
      _drawFittedImage(canvas, img, rr.outerRect.deflate(8.0));
    }
  }

  static void _drawFittedImage(Canvas canvas, ui.Image img, Rect dst) {
    final scale = math.min(
      dst.width / math.max(1, img.width),
      dst.height / math.max(1, img.height),
    );
    final w = img.width * scale;
    final h = img.height * scale;
    final target = Rect.fromCenter(center: dst.center, width: w, height: h);
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      target,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true,
    );
  }

  static RoomNeedIcon _needIconForArea(NeedArea area) => switch (area) {
    NeedArea.hungry => RoomNeedIcon.hungry,
    NeedArea.tired => RoomNeedIcon.tired,
    NeedArea.lonely => RoomNeedIcon.talk,
    NeedArea.messyHome => RoomNeedIcon.messy,
    NeedArea.bills => RoomNeedIcon.talk,
  };
}
