import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_map_iso_primitives.dart';
import 'package:feature_town/src/town_room_art.dart' show TownRoomArchetype;
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:material_ui/material_ui.dart';

final class _IsoPen {
  const _IsoPen(
    this.canvas,
    this.proj,
    this.light,
    this.isOpen,
    this.isDark,
    this.worldSprites,
    this.imageCache,
  );

  final Canvas canvas;
  final TownLayoutProjection proj;
  final TownMapLightTransform light;
  final bool isOpen;
  final bool isDark;
  final TownWorldSpritePack? worldSprites;
  final Town3dGpuImageCache imageCache;

  Color t(Color c) => TownMapIsoPrimitives.tone(c, isOpen);

  Offset pt(double x, double y, double z) =>
      TownMapIsoPrimitives.pt(proj, x, y, z);

  void box(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    Color wall, {
    Color? top,
    bool outline = true,
  }) => TownMapIsoPrimitives.drawIsoBox(
    canvas,
    proj,
    light,
    x0,
    y0,
    z0,
    x1,
    y1,
    z1,
    t(wall),
    topColor: top,
    drawOutline: outline,
  );

  void rawBox(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    Color wall, {
    Color? top,
    bool outline = true,
  }) => TownMapIsoPrimitives.drawIsoBox(
    canvas,
    proj,
    light,
    x0,
    y0,
    z0,
    x1,
    y1,
    z1,
    wall,
    topColor: top,
    drawOutline: outline,
  );

  void gable(
    double x0,
    double y0,
    double x1,
    double y1,
    double zBase,
    double ridgeH,
    Color roof,
    Color wall,
  ) => TownMapIsoPrimitives.drawIsoGableRoof(
    canvas,
    proj,
    light,
    x0,
    y0,
    x1,
    y1,
    zBase,
    ridgeH,
    t(roof),
    t(wall),
  );

  void flatRoof(
    double x0,
    double y0,
    double x1,
    double y1,
    double zBase,
    Color coping,
  ) => TownMapIsoPrimitives.drawIsoFlatRoof(
    canvas,
    proj,
    light,
    x0,
    y0,
    x1,
    y1,
    zBase,
    t(coping),
  );

  void win(
    bool isYFace,
    double at,
    double ca,
    double cz,
    double ww,
    double wh,
  ) => TownMapIsoPrimitives.drawIsoWindow(
    canvas,
    proj,
    light,
    isYFace: isYFace,
    at: at,
    ca: ca,
    cz: cz,
    ww: ww,
    wh: wh,
    isOpen: isOpen,
    isDark: isDark,
  );

  void door(bool isYFace, double at, double ca, double dw, double dh) =>
      TownMapIsoPrimitives.drawIsoDoor(
        canvas,
        proj,
        light,
        isYFace: isYFace,
        at: at,
        ca: ca,
        dw: dw,
        dh: dh,
        isOpen: isOpen,
      );

  void awning(
    double x0,
    double x1,
    double yAt,
    double depth,
    double zTop,
    Color stripeA,
    Color stripeB,
  ) => TownMapIsoPrimitives.drawIsoAwning(
    canvas,
    proj,
    light,
    x0,
    x1,
    yAt,
    depth,
    zTop,
    stripeA,
    stripeB,
    isOpen,
  );

  void yPanel(double at, double a0, double a1, double z0, double z1, Color c) {
    canvas.drawPath(
      TownMapIsoPrimitives.wallQuad(
        proj,
        isYFace: true,
        at: at,
        a0: a0,
        a1: a1,
        z0: z0,
        z1: z1,
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(c),
    );
  }

  void padlock(double px, double py, double pz) {
    if (isOpen) return;
    TownMapIsoPrimitives.drawIsoPadlock(
      canvas,
      proj,
      light,
      px: px,
      py: py,
      pz: pz,
      worldSprites: worldSprites,
      imageCache: imageCache,
    );
  }
}

/// GPU Canvas isometric vector renderer for all 14+ Town Map buildings & landmarks.
abstract final class TownMapBuildingsPainter {
  /// Draws a single building or landmark spec with smooth 60 fps animations.
  static void drawBuilding(
    Canvas canvas, {
    required TownMapBuildingSpec spec,
    required TownLayoutProjection proj,
    required TownMapLightTransform light,
    required bool isDark,
    required double animSeconds,
    required bool reduceMotion,
    required TownWorldSpritePack? worldSprites,
    required Town3dGpuImageCache imageCache,
  }) {
    final cx = spec.lot.x;
    final cy = spec.lot.y;
    final isOpen = spec.isOpen;
    final t = reduceMotion ? 0.0 : animSeconds;
    final p = _IsoPen(
      canvas,
      proj,
      light,
      isOpen,
      isDark,
      worldSprites,
      imageCache,
    );

    switch (spec.building.id) {
      case 'family_house':
        const hx = 1.4, hy = 1.1, hz = 2.0;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.peach);
        p.gable(
          cx - hx - 0.18,
          cy - hy - 0.18,
          cx + hx + 0.18,
          cy + hy + 0.18,
          hz,
          0.95,
          TownMapPalette.terracotta,
          TownMapPalette.peach,
        );
        p.box(
          cx - 1.1,
          cy + hy,
          0,
          cx + 1.1,
          cy + hy + 0.65,
          0.16,
          TownMapPalette.wood,
        );
        for (final px in [cx - 0.95, cx + 0.95]) {
          p.box(
            px - 0.07,
            cy + hy + 0.52,
            0.16,
            px + 0.07,
            cy + hy + 0.64,
            1.25,
            TownMapPalette.woodDark,
            outline: false,
          );
        }
        p.box(
          cx - 1.15,
          cy + hy,
          1.25,
          cx + 1.15,
          cy + hy + 0.68,
          1.38,
          TownMapPalette.terracotta,
        );
        p.door(true, cy + hy + 0.01, cx + 0.25, 0.62, 1.15);
        p.win(true, cy + hy + 0.01, cx - 0.65, 1.05, 0.55, 0.55);
        p.win(false, cx + hx + 0.01, cy - 0.2, 1.05, 0.55, 0.55);
        TownMapIsoPrimitives.drawBush(
          canvas,
          proj,
          light,
          x: cx - hx - 0.45,
          y: cy + 0.5,
          size: 0.34,
          color: TownMapPalette.yellow,
        );
        p.padlock(cx + 0.25, cy + hy + 0.85, 0.2);

      case 'home':
        const hx = 1.3, hy = 1.05, hz = 1.9;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.teal);
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.white,
        );
        p.rawBox(
          cx - 0.35,
          cy + hy,
          0,
          cx + 0.45,
          cy + hy + 0.45,
          0.14,
          TownMapPalette.stone,
        );
        p.door(true, cy + hy + 0.01, cx + 0.05, 0.60, 1.18);
        p.win(true, cy + hy + 0.01, cx - 0.72, 1.05, 0.52, 0.55);
        p.win(false, cx + hx + 0.01, cy - 0.15, 1.05, 0.52, 0.55);
        TownMapIsoPrimitives.drawBush(
          canvas,
          proj,
          light,
          x: cx + hx + 0.4,
          y: cy - 0.35,
          size: 0.32,
          color: TownMapPalette.leaf,
        );
        p.padlock(cx + 0.05, cy + hy + 0.65, 0.2);

      case 'grocery_store':
      case 'corner_shop':
        const hx = 1.5, hy = 1.15, hz = 2.0;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.yellow);
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.white,
        );
        p.yPanel(
          cy + hy + 0.01,
          cx - 1.25,
          cx + 1.25,
          1.62,
          1.92,
          p.t(TownMapPalette.orange),
        );
        p.door(true, cy + hy + 0.01, cx, 0.68, 1.22);
        p.win(true, cy + hy + 0.01, cx - 0.92, 1.02, 0.62, 0.58);
        p.win(true, cy + hy + 0.01, cx + 0.92, 1.02, 0.62, 0.58);
        p.awning(
          cx - 1.45,
          cx + 1.45,
          cy + hy,
          0.62,
          1.52,
          TownMapPalette.orange,
          TownMapPalette.white,
        );
        p.box(
          cx - 1.35,
          cy + hy + 0.28,
          0,
          cx - 0.85,
          cy + hy + 0.72,
          0.32,
          TownMapPalette.wood,
        );
        canvas.drawCircle(
          p.pt(cx - 1.1, cy + hy + 0.5, 0.38),
          proj.mapScale * 0.14,
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(TownMapPalette.orange),
        );
        p.box(
          cx + 0.75,
          cy + hy + 0.28,
          0,
          cx + 1.25,
          cy + hy + 0.72,
          0.32,
          TownMapPalette.wood,
        );
        canvas.drawCircle(
          p.pt(cx + 1.0, cy + hy + 0.5, 0.38),
          proj.mapScale * 0.14,
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(TownMapPalette.leafLight),
        );
        p.padlock(cx, cy + hy + 0.85, 0.2);

      case 'diner':
        const hx = 1.45, hy = 1.1, hz = 1.9;
        p.box(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.dinerSand,
        );
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.white,
        );
        p.door(true, cy + hy + 0.01, cx - 0.5, 0.62, 1.2);
        p.win(true, cy + hy + 0.01, cx + 0.55, 1.04, 0.86, 0.62);
        p.awning(
          cx - 1.35,
          cx + 1.35,
          cy + hy,
          0.56,
          1.48,
          TownMapPalette.teal,
          TownMapPalette.yellow,
        );
        final tblBase = p.pt(cx + 0.85, cy + hy + 0.8, 0);
        final tblTop = p.pt(cx + 0.85, cy + hy + 0.8, 0.55);
        canvas.drawLine(
          tblBase,
          tblTop,
          Paint()
            ..isAntiAlias = true
            ..strokeWidth = 1.5
            ..color = light.tint(TownMapPalette.darkInk),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: tblTop,
            width: proj.mapScale * 0.68,
            height: proj.mapScale * 0.36,
          ),
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(p.t(TownMapPalette.white)),
        );
        final umbTip = p.pt(cx + 0.85, cy + hy + 0.8, 1.30);
        canvas.drawLine(
          tblTop,
          umbTip,
          Paint()
            ..isAntiAlias = true
            ..strokeWidth = 1.2
            ..color = light.tint(TownMapPalette.darkInk),
        );
        TownMapIsoPrimitives.drawUmbrellaCanopy(
          canvas,
          umbTip,
          proj.mapScale * 0.58,
          light.tint(p.t(TownMapPalette.orange)),
          light.tint(p.t(TownMapPalette.white)),
        );
        p.padlock(cx - 0.5, cy + hy + 0.85, 0.2);

      case 'town_square':
        TownMapIsoPrimitives.drawTropicalTree(
          canvas,
          proj,
          light,
          x: cx - 1.75,
          y: cy - 1.45,
          size: 0.46,
          seed: 401,
          animSeconds: t,
        );
        TownMapIsoPrimitives.drawTropicalTree(
          canvas,
          proj,
          light,
          x: cx + 1.75,
          y: cy - 1.35,
          size: 0.42,
          seed: 809,
          animSeconds: t,
        );
        p.box(
          cx - 0.85,
          cy - 0.85,
          0,
          cx + 0.85,
          cy + 0.85,
          0.36,
          TownMapPalette.stone,
          top: isOpen ? TownMapPalette.pondWater : TownMapPalette.grey,
        );
        p.box(
          cx - 0.32,
          cy - 0.32,
          0.36,
          cx + 0.32,
          cy + 0.32,
          1.05,
          TownMapPalette.stone,
        );
        p.box(
          cx - 0.45,
          cy - 0.45,
          1.05,
          cx + 0.45,
          cy + 0.45,
          1.22,
          TownMapPalette.white,
        );
        canvas.drawCircle(
          p.pt(cx, cy, 1.38),
          proj.mapScale * 0.22,
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(
              isOpen ? TownMapPalette.pondWater : TownMapPalette.grey,
            ),
        );
        if (isOpen) {
          _drawSmoothFountainJets(canvas, proj, light, cx, cy, 1.55, t);
        }
        p.box(
          cx - 1.9,
          cy + 0.4,
          0.24,
          cx - 1.15,
          cy + 0.75,
          0.34,
          TownMapPalette.wood,
        );
        p.box(
          cx + 1.15,
          cy + 0.4,
          0.24,
          cx + 1.9,
          cy + 0.75,
          0.34,
          TownMapPalette.wood,
        );
        p.padlock(cx, cy + 1.0, 0.15);

      case 'town_park':
        TownMapIsoPrimitives.drawTropicalTree(
          canvas,
          proj,
          light,
          x: cx - 1.2,
          y: cy - 1.0,
          size: 0.50,
          seed: 211,
          animSeconds: t,
        );
        TownMapIsoPrimitives.drawTropicalTree(
          canvas,
          proj,
          light,
          x: cx + 1.3,
          y: cy - 0.9,
          size: 0.44,
          seed: 523,
          animSeconds: t,
        );
        final sway = math.sin(t * 1.4) * proj.mapScale * 0.08;
        canvas.drawLine(
          p.pt(cx + 0.1, cy - 1.5, 0),
          p.pt(cx + 0.1, cy - 1.5, 1.35) + Offset(sway * 0.4, 0),
          Paint()
            ..isAntiAlias = true
            ..strokeWidth = proj.mapScale * 0.28
            ..strokeCap = StrokeCap.round
            ..color = light.tint(TownMapPalette.bark),
        );
        final crownCenter = p.pt(cx + 0.1, cy - 1.5, 1.75) + Offset(sway, 0);
        final crownR = proj.mapScale * 0.85;
        canvas.drawOval(
          Rect.fromCenter(
            center: crownCenter,
            width: crownR * 2.1,
            height: crownR * 1.45,
          ),
          Paint()
            ..isAntiAlias = true
            ..shader = ui.Gradient.radial(
              crownCenter - Offset(crownR * 0.25, crownR * 0.25),
              crownR * 1.2,
              [
                light.shade(p.t(TownMapPalette.flamboyan), 1.12),
                light.shade(p.t(TownMapPalette.flamboyanDeep), 0.85),
              ],
            ),
        );
        p.box(
          cx - 0.55,
          cy + 0.75,
          0.22,
          cx + 0.45,
          cy + 1.1,
          0.32,
          TownMapPalette.wood,
        );
        TownMapIsoPrimitives.drawBush(
          canvas,
          proj,
          light,
          x: cx - 1.35,
          y: cy + 0.85,
          size: 0.34,
          color: TownMapPalette.plumFlower,
        );
        TownMapIsoPrimitives.drawBush(
          canvas,
          proj,
          light,
          x: cx + 1.25,
          y: cy + 0.75,
          size: 0.30,
        );
        p.padlock(cx, cy + 1.2, 0.15);

      case 'bus_stop':
        p.box(
          cx - 0.9,
          cy - 0.65,
          0,
          cx + 0.9,
          cy - 0.50,
          1.35,
          TownMapPalette.busGlass,
        );
        p.box(
          cx - 0.7,
          cy - 0.42,
          0.28,
          cx + 0.7,
          cy - 0.10,
          0.38,
          TownMapPalette.wood,
        );
        for (final px in [cx - 0.85, cx + 0.80]) {
          p.rawBox(
            px,
            cy + 0.22,
            0,
            px + 0.08,
            cy + 0.30,
            1.35,
            TownMapPalette.darkInk,
            outline: false,
          );
        }
        p.box(
          cx - 1.0,
          cy - 0.75,
          1.35,
          cx + 1.0,
          cy + 0.35,
          1.50,
          TownMapPalette.teal,
        );
        canvas.drawLine(
          p.pt(cx + 1.25, cy + 0.35, 0),
          p.pt(cx + 1.25, cy + 0.35, 1.45),
          Paint()
            ..isAntiAlias = true
            ..strokeWidth = 1.6
            ..color = light.tint(TownMapPalette.darkInk),
        );
        canvas.drawCircle(
          p.pt(cx + 1.25, cy + 0.35, 1.52),
          proj.mapScale * 0.20,
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(p.t(TownMapPalette.yellow)),
        );
        p.padlock(cx, cy + 0.55, 0.15);

      case 'town_beach':
        TownMapIsoPrimitives.drawPalm(
          canvas,
          proj,
          light,
          x: cx - 1.4,
          y: cy - 0.8,
          height: 2.5,
          lean: 0.65,
          seed: 3,
          animSeconds: t,
        );
        TownMapIsoPrimitives.drawPalm(
          canvas,
          proj,
          light,
          x: cx + 1.35,
          y: cy - 0.5,
          height: 2.1,
          lean: -0.45,
          seed: 7,
          animSeconds: t,
        );
        TownMapIsoPrimitives.drawPalm(
          canvas,
          proj,
          light,
          x: cx + 0.1,
          y: cy - 1.35,
          height: 2.3,
          lean: 0.35,
          seed: 11,
          animSeconds: t,
        );
        for (final umb in [
          (ux: cx - 0.45, uy: cy + 0.45, col: TownMapPalette.orange),
          (ux: cx + 0.85, uy: cy + 0.65, col: TownMapPalette.teal),
        ]) {
          p.box(
            umb.ux - 0.35,
            umb.uy + 0.35,
            0,
            umb.ux + 0.25,
            umb.uy + 0.95,
            0.05,
            TownMapPalette.yellow,
            outline: false,
          );
          final pb = p.pt(umb.ux, umb.uy, 0);
          final pt = p.pt(umb.ux, umb.uy, 1.28);
          canvas.drawLine(
            pb,
            pt,
            Paint()
              ..isAntiAlias = true
              ..strokeWidth = 1.4
              ..color = light.tint(TownMapPalette.white),
          );
          TownMapIsoPrimitives.drawUmbrellaCanopy(
            canvas,
            pt,
            proj.mapScale * 0.62,
            light.tint(p.t(umb.col)),
            light.tint(p.t(TownMapPalette.white)),
          );
        }
        p.padlock(cx, cy + 0.95, 0.15);

      case 'clothing_shop':
        const hx = 1.35, hy = 1.05, hz = 2.0;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.lilac);
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.white,
        );
        p.door(true, cy + hy + 0.01, cx - 0.45, 0.58, 1.2);
        p.win(true, cy + hy + 0.01, cx + 0.55, 1.05, 0.65, 0.62);
        p.awning(
          cx - 1.25,
          cx + 1.25,
          cy + hy,
          0.55,
          1.52,
          TownMapPalette.pink,
          TownMapPalette.white,
        );
        p.padlock(cx - 0.45, cy + hy + 0.85, 0.2);

      case 'pharmacy':
        const hx = 1.35, hy = 1.05, hz = 2.0;
        p.box(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.mintWall,
        );
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.green,
        );
        p.door(true, cy + hy + 0.01, cx - 0.45, 0.58, 1.18);
        p.win(true, cy + hy + 0.01, cx + 0.55, 0.96, 0.62, 0.56);
        final crossC = p.t(TownMapPalette.green);
        p.yPanel(cy + hy + 0.02, cx - 0.14, cx + 0.14, 1.48, 1.62, crossC);
        p.yPanel(cy + hy + 0.02, cx - 0.06, cx + 0.06, 1.36, 1.74, crossC);
        p.padlock(cx - 0.45, cy + hy + 0.85, 0.2);

      case 'clinic':
        const hx = 1.5, hy = 1.1, hz = 2.5;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.white);
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.clinicBlue,
        );
        p.door(true, cy + hy + 0.01, cx, 0.62, 1.15);
        for (final px in [cx - 0.55, cx + 0.48]) {
          p.box(
            px,
            cy + hy + 0.35,
            0,
            px + 0.1,
            cy + hy + 0.44,
            1.25,
            TownMapPalette.white,
            outline: false,
          );
        }
        p.box(
          cx - 0.65,
          cy + hy,
          1.25,
          cx + 0.65,
          cy + hy + 0.45,
          1.42,
          TownMapPalette.clinicBlue,
        );
        p.win(true, cy + hy + 0.01, cx - 0.95, 1.82, 0.48, 0.48);
        p.win(true, cy + hy + 0.01, cx + 0.95, 1.82, 0.48, 0.48);
        final medC = p.t(TownMapPalette.teal);
        p.yPanel(cy + hy + 0.02, cx - 0.16, cx + 0.16, 1.82, 1.98, medC);
        p.yPanel(cy + hy + 0.02, cx - 0.07, cx + 0.07, 1.68, 2.12, medC);
        p.padlock(cx, cy + hy + 0.85, 0.2);

      case 'bank':
        const hx = 1.5, hy = 1.1, hz = 2.4;
        p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.stone);
        p.flatRoof(cx - hx, cy - hy, cx + hx, cy + hy, hz, TownMapPalette.pave);
        p.box(
          cx - 0.95,
          cy + hy,
          0,
          cx + 0.95,
          cy + hy + 0.45,
          0.18,
          TownMapPalette.stone,
        );
        p.door(true, cy + hy + 0.01, cx, 0.56, 1.25);
        for (final px in [cx - 0.78, cx, cx + 0.78]) {
          p.box(
            px - 0.08,
            cy + hy + 0.22,
            0.18,
            px + 0.08,
            cy + hy + 0.38,
            1.95,
            TownMapPalette.white,
            outline: false,
          );
        }
        p.win(false, cx + hx + 0.01, cy - 0.35, 1.35, 0.48, 0.85);
        p.win(false, cx + hx + 0.01, cy + 0.35, 1.35, 0.48, 0.85);
        p.padlock(cx, cy + hy + 0.85, 0.2);

      case 'garage':
        const hx = 1.45, hy = 1.15, hz = 1.9;
        p.box(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.garageGrey,
        );
        p.flatRoof(cx - hx, cy - hy, cx + hx, cy + hy, hz, TownMapPalette.grey);
        p.yPanel(
          cy + hy + 0.01,
          cx - hx + 0.06,
          cx + hx - 0.06,
          1.45,
          1.66,
          p.t(TownMapPalette.orange),
        );
        p.yPanel(
          cy + hy + 0.01,
          cx - 0.85,
          cx + 0.85,
          0.0,
          1.22,
          TownMapPalette.bayDark,
        );
        for (var rz = 0.25; rz < 1.15; rz += 0.28) {
          p.yPanel(
            cy + hy + 0.02,
            cx - 0.82,
            cx + 0.82,
            rz,
            rz + 0.06,
            TownMapPalette.bayRib,
          );
        }
        p.padlock(cx, cy + hy + 0.85, 0.2);

      case 'workplace':
        const hx = 1.45, hy = 1.1, hz = 3.1;
        p.box(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.officeSteel,
        );
        p.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          TownMapPalette.stone,
        );
        p.box(
          cx - 0.5,
          cy - 0.4,
          hz + 0.14,
          cx + 0.3,
          cy + 0.3,
          hz + 0.56,
          TownMapPalette.grey,
        );
        p.door(true, cy + hy + 0.01, cx, 0.62, 1.15);
        for (final wz in [1.45, 2.35]) {
          p.win(true, cy + hy + 0.01, cx - 0.72, wz, 0.46, 0.48);
          p.win(true, cy + hy + 0.01, cx + 0.72, wz, 0.46, 0.48);
          p.win(false, cx + hx + 0.01, cy - 0.2, wz, 0.46, 0.48);
        }
        p.padlock(cx, cy + hy + 0.85, 0.2);

      default:
        _drawDefaultBuilding(p, spec, cx, cy);
    }
  }

  static void _drawDefaultBuilding(
    _IsoPen p,
    TownMapBuildingSpec spec,
    double cx,
    double cy,
  ) {
    if (spec.archetype == TownRoomArchetype.plaza) {
      p.box(
        cx - 0.85,
        cy - 0.85,
        0,
        cx + 0.85,
        cy + 0.85,
        0.34,
        TownMapPalette.stone,
        top: TownMapPalette.pondWater,
      );
      TownMapIsoPrimitives.drawBush(
        p.canvas,
        p.proj,
        p.light,
        x: cx - 1.2,
        y: cy - 0.4,
        size: 0.35,
      );
      TownMapIsoPrimitives.drawBush(
        p.canvas,
        p.proj,
        p.light,
        x: cx + 1.2,
        y: cy - 0.4,
        size: 0.35,
      );
      p.padlock(cx, cy + 0.95, 0.15);
      return;
    }
    if (spec.archetype == TownRoomArchetype.home) {
      const hx = 1.35, hy = 1.05, hz = 1.95;
      p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.peach);
      p.gable(
        cx - hx - 0.16,
        cy - hy - 0.16,
        cx + hx + 0.16,
        cy + hy + 0.16,
        hz,
        0.88,
        TownMapPalette.terracotta,
        TownMapPalette.peach,
      );
      p.door(true, cy + hy + 0.01, cx + 0.25, 0.56, 1.12);
      p.win(true, cy + hy + 0.01, cx - 0.6, 1.02, 0.52, 0.52);
      p.padlock(cx + 0.25, cy + hy + 0.8, 0.2);
      return;
    }
    const hx = 1.4, hy = 1.05, hz = 1.95;
    p.box(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, TownMapPalette.yellow);
    p.flatRoof(cx - hx, cy - hy, cx + hx, cy + hy, hz, TownMapPalette.white);
    p.door(true, cy + hy + 0.01, cx, 0.60, 1.15);
    p.win(true, cy + hy + 0.01, cx - 0.8, 1.0, 0.50, 0.50);
    p.awning(
      cx - 1.3,
      cx + 1.3,
      cy + hy,
      0.52,
      1.48,
      TownMapPalette.teal,
      TownMapPalette.white,
    );
    p.padlock(cx, cy + hy + 0.8, 0.2);
  }

  static void _drawSmoothFountainJets(
    Canvas canvas,
    TownLayoutProjection proj,
    TownMapLightTransform light,
    double cx,
    double cy,
    double zBase,
    double t,
  ) {
    final spoutCol = light.tint(TownMapPalette.white.withValues(alpha: 0.90));
    final dropCol = light.tint(TownMapPalette.skyPale.withValues(alpha: 0.78));
    for (var k = 0; k < 5; k++) {
      final phase = (t * 1.8 + k * 0.2) % 1.0;
      final angle = k * 1.256 + t * 0.5;
      final r = phase * 0.44;
      final dz = phase * (1.0 - phase) * 1.45;
      final pt = TownMapIsoPrimitives.pt(
        proj,
        cx + math.cos(angle) * r,
        cy + math.sin(angle) * r,
        zBase + dz,
      );
      canvas.drawCircle(
        pt,
        math.max(0.9, proj.mapScale * (phase < 0.45 ? 0.10 : 0.08)),
        Paint()
          ..isAntiAlias = true
          ..color = phase < 0.45 ? spoutCol : dropCol,
      );
    }
  }
}
