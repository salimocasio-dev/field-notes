import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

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

  /// Paints this shell's floor, slab sides, cutaway walls, and doorway mats.
  void draw(PpEngine e, PpBuild b, List<Town3dDoorwaySpec> doorways) {
    final hw = halfW, hd = halfD, wt = wallT, wh = wallH;
    final rampA = e.rampOf(floorColorA);
    final rampB = e.rampOf(floorColorB);
    b.planeFace([-hw, -hd, 0.0], [hw * 2, 0.0, 0.0], [0.0, hd * 2, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final wx = -hw + u * hw * 2, wy = -hd + v * hd * 2;
      if (kind == Town3dShellKind.outdoor) {
        final r = wx.abs() <= 0.85 ? rampB : rampA;
        return TownRoom3dRenderer.shadeRamp(e, r, 2.4, wx, wy, 0.18);
      }
      final tx = ((wx + hw) / tileSize).floor();
      final ty = ((wy + hd) / tileSize).floor();
      return TownRoom3dRenderer.shadeRamp(
        e,
        ((tx + ty) & 1) == 0 ? rampA : rampB,
        2.5,
        wx,
        wy,
        0.10,
      );
    }, markGround: true);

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

    final wr = e.rampOf(wallColor), br = e.rampOf(wallBaseColor);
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
        b.planeFace(o, u, [0.0, 0.0, wh], (su, sv, _, _) {
          final r = sv * wh <= 0.85 ? br : wr;
          return TownRoom3dRenderer.shadeRamp(e, r, 2.5, su * 4, sv * 3, 0.08);
        });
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

/// Blits an upright guest bust clipped strictly to a 3D window quad.
void blitWindowGuestInQuad3d(
  PpEngine e,
  Sprite guest, {
  required double minX,
  required double maxX,
  required double y,
  required double minZ,
  required double maxZ,
}) {
  final s0 = e.project(minX, y, minZ);
  final s1 = e.project(maxX, y, minZ);
  final s2 = e.project(minX, y, maxZ);
  final dsxU = s1.sx - s0.sx, dsyU = s1.sy - s0.sy, ddU = s1.d - s0.d;
  final dsxV = s2.sx - s0.sx, dsyV = s2.sy - s0.sy, ddV = s2.d - s0.d;
  final det = dsxU * dsyV - dsyU * dsxV;
  if (det.abs() < 1e-9) return;
  final invDet = 1.0 / det;
  final dudx = dsyV * invDet, dudy = -dsxV * invDet;
  final dvdx = -dsyU * invDet, dvdy = dsxU * invDet;

  final cx = (minX + maxX) * 0.5;
  final pBot = e.project(cx, y, minZ), pTop = e.project(cx, y, maxZ);
  final winScreenW = (s1.sx - s0.sx).abs();
  final winScreenH = (pBot.sy - pTop.sy).abs();
  final cropH = math.max(1, (guest.h * 0.52).round());
  final scale = math.min(
    (winScreenW * 0.78) / math.max(1, guest.w),
    (winScreenH * 0.90) / cropH,
  );
  final dstW = math.max(1, (guest.w * scale).round());
  final dstH = math.max(1, (cropH * scale).round());
  final left = (pBot.sx - dstW * 0.5).round();
  final top = (pBot.sy - dstH + winScreenH * 0.06).round();

  for (var dy = 0; dy < dstH; dy++) {
    final iy = top + dy;
    if (iy < 0 || iy >= e.H) continue;
    final srcRow = math.min(cropH - 1, (dy / scale).floor()) * guest.w;
    final dstRow = iy * e.W;
    for (var dx = 0; dx < dstW; dx++) {
      final ix = left + dx;
      if (ix < 0 || ix >= e.W) continue;
      final rx = ix + 0.5 - s0.sx, ry = iy + 0.5 - s0.sy;
      final u = rx * dudx + ry * dudy;
      final v = rx * dvdx + ry * dvdy;
      if (u < 0.0 || u > 1.0 || v < 0.0 || v > 1.0) continue;
      final pixelD = s0.d + u * ddU + v * ddV;
      final idx = dstRow + ix;
      if (pixelD < e.zb[idx]) continue;
      final srcX = math.min(guest.w - 1, (dx / scale).floor());
      final px = guest.px[srcRow + srcX];
      final a = (px >>> 24) & 0xFF;
      if (a == 0) continue;
      if (a >= 250) {
        e.pix[idx] = (0xFF000000 | (px & 0xFFFFFF)) & 0xFFFFFFFF;
      } else {
        final bg = e.pix[idx];
        e.pix[idx] = e.rgb(
          (px & 255) * a / 255 + (bg & 255) * (255 - a) / 255,
          ((px >> 8) & 255) * a / 255 + ((bg >> 8) & 255) * (255 - a) / 255,
          ((px >> 16) & 255) * a / 255 + ((bg >> 16) & 255) * (255 - a) / 255,
        );
      }
      if (a >= 128) e.zb[idx] = pixelD;
    }
  }
}
