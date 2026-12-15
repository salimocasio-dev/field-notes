import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_sprite.dart';

/// Shared architectural geometry and dynamic lighting/animation hooks for the
/// 5 authored Town 3D rooms (`colmado_interior`, `plaza_square`, `home_living`,
/// `home_kitchen`, `home_doorstep`).

// ---------------------------------------------------------------------------
// 1. Colmado Interior
// ---------------------------------------------------------------------------

/// Static architecture, shelving, cooler, counter, crates, and sculpted foods.
void drawColmadoGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  final northVis = e.cameraFacing(0, 1) > 0;
  final southVis = e.cameraFacing(0, -1) > 0;
  final eastVis = e.cameraFacing(-1, 0) > 0;

  // 3-tier open wooden back-wall grocery shelving (wx: -2.55..1.72, wy: -2.68..-2.28).
  const wood = [152, 98, 56];
  const woodTop = [184, 128, 78];
  const woodDark = [114, 70, 38];
  // Keep the entire rack in front of its backing. Intersecting the backing
  // lets the taller panel paint over the cabinet top beneath the groceries.
  const rackBack = -2.62;
  if (northVis) {
    b.fastBlock(-2.54, -2.68, 0.14, 1.72, rackBack, 2.38, woodDark);
  }
  for (final xPost in const [-2.54, -0.84, 0.04, 0.92, 1.70]) {
    b.fastBlock(
      xPost - 0.04,
      rackBack,
      0.0,
      xPost + 0.04,
      -2.30,
      2.38,
      woodDark,
    );
  }
  b.fastBlock(-2.54, rackBack, 0.0, 1.72, -2.26, 0.76, wood, woodTop);
  for (final zShelf in const [1.34, 1.96]) {
    b.fastBlock(-2.54, rackBack, zShelf, 1.72, -2.28, zShelf + 0.06, woodTop);
  }
  b.fastBlock(-2.56, -2.68, 2.52, 1.74, -2.26, 2.64, const [186, 54, 48]);

  // Central wood-and-tile checkout counter (wx: -1.10..1.10, wy: -1.52..-0.96).
  b.fastBlock(-1.10, -1.52, 0.0, 1.10, -0.96, 0.80, const [68, 134, 122]);
  b.fastBlock(-1.14, -1.56, 0.80, 1.14, -0.92, 0.86, const [238, 228, 206]);

  // West angled wooden produce crates (north & south).
  for (final span in const [(-1.35, -0.05), (0.25, 1.55)]) {
    b.fastBlock(-3.16, span.$1, 0.0, -2.22, span.$2, 0.48, wood, woodTop);
    b.fastBlock(
      -3.14,
      span.$1 + 0.04,
      0.48,
      -2.24,
      span.$2 - 0.04,
      0.54,
      const [124, 82, 44],
    );
  }

  // East glass-front beverage cooler (wx: 2.24..3.18, wy: -2.55..-0.45).
  const coolerBody = [226, 236, 240];
  const coolerInner = [164, 212, 228];
  b.fastBlock(2.26, -2.54, 0.0, 3.16, -0.46, 0.56, coolerBody);
  // Recess the top teal cooler canopy back behind the drink shelf front face
  // so it never occludes top-shelf drinks (`ta_colmado_juice`) or shelf items.
  b.fastBlock(2.68, -2.54, 2.22, 3.16, -0.52, 2.36, const [48, 128, 146]);
  for (final yCol in const [-2.54, -1.52, -0.52]) {
    b.fastBlock(2.26, yCol - 0.025, 0.56, 2.33, yCol + 0.025, 2.16, coolerBody);
  }
  if (eastVis) {
    b.fastBlock(3.04, -2.50, 0.56, 3.16, -0.50, 2.16, coolerInner);
  }
  for (final zCool in const [1.16, 1.76]) {
    b.fastBlock(2.28, -2.50, zCool, 3.12, -0.50, zCool + 0.05, coolerInner);
  }

  // SE supply crate (wx: 2.20..3.10, wy: 0.60..1.40).
  b.fastBlock(2.20, 0.60, 0.0, 3.10, 1.40, 0.52, wood, woodTop);

  // South exit doorway frame + colmado awning strip when south wall faces camera.
  if (southVis) {
    _drawDoorFrame(
      b,
      cx: 0.0,
      wy: 2.80,
      halfSpan: 0.68,
      height: 2.18,
      alongX: true,
      color: woodDark,
    );
    b.fastBlock(-0.95, 2.52, 2.26, 0.95, 2.84, 2.52, const [206, 58, 48]);
    b.fastBlock(-0.90, 2.50, 2.22, 0.90, 2.82, 2.28, const [242, 230, 198]);
  }

  // Sculpted 3D shelf groceries without angled prop sprites.
  _drawColmadoSculptedFoods(e, b);
}

void _drawColmadoSculptedFoods(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  // Middle tier (z = 1.40): chicken, bun, beans, pineapple, lime.
  b.fastBlock(-2.30, -2.56, 1.40, -2.00, -2.38, 1.45, const [236, 228, 212]);
  TownRoom3dRenderer.drawFastSphere(
    e,
    -2.15,
    -2.47,
    1.54,
    0.12,
    (nx, ny, nz) => _litRgb(e, 194, 118, 52, nx, ny, nz),
  );
  b.fastBlock(-1.42, -2.56, 1.40, -1.14, -2.38, 1.49, const [176, 126, 74]);
  for (final bx in const [-1.34, -1.22]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      bx,
      -2.47,
      1.54,
      0.08,
      (nx, ny, nz) => _litRgb(e, 218, 162, 88, nx, ny, nz),
    );
  }
  TownRoom3dRenderer.drawFastDrum(e, b, -0.40, -2.48, 1.40, 1.66, 0.10, const [
    156,
    68,
    52,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, -0.40, -2.48, 1.49, 1.58, 0.105, const [
    238,
    224,
    196,
  ]);
  TownRoom3dRenderer.drawFastSphere(
    e,
    0.48,
    -2.48,
    1.54,
    0.12,
    (nx, ny, nz) => _litRgb(e, 228, 166, 44, nx, ny, nz),
  );
  b.fastBlock(0.42, -2.52, 1.64, 0.54, -2.44, 1.78, const [62, 148, 58]);
  b.fastBlock(1.22, -2.56, 1.40, 1.50, -2.38, 1.48, const [158, 108, 66]);
  for (final lx in const [1.30, 1.42]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      lx,
      -2.47,
      1.55,
      0.075,
      (nx, ny, nz) => _litRgb(e, 86, 186, 56, nx, ny, nz),
    );
  }

  // Top tier (z = 2.02): plantain, potato, hot_sauce, beer.
  b.fastBlock(-2.30, -2.56, 2.02, -2.00, -2.38, 2.07, const [148, 104, 62]);
  for (var i = 0; i < 3; i++) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      -2.23 + i * 0.08,
      -2.47,
      2.13,
      0.065,
      (nx, ny, nz) => _litRgb(e, 224, 196, 58, nx, ny, nz),
    );
  }
  b.fastBlock(-1.42, -2.56, 2.02, -1.14, -2.38, 2.11, const [162, 114, 68]);
  for (final px in const [-1.34, -1.22]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      px,
      -2.47,
      2.16,
      0.075,
      (nx, ny, nz) => _litRgb(e, 168, 128, 86, nx, ny, nz),
    );
  }
  TownRoom3dRenderer.drawFastDrum(e, b, -0.40, -2.48, 2.02, 2.22, 0.065, const [
    208,
    48,
    38,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, -0.40, -2.48, 2.22, 2.30, 0.032, const [
    54,
    146,
    58,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.48, -2.48, 2.02, 2.22, 0.065, const [
    158,
    92,
    34,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.48, -2.48, 2.22, 2.32, 0.032, const [
    224,
    184,
    72,
  ]);
}

/// Dynamic glow overlays for `colmado_interior` (`colmado_open`, `colmado_door_open`).
void drawColmadoPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  final coolerCenter = e.project(2.66, -1.50, 1.25);
  b.drawLightPool(coolerCenter.sx, coolerCenter.sy, 68.0, const [
    132,
    214,
    246,
  ], strength: 0.24);
  if (activeFlags.contains('colmado_open')) {
    final signP = e.project(0.0, -2.42, 2.40);
    b.drawLightPool(signP.sx, signP.sy, 82.0, const [
      255,
      218,
      128,
    ], strength: 0.44);
  }
  if (activeFlags.contains('colmado_door_open')) {
    final doorP = e.project(0.0, 2.58, 0.85);
    b.drawLightPool(doorP.sx, doorP.sy, 62.0, const [
      255,
      224,
      152,
    ], strength: 0.42);
  }
}

// ---------------------------------------------------------------------------
// 2. Plaza Square
// ---------------------------------------------------------------------------

/// Static cobblestone plaza, fountain, tree, flowers, bench, cart, lamp, calendar & props.
void drawPlazaGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  // Cobblestone & radial terracotta pavers with low stone perimeter curb.
  b.planeFace([-3.20, -2.80, 0.002], [6.40, 0.0, 0.0], [0.0, 5.60, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final wx = -3.20 + u * 6.40;
    final wy = -2.80 + v * 5.60;
    final dist = math.sqrt(wx * wx + (wy + 0.92) * (wy + 0.92));
    if (dist < 1.35) {
      final ring = ((dist * 5.0).floor() & 1) == 0;
      return e.rgb(ring ? 202 : 184, ring ? 148 : 132, ring ? 114 : 98);
    }
    if (wx.abs() < 0.82 && wy > -0.35) {
      return TownRoom3dRenderer.shade(e, const [212, 186, 148], 2.5, wx, wy);
    }
    final gx = ((wx + 3.20) / 0.48) - ((wx + 3.20) / 0.48).floor();
    final gy = ((wy + 2.80) / 0.48) - ((wy + 2.80) / 0.48).floor();
    if (gx < 0.05 || gy < 0.05) return e.rgb(162, 146, 122);
    return TownRoom3dRenderer.shade(e, const [214, 198, 166], 2.4, wx, wy);
  }, markGround: true);

  // Low decorative stone perimeter curb (with south entrance gap).
  const stone = [194, 184, 162];
  const stoneCap = [218, 208, 188];
  b.fastBlock(-3.20, -2.84, 0.0, 3.20, -2.72, 0.24, stone, stoneCap);
  b.fastBlock(-3.24, -2.80, 0.0, -3.12, 2.80, 0.24, stone, stoneCap);
  b.fastBlock(3.12, -2.80, 0.0, 3.24, 2.80, 0.24, stone, stoneCap);
  b.fastBlock(-3.20, 2.72, 0.0, -0.96, 2.84, 0.24, stone, stoneCap);
  b.fastBlock(0.96, 2.72, 0.0, 3.20, 2.84, 0.24, stone, stoneCap);

  // Central tiered stone fountain (0, -0.92).
  TownRoom3dRenderer.drawFastDrum(e, b, 0.0, -0.92, 0.0, 0.34, 0.68, stone);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.0, -0.92, 0.34, 0.38, 0.60, const [
    68,
    162,
    212,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.0, -0.92, 0.34, 0.96, 0.16, stoneCap);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.0, -0.92, 0.96, 1.14, 0.26, const [
    86,
    178,
    224,
  ]);

  // NW shade tree (-2.50, -2.10).
  TownRoom3dRenderer.drawFastDrum(e, b, -2.50, -2.10, 0.0, 1.18, 0.18, const [
    124,
    82,
    48,
  ]);
  for (final c in const [
    (-2.50, -2.10, 1.56, 0.56),
    (-2.72, -1.96, 1.38, 0.42),
    (-2.26, -2.16, 1.40, 0.42),
    (-2.50, -2.10, 1.94, 0.38),
  ]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      c.$1,
      c.$2,
      c.$3,
      c.$4,
      (nx, ny, nz) => _litRgb(e, 58, 146, 62, nx, ny, nz),
    );
  }

  // W stone flower planter (-2.52, -0.95).
  b.fastBlock(-2.88, -1.30, 0.0, -2.16, -0.60, 0.38, stone, stoneCap);
  b.fastBlock(-2.82, -1.24, 0.38, -2.22, -0.66, 0.42, const [82, 54, 34]);
  for (var i = 0; i < 3; i++) {
    final fy = -1.16 + i * 0.21;
    TownRoom3dRenderer.drawFastSphere(
      e,
      -2.52,
      fy,
      0.54,
      0.16,
      (nx, ny, nz) => _litRgb(e, 54, 152, 58, nx, ny, nz),
    );
    TownRoom3dRenderer.drawFastSphere(
      e,
      -2.52,
      fy,
      0.68,
      0.08,
      (nx, ny, nz) => _litRgb(
        e,
        i.isEven ? 244 : 252,
        i.isEven ? 88 : 196,
        i.isEven ? 128 : 58,
        nx,
        ny,
        nz,
      ),
    );
  }

  // W side radio stool (-2.35, -0.10).
  b.fastBlock(-2.56, -0.30, 0.0, -2.14, 0.10, 0.42, const [148, 98, 56]);

  // SW wood-and-iron park bench (-2.20, 0.75).
  b.fastBlock(-2.66, 0.44, 0.0, -2.54, 1.06, 0.38, const [56, 62, 68]);
  b.fastBlock(-1.86, 0.44, 0.0, -1.74, 1.06, 0.38, const [56, 62, 68]);
  b.fastBlock(-2.66, 0.40, 0.38, -1.74, 1.10, 0.48, const [166, 108, 62]);
  b.fastBlock(-2.66, 0.40, 0.48, -2.54, 1.10, 0.88, const [154, 98, 54]);

  // SW wooden events calendar board (-2.60, 1.90).
  b.fastBlock(-2.80, 1.68, 0.0, -2.72, 1.76, 0.72, const [124, 82, 48]);
  b.fastBlock(-2.48, 2.04, 0.0, -2.40, 2.12, 0.72, const [124, 82, 48]);
  b.fastBlock(-2.82, 1.66, 0.72, -2.38, 2.14, 1.34, const [244, 236, 214]);
  b.fastBlock(-2.84, 1.64, 1.22, -2.36, 2.16, 1.36, const [196, 62, 52]);

  // Sculpted 3D acoustic guitar (1.35, 1.65), baseball (-1.05, 1.85), cloud & wind markers.
  b.fastBlock(1.22, 1.53, 0.0, 1.48, 1.77, 0.44, const [192, 118, 56]);
  TownRoom3dRenderer.drawFastDrum(e, b, 1.35, 1.65, 0.22, 0.34, 0.10, const [
    54,
    34,
    22,
  ]);
  b.fastBlock(1.30, 1.59, 0.44, 1.40, 1.71, 0.90, const [96, 58, 34]);
  b.fastBlock(-1.18, 1.72, 0.0, -0.92, 1.98, 0.34, const [148, 104, 62]);
  TownRoom3dRenderer.drawFastSphere(
    e,
    -1.05,
    1.85,
    0.46,
    0.12,
    (nx, ny, nz) => _litRgb(e, 244, 240, 232, nx, ny, nz),
  );
  // North-rim cloud sculpture (-0.15, -2.52) & breeze weathervane (0.55, -2.52).
  TownRoom3dRenderer.drawFastDrum(e, b, -0.15, -2.52, 0.0, 1.36, 0.05, const [
    102,
    152,
    186,
  ]);
  for (final dx in const [-0.14, 0.0, 0.14]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      -0.15 + dx,
      -2.52,
      dx == 0 ? 1.56 : 1.48,
      dx == 0 ? 0.18 : 0.14,
      (nx, ny, nz) => _litRgb(e, 246, 250, 255, nx, ny, nz),
    );
  }
  TownRoom3dRenderer.drawFastDrum(e, b, 0.55, -2.52, 0.0, 1.56, 0.05, const [
    136,
    94,
    58,
  ]);
  b.fastBlock(0.32, -2.56, 1.60, 0.78, -2.48, 1.72, const [56, 168, 158]);
  b.fastBlock(0.51, -2.76, 1.60, 0.59, -2.28, 1.72, const [238, 182, 58]);

  // NE piragua/helado food cart (2.30, -0.95) + ice-cream cone display + street lamp.
  b.fastBlock(1.86, -1.42, 0.16, 2.74, -0.48, 0.86, const [124, 198, 224]);
  b.fastBlock(1.82, -1.46, 0.82, 2.78, -0.44, 0.88, const [244, 236, 218]);
  TownRoom3dRenderer.drawFastDrum(e, b, 1.94, -0.46, 0.0, 0.20, 0.14, const [
    54,
    54,
    60,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 2.66, -0.46, 0.0, 0.20, 0.14, const [
    54,
    54,
    60,
  ]);
  TownRoom3dRenderer.drawFastDrum(e, b, 2.20, -0.62, 0.88, 1.04, 0.07, const [
    212,
    158,
    92,
  ]);
  TownRoom3dRenderer.drawFastSphere(
    e,
    2.20,
    -0.62,
    1.12,
    0.095,
    (nx, ny, nz) => _litRgb(e, 246, 144, 174, nx, ny, nz),
  );
  TownRoom3dRenderer.drawFastDrum(e, b, 2.50, -2.20, 0.0, 1.98, 0.07, const [
    54,
    62,
    68,
  ]);
  b.fastBlock(2.38, -2.32, 1.98, 2.62, -2.08, 2.26, const [252, 224, 134]);
}

/// Dynamic striped cart umbrella drawn before actors so depth-sorting is exact.
void drawPlazaPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (!activeFlags.contains('plaza_cart_open')) return;
  TownRoom3dRenderer.drawFastDrum(e, b, 2.30, -0.95, 0.88, 1.86, 0.035, const [
    184,
    146,
    98,
  ]);
  b.fastBlock(1.78, -1.52, 1.84, 2.82, -0.38, 1.96, const [212, 64, 56]);
  b.fastBlock(1.98, -1.52, 1.85, 2.24, -0.38, 1.97, const [246, 242, 232]);
  b.fastBlock(2.44, -1.52, 1.85, 2.68, -0.38, 1.97, const [246, 242, 232]);
}

/// Dynamic street-lamp glow and fountain water shimmer.
void drawPlazaPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  final fProj = e.project(0.0, -0.92, 0.36);
  final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
  b.drawWaterGlints(fProj.sx - 28, fProj.sy - 14, 56, 28, t);

  final nightOrLit =
      activeFlags.contains('plaza_evening_lights') ||
      bake.block == TownTimeBlock.evening ||
      bake.block == TownTimeBlock.night;
  if (nightOrLit) {
    final lampP = e.project(2.50, -2.20, 2.10);
    b.drawLightPool(lampP.sx, lampP.sy, 96.0, const [
      255,
      220,
      128,
    ], strength: 0.56);
  }
}

// ---------------------------------------------------------------------------
// 3. Home Living
// ---------------------------------------------------------------------------

/// Static rug, recessed north window, wall shelf, and doorway frames.
void drawHomeLivingGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  // Warm woven center rug (markGround: true so shadows blend cleanly).
  b.planeFace([-1.32, -0.20, 0.002], [2.64, 0.0, 0.0], [0.0, 1.86, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final edge = u < 0.06 || u > 0.94 || v < 0.07 || v > 0.93;
    if (edge) return e.rgb(184, 96, 68);
    final band = u < 0.12 || u > 0.88 || v < 0.14 || v > 0.86;
    if (band) return e.rgb(236, 212, 164);
    final diamond =
        ((u * 4 - (u * 4).floor() - 0.5).abs() +
            (v * 3 - (v * 3).floor() - 0.5).abs()) <
        0.35;
    return diamond ? e.rgb(64, 142, 134) : e.rgb(206, 128, 86);
  }, markGround: true);

  final northVis = e.cameraFacing(0, 1) > 0;
  final westVis = e.cameraFacing(1, 0) > 0;
  final southVis = e.cameraFacing(0, -1) > 0;

  if (northVis) {
    _drawRecessedWindow(
      e,
      b,
      block,
      wx0: -0.52,
      wx1: 0.52,
      wy: -2.65,
      z0: 1.12,
      z1: 2.24,
    );
    b.fastBlock(-2.10, -2.64, 1.56, -1.00, -2.42, 1.64, const [166, 118, 76]);
  } else {
    b.fastBlock(-0.52, -2.68, 0.0, 0.52, -2.30, 0.18, const [94, 164, 198]);
  }
  if (westVis) {
    _drawDoorFrame(
      b,
      cx: -3.05,
      wy: 0.75,
      halfSpan: 0.58,
      height: 2.15,
      alongX: false,
      color: const [154, 106, 66],
    );
    b.planeFace([-3.03, 0.17, 0.0], [0.0, 1.16, 0.0], [0.0, 0.0, 2.15], (
      u,
      v,
      _,
      _,
    ) {
      final panel =
          (u > 0.16 && u < 0.84) &&
          ((v > 0.10 && v < 0.42) || (v > 0.52 && v < 0.86));
      final trim =
          (u >= 0.14 && u <= 0.86) &&
          ((v >= 0.08 && v <= 0.10) ||
              (v >= 0.42 && v <= 0.44) ||
              (v >= 0.50 && v <= 0.52) ||
              (v >= 0.86 && v <= 0.88));
      final c = trim
          ? const [116, 74, 42]
          : (panel ? const [138, 92, 54] : const [162, 112, 70]);
      return TownRoom3dRenderer.shade(e, c, 2.3, u * 4, v * 4, 0.08);
    }, cacheKey: 'home_living_west_door|${corner.name}');
    b.fastBlock(-3.03, 1.14, 0.96, -2.97, 1.21, 1.04, const [226, 188, 82]);
  }
  if (southVis) {
    _drawDoorFrame(
      b,
      cx: 0.0,
      wy: 2.65,
      halfSpan: 0.62,
      height: 2.15,
      alongX: true,
      color: const [154, 106, 66],
    );
  }
}

final Sprite _billsStackSprite =
    (TownSpriteDrawer(14, 10)
          ..rect(1, 5, 11, 4, 0xFFE2D6BC)
          ..rect(2, 3, 11, 4, 0xFFF2E8D0)
          ..rect(1, 1, 11, 4, 0xFFFAF4E4)
          ..rect(3, 2, 4, 2, 0xFFD44038)
          ..rect(8, 2, 3, 1, 0xFF7A6A58))
        .outline(0xFF3A3028)
        .done();

final Sprite _foldedBlanketSprite =
    (TownSpriteDrawer(20, 11)
          ..rect(1, 4, 18, 6, 0xFF3A7B8C)
          ..rect(2, 2, 16, 4, 0xFF5298AA)
          ..rect(2, 6, 16, 1, 0xFFF0DFBE)
          ..rect(3, 3, 14, 1, 0xFF6CB2C4))
        .outline(0xFF284854)
        .done();

void _emit2xSprite(
  Town3dCanvasEngine e, {
  required String key,
  required Sprite sprite,
  required double wx,
  required double wy,
  required double wz,
}) {
  final p = e.project(wx, wy, wz);
  final c = e.projection.toCameraSpace(wx, wy, wz);
  final dstW = sprite.w * 2.0;
  final dstH = sprite.h * 2.0;
  final ax = dstW * 0.5;
  final ay = dstH;
  e.addOp(
    Town3dSpriteOp(
      layer: Town3dDrawLayer.interior,
      minCx: c.cx - 0.14,
      maxCx: c.cx + 0.14,
      minCy: c.cy - 0.14,
      maxCy: c.cy + 0.14,
      minZ: wz,
      maxZ: wz + 0.25,
      minSx: p.sx - ax,
      maxSx: p.sx - ax + dstW,
      minSy: p.sy - ay,
      maxSy: p.sy - ay + dstH,
      sortDepth: p.d + 0.16,
      order: e.nextOrder(),
      cacheKey: key,
      sprite: sprite,
      sx: p.sx,
      sy: p.sy,
      anchorX: ax,
      anchorY: ay,
      dstW: dstW,
      dstH: dstH,
      slotKey: 'prop:$key',
    ),
  );
}

/// Dynamic need cues for `home_living` (`need_bills`, `need_tired`).
void drawHomeLivingPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('need_bills')) {
    _emit2xSprite(
      e,
      key: 'home_living_bills_stack',
      sprite: _billsStackSprite,
      wx: -0.04,
      wy: -0.50,
      wz: 0.50,
    );
  }
  if (activeFlags.contains('need_tired')) {
    _emit2xSprite(
      e,
      key: 'home_living_folded_blanket',
      sprite: _foldedBlanketSprite,
      wx: 1.35,
      wy: -1.96,
      wz: 0.48,
    );
  }
}

/// Dynamic lamp glow, spinning fan blades, and open-door glow for `home_living`.
void drawHomeLivingPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('home_lamp_on') ||
      activeFlags.contains('home_item_active_item_lamp')) {
    final p = e.project(-0.20, -0.66, 0.68);
    b.drawLightPool(p.sx, p.sy, 68.0, const [255, 224, 148], strength: 0.58);
  }
  if (activeFlags.contains('home_fan_on') ||
      activeFlags.contains('home_item_active_item_fan')) {
    final fanP = e.project(2.38, 1.90, 0.66);
    final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
    b.drawFanBlades(fanP.sx, fanP.sy, 16.0, t * math.pi / 3.5);
  }
  if (activeFlags.contains('home_door_open')) {
    final doorP = e.project(0.0, 2.48, 0.95);
    b.drawLightPool(doorP.sx, doorP.sy, 64.0, const [
      255,
      222,
      148,
    ], strength: 0.42);
  }
}

// ---------------------------------------------------------------------------
// 4. Home Kitchen
// ---------------------------------------------------------------------------

/// Static kitchen floor, counters, recessed sink & faucet, drawers, and doorframe.
void drawHomeKitchenGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  const counterBody = [194, 154, 106];
  const counterTop = [242, 234, 218];
  const woodDark = [142, 96, 58];
  // Prep counter-left (wx: -1.74..-0.78) & counter-right (wx: 0.24..2.66).
  b.fastBlock(-1.74, -2.56, 0.0, -0.78, -1.70, 0.84, counterBody);
  b.fastBlock(-1.76, -2.58, 0.84, -0.76, -1.68, 0.90, counterTop);

  b.fastBlock(0.24, -2.56, 0.0, 2.66, -1.70, 0.82, counterBody);
  b.fastBlock(0.22, -2.58, 0.82, 2.68, -1.68, 0.88, counterTop);

  // Recessed stainless sink basin & curved faucet (wx: 0.38..1.02).
  b.fastBlock(0.38, -2.40, 0.86, 1.02, -1.88, 0.92, const [188, 198, 204]);
  b.fastBlock(0.44, -2.34, 0.88, 0.96, -1.94, 0.93, const [116, 166, 196]);
  b.fastBlock(0.66, -2.42, 0.92, 0.74, -2.32, 1.22, const [206, 214, 220]);
  b.fastBlock(0.66, -2.42, 1.16, 0.74, -2.12, 1.24, const [206, 214, 220]);

  // Wooden under-counter drawer fronts with brass handles (wx: 2.00..2.62).
  for (final zD in const [(0.20, 0.42), (0.48, 0.72)]) {
    b.fastBlock(2.00, -1.72, zD.$1, 2.62, -1.65, zD.$2, woodDark);
    b.fastBlock(
      2.22,
      -1.66,
      (zD.$1 + zD.$2) * 0.5 - 0.02,
      2.40,
      -1.62,
      (zD.$1 + zD.$2) * 0.5 + 0.02,
      const [224, 184, 88],
    );
  }

  if (e.cameraFacing(0, 1) > 0) {
    _drawRecessedWindow(
      e,
      b,
      block,
      wx0: 0.36,
      wx1: 1.32,
      wy: -2.60,
      z0: 1.28,
      z1: 2.24,
    );
  }
  if (e.cameraFacing(0, -1) > 0) {
    _drawDoorFrame(
      b,
      cx: 0.0,
      wy: 2.60,
      halfSpan: 0.62,
      height: 2.15,
      alongX: true,
      color: woodDark,
    );
  }
}

/// Dynamic need cues for `home_kitchen` (`need_messy_home`, `need_hungry`).
void drawHomeKitchenPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('need_messy_home')) {
    // Stacked dirty dishes on counter_r (clear of sink and water bottle).
    b.fastBlock(1.72, -2.20, 0.88, 2.02, -1.92, 0.94, const [156, 146, 134]);
    b.fastBlock(1.74, -2.18, 0.94, 2.00, -1.94, 1.00, const [172, 162, 148]);
    b.fastBlock(1.75, -2.17, 1.00, 1.99, -1.95, 1.06, const [148, 138, 126]);
    b.fastBlock(1.79, -2.13, 1.06, 1.95, -1.99, 1.18, const [134, 118, 102]);
    b.fastBlock(1.81, -2.11, 1.18, 1.93, -2.01, 1.20, const [96, 82, 70]);

    // Sculpted broom & mop leaning against the SW wall.
    b.fastBlock(-2.78, 1.56, 0.0, -2.56, 1.72, 0.24, const [212, 178, 94]);
    b.fastBlock(-2.74, 1.58, 0.24, -2.60, 1.70, 0.30, const [168, 58, 48]);
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.67,
      1.64,
      0.30,
      1.35,
      0.025,
      const [166, 114, 66],
    );
    b.fastBlock(-2.56, 1.72, 0.0, -2.42, 1.88, 0.16, const [184, 192, 196]);
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      -2.49,
      1.80,
      0.16,
      1.28,
      0.024,
      const [98, 148, 178],
    );
  }
  if (activeFlags.contains('need_hungry')) {
    // Pale-blue empty cold-interior face on the fridge front.
    b.fastBlock(-2.76, -1.56, 0.22, -2.04, -1.50, 1.80, const [184, 224, 244]);
    for (final zShelf in const [0.68, 1.22]) {
      b.fastBlock(-2.74, -1.50, zShelf, -2.06, -1.46, zShelf + 0.04, const [
        226,
        242,
        250,
      ]);
    }
    // Refrigerator door swung open in front of the fridge.
    b.fastBlock(-2.02, -1.48, 0.14, -1.90, -0.92, 1.86, const [232, 238, 242]);
    b.fastBlock(-1.90, -1.04, 0.92, -1.86, -0.96, 1.32, const [168, 176, 184]);
  }
}

/// Dynamic stove burner glow + steam and overhead kitchen light.
void drawHomeKitchenPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('kitchen_stove_on')) {
    final stoveP = e.project(-0.27, -2.18, 0.94);
    final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
    b.drawLightPool(stoveP.sx, stoveP.sy, 54.0, const [
      255,
      138,
      64,
    ], strength: 0.56);
    b.drawSteam(stoveP.sx, stoveP.sy - 26, t, scale: 2.0);
  }
  if (activeFlags.contains('kitchen_light_on')) {
    final lightP = e.project(0.0, -0.3, 0.4);
    b.drawLightPool(lightP.sx, lightP.sy, 140.0, const [
      255,
      226,
      158,
    ], strength: 0.28);
  }
}

// ---------------------------------------------------------------------------
// 5. Home Doorstep
// ---------------------------------------------------------------------------

/// Static doorstep facade, balcony, carport & sedan, stairs, ledge, lamp, mailbox.
void drawHomeDoorstepGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  // West concrete carport pad & driveway, east tiled patio walkway.
  b.planeFace([-3.15, -2.75, 0.002], [6.30, 0.0, 0.0], [0.0, 5.50, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final wx = -3.15 + u * 6.30;
    final wy = -2.75 + v * 5.50;
    if (wx < -0.55) {
      return TownRoom3dRenderer.shade(e, const [174, 172, 166], 2.4, wx, wy);
    }
    if (wx > 1.72 && wy > -1.70) {
      return TownRoom3dRenderer.shade(e, const [108, 156, 78], 2.4, wx, wy);
    }
    return TownRoom3dRenderer.shade(e, const [212, 186, 152], 2.5, wx, wy);
  }, markGround: true);

  final northVis = e.cameraFacing(0, 1) > 0;
  const concrete = [212, 206, 194];
  const iron = [54, 58, 64];

  // Upper 2nd-floor wrought-iron balcony on north facade (ta_doorstep_balcony).
  if (northVis) {
    b.fastBlock(-0.65, -2.75, 2.08, 2.58, -2.26, 2.20, concrete);
    b.fastBlock(-0.65, -2.32, 2.68, 2.58, -2.24, 2.75, iron);
    for (var bx = -0.58; bx <= 2.52; bx += 0.31) {
      b.fastBlock(bx - 0.02, -2.30, 2.20, bx + 0.02, -2.26, 2.68, iron);
    }
  } else {
    b.fastBlock(-0.35, -2.68, 0.0, 0.35, -2.30, 0.16, iron);
  }

  // East recessed hallway doorway + 3 front steps + side entry ledge.
  if (northVis) {
    _drawDoorFrame(
      b,
      cx: 1.05,
      wy: -2.72,
      halfSpan: 0.45,
      height: 2.04,
      alongX: true,
      color: const [128, 82, 48],
    );
    b.fastBlock(0.66, -2.74, 0.42, 1.44, -2.66, 2.02, const [178, 128, 78]);
  }
  for (var s = 0; s < 3; s++) {
    final y0 = -2.28 + s * 0.16;
    final zTop = 0.38 - s * 0.12;
    b.fastBlock(0.48, y0, 0.0, 1.62, y0 + 0.18, zTop, concrete);
  }
  b.fastBlock(1.78, -2.68, 0.0, 2.98, -1.92, 0.70, const [196, 134, 96]);
  b.fastBlock(1.76, -2.70, 0.66, 3.00, -1.90, 0.72, const [236, 224, 204]);

  // West covered carport pillar & open-beam canopy (visible without hiding car).
  b.fastBlock(-3.00, -2.42, 0.0, -2.64, -2.06, 1.98, concrete);
  b.fastBlock(-3.06, -2.48, 1.94, -0.84, -1.50, 2.12, concrete);
  b.fastBlock(-3.06, -1.52, 1.98, -2.94, 0.82, 2.10, const [164, 122, 82]);
  b.fastBlock(-0.96, -1.52, 1.98, -0.84, 0.82, 2.10, const [164, 122, 82]);
  for (final yBeam in const [-1.05, -0.45, 0.15, 0.75]) {
    b.fastBlock(-3.04, yBeam - 0.05, 1.96, -0.86, yBeam + 0.05, 2.06, const [
      164,
      122,
      82,
    ]);
  }

  // Sculpted 3D compact sedan parked under carport (wx: -2.55..-1.15, wy: -0.65..0.95).
  const carPaint = [68, 146, 178];
  const carTrim = [46, 52, 60];
  b.fastBlock(-2.54, -0.62, 0.18, -1.16, 0.92, 0.66, carPaint);
  b.fastBlock(-2.42, -0.36, 0.66, -1.28, 0.56, 1.18, const [174, 218, 236]);
  b.fastBlock(-2.40, -0.32, 1.12, -1.30, 0.52, 1.22, carPaint);
  for (final wy in const [-0.36, 0.64]) {
    for (final wx in const [-2.56, -1.14]) {
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.0, 0.24, 0.14, carTrim);
    }
  }
  b.fastBlock(-2.38, 0.90, 0.36, -2.14, 0.95, 0.50, const [252, 236, 152]);
  b.fastBlock(-1.56, 0.90, 0.36, -1.32, 0.95, 0.50, const [252, 236, 152]);

  // SW mailbox & SE street lamp.
  TownRoom3dRenderer.drawFastDrum(e, b, -2.50, 1.85, 0.0, 0.78, 0.05, const [
    124,
    82,
    48,
  ]);
  b.fastBlock(-2.68, 1.72, 0.78, -2.32, 1.98, 1.04, const [64, 108, 148]);
  TownRoom3dRenderer.drawFastDrum(e, b, 2.55, 1.85, 0.0, 1.92, 0.06, iron);
  b.fastBlock(2.43, 1.73, 1.92, 2.67, 1.97, 2.18, const [252, 224, 134]);
}

/// Dynamic need cues for `home_doorstep` (`need_bills`).
void drawHomeDoorstepPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (!activeFlags.contains('need_bills')) return;
  // Envelope stack sitting atop the SW mailbox.
  b.fastBlock(-2.62, 1.76, 1.04, -2.38, 1.94, 1.08, const [236, 226, 204]);
  b.fastBlock(-2.60, 1.78, 1.08, -2.36, 1.92, 1.12, const [246, 240, 224]);
  b.fastBlock(-2.61, 1.77, 1.12, -2.39, 1.93, 1.16, const [250, 246, 232]);
  b.fastBlock(-2.56, 1.80, 1.15, -2.44, 1.88, 1.18, const [212, 64, 56]);
}

/// Dynamic porch light glow and power-outage darkness for `home_doorstep`.
void drawHomeDoorstepPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('power_outage')) {
    b.drawDim(0.54, 0.58, 0.72);
    return;
  }
  if (activeFlags.contains('porch_light_on')) {
    final porchP = e.project(1.05, -2.05, 1.35);
    b.drawLightPool(porchP.sx, porchP.sy, 96.0, const [
      255,
      224,
      146,
    ], strength: 0.56);
  }
}

// ---------------------------------------------------------------------------
// Shared geometry helpers
// ---------------------------------------------------------------------------

int _litRgb(
  Town3dCanvasEngine e,
  int r,
  int g,
  int bl,
  double nx,
  double ny,
  double nz,
) {
  final l = (0.64 + 0.36 * (-0.4 * nx - 0.5 * ny + 0.7 * nz)).clamp(0.45, 1.15);
  return e.rgb(r * l, g * l, bl * l);
}

void _drawDoorFrame(
  Town3dCanvasBuilder b, {
  required double cx,
  required double wy,
  required double halfSpan,
  required double height,
  required bool alongX,
  required List<int> color,
}) {
  if (alongX) {
    b.fastBlock(
      cx - halfSpan - 0.06,
      wy - 0.06,
      0.0,
      cx - halfSpan,
      wy + 0.06,
      height,
      color,
    );
    b.fastBlock(
      cx + halfSpan,
      wy - 0.06,
      0.0,
      cx + halfSpan + 0.06,
      wy + 0.06,
      height,
      color,
    );
    b.fastBlock(
      cx - halfSpan - 0.06,
      wy - 0.06,
      height,
      cx + halfSpan + 0.06,
      wy + 0.06,
      height + 0.10,
      color,
    );
  } else {
    b.fastBlock(
      cx - 0.06,
      wy - halfSpan - 0.06,
      0.0,
      cx + 0.06,
      wy - halfSpan,
      height,
      color,
    );
    b.fastBlock(
      cx - 0.06,
      wy + halfSpan,
      0.0,
      cx + 0.06,
      wy + halfSpan + 0.06,
      height,
      color,
    );
    b.fastBlock(
      cx - 0.06,
      wy - halfSpan - 0.06,
      height,
      cx + 0.06,
      wy + halfSpan + 0.06,
      height + 0.10,
      color,
    );
  }
}

void _drawRecessedWindow(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block, {
  required double wx0,
  required double wx1,
  required double wy,
  required double z0,
  required double z1,
}) {
  final isNight = block == TownTimeBlock.night;
  final isEvening = block == TownTimeBlock.evening;
  b.planeFace(
    [wx0, wy + 0.02, z0],
    [wx1 - wx0, 0.0, 0.0],
    [0.0, 0.0, z1 - z0],
    (u, v, _, _) {
      if (isNight) return e.rgb(26, 42, 78);
      if (isEvening) return e.rgb(224, 154, 126);
      return e.rgb(e.lerp(178, 118, v), e.lerp(228, 196, v), 246);
    },
  );
  const frame = [238, 228, 208];
  final cx = (wx0 + wx1) * 0.5;
  final cz = (z0 + z1) * 0.5;
  b.fastBlock(
    wx0 - 0.04,
    wy - 0.02,
    z0 - 0.04,
    wx1 + 0.04,
    wy + 0.06,
    z0 + 0.04,
    frame,
  );
  b.fastBlock(
    wx0 - 0.04,
    wy - 0.02,
    z1 - 0.04,
    wx1 + 0.04,
    wy + 0.06,
    z1 + 0.04,
    frame,
  );
  b.fastBlock(cx - 0.02, wy - 0.01, z0, cx + 0.02, wy + 0.05, z1, frame);
  b.fastBlock(wx0, wy - 0.01, cz - 0.02, wx1, wy + 0.05, cz + 0.02, frame);
}
