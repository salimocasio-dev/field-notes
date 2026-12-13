import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart' show TownLight;
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:material_ui/material_ui.dart';

/// Noche-derived color tokens for the Town Map GPU Canvas scene.
abstract final class TownMapPalette {
  static Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

  static final Color goldGlow = NocheColors.next;
  static final Color goldBright = mix(
    NocheColors.next,
    NocheColors.dayPage,
    0.45,
  );
  static final Color amberWarm = mix(
    NocheColors.next,
    NocheColors.sepiaPage,
    0.35,
  );
  static final Color skyBlue = NocheColors.listening;
  static final Color skyPale = mix(
    NocheColors.listening,
    NocheColors.dayPage,
    0.45,
  );
  static final Color glassDay = mix(
    NocheColors.listening,
    NocheColors.dayPage,
    0.35,
  );
  static final Color glassDeep = mix(
    NocheColors.listening,
    NocheColors.chip,
    0.42,
  );
  static final Color darkInk = NocheColors.lessonGround;
  static final Color shadowInk = NocheColors.ground;
  static final Color white = NocheColors.dayPage;
  static final Color cream = NocheColors.sepiaPage;
  static final Color stone = NocheColors.dayRule;
  static final Color pave = NocheColors.sepiaRule;
  static final Color grey = NocheColors.lessonLabel;
  static final Color asphalt = NocheColors.lessonPanel;
  static final Color curb = NocheColors.dayLit;
  static final Color sidewalk = NocheColors.dayRule;
  static final Color wood = mix(NocheColors.sepiaLabel, NocheColors.next, 0.25);
  static final Color woodDark = NocheColors.sepiaText;
  static final Color bark = NocheColors.callHalo;
  static final Color shutter = NocheColors.sepiaLabel;
  static final Color shutterSlat = NocheColors.sepiaText;
  static final Color leaf = NocheColors.right;
  static final Color leafLight = mix(NocheColors.right, NocheColors.next, 0.32);
  static final Color grassTop = mix(NocheColors.right, NocheColors.next, 0.34);
  static final Color grassMid = mix(NocheColors.right, NocheColors.next, 0.24);
  static final Color grassDeep = mix(
    NocheColors.right,
    NocheColors.ground,
    0.25,
  );
  static final Color grassTuft = mix(
    NocheColors.right,
    NocheColors.ground,
    0.45,
  );
  static final Color peach = mix(NocheColors.sepiaPage, NocheColors.next, 0.28);
  static final Color terracotta = mix(
    NocheColors.next,
    NocheColors.sepiaText,
    0.30,
  );
  static final Color teal = NocheColors.right;
  static final Color tealBright = mix(
    NocheColors.right,
    NocheColors.listening,
    0.35,
  );
  static final Color yellow = mix(NocheColors.next, NocheColors.dayPage, 0.35);
  static final Color orange = mix(NocheColors.next, NocheColors.other, 0.38);
  static final Color flamboyan = mix(NocheColors.next, NocheColors.other, 0.46);
  static final Color flamboyanDeep = mix(
    NocheColors.other,
    NocheColors.sepiaText,
    0.35,
  );
  static final Color lilac = mix(NocheColors.other, NocheColors.dayPage, 0.35);
  static final Color pink = NocheColors.other;
  static final Color plumFlower = NocheColors.coverPlum.mark;
  static final Color green = NocheColors.right;
  static final Color mintWall = mix(
    NocheColors.right,
    NocheColors.dayPage,
    0.78,
  );
  static final Color clinicBlue = mix(
    NocheColors.listening,
    NocheColors.dayPage,
    0.30,
  );
  static final Color dinerSand = mix(
    NocheColors.sepiaPage,
    NocheColors.next,
    0.38,
  );
  static final Color garageGrey = NocheColors.label;
  static final Color officeSteel = mix(
    NocheColors.bar,
    NocheColors.dayPage,
    0.42,
  );
  static final Color busGlass = mix(
    NocheColors.listening,
    NocheColors.dayPage,
    0.45,
  );
  static final Color pondWater = mix(
    NocheColors.listening,
    NocheColors.right,
    0.35,
  );
  static final Color oceanDeep = mix(
    NocheColors.chip,
    NocheColors.listening,
    0.35,
  );
  static final Color oceanMid = mix(
    NocheColors.listening,
    NocheColors.right,
    0.40,
  );
  static final Color oceanShallow = mix(
    NocheColors.listening,
    NocheColors.dayPage,
    0.45,
  );
  static final Color sandWet = NocheColors.sepiaRule;
  static final Color sandWarm = mix(
    NocheColors.sepiaLit,
    NocheColors.next,
    0.20,
  );
  static final Color parkPath = NocheColors.sepiaLit;
  static final Color headlandFarTop = mix(
    NocheColors.right,
    NocheColors.bar,
    0.50,
  );
  static final Color headlandFarBot = mix(
    NocheColors.right,
    NocheColors.chip,
    0.55,
  );
  static final Color headlandNearTop = mix(
    NocheColors.right,
    NocheColors.panel,
    0.32,
  );
  static final Color headlandNearBot = mix(
    NocheColors.right,
    NocheColors.ground,
    0.45,
  );
  static final Color shackleMetal = NocheColors.nightText;
  static final Color brass = NocheColors.next;
  static final Color bayDark = NocheColors.lessonGround;
  static final Color bayRib = NocheColors.lessonLine;
  static final Color mailboxBlue = NocheColors.bar;
  static final Color lockedTint = NocheColors.label;
}

/// Immutable GPU lighting & directional shading transform matching [TownLight].
final class TownMapLightTransform {
  TownMapLightTransform(TownLight light)
    : mr = light.m[0],
      mg = light.m[1],
      mb = light.m[2],
      ar = light.a[0],
      ag = light.a[1],
      ab = light.a[2];

  final double mr;
  final double mg;
  final double mb;
  final double ar;
  final double ag;
  final double ab;

  late final ui.ColorFilter colorFilter = ui.ColorFilter.matrix(<double>[
    mr, 0, 0, 0, ar, //
    0, mg, 0, 0, ag, //
    0, 0, mb, 0, ab, //
    0, 0, 0, 1, 0, //
  ]);

  Color tint(Color c) {
    final a = (c.a * 255.0).round().clamp(0, 255);
    if (a == 0) return c.withValues(alpha: 0.0);
    final r = ((c.r * 255.0) * mr + ar).round().clamp(0, 255);
    final g = ((c.g * 255.0) * mg + ag).round().clamp(0, 255);
    final b = ((c.b * 255.0) * mb + ab).round().clamp(0, 255);
    return Color.fromARGB(a, r, g, b);
  }

  Color shade(Color c, double factor, {double coolBias = 0.0}) {
    final a = (c.a * 255.0).round().clamp(0, 255);
    if (a == 0) return c.withValues(alpha: 0.0);
    final r = ((c.r * 255.0) * factor * mr + ar).round().clamp(0, 255);
    final g = ((c.g * 255.0) * factor * mg + ag).round().clamp(0, 255);
    final b = ((c.b * 255.0) * (factor + coolBias) * mb + ab).round().clamp(
      0,
      255,
    );
    return Color.fromARGB(a, r, g, b);
  }
}

/// Shared GPU isometric vector primitives, foliage, street lamps, and vehicles.
abstract final class TownMapIsoPrimitives {
  static Offset pt(TownLayoutProjection proj, double x, double y, double z) {
    final p = proj.projectWorld(x, y, z);
    return Offset(p.x, p.y);
  }

  static Path quad(Offset a, Offset b, Offset c, Offset d) => Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy)
    ..lineTo(c.dx, c.dy)
    ..lineTo(d.dx, d.dy)
    ..close();

  static Path wallQuad(
    TownLayoutProjection proj, {
    required bool isYFace,
    required double at,
    required double a0,
    required double a1,
    required double z0,
    required double z1,
  }) {
    if (isYFace) {
      return quad(
        pt(proj, a0, at, z1),
        pt(proj, a1, at, z1),
        pt(proj, a1, at, z0),
        pt(proj, a0, at, z0),
      );
    }
    return quad(
      pt(proj, at, a0, z1),
      pt(proj, at, a1, z1),
      pt(proj, at, a1, z0),
      pt(proj, at, a0, z0),
    );
  }

  static Color tone(Color c, bool isOpen) =>
      isOpen ? c : TownMapPalette.mix(c, TownMapPalette.lockedTint, 0.38);

  static void drawSoftGroundShadow(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double x0,
    double y0,
    double x1,
    double y1,
    double height, {
    double alpha = 0.24,
  }) {
    final sx = height * 0.65;
    final sy = -height * 0.08;
    final p0 = pt(proj, x0, y1, 0);
    final p1 = pt(proj, x1, y1, 0);
    final p2 = pt(proj, x1 + sx, y0 + sy, 0);
    final p3 = pt(proj, x1 + sx, y1 + sy, 0);
    final p4 = pt(proj, x0 + sx, y0 + sy, 0);
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p4.dx, p4.dy)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(TownMapPalette.shadowInk.withValues(alpha: alpha)),
    );
  }

  static void drawIsoBox(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    Color wallColor, {
    Color? topColor,
    bool drawOutline = true,
  }) {
    final t00 = pt(proj, x0, y0, z1);
    final t10 = pt(proj, x1, y0, z1);
    final t11 = pt(proj, x1, y1, z1);
    final t01 = pt(proj, x0, y1, z1);
    final b10 = pt(proj, x1, y0, z0);
    final b11 = pt(proj, x1, y1, z0);
    final b01 = pt(proj, x0, y1, z0);

    final topBase = topColor ?? wallColor;
    canvas.drawPath(
      quad(t00, t10, t11, t01),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(t00, t11, [
          light.shade(topBase, 1.07),
          light.shade(topBase, 0.96),
        ]),
    );
    canvas.drawPath(
      quad(t01, t11, b11, b01),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(t01, b01, [
          light.shade(wallColor, 0.96),
          light.shade(wallColor, 0.85),
        ]),
    );
    canvas.drawPath(
      quad(t10, t11, b11, b10),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(t10, b10, [
          light.shade(wallColor, 0.78, coolBias: 0.04),
          light.shade(wallColor, 0.67, coolBias: 0.05),
        ]),
    );
    if (drawOutline) {
      final edge = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..strokeCap = StrokeCap.round
        ..color = light.shade(wallColor, 0.52);
      canvas.drawLine(t01, t11, edge);
      canvas.drawLine(t11, t10, edge);
      canvas.drawLine(t11, b11, edge);
    }
  }

  static void drawIsoGableRoof(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double x0,
    double y0,
    double x1,
    double y1,
    double zBase,
    double ridgeH,
    Color roofColor,
    Color gableWallColor,
  ) {
    final ym = (y0 + y1) * 0.5;
    final zTop = zBase + ridgeH;
    final b00 = pt(proj, x0, y0, zBase);
    final b10 = pt(proj, x1, y0, zBase);
    final b11 = pt(proj, x1, y1, zBase);
    final b01 = pt(proj, x0, y1, zBase);
    final r0 = pt(proj, x0, ym, zTop);
    final r1 = pt(proj, x1, ym, zTop);

    canvas.drawPath(
      quad(b00, b10, r1, r0),
      Paint()
        ..isAntiAlias = true
        ..color = light.shade(roofColor, 0.80, coolBias: 0.04),
    );
    canvas.drawPath(
      quad(r0, r1, b11, b01),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(r0, b11, [
          light.shade(roofColor, 1.08),
          light.shade(roofColor, 0.90),
        ]),
    );
    final tri = Path()
      ..moveTo(b10.dx, b10.dy)
      ..lineTo(b11.dx, b11.dy)
      ..lineTo(r1.dx, r1.dy)
      ..close();
    canvas.drawPath(
      tri,
      Paint()
        ..isAntiAlias = true
        ..color = light.shade(gableWallColor, 0.74, coolBias: 0.04),
    );
    canvas.drawLine(
      r0,
      r1,
      Paint()
        ..isAntiAlias = true
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round
        ..color = light.shade(roofColor, 1.15),
    );
  }

  static void drawIsoFlatRoof(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double x0,
    double y0,
    double x1,
    double y1,
    double zBase,
    Color copingColor,
  ) {
    drawIsoBox(
      canvas,
      proj,
      light,
      x0 - 0.05,
      y0 - 0.05,
      zBase,
      x1 + 0.05,
      y1 + 0.05,
      zBase + 0.14,
      copingColor,
    );
    const inset = 0.16;
    canvas.drawPath(
      quad(
        pt(proj, x0 + inset, y0 + inset, zBase + 0.145),
        pt(proj, x1 - inset, y0 + inset, zBase + 0.145),
        pt(proj, x1 - inset, y1 - inset, zBase + 0.145),
        pt(proj, x0 + inset, y1 - inset, zBase + 0.145),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.shade(copingColor, 0.84),
    );
  }

  static void drawIsoWindow(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required bool isYFace,
    required double at,
    required double ca,
    required double cz,
    required double ww,
    required double wh,
    required bool isOpen,
    required bool isDark,
  }) {
    final a0 = ca - ww * 0.5;
    final a1 = ca + ww * 0.5;
    final z0 = cz - wh * 0.5;
    final z1 = cz + wh * 0.5;
    if (!isOpen) {
      canvas.drawPath(
        wallQuad(
          proj,
          isYFace: isYFace,
          at: at,
          a0: a0,
          a1: a1,
          z0: z0,
          z1: z1,
        ),
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.shutter),
      );
      canvas.drawPath(
        wallQuad(
          proj,
          isYFace: isYFace,
          at: at + 0.01,
          a0: a0 + ww * 0.06,
          a1: a1 - ww * 0.06,
          z0: cz - 0.05,
          z1: cz + 0.05,
        ),
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.shutterSlat),
      );
      return;
    }
    canvas.drawPath(
      wallQuad(
        proj,
        isYFace: isYFace,
        at: at,
        a0: a0 - 0.05,
        a1: a1 + 0.05,
        z0: z0 - 0.05,
        z1: z1 + 0.05,
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(TownMapPalette.white),
    );
    final pane = wallQuad(
      proj,
      isYFace: isYFace,
      at: at + 0.01,
      a0: a0,
      a1: a1,
      z0: z0,
      z1: z1,
    );
    final center = isYFace ? pt(proj, ca, at, cz) : pt(proj, at, ca, cz);
    if (isDark) {
      final glowR = proj.mapScale * math.max(ww, wh) * 1.45;
      canvas.drawCircle(
        center,
        glowR,
        Paint()
          ..shader = ui.Gradient.radial(center, glowR, [
            TownMapPalette.goldBright.withValues(alpha: 0.37),
            TownMapPalette.goldGlow.withValues(alpha: 0.0),
          ]),
      );
      canvas.drawPath(
        pane,
        Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            center - Offset(0, proj.mapScale * wh * 0.4),
            center + Offset(0, proj.mapScale * wh * 0.4),
            [TownMapPalette.goldBright, TownMapPalette.goldGlow],
          ),
      );
    } else {
      canvas.drawPath(
        pane,
        Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            center - Offset(0, proj.mapScale * wh * 0.4),
            center + Offset(0, proj.mapScale * wh * 0.4),
            [
              light.tint(TownMapPalette.glassDay),
              light.tint(TownMapPalette.glassDeep),
            ],
          ),
      );
    }
  }

  static void drawIsoDoor(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required bool isYFace,
    required double at,
    required double ca,
    required double dw,
    required double dh,
    required bool isOpen,
  }) {
    canvas.drawPath(
      wallQuad(
        proj,
        isYFace: isYFace,
        at: at,
        a0: ca - dw * 0.5,
        a1: ca + dw * 0.5,
        z0: 0.0,
        z1: dh,
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.shade(
          isOpen ? TownMapPalette.wood : TownMapPalette.woodDark,
          0.94,
        ),
    );
    if (isOpen) {
      final knobPt = isYFace
          ? pt(proj, ca + dw * 0.28, at + 0.02, dh * 0.48)
          : pt(proj, at + 0.02, ca + dw * 0.28, dh * 0.48);
      canvas.drawCircle(
        knobPt,
        math.max(0.9, proj.mapScale * 0.08),
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.goldBright),
      );
    }
  }

  static void drawIsoAwning(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double x0,
    double x1,
    double yAt,
    double depth,
    double zTop,
    Color stripeA,
    Color stripeB,
    bool isOpen,
  ) {
    const stripes = 6;
    final step = (x1 - x0) / stripes;
    final cA = tone(stripeA, isOpen);
    final cB = tone(stripeB, isOpen);
    canvas.drawPath(
      quad(
        pt(proj, x0 + 0.05, yAt + 0.05, zTop - 0.12),
        pt(proj, x1 + 0.05, yAt + 0.05, zTop - 0.12),
        pt(proj, x1 + 0.05, yAt + depth, zTop - depth * 0.55 - 0.12),
        pt(proj, x0 + 0.05, yAt + depth, zTop - depth * 0.55 - 0.12),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(TownMapPalette.shadowInk.withValues(alpha: 0.22)),
    );
    for (var i = 0; i < stripes; i++) {
      final sx0 = x0 + i * step;
      final sx1 = sx0 + step;
      canvas.drawPath(
        quad(
          pt(proj, sx0, yAt, zTop),
          pt(proj, sx1, yAt, zTop),
          pt(proj, sx1, yAt + depth, zTop - depth * 0.55),
          pt(proj, sx0, yAt + depth, zTop - depth * 0.55),
        ),
        Paint()
          ..isAntiAlias = true
          ..color = light.shade(i.isEven ? cA : cB, 0.98),
      );
    }
  }

  static void drawIsoPadlock(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required double px,
    required double py,
    required double pz,
    required TownWorldSpritePack? worldSprites,
    required Town3dGpuImageCache imageCache,
  }) {
    final p = pt(proj, px, py, pz);
    final pix = worldSprites?.native('prop_padlock', TownSpriteFacing.front);
    if (pix != null) {
      final key = 'world|prop_padlock|front|${pix.w}x${pix.h}';
      final img = imageCache.imageFor(key, pix.w, pix.h, pix.px);
      if (img != null) {
        final targetH = math.max(7.0, proj.mapScale * 1.05);
        final targetW = targetH * (pix.w / math.max(1, pix.h));
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, pix.w.toDouble(), pix.h.toDouble()),
          Rect.fromLTWH(
            p.dx - targetW * 0.5,
            p.dy - targetH + 2.0,
            targetW,
            targetH,
          ),
          Paint()
            ..isAntiAlias = true
            ..filterQuality = FilterQuality.medium
            ..colorFilter = light.colorFilter,
        );
        return;
      }
    }
    final s = proj.mapScale * 0.36;
    canvas.drawArc(
      Rect.fromCenter(center: p - Offset(0, s * 0.65), width: s, height: s),
      math.pi,
      math.pi,
      false,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, s * 0.25)
        ..color = light.tint(TownMapPalette.shackleMetal),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: p, width: s * 1.45, height: s * 1.15),
        Radius.circular(s * 0.22),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(TownMapPalette.brass),
    );
  }

  static void drawUmbrellaCanopy(
    Canvas canvas,
    Offset tip,
    double radius,
    Color colA,
    Color colB,
  ) {
    final rect = Rect.fromCenter(
      center: tip + Offset(0, radius * 0.15),
      width: radius * 2.0,
      height: radius * 1.1,
    );
    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      true,
      Paint()
        ..isAntiAlias = true
        ..color = colA,
    );
    canvas.drawArc(
      rect,
      math.pi + 0.6,
      math.pi - 1.2,
      true,
      Paint()
        ..isAntiAlias = true
        ..color = colB,
    );
  }

  static void drawPalm(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required double x,
    required double y,
    required double height,
    required double lean,
    required int seed,
    required double animSeconds,
  }) {
    final sway = math.sin(animSeconds * 1.6 + seed * 0.7) * 0.12;
    final p0 = pt(proj, x, y, 0.0);
    final pMid = pt(proj, x + lean * 0.45, y + lean * 0.15, height * 0.55);
    final pTop = pt(proj, x + lean + sway, y + lean * 0.25, height);
    final trunk = Path()
      ..moveTo(p0.dx, p0.dy)
      ..quadraticBezierTo(pMid.dx, pMid.dy, pTop.dx, pTop.dy);
    canvas.drawPath(
      trunk,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, proj.mapScale * 0.22)
        ..strokeCap = StrokeCap.round
        ..color = light.tint(TownMapPalette.bark),
    );
    final frondPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, proj.mapScale * 0.18)
      ..strokeCap = StrokeCap.round;
    final r = proj.mapScale * 0.95;
    for (var i = 0; i < 6; i++) {
      final a = i * (math.pi * 2.0 / 6.0) + sway * 0.8 + (seed % 5) * 0.2;
      final tip =
          pTop + Offset(math.cos(a) * r, math.sin(a) * r * 0.55 + r * 0.24);
      final ctrl = pTop + Offset(math.cos(a) * r * 0.5, math.sin(a) * r * 0.18);
      final fPath = Path()
        ..moveTo(pTop.dx, pTop.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, tip.dx, tip.dy);
      frondPaint.color = light.tint(
        i.isEven ? TownMapPalette.leafLight : TownMapPalette.leaf,
      );
      canvas.drawPath(fPath, frondPaint);
    }
  }

  static void drawTropicalTree(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required double x,
    required double y,
    required double size,
    required int seed,
    required double animSeconds,
  }) {
    final sway =
        math.sin(animSeconds * 1.4 + seed * 0.5) * proj.mapScale * 0.06;
    canvas.drawLine(
      pt(proj, x, y, 0.0),
      pt(proj, x, y, size * 2.3) + Offset(sway * 0.3, 0),
      Paint()
        ..isAntiAlias = true
        ..strokeWidth = math.max(1.6, proj.mapScale * 0.24)
        ..strokeCap = StrokeCap.round
        ..color = light.tint(TownMapPalette.bark),
    );
    final center = pt(proj, x, y, size * 2.8) + Offset(sway, 0);
    final r = proj.mapScale * size * 1.45;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: r * 2.0, height: r * 1.5),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.radial(
          center - Offset(r * 0.25, r * 0.25),
          r * 1.25,
          [
            light.shade(TownMapPalette.leafLight, 1.06),
            light.shade(TownMapPalette.leaf, 0.80),
          ],
        ),
    );
  }

  static void drawBush(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required double x,
    required double y,
    required double size,
    Color? color,
  }) {
    final baseCol = color ?? TownMapPalette.leaf;
    final c = pt(proj, x, y, size * 0.55);
    final r = proj.mapScale * size * 1.15;
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 2.1, height: r * 1.45),
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.radial(c - Offset(r * 0.25, r * 0.2), r * 1.2, [
          light.shade(baseCol, 1.12),
          light.shade(baseCol, 0.78),
        ]),
    );
  }

  static void drawStreetLamp(
    Canvas canvas,
    TownMapLamp lamp,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required TownTimeBlock block,
    required double animSeconds,
    required bool reduceMotion,
  }) {
    final base = Offset(lamp.baseSx, lamp.baseSy);
    final head = Offset(lamp.headSx, lamp.headSy);
    canvas.drawLine(
      base,
      head,
      Paint()
        ..isAntiAlias = true
        ..strokeWidth = math.max(1.2, proj.mapScale * 0.14)
        ..strokeCap = StrokeCap.round
        ..color = light.tint(TownMapPalette.darkInk),
    );
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;
    final globeR = math.max(1.4, proj.mapScale * 0.18);
    if (isDark) {
      final t = reduceMotion ? 0.0 : animSeconds;
      final pulse = 0.85 + 0.15 * math.sin(t * 3.0 + lamp.u);
      final haloR = globeR * 4.8 * pulse;
      canvas.drawCircle(
        head,
        haloR,
        Paint()
          ..shader = ui.Gradient.radial(head, haloR, [
            TownMapPalette.goldBright.withValues(alpha: 0.63),
            TownMapPalette.goldGlow.withValues(alpha: 0.0),
          ]),
      );
      canvas.drawCircle(
        head,
        globeR,
        Paint()
          ..isAntiAlias = true
          ..color = TownMapPalette.goldBright,
      );
    } else {
      canvas.drawCircle(
        head,
        globeR,
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.cream),
      );
    }
  }

  static void drawParkedVehicle(
    Canvas canvas,
    TownMapParkedVehicle v,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required TownWorldSpritePack? worldSprites,
    required Town3dGpuImageCache imageCache,
  }) {
    final p = pt(proj, v.x, v.y, 0.0);
    final pix = worldSprites?.native(v.spriteId, v.facing);
    if (pix != null) {
      final key = 'world|${v.spriteId}|${v.facing.id}|${pix.w}x${pix.h}';
      final img = imageCache.imageFor(key, pix.w, pix.h, pix.px);
      if (img != null) {
        final targetH = v.targetHeight.toDouble();
        final targetW = targetH * (pix.w / math.max(1, pix.h));
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, pix.w.toDouble(), pix.h.toDouble()),
          Rect.fromLTWH(p.dx - targetW * 0.5, p.dy - targetH, targetW, targetH),
          Paint()
            ..isAntiAlias = true
            ..filterQuality = FilterQuality.medium
            ..colorFilter = light.colorFilter,
        );
        return;
      }
    }
    final bodyCol = switch (v.fallbackTone) {
      TownMapVehicleTone.orange => TownMapPalette.orange,
      TownMapVehicleTone.teal => TownMapPalette.teal,
      TownMapVehicleTone.yellow => TownMapPalette.yellow,
    };
    drawIsoBox(
      canvas,
      proj,
      light,
      v.x - 0.55,
      v.y - 0.35,
      0.10,
      v.x + 0.55,
      v.y + 0.35,
      0.46,
      bodyCol,
    );
    drawIsoBox(
      canvas,
      proj,
      light,
      v.x - 0.28,
      v.y - 0.28,
      0.46,
      v.x + 0.28,
      v.y + 0.28,
      0.74,
      TownMapPalette.glassDay,
      topColor: bodyCol,
    );
  }

  static void drawFallbackTravelVehicle(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light, {
    required double wx,
    required double wy,
    required CreatorDirection dir,
    required bool isRide,
  }) {
    final horizontal =
        dir == CreatorDirection.left || dir == CreatorDirection.right;
    final rx = isRide ? 0.35 : (horizontal ? 0.72 : 0.46);
    final ry = isRide ? 0.35 : (horizontal ? 0.46 : 0.72);
    final bodyColor = isRide ? TownMapPalette.orange : TownMapPalette.teal;
    drawIsoBox(
      canvas,
      proj,
      light,
      wx - rx,
      wy - ry,
      0.12,
      wx + rx,
      wy + ry,
      isRide ? 0.44 : 0.54,
      bodyColor,
    );
    if (isRide) {
      canvas.drawCircle(
        pt(proj, wx, wy, 0.72),
        proj.mapScale * 0.24,
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.peach),
      );
    } else {
      drawIsoBox(
        canvas,
        proj,
        light,
        wx - rx * 0.56,
        wy - ry * 0.56,
        0.54,
        wx + rx * 0.56,
        wy + ry * 0.56,
        0.92,
        TownMapPalette.glassDay,
        topColor: bodyColor,
      );
    }
    for (final wheelX in [wx - rx * 0.65, wx + rx * 0.65]) {
      canvas.drawCircle(
        pt(proj, wheelX, wy + ry * 0.75, 0.16),
        proj.mapScale * 0.16,
        Paint()
          ..isAntiAlias = true
          ..color = light.tint(TownMapPalette.darkInk),
      );
    }
  }
}
