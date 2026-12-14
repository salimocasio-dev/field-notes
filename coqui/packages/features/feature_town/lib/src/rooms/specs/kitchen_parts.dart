import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double kitchenHalfW = 3.0;
const double kitchenHalfD = 2.6;
const double kitchenWallH = 2.75;
const double kitchenWallT = 0.18;

/// Stove burner surface height in meters (also exported by `kitchen.dart`).
const double kitchenStoveTopZ = 0.96;

/// Dining tabletop surface height in meters (also exported by `kitchen.dart`).
const double kitchenTableTopZ = 0.86;

/// Static geometry hook for `family_house_kitchen`.
void drawKitchenRoomGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  _drawFloor(e, b);
  TownRoom3dRenderer.drawSlabSides(
    e,
    b,
    halfW: kitchenHalfW,
    halfD: kitchenHalfD,
    wallT: kitchenWallT,
  );
  _drawWalls(e, b, block);
  _drawSouthDoorway(e, b, block);
  _drawCountersAndShelves(e, b);
  _drawAppliancesAndFurniture(e, b, spec, hitTargets);
}

/// Number of guineos on the kitchen dining table (`0..4`), falling back to the
/// legacy `kitchen_guineo` flag (`2` when unset or `'on_table'`, `0` otherwise).
int kitchenGuineoBunchCount(Map<String, String> propStates) {
  final rawBunch = propStates['kitchen_guineo_bunch'];
  if (rawBunch != null) {
    final parsed = int.tryParse(rawBunch);
    if (parsed != null) return parsed.clamp(0, 4);
  }
  final guineo = propStates['kitchen_guineo'];
  return (guineo == null || guineo == 'on_table') ? 2 : 0;
}

/// Whether the dining-table guineo should currently be rendered and clickable.
bool isKitchenGuineoVisible(Map<String, String> propStates) =>
    kitchenGuineoBunchCount(propStates) > 0;

/// Dynamic pre-actor hook for `family_house_kitchen` (dirty dishes & guineo).
void drawKitchenRoomPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('need_messy_home')) {
    _drawDirtyDishes(e, b);
  }
  final bunchCount = kitchenGuineoBunchCount(propStates);
  if (bunchCount > 0) {
    _drawTableGuineo(e, b, count: bunchCount);
  }
}

/// Dynamic post-actor hook for `family_house_kitchen` (pot steam).
void drawKitchenRoomPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  final potRect = bake.touchRects['ta_fh_kitchen_pot'];
  if (potRect != null) {
    final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
    b.drawSteam(potRect.x + potRect.w * 0.5, potRect.y + 6.0, t, scale: 3.0);
  }
}

void _drawDirtyDishes(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  // Stacked bowls/plates on right counter next to sink.
  TownRoom3dRenderer.drawFastDrum(e, b, 0.96, -2.16, 0.92, 0.97, 0.16, const [
    232,
    224,
    210,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.94, -2.18, 0.97, 1.03, 0.14, const [
    214,
    204,
    188,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.98, -2.14, 1.03, 1.11, 0.11, const [
    188,
    174,
    154,
  ]);
}

void _drawTableGuineo(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  int count = 2,
}) {
  if (count <= 0) return;
  final n = count.clamp(1, 4);
  const yellow = [246, 214, 62];
  const warmYellow = [232, 190, 44];
  const stem = [108, 78, 42];
  final minY = 0.67 - (n - 1) * 0.045 - 0.07;
  final maxY = 0.67 + (n - 1) * 0.045 + 0.07;
  b.shadowBox(1.06, minY, 1.30, maxY, kitchenTableTopZ + 0.02, 0.12);
  for (var i = 0; i < n; i++) {
    final cy = 0.67 + (i - (n - 1) * 0.5) * 0.09;
    b.fastBlock(
      1.10,
      cy - 0.035,
      kitchenTableTopZ,
      1.26,
      cy + 0.035,
      kitchenTableTopZ + 0.06,
      yellow,
    );
    b.fastBlock(
      1.14,
      cy - 0.025,
      kitchenTableTopZ + 0.03,
      1.28,
      cy + 0.025,
      kitchenTableTopZ + 0.09,
      warmYellow,
    );
    b.fastBlock(
      1.24,
      cy - 0.025,
      kitchenTableTopZ + 0.06,
      1.30,
      cy + 0.02,
      kitchenTableTopZ + 0.11,
      stem,
    );
    b.fastBlock(
      1.08,
      cy - 0.02,
      kitchenTableTopZ,
      1.12,
      cy + 0.03,
      kitchenTableTopZ + 0.04,
      stem,
    );
  }
}

void _drawFloor(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  b.planeFace(
    [-kitchenHalfW, -kitchenHalfD, 0.0],
    [kitchenHalfW * 2, 0.0, 0.0],
    [0.0, kitchenHalfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -kitchenHalfW + u * (kitchenHalfW * 2);
      final wy = -kitchenHalfD + v * (kitchenHalfD * 2);
      const tile = 0.75;
      final tx = ((wx + kitchenHalfW) / tile).floor();
      final ty = ((wy + kitchenHalfD) / tile).floor();
      final fx = ((wx + kitchenHalfW) / tile) - tx;
      final fy = ((wy + kitchenHalfD) / tile) - ty;
      if (fx < 0.035 || fy < 0.035) {
        return e.rgb(156, 126, 102);
      }
      final isTerracotta = ((tx + ty) & 1) == 0;
      final base = isTerracotta ? const [214, 128, 92] : const [244, 230, 196];
      final n = (e.noise(wx * 2.5, wy * 2.5) - 0.5) * 14.0;
      return e.rgb(base[0] + n, base[1] + n, base[2] + n);
    },
    markGround: true,
  );
}

int _wallSurfaceColor(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double along,
  double z,
  double shadeBias,
) {
  if (z <= 0.16) {
    return TownRoom3dRenderer.shade(
      e,
      const [236, 232, 214],
      2.5 + shadeBias,
      along,
      z,
      0.08,
    );
  }
  if (z <= 1.18) {
    const tileSize = 0.24;
    final gx = (along / tileSize) - (along / tileSize).floor();
    final gz = ((z - 0.16) / tileSize) - ((z - 0.16) / tileSize).floor();
    if (gx < 0.06 || gz < 0.06) {
      return e.rgb(188, 212, 224);
    }
    return TownRoom3dRenderer.shade(
      e,
      const [150, 196, 222],
      2.7 + shadeBias,
      along,
      z,
      0.10,
    );
  }
  if (z <= 2.62) {
    return TownRoom3dRenderer.shade(
      e,
      const [244, 232, 200],
      2.50 + shadeBias,
      along,
      z,
      0.08,
    );
  }
  return TownRoom3dRenderer.shade(
    e,
    const [180, 134, 88],
    2.4 + shadeBias,
    along,
    z,
    0.08,
  );
}

void _drawWalls(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
) {
  const outerW = kitchenHalfW + kitchenWallT;
  const outerD = kitchenHalfD + kitchenWallT;
  const capColor = [164, 126, 94];
  const curbH = 0.10;

  final northVisible = e.cameraFacing(0, 1) > 0;
  final southVisible = e.cameraFacing(0, -1) > 0;
  final westVisible = e.cameraFacing(1, 0) > 0;
  final eastVisible = e.cameraFacing(-1, 0) > 0;

  if (northVisible) {
    b.planeFace(
      [-kitchenHalfW, -kitchenHalfD, 0.0],
      [kitchenHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, kitchenWallH],
      (u, v, _, _) {
        final wx = -kitchenHalfW + u * (kitchenHalfW * 2);
        final z = v * kitchenWallH;
        if (wx >= 0.18 && wx <= 1.52 && z >= 1.18 && z <= 2.34) return 0;
        return _wallSurfaceColor(e, b, wx, z, 0.05);
      },
      layerOverride: Town3dDrawLayer.backWall,
    );
    b.planeFace([-outerW, -outerD, kitchenWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      kitchenWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
    _drawNorthWindow(e, b, block);
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, outerW, -kitchenHalfD, curbH, capColor);
  }

  if (southVisible) {
    b.planeFace(
      [-kitchenHalfW, kitchenHalfD, 0.0],
      [kitchenHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, kitchenWallH],
      (u, v, _, _) {
        final wx = -kitchenHalfW + u * (kitchenHalfW * 2);
        final z = v * kitchenWallH;
        if (wx >= -0.72 && wx <= 0.72 && z <= 2.12) return 0;
        return _wallSurfaceColor(e, b, wx, z, -0.10);
      },
      layerOverride: Town3dDrawLayer.backWall,
    );
    b.planeFace([-outerW, kitchenHalfD, kitchenWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      kitchenWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
  } else {
    b.fastBlock(-outerW, kitchenHalfD, 0.0, -0.72, outerD, curbH, capColor);
    b.fastBlock(0.72, kitchenHalfD, 0.0, outerW, outerD, curbH, capColor);
  }

  if (westVisible) {
    b.planeFace(
      [-kitchenHalfW, -kitchenHalfD, 0.0],
      [0.0, kitchenHalfD * 2, 0.0],
      [0.0, 0.0, kitchenWallH],
      (u, v, _, _) {
        final wy = -kitchenHalfD + u * (kitchenHalfD * 2);
        final z = v * kitchenWallH;
        return _wallSurfaceColor(e, b, wy, z, -0.25);
      },
      layerOverride: Town3dDrawLayer.backWall,
    );
    b.planeFace([-outerW, -outerD, kitchenWallH], [kitchenWallT, 0.0, 0.0], [
      0.0,
      outerD * 2,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, -kitchenHalfW, outerD, curbH, capColor);
  }

  if (eastVisible) {
    b.planeFace(
      [kitchenHalfW, -kitchenHalfD, 0.0],
      [0.0, kitchenHalfD * 2, 0.0],
      [0.0, 0.0, kitchenWallH],
      (u, v, _, _) {
        final wy = -kitchenHalfD + u * (kitchenHalfD * 2);
        final z = v * kitchenWallH;
        return _wallSurfaceColor(e, b, wy, z, -0.30);
      },
      layerOverride: Town3dDrawLayer.backWall,
    );
    b.planeFace(
      [kitchenHalfW, -outerD, kitchenWallH],
      [kitchenWallT, 0.0, 0.0],
      [0.0, outerD * 2, 0.0],
      (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v),
    );
  } else {
    b.fastBlock(kitchenHalfW, -outerD, 0.0, outerW, outerD, curbH, capColor);
  }
}

void _drawNorthWindow(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
) {
  const wx0 = 0.18;
  const wx1 = 1.52;
  const wz0 = 1.18;
  const wz1 = 2.34;
  const wyGlass = -kitchenHalfD - 0.12;
  final isNight = block == TownTimeBlock.night;
  final isEvening = block == TownTimeBlock.evening;

  b.planeFace(
    [wx0, wyGlass, wz0],
    [wx1 - wx0, 0.0, 0.0],
    [0.0, 0.0, wz1 - wz0],
    (u, v, _, _) {
      if (isNight) {
        final star = e.hash((u * 40).truncate(), (v * 32).truncate()) > 0.96;
        return star ? e.rgb(245, 240, 210) : e.rgb(24, 38, 72);
      }
      if (isEvening) {
        return e.rgb(
          e.lerp(186, 86, v),
          e.lerp(116, 78, v),
          e.lerp(132, 138, v),
        );
      }
      final leafLine =
          0.24 + 0.10 * math.sin(u * 9.0) + 0.06 * math.cos(u * 17);
      if (v < leafLine) {
        return TownRoom3dRenderer.shade(
          e,
          const [72, 134, 68],
          2.6,
          u * 4,
          v * 4,
          0.4,
        );
      }
      return e.rgb(
        e.lerp(184, 118, v),
        e.lerp(232, 198, v),
        e.lerp(248, 238, v),
      );
    },
  );

  const frameC = [238, 230, 212];
  b.fastBlock(
    wx0 - 0.05,
    -kitchenHalfD - 0.08,
    wz0 - 0.05,
    wx1 + 0.05,
    -kitchenHalfD + 0.02,
    wz0 + 0.04,
    frameC,
  );
  b.fastBlock(
    wx0 - 0.05,
    -kitchenHalfD - 0.08,
    wz1 - 0.03,
    wx1 + 0.05,
    -kitchenHalfD + 0.02,
    wz1 + 0.05,
    frameC,
  );
  b.fastBlock(
    wx0 - 0.05,
    -kitchenHalfD - 0.08,
    wz0,
    wx0 + 0.04,
    -kitchenHalfD + 0.02,
    wz1,
    frameC,
  );
  b.fastBlock(
    wx1 - 0.04,
    -kitchenHalfD - 0.08,
    wz0,
    wx1 + 0.05,
    -kitchenHalfD + 0.02,
    wz1,
    frameC,
  );
  final cx = (wx0 + wx1) * 0.5;
  final cz = (wz0 + wz1) * 0.5;
  b.fastBlock(
    cx - 0.025,
    -kitchenHalfD - 0.08,
    wz0,
    cx + 0.025,
    -kitchenHalfD - 0.02,
    wz1,
    frameC,
  );
  b.fastBlock(
    wx0,
    -kitchenHalfD - 0.08,
    cz - 0.025,
    wx1,
    -kitchenHalfD - 0.02,
    cz + 0.025,
    frameC,
  );
}

void _drawSouthDoorway(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
) {
  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -0.72,
    y0: 2.24,
    x1: 0.72,
    y1: 2.60,
  );

  if (e.cameraFacing(0, -1) > 0) {
    final isNight = block == TownTimeBlock.night;
    final floorRgb = isNight ? const [54, 46, 56] : const [176, 132, 88];
    final wallRgb = isNight ? const [48, 52, 74] : const [184, 156, 122];
    b.planeFace(
      [-0.72, kitchenHalfD + 0.14, 0.0],
      [1.44, 0.0, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        if (v < 0.18) {
          return e.rgb(floorRgb[0], floorRgb[1], floorRgb[2]);
        }
        final grad = 0.94 + 0.08 * v;
        return e.rgb(wallRgb[0] * grad, wallRgb[1] * grad, wallRgb[2] * grad);
      },
    );
    const jamb = [148, 100, 62];
    b.fastBlock(
      -0.78,
      kitchenHalfD - 0.04,
      0.0,
      -0.68,
      kitchenHalfD + 0.16,
      2.16,
      jamb,
    );
    b.fastBlock(
      0.68,
      kitchenHalfD - 0.04,
      0.0,
      0.78,
      kitchenHalfD + 0.16,
      2.16,
      jamb,
    );
    b.fastBlock(
      -0.78,
      kitchenHalfD - 0.04,
      2.08,
      0.78,
      kitchenHalfD + 0.16,
      2.18,
      jamb,
    );
  }
}

void _drawCountersAndShelves(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const cabBody = [226, 224, 206];
  const woodTop = [196, 146, 98];

  void drawCabinetRun(double x0, double x1) {
    b.fastBlock(x0, -2.60, 0.0, x1, -1.78, 0.84, cabBody);
    b.planeFace([x0, -1.768, 0.0], [x1 - x0, 0.0, 0.0], [0.0, 0.0, 0.84], (
      u,
      v,
      _,
      _,
    ) {
      final px = x0 + u * (x1 - x0);
      final z = v * 0.84;
      if (z < 0.08) return e.rgb(104, 86, 68);
      final doorFrac = ((px - x0) / 0.55) - ((px - x0) / 0.55).floor();
      if (doorFrac < 0.04 || doorFrac > 0.96 || (z - 0.66).abs() < 0.015) {
        return e.rgb(176, 174, 158);
      }
      final panelSep = ((px - x0) % 0.55);
      if (z > 0.50 && z < 0.56 && (panelSep - 0.26).abs() < 0.05) {
        return e.rgb(142, 134, 122);
      }
      if (z > 0.70 && z < 0.76 && (panelSep - 0.26).abs() < 0.05) {
        return e.rgb(142, 134, 122);
      }
      return TownRoom3dRenderer.shade(e, cabBody, 1.5 + v * 0.4, u, v);
    });
    b.fastBlock(x0 - 0.02, -2.60, 0.84, x1 + 0.02, -1.74, 0.92, woodTop);
    b.planeFace(
      [x0 - 0.02, -2.60, 0.926],
      [x1 - x0 + 0.04, 0.0, 0.0],
      [0.0, 0.86, 0.0],
      (u, v, _, _) {
        final grain = (e.noise(u * 6.0, v * 14.0) - 0.5) * 18.0;
        return e.rgb(196 + grain, 146 + grain * 0.8, 98 + grain * 0.6);
      },
    );
    b.shadowBox(x0, -2.60, x1, -1.78, 0.92, 0.26);
  }

  drawCabinetRun(-2.05, -1.05);
  drawCabinetRun(0.05, 2.75);

  // Sink basin & chrome faucet on right counter.
  b.planeFace([0.62, -2.44, 0.932], [0.66, 0.0, 0.0], [0.0, 0.50, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final rim = u < 0.08 || u > 0.92 || v < 0.10 || v > 0.90;
    if (rim) return e.rgb(198, 206, 212);
    final deep = 0.65 + 0.25 * (1.0 - v);
    return e.rgb(130 * deep, 144 * deep, 156 * deep);
  });
  const chrome = [204, 212, 220];
  TownRoom3dRenderer.drawFastDrum(e, b, 0.95, -2.48, 0.92, 1.24, 0.04, chrome);
  b.fastBlock(0.92, -2.50, 1.22, 0.98, -2.26, 1.28, chrome);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.95, -2.28, 1.14, 1.24, 0.025, chrome);

  // Open oak wall shelves on North edge.
  const shelfWood = [176, 128, 82];
  const bracketWood = [126, 86, 52];
  b.fastBlock(-2.02, -2.58, 0.92, -1.94, -2.48, 2.06, bracketWood);
  b.fastBlock(-0.26, -2.58, 0.92, -0.18, -2.48, 2.06, bracketWood);
  for (final z0 in const [1.48, 1.98]) {
    b.fastBlock(-2.02, -2.60, z0, -0.18, -2.18, z0 + 0.08, shelfWood);
    b.fastBlock(-1.94, -2.58, z0 - 0.12, -1.86, -2.30, z0, bracketWood);
    b.fastBlock(-0.34, -2.58, z0 - 0.12, -0.26, -2.30, z0, bracketWood);
  }
}

void _drawAppliancesAndFurniture(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
) {
  final smallThreshold = 22.0 * (e.S / 46.0);
  final tableStand = spec.floorSpace.toLayout(1.18, 1.68);
  final fridgeStand = spec.floorSpace.toLayout(-1.55, -1.20);
  final shelfStand = spec.floorSpace.toLayout(-1.10, -1.35);

  _draw3dFridge(e, b, out, fridgeStand, smallThreshold);
  _draw3dStove(e, b);
  _draw3dDiningTable(e, b, out, tableStand, smallThreshold);
  _draw3dBistroChair(e, b);

  // Ceramic sugar jar.
  TownRoom3dRenderer.drawFastDrum(e, b, -0.88, -2.38, 1.56, 1.84, 0.14, const [
    242,
    232,
    212,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, -0.88, -2.38, 1.84, 1.89, 0.10, const [
    198,
    108,
    72,
  ]);
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_kitchen_sugar',
      touchAreaId: 'ta_fh_kitchen_sugar',
      itemId: 'item_sugar',
      box: e.projectBox(
        const (x: -1.02, y: -2.52, z: 1.56),
        const (x: -0.74, y: -2.24, z: 1.89),
      ),
      worldCenter: const (x: -0.88, y: -2.38, z: 1.56),
      standPoint: shelfStand,
      smallThreshold: smallThreshold,
    ),
  );

  // Ceramic salt canister.
  TownRoom3dRenderer.drawFastDrum(e, b, -0.44, -2.38, 1.56, 1.80, 0.12, const [
    136,
    188,
    218,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, -0.44, -2.38, 1.80, 1.85, 0.09, const [
    176,
    128,
    82,
  ]);
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_kitchen_salt',
      touchAreaId: 'ta_fh_kitchen_salt',
      itemId: 'item_salt',
      box: e.projectBox(
        const (x: -0.56, y: -2.50, z: 1.56),
        const (x: -0.32, y: -2.26, z: 1.85),
      ),
      worldCenter: const (x: -0.44, y: -2.38, z: 1.56),
      standPoint: shelfStand,
      smallThreshold: smallThreshold,
    ),
  );

  // Interactive guineo static hit target on dining table (drawn dynamically in PreActors).
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_kitchen_banana',
      touchAreaId: 'ta_fh_kitchen_banana',
      itemId: 'item_banana',
      box: e.projectBox(
        const (x: 1.08, y: 0.61, z: kitchenTableTopZ),
        const (x: 1.30, y: 0.74, z: kitchenTableTopZ + 0.12),
      ),
      worldCenter: const (x: 1.19, y: 0.68, z: kitchenTableTopZ + 0.06),
      standPoint: tableStand,
      smallThreshold: smallThreshold,
    ),
  );

  // North window hit target when North wall is visible.
  if (e.cameraFacing(0, 1) > 0) {
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_kitchen_kitchen',
        touchAreaId: 'ta_fh_kitchen_kitchen',
        itemId: 'item_kitchen',
        box: e.projectBox(
          const (x: 0.18, y: -kitchenHalfD - 0.12, z: 1.18),
          const (x: 1.52, y: -kitchenHalfD + 0.04, z: 2.34),
        ),
        worldCenter: const (x: 0.85, y: -kitchenHalfD, z: 1.18),
        standPoint: spec.floorSpace.toLayout(0.85, -1.35),
        smallThreshold: smallThreshold,
      ),
    );
  }
}

void _draw3dFridge(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  List<Town3dHitTarget> out,
  TownPoint standPoint,
  double smallThreshold,
) {
  const plinth = [92, 108, 104];
  const body = [178, 216, 206];
  const cap = [192, 224, 214];
  const freezerDoor = [194, 228, 218];
  const fridgeDoor = [190, 224, 214];
  const seam = [84, 102, 98];
  const handle = [220, 228, 234];

  b.fastBlock(-2.84, -1.99, 0.0, -2.00, -1.13, 0.08, plinth);
  b.fastBlock(-2.84, -1.99, 0.08, -2.02, -1.13, 1.74, body);
  b.fastBlock(-2.82, -1.97, 1.74, -2.02, -1.15, 1.82, cap);

  b.fastBlock(-2.02, -1.97, 1.22, -1.98, -1.15, 1.72, freezerDoor);
  b.fastBlock(-2.02, -1.97, 1.18, -1.98, -1.15, 1.22, seam);
  b.fastBlock(-2.02, -1.97, 0.10, -1.98, -1.15, 1.18, fridgeDoor);
  b.fastBlock(-1.98, -1.26, 1.30, -1.94, -1.20, 1.58, handle);
  b.fastBlock(-1.98, -1.26, 0.78, -1.94, -1.20, 1.10, handle);

  b.shadowBox(-2.84, -1.99, -2.00, -1.13, 1.82, 0.28);
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_kitchen_fridge',
      touchAreaId: 'ta_fh_kitchen_fridge',
      itemId: 'item_fridge',
      box: e.projectBox(
        const (x: -2.84, y: -1.99, z: 0.0),
        const (x: -2.00, y: -1.13, z: 1.82),
      ),
      worldCenter: const (x: -2.42, y: -1.56, z: 0.0),
      standPoint: standPoint,
      smallThreshold: smallThreshold,
    ),
  );
}

void _draw3dStove(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const kick = [78, 76, 74];
  const body = [234, 228, 214];
  const cooktop = [56, 58, 62];
  const backguard = [224, 218, 204];
  const silver = [216, 222, 228];
  const knob = [44, 46, 50];
  const burner = [46, 48, 52];

  b.fastBlock(-0.94, -2.58, 0.0, -0.06, -1.76, 0.08, kick);
  b.fastBlock(-0.94, -2.58, 0.08, -0.06, -1.76, 0.90, body);
  b.fastBlock(-0.94, -2.58, 0.90, -0.06, -1.76, 0.94, cooktop);
  b.fastBlock(-0.94, -2.58, 0.94, -0.06, -2.48, 1.16, backguard);

  b.planeFace([-0.82, -1.748, 0.20], [0.64, 0.0, 0.0], [0.0, 0.0, 0.70], (
    u,
    v,
    _,
    _,
  ) {
    if (v > 0.82) return e.rgb(206, 200, 188);
    if (v < 0.66) {
      final rim = u < 0.06 || u > 0.94 || v < 0.05 || v > 0.61;
      if (rim) return e.rgb(156, 152, 144);
      final sheen = (u - v).abs() < 0.08;
      return sheen ? e.rgb(62, 70, 80) : e.rgb(42, 48, 56);
    }
    return TownRoom3dRenderer.shade(e, body, 2.2, u, v, 0.04);
  });

  b.fastBlock(-0.78, -1.76, 0.68, -0.22, -1.71, 0.72, silver);
  for (final kx in const [-0.78, -0.60, -0.40, -0.22]) {
    b.fastBlock(kx - 0.025, -1.76, 0.81, kx + 0.025, -1.72, 0.87, knob);
  }

  for (final bx in const [-0.72, -0.28]) {
    for (final by in const [-2.34, -1.98]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        bx,
        by,
        0.94,
        kitchenStoveTopZ,
        0.11,
        burner,
      );
    }
  }
  b.shadowBox(-0.94, -2.58, -0.06, -1.76, 1.16, 0.26);
}

void _draw3dDiningTable(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  List<Town3dHitTarget> out,
  TownPoint standPoint,
  double smallThreshold,
) {
  const legOak = [136, 90, 52];
  const apronOak = [148, 98, 58];
  const topOak = [184, 130, 82];
  const topSurface = [198, 144, 94];

  for (final lx in const [1.18 - 0.36, 1.18 + 0.36]) {
    for (final ly in const [0.68 - 0.36, 0.68 + 0.36]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        lx,
        ly,
        0.0,
        kitchenTableTopZ - 0.08,
        0.055,
        legOak,
      );
    }
  }
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.18,
    0.68,
    kitchenTableTopZ - 0.14,
    kitchenTableTopZ - 0.06,
    0.56,
    apronOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.18,
    0.68,
    kitchenTableTopZ - 0.06,
    kitchenTableTopZ,
    0.68,
    topOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.18,
    0.68,
    kitchenTableTopZ - 0.015,
    kitchenTableTopZ,
    0.64,
    topSurface,
  );
  b.shadowBox(0.56, 0.06, 1.80, 1.30, kitchenTableTopZ, 0.24);

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_kitchen_table',
      touchAreaId: 'ta_fh_kitchen_table',
      itemId: 'item_table',
      box: e.projectBox(
        const (x: 0.50, y: 0.00, z: 0.0),
        const (x: 1.86, y: 1.36, z: kitchenTableTopZ),
      ),
      worldCenter: const (x: 1.18, y: 0.68, z: 0.0),
      standPoint: standPoint,
      smallThreshold: smallThreshold,
    ),
  );
}

void _draw3dBistroChair(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const iron = [52, 56, 64];
  const seatWood = [176, 124, 78];
  const seatBevel = [192, 138, 90];

  for (final lx in const [2.24 - 0.19, 2.24 + 0.19]) {
    for (final ly in const [0.68 - 0.19, 0.68 + 0.19]) {
      b.fastBlock(
        lx - 0.025,
        ly - 0.025,
        0.0,
        lx + 0.025,
        ly + 0.025,
        0.48,
        iron,
      );
    }
  }
  b.fastBlock(2.025, 0.49, 0.16, 2.075, 0.87, 0.20, iron);
  b.fastBlock(2.405, 0.49, 0.16, 2.455, 0.87, 0.20, iron);
  b.fastBlock(2.05, 0.465, 0.16, 2.43, 0.515, 0.20, iron);
  b.fastBlock(2.05, 0.845, 0.16, 2.43, 0.895, 0.20, iron);

  TownRoom3dRenderer.drawFastDrum(e, b, 2.24, 0.68, 0.46, 0.52, 0.26, seatWood);
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    2.24,
    0.68,
    0.50,
    0.52,
    0.23,
    seatBevel,
  );

  b.fastBlock(2.43, 0.47, 0.50, 2.49, 0.53, 0.96, iron);
  b.fastBlock(2.43, 0.83, 0.50, 2.49, 0.89, 0.96, iron);
  b.fastBlock(2.43, 0.47, 0.90, 2.49, 0.89, 0.96, iron);
  b.fastBlock(2.43, 0.47, 0.68, 2.49, 0.89, 0.73, iron);
  b.fastBlock(2.43, 0.65, 0.52, 2.49, 0.71, 0.92, iron);

  b.shadowBox(1.98, 0.42, 2.50, 0.94, 0.96, 0.18);
}
