import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_front`.
final class TownFront3dScene extends Town3dRoomScene {
  TownFront3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 3.0;
  static const double halfD = 2.6;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double sideTableTopZ = 0.76;

  static const Town3dFloorSpace floorSpace = Town3dFloorSpace(
    minLx: 20.0,
    maxLx: 196.0,
    minLy: 196.0,
    maxLy: 372.0,
    minWx: -halfW,
    maxWx: halfW,
    minWy: -halfD,
    maxWy: halfD,
  );

  static const Map<String, TownPoint> safeSpots = {
    'spawn': (x: 108.0, y: 332.0),
    'mama_spot': (x: 68.0, y: 318.0),
    'balcony_chair': (x: 68.0, y: 248.0),
  };

  @override
  String get roomId => 'family_house_front';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-2.78, -2.50, -2.14, -1.88, 'prop_houseplant_nw'),
    floorSpace.obstacleRect(0.60, -2.52, 0.94, -2.08, 'prop_umbrella_stand'),
    floorSpace.obstacleRect(
      0.94,
      -2.52,
      1.48,
      -2.04,
      'prop_grandparent_console',
    ),
    floorSpace.obstacleRect(2.20, -2.50, 2.84, -1.88, 'prop_houseplant_ne'),
    floorSpace.obstacleRect(-2.36, -1.36, -1.68, -0.74, 'prop_bistro_chair'),
    floorSpace.obstacleRect(1.22, -1.56, 2.48, -0.34, 'porch_side_table'),
    floorSpace.obstacleRect(-2.86, 0.35, -2.10, 1.65, 'garden_planter'),
    floorSpace.obstacleRect(2.10, 1.38, 2.68, 1.92, 'prop_mailbox'),
  ]);

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) => switch (doorwayId) {
    'door_to_living' => standAtWorld(0.0, -2.36),
    'exit_to_town_map' => standAtWorld(0.0, 2.42),
    _ => null,
  };

  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch =>
      const (centerX: 0.15, centerY: 0.70, radiusX: 1.95, radiusY: 1.50);

  @override
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.0, wy: -1.4);

  @override
  void drawDynamicPreActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {
    if (!activeFlags.contains('family_front_door_open')) return;
    if (e.cameraFacing(0, 1) > 0) {
      // Warm golden open-interior glow inside the North colonial doorway.
      final b = PpBuild(e);
      b.planeFace([-0.54, -2.50, 0.04], [1.08, 0.0, 0.0], [0.0, 0.0, 1.96], (
        u,
        v,
        _,
        _,
      ) {
        final glow = 0.86 + 0.14 * (1.0 - v);
        return e.rgb(252 * glow, 214 * glow, 134 * glow);
      });
      b.fastBlock(-0.60, -2.52, 0.04, -0.50, -2.04, 1.98, const [124, 68, 42]);
    } else {
      final b = PpBuild(e);
      b.planeFace([-0.56, -2.54, 0.03], [1.12, 0.0, 0.0], [0.0, 0.40, 0.0], (
        u,
        v,
        _,
        _,
      ) {
        final f = 1.0 - v * 0.4;
        return e.rgb(248 * f, 206 * f, 122 * f);
      });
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
    _drawFloor(e, b);
    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: halfW,
      halfD: halfD,
      wallT: wallT,
      frontColor: const [128, 92, 68],
      sideColor: const [114, 82, 60],
      marginTone: const [96, 86, 68],
    );
    _drawArchitecture(e, b, block);
    _drawPropsAndTargets(e, b, corner, hitTargets);
  }

  void _drawFloor(PpEngine e, PpBuild b) {
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);
        // Porch deck: wy in [-2.60, -0.35]
        if (wy < -0.35) {
          if (wy >= -0.43) {
            return e.rgb(218, 202, 178);
          }
          const tile = 0.56;
          final tx = ((wx + halfW) / tile).floor();
          final ty = ((wy + halfD) / tile).floor();
          final fx = ((wx + halfW) / tile) - tx;
          final fy = ((wy + halfD) / tile) - ty;
          if (fx < 0.04 || fy < 0.04) {
            return e.rgb(166, 134, 108);
          }
          final isTerra = ((tx + ty) & 1) == 0;
          final base = isTerra ? const [206, 122, 86] : const [242, 228, 198];
          final n = (e.noise(wx * 2.5, wy * 2.5) - 0.5) * 12.0;
          return e.rgb(base[0] + n, base[1] + n, base[2] + n);
        }

        // South sidewalk strip: wy in [2.15, 2.60]
        if (wy >= 2.15) {
          final joint = ((wx + halfW) % 1.2).abs() < 0.03 || wy < 2.19;
          if (joint) return e.rgb(184, 178, 166);
          final n = (e.noise(wx * 3.0, wy * 3.0) - 0.5) * 10.0;
          return e.rgb(212 + n, 206 + n, 194 + n);
        }

        // Central cream-stone flagstone walkway: wx in [-0.88, 0.88]
        if (wx.abs() <= 0.88) {
          if (wx.abs() >= 0.82) return e.rgb(186, 172, 148);
          const st = 0.58;
          final sx = ((wx + 0.88) / st).floor();
          final sy = ((wy + 0.35) / st).floor();
          final fx = ((wx + 0.88) / st) - sx;
          final fy = ((wy + 0.35) / st) - sy;
          if (fx < 0.045 || fy < 0.045) return e.rgb(174, 160, 136);
          final n = (e.noise(wx * 2.8, wy * 2.8) - 0.5) * 14.0;
          return e.rgb(226 + n, 214 + n, 192 + n);
        }

        // Sunlit tropical grass lawn
        final n = (e.noise(wx * 4.2, wy * 4.2) - 0.5) * 20.0;
        final tuft = ((wx * 5).floor() + (wy * 5).floor()).isEven ? 4.0 : -4.0;
        return e.rgb(98 + n + tuft, 162 + n + tuft, 74 + n * 0.6);
      },
    );
    TownRoom3dRenderer.markFloorGround(e);
    // Crisp porch step riser edge along wy = -0.35
    b.fastBlock(-halfW, -0.40, 0.0, halfW, -0.34, 0.04, const [204, 188, 162]);
  }

  void _drawArchitecture(PpEngine e, PpBuild b, TownTimeBlock block) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const capColor = [174, 134, 98];
    const cream = [242, 232, 212];
    const coral = [238, 186, 142];
    final northVisible = e.cameraFacing(0, 1) > 0;
    final westVisible = e.cameraFacing(1, 0) > 0;
    final eastVisible = e.cameraFacing(-1, 0) > 0;

    if (northVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * wallH;
          if (wx >= -0.64 && wx <= 0.64 && z <= 2.15) return 0;
          if (wx >= -2.42 && wx <= -1.24 && z >= 1.05 && z <= 2.20) return 0;
          if (z <= 0.85) {
            return b.shade(cream, 2.5, wx, z, 0.06);
          }
          if (z <= 0.92) {
            return e.rgb(218, 206, 184);
          }
          return b.shade(coral, 2.6, wx, z, 0.10);
        },
      );
      // Terracotta barrel-tile roof eaves along North facade top
      b.planeFace(
        [-outerW, -outerD - 0.14, 2.42],
        [outerW * 2, 0.0, 0.0],
        [0.0, 0.44, 0.40],
        (u, v, _, _) {
          final barrel = ((u * 26).floor() & 1) == 0;
          final tone = barrel ? const [198, 102, 68] : const [174, 84, 54];
          return b.shade(tone, 2.6 + v * 0.6, u * 10, v * 4, 0.12);
        },
      );
      b.fastBlock(-outerW, -outerD, 2.42, outerW, -halfD, 2.52, const [
        228,
        214,
        190,
      ]);

      // Colonial mahogany front door
      b.fastBlock(-0.72, -halfD - 0.04, 0.0, -0.62, -halfD + 0.04, 2.22, cream);
      b.fastBlock(0.62, -halfD - 0.04, 0.0, 0.72, -halfD + 0.04, 2.22, cream);
      b.fastBlock(-0.72, -halfD - 0.04, 2.13, 0.72, -halfD + 0.04, 2.24, cream);
      b.planeFace(
        [-0.62, -halfD - 0.02, 0.0],
        [1.24, 0.0, 0.0],
        [0.0, 0.0, 2.13],
        (u, v, _, _) {
          if (v > 0.82) {
            // Transom fanlight
            final mullion = (u - 0.5).abs() < 0.04 || v > 0.96 || v < 0.85;
            return mullion ? e.rgb(240, 232, 214) : e.rgb(198, 224, 238);
          }
          final panel =
              ((u > 0.14 && u < 0.44) || (u > 0.56 && u < 0.86)) &&
              ((v > 0.10 && v < 0.36) || (v > 0.44 && v < 0.74));
          final c = panel ? const [116, 60, 36] : const [140, 74, 44];
          return b.shade(c, 2.3, u * 4, v * 4, 0.08);
        },
      );
      // Brass doorknob
      b.fastBlock(0.42, -halfD - 0.01, 0.96, 0.49, -halfD + 0.05, 1.04, const [
        226,
        188,
        82,
      ]);

      // West facade colonial window with teal shutters
      const wx0 = -2.42;
      const wx1 = -1.24;
      const wz0 = 1.05;
      const wz1 = 2.20;
      final isNight = block == TownTimeBlock.night;
      final isEvening = block == TownTimeBlock.evening;
      b.planeFace(
        [wx0, -halfD - 0.10, wz0],
        [wx1 - wx0, 0.0, 0.0],
        [0.0, 0.0, wz1 - wz0],
        (u, v, _, _) {
          if (isNight) return e.rgb(34, 48, 76);
          if (isEvening) return e.rgb(212, 152, 114);
          final sheen = (u - v).abs() < 0.12;
          return sheen ? e.rgb(186, 228, 246) : e.rgb(122, 186, 224);
        },
      );
      b.fastBlock(
        wx0 - 0.04,
        -halfD - 0.05,
        wz0 - 0.04,
        wx1 + 0.04,
        -halfD + 0.02,
        wz0 + 0.04,
        cream,
      );
      b.fastBlock(
        wx0 - 0.04,
        -halfD - 0.05,
        wz1 - 0.04,
        wx1 + 0.04,
        -halfD + 0.02,
        wz1 + 0.04,
        cream,
      );
      b.fastBlock(
        wx0 - 0.04,
        -halfD - 0.05,
        wz0,
        wx0 + 0.04,
        -halfD + 0.02,
        wz1,
        cream,
      );
      b.fastBlock(
        wx1 - 0.04,
        -halfD - 0.05,
        wz0,
        wx1 + 0.04,
        -halfD + 0.02,
        wz1,
        cream,
      );
      final wcx = (wx0 + wx1) * 0.5;
      final wcz = (wz0 + wz1) * 0.5;
      b.fastBlock(
        wcx - 0.02,
        -halfD - 0.04,
        wz0,
        wcx + 0.02,
        -halfD + 0.02,
        wz1,
        cream,
      );
      b.fastBlock(
        wx0,
        -halfD - 0.04,
        wcz - 0.02,
        wx1,
        -halfD + 0.02,
        wcz + 0.02,
        cream,
      );
      // Teal louvered shutters
      for (final sx0 in [wx0 - 0.24, wx1 + 0.02]) {
        b.fastBlock(
          sx0,
          -halfD - 0.02,
          wz0,
          sx0 + 0.22,
          -halfD + 0.04,
          wz1,
          const [56, 144, 138],
        );
      }
    } else {
      // North cutaway plinth split around door_to_living
      b.fastBlock(-outerW, -outerD, 0.0, -0.64, -halfD, 0.14, capColor);
      b.fastBlock(0.64, -outerD, 0.0, outerW, -halfD, 0.14, capColor);
    }

    // Window flower box always visible at North-West porch edge (for all 4 corners)
    b.fastBlock(-2.42, -2.56, 0.0, -1.24, -2.34, 0.34, const [184, 96, 64]);
    b.fastBlock(-2.36, -2.52, 0.34, -1.30, -2.38, 0.40, const [82, 58, 42]);
    for (final fx in const [-2.22, -1.96, -1.70, -1.44]) {
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.44, 0.42, 0.11, (nx, ny, nz) {
        final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(66 * l, 148 * l, 62 * l);
      });
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.50, 0.06, (nx, ny, nz) {
        final l = 0.7 + 0.3 * nz;
        return e.rgb(242 * l, 108 * l, 128 * l);
      });
    }

    // Welcome mat inside front door (visible in all 4 corners)
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: -0.64,
      y0: -2.56,
      x1: 0.64,
      y1: -2.14,
    );

    // Porch balustrades & slim corner posts on West & East edges (wy: -2.50..-0.35)
    void drawPorchRail(double x0, double x1, bool tall) {
      final topZ = tall ? 0.72 : 0.22;
      b.fastBlock(x0, -2.50, 0.0, x1, -0.35, 0.12, cream);
      if (!tall) return;
      b.fastBlock(x0, -2.50, 0.64, x1, -0.35, topZ, cream);
      for (var by = -2.30; by <= -0.55; by += 0.30) {
        b.fastBlock(
          x0 + 0.03,
          by - 0.03,
          0.12,
          x1 - 0.03,
          by + 0.03,
          0.64,
          cream,
        );
      }
    }

    drawPorchRail(-outerW, -halfW, !westVisible);
    drawPorchRail(halfW, outerW, !eastVisible);

    // West & East porch corner posts matching balustrade-post height with terracotta caps.
    const postCap = [186, 98, 66];
    b.fastBlock(-2.98, -0.56, 0.0, -2.74, -0.32, 0.88, cream);
    b.fastBlock(-3.00, -0.58, 0.88, -2.72, -0.30, 0.96, postCap);
    b.fastBlock(2.74, -0.56, 0.0, 2.98, -0.32, 0.88, cream);
    b.fastBlock(2.72, -0.58, 0.88, 3.00, -0.30, 0.96, postCap);

    // Low garden boundary curbs along West & East yard edges (wy: -0.35..+2.60)
    b.fastBlock(-outerW, -0.35, 0.0, -halfW, outerD, 0.16, const [
      212,
      198,
      174,
    ]);
    b.fastBlock(halfW, -0.35, 0.0, outerW, outerD, 0.16, const [212, 198, 174]);

    // South gate posts & wrought-iron fence flanking exit_to_town_map
    for (final gx in const [-1.04, 1.04]) {
      b.fastBlock(gx - 0.12, 2.34, 0.0, gx + 0.12, 2.58, 0.78, cream);
      b.fastBlock(gx - 0.14, 2.32, 0.78, gx + 0.14, 2.60, 0.88, postCap);
    }
    const iron = [54, 58, 66];
    b.fastBlock(-outerW, 2.44, 0.0, -1.16, 2.52, 0.10, const [212, 198, 174]);
    b.fastBlock(1.16, 2.44, 0.0, outerW, 2.52, 0.10, const [212, 198, 174]);
    b.fastBlock(-halfW + 0.12, 2.46, 0.56, -1.04, 2.50, 0.61, iron);
    b.fastBlock(1.04, 2.46, 0.56, halfW - 0.12, 2.50, 0.61, iron);
    for (var fx = -halfW + 0.12; fx <= -1.24; fx += 0.34) {
      b.fastBlock(fx, 2.46, 0.10, fx + 0.04, 2.50, 0.56, iron);
    }
    for (var fx = 1.24; fx <= halfW - 0.16; fx += 0.34) {
      b.fastBlock(fx, 2.46, 0.10, fx + 0.04, 2.50, 0.56, iron);
    }
    b.fastBlock(halfW - 0.16, 2.46, 0.10, halfW - 0.12, 2.50, 0.56, iron);

    // Exit to town map sidewalk threshold mat
    TownRoom3dRenderer.drawDoorwayMat(
      e,
      b,
      x0: -0.92,
      y0: 2.20,
      x1: 0.92,
      y1: 2.60,
      borderRgb: const [128, 114, 98],
      stripeA: const [196, 180, 154],
      stripeB: const [218, 204, 178],
    );
  }

  void _drawPropsAndTargets(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    final northVisible = e.cameraFacing(0, 1) > 0;

    // 1. Doorway door_to_living (registered before ta_fh_front_door so free-tap triggers doorway flow)
    final doorBox = northVisible
        ? e.projectBox(
            const (x: -0.64, y: -2.64, z: 0.0),
            const (x: 0.64, y: -2.46, z: 2.15),
          )
        : e.projectBox(
            const (x: -0.64, y: -2.56, z: 0.0),
            const (x: 0.64, y: -2.14, z: 0.32),
          );
    out.add(
      Town3dHitTarget(
        id: 'door_to_living',
        doorwayId: 'door_to_living',
        box: doorBox,
        worldCenter: const (x: 0.0, y: -2.50, z: 0.0),
        standPoint: standAtWorld(0.0, -2.18),
        smallThreshold: smallHitThreshold,
      ),
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_door',
        touchAreaId: 'ta_fh_front_door',
        itemId: 'item_door',
        box: doorBox,
        worldCenter: const (x: 0.0, y: -2.50, z: 0.0),
        standPoint: standAtWorld(0.0, -1.85),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 2. House eaves (SE/SW) or North cutaway plinth sill (NW/NE)
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_house',
        touchAreaId: 'ta_fh_front_house',
        itemId: 'item_house',
        box: northVisible
            ? e.projectBox(
                const (x: -2.60, y: -2.68, z: 2.28),
                const (x: 2.60, y: -2.45, z: 2.82),
              )
            : e.projectBox(
                const (x: 1.55, y: -(halfD + wallT), z: 0.0),
                const (x: 2.65, y: -halfD, z: 0.14),
              ),
        worldCenter: northVisible
            ? const (x: 0.0, y: -2.56, z: 2.42)
            : const (x: 2.10, y: -2.69, z: 0.07),
        standPoint: standAtWorld(0.0, -1.55),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 3. Colonial window + flower box
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_window',
        touchAreaId: 'ta_fh_front_window',
        itemId: 'item_window',
        box: northVisible
            ? e.projectBox(
                const (x: -2.42, y: -2.64, z: 0.0),
                const (x: -1.24, y: -2.34, z: 2.20),
              )
            : e.projectBox(
                const (x: -2.42, y: -2.56, z: 0.0),
                const (x: -1.24, y: -2.34, z: 0.56),
              ),
        worldCenter: const (x: -1.83, y: -2.46, z: 0.40),
        standPoint: standAtWorld(-1.82, -1.65),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 4. Porch console table & freestanding Abuelo/Abuela portrait
    const woodDark = [126, 82, 48];
    const woodTop = [168, 118, 72];
    for (final lx in const [0.94, 1.42]) {
      for (final ly in const [-2.42, -2.14]) {
        b.fastBlock(
          lx - 0.03,
          ly - 0.03,
          0.0,
          lx + 0.03,
          ly + 0.03,
          0.72,
          woodDark,
        );
      }
    }
    b.fastBlock(0.88, -2.48, 0.72, 1.48, -2.08, 0.78, woodTop);
    b.shadowBox(0.88, -2.48, 1.48, -2.08, 0.78, 0.18);
    TownRoom3dRenderer.drawFramedPortrait(
      e,
      b,
      itemId: 'item_grandparent',
      cx: 1.18,
      cy: -2.28,
      z0: 0.78,
      width: 0.46,
      height: 0.56,
      depth: 0.06,
      freestanding: true,
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_grandparent',
        touchAreaId: 'ta_fh_front_grandparent',
        itemId: 'item_grandparent',
        box: e.projectBox(
          const (x: 0.92, y: -2.42, z: 0.76),
          const (x: 1.44, y: -2.14, z: 1.38),
        ),
        worldCenter: const (x: 1.18, y: -2.28, z: 0.78),
        standPoint: standAtWorld(1.18, -1.52),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 5. Porch bistro chair
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_chair',
      touchAreaId: 'ta_fh_front_chair',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: -2.02,
      wy: -1.05,
      floorZ: 0.0,
      facingYaw: 0.0,
      propScale: 0.78,
      angledHeightPx: 118,
      standPoint: standAtWorld(-1.26, -0.95),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: const [166, 114, 70],
    );

    // 6. Round wooden porch side table + 3 drink props
    const legOak = [132, 86, 50];
    const topOak = [184, 130, 82];
    const topSurf = [202, 148, 96];
    for (final lx in const [1.85 - 0.26, 1.85 + 0.26]) {
      for (final ly in const [-0.95 - 0.26, -0.95 + 0.26]) {
        TownRoom3dRenderer.drawFastDrum(
          e,
          b,
          lx,
          ly,
          0.0,
          sideTableTopZ - 0.06,
          0.045,
          legOak,
        );
      }
    }
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.95,
      sideTableTopZ - 0.12,
      sideTableTopZ - 0.05,
      0.50,
      legOak,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.95,
      sideTableTopZ - 0.05,
      sideTableTopZ,
      0.62,
      topOak,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.95,
      sideTableTopZ - 0.014,
      sideTableTopZ,
      0.58,
      topSurf,
    );
    b.shadowBox(1.26, -1.52, 2.44, -0.38, sideTableTopZ, 0.22);

    final drinkStand = standAtWorld(1.15, -0.75);
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_drinking_glass',
      touchAreaId: 'ta_fh_front_drinking_glass',
      itemId: 'item_drinking_glass',
      propId: 'prop_iced_drink',
      wx: 1.46,
      wy: -0.76,
      floorZ: sideTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.28,
      angledHeightPx: 44,
      castShadow: false,
      standPoint: drinkStand,
      fallbackSize: (w: 0.20, d: 0.20, h: 0.28),
      fallbackColor: const [184, 224, 240],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_juice',
      touchAreaId: 'ta_fh_front_juice',
      itemId: 'item_juice',
      propId: 'prop_glass_juice',
      wx: 1.84,
      wy: -1.04,
      floorZ: sideTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.28,
      angledHeightPx: 46,
      castShadow: false,
      standPoint: drinkStand,
      fallbackSize: (w: 0.20, d: 0.20, h: 0.28),
      fallbackColor: const [242, 168, 62],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_water',
      touchAreaId: 'ta_fh_front_water',
      itemId: 'item_water',
      propId: 'prop_water_bottle',
      wx: 2.24,
      wy: -1.06,
      floorZ: sideTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.28,
      angledHeightPx: 50,
      castShadow: false,
      standPoint: drinkStand,
      fallbackSize: (w: 0.20, d: 0.20, h: 0.32),
      fallbackColor: const [148, 206, 238],
    );

    // 7. Exit doorway to town map
    out.add(
      Town3dHitTarget(
        id: 'exit_to_town_map',
        doorwayId: 'exit_to_town_map',
        box: e.projectBox(
          const (x: -0.92, y: 2.20, z: 0.0),
          const (x: 0.92, y: 2.60, z: 0.28),
        ),
        worldCenter: const (x: 0.0, y: 2.40, z: 0.0),
        standPoint: standAtWorld(0.0, 2.35),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 8. Decor props & sculpted garden planter box
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_mailbox',
      propId: 'prop_mailbox',
      wx: 2.38,
      wy: 1.65,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.80,
      angledHeightPx: 118,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_plant_nw',
      propId: 'prop_houseplant',
      wx: -2.46,
      wy: -2.18,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.78,
      angledHeightPx: 108,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_plant_ne',
      propId: 'prop_houseplant',
      wx: 2.52,
      wy: -2.18,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.76,
      angledHeightPx: 106,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_umbrella_stand',
      propId: 'prop_umbrella_stand',
      wx: 0.78,
      wy: -2.30,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.62,
      angledHeightPx: 86,
    );

    // Flowering garden planter box on West lawn
    b.fastBlock(-2.82, 0.40, 0.0, -2.14, 1.60, 0.36, const [184, 98, 66]);
    b.fastBlock(-2.76, 0.46, 0.36, -2.20, 1.54, 0.42, const [84, 58, 40]);
    b.shadowBox(-2.82, 0.40, -2.14, 1.60, 0.42, 0.22);
    for (final gy in const [0.64, 0.98, 1.34]) {
      TownRoom3dRenderer.drawFastSphere(e, -2.48, gy, 0.56, 0.22, (nx, ny, nz) {
        final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(58 * l, 146 * l, 56 * l);
      });
      TownRoom3dRenderer.drawFastSphere(e, -2.42, gy - 0.06, 0.74, 0.09, (
        nx,
        ny,
        nz,
      ) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(242 * l, 86 * l, 108 * l);
      });
      TownRoom3dRenderer.drawFastSphere(e, -2.56, gy + 0.08, 0.70, 0.08, (
        nx,
        ny,
        nz,
      ) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(248 * l, 198 * l, 62 * l);
      });
    }
  }
}
