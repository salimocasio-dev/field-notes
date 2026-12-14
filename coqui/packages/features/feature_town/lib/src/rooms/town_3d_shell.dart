import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Rect;

import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_3d_canvas_engine.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_ops.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_3d_renderer.dart';
import 'package:feature_town/src/rooms/town_3d_room_spec.dart';

/// Visual preset archetype for a declarative [Town3dShell].
enum Town3dShellKind { home, shop, outdoor }

/// Declarative architectural floor, slab, and cutaway wall preset.
final class Town3dShell {
  const Town3dShell({
    required this.kind,
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    required this.floorColorA,
    required this.floorColorB,
    required this.wallColor,
    required this.wallBaseColor,
    required this.capColor,
    required this.slabFrontColor,
    required this.slabSideColor,
    required this.slabMarginColor,
    this.tileSize = 0.65,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  });

  const Town3dShell.home({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    this.floorColorA = const [168, 118, 78],
    this.floorColorB = const [154, 106, 68],
    this.wallColor = const [234, 218, 194],
    this.wallBaseColor = const [212, 192, 166],
    this.capColor = const [174, 134, 98],
    this.slabFrontColor = const [118, 72, 54],
    this.slabSideColor = const [104, 64, 48],
    this.slabMarginColor = const [92, 62, 48],
    this.tileSize = 0.60,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  }) : kind = Town3dShellKind.home;

  const Town3dShell.shop({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    this.floorColorA = const [216, 202, 176],
    this.floorColorB = const [196, 182, 156],
    this.wallColor = const [222, 232, 220],
    this.wallBaseColor = const [178, 198, 182],
    this.capColor = const [96, 128, 112],
    this.slabFrontColor = const [104, 96, 86],
    this.slabSideColor = const [90, 84, 76],
    this.slabMarginColor = const [78, 74, 68],
    this.tileSize = 0.56,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  }) : kind = Town3dShellKind.shop;

  const Town3dShell.outdoor({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.40,
    this.wallT = 0.18,
    this.floorColorA = const [104, 168, 78],
    this.floorColorB = const [184, 172, 148],
    this.wallColor = const [228, 214, 192],
    this.wallBaseColor = const [198, 184, 162],
    this.capColor = const [166, 144, 118],
    this.slabFrontColor = const [122, 92, 66],
    this.slabSideColor = const [108, 82, 58],
    this.slabMarginColor = const [92, 82, 64],
    this.tileSize = 0.65,
    this.northWall = false,
    this.southWall = false,
    this.westWall = false,
    this.eastWall = false,
  }) : kind = Town3dShellKind.outdoor;

  final Town3dShellKind kind;
  final double halfW, halfD, wallH, wallT, tileSize;
  final List<num> floorColorA,
      floorColorB,
      wallColor,
      wallBaseColor,
      capColor,
      slabFrontColor,
      slabSideColor,
      slabMarginColor;
  final bool northWall, southWall, westWall, eastWall;

  /// Emits pure GPU vector floor, slab sides, cutaway walls, and doorway mats.
  void draw(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    List<Town3dDoorwaySpec> doorways,
  ) {
    final hw = halfW;
    final hd = halfD;
    final wt = wallT;
    final wh = wallH;

    Offset proj(double wx, double wy, double wz) {
      final p = e.project(wx, wy, wz);
      return Offset(p.sx, p.sy);
    }

    final floorCorners = [
      proj(-hw, -hd, 0.0),
      proj(hw, -hd, 0.0),
      proj(hw, hd, 0.0),
      proj(-hw, hd, 0.0),
    ];
    final overlays = <({List<Offset> corners, Color color})>[];
    final baseShade = kind == Town3dShellKind.outdoor ? 2.4 : 2.5;
    final colorA = e.projection.shadeColor(floorColorA, baseShade, 0, 0, 0.0);
    final colorB = e.projection.shadeColor(floorColorB, baseShade, 0, 0, 0.0);

    if (kind == Town3dShellKind.outdoor) {
      final pathHw = math.min(0.85, hw);
      overlays.add((
        corners: [
          proj(-pathHw, -hd, 0.0),
          proj(pathHw, -hd, 0.0),
          proj(pathHw, hd, 0.0),
          proj(-pathHw, hd, 0.0),
        ],
        color: colorB,
      ));
    } else {
      final cols = ((hw * 2) / tileSize).ceil();
      final rows = ((hd * 2) / tileSize).ceil();
      for (var ty = 0; ty < rows; ty++) {
        final wy0 = -hd + ty * tileSize;
        final wy1 = math.min(hd, wy0 + tileSize);
        if (wy1 <= wy0) continue;
        for (var tx = 0; tx < cols; tx++) {
          if (((tx + ty) & 1) == 0) continue;
          final wx0 = -hw + tx * tileSize;
          final wx1 = math.min(hw, wx0 + tileSize);
          if (wx1 <= wx0) continue;
          overlays.add((
            corners: [
              proj(wx0, wy0, 0.0),
              proj(wx1, wy0, 0.0),
              proj(wx1, wy1, 0.0),
              proj(wx0, wy1, 0.0),
            ],
            color: colorB,
          ));
        }
      }
    }

    var minSx = double.infinity;
    var maxSx = double.negativeInfinity;
    var minSy = double.infinity;
    var maxSy = double.negativeInfinity;
    for (final pt in floorCorners) {
      if (pt.dx < minSx) minSx = pt.dx;
      if (pt.dx > maxSx) maxSx = pt.dx;
      if (pt.dy < minSy) minSy = pt.dy;
      if (pt.dy > maxSy) maxSy = pt.dy;
    }
    final camA = e.projection.toCameraSpace(-hw, -hd, 0.0);
    final camB = e.projection.toCameraSpace(hw, hd, 0.0);
    final center = e.project(0.0, 0.0, 0.0);

    e.addOp(
      Town3dTiledFloorOp(
        minCx: math.min(camA.cx, camB.cx),
        maxCx: math.max(camA.cx, camB.cx),
        minCy: math.min(camA.cy, camB.cy),
        maxCy: math.max(camA.cy, camB.cy),
        minZ: 0.0,
        maxZ: 0.0,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: center.d,
        order: e.nextOrder(),
        floorCorners: floorCorners,
        baseColor: colorA,
        overlays: overlays,
      ),
    );

    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: hw,
      halfD: hd,
      wallT: wt,
      frontColor: slabFrontColor,
      sideColor: slabSideColor,
      marginTone: slabMarginColor,
    );

    void wallBand(
      List<double> o,
      List<double> u,
      double z0,
      double z1,
      Color col,
    ) {
      if (z1 <= z0) return;
      final ox = o[0];
      final oy = o[1];
      final ux = u[0];
      final uy = u[1];
      final p0 = proj(ox, oy, z0);
      final p1 = proj(ox + ux, oy + uy, z0);
      final p2 = proj(ox + ux, oy + uy, z1);
      final p3 = proj(ox, oy, z1);
      final wMinSx = math.min(math.min(p0.dx, p1.dx), math.min(p2.dx, p3.dx));
      final wMaxSx = math.max(math.max(p0.dx, p1.dx), math.max(p2.dx, p3.dx));
      final wMinSy = math.min(math.min(p0.dy, p1.dy), math.min(p2.dy, p3.dy));
      final wMaxSy = math.max(math.max(p0.dy, p1.dy), math.max(p2.dy, p3.dy));
      final c0 = e.projection.toCameraSpace(ox, oy, z0);
      final c1 = e.projection.toCameraSpace(ox + ux, oy + uy, z1);
      final mid = e.project(ox + ux * 0.5, oy + uy * 0.5, (z0 + z1) * 0.5);
      e.addOp(
        Town3dQuadOp(
          layer: Town3dDrawLayer.interior,
          minCx: math.min(c0.cx, c1.cx),
          maxCx: math.max(c0.cx, c1.cx),
          minCy: math.min(c0.cy, c1.cy),
          maxCy: math.max(c0.cy, c1.cy),
          minZ: z0,
          maxZ: z1,
          minSx: wMinSx,
          maxSx: wMaxSx,
          minSy: wMinSy,
          maxSy: wMaxSy,
          sortDepth: mid.d,
          order: e.nextOrder(),
          p0: p0,
          p1: p1,
          p2: p2,
          p3: p3,
          color: col,
        ),
      );
    }

    final baseCol = e.projection.shadeColor(wallBaseColor, 2.5, 0, 0, 0.0);
    final upperCol = e.projection.shadeColor(wallColor, 2.5, 0, 0, 0.0);

    void wallOrPlinth(
      bool on,
      double nx,
      double ny,
      List<double> o,
      List<double> u,
      double x0,
      double y0,
      double x1,
      double y1,
    ) {
      if (!on) return;
      if (e.cameraFacing(nx, ny) > 0) {
        final dadoH = math.min(0.85, wh);
        wallBand(o, u, 0.0, dadoH, baseCol);
        wallBand(o, u, dadoH, wh, upperCol);
        b.fastBlock(x0, y0, wh, x1, y1, wh + 0.08, capColor);
      } else {
        b.fastBlock(x0, y0, 0.0, x1, y1, 0.14, capColor);
      }
    }

    wallOrPlinth(
      northWall,
      0,
      1,
      [-hw, -hd, 0.0],
      [hw * 2, 0.0, 0.0],
      -hw - wt,
      -hd - wt,
      hw + wt,
      -hd,
    );
    wallOrPlinth(
      southWall,
      0,
      -1,
      [-hw, hd, 0.0],
      [hw * 2, 0.0, 0.0],
      -hw - wt,
      hd,
      hw + wt,
      hd + wt,
    );
    wallOrPlinth(
      westWall,
      1,
      0,
      [-hw, -hd, 0.0],
      [0.0, hd * 2, 0.0],
      -hw - wt,
      -hd,
      -hw,
      hd,
    );
    wallOrPlinth(
      eastWall,
      -1,
      0,
      [hw, -hd, 0.0],
      [0.0, hd * 2, 0.0],
      hw,
      -hd,
      hw + wt,
      hd,
    );

    for (final d in doorways) {
      final m = d.matRect;
      if (d.drawMat && m != null) {
        TownRoom3dRenderer.drawDoorwayMat(
          e,
          b,
          x0: m.x0,
          y0: m.y0,
          x1: m.x1,
          y1: m.y1,
        );
      }
    }
  }
}

/// Emits an upright guest bust [Town3dSpriteOp] clipped strictly to a 3D window quad.
void blitWindowGuestInQuad3d(
  Town3dCanvasEngine e,
  Sprite guest, {
  required double minX,
  required double maxX,
  required double y,
  required double minZ,
  required double maxZ,
  String? cacheKey,
}) {
  final s0 = e.project(minX, y, minZ);
  final s1 = e.project(maxX, y, minZ);
  final s2 = e.project(minX, y, maxZ);
  final s3x = s1.sx + s2.sx - s0.sx;
  final s3y = s1.sy + s2.sy - s0.sy;
  final det =
      (s1.sx - s0.sx) * (s2.sy - s0.sy) - (s1.sy - s0.sy) * (s2.sx - s0.sx);
  if (det.abs() < 1e-9) return;

  final cx = (minX + maxX) * 0.5;
  final pBot = e.project(cx, y, minZ);
  final pTop = e.project(cx, y, maxZ);
  final winScreenW = (s1.sx - s0.sx).abs();
  final winScreenH = (pBot.sy - pTop.sy).abs();
  final cropH = math.max(1.0, guest.h * 0.56);
  final scale = math.min(
    (winScreenW * 0.78) / math.max(1, guest.w),
    (winScreenH * 0.86) / cropH,
  );
  final dstW = math.max(1.0, guest.w * scale);
  final top = pTop.sy + winScreenH * 0.08;
  final lowSill = math.max(s0.sy, s1.sy);
  final naturalH = cropH * scale;
  final dstH = math.max(naturalH, lowSill - top + 2.0);
  // Preserve the head and shoulders at their natural scale. The sill masks
  // the extended shirt below them.
  const shoulderLine = 0.57;
  final sx = pBot.sx;
  final sy = top + dstH;

  final c0 = e.projection.toCameraSpace(minX, y, minZ);
  final c1 = e.projection.toCameraSpace(maxX, y, maxZ);

  final minSx = math.min(math.min(s0.sx, s1.sx), math.min(s2.sx, s3x));
  final maxSx = math.max(math.max(s0.sx, s1.sx), math.max(s2.sx, s3x));
  final minSy = math.min(math.min(s0.sy, s1.sy), math.min(s2.sy, s3y));
  final maxSy = math.max(math.max(s0.sy, s1.sy), math.max(s2.sy, s3y));

  e.addOp(
    Town3dSpriteOp(
      layer: Town3dDrawLayer.interior,
      minCx: math.min(c0.cx, c1.cx),
      maxCx: math.max(c0.cx, c1.cx),
      minCy: math.min(c0.cy, c1.cy),
      maxCy: math.max(c0.cy, c1.cy),
      minZ: minZ,
      maxZ: maxZ,
      minSx: minSx,
      maxSx: maxSx,
      minSy: minSy,
      maxSy: maxSy,
      sortDepth: pBot.d,
      order: e.nextOrder(),
      cacheKey: cacheKey ?? 'winguest|${spritePixelHash(guest)}',
      sprite: guest,
      sx: sx,
      sy: sy,
      anchorX: dstW * 0.5,
      anchorY: dstH,
      dstW: dstW,
      dstH: dstH,
      srcRect: Rect.fromLTWH(0, 0, guest.w.toDouble(), cropH),
      verticalStretch: dstH > naturalH
          ? (source: shoulderLine, destination: shoulderLine * naturalH / dstH)
          : null,
      clipQuad: [
        Offset(s0.sx, s0.sy),
        Offset(s1.sx, s1.sy),
        Offset(s3x, s3y),
        Offset(s2.sx, s2.sy),
      ],
    ),
  );
}
