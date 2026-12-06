import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_bedroom`.
final class TownBedroom3dScene extends Town3dRoomScene {
  TownBedroom3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 3.0;
  static const double halfD = 2.6;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double nightstandTopZ = 0.70;
  static const double dresserTopZ = 0.68;
  static const double switchPedestalTopZ = 0.68;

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
    'mama_spot': (x: 76.0, y: 324.0),
    'bed': (x: 86.0, y: 290.0),
    'closet': (x: 162.0, y: 299.0),
  };

  @override
  String get roomId => 'family_house_bedroom';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    for (final o in const [
      (-2.74, -2.50, -0.72, -0.66, 'bed'),
      (-0.60, -2.50, 0.40, -1.66, 'nightstand'),
      (0.62, -2.50, 2.06, -1.78, 'window_dresser'),
      (2.16, -1.86, 2.78, -1.18, 'prop_mirror_stand'),
      (1.88, -0.86, 2.76, 0.04, 'prop_clothes_rack'),
      (2.08, 0.16, 2.74, 1.24, 'clothes_stack_corner'),
      (2.04, 1.46, 2.74, 2.14, 'prop_houseplant_se'),
      (-2.86, 0.24, -2.26, 0.86, 'electricity_stand'),
      (-2.70, 1.40, -2.00, 2.08, 'prop_fan_sw'),
    ])
      floorSpace.obstacleRect(o.$1, o.$2, o.$3, o.$4, o.$5),
  ]);

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) => switch (doorwayId) {
    'door_to_living' => standAtWorld(0.0, 2.28),
    _ => null,
  };

  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch =>
      const (centerX: 1.05, centerY: -0.75, radiusX: 1.50, radiusY: 1.25);

  @override
  ({double wx, double wy})? get ceilingLampPool => const (wx: -0.10, wy: -0.45);

  @override
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {
    if (activeFlags.contains('home_item_active_item_lamp') ||
        activeFlags.contains('family_bedroom_lamp_on')) {
      final lampRect = bake.touchRects['ta_fh_bedroom_lamp'];
      if (lampRect != null) {
        TownRoomFx.pool(
          e,
          lampRect.x + lampRect.w * 0.5,
          lampRect.y + lampRect.h * 0.35,
          68.0,
          const [255, 224, 148],
          strength: 0.58,
        );
      }
    }

    final fanHead = e.project(-2.35, 1.72, 0.58);
    TownRoomFx.fanBlades(e, fanHead.sx, fanHead.sy, 14.0, animTick);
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
    _drawSouthDoorway(e, b, block, hitTargets);
    _drawFurnitureAndProps(e, b, corner, hitTargets);
  }

  void _drawFloorAndRug(PpEngine e) {
    final b = PpBuild(e);
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);

        // Cozy oval braided woven Puerto Rican bedroom rug around (0.15, 0.58)
        final rx = (wx - 0.15) / 1.15;
        final ry = (wy - 0.58) / 0.78;
        final dist = math.sqrt(rx * rx + ry * ry);
        if (dist <= 1.0) {
          final b0 = math.sin(math.atan2(ry, rx) * 22.0 + dist * 16.0) * 5.0;
          const rings = [
            (0.90, 206, 114, 124, 0.6),
            (0.78, 244, 232, 206, 0.4),
            (0.70, 232, 188, 104, 0.4),
            (0.54, 132, 78, 112, 0.5),
            (0.46, 244, 232, 206, 0.4),
            (-1.0, 206, 114, 124, 0.5),
          ];
          for (final (minD, r, g, bl, k) in rings) {
            if (dist > minD) return e.rgb(r + b0 * k, g + b0 * k, bl + b0 * k);
          }
        }

        // Warm honey-amber wood planks
        const plankW = 0.25;
        final col = ((wx + halfW) / plankW).floor();
        final fx = ((wx + halfW) / plankW) - col;
        final wyStag = wy + halfD + (col.isEven ? 0.0 : 0.68);
        final fy = (wyStag / 1.36) - (wyStag / 1.36).floor();
        if (fx < 0.04 || fy < 0.025) return e.rgb(154, 112, 74);
        final base = const [
          [212, 168, 120],
          [198, 152, 106],
          [222, 180, 132],
        ][((col % 3) + 3) % 3];
        final g = (e.noise(wx * 2.2, wy * 9.5) - 0.5) * 12.0;
        return e.rgb(base[0] + g, base[1] + g * 0.85, base[2] + g * 0.7);
      },
    );
    TownRoom3dRenderer.markFloorGround(e);
  }

  int _wallSurfaceColor(
    PpEngine e,
    PpBuild b,
    double along,
    double z,
    double bias,
  ) {
    if (z <= 0.16) {
      return b.shade(const [246, 242, 234], 2.5 + bias, along, z, 0.04);
    }
    if (z <= 0.98) {
      final top = z >= 0.94;
      return b.shade(
        top ? const [248, 244, 236] : const [244, 232, 208],
        (top ? 2.6 : 2.5) + bias,
        along,
        z,
        top ? 0.04 : 0.06,
      );
    }
    if (z <= 2.62) {
      final s = (((along * 5.0).floor()) & 1) == 0 ? 1.0 : 0.96;
      return b.shade(
        [(224 * s).round(), (206 * s).round(), (230 * s).round()],
        2.5 + bias,
        along,
        z,
        0.06,
      );
    }
    return b.shade(const [176, 128, 86], 2.4 + bias, along, z, 0.08);
  }

  void _drawWalls(PpEngine e, PpBuild b, TownTimeBlock block) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const capColor = [164, 126, 94];
    const curbH = 0.10;
    void drawCap(double x, double y, double dx, double dy, double s) =>
        b.planeFace([x, y, wallH], [dx, 0, 0], [
          0,
          dy,
          0,
        ], (u, v, _, _) => b.shade(capColor, s, u, v));

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2), z = v * wallH;
          return (wx >= 0.64 && wx <= 2.04 && z >= 1.18 && z <= 2.34)
              ? 0
              : _wallSurfaceColor(e, b, wx, z, 0.05);
        },
      );
      drawCap(-outerW, -outerD, outerW * 2, wallT, 3.0);
      _drawNorthWindow(e, b, block);
      _drawBedWallShelf(e, b);
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, outerW, -halfD, curbH, capColor);
    }

    if (e.cameraFacing(0, -1) > 0) {
      b.planeFace(
        [-halfW, halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2), z = v * wallH;
          return (wx >= -0.72 && wx <= 0.72 && z <= 2.12)
              ? 0
              : _wallSurfaceColor(e, b, wx, z, -0.10);
        },
      );
      drawCap(-outerW, halfD, outerW * 2, wallT, 3.0);
    } else {
      b.fastBlock(-outerW, halfD, 0.0, -0.72, outerD, curbH, capColor);
      b.fastBlock(0.72, halfD, 0.0, outerW, outerD, curbH, capColor);
    }

    if (e.cameraFacing(1, 0) > 0) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) =>
            _wallSurfaceColor(e, b, -halfW + u * 2 * halfD, v * wallH, -0.25),
      );
      drawCap(-outerW, -outerD, wallT, outerD * 2, 2.9);
      b.fastBlock(-halfW, 0.44, 1.12, -halfW + 0.03, 0.66, 1.42, const [
        244,
        242,
        236,
      ]);
      b.fastBlock(-halfW + 0.02, 0.53, 1.24, -halfW + 0.05, 0.57, 1.32, const [
        214,
        210,
        200,
      ]);
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, -halfW, outerD, curbH, capColor);
    }

    if (e.cameraFacing(-1, 0) > 0) {
      b.planeFace(
        [halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) =>
            _wallSurfaceColor(e, b, -halfD + u * 2 * halfD, v * wallH, -0.30),
      );
      drawCap(halfW, -outerD, wallT, outerD * 2, 2.9);
    } else {
      b.fastBlock(halfW, -outerD, 0.0, outerW, outerD, curbH, capColor);
    }
  }

  void _drawNorthWindow(PpEngine e, PpBuild b, TownTimeBlock block) {
    const wx0 = 0.64;
    const wx1 = 2.04;
    const wz0 = 1.18;
    const wz1 = 2.34;
    const wyGlass = -halfD - 0.12;

    b.planeFace(
      [wx0, wyGlass, wz0],
      [wx1 - wx0, 0.0, 0.0],
      [0.0, 0.0, wz1 - wz0],
      (u, v, _, _) {
        if (block == TownTimeBlock.night) {
          final dx = u - 0.72, dy = v - 0.74, ix = u - 0.77, iy = v - 0.77;
          if (dx * dx + dy * dy < 0.013 && ix * ix + iy * iy > 0.010) {
            return e.rgb(252, 232, 148);
          }
          final star = e.hash((u * 38).truncate(), (v * 30).truncate()) > 0.955;
          return star ? e.rgb(246, 242, 214) : e.rgb(22, 32, 68);
        }
        if (block != TownTimeBlock.evening &&
            v < 0.22 + 0.09 * math.sin(u * 10.0) + 0.05 * math.cos(u * 18.0)) {
          return b.shade(const [72, 134, 68], 2.6, u * 4, v * 4, 0.4);
        }
        final sky = switch (block) {
          TownTimeBlock.evening => const (196, 84, 116, 76, 144, 142),
          TownTimeBlock.afternoon => const (252, 236, 198, 152, 102, 114),
          TownTimeBlock.morning => const (248, 136, 202, 198, 164, 242),
          _ => const (182, 116, 230, 196, 248, 240),
        };
        return e.rgb(
          e.lerp(sky.$1, sky.$2, v),
          e.lerp(sky.$3, sky.$4, v),
          e.lerp(sky.$5, sky.$6, v),
        );
      },
    );

    // White wood window frame & cross muntins
    const frameC = [242, 238, 228],
        fy0 = -halfD - 0.08,
        fy1 = -halfD + 0.02,
        fym = -halfD - 0.02;
    const cx = (wx0 + wx1) * 0.5, cz = (wz0 + wz1) * 0.5;
    for (final r in const [
      (wx0 - 0.05, wz0 - 0.05, wx1 + 0.05, wz0 + 0.04, fy1),
      (wx0 - 0.05, wz1 - 0.03, wx1 + 0.05, wz1 + 0.05, fy1),
      (wx0 - 0.05, wz0, wx0 + 0.04, wz1, fy1),
      (wx1 - 0.04, wz0, wx1 + 0.05, wz1, fy1),
      (cx - 0.025, wz0, cx + 0.025, wz1, fym),
      (wx0, cz - 0.025, wx1, cz + 0.025, fym),
    ]) {
      b.fastBlock(r.$1, fy0, r.$2, r.$3, r.$5, r.$4, frameC);
    }

    // Brass curtain rod & rose-coral pleated side curtains
    b.fastBlock(
      wx0 - 0.22,
      -halfD + 0.02,
      wz1 + 0.08,
      wx1 + 0.22,
      -halfD + 0.06,
      wz1 + 0.12,
      const [212, 174, 82],
    );
    for (final (cx0, cx1) in const [
      (wx0 - 0.18, wx0 + 0.14),
      (wx1 - 0.14, wx1 + 0.18),
    ]) {
      b.fastBlock(
        cx0,
        -halfD + 0.01,
        wz0 - 0.14,
        cx1,
        -halfD + 0.09,
        wz1 + 0.08,
        const [198, 116, 146],
      );
      b.planeFace(
        [cx0, -halfD + 0.094, wz0 - 0.14],
        [cx1 - cx0, 0.0, 0.0],
        [0.0, 0.0, wz1 - wz0 + 0.22],
        (u, v, _, _) {
          final pleat = math.sin(u * math.pi * 6.0) * 14.0;
          return e.rgb(198 + pleat, 116 + pleat * 0.7, 146 + pleat * 0.8);
        },
      );
    }
  }

  void _drawBedWallShelf(PpEngine e, PpBuild b) {
    const shelfWood = [168, 118, 74];
    const bracketWood = [124, 82, 48];
    b.fastBlock(-2.50, -halfD, 1.68, -0.90, -halfD + 0.24, 1.75, shelfWood);
    b.fastBlock(-2.42, -halfD, 1.56, -2.34, -halfD + 0.18, 1.68, bracketWood);
    b.fastBlock(-1.06, -halfD, 1.56, -0.98, -halfD + 0.18, 1.68, bracketWood);
    for (final (x0, x1, h, rgb) in const [
      (-2.36, -2.26, 0.24, [212, 92, 84]),
      (-2.25, -2.14, 0.28, [74, 148, 178]),
      (-2.13, -2.02, 0.22, [228, 176, 68]),
      (-1.36, -1.10, 0.16, [128, 168, 114]),
    ]) {
      b.fastBlock(x0, -halfD + 0.03, 1.75, x1, -halfD + 0.20, 1.75 + h, rgb);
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
      y0: 2.18,
      x1: 0.72,
      y1: 2.60,
      borderRgb: const [134, 84, 62],
      stripeA: const [206, 122, 108],
      stripeB: const [234, 212, 182],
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
      const mah = [126, 66, 40];
      b.fastBlock(-0.78, halfD - 0.04, 0.0, -0.68, halfD + 0.16, 2.16, mah);
      b.fastBlock(0.68, halfD - 0.04, 0.0, 0.78, halfD + 0.16, 2.16, mah);
      b.fastBlock(-0.78, halfD - 0.04, 2.08, 0.78, halfD + 0.16, 2.18, mah);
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
                const (x: -0.72, y: 2.18, z: 0.0),
                const (x: 0.72, y: 2.60, z: 0.28),
              ),
        worldCenter: const (x: 0.0, y: 2.39, z: 0.0),
        standPoint: standAtWorld(0.0, 2.28),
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
    _drawBedAndPillows(e, b, corner, out);
    _drawNightstand(e, b);
    _drawWindowDresser(e, b);
    _drawSwitchPedestal(e, b);

    for (final p in const [
      (
        'lamp',
        'prop_desk_lamp',
        -0.32,
        -2.06,
        nightstandTopZ,
        math.pi / 2,
        0.44,
        62,
        false,
        -0.10,
        -1.32,
        0.28,
        0.28,
        0.42,
        [236, 198, 108],
      ),
      (
        'morning',
        'prop_alarm_clock',
        0.14,
        -2.06,
        nightstandTopZ,
        math.pi / 2,
        0.36,
        46,
        false,
        0.14,
        -1.32,
        0.24,
        0.20,
        0.26,
        [226, 94, 86],
      ),
      (
        'electricity',
        'prop_lightbulb',
        -2.56,
        0.55,
        switchPedestalTopZ,
        0.0,
        0.38,
        50,
        false,
        -1.86,
        0.55,
        0.26,
        0.26,
        0.36,
        [250, 224, 118],
      ),
      (
        'clothes',
        'prop_clothes_rack',
        2.28,
        -0.42,
        0.0,
        math.pi,
        0.96,
        142,
        true,
        1.52,
        -0.42,
        0.64,
        0.86,
        1.48,
        [156, 112, 74],
      ),
    ]) {
      final id = 'ta_fh_bedroom_${p.$1}';
      placeProp(
        e,
        b,
        corner,
        out,
        id: id,
        touchAreaId: id,
        itemId: 'item_${p.$1}',
        propId: p.$2,
        wx: p.$3,
        wy: p.$4,
        floorZ: p.$5,
        facingYaw: p.$6,
        propScale: p.$7,
        angledHeightPx: p.$8,
        castShadow: p.$9,
        standPoint: standAtWorld(p.$10, p.$11),
        fallbackSize: (w: p.$12, d: p.$13, h: p.$14),
        fallbackColor: p.$15,
      );
    }
    _drawTimeFrame(
      e,
      b,
      out,
      'ta_fh_bedroom_afternoon',
      'item_afternoon',
      1.00,
      false,
    );
    _drawTimeFrame(e, b, out, 'ta_fh_bedroom_night', 'item_night', 1.68, true);
    _addBoxTarget(
      e,
      out,
      'ta_fh_bedroom_bedroom',
      'item_bedroom',
      -0.55,
      0.15,
      0.0,
      0.85,
      1.00,
      0.06,
      0.15,
      0.80,
    );
    for (final d in const [
      (
        'decor_mirror_stand',
        'prop_mirror_stand',
        2.44,
        -1.52,
        math.pi,
        0.88,
        126,
      ),
      ('decor_shirt_stack', 'prop_shirt_stack', 2.38, 0.42, math.pi, 0.54, 54),
      ('decor_shoebox', 'prop_shoebox', 2.38, 0.96, math.pi, 0.48, 44),
      ('decor_fan', 'prop_fan', -2.35, 1.72, -math.pi * 0.25, 0.72, 96),
      ('decor_plant', 'prop_houseplant', 2.38, 1.78, math.pi, 0.72, 94),
    ]) {
      placeProp(
        e,
        b,
        corner,
        out,
        id: d.$1,
        propId: d.$2,
        wx: d.$3,
        wy: d.$4,
        floorZ: 0.0,
        facingYaw: d.$5,
        propScale: d.$6,
        angledHeightPx: d.$7,
      );
    }
  }

  void _drawBedAndPillows(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    const mah = [122, 64, 42], mahD = [94, 48, 30], mahT = [152, 84, 54];
    for (final lx in const [-2.62, -0.84]) {
      for (final ly in const [-2.36, -0.78]) {
        b.fastBlock(
          lx - 0.05,
          ly - 0.05,
          0.0,
          lx + 0.05,
          ly + 0.05,
          0.36,
          mahD,
        );
      }
    }
    b.fastBlock(-2.68, -2.42, 0.24, -0.78, -2.26, 1.18, mah);
    b.fastBlock(-2.54, -2.40, 0.42, -0.92, -2.24, 1.06, mahT);
    b.fastBlock(-2.68, -2.42, 1.18, -0.78, -2.26, 1.26, mahT);
    for (final px in const [-2.62, -0.84]) {
      b.fastBlock(px - 0.06, -2.43, 0.24, px + 0.06, -2.25, 1.30, mahD);
      TownRoom3dRenderer.drawFastSphere(e, px, -2.34, 1.34, 0.065, (
        nx,
        ny,
        nz,
      ) {
        final l = 0.58 + 0.42 * math.max(0.0, nx * 0.4 - ny * 0.4 + nz * 0.8);
        return e.rgb(168 * l, 94 * l, 58 * l);
      });
    }
    b.fastBlock(-2.68, -2.30, 0.22, -0.78, -0.72, 0.38, mah);
    b.fastBlock(-2.68, -0.78, 0.22, -0.78, -0.72, 0.62, mahT);
    b.fastBlock(-2.62, -2.26, 0.36, -0.84, -0.76, 0.58, const [246, 240, 224]);
    b.fastBlock(-2.64, -1.72, 0.38, -0.82, -0.74, 0.62, const [204, 102, 88]);
    b.planeFace([-2.64, -1.72, 0.624], [1.82, 0.0, 0.0], [0.0, 0.98, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      if (v < 0.14) return e.rgb(238, 224, 198);
      final g =
          ((u * 8.0) - (u * 8.0).floor() - 0.5).abs() +
          ((v * 5.0) - (v * 5.0).floor() - 0.5).abs();
      if (g < 0.32) return e.rgb(66, 148, 142);
      if (g < 0.42) return e.rgb(236, 192, 108);
      final n = (e.noise(u * 12.0, v * 12.0) - 0.5) * 10.0;
      return e.rgb(212 + n, 108 + n * 0.8, 92 + n * 0.8);
    });
    b.shadowBox(-2.68, -2.42, -0.78, -0.72, 0.58, 0.24);

    // Non-target folded blanket decor near foot of bed
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'decor_blanket_folded',
      propId: 'prop_blanket_folded',
      wx: -1.18,
      wy: -0.96,
      floorZ: 0.62,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 38,
      castShadow: false,
    );

    _addBoxTarget(
      e,
      out,
      'ta_fh_bedroom_bed',
      'item_bed',
      -2.68,
      -1.72,
      0.0,
      -0.78,
      -0.72,
      0.70,
      -0.46,
      -0.45,
    );

    // Two plump crisp 3D pillows at the headboard (wx in [-2.46, -1.00], wy in [-2.22, -1.78], z: 0.58..0.84)
    for (final (px0, px1) in const [(-2.46, -1.78), (-1.68, -1.00)]) {
      b.fastBlock(px0, -2.22, 0.58, px1, -1.78, 0.80, const [248, 244, 232]);
      b.fastBlock(px0 + 0.03, -2.19, 0.79, px1 - 0.03, -1.81, 0.84, const [
        252,
        248,
        238,
      ]);
      b.fastBlock(px0, -1.80, 0.65, px1, -1.77, 0.69, const [188, 166, 206]);
    }

    _addBoxTarget(
      e,
      out,
      'ta_fh_bedroom_pillow',
      'item_pillow',
      -2.46,
      -2.22,
      0.58,
      -1.00,
      -1.94,
      0.86,
      -0.46,
      -1.38,
    );
  }

  void _addBoxTarget(
    PpEngine e,
    List<Town3dHitTarget> out,
    String id,
    String itemId,
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    double sx,
    double sy,
  ) => out.add(
    Town3dHitTarget(
      id: id,
      touchAreaId: id,
      itemId: itemId,
      box: e.projectBox((x: x0, y: y0, z: z0), (x: x1, y: y1, z: z1)),
      worldCenter: (x: (x0 + x1) * 0.5, y: (y0 + y1) * 0.5, z: (z0 + z1) * 0.5),
      standPoint: standAtWorld(sx, sy),
      smallThreshold: smallHitThreshold,
    ),
  );

  void _drawOakChest(
    PpBuild b,
    double x0,
    double y0,
    double x1,
    double y1,
    double topZ,
    double legH,
    double legR,
    double legInset,
    List<int> bodyC,
    List<int> topC, [
    double shadowRadius = 0.22,
  ]) {
    const legOak = [122, 78, 46];
    for (final lx in [x0 + legInset, x1 - legInset]) {
      for (final ly in [y0 + legInset, y1 - legInset]) {
        b.fastBlock(
          lx - legR,
          ly - legR,
          0.0,
          lx + legR,
          ly + legR,
          legH,
          legOak,
        );
      }
    }
    b.fastBlock(x0, y0, legH, x1, y1, topZ - 0.06, bodyC);
    b.fastBlock(
      x0 - 0.02,
      y0 - 0.02,
      topZ - 0.06,
      x1 + 0.02,
      y1 + 0.02,
      topZ,
      topC,
    );
    b.shadowBox(x0 - 0.02, y0 - 0.02, x1 + 0.02, y1 + 0.02, topZ, shadowRadius);
  }

  void _drawNightstand(PpEngine e, PpBuild b) {
    const brass = [224, 186, 84], drawerC = [172, 120, 74];
    _drawOakChest(
      b,
      -0.54,
      -2.42,
      0.34,
      -1.74,
      nightstandTopZ,
      0.14,
      0.03,
      0.04,
      const [156, 106, 64],
      const [188, 134, 86],
    );
    b.fastBlock(-0.48, -1.74, 0.20, 0.28, -1.71, 0.38, drawerC);
    b.fastBlock(-0.48, -1.74, 0.42, 0.28, -1.71, 0.60, drawerC);
    b.fastBlock(-0.14, -1.71, 0.27, -0.06, -1.68, 0.31, brass);
    b.fastBlock(-0.14, -1.71, 0.49, -0.06, -1.68, 0.53, brass);
  }

  void _drawWindowDresser(PpEngine e, PpBuild b) {
    const brass = [224, 186, 84], doorC = [180, 128, 80];
    _drawOakChest(
      b,
      0.68,
      -2.42,
      2.02,
      -1.86,
      dresserTopZ,
      0.12,
      0.03,
      0.04,
      const [164, 114, 70],
      const [196, 142, 92],
    );
    b.fastBlock(0.74, -1.86, 0.18, 1.32, -1.83, 0.56, doorC);
    b.fastBlock(1.38, -1.86, 0.18, 1.96, -1.83, 0.56, doorC);
    b.fastBlock(0.99, -1.83, 0.35, 1.07, -1.80, 0.39, brass);
    b.fastBlock(1.63, -1.83, 0.35, 1.71, -1.80, 0.39, brass);
  }

  void _drawTimeFrame(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    String id,
    String itemId,
    double cx,
    bool isNight,
  ) {
    const cy = -2.14,
        z0 = dresserTopZ,
        hw = 0.21,
        hd = 0.032,
        h = 0.46,
        frameC = [124, 80, 48];
    b.fastBlock(cx - hw, cy - hd, z0, cx + hw, cy + hd, z0 + h, frameC);
    b.fastBlock(
      cx - hw * 0.9,
      cy - hd * 2.2,
      z0,
      cx + hw * 0.9,
      cy + hd * 2.2,
      z0 + 0.036,
      const [96, 62, 36],
    );

    int paintScene(double u, double v) {
      if (u < 0.11 || u > 0.89 || v < 0.11 || v > 0.89) {
        return e.rgb(frameC[0], frameC[1], frameC[2]);
      }
      final mx = (u - 0.11) / 0.78, my = (v - 0.11) / 0.78;
      if (isNight) {
        final dx = mx - 0.56, dy = my - 0.58, idx = mx - 0.64, idy = my - 0.62;
        if (dx * dx + dy * dy < 0.048 && idx * idx + idy * idy > 0.034) {
          return e.rgb(252, 224, 112);
        }
        final star =
            ((mx - 0.22).abs() < 0.03 && (my - 0.74).abs() < 0.03) ||
            ((mx - 0.78).abs() < 0.03 && (my - 0.34).abs() < 0.03) ||
            ((mx - 0.28).abs() < 0.025 && (my - 0.38).abs() < 0.025) ||
            e.hash((mx * 24).truncate(), (my * 24).truncate()) > 0.94;
        if (star) return e.rgb(248, 246, 224);
        if (my < 0.18) return e.rgb(34, 48, 72);
        return e.rgb(
          e.lerp(36, 18, my),
          e.lerp(48, 26, my),
          e.lerp(96, 64, my),
        );
      }
      if (my < 0.26 + 0.10 * math.sin(mx * math.pi * 2.0)) {
        return e.rgb(74, 134, 68);
      }
      final sdx = mx - 0.52, sdy = my - 0.62;
      if (sdx * sdx + sdy * sdy < 0.046) return e.rgb(254, 232, 92);
      return e.rgb(
        e.lerp(250, 244, my),
        e.lerp(182, 132, my),
        e.lerp(88, 98, my),
      );
    }

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([cx - hw, cy + hd + 0.006, z0], [hw * 2, 0.0, 0.0], [
        0.0,
        0.0,
        h,
      ], (u, v, _, _) => paintScene(u, v));
    }
    if (e.cameraFacing(0, -1) > 0) {
      b.planeFace([cx + hw, cy - hd - 0.006, z0], [-hw * 2, 0.0, 0.0], [
        0.0,
        0.0,
        h,
      ], (u, v, _, _) => paintScene(u, v));
    }
    _addBoxTarget(
      e,
      out,
      id,
      itemId,
      cx - 0.22,
      cy - 0.10,
      z0,
      cx + 0.22,
      cy + 0.10,
      z0 + 0.48,
      cx,
      -1.44,
    );
  }

  void _drawSwitchPedestal(PpEngine e, PpBuild b) {
    const plateC = [244, 242, 236], toggleC = [208, 204, 194];
    _drawOakChest(
      b,
      -2.80,
      0.30,
      -2.32,
      0.80,
      switchPedestalTopZ,
      0.12,
      0.025,
      0.02,
      const [164, 114, 70],
      const [196, 142, 92],
      0.20,
    );
    b.fastBlock(-2.64, 0.79, 0.28, -2.48, 0.82, 0.50, plateC);
    b.fastBlock(-2.58, 0.81, 0.36, -2.54, 0.84, 0.42, toggleC);
    b.fastBlock(-2.64, 0.28, 0.28, -2.48, 0.31, 0.50, plateC);
    b.fastBlock(-2.58, 0.26, 0.36, -2.54, 0.29, 0.42, toggleC);
    b.fastBlock(-2.33, 0.47, 0.28, -2.30, 0.63, 0.50, plateC);
    b.fastBlock(-2.31, 0.53, 0.36, -2.28, 0.57, 0.42, toggleC);
  }
}
