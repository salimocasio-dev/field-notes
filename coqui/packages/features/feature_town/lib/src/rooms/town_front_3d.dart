import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_art.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_front`.
final class TownFront3dScene extends Town3dRoomScene {
  TownFront3dScene({super.pointPack, super.angledPropPack});

  static const double halfW = 3.0;
  static const double halfD = 2.6;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double sideTableTopZ = 0.76;

  static const double _wx0 = -2.42;
  static const double _wx1 = -1.24;
  static const double _wz0 = 1.05;
  static const double _wz1 = 2.20;

  Sprite? _windowGuestSprite;

  /// Sets a transient sprite to render behind the open colonial window panes
  /// during the current frame's `drawDynamicPreActors` pass.
  void setWindowGuestSprite(Sprite? sprite) {
    _windowGuestSprite = sprite;
  }

  /// Projected screen rectangle of the open colonial window pane opening.
  TownPicRect? windowOpeningScreenRect(Town3dCornerBake bake) {
    if (bake.corner != TownRoomCorner.se && bake.corner != TownRoomCorner.sw) {
      return null;
    }
    final box = bake.engine.projectBox(
      const (x: _wx0 + 0.04, y: -halfD - 0.08, z: _wz0 + 0.04),
      const (x: _wx1 - 0.04, y: -halfD, z: _wz1 - 0.04),
    );
    final w = math.max(1.0, box.maxX - box.minX);
    final h = math.max(1.0, box.maxY - box.minY);
    return (
      x: box.minX.clamp(0.0, bake.engine.W - 1.0),
      y: box.minY.clamp(0.0, bake.engine.H - 1.0),
      w: w,
      h: h,
    );
  }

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

  static TownPoint _toLayout(double wx, double wy) {
    final l = floorSpace.toLayout(wx, wy);
    return (x: l.x, y: l.y);
  }

  static final Map<String, TownPoint> safeSpots = Map.unmodifiable({
    'spawn': (x: 108.0, y: 332.0),
    'mama_spot': (x: 68.0, y: 318.0),
    'balcony_chair': (x: 68.0, y: 248.0),
    'guest_abuela_spot': _toLayout(-0.34, -1.66),
    'abuela_door_spot': _toLayout(-0.56, -1.96),
    'abuela_window_spot': _toLayout(-1.83, -2.30),
    'mama_rail_spot': _toLayout(-2.12, -1.60),
    'mama_flowers_spot': _toLayout(-1.55, 0.90),
    'mama_window_chat_spot': _toLayout(-1.75, -1.62),
    'chair_mama_spot': _toLayout(0.46, -0.91),
    'chair_kid_spot': _toLayout(1.36, -2.04),
  });

  @override
  String get roomId => 'family_house_front';

  @override
  Town3dFloorSpace get roomFloorSpace => floorSpace;

  @override
  Map<String, TownPoint> get roomSafeSpots => safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-2.90, -2.26, -2.38, -1.72, 'plant_small_pot_1'),
    floorSpace.obstacleRect(0.60, -2.52, 0.94, -2.08, 'prop_umbrella_stand'),
    floorSpace.obstacleRect(2.20, -2.50, 2.84, -1.88, 'plant_small_pot_2'),
    floorSpace.obstacleRect(1.59, -2.34, 2.11, -1.82, 'prop_bistro_chair'),
    floorSpace.obstacleRect(0.64, -1.17, 1.16, -0.65, 'prop_bistro_chair_2'),
    floorSpace.obstacleRect(1.36, -1.40, 2.34, -0.42, 'porch_side_table'),
    floorSpace.obstacleRect(-2.36, -2.58, -1.22, -2.32, 'plant_window_box'),
    floorSpace.obstacleRect(-2.86, 0.35, -2.10, 1.65, 'plant_big_planter'),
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
    final b = PpBuild(e);
    final northVisible = e.cameraFacing(0, 1) > 0;

    // 1. Open front door warm indoor glow.
    if (activeFlags.contains('family_front_door_open')) {
      if (northVisible) {
        b.planeFace([-0.54, -2.50, 0.04], [1.08, 0.0, 0.0], [0.0, 0.0, 1.96], (
          u,
          v,
          _,
          _,
        ) {
          final glow = 0.86 + 0.14 * (1.0 - v);
          return e.rgb(252 * glow, 214 * glow, 134 * glow);
        });
        b.fastBlock(-0.60, -2.52, 0.04, -0.50, -2.04, 1.98, const [
          124,
          68,
          42,
        ]);
      } else {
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

    // 2. Colonial window interior, optional Abuela behind glass, and shutters.
    if (northVisible) {
      _drawDynamicWindowAndShutters(
        e,
        b,
        bake,
        shuttersClosed: activeFlags.contains('porch_shutters_closed'),
      );
    }

    // 3. Four dynamic plants (drooping olive-yellow vs blooming colorful flowers).
    _drawDynamicPlantWindowBox(
      e,
      drooping: activeFlags.contains('porch_plant_plant_window_box_drooping'),
    );
    _drawDynamicPlantBigPlanter(
      e,
      drooping: activeFlags.contains('porch_plant_plant_big_planter_drooping'),
    );
    _drawDynamicPottedPlant(
      e,
      wx: -2.64,
      wy: -1.98,
      drooping: activeFlags.contains('porch_plant_plant_small_pot_1_drooping'),
    );
    _drawDynamicPottedPlant(
      e,
      wx: 2.52,
      wy: -2.18,
      drooping: activeFlags.contains('porch_plant_plant_small_pot_2_drooping'),
    );

    // 4. Three dynamic drink props on porch_side_table.
    if (!activeFlags.contains('porch_thing_held_porch_water_glass')) {
      final hasWater = activeFlags.contains('porch_water_glass_water');
      _drawDynamicGlass(
        e,
        b,
        wx: 1.54,
        wy: -1.12,
        z0: sideTableTopZ,
        liquidRgb: hasWater ? const [64, 166, 236] : null,
      );
    }
    if (!activeFlags.contains('porch_thing_held_porch_mama_juice')) {
      final List<int>? juiceRgb;
      if (activeFlags.contains('porch_mama_juice_water')) {
        juiceRgb = const [64, 166, 236];
      } else if (activeFlags.contains('porch_mama_juice_empty')) {
        juiceRgb = null;
      } else {
        juiceRgb = const [246, 152, 34];
      }
      _drawDynamicGlass(
        e,
        b,
        wx: 1.85,
        wy: -0.64,
        z0: sideTableTopZ,
        liquidRgb: juiceRgb,
      );
    }
    if (!activeFlags.contains('porch_thing_held_porch_water_bottle')) {
      final int poursLeft;
      if (activeFlags.contains('porch_water_pours_0')) {
        poursLeft = 0;
      } else if (activeFlags.contains('porch_water_pours_1')) {
        poursLeft = 1;
      } else if (activeFlags.contains('porch_water_pours_2')) {
        poursLeft = 2;
      } else {
        poursLeft = 3;
      }
      _drawDynamicWaterBottle(
        e,
        b,
        wx: 2.16,
        wy: -1.12,
        z0: sideTableTopZ,
        poursLeft: poursLeft,
      );
    }
  }

  void _drawDynamicWindowAndShutters(
    PpEngine e,
    PpBuild b,
    Town3dCornerBake bake, {
    required bool shuttersClosed,
  }) {
    const cream = [242, 232, 212];
    const teal = [56, 144, 138];
    const tealDark = [38, 104, 98];
    const tealLight = [84, 174, 168];
    const seamDark = [28, 62, 60];
    final wcx = (_wx0 + _wx1) * 0.5;
    final wcz = (_wz0 + _wz1) * 0.5;
    final isNight = bake.block == TownTimeBlock.night;
    final isEvening = bake.block == TownTimeBlock.evening;

    if (shuttersClosed) {
      // Two closed teal louvered shutter panels covering the entire window.
      b.fastBlock(
        _wx0,
        -halfD - 0.04,
        _wz0,
        wcx - 0.015,
        -halfD + 0.05,
        _wz1,
        teal,
      );
      b.fastBlock(
        wcx + 0.015,
        -halfD - 0.04,
        _wz0,
        _wx1,
        -halfD + 0.05,
        _wz1,
        teal,
      );
      // Center seam
      b.fastBlock(
        wcx - 0.015,
        -halfD - 0.03,
        _wz0,
        wcx + 0.015,
        -halfD + 0.06,
        _wz1,
        seamDark,
      );
      // Crisp horizontal louver slats
      for (var sz = _wz0 + 0.12; sz <= _wz1 - 0.10; sz += 0.14) {
        b.fastBlock(
          _wx0 + 0.06,
          -halfD - 0.02,
          sz,
          wcx - 0.06,
          -halfD + 0.06,
          sz + 0.03,
          tealDark,
        );
        b.fastBlock(
          _wx0 + 0.06,
          -halfD - 0.02,
          sz + 0.03,
          wcx - 0.06,
          -halfD + 0.06,
          sz + 0.05,
          tealLight,
        );
        b.fastBlock(
          wcx + 0.06,
          -halfD - 0.02,
          sz,
          _wx1 - 0.06,
          -halfD + 0.06,
          sz + 0.03,
          tealDark,
        );
        b.fastBlock(
          wcx + 0.06,
          -halfD - 0.02,
          sz + 0.03,
          _wx1 - 0.06,
          -halfD + 0.06,
          sz + 0.05,
          tealLight,
        );
      }
      return;
    }

    // Open window: warm interior backdrop + optional Abuela behind panes + mullions + swung-open shutters.
    b.planeFace(
      [_wx0, -halfD - 0.10, _wz0],
      [_wx1 - _wx0, 0.0, 0.0],
      [0.0, 0.0, _wz1 - _wz0],
      (u, v, _, _) {
        if (isNight) return e.rgb(198, 154, 96);
        if (isEvening) return e.rgb(232, 184, 128);
        final warm = 0.84 + 0.16 * (1.0 - v);
        return e.rgb(238 * warm, 212 * warm, 166 * warm);
      },
    );

    final guest = _windowGuestSprite;
    final winRect = windowOpeningScreenRect(bake);
    if (guest != null && winRect != null) {
      _blitGuestInWindow(e, guest, winRect);
    }

    // Mullion crossbars in front of Abuela so she sits inside the window.
    b.fastBlock(
      wcx - 0.02,
      -halfD - 0.04,
      _wz0,
      wcx + 0.02,
      -halfD + 0.03,
      _wz1,
      cream,
    );
    b.fastBlock(
      _wx0,
      -halfD - 0.04,
      wcz - 0.02,
      _wx1,
      -halfD + 0.03,
      wcz + 0.02,
      cream,
    );

    // Two teal shutters swung open on the left & right flanks.
    for (final sx0 in [_wx0 - 0.24, _wx1 + 0.02]) {
      b.fastBlock(
        sx0,
        -halfD - 0.02,
        _wz0,
        sx0 + 0.22,
        -halfD + 0.05,
        _wz1,
        teal,
      );
      for (var sz = _wz0 + 0.14; sz <= _wz1 - 0.12; sz += 0.16) {
        b.fastBlock(
          sx0 + 0.03,
          -halfD - 0.01,
          sz,
          sx0 + 0.19,
          -halfD + 0.06,
          sz + 0.03,
          tealDark,
        );
      }
    }
  }

  void _blitGuestInWindow(PpEngine e, Sprite guest, TownPicRect winRect) {
    // Draw Abuela's upper torso + head (top ~65% of her sprite) centered in winRect.
    final cropH = math.max(1, (guest.h * 0.65).round());
    final scale = math.min(
      (winRect.w * 0.88) / math.max(1, guest.w),
      (winRect.h * 0.94) / cropH,
    );
    final dstW = math.max(1, (guest.w * scale).round());
    final dstH = math.max(1, (cropH * scale).round());
    final left = (winRect.x + (winRect.w - dstW) * 0.5).round();
    final top = (winRect.y + winRect.h - dstH).round();

    final minX = math.max(0, winRect.x.floor());
    final maxX = math.min(e.W - 1, (winRect.x + winRect.w).ceil());
    final minY = math.max(0, winRect.y.floor());
    final maxY = math.min(e.H - 1, (winRect.y + winRect.h).ceil());

    for (var dy = 0; dy < dstH; dy++) {
      final iy = top + dy;
      if (iy < minY || iy > maxY) continue;
      final sy = math.min(cropH - 1, (dy / scale).floor());
      final srcRow = sy * guest.w;
      final dstRow = iy * e.W;
      for (var dx = 0; dx < dstW; dx++) {
        final ix = left + dx;
        if (ix < minX || ix > maxX) continue;
        final sx = math.min(guest.w - 1, (dx / scale).floor());
        final px = guest.px[srcRow + sx];
        final a = (px >> 24) & 0xFF;
        if (a < 128) continue;
        e.pix[dstRow + ix] = (0xFF000000 | (px & 0x00FFFFFF)) & 0xFFFFFFFF;
      }
    }
  }

  void _drawDynamicPlantWindowBox(PpEngine e, {required bool drooping}) {
    final soil = drooping ? const [166, 146, 114] : const [72, 48, 34];
    final b = PpBuild(e);
    b.fastBlock(-2.36, -2.52, 0.34, -1.30, -2.38, 0.40, soil);
    for (var i = 0; i < 4; i++) {
      final fx = -2.22 + i * 0.26;
      if (drooping) {
        TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.38, 0.10, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
          return e.rgb(142 * l, 144 * l, 66 * l);
        });
      } else {
        TownRoom3dRenderer.drawFastSphere(e, fx, -2.44, 0.45, 0.12, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
          return e.rgb(54 * l, 158 * l, 58 * l);
        });
        final petal = i.isEven ? const [244, 88, 124] : const [250, 202, 58];
        TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.56, 0.065, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.72 + 0.28 * nz;
          return e.rgb(petal[0] * l, petal[1] * l, petal[2] * l);
        });
      }
    }
  }

  void _drawDynamicPlantBigPlanter(PpEngine e, {required bool drooping}) {
    final soil = drooping ? const [168, 148, 116] : const [70, 46, 32];
    final b = PpBuild(e);
    b.fastBlock(-2.76, 0.46, 0.36, -2.20, 1.54, 0.42, soil);
    for (final gy in const [0.64, 0.98, 1.34]) {
      if (drooping) {
        TownRoom3dRenderer.drawFastSphere(e, -2.48, gy, 0.44, 0.18, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
          return e.rgb(138 * l, 140 * l, 64 * l);
        });
      } else {
        TownRoom3dRenderer.drawFastSphere(e, -2.48, gy, 0.58, 0.22, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
          return e.rgb(52 * l, 156 * l, 58 * l);
        });
        TownRoom3dRenderer.drawFastSphere(e, -2.42, gy - 0.06, 0.76, 0.095, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.72 + 0.28 * nz;
          return e.rgb(246 * l, 82 * l, 112 * l);
        });
        TownRoom3dRenderer.drawFastSphere(e, -2.56, gy + 0.08, 0.72, 0.085, (
          nx,
          ny,
          nz,
        ) {
          final l = 0.72 + 0.28 * nz;
          return e.rgb(252 * l, 202 * l, 58 * l);
        });
      }
    }
  }

  void _drawDynamicPottedPlant(
    PpEngine e, {
    required double wx,
    required double wy,
    required bool drooping,
  }) {
    if (drooping) {
      TownRoom3dRenderer.drawFastSphere(e, wx, wy, 0.42, 0.15, (nx, ny, nz) {
        final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(140 * l, 142 * l, 66 * l);
      });
      return;
    }
    TownRoom3dRenderer.drawFastSphere(e, wx, wy, 0.52, 0.19, (nx, ny, nz) {
      final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
      return e.rgb(50 * l, 158 * l, 60 * l);
    });
    TownRoom3dRenderer.drawFastSphere(e, wx - 0.05, wy - 0.04, 0.68, 0.075, (
      nx,
      ny,
      nz,
    ) {
      final l = 0.72 + 0.28 * nz;
      return e.rgb(232 * l, 84 * l, 176 * l);
    });
    TownRoom3dRenderer.drawFastSphere(e, wx + 0.06, wy + 0.05, 0.66, 0.07, (
      nx,
      ny,
      nz,
    ) {
      final l = 0.72 + 0.28 * nz;
      return e.rgb(252 * l, 204 * l, 60 * l);
    });
  }

  void _drawDynamicGlass(
    PpEngine e,
    PpBuild b, {
    required double wx,
    required double wy,
    required double z0,
    required List<int>? liquidRgb,
  }) {
    const glassShell = [208, 230, 240];
    const glassBase = [174, 204, 218];
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0,
      z0 + 0.04,
      0.08,
      glassBase,
    );
    if (liquidRgb != null) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        wx,
        wy,
        z0 + 0.03,
        z0 + 0.21,
        0.075,
        liquidRgb,
      );
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        wx,
        wy,
        z0 + 0.21,
        z0 + 0.24,
        0.082,
        glassShell,
      );
    } else {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        wx,
        wy,
        z0 + 0.04,
        z0 + 0.24,
        0.08,
        glassShell,
      );
    }
  }

  void _drawDynamicWaterBottle(
    PpEngine e,
    PpBuild b, {
    required double wx,
    required double wy,
    required double z0,
    required int poursLeft,
  }) {
    const glassShell = [204, 228, 240];
    const waterBody = [58, 158, 232];
    const capBlue = [48, 126, 206];
    final bodyH = 0.24;
    final fillRatio = (poursLeft / 3.0).clamp(0.0, 1.0);
    final fillTop = z0 + 0.02 + bodyH * fillRatio;

    if (fillRatio > 0) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        wx,
        wy,
        z0,
        fillTop,
        0.088,
        waterBody,
      );
    }
    if (fillRatio < 1.0) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        wx,
        wy,
        fillRatio > 0 ? fillTop : z0,
        z0 + bodyH,
        0.086,
        glassShell,
      );
    }
    // Bottle neck and blue cap
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0 + bodyH,
      z0 + bodyH + 0.07,
      0.042,
      glassShell,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0 + bodyH + 0.07,
      z0 + bodyH + 0.11,
      0.046,
      capBlue,
    );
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
      markGround: true,
    );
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
          if (wx >= _wx0 && wx <= _wx1 && z >= _wz0 && z <= _wz1) return 0;
          if (z <= 0.85) {
            return TownRoom3dRenderer.shade(e, cream, 2.5, wx, z, 0.06);
          }
          if (z <= 0.92) {
            return e.rgb(218, 206, 184);
          }
          return TownRoom3dRenderer.shade(e, coral, 2.6, wx, z, 0.10);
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
          return TownRoom3dRenderer.shade(
            e,
            tone,
            2.6 + v * 0.6,
            u * 10,
            v * 4,
            0.12,
          );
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
            final mullion = (u - 0.5).abs() < 0.04 || v > 0.96 || v < 0.85;
            return mullion ? e.rgb(240, 232, 214) : e.rgb(198, 224, 238);
          }
          final panel =
              ((u > 0.14 && u < 0.44) || (u > 0.56 && u < 0.86)) &&
              ((v > 0.10 && v < 0.36) || (v > 0.44 && v < 0.74));
          final c = panel ? const [116, 60, 36] : const [140, 74, 44];
          return TownRoom3dRenderer.shade(e, c, 2.3, u * 4, v * 4, 0.08);
        },
      );
      // Brass doorknob
      b.fastBlock(0.42, -halfD - 0.01, 0.96, 0.49, -halfD + 0.05, 1.04, const [
        226,
        188,
        82,
      ]);

      // Colonial window outer cream frame (glass & shutters drawn dynamically)
      b.fastBlock(
        _wx0 - 0.04,
        -halfD - 0.05,
        _wz0 - 0.04,
        _wx1 + 0.04,
        -halfD + 0.02,
        _wz0 + 0.04,
        cream,
      );
      b.fastBlock(
        _wx0 - 0.04,
        -halfD - 0.05,
        _wz1 - 0.04,
        _wx1 + 0.04,
        -halfD + 0.02,
        _wz1 + 0.04,
        cream,
      );
      b.fastBlock(
        _wx0 - 0.04,
        -halfD - 0.05,
        _wz0,
        _wx0 + 0.04,
        -halfD + 0.02,
        _wz1,
        cream,
      );
      b.fastBlock(
        _wx1 - 0.04,
        -halfD - 0.05,
        _wz0,
        _wx1 + 0.04,
        -halfD + 0.02,
        _wz1,
        cream,
      );
    } else {
      // North cutaway plinth split around door_to_living
      b.fastBlock(-outerW, -outerD, 0.0, -0.64, -halfD, 0.14, capColor);
      b.fastBlock(0.64, -outerD, 0.0, outerW, -halfD, 0.14, capColor);
    }

    // Window flower box shell at North-West porch edge (foliage drawn dynamically)
    b.fastBlock(-2.42, -2.56, 0.0, -1.24, -2.34, 0.34, const [184, 96, 64]);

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

    // West & East porch corner posts with terracotta caps.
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

    // 1. Doorway door_to_living (registered before ta_fh_front_door)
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

    // 3. Colonial window (plant_window_box sits proud in y in front of the lower sill)
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_window',
        touchAreaId: 'ta_fh_front_window',
        itemId: 'item_window',
        box: northVisible
            ? e.projectBox(
                const (x: _wx0, y: -2.64, z: 0.0),
                const (x: _wx1, y: -2.38, z: 2.20),
              )
            : e.projectBox(
                const (x: _wx0, y: -2.64, z: 0.72),
                const (x: _wx1, y: -2.38, z: 1.35),
              ),
        worldCenter: const (x: -1.83, y: -2.46, z: 0.40),
        standPoint: standAtWorld(-1.82, -1.65),
        smallThreshold: smallHitThreshold,
      ),
    );

    // 4. Two porch bistro chairs beside the round wooden side table
    // Place the secondary chair first so primary `ta_fh_front_chair` owns
    // `bake.itemRects['item_chair']` for highlight/guidance overlays.
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_chair_2',
      touchAreaId: 'ta_fh_front_chair_2',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: 0.90,
      wy: -0.91,
      floorZ: 0.0,
      facingYaw: 0.0,
      propScale: 0.78,
      angledHeightPx: 118,
      standPoint: standAtWorld(0.46, -0.91),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: const [166, 114, 70],
    );
    placeProp(
      e,
      b,
      corner,
      out,
      id: 'ta_fh_front_chair',
      touchAreaId: 'ta_fh_front_chair',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: 1.85,
      wy: -2.08,
      floorZ: 0.0,
      facingYaw: 0.0,
      propScale: 0.78,
      angledHeightPx: 118,
      standPoint: standAtWorld(1.36, -2.04),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: const [166, 114, 70],
    );

    // 5. Round wooden porch side table + hit targets for table & 3 dynamic drinks
    const legOak = [132, 86, 50];
    const topOak = [184, 130, 82];
    const topSurf = [202, 148, 96];
    for (final lx in const [1.85 - 0.22, 1.85 + 0.22]) {
      for (final ly in const [-0.91 - 0.22, -0.91 + 0.22]) {
        TownRoom3dRenderer.drawFastDrum(
          e,
          b,
          lx,
          ly,
          0.0,
          sideTableTopZ - 0.06,
          0.04,
          legOak,
        );
      }
    }
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.91,
      sideTableTopZ - 0.12,
      sideTableTopZ - 0.05,
      0.38,
      legOak,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.91,
      sideTableTopZ - 0.05,
      sideTableTopZ,
      0.47,
      topOak,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      1.85,
      -0.91,
      sideTableTopZ - 0.014,
      sideTableTopZ,
      0.44,
      topSurf,
    );
    b.shadowBox(1.40, -1.36, 2.30, -0.46, sideTableTopZ, 0.22);

    final drinkStand = standAtWorld(1.22, -0.45);
    out.add(
      Town3dHitTarget(
        id: 'porch_side_table',
        touchAreaId: 'porch_side_table',
        itemId: 'item_table',
        box: e.projectBox(
          const (x: 1.38, y: -1.38, z: 0.0),
          const (x: 2.32, y: -0.44, z: sideTableTopZ - 0.02),
        ),
        worldCenter: const (x: 1.85, y: -0.91, z: sideTableTopZ * 0.5),
        standPoint: drinkStand,
        smallThreshold: smallHitThreshold,
      ),
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_drinking_glass',
        touchAreaId: 'ta_fh_front_drinking_glass',
        itemId: 'item_drinking_glass',
        box: e.projectBox(
          const (x: 1.44, y: -1.22, z: sideTableTopZ),
          const (x: 1.64, y: -1.02, z: sideTableTopZ + 0.30),
        ),
        worldCenter: const (x: 1.54, y: -1.12, z: sideTableTopZ + 0.14),
        standPoint: drinkStand,
        smallThreshold: smallHitThreshold,
      ),
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_juice',
        touchAreaId: 'ta_fh_front_juice',
        itemId: 'item_juice',
        box: e.projectBox(
          const (x: 1.75, y: -0.74, z: sideTableTopZ),
          const (x: 1.95, y: -0.54, z: sideTableTopZ + 0.30),
        ),
        worldCenter: const (x: 1.85, y: -0.64, z: sideTableTopZ + 0.14),
        standPoint: drinkStand,
        smallThreshold: smallHitThreshold,
      ),
    );
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_front_water',
        touchAreaId: 'ta_fh_front_water',
        itemId: 'item_water',
        box: e.projectBox(
          const (x: 2.06, y: -1.22, z: sideTableTopZ),
          const (x: 2.26, y: -1.02, z: sideTableTopZ + 0.38),
        ),
        worldCenter: const (x: 2.16, y: -1.12, z: sideTableTopZ + 0.18),
        standPoint: drinkStand,
        smallThreshold: smallHitThreshold,
      ),
    );

    // 6. Exit doorway to town map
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

    // 7. Static decor (mailbox, umbrella stand)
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
      id: 'decor_umbrella_stand',
      propId: 'prop_umbrella_stand',
      wx: 0.78,
      wy: -2.30,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.62,
      angledHeightPx: 86,
    );

    // 8. Four dynamic plants: static pots/planter boxes + hit targets
    out.add(
      Town3dHitTarget(
        id: 'plant_window_box',
        touchAreaId: 'plant_window_box',
        itemId: 'item_plant',
        box: e.projectBox(
          const (x: -2.42, y: -2.56, z: 0.0),
          const (x: -1.24, y: -2.30, z: 0.68),
        ),
        worldCenter: const (x: -1.83, y: -2.43, z: 0.34),
        standPoint: standAtWorld(-1.83, -1.75),
        smallThreshold: smallHitThreshold,
      ),
    );

    b.fastBlock(-2.82, 0.40, 0.0, -2.14, 1.60, 0.36, const [184, 98, 66]);
    b.shadowBox(-2.82, 0.40, -2.14, 1.60, 0.42, 0.22);
    out.add(
      Town3dHitTarget(
        id: 'plant_big_planter',
        touchAreaId: 'plant_big_planter',
        itemId: 'item_plant',
        box: e.projectBox(
          const (x: -2.84, y: 0.38, z: 0.0),
          const (x: -2.12, y: 1.62, z: 0.92),
        ),
        worldCenter: const (x: -2.48, y: 1.00, z: 0.45),
        standPoint: standAtWorld(-1.75, 1.00),
        smallThreshold: smallHitThreshold,
      ),
    );

    // Small terracotta pots NW & NE (foliage drawn dynamically)
    const potBody = [176, 92, 60];
    const potRim = [196, 108, 72];
    for (final pot in const [
      (id: 'plant_small_pot_1', wx: -2.64, wy: -1.98, sx: -2.04, sy: -1.72),
      (id: 'plant_small_pot_2', wx: 2.52, wy: -2.18, sx: 2.02, sy: -1.75),
    ]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        pot.wx,
        pot.wy,
        0.0,
        0.30,
        0.21,
        potBody,
      );
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        pot.wx,
        pot.wy,
        0.28,
        0.35,
        0.24,
        potRim,
      );
      b.shadowBox(
        pot.wx - 0.24,
        pot.wy - 0.24,
        pot.wx + 0.24,
        pot.wy + 0.24,
        0.35,
        0.16,
      );
      out.add(
        Town3dHitTarget(
          id: pot.id,
          touchAreaId: pot.id,
          itemId: 'item_plant',
          box: e.projectBox(
            (x: pot.wx - 0.28, y: pot.wy - 0.28, z: 0.0),
            (x: pot.wx + 0.28, y: pot.wy + 0.28, z: 0.80),
          ),
          worldCenter: (x: pot.wx, y: pot.wy, z: 0.36),
          standPoint: standAtWorld(pot.sx, pot.sy),
          smallThreshold: smallHitThreshold,
        ),
      );
    }
  }
}
