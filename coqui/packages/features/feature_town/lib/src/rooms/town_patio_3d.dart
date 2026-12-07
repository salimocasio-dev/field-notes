import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_patio`.
final class TownPatio3dScene extends Town3dRoomScene {
  TownPatio3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 3.0;
  static const double halfD = 2.6;
  static const double wallH = 2.65;
  static const double wallT = 0.18;
  static const double gardenWallH = 1.42;
  static const double patioTableTopZ = 0.78;
  static const double photoShelfTopZ = 0.64;

  static const Town3dFloorSpace floorSpace = Town3dFloorSpace(
    minLx: 20.0,
    maxLx: 196.0,
    minLy: 196.0,
    maxLy: 364.0,
    minWx: -halfW,
    maxWx: halfW,
    minWy: -halfD,
    maxWy: halfD,
  );

  static const Map<String, TownPoint> safeSpots = {
    'spawn': (x: 108.0, y: 326.0),
    'mama_spot': (x: 68.0, y: 318.0),
    'hermana': (x: 148.0, y: 314.0),
    'spouse_f': (x: 148.0, y: 314.0),
    'spouse_m': (x: 148.0, y: 314.0),
    'coqui_mascota': (x: 78.0, y: 256.0),
  };

  @override
  String get roomId => 'family_house_patio';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-2.22, -2.52, -0.32, -2.10, 'garden_photo_shelf'),
    floorSpace.obstacleRect(0.34, -2.52, 0.90, -2.02, 'sun_pedestal'),
    floorSpace.obstacleRect(-2.84, -2.34, -2.26, -1.72, 'prop_houseplant_nw'),
    floorSpace.obstacleRect(-2.68, -1.56, -1.70, -0.80, 'flower_planter'),
    floorSpace.obstacleRect(1.58, -2.42, 2.74, -1.28, 'patio_tree'),
    floorSpace.obstacleRect(0.46, -0.62, 1.66, 0.56, 'patio_table'),
    floorSpace.obstacleRect(1.68, -0.22, 2.26, 0.44, 'prop_bistro_chair'),
    floorSpace.obstacleRect(-1.86, 0.32, -1.38, 0.80, 'patio_ball'),
    floorSpace.obstacleRect(-2.76, 1.40, -2.08, 2.06, 'prop_houseplant_sw'),
    floorSpace.obstacleRect(2.12, 0.98, 2.84, 1.96, 'prop_cleaning_corner'),
  ]);

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) => switch (doorwayId) {
    'door_to_living' => standAtWorld(0.0, 2.38),
    _ => null,
  };

  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch =>
      const (centerX: -0.25, centerY: 0.40, radiusX: 1.95, radiusY: 1.55);

  @override
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.0, wy: 0.8);

  @override
  void buildRoomGeometry(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  ) {
    _drawFloor(e);
    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: halfW,
      halfD: halfD,
      wallT: wallT,
      frontColor: const [122, 86, 60],
      sideColor: const [108, 76, 52],
      marginTone: const [86, 118, 62],
    );
    _drawWallsAndBackdrop(e, b, block);
    _drawSouthDoorway(e, b, block, hitTargets);
    _drawPatioFeaturesAndProps(e, b, corner, block, hitTargets);
  }

  void _drawFloor(PpEngine e) {
    final b = PpBuild(e);
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);

        // Sunlit terracotta patio flagstones: wx in [-2.35, 2.10], wy in [-1.10, 2.60]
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

        // Lush sunlit tropical grass lawn
        final n = (e.noise(wx * 4.2, wy * 4.2) - 0.5) * 20.0;
        final tuft = ((wx * 5).floor() + (wy * 5).floor()).isEven ? 5.0 : -4.0;
        return e.rgb(96 + n + tuft, 164 + n + tuft, 70 + n * 0.6);
      },
      markGround: true,
    );
  }

  void _drawWallsAndBackdrop(PpEngine e, PpBuild b, TownTimeBlock block) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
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
      // Subtle soft white clouds in daytime / evening sky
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

    // North courtyard garden wall + sunlit El Yunque hillside + sky backdrop
    if (northVisible) {
      // Sky & El Yunque hills above garden wall (z: 1.48..2.65)
      b.planeFace(
        [-halfW - 0.14, -halfD - 0.14, 1.48],
        [halfW * 2 + 0.28, 0.0, 0.0],
        [0.0, 0.0, wallH - 1.48],
        (u, v, _, _) => paintSkyAndHills(u, v),
      );

      // Low stucco garden wall (z: 0..1.42) + terracotta coping (1.42..1.52)
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, gardenWallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * gardenWallH;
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
        gardenWallH,
        outerW,
        -halfD + 0.02,
        1.52,
        coping,
      );
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, outerW, -halfD, curbH, curbColor);
    }

    // West courtyard garden wall + matching sky & hillside strip
    if (westVisible) {
      b.planeFace(
        [-halfW - 0.14, -halfD - 0.14, 1.48],
        [0.0, halfD * 2 + 0.14, 0.0],
        [0.0, 0.0, wallH - 1.48],
        (u, v, _, _) => paintSkyAndHills(-u, v),
      );
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, gardenWallH],
        (u, v, _, _) =>
            TownRoom3dRenderer.shade(e, stucco, 2.3, u * 4, v * 2, 0.10),
      );
      b.fastBlock(
        -outerW,
        -outerD,
        gardenWallH,
        -halfW + 0.02,
        outerD,
        1.52,
        coping,
      );
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, -halfW, outerD, curbH, curbColor);
    }

    // East courtyard garden wall + matching sky & hillside strip
    if (eastVisible) {
      b.planeFace(
        [halfW + 0.14, -halfD - 0.14, 1.48],
        [0.0, halfD * 2 + 0.14, 0.0],
        [0.0, 0.0, wallH - 1.48],
        (u, v, _, _) => paintSkyAndHills(1.0 + u, v),
      );
      b.planeFace(
        [halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, gardenWallH],
        (u, v, _, _) =>
            TownRoom3dRenderer.shade(e, stucco, 2.2, u * 4, v * 2, 0.10),
      );
      b.fastBlock(
        halfW - 0.02,
        -outerD,
        gardenWallH,
        outerW,
        outerD,
        1.52,
        coping,
      );
    } else {
      b.fastBlock(halfW, -outerD, 0.0, outerW, outerD, curbH, curbColor);
    }

    // South House Exterior Wall (coral-apricot stucco + cream wainscot + door_to_living opening)
    if (southVisible) {
      b.planeFace(
        [-halfW - 0.14, halfD, 0.0],
        [halfW * 2 + 0.28, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW - 0.14 + u * (halfW * 2 + 0.28);
          final z = v * wallH;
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
      b.planeFace([-outerW, halfD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, coping, 2.9, u, v));
    } else {
      b.fastBlock(-outerW, halfD, 0.0, -0.72, outerD, curbH, curbColor);
      b.fastBlock(0.72, halfD, 0.0, outerW, outerD, curbH, curbColor);
    }
  }

  void _drawSouthDoorway(
    PpEngine e,
    PpBuild b,
    TownTimeBlock block,
    List<Town3dHitTarget> out,
  ) {
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: -0.72,
      y0: 2.24,
      x1: 0.72,
      y1: 2.60,
    );
    final southVisible = e.cameraFacing(0, -1) > 0;
    if (southVisible) {
      final isNight = block == TownTimeBlock.night;
      final floorRgb = isNight ? const [54, 46, 56] : const [198, 152, 106];
      final wallRgb = isNight ? const [48, 52, 74] : const [234, 218, 184];
      b.planeFace(
        [-0.72, halfD + 0.14, 0.0],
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
      b.fastBlock(-0.78, halfD - 0.04, 0.0, -0.68, halfD + 0.16, 2.22, cream);
      b.fastBlock(0.68, halfD - 0.04, 0.0, 0.78, halfD + 0.16, 2.22, cream);
      b.fastBlock(-0.78, halfD - 0.04, 2.14, 0.78, halfD + 0.16, 2.24, cream);
    }

    out.add(
      Town3dHitTarget(
        id: 'door_to_living',
        doorwayId: 'door_to_living',
        box: southVisible
            ? e.projectBox(
                const (x: -0.72, y: halfD - 0.08, z: 0.0),
                const (x: 0.72, y: halfD + 0.14, z: 2.18),
              )
            : e.projectBox(
                const (x: -0.72, y: 2.24, z: 0.0),
                const (x: 0.72, y: 2.60, z: 0.28),
              ),
        worldCenter: const (x: 0.0, y: 2.42, z: 0.0),
        standPoint: standAtWorld(0.0, 2.28),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawPatioFeaturesAndProps(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> out,
  ) {
    final northVisible = e.cameraFacing(0, 1) > 0;

    // 1. Sculpted 3D tropical mango tree at (2.15, -1.85)
    _drawTropicalTree(e, b, out, standAtWorld(1.20, -1.15));

    // 2. Golden Sun in Sky (SE/SW) + Ceramic Sun Medallion Pedestal (all 4 corners)
    _drawSunAndPedestal(
      e,
      b,
      block,
      northVisible,
      out,
      standAtWorld(0.62, -1.45),
    );

    // 3. Garden Flower Planter Box (-2.18, -1.18) + accent houseplant behind
    _drawFlowerPlanter(e, b, out, standAtWorld(-1.32, -1.08));
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_plant_nw',
      propId: 'prop_houseplant',
      wx: -2.54,
      wy: -2.04,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.72,
      angledHeightPx: 98,
    );

    // 4. Striped 3D Classic 6-Panel Beach Ball at (-1.62, 0.56)
    _drawPatioBall(e, out, standAtWorld(-1.62, 1.12));

    // 5. 3 Kids & Friends Framed Photo Garden Shelf
    _drawPhotoGardenShelf(e, b, out, standAtWorld(-1.24, -1.52));

    // 6. Round Patio Table + Juice & Iced Drink + Bistro Chair + Bucket & Broom + Corner Plant
    _drawPatioTableAndChair(e, b, corner, out);
  }

  void _drawTropicalTree(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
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
    // Bright golden-orange mangoes nestled on the outer foliage surface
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
        final r = e.lerp(252, 240, blush);
        final g = e.lerp(186, 126, blush);
        final b = e.lerp(48, 38, blush);
        return e.rgb(r * l, g * l, b * l);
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
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawSunAndPedestal(
    PpEngine e,
    PpBuild b,
    TownTimeBlock block,
    bool northVisible,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    // Stone garden plinth + ceramic golden sun medallion pedestal (always visible)
    const stone = [212, 198, 174];
    const stoneDark = [178, 164, 142];
    b.fastBlock(0.42, -2.46, 0.0, 0.82, -2.06, 0.14, stoneDark);
    b.fastBlock(0.48, -2.40, 0.14, 0.76, -2.12, 0.72, stone);
    b.fastBlock(0.40, -2.48, 0.72, 0.84, -2.04, 0.80, stoneDark);
    b.shadowBox(0.40, -2.48, 0.84, -2.04, 0.80, 0.18);

    // Sculpted ceramic golden sun medallion on top of pedestal
    TownRoom3dRenderer.drawFastSphere(e, 0.62, -2.26, 1.04, 0.21, (nx, ny, nz) {
      final l = 0.75 + 0.25 * (-0.35 * nx - 0.45 * ny + 0.7 * nz);
      final ang = math.atan2(ny, nx);
      final ray =
          ((ang * 8.0 / math.pi).round() & 1) == 0 &&
          (nx * nx + ny * ny) > 0.48;
      if (ray) return e.rgb(246 * l, 156 * l, 46 * l);
      return e.rgb(252 * l, 214 * l, 72 * l);
    });

    // Bright glowing sun disc in sky above North wall (SE/SW)
    if (northVisible && block != TownTimeBlock.night) {
      TownRoom3dRenderer.drawFastSphere(e, 0.62, -2.62, 2.28, 0.27, (
        nx,
        ny,
        nz,
      ) {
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
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawFlowerPlanter(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    b.fastBlock(-2.62, -1.52, 0.0, -1.74, -0.84, 0.38, const [184, 98, 66]);
    b.fastBlock(-2.56, -1.46, 0.38, -1.80, -0.90, 0.44, const [84, 58, 40]);
    b.shadowBox(-2.62, -1.52, -1.74, -0.84, 0.44, 0.20);

    // Layered leafy green foliage bed
    for (final leaf in const [
      (x: -2.42, y: -1.30, z: 0.50, r: 0.11, deep: true),
      (x: -2.18, y: -1.34, z: 0.52, r: 0.12, deep: false),
      (x: -1.96, y: -1.30, z: 0.50, r: 0.11, deep: true),
      (x: -2.36, y: -1.06, z: 0.51, r: 0.11, deep: false),
      (x: -2.14, y: -1.02, z: 0.52, r: 0.12, deep: true),
      (x: -1.94, y: -1.04, z: 0.50, r: 0.10, deep: false),
      (x: -2.18, y: -1.18, z: 0.56, r: 0.11, deep: false),
    ]) {
      TownRoom3dRenderer.drawFastSphere(e, leaf.x, leaf.y, leaf.z, leaf.r, (
        nx,
        ny,
        nz,
      ) {
        final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        final base = leaf.deep ? const [46, 126, 48] : const [66, 158, 60];
        return e.rgb(base[0] * l, base[1] * l, base[2] * l);
      });
    }

    // 4 sculpted 5-petal tropical flowers on slim green stems
    const stemGreen = [62, 146, 56];
    for (final fl in const [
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
    ]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        fl.x,
        fl.y,
        0.44,
        fl.z - 0.02,
        0.018,
        stemGreen,
      );
      for (var k = 0; k < 5; k++) {
        final a = fl.phase + k * (2.0 * math.pi / 5.0);
        final px = fl.x + math.cos(a) * 0.068;
        final py = fl.y + math.sin(a) * 0.068;
        TownRoom3dRenderer.drawFastSphere(e, px, py, fl.z, 0.048, (nx, ny, nz) {
          final l = 0.72 + 0.28 * (-0.3 * nx - 0.4 * ny + 0.75 * nz);
          return e.rgb(fl.petal[0] * l, fl.petal[1] * l, fl.petal[2] * l);
        });
      }
      TownRoom3dRenderer.drawFastSphere(e, fl.x, fl.y, fl.z + 0.022, 0.038, (
        nx,
        ny,
        nz,
      ) {
        final l = 0.78 + 0.22 * nz;
        return e.rgb(fl.center[0] * l, fl.center[1] * l, fl.center[2] * l);
      });
    }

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
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawPatioBall(
    PpEngine e,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const cx = -1.62;
    const cy = 0.56;
    const r = 0.22;
    e.castShadow(cx, cy, 0.0, 0.24);
    TownRoom3dRenderer.drawFastSphere(e, cx, cy, r, r, (nx, ny, nz) {
      final l = (0.62 + 0.38 * (-0.45 * nx - 0.55 * ny + 0.68 * nz)).clamp(
        0.40,
        1.12,
      );
      // Specular glint on upper-left highlight
      final spec =
          (nx + 0.28) * (nx + 0.28) +
              (ny + 0.28) * (ny + 0.28) +
              (nz - 0.80) * (nz - 0.80) <
          0.05;
      if (spec) return e.rgb(255, 255, 255);
      // Crisp white button caps at top & bottom poles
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

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_patio_ball',
        touchAreaId: 'ta_fh_patio_ball',
        itemId: 'item_ball',
        box: e.projectBox(
          const (x: cx - r, y: cy - r, z: 0.0),
          const (x: cx + r, y: cy + r, z: r * 2),
        ),
        worldCenter: const (x: cx, y: cy, z: r),
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawPhotoGardenShelf(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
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
          photoShelfTopZ - 0.06,
          legWood,
        );
      }
    }
    b.fastBlock(
      -2.16,
      -2.44,
      photoShelfTopZ - 0.06,
      -0.36,
      -2.18,
      photoShelfTopZ,
      topWood,
    );
    b.shadowBox(-2.16, -2.44, -0.36, -2.18, photoShelfTopZ, 0.20);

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
        z0: photoShelfTopZ,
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
            (x: p.wx - 0.20, y: -2.40, z: photoShelfTopZ),
            (x: p.wx + 0.20, y: -2.20, z: photoShelfTopZ + 0.48),
          ),
          worldCenter: (x: p.wx, y: -2.30, z: photoShelfTopZ + 0.24),
          standPoint: standPoint,
          smallThreshold: smallHitThreshold,
        ),
      );
    }
  }

  void _drawPatioTableAndChair(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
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

    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_juice',
      propId: 'prop_glass_juice',
      wx: 0.92,
      wy: -0.14,
      floorZ: patioTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 44,
      castShadow: false,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_iced_drink',
      propId: 'prop_iced_drink',
      wx: 1.22,
      wy: 0.06,
      floorZ: patioTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 44,
      castShadow: false,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_chair',
      propId: 'prop_bistro_chair',
      wx: 1.96,
      wy: 0.12,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.76,
      angledHeightPx: 112,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_bucket',
      propId: 'prop_bucket',
      wx: 2.38,
      wy: 1.68,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.54,
      angledHeightPx: 66,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_broom',
      propId: 'prop_broom',
      wx: 2.58,
      wy: 1.22,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.70,
      angledHeightPx: 104,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_plant_sw',
      propId: 'prop_houseplant',
      wx: -2.42,
      wy: 1.72,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.78,
      angledHeightPx: 108,
    );
  }
}
