import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_living`.
final class TownLiving3dScene extends Town3dRoomScene {
  TownLiving3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 3.1;
  static const double halfD = 2.65;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double deskTopZ = 0.78;
  static const double coffeeTableTopZ = 0.56;
  static const double tvConsoleTopZ = 0.62;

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
    'spawn': (x: 108.0, y: 330.0),
    'mama_spot': (x: 72.0, y: 318.0),
    'papa': (x: 158.0, y: 266.0),
  };

  @override
  String get roomId => 'family_house_living';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-2.74, -2.56, -0.98, -1.56, 'prop_sofa'),
    floorSpace.obstacleRect(-0.74, -2.58, 0.72, -1.78, 'study_desk'),
    floorSpace.obstacleRect(2.24, -2.56, 2.94, -1.94, 'prop_houseplant'),
    floorSpace.obstacleRect(-1.22, -0.80, 0.40, 0.30, 'coffee_table'),
    floorSpace.obstacleRect(-3.04, 0.90, -2.22, 2.20, 'tv_console'),
    floorSpace.obstacleRect(0.84, 0.12, 1.52, 0.78, 'prop_bistro_chair'),
    floorSpace.obstacleRect(1.92, 1.72, 2.60, 2.40, 'prop_fan'),
  ]);

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) => switch (doorwayId) {
    'door_to_patio' => standAtWorld(1.48, -2.42),
    'door_to_kitchen' => standAtWorld(-2.86, 0.0),
    'door_to_bedroom' => standAtWorld(2.86, -1.24),
    'door_to_bathroom' => standAtWorld(2.86, 0.88),
    'door_to_front' => standAtWorld(0.0, 2.42),
    _ => null,
  };

  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch =>
      const (centerX: 0.70, centerY: -0.90, radiusX: 1.55, radiusY: 1.25);

  @override
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {
    // Desk lamp warm glow ONLY when switched on (never when merely placed).
    if (activeFlags.contains('home_item_active_item_lamp')) {
      final lampRect = bake.touchRects['ta_fh_living_lamp'];
      if (lampRect != null) {
        TownRoomFx.pool(
          e,
          lampRect.x + lampRect.w * 0.5,
          lampRect.y + lampRect.h * 0.35,
          64.0,
          const [255, 224, 148],
          strength: 0.58,
        );
      }
    }

    // Switchless living-room fan blades always spin subtly.
    final fanHead = e.project(2.26, 2.06, 0.66);
    TownRoomFx.fanBlades(e, fanHead.sx, fanHead.sy, 16.0, animTick);

    // Subtle TV screen shimmer when family_tv_on is active.
    if (activeFlags.contains('family_tv_on')) {
      final tvRect = bake.touchRects['ta_fh_living_television'];
      if (tvRect != null) {
        final cx = tvRect.x + tvRect.w * 0.5;
        final cy = tvRect.y + tvRect.h * 0.45;
        TownRoomFx.pool(
          e,
          cx,
          cy,
          36.0,
          const [132, 204, 246],
          squash: 0.75,
          strength: 0.34 + 0.08 * math.sin(animTick * 0.6),
        );
      }
    }
  }

  @override
  void buildRoomGeometry(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  ) {
    _drawFloorAndRug(e);
    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: halfW,
      halfD: halfD,
      wallT: wallT,
    );
    _drawWalls(e, b, block);
    _drawDoorways(e, b, block, hitTargets);
    _drawFurnitureAndProps(e, b, corner, hitTargets);
  }

  void _drawFloorAndRug(PpEngine e) {
    bPlaneFloor(e);
  }

  void bPlaneFloor(PpEngine e) {
    final b = PpBuild(e);
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);

        // Woven Puerto Rican living-room rug: wx in [-1.48, 1.38], wy in [-1.18, 1.08]
        if (wx >= -1.48 && wx <= 1.38 && wy >= -1.18 && wy <= 1.08) {
          final ru = (wx + 1.48) / 2.86;
          final rv = (wy + 1.18) / 2.26;
          final outer = ru < 0.03 || ru > 0.97 || rv < 0.04 || rv > 0.96;
          if (outer) return e.rgb(172, 108, 72);
          final border = ru < 0.09 || ru > 0.91 || rv < 0.11 || rv > 0.89;
          if (border) return e.rgb(242, 232, 206);
          final gx = ((wx * 3.2) - (wx * 3.2).floor() - 0.5).abs();
          final gy = ((wy * 3.2) - (wy * 3.2).floor() - 0.5).abs();
          final diamond = gx + gy;
          if (diamond < 0.34) {
            return e.rgb(58, 146, 140);
          }
          if (diamond < 0.44) {
            return e.rgb(236, 198, 118);
          }
          final n = (e.noise(wx * 5.0, wy * 5.0) - 0.5) * 10.0;
          return e.rgb(198 + n, 108 + n, 76 + n);
        }

        // Honey-oak planks
        const plankW = 0.26;
        final col = ((wx + halfW) / plankW).floor();
        final fx = ((wx + halfW) / plankW) - col;
        final stagger = (col.isEven ? 0.0 : 0.72);
        final fy =
            (((wy + halfD + stagger) / 1.44) -
            ((wy + halfD + stagger) / 1.44).floor());
        if (fx < 0.04 || fy < 0.025) {
          return e.rgb(148, 106, 68);
        }
        final toneShift = (col % 3 - 1) * 7.0;
        final grain = (e.noise(wx * 2.0, wy * 9.0) - 0.5) * 14.0;
        return e.rgb(
          204 + toneShift + grain,
          158 + toneShift * 0.8 + grain * 0.8,
          110 + toneShift * 0.6 + grain * 0.6,
        );
      },
      markGround: true,
    );
  }

  int _wallSurfaceColor(
    PpEngine e,
    PpBuild b,
    double along,
    double z,
    double shadeBias,
  ) {
    if (z <= 0.18) {
      return TownRoom3dRenderer.shade(
        e,
        const [242, 236, 222],
        2.5 + shadeBias,
        along,
        z,
        0.04,
      );
    }
    if (z <= 2.60) {
      return TownRoom3dRenderer.shade(
        e,
        const [246, 236, 208],
        2.5 + shadeBias,
        along,
        z,
        0.08,
      );
    }
    return TownRoom3dRenderer.shade(
      e,
      const [174, 128, 86],
      2.4 + shadeBias,
      along,
      z,
      0.08,
    );
  }

  void _drawWalls(PpEngine e, PpBuild b, TownTimeBlock block) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const capColor = [164, 126, 94];
    const curbH = 0.10;

    final northVisible = e.cameraFacing(0, 1) > 0;
    final southVisible = e.cameraFacing(0, -1) > 0;
    final westVisible = e.cameraFacing(1, 0) > 0;
    final eastVisible = e.cameraFacing(-1, 0) > 0;

    // North wall (door_to_patio at wx in [0.86, 2.10], z <= 2.18)
    if (northVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * wallH;
          if (wx >= 0.86 && wx <= 2.10 && z <= 2.18) return 0;
          return _wallSurfaceColor(e, b, wx, z, 0.05);
        },
      );
      b.planeFace([-outerW, -outerD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, 0.86, -halfD, curbH, capColor);
      b.fastBlock(2.10, -outerD, 0.0, outerW, -halfD, curbH, capColor);
    }

    // South wall (door_to_front at wx in [-0.72, 0.72], z <= 2.12)
    if (southVisible) {
      b.planeFace(
        [-halfW, halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * wallH;
          if (wx >= -0.72 && wx <= 0.72 && z <= 2.12) return 0;
          return _wallSurfaceColor(e, b, wx, z, -0.10);
        },
      );
      b.planeFace([-outerW, halfD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
    } else {
      b.fastBlock(-outerW, halfD, 0.0, -0.72, outerD, curbH, capColor);
      b.fastBlock(0.72, halfD, 0.0, outerW, outerD, curbH, capColor);
    }

    // West wall (door_to_kitchen at wy in [-0.58, 0.58], z <= 2.12)
    if (westVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wy = -halfD + u * (halfD * 2);
          final z = v * wallH;
          if (wy >= -0.58 && wy <= 0.58 && z <= 2.12) return 0;
          return _wallSurfaceColor(e, b, wy, z, -0.25);
        },
      );
      b.planeFace([-outerW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, -halfW, -0.58, curbH, capColor);
      b.fastBlock(-outerW, 0.58, 0.0, -halfW, outerD, curbH, capColor);
    }

    // East wall (door_to_bedroom at wy in [-1.78, -0.70], door_to_bathroom at wy in [0.34, 1.42], z <= 2.12)
    if (eastVisible) {
      b.planeFace(
        [halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wy = -halfD + u * (halfD * 2);
          final z = v * wallH;
          if ((wy >= -1.78 && wy <= -0.70 || wy >= 0.34 && wy <= 1.42) &&
              z <= 2.12) {
            return 0;
          }
          return _wallSurfaceColor(e, b, wy, z, -0.30);
        },
      );
      b.planeFace([halfW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
    } else {
      b.fastBlock(halfW, -outerD, 0.0, outerW, -1.78, curbH, capColor);
      b.fastBlock(halfW, -0.70, 0.0, outerW, 0.34, curbH, capColor);
      b.fastBlock(halfW, 1.42, 0.0, outerW, outerD, curbH, capColor);
    }
  }

  void _drawDoorways(
    PpEngine e,
    PpBuild b,
    TownTimeBlock block,
    List<Town3dHitTarget> out,
  ) {
    final northVisible = e.cameraFacing(0, 1) > 0;
    final southVisible = e.cameraFacing(0, -1) > 0;
    final westVisible = e.cameraFacing(1, 0) > 0;
    final eastVisible = e.cameraFacing(-1, 0) > 0;
    final isNight = block == TownTimeBlock.night;
    final isEvening = block == TownTimeBlock.evening;
    const jamb = [148, 100, 62];
    const cream = [242, 234, 218];

    // 1. door_to_patio (North wx: 0.86..2.10)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: 0.86,
      y0: -2.65,
      x1: 2.10,
      y1: -2.26,
      borderRgb: const [128, 108, 86],
      stripeA: const [184, 166, 128],
      stripeB: const [212, 194, 152],
    );
    if (northVisible) {
      b.planeFace(
        [0.86, -halfD - 0.12, 0.0],
        [1.24, 0.0, 0.0],
        [0.0, 0.0, 2.18],
        (u, v, _, _) {
          if (v < 0.24) return e.rgb(186, 120, 86); // terracotta patio pavers
          if (v < 0.44) {
            return isNight
                ? e.rgb(34, 58, 44)
                : e.rgb(86, 152, 74); // tropical garden greenery
          }
          if (isNight) return e.rgb(24, 38, 72);
          if (isEvening) return e.rgb(212, 146, 126);
          return e.rgb(e.lerp(178, 122, v), e.lerp(228, 196, v), 246);
        },
      );
      // French door cream mullions & flanking curtains
      b.fastBlock(0.84, -halfD - 0.04, 0.0, 0.92, -halfD + 0.04, 2.20, cream);
      b.fastBlock(2.04, -halfD - 0.04, 0.0, 2.12, -halfD + 0.04, 2.20, cream);
      b.fastBlock(1.45, -halfD - 0.04, 0.0, 1.51, -halfD + 0.02, 2.18, cream);
      b.fastBlock(0.84, -halfD - 0.04, 2.12, 2.12, -halfD + 0.04, 2.22, cream);
      b.fastBlock(0.74, -halfD + 0.02, 0.28, 0.94, -halfD + 0.12, 2.26, const [
        236,
        222,
        196,
      ]);
      b.fastBlock(2.02, -halfD + 0.02, 0.28, 2.22, -halfD + 0.12, 2.26, const [
        236,
        222,
        196,
      ]);
    }
    out.add(
      Town3dHitTarget(
        id: 'door_to_patio',
        doorwayId: 'door_to_patio',
        box: northVisible
            ? e.projectBox(
                const (x: 0.86, y: -halfD - 0.12, z: 0.0),
                const (x: 2.10, y: -halfD + 0.06, z: 2.18),
              )
            : e.projectBox(
                const (x: 0.86, y: -2.65, z: 0.0),
                const (x: 2.10, y: -2.26, z: 0.28),
              ),
        worldCenter: const (x: 1.48, y: -2.44, z: 0.0),
        standPoint: standAtWorld(1.48, -2.26),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 2. door_to_kitchen (West wy: -0.58..0.58)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: -3.10,
      y0: -0.58,
      x1: -2.72,
      y1: 0.58,
    );
    if (westVisible) {
      b.planeFace(
        [-halfW - 0.14, -0.58, 0.0],
        [0.0, 1.16, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.18) {
            return ((u * 4).floor() & 1) == 0
                ? e.rgb(198, 118, 84)
                : e.rgb(228, 214, 184);
          }
          return v < 0.56 ? e.rgb(138, 182, 206) : e.rgb(218, 206, 178);
        },
      );
      b.fastBlock(-halfW - 0.16, -0.64, 0.0, -halfW + 0.04, -0.54, 2.16, jamb);
      b.fastBlock(-halfW - 0.16, 0.54, 0.0, -halfW + 0.04, 0.64, 2.16, jamb);
      b.fastBlock(-halfW - 0.16, -0.64, 2.08, -halfW + 0.04, 0.64, 2.18, jamb);
    }
    out.add(
      Town3dHitTarget(
        id: 'door_to_kitchen',
        doorwayId: 'door_to_kitchen',
        box: westVisible
            ? e.projectBox(
                const (x: -halfW - 0.14, y: -0.58, z: 0.0),
                const (x: -halfW + 0.06, y: 0.58, z: 2.12),
              )
            : e.projectBox(
                const (x: -3.10, y: -0.58, z: 0.0),
                const (x: -2.72, y: 0.58, z: 0.28),
              ),
        worldCenter: const (x: -2.90, y: 0.0, z: 0.0),
        standPoint: standAtWorld(-2.72, 0.0),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 3. door_to_bedroom (East wy: -1.78..-0.70)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: 2.72,
      y0: -1.78,
      x1: 3.10,
      y1: -0.70,
      borderRgb: const [128, 92, 66],
      stripeA: const [184, 138, 102],
      stripeB: const [214, 176, 136],
    );
    if (eastVisible) {
      b.planeFace(
        [halfW + 0.14, -1.78, 0.0],
        [0.0, 1.08, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.20) return e.rgb(166, 124, 84);
          return isNight ? e.rgb(66, 58, 76) : e.rgb(228, 206, 178);
        },
      );
      b.fastBlock(halfW - 0.04, -1.84, 0.0, halfW + 0.16, -1.74, 2.16, jamb);
      b.fastBlock(halfW - 0.04, -0.74, 0.0, halfW + 0.16, -0.64, 2.16, jamb);
      b.fastBlock(halfW - 0.04, -1.84, 2.08, halfW + 0.16, -0.64, 2.18, jamb);
    }
    out.add(
      Town3dHitTarget(
        id: 'door_to_bedroom',
        doorwayId: 'door_to_bedroom',
        box: eastVisible
            ? e.projectBox(
                const (x: halfW - 0.06, y: -1.78, z: 0.0),
                const (x: halfW + 0.14, y: -0.70, z: 2.12),
              )
            : e.projectBox(
                const (x: 2.72, y: -1.78, z: 0.0),
                const (x: 3.10, y: -0.70, z: 0.28),
              ),
        worldCenter: const (x: 2.90, y: -1.24, z: 0.0),
        standPoint: standAtWorld(2.72, -1.24),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 4. door_to_bathroom (East wy: 0.34..1.42)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: 2.72,
      y0: 0.34,
      x1: 3.10,
      y1: 1.42,
      borderRgb: const [78, 128, 126],
      stripeA: const [134, 194, 188],
      stripeB: const [176, 222, 214],
    );
    if (eastVisible) {
      b.planeFace(
        [halfW + 0.14, 0.34, 0.0],
        [0.0, 1.08, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.22) return e.rgb(168, 214, 206);
          final tile = ((u * 5).floor() + (v * 8).floor()).isEven;
          return tile ? e.rgb(196, 232, 226) : e.rgb(174, 218, 212);
        },
      );
      b.fastBlock(halfW - 0.04, 0.28, 0.0, halfW + 0.16, 0.38, 2.16, jamb);
      b.fastBlock(halfW - 0.04, 1.38, 0.0, halfW + 0.16, 1.48, 2.16, jamb);
      b.fastBlock(halfW - 0.04, 0.28, 2.08, halfW + 0.16, 1.48, 2.18, jamb);
    }
    out.add(
      Town3dHitTarget(
        id: 'door_to_bathroom',
        doorwayId: 'door_to_bathroom',
        box: eastVisible
            ? e.projectBox(
                const (x: halfW - 0.06, y: 0.34, z: 0.0),
                const (x: halfW + 0.14, y: 1.42, z: 2.12),
              )
            : e.projectBox(
                const (x: 2.72, y: 0.34, z: 0.0),
                const (x: 3.10, y: 1.42, z: 0.28),
              ),
        worldCenter: const (x: 2.90, y: 0.88, z: 0.0),
        standPoint: standAtWorld(2.72, 0.88),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 5. door_to_front (South wx: -0.72..0.72)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: -0.72,
      y0: 2.26,
      x1: 0.72,
      y1: 2.65,
    );
    if (southVisible) {
      b.planeFace(
        [-0.72, halfD + 0.14, 0.0],
        [1.44, 0.0, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.20) return e.rgb(206, 134, 92);
          return isNight ? e.rgb(44, 52, 76) : e.rgb(236, 208, 168);
        },
      );
      const mahogany = [126, 66, 40];
      b.fastBlock(
        -0.78,
        halfD - 0.04,
        0.0,
        -0.68,
        halfD + 0.16,
        2.16,
        mahogany,
      );
      b.fastBlock(0.68, halfD - 0.04, 0.0, 0.78, halfD + 0.16, 2.16, mahogany);
      b.fastBlock(
        -0.78,
        halfD - 0.04,
        2.08,
        0.78,
        halfD + 0.16,
        2.18,
        mahogany,
      );
    }
    out.add(
      Town3dHitTarget(
        id: 'door_to_front',
        doorwayId: 'door_to_front',
        box: southVisible
            ? e.projectBox(
                const (x: -0.72, y: halfD - 0.08, z: 0.0),
                const (x: 0.72, y: halfD + 0.14, z: 2.12),
              )
            : e.projectBox(
                const (x: -0.72, y: 2.26, z: 0.0),
                const (x: 0.72, y: 2.65, z: 0.28),
              ),
        worldCenter: const (x: 0.0, y: 2.45, z: 0.0),
        standPoint: standAtWorld(0.0, 2.26),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawFurnitureAndProps(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    final northVisible = e.cameraFacing(0, 1) > 0;

    // 1. 3-Seat Cushioned Sofa
    _drawSofa(e, b, out, standAtWorld(-1.85, -1.24));

    // 2. 6 Framed Family Portraits (2x3 North wall gallery in SE/SW; 6 standing frames on console ledge in NW/NE)
    final portraitStand = standAtWorld(-1.85, -1.24);
    if (northVisible) {
      const upper = [
        (id: 'ta_fh_living_brother', item: 'item_brother', wx: -2.38),
        (id: 'ta_fh_living_sister', item: 'item_sister', wx: -1.86),
        (id: 'ta_fh_living_baby', item: 'item_baby', wx: -1.34),
      ];
      const lower = [
        (id: 'ta_fh_living_mom', item: 'item_mom', wx: -2.38),
        (id: 'ta_fh_living_dad', item: 'item_dad', wx: -1.86),
        (id: 'ta_fh_living_family', item: 'item_family', wx: -1.34),
      ];
      for (final p in upper) {
        TownRoom3dRenderer.drawFramedPortrait(
          e,
          b,
          itemId: p.item,
          cx: p.wx,
          cy: -halfD + 0.03,
          z0: 2.02,
          width: 0.40,
          height: 0.46,
          depth: 0.04,
        );
        out.add(
          Town3dHitTarget(
            id: p.id,
            touchAreaId: p.id,
            itemId: p.item,
            box: e.projectBox(
              (x: p.wx - 0.20, y: -halfD, z: 2.02),
              (x: p.wx + 0.20, y: -halfD + 0.06, z: 2.48),
            ),
            worldCenter: (x: p.wx, y: -halfD + 0.03, z: 2.24),
            standPoint: portraitStand,
            smallThreshold: smallHitThreshold,
          ),
        );
      }
      for (final p in lower) {
        TownRoom3dRenderer.drawFramedPortrait(
          e,
          b,
          itemId: p.item,
          cx: p.wx,
          cy: -halfD + 0.03,
          z0: 1.40,
          width: 0.40,
          height: 0.48,
          depth: 0.04,
        );
        out.add(
          Town3dHitTarget(
            id: p.id,
            touchAreaId: p.id,
            itemId: p.item,
            box: e.projectBox(
              (x: p.wx - 0.20, y: -halfD, z: 1.40),
              (x: p.wx + 0.20, y: -halfD + 0.06, z: 1.88),
            ),
            worldCenter: (x: p.wx, y: -halfD + 0.03, z: 1.64),
            standPoint: portraitStand,
            smallThreshold: smallHitThreshold,
          ),
        );
      }
    } else {
      // Sofa-back console ledge in NW/NE holding 6 distinct freestanding frames side by side
      b.fastBlock(-2.82, -2.60, 0.0, -1.12, -2.38, 0.94, const [148, 102, 62]);
      b.fastBlock(-2.84, -2.62, 0.90, -1.10, -2.36, 0.94, const [178, 126, 78]);
      const ledgeItems = [
        (id: 'ta_fh_living_brother', item: 'item_brother', wx: -2.68),
        (id: 'ta_fh_living_sister', item: 'item_sister', wx: -2.40),
        (id: 'ta_fh_living_baby', item: 'item_baby', wx: -2.12),
        (id: 'ta_fh_living_mom', item: 'item_mom', wx: -1.84),
        (id: 'ta_fh_living_dad', item: 'item_dad', wx: -1.56),
        (id: 'ta_fh_living_family', item: 'item_family', wx: -1.28),
      ];
      for (final p in ledgeItems) {
        TownRoom3dRenderer.drawFramedPortrait(
          e,
          b,
          itemId: p.item,
          cx: p.wx,
          cy: -2.50,
          z0: 0.94,
          width: 0.24,
          height: 0.34,
          depth: 0.04,
          freestanding: true,
        );
        out.add(
          Town3dHitTarget(
            id: p.id,
            touchAreaId: p.id,
            itemId: p.item,
            box: e.projectBox(
              (x: p.wx - 0.12, y: -2.54, z: 0.94),
              (x: p.wx + 0.12, y: -2.46, z: 1.28),
            ),
            worldCenter: (x: p.wx, y: -2.50, z: 1.10),
            standPoint: portraitStand,
            smallThreshold: smallHitThreshold,
          ),
        );
      }
    }

    // 3. Oak Study Desk + Book / Laptop / Desk Lamp
    _drawStudyDesk(e, b);
    final deskStand = standAtWorld(0.04, -1.42);
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_book',
      touchAreaId: 'ta_fh_living_book',
      itemId: 'item_book',
      propId: 'prop_folders',
      wx: -0.44,
      wy: -2.18,
      floorZ: deskTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.36,
      angledHeightPx: 48,
      castShadow: false,
      standPoint: deskStand,
      fallbackSize: (w: 0.28, d: 0.26, h: 0.24),
      fallbackColor: const [98, 148, 196],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_computer',
      touchAreaId: 'ta_fh_living_computer',
      itemId: 'item_computer',
      propId: 'prop_laptop',
      wx: 0.04,
      wy: -2.16,
      floorZ: deskTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.40,
      angledHeightPx: 50,
      castShadow: false,
      standPoint: deskStand,
      fallbackSize: (w: 0.36, d: 0.30, h: 0.26),
      fallbackColor: const [158, 166, 178],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_lamp',
      touchAreaId: 'ta_fh_living_lamp',
      itemId: 'item_lamp',
      propId: 'prop_desk_lamp',
      wx: 0.48,
      wy: -2.18,
      floorZ: deskTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.42,
      angledHeightPx: 58,
      castShadow: false,
      standPoint: deskStand,
      fallbackSize: (w: 0.28, d: 0.28, h: 0.42),
      fallbackColor: const [236, 198, 108],
    );

    // 4. Solid Oak Coffee Table + Phone / Dinner / Paper
    final coffeeStand = standAtWorld(-0.40, 0.62);
    _drawCoffeeTable(e, b, out, coffeeStand);
    _drawCoffeeTablePhone(e, b, out, coffeeStand);
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_dinner',
      touchAreaId: 'ta_fh_living_dinner',
      itemId: 'item_dinner',
      propId: 'prop_soup_bowl',
      wx: -0.41,
      wy: -0.20,
      floorZ: coffeeTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.32,
      angledHeightPx: 46,
      castShadow: false,
      standPoint: coffeeStand,
      fallbackSize: (w: 0.26, d: 0.26, h: 0.22),
      fallbackColor: const [226, 154, 74],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_paper',
      touchAreaId: 'ta_fh_living_paper',
      itemId: 'item_paper',
      propId: 'prop_bills_mail',
      wx: 0.08,
      wy: -0.32,
      floorZ: coffeeTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.30,
      angledHeightPx: 40,
      castShadow: false,
      standPoint: coffeeStand,
      fallbackSize: (w: 0.24, d: 0.22, h: 0.16),
      fallbackColor: const [236, 232, 222],
    );

    // 5. TV Console & Television + Radio decor
    _drawTvConsoleAndTelevision(e, b, out, standAtWorld(-1.80, 1.50));
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_radio',
      propId: 'prop_radio',
      wx: -2.58,
      wy: 2.04,
      floorZ: tvConsoleTopZ,
      facingYaw: 0.0,
      propScale: 0.36,
      angledHeightPx: 40,
      castShadow: false,
    );

    // 6. Living Room Chair
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_living_chair',
      touchAreaId: 'ta_fh_living_chair',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: 1.18,
      wy: 0.44,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.76,
      angledHeightPx: 114,
      standPoint: standAtWorld(0.62, 0.92),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: const [166, 114, 70],
    );

    // 7. Decor Props
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_plant',
      propId: 'prop_houseplant',
      wx: 2.58,
      wy: -2.26,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.80,
      angledHeightPx: 112,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_fan',
      propId: 'prop_fan',
      wx: 2.26,
      wy: 2.06,
      floorZ: 0.0,
      facingYaw: -math.pi * 0.75,
      propScale: 0.82,
      angledHeightPx: 114,
    );
  }

  void _drawSofa(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const oakLeg = [118, 78, 46];
    const fabric = [92, 138, 126];
    const cushion = [108, 156, 142];
    const armC = [84, 126, 116];

    for (final lx in const [-2.58, -1.14]) {
      for (final ly in const [-2.34, -1.70]) {
        TownRoom3dRenderer.drawFastDrum(e, b, lx, ly, 0.0, 0.14, 0.04, oakLeg);
      }
    }
    // Base frame & backrest
    b.fastBlock(-2.68, -2.42, 0.14, -1.04, -1.62, 0.26, oakLeg);
    b.fastBlock(-2.68, -2.42, 0.26, -1.04, -2.18, 0.92, fabric);
    // 3 plump seat cushions
    for (var i = 0; i < 3; i++) {
      final cx0 = -2.48 + i * 0.42;
      b.fastBlock(cx0 + 0.01, -2.18, 0.26, cx0 + 0.41, -1.62, 0.46, cushion);
    }
    // Rolled left & right armrests
    b.fastBlock(-2.68, -2.40, 0.26, -2.48, -1.62, 0.68, armC);
    b.fastBlock(-1.24, -2.40, 0.26, -1.04, -1.62, 0.68, armC);
    // Accent throw pillows tucked back against sofa backrest & armrests
    b.turnedBox(-2.29, -2.07, 0.46, 0.63, 0.18, 0.075, 0.26, const [
      242,
      224,
      188,
    ]);
    b.turnedBox(-1.43, -2.07, 0.46, 0.63, 0.18, 0.075, -0.26, const [
      228,
      172,
      78,
    ]);
    b.shadowBox(-2.68, -2.42, -1.04, -1.62, 0.92, 0.26);

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_living_sofa',
        touchAreaId: 'ta_fh_living_sofa',
        itemId: 'item_sofa',
        box: e.projectBox(
          const (x: -2.68, y: -2.42, z: 0.0),
          const (x: -1.04, y: -1.62, z: 0.92),
        ),
        worldCenter: const (x: -1.86, y: -2.02, z: 0.0),
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawStudyDesk(PpEngine e, PpBuild b) {
    const legOak = [128, 84, 48];
    const bodyOak = [156, 108, 66];
    const topOak = [188, 136, 86];
    const brass = [224, 186, 84];

    for (final lx in const [-0.64, 0.64]) {
      for (final ly in const [-2.48, -1.90]) {
        b.fastBlock(
          lx - 0.03,
          ly - 0.03,
          0.0,
          lx + 0.03,
          ly + 0.03,
          0.72,
          legOak,
        );
      }
    }
    b.fastBlock(-0.68, -2.50, 0.54, 0.68, -1.86, 0.72, bodyOak);
    b.fastBlock(-0.62, -1.86, 0.57, -0.02, -1.83, 0.69, const [172, 122, 76]);
    b.fastBlock(0.04, -1.86, 0.57, 0.62, -1.83, 0.69, const [172, 122, 76]);
    b.fastBlock(-0.35, -1.83, 0.62, -0.29, -1.80, 0.65, brass);
    b.fastBlock(0.30, -1.83, 0.62, 0.36, -1.80, 0.65, brass);
    b.fastBlock(-0.70, -2.54, 0.72, 0.70, -1.84, deskTopZ, topOak);
    b.shadowBox(-0.70, -2.54, 0.70, -1.84, deskTopZ, 0.22);
  }

  void _drawCoffeeTable(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const legOak = [128, 84, 48];
    const shelfOak = [156, 108, 66];
    const topOak = [192, 138, 88];
    for (final lx in const [-1.08, 0.26]) {
      for (final ly in const [-0.66, 0.16]) {
        b.fastBlock(
          lx - 0.035,
          ly - 0.035,
          0.0,
          lx + 0.035,
          ly + 0.035,
          coffeeTableTopZ - 0.06,
          legOak,
        );
      }
    }
    b.fastBlock(-1.08, -0.66, 0.16, 0.26, 0.16, 0.21, shelfOak);
    b.fastBlock(
      -1.16,
      -0.74,
      coffeeTableTopZ - 0.06,
      0.34,
      0.24,
      coffeeTableTopZ,
      topOak,
    );
    b.shadowBox(-1.16, -0.74, 0.34, 0.24, coffeeTableTopZ, 0.22);

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_living_table',
        touchAreaId: 'ta_fh_living_table',
        itemId: 'item_table',
        box: e.projectBox(
          const (x: -1.16, y: -0.74, z: 0.0),
          const (x: 0.34, y: 0.24, z: coffeeTableTopZ),
        ),
        worldCenter: const (x: -0.41, y: -0.25, z: 0.0),
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawCoffeeTablePhone(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const cx = -0.88;
    const cy = -0.28;
    const hw = 0.105;
    const hd = 0.17;
    const h = 0.036;
    const ang = 0.35;

    b.turnedBox(
      cx,
      cy,
      coffeeTableTopZ,
      coffeeTableTopZ + h,
      hw,
      hd,
      ang,
      const [44, 50, 62],
      (s, t, z, face) {
        if (face != 'top') return 0;
        if (s.abs() > 0.092 || t.abs() > 0.154) {
          return e.rgb(52, 58, 72);
        }
        if (s.abs() > 0.084 || t.abs() > 0.142) {
          return e.rgb(20, 24, 32);
        }
        // Top speaker / camera pill
        if (t < -0.118 && s.abs() < 0.028) {
          return e.rgb(18, 22, 30);
        }
        // Bottom white home indicator
        if (t > 0.118 && t < 0.130 && s.abs() < 0.036) {
          return e.rgb(244, 248, 255);
        }
        // App icon tiles
        if (t > -0.085 && t < -0.025 && s > -0.062 && s < -0.012) {
          return e.rgb(246, 98, 92);
        }
        if (t > -0.085 && t < -0.025 && s > 0.012 && s < 0.062) {
          return e.rgb(250, 206, 68);
        }
        if (t > 0.005 && t < 0.065 && s > -0.062 && s < -0.012) {
          return e.rgb(78, 198, 122);
        }
        if (t > 0.005 && t < 0.065 && s > 0.012 && s < 0.062) {
          return e.rgb(248, 244, 232);
        }
        // Glowing sky-blue screen gradient
        final v = ((t + 0.142) / 0.284).clamp(0.0, 1.0);
        return e.rgb(
          e.lerp(132, 68, v),
          e.lerp(214, 152, v),
          e.lerp(252, 228, v),
        );
      },
    );

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_living_phone',
        touchAreaId: 'ta_fh_living_phone',
        itemId: 'item_phone',
        box: e.projectBox(
          const (x: cx - 0.14, y: cy - 0.18, z: coffeeTableTopZ),
          const (x: cx + 0.14, y: cy + 0.18, z: coffeeTableTopZ + 0.06),
        ),
        worldCenter: const (x: cx, y: cy, z: coffeeTableTopZ + 0.02),
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawTvConsoleAndTelevision(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const walnut = [118, 76, 46];
    const walnutTop = [148, 98, 62];
    const bezel = [42, 46, 54];
    const standMetal = [68, 74, 82];

    // Console
    b.fastBlock(-2.96, 0.96, 0.0, -2.28, 2.14, 0.10, const [86, 56, 36]);
    b.fastBlock(-2.96, 0.96, 0.10, -2.28, 2.14, 0.56, walnut);
    b.fastBlock(-2.96, 0.96, 0.56, -2.28, 2.14, tvConsoleTopZ, walnutTop);
    b.shadowBox(-2.96, 0.96, -2.28, 2.14, tvConsoleTopZ, 0.22);

    // Pedestal stand & brushed charcoal bezel
    b.fastBlock(
      -2.72,
      1.44,
      tvConsoleTopZ,
      -2.56,
      1.66,
      tvConsoleTopZ + 0.08,
      standMetal,
    );
    b.fastBlock(-2.82, 1.12, tvConsoleTopZ + 0.08, -2.46, 1.98, 1.38, bezel);

    // Glossy screen on +X face (visible SE/NE) and -X face (visible SW/NW)
    int screenPixel(double u, double v) {
      if (u < 0.05 || u > 0.95 || v < 0.12 || v > 0.93) {
        return e.rgb(46, 50, 58);
      }
      if (v < 0.16) return e.rgb(86, 94, 104); // speaker bar
      final sheen = (u - v).abs() < 0.14;
      return sheen ? e.rgb(58, 92, 114) : e.rgb(30, 44, 58);
    }

    if (e.cameraFacing(1, 0) > 0) {
      b.planeFace([-2.452, 1.12, tvConsoleTopZ + 0.08], [0.0, 0.86, 0.0], [
        0.0,
        0.0,
        0.68,
      ], (u, v, _, _) => screenPixel(u, v));
    }
    if (e.cameraFacing(-1, 0) > 0) {
      b.planeFace([-2.828, 1.98, tvConsoleTopZ + 0.08], [0.0, -0.86, 0.0], [
        0.0,
        0.0,
        0.68,
      ], (u, v, _, _) => screenPixel(u, v));
    }

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_living_television',
        touchAreaId: 'ta_fh_living_television',
        itemId: 'item_television',
        box: e.projectBox(
          const (x: -2.86, y: 1.12, z: tvConsoleTopZ),
          const (x: -2.42, y: 1.98, z: 1.38),
        ),
        worldCenter: const (x: -2.64, y: 1.55, z: 0.96),
        standPoint: standPoint,
        smallThreshold: smallHitThreshold,
      ),
    );
  }
}
