import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart' show NeedArea;
import 'package:coqui_pixel/coqui_pixel.dart' show Sprite;
import 'package:feature_town/src/play/room_views.dart'
    show RoomNeedCue, RoomNeedIcon;
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_art.dart' show TownPicRect;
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
  final ({String itemId, Offset pos, TownPicRect? highlightRect})?
  heldCorrection;
  final ({String itemId, Offset pos})? counterPlaced;
  final bool reduceMotion;
  final int idleEscalationStage;
  final int animTick;
  final double animTimeSeconds;
}

/// Complete immutable GPU render payload for one 3D room frame.
final class Town3dFrameState {
  const Town3dFrameState({
    required this.bake,
    required this.scene3d,
    required this.cam,
    required this.dynamicPreOps,
    required this.actorOps,
    required this.dynamicPostOps,
    required this.dimLonely,
    required this.feedback,
  });

  final Town3dCornerBake bake;
  final Town3dRoomScene scene3d;
  final List<num> cam;
  final List<Town3dDrawOp> dynamicPreOps;
  final List<Town3dDrawOp> actorOps;
  final List<Town3dDrawOp> dynamicPostOps;
  final bool dimLonely;
  final Town3dFeedbackState feedback;

  /// Collects every GPU image texture/sprite entry referenced by this frame
  /// (used by `rasterize3dFrameForTest` to prewarm synchronously).
  Iterable<({String key, int width, int height, Uint32List pixels})>
  get requiredGpuImages sync* {
    for (final tex in bake.canvasScene.textures) {
      yield (
        key: tex.key,
        width: tex.width,
        height: tex.height,
        pixels: tex.pixels,
      );
    }
    for (final sp in bake.canvasScene.sprites) {
      yield (
        key: sp.cacheKey,
        width: sp.sprite.w,
        height: sp.sprite.h,
        pixels: sp.sprite.px,
      );
    }
    for (final op in [...dynamicPreOps, ...actorOps, ...dynamicPostOps]) {
      if (op is Town3dTexturedQuadOp) {
        yield (
          key: op.texture.key,
          width: op.texture.width,
          height: op.texture.height,
          pixels: op.texture.pixels,
        );
      } else if (op is Town3dSpriteOp) {
        yield (
          key: op.cacheKey,
          width: op.sprite.w,
          height: op.sprite.h,
          pixels: op.sprite.px,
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
        );
      }
    }
  }
}

/// Anti-aliased GPU vector stage coaching overlays, thought clouds, and cues.
abstract final class Town3dCanvasFeedback {
  static const Color _gold = Color.fromARGB(255, 230, 159, 0);
  static const Color _goldSoft = Color.fromARGB(255, 255, 209, 102);
  static const Color _goldWarm = Color.fromARGB(255, 255, 214, 108);
  static const Color _sky = Color.fromARGB(255, 86, 180, 233);
  static const Color _teal = Color.fromARGB(255, 164, 224, 214);
  static const Color _cream = Color.fromARGB(255, 243, 236, 224);
  static const Color _creamShade = Color.fromARGB(255, 212, 201, 184);
  static const Color _outline = Color.fromARGB(255, 16, 24, 42);
  static const Color _woodDark = Color.fromARGB(255, 82, 53, 34);
  static const Color _rose = Color.fromARGB(255, 204, 121, 167);
  static const Color _waterBlue = Color.fromARGB(255, 76, 155, 214);
  static const Color _waterLight = Color.fromARGB(255, 140, 208, 245);
  static const Color _juiceOrange = Color.fromARGB(255, 246, 150, 32);
  static const Color _ceramic = Color.fromARGB(255, 230, 226, 216);
  static const Color _ceramicShade = Color.fromARGB(255, 182, 176, 164);

  /// Stable GPU cache key for an item icon sprite.
  static String itemCacheKey(String itemId, Sprite s) =>
      'item_icon|$itemId|${s.w}x${s.h}|${identityHashCode(s)}';

  static double _animT(Town3dFeedbackState fb) => fb.animTimeSeconds > 0
      ? fb.animTimeSeconds * 14.0
      : fb.animTick.toDouble();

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
          ..color = Color.fromARGB(
            (72 * math.sin(fb.tapBounceProgress * math.pi)).round().clamp(
              0,
              255,
            ),
            255,
            248,
            225,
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
      final bob = fb.reduceMotion
          ? 0.0
          : -3.0 * (0.5 + 0.5 * math.sin(t * 0.9));
      for (final want in fb.actorWants) {
        final icon = fb.itemSprites[want.itemId];
        if (icon == null) continue;
        const bw = 72.0;
        const bh = 74.0;
        final bx = (want.rect.x + want.rect.w * 0.5 - bw * 0.5)
            .clamp(4.0, math.max(4.0, pw - bw - 4.0))
            .toDouble();
        final by = (want.rect.y - bh - 12.0 + bob)
            .clamp(4.0, math.max(4.0, ph - bh - 4.0))
            .toDouble();
        final img = imageCache.imageFor(
          itemCacheKey(want.itemId, icon),
          icon.w,
          icon.h,
          icon.px,
        );
        _drawThoughtCloud(
          canvas,
          Rect.fromLTWH(bx, by, bw, bh),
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
    if (fb.activeNeedCueBubble != null) {
      final b = fb.activeNeedCueBubble!.bounds;
      final bob = fb.reduceMotion
          ? 0.0
          : -3.0 * (0.5 + 0.5 * math.sin(t * 0.9));
      final rect = Rect.fromLTWH(
        b.x,
        (b.y + bob).clamp(2.0, math.max(2.0, ph - b.h - 2.0)),
        b.w,
        b.h,
      );
      _drawThoughtCloud(
        canvas,
        rect,
        content: (inner) => _drawNeedVectorIcon(
          canvas,
          fb.activeNeedCueBubble!.cue.icon,
          inner,
        ),
      );
    } else if (fb.kidMicBubbleBounds != null) {
      final b = fb.kidMicBubbleBounds!;
      final bob = fb.reduceMotion
          ? 0.0
          : -3.0 * (0.5 + 0.5 * math.sin(t * 0.9));
      final rect = Rect.fromLTWH(
        b.x,
        (b.y + bob).clamp(2.0, math.max(2.0, ph - b.h - 2.0)),
        b.w,
        b.h,
      );
      _drawThoughtCloud(
        canvas,
        rect,
        content: (inner) => _drawMicVectorIcon(canvas, inner),
      );
    } else if (fb.topNeed != null) {
      final icon = _needIconForArea(fb.topNeed!);
      final cx = fb.playerProjX.clamp(24.0, pw - 24.0);
      final cy = (fb.playerProjY - fb.playerSpriteH - 28.0 + fb.slumpOffsetY)
          .clamp(24.0, ph - 24.0);
      _drawNeedVectorIcon(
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
        Color.fromARGB(165, _creamShade.r8, _creamShade.g8, _creamShade.b8),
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
        final alpha = (0.65 * (1.0 - phase * 0.6) * 255).round().clamp(0, 255);
        canvas.drawCircle(
          Offset(r.x + r.w * 0.5, r.y + r.h * 0.5),
          radius,
          Paint()
            ..color = Color.fromARGB(alpha, 255, 224, 128)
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
      final alpha = (0.85 * (1.0 - p * 0.7) * 255).round().clamp(0, 255);
      final rx = (10.0 + p * 20.0) * 2.2;
      final ry = fb.tapRingIsInteractive ? rx : rx * 0.55;
      final color = fb.tapRingIsInteractive
          ? Color.fromARGB(alpha, 255, 214, 102)
          : Color.fromARGB(alpha, 228, 242, 255);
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
          ..color = Color.fromARGB(145, _teal.r8, _teal.g8, _teal.b8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0,
      );
    }

    // 12. Free-tap sparkle ticks.
    if (fb.sparkleRect != null) {
      _drawSparkleBurst(canvas, fb.sparkleRect!, t);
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
        [
          Color.fromARGB(
            (strength * 255).round().clamp(0, 255),
            _goldWarm.r8,
            _goldWarm.g8,
            _goldWarm.b8,
          ),
          Color.fromARGB(0, _goldWarm.r8, _goldWarm.g8, _goldWarm.b8),
        ],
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
        ..color = Color.fromARGB(
          ((0.34 + 0.20 * b) * 255).round().clamp(0, 255),
          255,
          198,
          86,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0,
    );
    final rrInner = RRect.fromRectAndRadius(rect, const Radius.circular(8.0));
    canvas.drawRRect(
      rrInner,
      Paint()
        ..color = Color.fromARGB(
          ((0.76 + 0.24 * b) * 255).round().clamp(0, 255),
          255,
          (212 + 24 * b).round().clamp(0, 255),
          (102 + 46 * b).round().clamp(0, 255),
        )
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
          ..color = Color.fromARGB(
            alpha,
            _goldSoft.r8,
            _goldSoft.g8,
            _goldSoft.b8,
          )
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
        ..color = Color.fromARGB(90, color.r8, color.g8, color.b8)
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

  static void _drawThoughtCloud(
    Canvas canvas,
    Rect bounds, {
    bool gold = false,
    required void Function(Rect inner) content,
  }) {
    final fill = gold ? _goldSoft : _cream;
    final shade = gold ? _gold : _creamShade;
    final border = gold ? _gold : _outline;
    final cx = bounds.center.dx;
    final cloudBottom = bounds.bottom - 16.0;
    final cloudRect = Rect.fromLTRB(
      bounds.left + 2.0,
      bounds.top + 2.0,
      bounds.right - 2.0,
      cloudBottom,
    );
    final cloudCy = cloudRect.center.dy;
    final cw = cloudRect.width;
    final ch = cloudRect.height;

    final cloud = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx, cloudCy + 1.0),
          width: cw * 0.88,
          height: ch * 0.84,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx - cw * 0.24, cloudCy - 2.0),
          width: cw * 0.48,
          height: ch * 0.62,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx + cw * 0.24, cloudCy - 2.0),
          width: cw * 0.48,
          height: ch * 0.62,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx, cloudCy - ch * 0.14),
          width: cw * 0.56,
          height: ch * 0.62,
        ),
      );
    final dot1 = Rect.fromCenter(
      center: Offset(cx - 5.0, bounds.bottom - 10.0),
      width: 9.0,
      height: 7.0,
    );
    final dot2 = Rect.fromCenter(
      center: Offset(cx - 12.0, bounds.bottom - 3.5),
      width: 5.5,
      height: 5.0,
    );

    final borderPaint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    canvas.drawPath(cloud, Paint()..color = shade);
    canvas.save();
    canvas.clipPath(cloud);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, cloudCy - 3.0),
        width: cw * 0.92,
        height: ch * 0.82,
      ),
      Paint()..color = fill,
    );
    canvas.restore();
    canvas.drawPath(cloud, borderPaint);

    for (final dot in [dot1, dot2]) {
      canvas.drawOval(dot, Paint()..color = fill);
      canvas.drawOval(dot, borderPaint);
    }

    content(cloudRect.deflate(6.0));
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
      Paint()..color = const Color.fromARGB(80, 0, 0, 0),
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

  static void _drawMicVectorIcon(Canvas canvas, Rect inner) {
    final cx = inner.center.dx;
    final cy = inner.center.dy;
    final s = math.min(inner.width, inner.height) / 18.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy - 2.5 * s),
          width: 5.5 * s,
          height: 8.5 * s,
        ),
        Radius.circular(2.7 * s),
      ),
      Paint()..color = _sky,
    );
    final cradle = Path()
      ..addArc(
        Rect.fromCenter(
          center: Offset(cx, cy - 1.5 * s),
          width: 9.0 * s,
          height: 8.0 * s,
        ),
        0,
        math.pi,
      )
      ..moveTo(cx, cy + 2.5 * s)
      ..lineTo(cx, cy + 5.8 * s)
      ..moveTo(cx - 3.5 * s, cy + 5.8 * s)
      ..lineTo(cx + 3.5 * s, cy + 5.8 * s);
    canvas.drawPath(
      cradle,
      Paint()
        ..color = _woodDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * s
        ..strokeCap = StrokeCap.round,
    );
  }

  static void _drawNeedVectorIcon(
    Canvas canvas,
    RoomNeedIcon icon,
    Rect inner,
  ) {
    final cx = inner.center.dx;
    final cy = inner.center.dy;
    final s = math.min(inner.width, inner.height) / 18.0;

    switch (icon) {
      case RoomNeedIcon.talk:
        final bubble = Rect.fromCenter(
          center: Offset(cx, cy - 1.0 * s),
          width: 13.0 * s,
          height: 10.0 * s,
        );
        canvas.drawOval(bubble, Paint()..color = _cream);
        canvas.drawOval(
          bubble,
          Paint()
            ..color = _outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        final heart = Path()
          ..moveTo(cx, cy + 1.8 * s)
          ..cubicTo(
            cx - 4.2 * s,
            cy - 1.0 * s,
            cx - 3.6 * s,
            cy - 4.0 * s,
            cx,
            cy - 1.8 * s,
          )
          ..cubicTo(
            cx + 3.6 * s,
            cy - 4.0 * s,
            cx + 4.2 * s,
            cy - 1.0 * s,
            cx,
            cy + 1.8 * s,
          )
          ..close();
        canvas.drawPath(heart, Paint()..color = _rose);
      case RoomNeedIcon.thirstWater:
        _drawVectorGlass(canvas, cx, cy, s, _waterBlue, _waterLight);
      case RoomNeedIcon.thirstJuice:
        _drawVectorGlass(canvas, cx, cy, s, _juiceOrange, _goldSoft);
      case RoomNeedIcon.thirstGrey:
        _drawVectorGlass(canvas, cx, cy, s, _ceramicShade, _ceramic);
      case RoomNeedIcon.hungry:
        final fork = Paint()
          ..color = _ceramicShade
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(cx - 5.6 * s, cy - 5.0 * s),
          Offset(cx - 5.6 * s, cy - 1.5 * s),
          fork,
        );
        canvas.drawLine(
          Offset(cx - 3.8 * s, cy - 5.0 * s),
          Offset(cx - 3.8 * s, cy - 1.5 * s),
          fork,
        );
        canvas.drawLine(
          Offset(cx - 4.7 * s, cy - 1.5 * s),
          Offset(cx - 4.7 * s, cy + 5.5 * s),
          fork,
        );
        final plateCenter = Offset(cx + 2.5 * s, cy + 0.5 * s);
        canvas.drawCircle(plateCenter, 5.2 * s, Paint()..color = _cream);
        canvas.drawCircle(
          plateCenter,
          5.2 * s,
          Paint()
            ..color = _ceramicShade
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        canvas.drawCircle(
          plateCenter,
          2.8 * s,
          Paint()
            ..color = _ceramicShade
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0 * s,
        );
      case RoomNeedIcon.tired:
        canvas.drawCircle(Offset(cx, cy), 6.2 * s, Paint()..color = _goldSoft);
        canvas.drawCircle(
          Offset(cx, cy),
          6.2 * s,
          Paint()
            ..color = _gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        final eye = Paint()
          ..color = _woodDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(cx - 3.6 * s, cy - 1.5 * s),
          Offset(cx - 1.2 * s, cy - 1.5 * s),
          eye,
        );
        canvas.drawLine(
          Offset(cx + 1.2 * s, cy - 1.5 * s),
          Offset(cx + 3.6 * s, cy - 1.5 * s),
          eye,
        );
        canvas.drawCircle(
          Offset(cx, cy + 2.4 * s),
          2.0 * s,
          Paint()..color = _rose,
        );
      case RoomNeedIcon.messy:
        canvas.save();
        canvas.translate(cx - 1.5 * s, cy - 1.5 * s);
        canvas.rotate(0.45);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: 6.0 * s,
              height: 5.0 * s,
            ),
            Radius.circular(1.0 * s),
          ),
          Paint()..color = _ceramic,
        );
        canvas.restore();
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx + 2.5 * s, cy + 4.2 * s),
            width: 7.0 * s,
            height: 3.0 * s,
          ),
          Paint()..color = _waterBlue,
        );
        canvas.drawCircle(
          Offset(cx + 3.5 * s, cy + 1.0 * s),
          1.4 * s,
          Paint()..color = _waterLight,
        );
    }
  }

  static void _drawVectorGlass(
    Canvas canvas,
    double cx,
    double cy,
    double s,
    Color fill,
    Color glint,
  ) {
    final outer = Rect.fromCenter(
      center: Offset(cx, cy),
      width: 8.5 * s,
      height: 11.5 * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(1.5 * s)),
      Paint()..color = _cream,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
        outer.left + 1.2 * s,
        outer.top + 4.2 * s,
        outer.right - 1.2 * s,
        outer.bottom - 1.2 * s,
        Radius.circular(1.0 * s),
      ),
      Paint()..color = fill,
    );
    canvas.drawLine(
      Offset(outer.left + 1.6 * s, outer.top + 4.8 * s),
      Offset(outer.right - 1.6 * s, outer.top + 4.8 * s),
      Paint()
        ..color = glint
        ..strokeWidth = 1.4 * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(1.5 * s)),
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3 * s,
    );
  }
}

extension on Color {
  int get r8 => (r * 255.0).round().clamp(0, 255);
  int get g8 => (g * 255.0).round().clamp(0, 255);
  int get b8 => (b * 255.0).round().clamp(0, 255);
}
