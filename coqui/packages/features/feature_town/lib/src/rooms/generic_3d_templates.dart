import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/outdoor_kind.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_drawn_items.dart';
import 'package:feature_town/src/town_frame_art.dart';

/// World-space placement of a doorway on a generic 3D room edge.
final class Generic3dDoorwayPlacement {
  const Generic3dDoorwayPlacement({
    required this.direction,
    required this.centerAlongWall,
  });

  final TownDoorwayDirection direction;
  final double centerAlongWall;
}

/// World-space placement of a freestanding display easel/plaque for items without a 3D prop.
final class Generic3dEaselPlacement {
  const Generic3dEaselPlacement({
    required this.itemId,
    required this.wx,
    required this.wy,
    required this.floorZ,
    required this.alongYAxis,
  });

  final String itemId;
  final double wx;
  final double wy;
  final double floorZ;
  final bool alongYAxis;
}

/// Occupied counter/ledge extents for a generic 3D room's perimeter & central island.
final class Generic3dGeometryPlan {
  const Generic3dGeometryPlan({
    required this.halfW,
    required this.halfD,
    required this.wallH,
    required this.wallT,
    required this.surfaceZ,
    required this.variantSeed,
    required this.outdoorKind,
    required this.doorways,
    required this.northSegments,
    required this.westSegments,
    required this.eastSegments,
    required this.southFlankSegments,
    required this.islandRowNorth,
    required this.islandRowSouth,
    required this.easels,
  });

  final double halfW;
  final double halfD;
  final double wallH;
  final double wallT;
  final double surfaceZ;
  final int variantSeed;
  final OutdoorKind outdoorKind;
  final List<Generic3dDoorwayPlacement> doorways;
  final List<(double, double)> northSegments;
  final List<(double, double)> westSegments;
  final List<(double, double)> eastSegments;
  final List<(double, double)> southFlankSegments;
  final bool islandRowNorth;
  final bool islandRowSouth;
  final List<Generic3dEaselPlacement> easels;
}

typedef _HomePalette = ({
  List<num> floorA,
  List<num> floorB,
  List<num> wall,
  List<num> wallBase,
  List<num> cap,
  List<num> slabFront,
  List<num> slabSide,
  List<num> slabMargin,
  List<num> rugA,
  List<num> rugB,
  List<num> wood,
  List<num> woodTop,
});

const List<_HomePalette> _homePalettes = [
  (
    floorA: [168, 118, 78],
    floorB: [154, 106, 68],
    wall: [236, 214, 178],
    wallBase: [204, 172, 134],
    cap: [174, 134, 98],
    slabFront: [118, 72, 54],
    slabSide: [104, 64, 48],
    slabMargin: [92, 62, 48],
    rugA: [188, 98, 74],
    rugB: [228, 186, 128],
    wood: [154, 104, 64],
    woodTop: [194, 142, 92],
  ),
  (
    floorA: [218, 202, 176],
    floorB: [202, 186, 160],
    wall: [222, 206, 232],
    wallBase: [184, 162, 198],
    cap: [156, 132, 164],
    slabFront: [112, 86, 98],
    slabSide: [98, 74, 86],
    slabMargin: [86, 66, 76],
    rugA: [92, 138, 152],
    rugB: [224, 212, 184],
    wood: [142, 96, 62],
    woodTop: [180, 132, 88],
  ),
  (
    floorA: [164, 114, 74],
    floorB: [148, 102, 64],
    wall: [228, 192, 132],
    wallBase: [192, 148, 92],
    cap: [168, 128, 86],
    slabFront: [114, 76, 52],
    slabSide: [100, 66, 46],
    slabMargin: [88, 60, 42],
    rugA: [68, 132, 114],
    rugB: [228, 204, 148],
    wood: [138, 92, 56],
    woodTop: [178, 128, 82],
  ),
  (
    floorA: [222, 212, 188],
    floorB: [206, 196, 172],
    wall: [206, 228, 216],
    wallBase: [158, 192, 176],
    cap: [112, 148, 132],
    slabFront: [96, 106, 98],
    slabSide: [84, 92, 86],
    slabMargin: [74, 82, 76],
    rugA: [196, 132, 86],
    rugB: [236, 224, 194],
    wood: [148, 102, 66],
    woodTop: [188, 140, 96],
  ),
];

typedef _ShopPalette = ({
  List<num> floorA,
  List<num> floorB,
  List<num> wall,
  List<num> wallBase,
  List<num> cap,
  List<num> slabFront,
  List<num> slabSide,
  List<num> slabMargin,
  List<num> counterBody,
  List<num> counterTop,
  List<num> accent,
});

const List<_ShopPalette> _shopPalettes = [
  (
    floorA: [218, 206, 182],
    floorB: [198, 186, 162],
    wall: [222, 234, 224],
    wallBase: [168, 196, 176],
    cap: [96, 128, 112],
    slabFront: [104, 96, 86],
    slabSide: [90, 84, 76],
    slabMargin: [78, 74, 68],
    counterBody: [182, 138, 94],
    counterTop: [236, 228, 212],
    accent: [56, 118, 98],
  ),
  (
    floorA: [222, 202, 172],
    floorB: [204, 182, 152],
    wall: [238, 224, 204],
    wallBase: [202, 144, 112],
    cap: [156, 98, 74],
    slabFront: [114, 84, 72],
    slabSide: [98, 72, 62],
    slabMargin: [86, 64, 54],
    counterBody: [166, 108, 76],
    counterTop: [242, 232, 214],
    accent: [164, 78, 56],
  ),
  (
    floorA: [212, 214, 218],
    floorB: [192, 196, 202],
    wall: [222, 232, 242],
    wallBase: [158, 184, 212],
    cap: [92, 122, 154],
    slabFront: [92, 98, 108],
    slabSide: [80, 86, 94],
    slabMargin: [70, 76, 84],
    counterBody: [118, 142, 168],
    counterTop: [238, 240, 244],
    accent: [54, 92, 138],
  ),
  (
    floorA: [224, 216, 194],
    floorB: [206, 198, 176],
    wall: [236, 234, 220],
    wallBase: [174, 188, 156],
    cap: [108, 126, 96],
    slabFront: [106, 104, 92],
    slabSide: [92, 90, 80],
    slabMargin: [80, 78, 70],
    counterBody: [164, 134, 96],
    counterTop: [236, 232, 218],
    accent: [88, 118, 78],
  ),
];

/// Builds the declarative [Town3dShell] for [kind], [outdoorKind], and [variantSeed].
Town3dShell buildGeneric3dShell({
  required Town3dShellKind kind,
  required OutdoorKind outdoorKind,
  required int variantSeed,
  required double halfW,
  required double halfD,
  required double wallH,
  required double wallT,
}) {
  switch (kind) {
    case Town3dShellKind.home:
      final p = _homePalettes[variantSeed % _homePalettes.length];
      return Town3dShell.home(
        halfW: halfW,
        halfD: halfD,
        wallH: wallH,
        wallT: wallT,
        floorColorA: p.floorA,
        floorColorB: p.floorB,
        wallColor: p.wall,
        wallBaseColor: p.wallBase,
        capColor: p.cap,
        slabFrontColor: p.slabFront,
        slabSideColor: p.slabSide,
        slabMarginColor: p.slabMargin,
      );
    case Town3dShellKind.shop:
      final p = _shopPalettes[variantSeed % _shopPalettes.length];
      return Town3dShell.shop(
        halfW: halfW,
        halfD: halfD,
        wallH: wallH,
        wallT: wallT,
        floorColorA: p.floorA,
        floorColorB: p.floorB,
        wallColor: p.wall,
        wallBaseColor: p.wallBase,
        capColor: p.cap,
        slabFrontColor: p.slabFront,
        slabSideColor: p.slabSide,
        slabMarginColor: p.slabMargin,
      );
    case Town3dShellKind.outdoor:
      return switch (outdoorKind) {
        OutdoorKind.beach => Town3dShell.outdoor(
          halfW: halfW,
          halfD: halfD,
          wallH: 2.40,
          wallT: wallT,
          floorColorA: const [232, 210, 156],
          floorColorB: const [226, 204, 150],
          slabFrontColor: const [146, 126, 92],
          slabSideColor: const [132, 114, 82],
          slabMarginColor: const [116, 102, 74],
        ),
        OutdoorKind.park => Town3dShell.outdoor(
          halfW: halfW,
          halfD: halfD,
          wallH: 2.40,
          wallT: wallT,
          floorColorA: const [104, 168, 78],
          floorColorB: const [194, 178, 144],
          slabFrontColor: const [118, 92, 64],
          slabSideColor: const [104, 82, 56],
          slabMarginColor: const [88, 76, 54],
        ),
        OutdoorKind.fort => Town3dShell.outdoor(
          halfW: halfW,
          halfD: halfD,
          wallH: 2.40,
          wallT: wallT,
          floorColorA: const [194, 178, 148],
          floorColorB: const [178, 162, 134],
          slabFrontColor: const [134, 118, 92],
          slabSideColor: const [120, 104, 80],
          slabMarginColor: const [104, 92, 72],
        ),
        OutdoorKind.busStop => Town3dShell.outdoor(
          halfW: halfW,
          halfD: halfD,
          wallH: 2.40,
          wallT: wallT,
          floorColorA: const [208, 202, 188],
          floorColorB: const [194, 188, 174],
          slabFrontColor: const [114, 110, 104],
          slabSideColor: const [100, 96, 90],
          slabMarginColor: const [86, 84, 78],
        ),
        OutdoorKind.plaza => Town3dShell.outdoor(
          halfW: halfW,
          halfD: halfD,
          wallH: 2.40,
          wallT: wallT,
          floorColorA: const [222, 206, 172],
          floorColorB: const [206, 188, 154],
          slabFrontColor: const [128, 108, 84],
          slabSideColor: const [114, 96, 74],
          slabMarginColor: const [98, 84, 66],
        ),
      };
  }
}

/// Paints themed architecture, display ledges, doorways, and item easels for a generic 3D room.
void drawGeneric3dRoomGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dShellKind kind,
  Generic3dGeometryPlan plan,
) {
  switch (kind) {
    case Town3dShellKind.home:
      _drawHomeArchitecture(e, b, plan);
    case Town3dShellKind.shop:
      _drawShopArchitecture(e, b, plan);
    case Town3dShellKind.outdoor:
      _drawOutdoorArchitecture(e, b, plan);
  }
  _drawIslandTables(b, kind, plan);
  for (final easel in plan.easels) {
    drawGeneric3dDisplayEasel(e, b, easel);
  }
}

void _drawHomeArchitecture(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Generic3dGeometryPlan plan,
) {
  final pal = _homePalettes[plan.variantSeed % _homePalettes.length];
  _drawWovenRug(e, b, pal.rugA, pal.rugB);

  final northBlocked = plan.doorways.any(
    (d) =>
        d.direction == TownDoorwayDirection.north &&
        d.centerAlongWall.abs() < 1.35,
  );
  if (!northBlocked && e.cameraFacing(0, 1) > 0) {
    _drawNorthWindow(
      e,
      b,
      wx0: -0.68,
      wx1: 0.68,
      wy: -plan.halfD,
      z0: 1.18,
      z1: 2.15,
      frameColor: pal.wood,
    );
  }

  _drawDoorFrames(e, b, plan, pal.wood, const [186, 134, 86]);
  _drawPerimeterCounters(b, plan, pal.wood, pal.woodTop);
}

void _drawShopArchitecture(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Generic3dGeometryPlan plan,
) {
  final pal = _shopPalettes[plan.variantSeed % _shopPalettes.length];
  final northBlocked = plan.doorways.any(
    (d) =>
        d.direction == TownDoorwayDirection.north &&
        d.centerAlongWall.abs() < 1.35,
  );
  if (!northBlocked && e.cameraFacing(0, 1) > 0) {
    _drawWallHeaderSign(
      e,
      b,
      wx0: -0.92,
      wx1: 0.92,
      wy: -plan.halfD,
      z0: 1.75,
      z1: 2.32,
      frameColor: pal.cap,
      panelColor: pal.accent,
    );
  } else if (e.cameraFacing(1, 0) > 0 &&
      !plan.doorways.any(
        (d) =>
            d.direction == TownDoorwayDirection.west &&
            d.centerAlongWall.abs() < 1.35,
      )) {
    b.fastBlock(
      -plan.halfW,
      -0.86,
      1.75,
      -plan.halfW + 0.06,
      0.86,
      2.32,
      pal.cap,
      null,
      Town3dDrawLayer.backWall,
    );
    b.fastBlock(
      -plan.halfW + 0.01,
      -0.78,
      1.82,
      -plan.halfW + 0.07,
      0.78,
      2.25,
      pal.accent,
      null,
      Town3dDrawLayer.backWall,
    );
  }

  _drawDoorFrames(e, b, plan, pal.cap, pal.counterBody);
  _drawPerimeterCounters(b, plan, pal.counterBody, pal.counterTop);
}

void _drawOutdoorArchitecture(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Generic3dGeometryPlan plan,
) {
  final hw = plan.halfW, hd = plan.halfD;
  switch (plan.outdoorKind) {
    case OutdoorKind.beach:
      b.planeFace([-hw, -hd, 0.012], [hw * 2, 0.0, 0.0], [0.0, 0.78, 0.0], (
        u,
        v,
        _,
        _,
      ) {
        if (v > 0.86 && e.noise(u * 14, v * 8) > 0.42) {
          return e.rgb(236, 248, 250);
        }
        return TownRoom3dRenderer.shade(
          e,
          const [62, 162, 202],
          2.1 + v * 0.9,
          u * 6,
          v * 3,
          0.25,
        );
      });
      _drawCornerPost(b, -hw + 0.16, -hd + 0.16, 1.85);
      _drawCornerPost(b, hw - 0.16, -hd + 0.16, 1.85);
      _drawPerimeterCounters(
        b,
        plan,
        const [144, 108, 72],
        const [176, 138, 96],
      );
    case OutdoorKind.park:
      _drawParkTemplateScenery(e, b, hw, hd);
    case OutdoorKind.fort:
      if (e.cameraFacing(0, 1) > 0) {
        b.fastBlock(
          -hw - plan.wallT,
          -hd - plan.wallT,
          0.0,
          hw + plan.wallT,
          -hd,
          1.05,
          const [184, 168, 136],
        );
        for (var x = -hw; x < hw - 0.3; x += 0.85) {
          b.fastBlock(
            x,
            -hd - plan.wallT,
            1.05,
            math.min(hw, x + 0.48),
            -hd,
            1.35,
            const [198, 182, 150],
          );
        }
      }
      _drawPerimeterCounters(
        b,
        plan,
        const [168, 152, 124],
        const [198, 182, 152],
      );
    case OutdoorKind.busStop:
      b.planeFace([-hw, -hd, 0.012], [hw * 2, 0.0, 0.0], [0.0, 0.68, 0.0], (
        u,
        v,
        _,
        _,
      ) {
        if (v > 0.88) return e.rgb(232, 188, 62);
        return TownRoom3dRenderer.shade(
          e,
          const [68, 72, 82],
          2.0,
          u * 8,
          v * 3,
          0.18,
        );
      });
      _drawCornerPost(b, -hw + 0.14, -hd + 0.14, 2.32);
      _drawCornerPost(b, hw - 0.14, -hd + 0.14, 2.32);
      b.fastBlock(
        -hw + 0.06,
        -hd + 0.04,
        2.28,
        hw - 0.06,
        -hd + 0.48,
        2.36,
        const [104, 142, 166],
      );
      _drawPerimeterCounters(
        b,
        plan,
        const [154, 148, 138],
        const [188, 182, 170],
      );
    case OutdoorKind.plaza:
      _drawPerimeterCounters(
        b,
        plan,
        const [176, 158, 128],
        const [208, 190, 156],
      );
  }
}

void _drawCornerPost(Town3dCanvasBuilder b, double wx, double wy, double topZ) {
  b.fastBlock(wx - 0.06, wy - 0.06, 0.0, wx + 0.06, wy + 0.06, topZ, const [
    118,
    92,
    66,
  ]);
}

void _drawParkTemplateScenery(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double hw,
  double hd,
) {
  for (final corner in [(-hw + 0.34, -hd + 0.34), (hw - 0.34, -hd + 0.34)]) {
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      corner.$1,
      corner.$2,
      0.0,
      1.12,
      0.13,
      const [118, 78, 44],
    );
    TownRoom3dRenderer.drawFastSphere(e, corner.$1, corner.$2, 1.38, 0.42, (
      nx,
      ny,
      nz,
    ) {
      final l = 0.55 + math.max(0.0, nx * 0.25 + nz * 0.55) * 0.48;
      return e.rgb(
        (56 * l).clamp(0, 255),
        (144 * l).clamp(0, 255),
        (60 * l).clamp(0, 255),
      );
    });
  }
  // Subtle perimeter bushes and wood park benches (never beige counter slabs).
  for (final bx in [-1.85, 1.85]) {
    b.fastBlock(bx - 0.38, -0.30, 0.0, bx + 0.38, 0.30, 0.34, const [
      154,
      98,
      54,
    ]);
    TownRoom3dRenderer.drawFastSphere(
      e,
      bx,
      -1.35,
      0.20,
      0.24,
      (nx, ny, nz) => e.rgb(58, 146, 62),
    );
    TownRoom3dRenderer.drawFastSphere(
      e,
      bx,
      -1.35,
      0.46,
      0.08,
      (nx, ny, nz) => e.rgb(246, 204, 62),
    );
  }
}

void _drawWovenRug(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  List<num> rugA,
  List<num> rugB,
) {
  b.planeFace([-1.25, -0.75, 0.015], [2.50, 0.0, 0.0], [0.0, 1.70, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final border = u < 0.07 || u > 0.93 || v < 0.09 || v > 0.91;
    if (border) {
      return e.rgb(rugA[0] * 0.85, rugA[1] * 0.85, rugA[2] * 0.85);
    }
    final stripe = ((u * 10).floor() + (v * 6).floor()).isEven;
    final col = stripe ? rugA : rugB;
    return TownRoom3dRenderer.shade(e, col, 2.4, u * 4, v * 4, 0.12);
  });
}

void _drawNorthWindow(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx0,
  required double wx1,
  required double wy,
  required double z0,
  required double z1,
  required List<num> frameColor,
}) {
  b.fastBlock(
    wx0 - 0.08,
    wy,
    z0 - 0.06,
    wx1 + 0.08,
    wy + 0.06,
    z1 + 0.06,
    frameColor,
    null,
    Town3dDrawLayer.backWall,
  );
  b.planeFace(
    [wx0, wy + 0.064, z0],
    [wx1 - wx0, 0.0, 0.0],
    [0.0, 0.0, z1 - z0],
    (u, v, _, _) {
      if ((u - 0.5).abs() < 0.03 || (v - 0.5).abs() < 0.04) {
        return e.rgb(frameColor[0], frameColor[1], frameColor[2]);
      }
      return e.rgb(166 + v * 36, 212 + v * 22, 238);
    },
    layerOverride: Town3dDrawLayer.backWall,
  );
}

void _drawWallHeaderSign(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx0,
  required double wx1,
  required double wy,
  required double z0,
  required double z1,
  required List<num> frameColor,
  required List<num> panelColor,
}) {
  b.fastBlock(
    wx0,
    wy,
    z0,
    wx1,
    wy + 0.06,
    z1,
    frameColor,
    null,
    Town3dDrawLayer.backWall,
  );
  b.planeFace(
    [wx0 + 0.07, wy + 0.064, z0 + 0.07],
    [wx1 - wx0 - 0.14, 0.0, 0.0],
    [0.0, 0.0, z1 - z0 - 0.14],
    (u, v, _, _) {
      final line = (v - 0.62).abs() < 0.06 || (v - 0.35).abs() < 0.05;
      if (line && u > 0.12 && u < 0.88) {
        return e.rgb(242, 232, 208);
      }
      return e.rgb(panelColor[0], panelColor[1], panelColor[2]);
    },
    layerOverride: Town3dDrawLayer.backWall,
  );
}

void _drawDoorFrames(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Generic3dGeometryPlan plan,
  List<num> frameColor,
  List<num> panelColor,
) {
  final hw = plan.halfW, hd = plan.halfD;
  for (final d in plan.doorways) {
    final c = d.centerAlongWall;
    switch (d.direction) {
      case TownDoorwayDirection.north:
        if (e.cameraFacing(0, 1) <= 0) continue;
        _drawDoorPanelX(b, c, -hd + 0.01, -hd + 0.06, frameColor, panelColor);
      case TownDoorwayDirection.south || TownDoorwayDirection.exit:
        if (e.cameraFacing(0, -1) <= 0) continue;
        _drawDoorPanelX(b, c, hd - 0.06, hd - 0.01, frameColor, panelColor);
      case TownDoorwayDirection.west:
        if (e.cameraFacing(1, 0) <= 0) continue;
        _drawDoorPanelY(b, -hw + 0.01, -hw + 0.06, c, frameColor, panelColor);
      case TownDoorwayDirection.east:
        if (e.cameraFacing(-1, 0) <= 0) continue;
        _drawDoorPanelY(b, hw - 0.06, hw - 0.01, c, frameColor, panelColor);
    }
  }
}

void _drawDoorPanelX(
  Town3dCanvasBuilder b,
  double cx,
  double y0,
  double y1,
  List<num> frameColor,
  List<num> panelColor,
) {
  b.fastBlock(cx - 0.62, y0, 0.0, cx - 0.52, y1, 2.08, frameColor);
  b.fastBlock(cx + 0.52, y0, 0.0, cx + 0.62, y1, 2.08, frameColor);
  b.fastBlock(cx - 0.62, y0, 2.00, cx + 0.62, y1, 2.12, frameColor);
  b.fastBlock(
    cx - 0.52,
    y0 + 0.01,
    0.02,
    cx + 0.52,
    y1 - 0.01,
    2.00,
    panelColor,
  );
}

void _drawDoorPanelY(
  Town3dCanvasBuilder b,
  double x0,
  double x1,
  double cy,
  List<num> frameColor,
  List<num> panelColor,
) {
  b.fastBlock(x0, cy - 0.62, 0.0, x1, cy - 0.52, 2.08, frameColor);
  b.fastBlock(x0, cy + 0.52, 0.0, x1, cy + 0.62, 2.08, frameColor);
  b.fastBlock(x0, cy - 0.62, 2.00, x1, cy + 0.62, 2.12, frameColor);
  b.fastBlock(
    x0 + 0.01,
    cy - 0.52,
    0.02,
    x1 - 0.01,
    cy + 0.52,
    2.00,
    panelColor,
  );
}

void _drawPerimeterCounters(
  Town3dCanvasBuilder b,
  Generic3dGeometryPlan plan,
  List<num> bodyColor,
  List<num> topColor,
) {
  final zTop = plan.surfaceZ;
  final zLip = math.max(0.04, zTop - 0.05);
  void slab(double x0, double y0, double x1, double y1) {
    b.fastBlock(x0, y0, 0.0, x1, y1, zLip, bodyColor);
    b.fastBlock(
      x0 - 0.02,
      y0 - 0.02,
      zLip,
      x1 + 0.02,
      y1 + 0.02,
      zTop,
      topColor,
    );
  }

  for (final s in plan.northSegments) {
    slab(s.$1, -2.70, s.$2, -2.14);
  }
  for (final s in plan.westSegments) {
    slab(-3.10, s.$1, -2.54, s.$2);
  }
  for (final s in plan.eastSegments) {
    slab(2.54, s.$1, 3.10, s.$2);
  }
  for (final s in plan.southFlankSegments) {
    slab(s.$1, 2.14, s.$2, 2.70);
  }
}

void _drawIslandTables(
  Town3dCanvasBuilder b,
  Town3dShellKind kind,
  Generic3dGeometryPlan plan,
) {
  if (!plan.islandRowNorth && !plan.islandRowSouth) return;
  final (body, top) = switch (kind) {
    Town3dShellKind.home => (
      _homePalettes[plan.variantSeed % _homePalettes.length].wood,
      _homePalettes[plan.variantSeed % _homePalettes.length].woodTop,
    ),
    Town3dShellKind.shop => (
      _shopPalettes[plan.variantSeed % _shopPalettes.length].counterBody,
      _shopPalettes[plan.variantSeed % _shopPalettes.length].counterTop,
    ),
    Town3dShellKind.outdoor => (const [166, 148, 120], const [198, 180, 150]),
  };
  final zTop = plan.surfaceZ;
  final zLip = math.max(0.04, zTop - 0.05);
  void drawRow(double wy) {
    b.fastBlock(-1.50, wy - 0.16, 0.0, 1.50, wy + 0.16, zLip, body);
    b.fastBlock(-1.52, wy - 0.18, zLip, 1.52, wy + 0.18, zTop, top);
  }

  if (plan.islandRowNorth) drawRow(-0.35);
  if (plan.islandRowSouth) drawRow(0.55);
}

/// Draws a freestanding 3D wooden display easel/plaque centered at `(easel.wx, easel.wy, easel.floorZ)`
/// with pixels sampled from [TownDrawnItems.forItem] or [TownFrameArt.forItem] on both front and back faces.
void drawGeneric3dDisplayEasel(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Generic3dEaselPlacement easel,
) {
  final sprite =
      TownDrawnItems.forItem(easel.itemId) ??
      TownFrameArt.forItem(easel.itemId);
  const frameColor = [122, 82, 48];
  const baseColor = [88, 58, 34];
  final cx = easel.wx, cy = easel.wy, z0 = easel.floorZ;
  const h = 0.34;

  int samplePlaque(double u, double v) {
    if (u < 0.08 || u > 0.92 || v < 0.08 || v > 0.92) {
      return e.rgb(frameColor[0], frameColor[1], frameColor[2]);
    }
    if (u < 0.14 || u > 0.86 || v < 0.14 || v > 0.86) {
      return e.rgb(244, 236, 218);
    }
    final mx = (u - 0.14) / 0.72;
    final my = (v - 0.14) / 0.72;
    final sx = (mx * sprite.w).floor().clamp(0, sprite.w - 1);
    final sy = ((1.0 - my) * sprite.h).floor().clamp(0, sprite.h - 1);
    final px = sprite.px[sy * sprite.w + sx];
    if (((px >> 24) & 0xFF) < 128) {
      return e.rgb(244, 236, 218);
    }
    return (0xFF000000 | (px & 0x00FFFFFF)) & 0xFFFFFFFF;
  }

  if (easel.alongYAxis) {
    // Faces inward along X (West/East perimeter ledges).
    b.fastBlock(
      cx - 0.04,
      cy - 0.16,
      z0,
      cx + 0.04,
      cy + 0.16,
      z0 + h,
      frameColor,
    );
    b.fastBlock(
      cx - 0.07,
      cy - 0.14,
      z0,
      cx + 0.07,
      cy + 0.14,
      z0 + 0.032,
      baseColor,
    );
    if (e.cameraFacing(1, 0) > 0) {
      b.planeFace([cx + 0.044, cy - 0.15, z0 + 0.02], [0.0, 0.30, 0.0], [
        0.0,
        0.0,
        0.30,
      ], (u, v, _, _) => samplePlaque(u, v));
    }
    if (e.cameraFacing(-1, 0) > 0) {
      b.planeFace([cx - 0.044, cy + 0.15, z0 + 0.02], [0.0, -0.30, 0.0], [
        0.0,
        0.0,
        0.30,
      ], (u, v, _, _) => samplePlaque(u, v));
    }
  } else {
    // Faces inward along Y (North/South ledges & central island).
    b.fastBlock(
      cx - 0.16,
      cy - 0.04,
      z0,
      cx + 0.16,
      cy + 0.04,
      z0 + h,
      frameColor,
    );
    b.fastBlock(
      cx - 0.14,
      cy - 0.07,
      z0,
      cx + 0.14,
      cy + 0.07,
      z0 + 0.032,
      baseColor,
    );
    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([cx - 0.15, cy + 0.044, z0 + 0.02], [0.30, 0.0, 0.0], [
        0.0,
        0.0,
        0.30,
      ], (u, v, _, _) => samplePlaque(u, v));
    }
    if (e.cameraFacing(0, -1) > 0) {
      b.planeFace([cx + 0.15, cy - 0.044, z0 + 0.02], [-0.30, 0.0, 0.0], [
        0.0,
        0.0,
        0.30,
      ], (u, v, _, _) => samplePlaque(u, v));
    }
  }
}
