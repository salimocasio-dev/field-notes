import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_map_iso_primitives.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:material_ui/material_ui.dart';

/// GPU Canvas painters for the Town Map sky, horizon, animated ocean, island
/// terrain, isometric streets, ground shadows, night light pools, and routes.
abstract final class TownMapTerrainPainter {
  static void paintSkyAndHorizon(
    Canvas canvas,
    BakedMapEntry baked,
    TownMapLightTransform light,
    double w,
    double t,
  ) {
    final hY = baked.horizonY;
    final block = baked.block;
    final (Color hi, Color mid, Color lo) = switch (block) {
      TownTimeBlock.morning => (
        TownMapPalette.mix(NocheColors.listening, NocheColors.bar, 0.20),
        TownMapPalette.mix(NocheColors.listening, NocheColors.sepiaPage, 0.50),
        TownMapPalette.mix(NocheColors.sepiaPage, NocheColors.next, 0.22),
      ),
      TownTimeBlock.midday => (
        NocheColors.listening,
        TownMapPalette.mix(NocheColors.listening, NocheColors.text, 0.30),
        TownMapPalette.mix(NocheColors.listening, NocheColors.text, 0.55),
      ),
      TownTimeBlock.afternoon => (
        TownMapPalette.mix(NocheColors.listening, NocheColors.bar, 0.35),
        TownMapPalette.mix(NocheColors.listening, NocheColors.sepiaPage, 0.45),
        TownMapPalette.mix(NocheColors.next, NocheColors.sepiaPage, 0.45),
      ),
      TownTimeBlock.evening => (
        TownMapPalette.mix(
          NocheColors.coverPlum.spine,
          NocheColors.panel,
          0.40,
        ),
        TownMapPalette.mix(
          NocheColors.coverPlum.spine,
          NocheColors.other,
          0.45,
        ),
        TownMapPalette.mix(NocheColors.other, NocheColors.next, 0.52),
      ),
      TownTimeBlock.night => (
        NocheColors.ground,
        TownMapPalette.mix(NocheColors.ground, NocheColors.chip, 0.50),
        NocheColors.chip,
      ),
    };

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, hY + 2.0),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, hY + 2.0),
          [hi, mid, lo],
          const [0.0, 0.52, 1.0],
        ),
    );

    final sunX = switch (block) {
      TownTimeBlock.morning => w * 0.20,
      TownTimeBlock.midday => w * 0.50,
      TownTimeBlock.afternoon => w * 0.78,
      TownTimeBlock.evening => w * 0.80,
      TownTimeBlock.night => w * 0.82,
    };
    final sunY = switch (block) {
      TownTimeBlock.morning => hY * 0.34,
      TownTimeBlock.midday => hY * 0.28,
      TownTimeBlock.afternoon => hY * 0.36,
      TownTimeBlock.evening => math.max(10.0, hY - 12.0),
      TownTimeBlock.night => math.max(10.0, hY * 0.34),
    };

    if (block == TownTimeBlock.night) {
      for (var i = 0; i < 22; i++) {
        final sx = TownMapBake.hash2d(i, 3) * (w - 12.0) + 6.0;
        final sy = TownMapBake.hash2d(i, 7) * math.max(8.0, hY - 12.0) + 4.0;
        final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 2.2 + i * 1.3));
        canvas.drawCircle(
          Offset(sx, sy),
          i % 4 == 0 ? 1.05 : 0.75,
          Paint()
            ..isAntiAlias = true
            ..color = NocheColors.text.withValues(alpha: twinkle * 0.96),
        );
      }
      final moonCenter = Offset(sunX, sunY);
      canvas.drawCircle(
        moonCenter,
        11.0,
        Paint()
          ..shader = ui.Gradient.radial(moonCenter, 11.0, [
            NocheColors.label.withValues(alpha: 0.37),
            NocheColors.label.withValues(alpha: 0.0),
          ]),
      );
      final crescent = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: moonCenter, radius: 5.2)),
        Path()..addOval(
          Rect.fromCircle(
            center: moonCenter - const Offset(2.4, 1.8),
            radius: 4.7,
          ),
        ),
      );
      canvas.drawPath(
        crescent,
        Paint()
          ..isAntiAlias = true
          ..color = TownMapPalette.cream,
      );
    } else {
      final isEve = block == TownTimeBlock.evening;
      final haloR = isEve ? 16.0 : 14.0;
      final discR = isEve ? 5.2 : 4.8;
      final discCol = isEve
          ? TownMapPalette.amberWarm
          : TownMapPalette.goldBright;
      final haloCol = isEve
          ? TownMapPalette.orange.withValues(alpha: 0.57)
          : TownMapPalette.goldBright.withValues(alpha: 0.53);
      final center = Offset(sunX, sunY);
      canvas.drawCircle(
        center,
        haloR,
        Paint()
          ..shader = ui.Gradient.radial(center, haloR, [
            haloCol,
            haloCol.withValues(alpha: 0.0),
          ]),
      );
      canvas.drawCircle(
        center,
        discR,
        Paint()
          ..isAntiAlias = true
          ..color = discCol,
      );

      final cloudPaint = Paint()
        ..isAntiAlias = true
        ..color = isEve
            ? TownMapPalette.peach.withValues(alpha: 0.65)
            : TownMapPalette.white.withValues(alpha: 0.75);
      for (var c = 0; c < 4; c++) {
        final cx =
            ((c * 58.0 + 26.0 + t * (1.8 + c * 0.35)) % (w + 48.0)) - 24.0;
        final cy = 9.0 + (c % 2) * 10.0;
        final cw = 22.0 + (c % 3) * 7.0;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: cw, height: 7.0),
          cloudPaint,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx - cw * 0.22, cy - 2.0),
            width: cw * 0.56,
            height: 6.0,
          ),
          cloudPaint,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx + cw * 0.22, cy - 1.5),
            width: cw * 0.48,
            height: 5.5,
          ),
          cloudPaint,
        );
      }
    }

    _paintHeadlandRidge(
      canvas,
      hY: hY,
      maxX: w * 0.82,
      baseDrop: 10.5,
      freqA: 0.032,
      offA: 2.0,
      yA: 1.5,
      ampA: 7.5,
      freqB: 0.11,
      yB: 4.0,
      ampB: 2.0,
      topColor: light.tint(TownMapPalette.headlandFarTop),
      botColor: light.tint(TownMapPalette.headlandFarBot),
    );
    _paintHeadlandRidge(
      canvas,
      hY: hY,
      maxX: w * 0.68,
      baseDrop: 6.0,
      freqA: 0.048,
      offA: 9.0,
      yA: 3.2,
      ampA: 6.0,
      freqB: 0.14,
      yB: 7.0,
      ampB: 1.5,
      topColor: light.tint(TownMapPalette.headlandNearTop),
      botColor: light.tint(TownMapPalette.headlandNearBot),
    );
  }

  static void _paintHeadlandRidge(
    Canvas canvas, {
    required double hY,
    required double maxX,
    required double baseDrop,
    required double freqA,
    required double offA,
    required double yA,
    required double ampA,
    required double freqB,
    required double yB,
    required double ampB,
    required Color topColor,
    required Color botColor,
  }) {
    final path = Path()..moveTo(0, hY + 2.0);
    for (double x = 0; x <= maxX; x += 4.0) {
      final y =
          hY -
          baseDrop +
          TownMapBake.noise2d(x * freqA + offA, yA) * ampA +
          TownMapBake.noise2d(x * freqB, yB) * ampB;
      path.lineTo(x, y);
    }
    path
      ..lineTo(maxX, hY + 2.0)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          Offset(0, hY - baseDrop - 2.0),
          Offset(0, hY + 2.0),
          [topColor, botColor],
        ),
    );
  }

  static List<Offset> sampleCoastPoints(
    BakedMapEntry baked,
    double w, {
    double vOffset = 0.0,
  }) {
    final proj = baked.projection;
    final ox = w * 0.5 + proj.originX;
    final pts = <Offset>[];
    for (double sx = -4.0; sx <= w + 4.0; sx += 4.0) {
      final u = (sx - ox) / proj.mapScale;
      final v = TownMapBake.coastV(u, baked.beachV) + vOffset;
      final wp = TownLayoutProjection.uvToWorld(u, v);
      final sp = proj.projectWorld(wp.x, wp.y, 0.0);
      pts.add(Offset(sp.x, sp.y));
    }
    return pts;
  }

  static void paintOcean(
    Canvas canvas,
    BakedMapEntry baked,
    TownMapLightTransform light,
    double w,
    double h,
    double t,
  ) {
    final hY = baked.horizonY;
    final coast = sampleCoastPoints(baked, w);
    final seaPath = Path()
      ..moveTo(-4.0, hY - 1.0)
      ..lineTo(w + 4.0, hY - 1.0);
    for (var i = coast.length - 1; i >= 0; i--) {
      seaPath.lineTo(coast[i].dx, math.max(hY, coast[i].dy + 1.5));
    }
    seaPath.close();

    canvas.save();
    canvas.clipPath(seaPath);
    canvas.drawRect(
      Rect.fromLTWH(0, hY - 1.0, w, h - hY + 2.0),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, hY),
          Offset(0, h * 0.58),
          [
            light.tint(TownMapPalette.oceanDeep),
            light.tint(TownMapPalette.oceanMid),
            light.tint(TownMapPalette.oceanShallow),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    final wavePaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    for (var row = 0; row < 12; row++) {
      final wy = hY + 6.0 + row * 8.5 + math.sin(t * 1.4 + row) * 1.1;
      if (wy > h) break;
      final shift = ((t * 10.0 + row * 17.0) % 28.0);
      for (double wx = -16.0 + shift; wx < w + 16.0; wx += 32.0) {
        final len = 7.0 + (row % 3) * 3.5;
        final alpha =
            (0.35 + 0.35 * math.sin(t * 2.2 + wx * 0.08 + row)) * 0.78;
        wavePaint.color = light.tint(
          TownMapPalette.skyPale.withValues(alpha: alpha),
        );
        canvas.drawLine(Offset(wx, wy), Offset(wx + len, wy), wavePaint);
      }
    }

    for (var g = 0; g < 14; g++) {
      final gx = TownMapBake.hash2d(g, 19) * w;
      final gy = hY + 5.0 + TownMapBake.hash2d(g, 23) * (h * 0.28);
      final glint = 0.5 + 0.5 * math.sin(t * 2.8 + g * 1.7);
      if (glint < 0.35) continue;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(gx, gy),
          width: 3.4 * glint,
          height: 1.4,
        ),
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(
            TownMapPalette.white.withValues(alpha: glint * 0.82),
          ),
      );
    }
    canvas.restore();

    final foamPath = Path();
    for (var i = 0; i < coast.length; i++) {
      final p = coast[i];
      final wave = math.sin(p.dx * 0.09 + t * 2.6) * 0.9;
      final pt = Offset(p.dx, math.max(hY, p.dy + wave));
      if (i == 0) {
        foamPath.moveTo(pt.dx, pt.dy);
      } else {
        foamPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      foamPath,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = light.tint(TownMapPalette.white.withValues(alpha: 0.84)),
    );
  }

  static void paintIslandTerrain(
    Canvas canvas,
    BakedMapEntry baked,
    TownMapLightTransform light,
    double w,
    double h,
    double t,
  ) {
    final proj = baked.projection;
    final hY = baked.horizonY;
    final coast = sampleCoastPoints(baked, w);

    final landPath = Path();
    if (baked.hasOcean) {
      landPath.moveTo(coast.first.dx, math.max(hY, coast.first.dy));
      for (var i = 1; i < coast.length; i++) {
        landPath.lineTo(coast[i].dx, math.max(hY, coast[i].dy));
      }
      landPath
        ..lineTo(w + 4.0, h + 4.0)
        ..lineTo(-4.0, h + 4.0)
        ..close();
    } else {
      landPath.addRect(Rect.fromLTWH(0, hY, w, h - hY));
    }

    canvas.save();
    canvas.clipPath(landPath);

    canvas.drawRect(
      Rect.fromLTWH(0, hY, w, h - hY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, hY),
          Offset(0, h),
          [
            light.tint(TownMapPalette.grassTop),
            light.tint(TownMapPalette.grassMid),
            light.tint(TownMapPalette.grassDeep),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    for (var i = 0; i < 10; i++) {
      final cx = TownMapBake.hash2d(i, 41) * w;
      final cy = hY + 12.0 + TownMapBake.hash2d(i, 43) * (h - hY - 12.0);
      final r = 24.0 + TownMapBake.hash2d(i, 47) * 26.0;
      final tintCol = i.isEven
          ? light.tint(TownMapPalette.leafLight.withValues(alpha: 0.18))
          : light.tint(TownMapPalette.grassTuft.withValues(alpha: 0.16));
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset(cx, cy), r, [
            tintCol,
            tintCol.withValues(alpha: 0.0),
          ]),
      );
    }

    if (baked.hasOcean || baked.beachUv != null) {
      final innerCoast = sampleCoastPoints(baked, w, vOffset: 4.2);
      final sandPath = Path()
        ..moveTo(coast.first.dx, math.max(hY, coast.first.dy - 1.0));
      for (var i = 1; i < coast.length; i++) {
        sandPath.lineTo(coast[i].dx, math.max(hY, coast[i].dy - 1.0));
      }
      for (var i = innerCoast.length - 1; i >= 0; i--) {
        sandPath.lineTo(innerCoast[i].dx, innerCoast[i].dy);
      }
      sandPath.close();
      canvas.drawPath(
        sandPath,
        Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(Offset(0, hY), Offset(0, h * 0.65), [
            light.tint(TownMapPalette.sandWet),
            light.tint(TownMapPalette.sandWarm),
          ]),
      );
      if (baked.beachUv case final buv?) {
        final bCenter = proj.projectWorld(buv.x, buv.y, 0.0);
        final coveRx = proj.mapScale * 6.2;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(bCenter.x, bCenter.y),
            width: coveRx * 2.0,
            height: coveRx,
          ),
          Paint()
            ..isAntiAlias = true
            ..shader = ui.Gradient.radial(
              Offset(bCenter.x, bCenter.y),
              coveRx,
              [
                light.tint(TownMapPalette.sandWarm),
                light.tint(TownMapPalette.sandWet),
                light.tint(TownMapPalette.sandWet.withValues(alpha: 0.0)),
              ],
              const [0.0, 0.72, 1.0],
            ),
        );
      }
    }

    if (baked.squareUv case final sq?) {
      Offset isoPt(double u, double v) {
        final wp = TownLayoutProjection.uvToWorld(u, v);
        final sp = proj.projectWorld(wp.x, wp.y, 0.0);
        return Offset(sp.x, sp.y);
      }

      const pu = 4.2;
      const pv = 3.9;
      final cy = sq.v - 0.5;
      final plazaPath = TownMapIsoPrimitives.quad(
        isoPt(sq.u - pu, cy - pv),
        isoPt(sq.u + pu, cy - pv),
        isoPt(sq.u + pu, cy + pv),
        isoPt(sq.u - pu, cy + pv),
      );
      canvas.drawPath(
        plazaPath,
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.pave),
      );
      canvas.drawPath(
        plazaPath,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = light.tint(TownMapPalette.shutter),
      );
      final gridPaint = Paint()
        ..isAntiAlias = true
        ..strokeWidth = 0.6
        ..color = light.tint(NocheColors.lessonBorder.withValues(alpha: 0.35));
      for (double u = sq.u - 3.2; u <= sq.u + 3.2; u += 1.2) {
        canvas.drawLine(isoPt(u, cy - pv), isoPt(u, cy + pv), gridPaint);
      }
      for (double v = cy - 3.0; v <= cy + 3.0; v += 1.2) {
        canvas.drawLine(isoPt(sq.u - pu, v), isoPt(sq.u + pu, v), gridPaint);
      }
    }

    if (baked.parkUv case final pk?) {
      final path = Path();
      for (var i = 0; i <= 16; i++) {
        final pv = -3.4 + (i / 16.0) * 6.8;
        final pu = math.sin(pv * 1.2) * 0.9;
        final wp = TownLayoutProjection.uvToWorld(pk.u + pu, pk.v - 0.6 + pv);
        final sp = proj.projectWorld(wp.x, wp.y, 0.0);
        if (i == 0) {
          path.moveTo(sp.x, sp.y);
        } else {
          path.lineTo(sp.x, sp.y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = proj.mapScale * 1.1
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = light.tint(TownMapPalette.parkPath),
      );
    }

    final apronPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = proj.mapScale * 1.35
      ..strokeCap = StrokeCap.round
      ..color = light.tint(TownMapPalette.pave);
    for (final ap in baked.aprons) {
      final pa = proj.projectWorld(ap.ax, ap.ay, 0.0);
      final pb = proj.projectWorld(ap.bx, ap.by, 0.0);
      canvas.drawLine(Offset(pa.x, pa.y), Offset(pb.x, pb.y), apronPaint);
    }

    final tuftPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round
      ..color = light.tint(TownMapPalette.grassTuft.withValues(alpha: 0.47));
    for (var i = 0; i < 18; i++) {
      final tx = TownMapBake.hash2d(i, 83) * (w - 16.0) + 8.0;
      final ty = hY + 18.0 + TownMapBake.hash2d(i, 89) * (h - hY - 26.0);
      final sway = math.sin(t * 2.0 + i) * 1.2;
      canvas.drawLine(Offset(tx, ty), Offset(tx + sway, ty - 3.0), tuftPaint);
    }

    canvas.restore();
  }

  static void paintStreets(
    Canvas canvas,
    BakedMapEntry baked,
    TownMapLightTransform light,
  ) {
    final proj = baked.projection;
    final s = proj.mapScale;
    final segPaths = <Path>[
      for (final seg in baked.streetSegments)
        Path()
          ..moveTo(
            proj.projectWorld(seg.ax, seg.ay, 0.0).x,
            proj.projectWorld(seg.ax, seg.ay, 0.0).y,
          )
          ..lineTo(
            proj.projectWorld(seg.bx, seg.by, 0.0).x,
            proj.projectWorld(seg.bx, seg.by, 0.0).y,
          ),
    ];

    void strokeAll(double width, Color color) {
      final paint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = light.tint(color);
      for (final p in segPaths) {
        canvas.drawPath(p, paint);
      }
    }

    strokeAll(s * 2.3, TownMapPalette.sidewalk);
    strokeAll(s * 1.65, TownMapPalette.curb);
    strokeAll(s * 1.32, TownMapPalette.asphalt);

    final dashPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, s * 0.13)
      ..strokeCap = StrokeCap.round
      ..color = light.tint(TownMapPalette.goldBright.withValues(alpha: 0.90));
    final walkPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, s * 0.14)
      ..color = light.tint(TownMapPalette.cream.withValues(alpha: 0.92));

    for (final seg in baked.streetSegments) {
      if (seg.len > 2.4) {
        final endD = seg.len - 1.1;
        for (double d = 1.1; d < endD; d += 1.25) {
          final d2 = math.min(endD, d + 0.55);
          final w1 = TownLayoutProjection.uvToWorld(
            seg.au + seg.du * d,
            seg.av + seg.dv * d,
          );
          final w2 = TownLayoutProjection.uvToWorld(
            seg.au + seg.du * d2,
            seg.av + seg.dv * d2,
          );
          final p1 = proj.projectWorld(w1.x, w1.y, 0.0);
          final p2 = proj.projectWorld(w2.x, w2.y, 0.0);
          canvas.drawLine(Offset(p1.x, p1.y), Offset(p2.x, p2.y), dashPaint);
        }
      }
      if (seg.isCrosswalkZone && seg.len > 2.2) {
        for (final atDist in [1.35, seg.len - 1.35]) {
          final cu = seg.au + seg.du * atDist;
          final cv = seg.av + seg.dv * atDist;
          final pu = -seg.dv;
          final pv = seg.du;
          for (var stripe = -2; stripe <= 2; stripe++) {
            final off = stripe * 0.24;
            final w1 = TownLayoutProjection.uvToWorld(
              cu + pu * off - seg.du * 0.22,
              cv + pv * off - seg.dv * 0.22,
            );
            final w2 = TownLayoutProjection.uvToWorld(
              cu + pu * off + seg.du * 0.22,
              cv + pv * off + seg.dv * 0.22,
            );
            final p1 = proj.projectWorld(w1.x, w1.y, 0.0);
            final p2 = proj.projectWorld(w2.x, w2.y, 0.0);
            canvas.drawLine(Offset(p1.x, p1.y), Offset(p2.x, p2.y), walkPaint);
          }
        }
      }
    }
  }

  static void paintShadowsAndPools(
    Canvas canvas,
    TownMapFrameState frame,
    TownMapLightTransform light,
    bool isDark,
    double t,
  ) {
    final baked = frame.baked;
    final proj = baked.projection;

    for (final spec in baked.buildings) {
      final cx = spec.lot.x;
      final cy = spec.lot.y;
      TownMapIsoPrimitives.drawSoftGroundShadow(
        canvas,
        proj,
        light,
        cx - 1.35,
        cy - 1.0,
        cx + 1.35,
        cy + 1.0,
        spec.building.id == 'workplace' ? 2.4 : 1.5,
      );
    }

    for (final f in baked.foliage) {
      final sc = proj.projectWorld(f.x, f.y, 0.0);
      final r =
          proj.mapScale * (f.kind == TownMapFoliageKind.bush ? 0.5 : 0.75);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(sc.x + r * 0.4, sc.y),
          width: r * 1.8,
          height: r * 0.9,
        ),
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(
            TownMapPalette.shadowInk.withValues(alpha: 0.20),
          ),
      );
    }

    if (isDark) {
      void drawPool(Offset center, double radius, double maxAlpha) {
        final c = TownMapPalette.goldBright.withValues(alpha: maxAlpha);
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.scale(1.0, 0.62);
        canvas.drawCircle(
          Offset.zero,
          radius,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, radius, [
              c,
              c.withValues(alpha: 0.0),
            ]),
        );
        canvas.restore();
      }

      for (final lamp in baked.lamps) {
        drawPool(Offset(lamp.baseSx, lamp.baseSy), proj.mapScale * 2.8, 0.49);
      }
      for (final door in baked.openDoorGlows) {
        final p = proj.projectWorld(door.x, door.y, 0.0);
        drawPool(Offset(p.x, p.y), proj.mapScale * 1.7, 0.36);
      }
    }

    final route = frame.activeRoute;
    if (route != null && route.waypoints.length >= 2) {
      final path = Path();
      final pts = <Offset>[];
      for (var i = 0; i < route.waypoints.length; i++) {
        final w = proj.layoutToWorld(route.waypoints[i]);
        final p = proj.projectWorld(w.x, w.y, 0.08);
        final o = Offset(p.x, p.y);
        pts.add(o);
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = TownMapPalette.skyBlue.withValues(alpha: 0.84),
      );
      final totalDist = _polylineLength(pts);
      if (totalDist > 1e-3) {
        final phase = (t * 28.0) % 10.0;
        for (double d = phase; d <= totalDist; d += 10.0) {
          canvas.drawCircle(
            _samplePolyline(pts, d),
            1.7,
            Paint()
              ..isAntiAlias = true
              ..color = TownMapPalette.goldBright.withValues(alpha: 0.96),
          );
        }
      }
    } else if (baked.hitRects[frame.snapshot.currentBuildingId] case final r?) {
      final pulse = 0.5 + 0.5 * math.sin(t * 4.0);
      final col = TownMapPalette.mix(
        TownMapPalette.skyBlue,
        TownMapPalette.goldBright,
        pulse,
      );
      final x0 = (r.x - 2.0).clamp(1.0, proj.canvasW - 10.0);
      final y0 = (r.y - 2.0).clamp(1.0, proj.canvasH - 10.0);
      final x1 = (r.x + r.w + 2.0).clamp(x0 + 8.0, proj.canvasW - 1.0);
      final y1 = (r.y + r.h + 2.0).clamp(y0 + 8.0, proj.canvasH - 1.0);
      const arm = 5.5;
      canvas.drawPath(
        Path()
          ..moveTo(x0, y0 + arm)
          ..lineTo(x0, y0)
          ..lineTo(x0 + arm, y0)
          ..moveTo(x1 - arm, y0)
          ..lineTo(x1, y0)
          ..lineTo(x1, y0 + arm)
          ..moveTo(x0, y1 - arm)
          ..lineTo(x0, y1)
          ..lineTo(x0 + arm, y1)
          ..moveTo(x1 - arm, y1)
          ..lineTo(x1, y1)
          ..lineTo(x1, y1 - arm),
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..color = col,
      );
    }
  }

  static double _polylineLength(List<Offset> pts) {
    var sum = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      sum += (pts[i + 1] - pts[i]).distance;
    }
    return sum;
  }

  static Offset _samplePolyline(List<Offset> pts, double dist) {
    var rem = dist;
    for (var i = 0; i < pts.length - 1; i++) {
      final seg = pts[i + 1] - pts[i];
      final len = seg.distance;
      if (len <= 1e-6) continue;
      if (rem <= len) return pts[i] + seg * (rem / len);
      rem -= len;
    }
    return pts.last;
  }
}
