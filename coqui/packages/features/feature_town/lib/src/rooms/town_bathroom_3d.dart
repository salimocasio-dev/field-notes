import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_bathroom`.
final class TownBathroom3dScene extends Town3dRoomScene {
  TownBathroom3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 2.9;
  static const double halfD = 2.55;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double vanityTopZ = 0.86;
  static const double caddyTopZ = 0.76;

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
    'mama_spot': (x: 76.0, y: 323.0),
    'sink': (x: 118.0, y: 245.0),
  };

  @override
  String get roomId => 'family_house_bathroom';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-2.86, -2.50, -1.22, -1.00, 'shower_stall'),
    floorSpace.obstacleRect(-0.92, -2.50, 1.58, -1.52, 'vanity'),
    floorSpace.obstacleRect(1.88, -2.50, 2.78, -1.48, 'toilet'),
    floorSpace.obstacleRect(2.10, -0.66, 2.82, 0.50, 'towel_rack'),
    floorSpace.obstacleRect(-2.80, -0.32, -2.10, 0.76, 'bath_caddy_w'),
    floorSpace.obstacleRect(-2.70, 1.24, -2.04, 1.90, 'prop_trash_bin_sw'),
    floorSpace.obstacleRect(1.98, 1.18, 2.70, 1.90, 'prop_houseplant_se'),
  ]);

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) => switch (doorwayId) {
    'door_to_living' => standAtWorld(0.0, 2.24),
    _ => null,
  };

  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch =>
      const (centerX: -0.20, centerY: -0.35, radiusX: 1.40, radiusY: 1.15);

  @override
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.20, wy: -0.40);

  @override
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {
    if (activeFlags.contains('family_bathroom_light_on') ||
        activeFlags.contains('home_item_active_item_lamp')) {
      final mirrorRect = bake.touchRects['ta_fh_bathroom_mirror'];
      if (mirrorRect != null) {
        TownRoomFx.pool(
          e,
          mirrorRect.x + mirrorRect.w * 0.5,
          mirrorRect.y + mirrorRect.h * 0.18,
          68.0,
          const [255, 232, 168],
          squash: 0.55,
          strength: 0.48,
        );
      }
    }

    // Subtle animated water droplets / sparkle glints inside the shower stall.
    final dropXOffsets = const [-0.14, -0.04, 0.06, 0.14];
    for (var i = 0; i < dropXOffsets.length; i++) {
      final phase = ((animTick + i * 2) % 8) / 8.0;
      final wx = -2.26 + dropXOffsets[i];
      final wy = -1.94 + (i.isEven ? -0.08 : 0.08);
      final wz = 1.72 - phase * 1.15;
      final p = e.project(wx, wy, wz);
      final px = p.sx.round();
      final py = p.sy.round();
      if (px >= 1 && px < e.W - 1 && py >= 1 && py < e.H - 1) {
        final c = e.rgb(228, 248, 255);
        final idx = py * e.W + px;
        if (p.d >= e.zb[idx] - 0.12) {
          e.pix[idx] = c;
          e.pix[idx + e.W] = e.rgb(174, 228, 246);
        }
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
    _drawFloorAndMat(e);
    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: halfW,
      halfD: halfD,
      wallT: wallT,
      frontColor: const [86, 118, 122],
      sideColor: const [74, 102, 108],
      marginTone: const [66, 94, 98],
    );
    _drawWalls(e, b);
    _drawSouthDoorway(e, b, block, hitTargets);
    _drawFixturesAndProps(e, b, corner, hitTargets);
  }

  void _drawFloorAndMat(PpEngine e) {
    final b = PpBuild(e);
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);

        // Plush coral-peach & cream cotton woven bath mat in center floor [-0.72..0.72] x [0.22..1.12]
        if (wx >= -0.72 && wx <= 0.72 && wy >= 0.22 && wy <= 1.12) {
          final mu = (wx + 0.72) / 1.44;
          final mv = (wy - 0.22) / 0.90;
          if (mu < 0.06 || mu > 0.94 || mv < 0.08 || mv > 0.92) {
            return e.rgb(212, 108, 92);
          }
          if (mu < 0.14 || mu > 0.86 || mv < 0.18 || mv > 0.82) {
            return e.rgb(246, 236, 214);
          }
          final rib = ((mv * 12.0).floor() & 1) == 0 ? 1.0 : 0.94;
          return e.rgb(232 * rib, 134 * rib, 108 * rib);
        }

        // Bright aqua-seafoam & porcelain-white mosaic tile checkerboard
        const tile = 0.42;
        final tx = ((wx + halfW) / tile).floor();
        final ty = ((wy + halfD) / tile).floor();
        final fx = ((wx + halfW) / tile) - tx;
        final fy = ((wy + halfD) / tile) - ty;
        if (fx < 0.05 || fy < 0.05) {
          return e.rgb(132, 182, 178);
        }
        final isAqua = ((tx + ty) & 1) == 0;
        final base = isAqua ? const [168, 222, 214] : const [238, 246, 244];
        final n = (e.noise(wx * 3.0, wy * 3.0) - 0.5) * 6.0;
        return e.rgb(base[0] + n, base[1] + n, base[2] + n);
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
    if (z <= 0.16) {
      return TownRoom3dRenderer.shade(
        e,
        const [232, 240, 240],
        2.5 + shadeBias,
        along,
        z,
        0.04,
      );
    }
    if (z <= 1.24) {
      final row = ((z - 0.16) / 0.14).floor();
      final fz = ((z - 0.16) / 0.14) - row;
      final offset = row.isEven ? 0.0 : 0.13;
      final fx = ((along + offset) / 0.26) - ((along + offset) / 0.26).floor();
      if (fx < 0.06 || fz < 0.08) {
        return e.rgb(212, 232, 228);
      }
      return TownRoom3dRenderer.shade(
        e,
        const [84, 174, 168],
        2.6 + shadeBias,
        along,
        z,
        0.06,
      );
    }
    if (z <= 2.60) {
      final fx = (along / 0.34) - (along / 0.34).floor();
      final fz = ((z - 1.24) / 0.22) - ((z - 1.24) / 0.22).floor();
      if (fx < 0.035 || fz < 0.045) {
        return e.rgb(218, 228, 228);
      }
      return TownRoom3dRenderer.shade(
        e,
        const [238, 245, 244],
        2.5 + shadeBias,
        along,
        z,
        0.04,
      );
    }
    return TownRoom3dRenderer.shade(
      e,
      const [222, 232, 232],
      2.4 + shadeBias,
      along,
      z,
      0.05,
    );
  }

  void _drawWalls(PpEngine e, PpBuild b) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const capColor = [152, 184, 186];
    const curbH = 0.10;

    final northVisible = e.cameraFacing(0, 1) > 0;
    final southVisible = e.cameraFacing(0, -1) > 0;
    final westVisible = e.cameraFacing(1, 0) > 0;
    final eastVisible = e.cameraFacing(-1, 0) > 0;

    if (northVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) =>
            _wallSurfaceColor(e, b, -halfW + u * (halfW * 2), v * wallH, 0.05),
      );
      b.planeFace([-outerW, -outerD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, outerW, -halfD, curbH, capColor);
    }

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

    if (westVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) =>
            _wallSurfaceColor(e, b, -halfD + u * (halfD * 2), v * wallH, -0.25),
      );
      b.planeFace([-outerW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, -halfW, outerD, curbH, capColor);
    }

    if (eastVisible) {
      b.planeFace(
        [halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) =>
            _wallSurfaceColor(e, b, -halfD + u * (halfD * 2), v * wallH, -0.30),
      );
      b.planeFace([halfW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
    } else {
      b.fastBlock(halfW, -outerD, 0.0, outerW, outerD, curbH, capColor);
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
      y0: 2.15,
      x1: 0.72,
      y1: 2.55,
      borderRgb: const [74, 146, 142],
      stripeA: const [128, 206, 198],
      stripeB: const [242, 248, 246],
    );

    final southVisible = e.cameraFacing(0, -1) > 0;
    if (southVisible) {
      final isNight = block == TownTimeBlock.night;
      b.planeFace(
        [-0.72, halfD + 0.14, 0.0],
        [1.44, 0.0, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.18) {
            return isNight ? e.rgb(66, 54, 52) : e.rgb(196, 152, 104);
          }
          return isNight ? e.rgb(48, 52, 74) : e.rgb(228, 208, 176);
        },
      );
      const jamb = [148, 100, 62];
      b.fastBlock(-0.78, halfD - 0.04, 0.0, -0.68, halfD + 0.16, 2.16, jamb);
      b.fastBlock(0.68, halfD - 0.04, 0.0, 0.78, halfD + 0.16, 2.16, jamb);
      b.fastBlock(-0.78, halfD - 0.04, 2.08, 0.78, halfD + 0.16, 2.18, jamb);
    }

    out.add(
      Town3dHitTarget(
        id: 'door_to_living',
        doorwayId: 'door_to_living',
        box: southVisible
            ? e.projectBox(
                const (x: -0.72, y: halfD - 0.08, z: 0.0),
                const (x: 0.72, y: halfD + 0.14, z: 2.12),
              )
            : e.projectBox(
                const (x: -0.72, y: 2.15, z: 0.0),
                const (x: 0.72, y: 2.55, z: 0.28),
              ),
        worldCenter: const (x: 0.0, y: 2.35, z: 0.0),
        standPoint: standAtWorld(0.0, 2.24),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawFixturesAndProps(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    // 1. Walk-in Shower Stall (NW)
    _drawShowerStall(e, b, out);

    // 2. Vanity Cabinet + Basin Sink + Chrome Faucet + Mirror + Toothbrush/Soap/Comb/Brush
    _drawVanityAndAccessories(e, b, corner, out);

    // 3. Freestanding Chrome & Oak Towel Rack (East wall)
    _drawTowelRack(e, b, out);

    // 4. Central Woven Bath Mat (bathroom)
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_bathroom',
        touchAreaId: 'ta_fh_bathroom_bathroom',
        itemId: 'item_bathroom',
        box: e.projectBox(
          const (x: -0.72, y: 0.22, z: 0.0),
          const (x: 0.72, y: 1.12, z: 0.06),
        ),
        worldCenter: const (x: 0.0, y: 0.67, z: 0.02),
        standPoint: standAtWorld(0.0, 0.72),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 5. Porcelain Toilet + Tissue Box (NE)
    _drawToilet(e, b);
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_tissue_toilet',
      propId: 'prop_tissue_box',
      wx: 2.34,
      wy: -2.26,
      floorZ: 1.04,
      facingYaw: math.pi / 2,
      propScale: 0.30,
      angledHeightPx: 36,
      castShadow: false,
    );

    // 6. West Bath-Side Caddy + Decor Props
    _drawBathCaddy(e, b);
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_medicine_bottle',
      propId: 'prop_medicine_bottle',
      wx: -2.44,
      wy: -0.04,
      floorZ: caddyTopZ,
      facingYaw: 0.0,
      propScale: 0.36,
      angledHeightPx: 44,
      castShadow: false,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_toothbrush_soap',
      propId: 'prop_toothbrush_soap',
      wx: -2.44,
      wy: 0.24,
      floorZ: caddyTopZ,
      facingYaw: 0.0,
      propScale: 0.32,
      angledHeightPx: 38,
      castShadow: false,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_tissue_caddy',
      propId: 'prop_tissue_box',
      wx: -2.44,
      wy: 0.52,
      floorZ: caddyTopZ,
      facingYaw: 0.0,
      propScale: 0.32,
      angledHeightPx: 38,
      castShadow: false,
    );

    // 7. SW Trash Bin & SE Houseplant
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_trash_bin',
      propId: 'prop_trash_bin',
      wx: -2.38,
      wy: 1.56,
      floorZ: 0.0,
      facingYaw: 0.0,
      propScale: 0.64,
      angledHeightPx: 82,
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_houseplant',
      propId: 'prop_houseplant',
      wx: 2.34,
      wy: 1.54,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.74,
      angledHeightPx: 98,
    );
  }

  void _drawShowerStall(PpEngine e, PpBuild b, List<Town3dHitTarget> out) {
    const curbWhite = [242, 248, 248];
    const chrome = [204, 214, 222];
    const chromeDark = [146, 158, 168];

    // Recessed mosaic tray floor (z = 0.04)
    b.planeFace([-2.84, -2.48, 0.04], [1.58, 0.0, 0.0], [0.0, 1.44, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final tx = (u * 8.0).floor();
      final ty = (v * 8.0).floor();
      final fx = (u * 8.0) - tx;
      final fy = (v * 8.0) - ty;
      if (fx < 0.08 || fy < 0.08) return e.rgb(168, 206, 204);
      return ((tx + ty) & 1) == 0 ? e.rgb(198, 236, 232) : e.rgb(236, 246, 246);
    });

    // Raised white shower curb
    b.fastBlock(-2.84, -1.16, 0.0, -1.26, -1.04, 0.16, curbWhite);
    b.fastBlock(-1.38, -2.48, 0.0, -1.26, -1.04, 0.16, curbWhite);

    // Circular chrome drain
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.06,
      -1.76,
      0.04,
      0.055,
      0.11,
      chromeDark,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.06,
      -1.76,
      0.05,
      0.06,
      0.065,
      chrome,
    );

    // Chrome vertical riser pipe, mixer valves, & angled showerhead
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.56,
      -2.22,
      0.85,
      2.12,
      0.032,
      chrome,
    );
    b.fastBlock(-2.59, -2.25, 2.08, -2.28, -2.19, 2.14, chrome);
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.28,
      -2.22,
      1.96,
      2.08,
      0.09,
      chrome,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.56,
      -2.22,
      0.98,
      1.12,
      0.065,
      chromeDark,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.46,
      -2.22,
      1.02,
      1.08,
      0.035,
      chrome,
    );

    // Tucked cream shower curtain rod & soft pleated curtain gather on South-West corner of stall
    b.fastBlock(-2.86, -1.12, 2.04, -1.26, -1.07, 2.09, chrome);
    for (var fold = 0; fold < 4; fold++) {
      final fx0 = -2.82 + fold * 0.085;
      final fx1 = fx0 + 0.065;
      final fy1 = fold.isEven ? -1.08 : -1.12;
      final shadeC = fold.isEven
          ? const [246, 240, 226]
          : const [230, 222, 206];
      b.fastBlock(fx0, -1.28, 0.16, fx1, fy1, 2.04, shadeC);
    }

    // Chrome-framed semi-sheer glass shower partition along wx: -1.32..-1.26, wy: -2.46..-1.36, z: 0.16..2.06
    b.fastBlock(-1.32, -2.46, 0.16, -1.26, -1.36, 0.21, chrome);
    b.fastBlock(-1.32, -2.46, 2.01, -1.26, -1.36, 2.06, chrome);
    b.fastBlock(-1.32, -2.46, 0.16, -1.26, -2.41, 2.06, chrome);
    b.fastBlock(-1.32, -1.41, 0.16, -1.26, -1.36, 2.06, chrome);
    b.planeFace([-1.29, -2.41, 0.21], [0.0, 1.00, 0.0], [0.0, 0.0, 1.80], (
      u,
      v,
      _,
      _,
    ) {
      final glint =
          ((u - v * 0.72).abs() < 0.05) || ((u - v * 0.72 - 0.35).abs() < 0.03);
      if (glint) return e.rgb(232, 248, 252);
      final frost = u < 0.04 || u > 0.96 || v < 0.03 || v > 0.97;
      if (frost) return e.rgb(186, 228, 234);
      final sheer = (((u * 26).floor() + (v * 38).floor()) % 3) == 0;
      return sheer ? e.rgb(174, 224, 230) : 0;
    });

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_shower',
        touchAreaId: 'ta_fh_bathroom_shower',
        itemId: 'item_shower',
        box: e.projectBox(
          const (x: -2.84, y: -2.48, z: 0.0),
          const (x: -1.30, y: -1.18, z: 1.44),
        ),
        worldCenter: const (x: -2.05, y: -1.76, z: 0.85),
        standPoint: standAtWorld(-0.92, -0.78),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawVanityAndAccessories(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    const cabBody = [242, 242, 236];
    const marbleTop = [246, 248, 248];
    const brass = [214, 176, 82];
    const chrome = [204, 214, 222];

    // Vanity cabinet body
    b.fastBlock(-0.86, -2.48, 0.0, 1.52, -1.595, 0.78, cabBody);
    b.planeFace([-0.86, -1.564, 0.0], [2.38, 0.0, 0.0], [0.0, 0.0, 0.78], (
      u,
      v,
      _,
      _,
    ) {
      if (v < 0.12) return e.rgb(198, 206, 206);
      final door = (u * 4.0) - (u * 4.0).floor();
      if (door < 0.04 || door > 0.96 || v > 0.94) {
        return e.rgb(206, 212, 212);
      }
      if ((door - 0.5).abs() < 0.06 && v > 0.62 && v < 0.72) {
        return e.rgb(brass[0], brass[1], brass[2]);
      }
      return b.shade(cabBody, 2.35 + v * 0.15, u, v);
    });

    // Thick marble-white top
    b.fastBlock(-0.88, -2.48, 0.78, 1.54, -1.56, vanityTopZ, marbleTop);
    b.planeFace(
      [-0.88, -2.48, vanityTopZ + 0.004],
      [2.42, 0.0, 0.0],
      [0.0, 0.92, 0.0],
      (u, v, _, _) {
        final vein = (e.noise(u * 6.0, v * 4.0) - 0.5).abs() < 0.04;
        return vein ? e.rgb(218, 226, 228) : e.rgb(246, 248, 248);
      },
    );
    b.shadowBox(-0.88, -2.48, 1.54, -1.56, vanityTopZ, 0.24);

    // Recessed oval porcelain basin (wx: 0.32, wy: -2.00)
    b.planeFace(
      [0.04, -2.22, vanityTopZ + 0.008],
      [0.56, 0.0, 0.0],
      [0.0, 0.44, 0.0],
      (u, v, _, _) {
        final dx = (u - 0.5) * 2.0;
        final dy = (v - 0.5) * 2.0;
        final q = dx * dx + dy * dy;
        if (q > 1.0) return 0;
        if (q > 0.80) return e.rgb(230, 238, 238);
        if (dx * dx + dy * dy < 0.04) return e.rgb(138, 152, 160);
        return e.rgb(186 - q * 20, 212 - q * 16, 218 - q * 14);
      },
    );

    // Arching chrome gooseneck faucet
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      0.32,
      -2.26,
      vanityTopZ,
      1.14,
      0.032,
      chrome,
    );
    b.fastBlock(0.29, -2.28, 1.10, 0.35, -2.06, 1.15, chrome);
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      0.32,
      -2.08,
      1.04,
      1.12,
      0.022,
      chrome,
    );

    // 1. Toothbrush & tumbler (ta_fh_bathroom_tooth)
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -0.46,
      -1.84,
      vanityTopZ,
      vanityTopZ + 0.18,
      0.085,
      const [96, 194, 192],
    );
    b.fastBlock(
      -0.49,
      -1.87,
      vanityTopZ + 0.16,
      -0.43,
      -1.81,
      vanityTopZ + 0.40,
      const [232, 140, 68],
    );
    b.fastBlock(
      -0.49,
      -1.82,
      vanityTopZ + 0.32,
      -0.43,
      -1.76,
      vanityTopZ + 0.40,
      const [248, 248, 246],
    );
    // White-and-blue toothpaste tube beside tumbler
    b.fastBlock(
      -0.375,
      -1.865,
      vanityTopZ,
      -0.285,
      -1.715,
      vanityTopZ + 0.06,
      const [242, 246, 250],
    );
    b.fastBlock(
      -0.365,
      -1.835,
      vanityTopZ + 0.05,
      -0.295,
      -1.745,
      vanityTopZ + 0.07,
      const [68, 148, 214],
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_tooth',
        touchAreaId: 'ta_fh_bathroom_tooth',
        itemId: 'item_tooth',
        box: e.projectBox(
          const (x: -0.55, y: -1.93, z: vanityTopZ),
          const (x: -0.28, y: -1.70, z: 1.28),
        ),
        worldCenter: const (x: -0.415, y: -1.815, z: 1.07),
        standPoint: standAtWorld(-0.42, -1.16),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 2. Soap dish, rose-pink soap bar, & 3 pearly soap bubbles (ta_fh_bathroom_soap)
    b.fastBlock(
      -0.33,
      -2.42,
      vanityTopZ,
      -0.09,
      -2.22,
      vanityTopZ + 0.04,
      const [246, 248, 248],
    );
    b.fastBlock(
      -0.31,
      -2.40,
      vanityTopZ + 0.04,
      -0.11,
      -2.24,
      vanityTopZ + 0.16,
      const [242, 158, 174],
    );
    for (final (bx, by, bz, br) in const [
      (-0.29, -2.20, vanityTopZ + 0.12, 0.040),
      (-0.21, -2.19, vanityTopZ + 0.16, 0.048),
      (-0.11, -2.22, vanityTopZ + 0.11, 0.035),
    ]) {
      TownRoom3dRenderer.drawFastSphere(e, bx, by, bz, br, (nx, ny, nz) {
        final spec = (nx + 0.3).abs() < 0.28 && (ny + 0.3).abs() < 0.28;
        if (spec) return e.rgb(252, 254, 255);
        return e.rgb(218 + nz * 26, 236 + nz * 16, 248);
      });
    }
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_soap',
        touchAreaId: 'ta_fh_bathroom_soap',
        itemId: 'item_soap',
        box: e.projectBox(
          const (x: -0.35, y: -2.46, z: vanityTopZ),
          const (x: -0.07, y: -2.18, z: 1.12),
        ),
        worldCenter: const (x: -0.21, y: -2.32, z: 0.99),
        standPoint: standAtWorld(-0.08, -1.16),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 3. Mirror (Wall mirror in SE/SW when northVisible, prop_mirror_stand in NW/NE)
    final northVisible = e.cameraFacing(0, 1) > 0;
    final mirrorStand = standAtWorld(0.32, -1.16);
    if (northVisible) {
      const frameOak = [148, 98, 60];
      b.fastBlock(-0.24, -halfD, 1.30, 0.88, -halfD + 0.05, 2.26, frameOak);
      b.planeFace(
        [-0.16, -halfD + 0.056, 1.38],
        [0.96, 0.0, 0.0],
        [0.0, 0.0, 0.80],
        (u, v, _, _) {
          final shine =
              (u - v * 0.7 - 0.1).abs() < 0.08 ||
              (u - v * 0.7 - 0.28).abs() < 0.03;
          if (shine) return e.rgb(236, 248, 252);
          return e.rgb(
            e.lerp(174, 206, v),
            e.lerp(218, 238, v),
            e.lerp(228, 244, v),
          );
        },
      );
      // Brass vanity light bar above mirror
      b.fastBlock(0.02, -halfD, 2.31, 0.62, -halfD + 0.08, 2.38, brass);
      for (final lx in const [0.12, 0.32, 0.52]) {
        TownRoom3dRenderer.drawFastSphere(e, lx, -halfD + 0.08, 2.34, 0.045, (
          _,
          _,
          nz,
        ) {
          return e.rgb(252, 238, 176 + nz * 40);
        });
      }
      out.add(
        Town3dHitTarget(
          id: 'ta_fh_bathroom_mirror',
          touchAreaId: 'ta_fh_bathroom_mirror',
          itemId: 'item_mirror',
          box: e.projectBox(
            const (x: -0.24, y: -halfD, z: 1.30),
            const (x: 0.88, y: -halfD + 0.08, z: 2.28),
          ),
          worldCenter: const (x: 0.32, y: -halfD + 0.04, z: 1.78),
          standPoint: mirrorStand,
          smallThreshold: smallHitThreshold,
        ),
      );
    } else {
      placeProp(
        e,
        b,
        corner,
        out,
        id: 'decor_mirror_stand_unused',
        propId: 'prop_mirror_stand',
        wx: 0.32,
        wy: -2.30,
        floorZ: vanityTopZ,
        facingYaw: math.pi / 2,
        propScale: 0.48,
        angledHeightPx: 74,
        castShadow: false,
      );
      out.add(
        Town3dHitTarget(
          id: 'ta_fh_bathroom_mirror',
          touchAreaId: 'ta_fh_bathroom_mirror',
          itemId: 'item_mirror',
          box: e.projectBox(
            const (x: 0.16, y: -2.38, z: vanityTopZ),
            const (x: 0.44, y: -2.24, z: 1.54),
          ),
          worldCenter: const (x: 0.30, y: -2.31, z: 1.20),
          standPoint: mirrorStand,
          smallThreshold: smallHitThreshold,
        ),
      );
    }

    // 4. Wide-tooth ocean-teal comb on white tray (ta_fh_bathroom_comb)
    b.fastBlock(
      0.68,
      -2.26,
      vanityTopZ,
      1.00,
      -2.00,
      vanityTopZ + 0.025,
      const [246, 248, 248],
    );
    const combTeal = [48, 150, 188];
    b.fastBlock(
      0.71,
      -2.22,
      vanityTopZ + 0.025,
      0.97,
      -2.16,
      vanityTopZ + 0.12,
      combTeal,
    );
    for (var i = 0; i < 7; i++) {
      final tx = 0.72 + i * 0.036;
      b.fastBlock(
        tx,
        -2.16,
        vanityTopZ + 0.025,
        tx + 0.020,
        -2.03,
        vanityTopZ + 0.11,
        combTeal,
      );
    }
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_comb',
        touchAreaId: 'ta_fh_bathroom_comb',
        itemId: 'item_comb',
        box: e.projectBox(
          const (x: 0.68, y: -2.28, z: vanityTopZ),
          const (x: 1.00, y: -2.00, z: 1.06),
        ),
        worldCenter: const (x: 0.84, y: -2.14, z: 0.96),
        standPoint: standAtWorld(0.78, -1.16),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 5. Warm-walnut oval paddle hairbrush (ta_fh_bathroom_brush)
    const walnut = [126, 76, 44];
    const cushion = [52, 54, 62];
    const bristle = [242, 236, 218];
    // Handle
    b.fastBlock(
      1.31,
      -2.00,
      vanityTopZ,
      1.37,
      -1.88,
      vanityTopZ + 0.14,
      walnut,
    );
    // Oval paddle back & dark charcoal rubber cushion
    b.fastBlock(
      1.23,
      -2.18,
      vanityTopZ + 0.08,
      1.45,
      -1.98,
      vanityTopZ + 0.25,
      walnut,
    );
    b.fastBlock(
      1.25,
      -2.16,
      vanityTopZ + 0.10,
      1.43,
      -1.96,
      vanityTopZ + 0.26,
      cushion,
    );
    // Ivory bristle grid on top/front
    for (var ix = 0; ix < 3; ix++) {
      for (var iy = 0; iy < 3; iy++) {
        final bx = 1.27 + ix * 0.06;
        final by = -2.13 + iy * 0.06;
        b.fastBlock(
          bx,
          by,
          vanityTopZ + 0.26,
          bx + 0.025,
          by + 0.025,
          vanityTopZ + 0.30,
          bristle,
        );
      }
    }
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_brush',
        touchAreaId: 'ta_fh_bathroom_brush',
        itemId: 'item_brush',
        box: e.projectBox(
          const (x: 1.18, y: -2.20, z: vanityTopZ),
          const (x: 1.50, y: -1.88, z: 1.18),
        ),
        worldCenter: const (x: 1.34, y: -2.04, z: 1.02),
        standPoint: standAtWorld(1.26, -1.16),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawTowelRack(PpEngine e, PpBuild b, List<Town3dHitTarget> out) {
    const oak = [156, 108, 66];
    const chrome = [204, 214, 222];

    // Freestanding chrome & oak frame
    b.fastBlock(2.22, -0.58, 0.0, 2.70, -0.52, 1.26, oak);
    b.fastBlock(2.22, 0.36, 0.0, 2.70, 0.42, 1.26, oak);
    b.fastBlock(2.22, -0.58, 0.18, 2.70, 0.42, 0.24, oak);
    b.fastBlock(2.42, -0.56, 1.20, 2.50, 0.40, 1.28, chrome);

    // Rolled cream spare towel on lower shelf
    b.fastBlock(2.30, -0.44, 0.24, 2.62, 0.28, 0.38, const [246, 236, 214]);

    // Thick draped coral-peach & cream-striped bath towel hanging over top bar
    b.fastBlock(2.36, -0.42, 0.56, 2.56, 0.26, 1.30, const [226, 118, 92]);
    b.planeFace([2.356, -0.42, 0.56], [0.0, 0.68, 0.0], [0.0, 0.0, 0.72], (
      u,
      v,
      _,
      _,
    ) {
      if (v > 0.14 && v < 0.24 || v > 0.74 && v < 0.84) {
        return e.rgb(246, 236, 214);
      }
      return e.rgb(226, 118, 92);
    });
    b.planeFace([2.564, 0.26, 0.56], [0.0, -0.68, 0.0], [0.0, 0.0, 0.72], (
      u,
      v,
      _,
      _,
    ) {
      if (v > 0.14 && v < 0.24 || v > 0.74 && v < 0.84) {
        return e.rgb(246, 236, 214);
      }
      return e.rgb(226, 118, 92);
    });
    b.shadowBox(2.18, -0.60, 2.74, 0.44, 1.26, 0.22);

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_towel',
        touchAreaId: 'ta_fh_bathroom_towel',
        itemId: 'item_towel',
        box: e.projectBox(
          const (x: 2.14, y: -0.62, z: 0.0),
          const (x: 2.78, y: 0.46, z: 1.32),
        ),
        worldCenter: const (x: 2.46, y: -0.08, z: 0.66),
        standPoint: standAtWorld(1.72, -0.08),
        smallThreshold: smallHitThreshold,
      ),
    );
  }

  void _drawToilet(PpEngine e, PpBuild b) {
    const porcelain = [244, 248, 248];
    const porcelainShade = [226, 234, 234];
    const chrome = [204, 214, 222];

    // Pedestal & rounded bowl
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      2.34,
      -1.84,
      0.0,
      0.34,
      0.22,
      porcelainShade,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      2.34,
      -1.82,
      0.30,
      0.46,
      0.28,
      porcelain,
    );
    // Seat ring
    b.planeFace([2.10, -2.06, 0.465], [0.48, 0.0, 0.0], [0.0, 0.48, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final dx = (u - 0.5) * 2.0;
      final dy = (v - 0.5) * 2.0;
      final q = dx * dx + dy * dy;
      if (q > 1.0) return 0;
      if (q > 0.55) return e.rgb(252, 254, 254);
      return e.rgb(174, 214, 218);
    });
    // Cistern tank & chrome flush lever
    b.fastBlock(2.02, -2.44, 0.44, 2.66, -2.10, 1.00, porcelain);
    b.fastBlock(2.00, -2.46, 0.98, 2.68, -2.08, 1.04, porcelainShade);
    b.fastBlock(1.98, -2.26, 0.88, 2.03, -2.16, 0.93, chrome);
    b.shadowBox(1.94, -2.44, 2.74, -1.52, 1.04, 0.22);
  }

  void _drawBathCaddy(PpEngine e, PpBuild b) {
    const legOak = [122, 78, 46];
    const shelfOak = [164, 114, 70];
    const topOak = [196, 142, 92];

    for (final lx in const [-2.70, -2.20]) {
      for (final ly in const [-0.24, 0.68]) {
        b.fastBlock(
          lx - 0.03,
          ly - 0.03,
          0.0,
          lx + 0.03,
          ly + 0.03,
          caddyTopZ - 0.05,
          legOak,
        );
      }
    }
    b.fastBlock(-2.74, -0.26, 0.28, -2.16, 0.70, 0.34, shelfOak);
    b.fastBlock(-2.76, -0.28, caddyTopZ - 0.05, -2.14, 0.72, caddyTopZ, topOak);
    b.shadowBox(-2.76, -0.28, -2.14, 0.72, caddyTopZ, 0.20);
  }
}
