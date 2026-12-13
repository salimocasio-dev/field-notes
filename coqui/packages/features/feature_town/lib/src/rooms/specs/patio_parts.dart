import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double patioHalfW = 3.0;
const double patioHalfD = 2.6;
const double patioWallH = 2.65;
const double patioWallT = 0.18;
const double patioGardenWallH = 1.42;
const double patioTableTopZ = 0.78;
const double patioPhotoShelfTopZ = 0.64;

const double patioBallBigRadius = 0.22;
const double patioBallSmallScale = 0.52;
const ({double x, double y}) patioBallPosA = (x: -1.62, y: 0.56);
const ({double x, double y}) patioBallPosB = (x: -2.15, y: 0.42);

/// Static geometry hook for `family_house_patio`.
void drawPatioRoomGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  _drawFloor(e);
  TownRoom3dRenderer.drawSlabSides(
    e,
    b,
    halfW: patioHalfW,
    halfD: patioHalfD,
    wallT: patioWallT,
    frontColor: const [122, 86, 60],
    sideColor: const [108, 76, 52],
    marginTone: const [86, 118, 62],
  );
  _drawWallsAndBackdrop(e, b, block);
  _drawSouthDoorway(e, b, block);
  _drawPatioFeatures(e, b, block, spec, hitTargets);
}

/// Dynamic pre-actor hook for `family_house_patio` (flowers + 2 scaled balls).
void drawPatioRoomPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  final flowerState = propStates['patio_flowers'];
  final thirsty = flowerState == 'thirsty';
  final watered = flowerState == 'watered';
  _drawFlowerBlooms(e, b, thirsty: thirsty, watered: watered);

  final swapped = propStates['patio_balls_swapped'] == 'true';
  final bigPos = swapped ? patioBallPosB : patioBallPosA;
  final smallPos = swapped ? patioBallPosA : patioBallPosB;
  final bigBouncing = propStates['patio_ball_big'] == 'bouncing';
  final smallBouncing = propStates['patio_ball_small'] == 'bouncing';
  final t = (bigBouncing || smallBouncing)
      ? (e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble())
      : 0.0;
  final bigBounceZ = bigBouncing ? 0.14 + 0.12 * math.sin(t * 0.9).abs() : 0.0;
  final smallBounceZ = smallBouncing
      ? 0.12 + 0.10 * math.sin(t * 0.9).abs()
      : 0.0;

  _drawScaledPatioBall(
    e,
    cx: bigPos.x,
    cy: bigPos.y,
    zOffset: bigBounceZ,
    scale: 1.0,
  );
  _drawScaledPatioBall(
    e,
    cx: smallPos.x,
    cy: smallPos.y,
    zOffset: smallBounceZ,
    scale: patioBallSmallScale,
  );
}

void _drawScaledPatioBall(
  Town3dCanvasEngine e, {
  required double cx,
  required double cy,
  required double scale,
  double zOffset = 0.0,
}) {
  final r = patioBallBigRadius * scale;
  final cz = r + zOffset;
  e.castShadow(cx, cy, 0.0, (r * 1.1).clamp(0.10, 0.28));
  TownRoom3dRenderer.drawFastSphere(e, cx, cy, cz, r, (nx, ny, nz) {
    final l = (0.62 + 0.38 * (-0.45 * nx - 0.55 * ny + 0.68 * nz)).clamp(
      0.40,
      1.12,
    );
    final spec =
        (nx + 0.28) * (nx + 0.28) +
            (ny + 0.28) * (ny + 0.28) +
            (nz - 0.80) * (nz - 0.80) <
        0.05;
    if (spec) return e.rgb(255, 255, 255);
    if (nz > 0.82 || nz < -0.82) {
      return e.rgb(248 * l, 244 * l, 234 * l);
    }
    final az = math.atan2(ny, nx);
    final panel = ((az + math.pi) / (math.pi / 3.0)).floor() % 6;
    final base = switch (panel) {
      0 => const [234, 62, 54],
      2 => const [46, 144, 224],
      4 => const [250, 206, 48],
      _ => const [248, 244, 234],
    };
    return e.rgb(base[0] * l, base[1] * l, base[2] * l);
  });
}

void _drawFlowerBlooms(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required bool thirsty,
  required bool watered,
}) {
  const foliage = [
    (x: -2.42, y: -1.30, z: 0.50, r: 0.11, deep: true),
    (x: -2.18, y: -1.34, z: 0.52, r: 0.12, deep: false),
    (x: -1.96, y: -1.30, z: 0.50, r: 0.11, deep: true),
    (x: -2.36, y: -1.06, z: 0.51, r: 0.11, deep: false),
    (x: -2.14, y: -1.02, z: 0.52, r: 0.12, deep: true),
    (x: -1.94, y: -1.04, z: 0.50, r: 0.10, deep: false),
    (x: -2.18, y: -1.18, z: 0.56, r: 0.11, deep: false),
  ];
  for (final leaf in foliage) {
    final z = thirsty ? leaf.z - 0.05 : leaf.z;
    TownRoom3dRenderer.drawFastSphere(e, leaf.x, leaf.y, z, leaf.r, (
      nx,
      ny,
      nz,
    ) {
      final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
      final base = thirsty
          ? (leaf.deep ? const [86, 114, 52] : const [116, 138, 62])
          : (leaf.deep ? const [46, 126, 48] : const [66, 158, 60]);
      return e.rgb(base[0] * l, base[1] * l, base[2] * l);
    });
  }

  final stemColor = thirsty ? const [108, 128, 56] : const [62, 146, 56];
  const blooms = [
    (
      x: -2.38,
      y: -1.28,
      z: 0.80,
      petal: [246, 94, 134],
      center: [254, 218, 64],
      phase: 0.1,
    ),
    (
      x: -2.00,
      y: -1.28,
      z: 0.84,
      petal: [252, 202, 54],
      center: [236, 108, 42],
      phase: 0.4,
    ),
    (
      x: -2.24,
      y: -1.00,
      z: 0.76,
      petal: [236, 66, 78],
      center: [254, 222, 68],
      phase: 0.7,
    ),
    (
      x: -1.94,
      y: -0.98,
      z: 0.72,
      petal: [248, 128, 86],
      center: [254, 218, 64],
      phase: 0.2,
    ),
  ];
  for (final fl in blooms) {
    final headZ = thirsty ? fl.z - 0.16 : (watered ? fl.z + 0.04 : fl.z);
    final headX = thirsty ? fl.x + 0.06 : fl.x;
    final headY = thirsty ? fl.y + 0.05 : fl.y;
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      fl.x,
      fl.y,
      0.44,
      headZ - 0.02,
      0.018,
      stemColor,
    );
    final petalSpread = thirsty ? 0.052 : 0.068;
    final petalR = thirsty ? 0.038 : 0.048;
    for (var k = 0; k < 5; k++) {
      final a = fl.phase + k * (2.0 * math.pi / 5.0);
      final px = headX + math.cos(a) * petalSpread;
      final py = headY + math.sin(a) * petalSpread;
      final pz = thirsty ? headZ - 0.025 : headZ;
      TownRoom3dRenderer.drawFastSphere(e, px, py, pz, petalR, (nx, ny, nz) {
        final l = 0.72 + 0.28 * (-0.3 * nx - 0.4 * ny + 0.75 * nz);
        final r = thirsty ? (fl.petal[0] * 0.78 + 40) : fl.petal[0];
        final g = thirsty ? (fl.petal[1] * 0.72 + 34) : fl.petal[1];
        final bl = thirsty ? (fl.petal[2] * 0.70 + 30) : fl.petal[2];
        return e.rgb(r * l, g * l, bl * l);
      });
    }
    TownRoom3dRenderer.drawFastSphere(e, headX, headY, headZ + 0.022, 0.038, (
      nx,
      ny,
      nz,
    ) {
      final l = 0.78 + 0.22 * nz;
      return e.rgb(fl.center[0] * l, fl.center[1] * l, fl.center[2] * l);
    });
    if (watered) {
      TownRoom3dRenderer.drawFastSphere(
        e,
        headX + 0.04,
        headY - 0.02,
        headZ + 0.05,
        0.020,
        (_, _, _) => e.rgb(166, 232, 255),
      );
    }
  }
}

void _drawFloor(Town3dCanvasEngine e) {
  final b = Town3dCanvasBuilder(e);
  b.planeFace(
    [-patioHalfW, -patioHalfD, 0.0],
    [patioHalfW * 2, 0.0, 0.0],
    [0.0, patioHalfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -patioHalfW + u * (patioHalfW * 2);
      final wy = -patioHalfD + v * (patioHalfD * 2);

      if (wx >= -2.35 && wx <= 2.10 && wy >= -1.10 && wy <= 2.60) {
        final edge = wx < -2.27 || wx > 2.02 || wy < -1.02;
        if (edge) return e.rgb(224, 208, 178);
        const tile = 0.62;
        final tx = ((wx + 2.35) / tile).floor();
        final ty = ((wy + 1.10) / tile).floor();
        final fx = ((wx + 2.35) / tile) - tx;
        final fy = ((wy + 1.10) / tile) - ty;
        if (fx < 0.045 || fy < 0.045) {
          return e.rgb(196, 176, 146);
        }
        final alt = ((tx + ty) & 1) == 0;
        final base = alt ? const [208, 124, 88] : const [218, 140, 98];
        final n = (e.noise(wx * 3.0, wy * 3.0) - 0.5) * 14.0;
        return e.rgb(base[0] + n, base[1] + n, base[2] + n);
      }

      final n = (e.noise(wx * 4.2, wy * 4.2) - 0.5) * 20.0;
      final tuft = ((wx * 5).floor() + (wy * 5).floor()).isEven ? 5.0 : -4.0;
      return e.rgb(96 + n + tuft, 164 + n + tuft, 70 + n * 0.6);
    },
    markGround: true,
  );
}

void _drawWallsAndBackdrop(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
) {
  const outerW = patioHalfW + patioWallT;
  const outerD = patioHalfD + patioWallT;
  const stucco = [242, 224, 192];
  const coping = [194, 102, 68];
  const curbColor = [174, 134, 98];
  const curbH = 0.12;
  final isNight = block == TownTimeBlock.night;
  final isEvening = block == TownTimeBlock.evening;

  final northVisible = e.cameraFacing(0, 1) > 0;
  final southVisible = e.cameraFacing(0, -1) > 0;
  final westVisible = e.cameraFacing(1, 0) > 0;
  final eastVisible = e.cameraFacing(-1, 0) > 0;

  int paintSkyAndHills(double t, double v) {
    final hill =
        0.24 + 0.12 * math.sin(t * 4.2 + 0.5) + 0.06 * math.cos(t * 9.6);
    if (v < hill) {
      final ridge = v > hill - 0.06;
      if (isNight) return e.rgb(24, 44, 46);
      return ridge ? e.rgb(74, 138, 72) : e.rgb(54, 114, 58);
    }
    if (isNight) {
      final star = e.hash((t * 48).truncate(), (v * 24).truncate()) > 0.965;
      return star ? e.rgb(246, 240, 210) : e.rgb(24, 38, 72);
    }
    var cloud = 0.0;
    for (final c in const [
      (ct: -0.58, cv: 0.66, rt: 0.16, rv: 0.11),
      (ct: -0.45, cv: 0.70, rt: 0.12, rv: 0.09),
      (ct: 0.24, cv: 0.68, rt: 0.15, rv: 0.10),
      (ct: 0.36, cv: 0.72, rt: 0.11, rv: 0.08),
      (ct: 1.42, cv: 0.65, rt: 0.16, rv: 0.10),
    ]) {
      final dt = (t - c.ct) / c.rt;
      final dv = (v - c.cv) / c.rv;
      final d2 = dt * dt + dv * dv;
      if (d2 < 1.0) {
        cloud = math.max(cloud, (1.0 - d2) * 0.55);
      }
    }
    final baseR = isEvening ? e.lerp(226, 118, v) : e.lerp(178, 108, v);
    final baseG = isEvening ? e.lerp(138, 92, v) : e.lerp(228, 194, v);
    final baseB = isEvening ? e.lerp(116, 148, v) : e.lerp(248, 242, v);
    final cloudR = isEvening ? 248.0 : 250.0;
    final cloudG = isEvening ? 216.0 : 252.0;
    final cloudB = isEvening ? 196.0 : 254.0;
    return e.rgb(
      e.lerp(baseR, cloudR, cloud),
      e.lerp(baseG, cloudG, cloud),
      e.lerp(baseB, cloudB, cloud),
    );
  }

  if (northVisible) {
    b.planeFace(
      [-patioHalfW - 0.14, -patioHalfD - 0.14, 1.48],
      [patioHalfW * 2 + 0.28, 0.0, 0.0],
      [0.0, 0.0, patioWallH - 1.48],
      (u, v, _, _) => paintSkyAndHills(u, v),
    );
    b.planeFace(
      [-patioHalfW, -patioHalfD, 0.0],
      [patioHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, patioGardenWallH],
      (u, v, _, _) {
        final wx = -patioHalfW + u * (patioHalfW * 2);
        final z = v * patioGardenWallH;
        if (z < 0.16) {
          return TownRoom3dRenderer.shade(
            e,
            const [206, 194, 174],
            2.4,
            wx,
            z,
            0.06,
          );
        }
        return TownRoom3dRenderer.shade(e, stucco, 2.5, wx, z, 0.10);
      },
    );
    b.fastBlock(
      -outerW,
      -outerD,
      patioGardenWallH,
      outerW,
      -patioHalfD + 0.02,
      1.52,
      coping,
    );
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, outerW, -patioHalfD, curbH, curbColor);
  }

  if (westVisible) {
    b.planeFace(
      [-patioHalfW - 0.14, -patioHalfD - 0.14, 1.48],
      [0.0, patioHalfD * 2 + 0.14, 0.0],
      [0.0, 0.0, patioWallH - 1.48],
      (u, v, _, _) => paintSkyAndHills(-u, v),
    );
    b.planeFace(
      [-patioHalfW, -patioHalfD, 0.0],
      [0.0, patioHalfD * 2, 0.0],
      [0.0, 0.0, patioGardenWallH],
      (u, v, _, _) =>
          TownRoom3dRenderer.shade(e, stucco, 2.3, u * 4, v * 2, 0.10),
    );
    b.fastBlock(
      -outerW,
      -outerD,
      patioGardenWallH,
      -patioHalfW + 0.02,
      outerD,
      1.52,
      coping,
    );
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, -patioHalfW, outerD, curbH, curbColor);
  }

  if (eastVisible) {
    b.planeFace(
      [patioHalfW + 0.14, -patioHalfD - 0.14, 1.48],
      [0.0, patioHalfD * 2 + 0.14, 0.0],
      [0.0, 0.0, patioWallH - 1.48],
      (u, v, _, _) => paintSkyAndHills(1.0 + u, v),
    );
    b.planeFace(
      [patioHalfW, -patioHalfD, 0.0],
      [0.0, patioHalfD * 2, 0.0],
      [0.0, 0.0, patioGardenWallH],
      (u, v, _, _) =>
          TownRoom3dRenderer.shade(e, stucco, 2.2, u * 4, v * 2, 0.10),
    );
    b.fastBlock(
      patioHalfW - 0.02,
      -outerD,
      patioGardenWallH,
      outerW,
      outerD,
      1.52,
      coping,
    );
  } else {
    b.fastBlock(patioHalfW, -outerD, 0.0, outerW, outerD, curbH, curbColor);
  }

  if (southVisible) {
    b.planeFace(
      [-patioHalfW - 0.14, patioHalfD, 0.0],
      [patioHalfW * 2 + 0.28, 0.0, 0.0],
      [0.0, 0.0, patioWallH],
      (u, v, _, _) {
        final wx = -patioHalfW - 0.14 + u * (patioHalfW * 2 + 0.28);
        final z = v * patioWallH;
        if (wx >= -0.72 && wx <= 0.72 && z <= 2.18) return 0;
        if (z <= 0.82) {
          return TownRoom3dRenderer.shade(
            e,
            const [242, 232, 212],
            2.3,
            wx,
            z,
            0.06,
          );
        }
        if (z <= 2.36) {
          return TownRoom3dRenderer.shade(
            e,
            const [238, 186, 142],
            2.4,
            wx,
            z,
            0.08,
          );
        }
        return TownRoom3dRenderer.shade(e, coping, 2.4, wx, z, 0.10);
      },
    );
    b.planeFace([-outerW, patioHalfD, patioWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      patioWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, coping, 2.9, u, v));
  } else {
    b.fastBlock(-outerW, patioHalfD, 0.0, -0.72, outerD, curbH, curbColor);
    b.fastBlock(0.72, patioHalfD, 0.0, outerW, outerD, curbH, curbColor);
  }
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
    final floorRgb = isNight ? const [54, 46, 56] : const [198, 152, 106];
    final wallRgb = isNight ? const [48, 52, 74] : const [234, 218, 184];
    b.planeFace(
      [-0.72, patioHalfD + 0.14, 0.0],
      [1.44, 0.0, 0.0],
      [0.0, 0.0, 2.18],
      (u, v, _, _) {
        if (v < 0.18) {
          return e.rgb(floorRgb[0], floorRgb[1], floorRgb[2]);
        }
        final grad = 0.94 + 0.08 * v;
        return e.rgb(wallRgb[0] * grad, wallRgb[1] * grad, wallRgb[2] * grad);
      },
    );
    const cream = [242, 234, 218];
    b.fastBlock(
      -0.78,
      patioHalfD - 0.04,
      0.0,
      -0.68,
      patioHalfD + 0.16,
      2.22,
      cream,
    );
    b.fastBlock(
      0.68,
      patioHalfD - 0.04,
      0.0,
      0.78,
      patioHalfD + 0.16,
      2.22,
      cream,
    );
    b.fastBlock(
      -0.78,
      patioHalfD - 0.04,
      2.14,
      0.78,
      patioHalfD + 0.16,
      2.24,
      cream,
    );
  }
}

void _drawPatioFeatures(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
) {
  final smallThreshold = 22.0 * (e.S / 46.0);
  final northVisible = e.cameraFacing(0, 1) > 0;

  _drawTropicalTree(
    e,
    b,
    out,
    spec.floorSpace.toLayout(1.20, -1.15),
    smallThreshold,
  );
  _drawSunAndPedestal(
    e,
    b,
    block,
    northVisible,
    out,
    spec.floorSpace.toLayout(0.62, -1.45),
    smallThreshold,
  );

  // Planter box (flower stems/blooms are drawn in PreActors so they respond to thirsty/watered).
  b.fastBlock(-2.62, -1.52, 0.0, -1.74, -0.84, 0.38, const [184, 98, 66]);
  b.fastBlock(-2.56, -1.46, 0.38, -1.80, -0.90, 0.44, const [84, 58, 40]);
  b.shadowBox(-2.62, -1.52, -1.74, -0.84, 0.44, 0.20);
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_patio_flower',
      touchAreaId: 'ta_fh_patio_flower',
      itemId: 'item_flower',
      box: e.projectBox(
        const (x: -2.64, y: -1.54, z: 0.0),
        const (x: -1.72, y: -0.82, z: 0.94),
      ),
      worldCenter: const (x: -2.18, y: -1.18, z: 0.44),
      standPoint: spec.floorSpace.toLayout(-1.32, -1.08),
      smallThreshold: smallThreshold,
    ),
  );

  out.addAll(patioBallTargets(e.projection, spec.floorSpace, const {}));

  _drawPhotoGardenShelf(
    e,
    b,
    out,
    spec.floorSpace.toLayout(-1.24, -1.52),
    smallThreshold,
  );
  _drawPatioTable(e, b);
}

void _drawTropicalTree(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  List<Town3dHitTarget> out,
  TownPoint standPoint,
  double smallThreshold,
) {
  const trunk = [126, 84, 52];
  const trunkSegments = [
    (x: 2.15, y: -1.85, z0: 0.0, z1: 0.55, r: 0.17),
    (x: 2.13, y: -1.83, z0: 0.50, z1: 1.02, r: 0.14),
    (x: 2.15, y: -1.85, z0: 0.96, z1: 1.44, r: 0.11),
    (x: 2.17, y: -1.87, z0: 1.38, z1: 1.78, r: 0.085),
  ];
  for (final s in trunkSegments) {
    TownRoom3dRenderer.drawFastDrum(e, b, s.x, s.y, s.z0, s.z1, s.r, trunk);
  }
  e.castShadow(2.15, -1.85, 0.0, 0.92);

  const clusters = [
    (x: 2.15, y: -1.85, z: 2.16, r: 0.50, shade: 1),
    (x: 1.74, y: -1.72, z: 1.88, r: 0.40, shade: 0),
    (x: 2.52, y: -1.74, z: 1.92, r: 0.40, shade: 1),
    (x: 2.02, y: -2.24, z: 1.94, r: 0.38, shade: 0),
    (x: 2.28, y: -1.50, z: 1.90, r: 0.38, shade: 1),
    (x: 2.16, y: -1.86, z: 2.44, r: 0.34, shade: 2),
    (x: 1.86, y: -1.96, z: 2.26, r: 0.28, shade: 2),
    (x: 2.44, y: -1.98, z: 2.24, r: 0.28, shade: 1),
    (x: 1.96, y: -1.52, z: 2.12, r: 0.26, shade: 2),
  ];
  for (final c in clusters) {
    TownRoom3dRenderer.drawFastSphere(e, c.x, c.y, c.z, c.r, (nx, ny, nz) {
      final l = (0.55 + 0.45 * (-0.45 * nx - 0.55 * ny + 0.68 * nz)).clamp(
        0.35,
        1.12,
      );
      final base = switch (c.shade) {
        0 => const [46, 118, 52],
        1 => const [68, 154, 66],
        _ => const [84, 174, 72],
      };
      return e.rgb(base[0] * l, base[1] * l, base[2] * l);
    });
  }
  for (final m in const [
    (x: 1.72, y: -1.42, z: 1.74),
    (x: 2.46, y: -1.24, z: 1.76),
    (x: 2.74, y: -1.66, z: 1.78),
    (x: 2.26, y: -2.48, z: 1.82),
    (x: 2.60, y: -2.14, z: 2.02),
  ]) {
    TownRoom3dRenderer.drawFastSphere(e, m.x, m.y, m.z, 0.088, (nx, ny, nz) {
      final l = 0.72 + 0.28 * (-0.35 * nx - 0.45 * ny + 0.75 * nz);
      final blush = (nx + ny) < 0 ? 0.0 : 1.0;
      return e.rgb(
        e.lerp(252, 240, blush) * l,
        e.lerp(186, 126, blush) * l,
        e.lerp(48, 38, blush) * l,
      );
    });
  }

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_patio_tree',
      touchAreaId: 'ta_fh_patio_tree',
      itemId: 'item_tree',
      box: e.projectBox(
        const (x: 1.55, y: -2.42, z: 0.0),
        const (x: 2.75, y: -1.28, z: 2.55),
      ),
      worldCenter: const (x: 2.15, y: -1.85, z: 1.15),
      standPoint: standPoint,
      smallThreshold: smallThreshold,
    ),
  );
}

void _drawSunAndPedestal(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
  bool northVisible,
  List<Town3dHitTarget> out,
  TownPoint standPoint,
  double smallThreshold,
) {
  const stone = [212, 198, 174];
  const stoneDark = [178, 164, 142];
  b.fastBlock(0.42, -2.46, 0.0, 0.82, -2.06, 0.14, stoneDark);
  b.fastBlock(0.48, -2.40, 0.14, 0.76, -2.12, 0.72, stone);
  b.fastBlock(0.40, -2.48, 0.72, 0.84, -2.04, 0.80, stoneDark);
  b.shadowBox(0.40, -2.48, 0.84, -2.04, 0.80, 0.18);

  TownRoom3dRenderer.drawFastSphere(e, 0.62, -2.26, 1.04, 0.21, (nx, ny, nz) {
    final l = 0.75 + 0.25 * (-0.35 * nx - 0.45 * ny + 0.7 * nz);
    final ang = math.atan2(ny, nx);
    final ray =
        ((ang * 8.0 / math.pi).round() & 1) == 0 && (nx * nx + ny * ny) > 0.48;
    if (ray) return e.rgb(246 * l, 156 * l, 46 * l);
    return e.rgb(252 * l, 214 * l, 72 * l);
  });

  if (northVisible && block != TownTimeBlock.night) {
    TownRoom3dRenderer.drawFastSphere(e, 0.62, -2.62, 2.28, 0.27, (nx, ny, nz) {
      final r2 = nx * nx + ny * ny;
      if (r2 > 0.68) {
        final ang = math.atan2(ny, nx);
        final ray = math.sin(ang * 10.0) > 0.15;
        if (!ray) return 0;
        return e.rgb(255, 224, 118);
      }
      return e.rgb(255, 236, 108);
    });
  }

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_patio_sun',
      touchAreaId: 'ta_fh_patio_sun',
      itemId: 'item_sun',
      box: northVisible
          ? e.projectBox(
              const (x: 0.34, y: -2.68, z: 2.00),
              const (x: 0.90, y: -2.52, z: 2.56),
            )
          : e.projectBox(
              const (x: 0.38, y: -2.44, z: 0.72),
              const (x: 0.86, y: -2.08, z: 1.26),
            ),
      worldCenter: northVisible
          ? const (x: 0.62, y: -2.60, z: 2.28)
          : const (x: 0.62, y: -2.26, z: 1.04),
      standPoint: standPoint,
      smallThreshold: smallThreshold,
    ),
  );
}

void _drawPhotoGardenShelf(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  List<Town3dHitTarget> out,
  TownPoint standPoint,
  double smallThreshold,
) {
  const legWood = [122, 82, 48];
  const topWood = [174, 124, 78];
  for (final lx in const [-2.08, -0.44]) {
    for (final ly in const [-2.40, -2.22]) {
      b.fastBlock(
        lx - 0.035,
        ly - 0.035,
        0.0,
        lx + 0.035,
        ly + 0.035,
        patioPhotoShelfTopZ - 0.06,
        legWood,
      );
    }
  }
  b.fastBlock(
    -2.16,
    -2.44,
    patioPhotoShelfTopZ - 0.06,
    -0.36,
    -2.18,
    patioPhotoShelfTopZ,
    topWood,
  );
  b.shadowBox(-2.16, -2.44, -0.36, -2.18, patioPhotoShelfTopZ, 0.20);

  const photos = [
    (id: 'ta_fh_patio_boy', item: 'item_boy', wx: -1.88),
    (id: 'ta_fh_patio_girl', item: 'item_girl', wx: -1.24),
    (id: 'ta_fh_patio_friend', item: 'item_friend', wx: -0.60),
  ];
  for (final p in photos) {
    TownRoom3dRenderer.drawFramedPortrait(
      e,
      b,
      itemId: p.item,
      cx: p.wx,
      cy: -2.30,
      z0: patioPhotoShelfTopZ,
      width: 0.40,
      height: 0.48,
      depth: 0.06,
      freestanding: true,
    );
    out.add(
      Town3dHitTarget(
        id: p.id,
        touchAreaId: p.id,
        itemId: p.item,
        box: e.projectBox(
          (x: p.wx - 0.20, y: -2.40, z: patioPhotoShelfTopZ),
          (x: p.wx + 0.20, y: -2.20, z: patioPhotoShelfTopZ + 0.48),
        ),
        worldCenter: (x: p.wx, y: -2.30, z: patioPhotoShelfTopZ + 0.24),
        standPoint: standPoint,
        smallThreshold: smallThreshold,
      ),
    );
  }
}

void _drawPatioTable(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const legOak = [132, 86, 50];
  const topOak = [184, 130, 82];
  const topSurf = [202, 148, 96];

  for (final lx in const [1.06 - 0.28, 1.06 + 0.28]) {
    for (final ly in const [-0.04 - 0.28, -0.04 + 0.28]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        lx,
        ly,
        0.0,
        patioTableTopZ - 0.06,
        0.045,
        legOak,
      );
    }
  }
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.06,
    -0.04,
    patioTableTopZ - 0.12,
    patioTableTopZ - 0.05,
    0.46,
    legOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.06,
    -0.04,
    patioTableTopZ - 0.05,
    patioTableTopZ,
    0.56,
    topOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.06,
    -0.04,
    patioTableTopZ - 0.015,
    patioTableTopZ,
    0.52,
    topSurf,
  );
  b.shadowBox(0.54, -0.56, 1.58, 0.48, patioTableTopZ, 0.22);
}

/// Rendering, movement, facing and picking use identical ball geometry.
List<Town3dHitTarget> patioBallTargets(
  Town3dProjection p,
  Town3dFloorSpace floor,
  Map<String, String> states,
) {
  final swapped = states['patio_balls_swapped'] == 'true';
  Town3dHitTarget ball(bool big) {
    final atA = big != swapped;
    final pos = atA ? patioBallPosA : patioBallPosB;
    final radius = patioBallBigRadius * (big ? 1 : patioBallSmallScale);
    final moving =
        states[big ? 'patio_ball_big' : 'patio_ball_small'] == 'bouncing';
    final z = moving ? (big ? 0.14 : 0.12) : 0.0;
    final r = radius + .08;
    final key = big ? 'ta_fh_patio_ball' : 'ta_fh_patio_ball_small';
    return Town3dHitTarget(
      id: key,
      touchAreaId: key,
      itemId: big ? 'item_ball' : 'item_ball_small',
      box: p.projectBox(
        (x: pos.x - r, y: pos.y - r, z: z - .08),
        (x: pos.x + r, y: pos.y + r, z: z + 2 * radius + .08),
      ),
      worldCenter: (x: pos.x, y: pos.y, z: z + radius),
      standPoint: atA ? floor.toLayout(-.68, .56) : floor.toLayout(-2.18, -.48),
      smallThreshold: 22.0 * (p.S / 46.0),
    );
  }

  return [ball(true), ball(false)];
}
