import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double _halfW = 3.20;
const double _halfD = 2.80;

/// Declarative 3D room specification for `park_path` and `park_grounds`.
Town3dRoomSpec parkRoom3dSpec(
  TownRoomLayout layout, {
  Map<String, TownItem>? itemsById,
  Map<String, String> propIdOverrides = const {},
}) {
  final isGrounds = layout.id == 'park_grounds';
  final sx = layout.sizeW / 216.0;
  final sy = layout.sizeH / 384.0;
  final floorSpace = Town3dFloorSpace(
    minLx: 20.0 * sx,
    maxLx: 196.0 * sx,
    minLy: 194.0 * sy,
    maxLy: 362.0 * sy,
    minWx: -_halfW,
    maxWx: _halfW,
    minWy: -_halfD,
    maxWy: _halfD,
  );

  TownPoint toLayout(double wx, double wy) {
    final l = floorSpace.toLayout(wx, wy);
    return (x: l.x, y: l.y);
  }

  final safeSpots = Map<String, TownPoint>.unmodifiable({
    'spawn': toLayout(0.0, 1.95),
    'mama_spot': toLayout(-0.72, 1.98),
    if (isGrounds) ...{
      'friend_m': toLayout(-1.12, -0.35),
      'friend_f': toLayout(1.12, -0.35),
    } else ...{
      'hermana': toLayout(0.58, 0.92),
      'coqui_mascota': toLayout(-1.05, 0.52),
    },
  });

  final doorways = <Town3dDoorwaySpec>[
    if (layout.doorways.isEmpty)
      _parkExitDoorway('exit_to_town_map', 0.0)
    else
      for (var i = 0; i < layout.doorways.length; i++)
        _parkExitDoorway(
          layout.doorways[i].id,
          layout.doorways.length == 1
              ? 0.0
              : -1.1 + (2.2 * i) / (layout.doorways.length - 1),
        ),
  ];

  final obstacles = <Town3dObstacleSpec>[
    const Town3dObstacleSpec(
      id: 'park_tree_nw',
      minWx: -2.98,
      minWy: -2.58,
      maxWx: -2.06,
      maxWy: -1.66,
    ),
    const Town3dObstacleSpec(
      id: 'park_tree_ne',
      minWx: 2.08,
      minWy: -2.58,
      maxWx: 2.98,
      maxWy: -1.66,
    ),
    const Town3dObstacleSpec(
      id: 'park_tree_sw',
      minWx: -3.00,
      minWy: 1.54,
      maxWx: -2.16,
      maxWy: 2.46,
    ),
    Town3dObstacleSpec(
      id: 'park_tree_se',
      minWx: isGrounds ? 2.34 : 2.16,
      minWy: isGrounds ? 1.12 : 1.54,
      maxWx: isGrounds ? 3.18 : 3.00,
      maxWy: isGrounds ? 1.96 : 2.46,
    ),
    const Town3dObstacleSpec(
      id: 'park_lamp_post',
      minWx: 1.54,
      minWy: -2.62,
      maxWx: 2.02,
      maxWy: -2.14,
    ),
    const Town3dObstacleSpec(
      id: 'park_bench_west',
      minWx: -2.72,
      minWy: 0.24,
      maxWx: -1.76,
      maxWy: 1.04,
    ),
    const Town3dObstacleSpec(
      id: 'park_bench_east',
      minWx: 1.76,
      minWy: 0.24,
      maxWx: 2.72,
      maxWy: 1.04,
    ),
    if (isGrounds)
      const Town3dObstacleSpec(
        id: 'park_pond',
        minWx: -1.18,
        minWy: -2.48,
        maxWx: 1.18,
        maxWy: -1.18,
      ),
  ];

  final props = <Town3dPropSpec>[];
  final placedSculpts = <_ParkSculptPlacement>[];
  var fallbackIdx = 0;

  for (final ta in layout.touchAreas) {
    final placement = _placementForTouchArea(
      ta,
      isGrounds: isGrounds,
      fallbackIndex: fallbackIdx,
      propIdOverrides: propIdOverrides,
    );
    if (placement == null) continue;
    fallbackIdx++;

    if (placement.extraObstacle != null) {
      obstacles.add(placement.extraObstacle!);
    }
    props.add(placement.prop);
    if (placement.sculptKind != null) {
      placedSculpts.add((
        kind: placement.sculptKind!,
        wx: placement.prop.wx,
        wy: placement.prop.wy,
      ));
    }
  }

  return Town3dRoomSpec(
    roomId: layout.id,
    floorSpace: floorSpace,
    safeSpots: safeSpots,
    obstacles: obstacles,
    doorways: doorways,
    props: props,
    scale: 134.0,
    shell: const Town3dShell.outdoor(
      halfW: _halfW,
      halfD: _halfD,
      floorColorA: [96, 162, 74],
      floorColorB: [198, 178, 142],
      slabFrontColor: [114, 88, 60],
      slabSideColor: [98, 76, 52],
      slabMarginColor: [84, 70, 50],
    ),
    floorSunPatch: const (
      centerX: 0.0,
      centerY: 0.2,
      radiusX: 2.3,
      radiusY: 1.8,
    ),
    ceilingLampPool: null,
    customGeometry: (e, b, corner, block, spec, hitTargets) =>
        _drawParkGeometry(e, b, isGrounds: isGrounds, sculpts: placedSculpts),
    customPostActors:
        (e, b, bake, activeFlags, propStates, animTick, windowGuestSprite) =>
            _drawParkPostActors(
              e,
              b,
              bake,
              isGrounds: isGrounds,
              activeFlags: activeFlags,
              animTick: animTick,
            ),
  );
}

Town3dDoorwaySpec _parkExitDoorway(String id, double cx) => Town3dDoorwaySpec(
  id: id,
  thresholdWorld: (x: cx, y: 2.54),
  standWorld: (x: cx, y: 2.34),
  arrivalWorld: (x: cx, y: 2.20),
  hitBox: Town3dWorldBox(
    minX: cx - 0.88,
    minY: 2.40,
    minZ: 0.0,
    maxX: cx + 0.88,
    maxY: 2.80,
    maxZ: 0.30,
  ),
  worldCenter: (x: cx, y: 2.60, z: 0.0),
  drawMat: true,
  matRect: (x0: cx - 0.88, y0: 2.42, x1: cx + 0.88, y1: 2.78),
);

enum _ParkSculptKind {
  signpost,
  dog,
  cat,
  man,
  woman,
  gentleman,
  lady,
  birdbath,
  duck,
  koiFish,
  fountain,
  flowerBed,
  ball,
  picnicTable,
}

typedef _TouchPlacement = ({
  Town3dPropSpec prop,
  Town3dObstacleSpec? extraObstacle,
  _ParkSculptKind? sculptKind,
});

typedef _ParkSculptPlacement = ({_ParkSculptKind kind, double wx, double wy});

_TouchPlacement? _placementForTouchArea(
  TownTouchArea ta, {
  required bool isGrounds,
  required int fallbackIndex,
  required Map<String, String> propIdOverrides,
}) {
  final overridePropId = propIdOverrides[ta.id];
  if (overridePropId != null && overridePropId.isNotEmpty) {
    final pos = _fallbackSlot(fallbackIndex);
    return (
      prop: Town3dPropSpec(
        id: ta.id,
        touchAreaId: ta.id,
        itemId: ta.itemId,
        propId: overridePropId,
        wx: pos.$1,
        wy: pos.$2,
        propScale: 0.40,
        angledHeightPx: 60,
        standWorld: (x: pos.$1, y: pos.$2 + 0.55),
      ),
      extraObstacle: null,
      sculptKind: null,
    );
  }

  final itemId = ta.itemId ?? ta.id;
  switch (itemId) {
    case 'item_tree':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -2.52,
          wy: -2.12,
          hitBox: const Town3dWorldBox(
            minX: -2.94,
            minY: -2.54,
            minZ: 0.0,
            maxX: -2.10,
            maxY: -1.70,
            maxZ: 2.15,
          ),
          standWorld: const (x: -1.62, y: -1.52),
        ),
        extraObstacle: null,
        sculptKind: null,
      );
    case 'item_park_bench':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -2.24,
          wy: 0.64,
          hitBox: const Town3dWorldBox(
            minX: -2.68,
            minY: 0.28,
            minZ: 0.0,
            maxX: -1.80,
            maxY: 1.00,
            maxZ: 0.88,
          ),
          standWorld: const (x: -1.40, y: 0.64),
        ),
        extraObstacle: null,
        sculptKind: null,
      );
    case 'item_park':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -1.26,
          wy: -2.28,
          hitBox: const Town3dWorldBox(
            minX: -1.52,
            minY: -2.54,
            minZ: 0.0,
            maxX: -1.00,
            maxY: -2.02,
            maxZ: 1.45,
          ),
          standWorld: const (x: -1.26, y: -1.52),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_signpost',
          minWx: -1.56,
          minWy: -2.58,
          maxWx: -0.96,
          maxWy: -1.98,
        ),
        sculptKind: _ParkSculptKind.signpost,
      );
    case 'item_dog':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -0.12,
          wy: -1.92,
          hitBox: const Town3dWorldBox(
            minX: -0.38,
            minY: -2.18,
            minZ: 0.0,
            maxX: 0.14,
            maxY: -1.66,
            maxZ: 0.72,
          ),
          standWorld: const (x: -0.12, y: -1.16),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_dog',
          minWx: -0.42,
          minWy: -2.22,
          maxWx: 0.18,
          maxWy: -1.62,
        ),
        sculptKind: _ParkSculptKind.dog,
      );
    case 'item_cat':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: 0.92,
          wy: -2.12,
          hitBox: const Town3dWorldBox(
            minX: 0.66,
            minY: -2.38,
            minZ: 0.0,
            maxX: 1.18,
            maxY: -1.86,
            maxZ: 0.64,
          ),
          standWorld: const (x: 0.92, y: -1.36),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_cat',
          minWx: 0.62,
          minWy: -2.42,
          maxWx: 1.22,
          maxWy: -1.82,
        ),
        sculptKind: _ParkSculptKind.cat,
      );
    case 'item_man':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -2.22,
          wy: -0.78,
          hitBox: const Town3dWorldBox(
            minX: -2.48,
            minY: -1.04,
            minZ: 0.0,
            maxX: -1.96,
            maxY: -0.52,
            maxZ: 1.35,
          ),
          standWorld: const (x: -1.58, y: -0.78),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_man',
          minWx: -2.52,
          minWy: -1.08,
          maxWx: -1.92,
          maxWy: -0.48,
        ),
        sculptKind: _ParkSculptKind.man,
      );
    case 'item_woman':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -0.08,
          wy: -0.08,
          hitBox: const Town3dWorldBox(
            minX: -0.34,
            minY: -0.34,
            minZ: 0.0,
            maxX: 0.18,
            maxY: 0.18,
            maxZ: 1.35,
          ),
          standWorld: const (x: -0.08, y: 0.56),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_woman',
          minWx: -0.38,
          minWy: -0.38,
          maxWx: 0.22,
          maxWy: 0.22,
        ),
        sculptKind: _ParkSculptKind.woman,
      );
    case 'item_sir_gentleman':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: 1.28,
          wy: -0.08,
          hitBox: const Town3dWorldBox(
            minX: 1.02,
            minY: -0.34,
            minZ: 0.0,
            maxX: 1.54,
            maxY: 0.18,
            maxZ: 1.40,
          ),
          standWorld: const (x: 0.66, y: -0.08),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_sir',
          minWx: 0.98,
          minWy: -0.38,
          maxWx: 1.58,
          maxWy: 0.22,
        ),
        sculptKind: _ParkSculptKind.gentleman,
      );
    case 'item_madam_lady':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -1.55,
          wy: 2.18,
          hitBox: const Town3dWorldBox(
            minX: -1.81,
            minY: 1.92,
            minZ: 0.0,
            maxX: -1.29,
            maxY: 2.44,
            maxZ: 1.38,
          ),
          standWorld: const (x: -0.98, y: 1.88),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_madam',
          minWx: -1.85,
          minWy: 1.88,
          maxWx: -1.25,
          maxWy: 2.48,
        ),
        sculptKind: _ParkSculptKind.lady,
      );
    case 'item_bird':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -2.24,
          wy: -1.22,
          hitBox: const Town3dWorldBox(
            minX: -2.48,
            minY: -1.46,
            minZ: 0.0,
            maxX: -2.00,
            maxY: -0.98,
            maxZ: 0.96,
          ),
          standWorld: const (x: -1.52, y: -1.12),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_birdbath',
          minWx: -2.52,
          minWy: -1.50,
          maxWx: -1.96,
          maxWy: -0.94,
        ),
        sculptKind: _ParkSculptKind.birdbath,
      );
    case 'item_duck':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -0.88,
          wy: -1.78,
          hitBox: const Town3dWorldBox(
            minX: -1.08,
            minY: -1.98,
            minZ: 0.0,
            maxX: -0.68,
            maxY: -1.58,
            maxZ: 0.44,
          ),
          standWorld: const (x: -0.88, y: -0.82),
        ),
        extraObstacle: null,
        sculptKind: _ParkSculptKind.duck,
      );
    case 'item_fish_animal':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: 0.88,
          wy: -1.78,
          hitBox: const Town3dWorldBox(
            minX: 0.68,
            minY: -1.98,
            minZ: 0.0,
            maxX: 1.08,
            maxY: -1.58,
            maxZ: 0.40,
          ),
          standWorld: const (x: 0.88, y: -0.82),
        ),
        extraObstacle: null,
        sculptKind: _ParkSculptKind.koiFish,
      );
    case 'item_water':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: 0.0,
          wy: -1.42,
          hitBox: const Town3dWorldBox(
            minX: -0.22,
            minY: -1.64,
            minZ: 0.0,
            maxX: 0.22,
            maxY: -1.20,
            maxZ: 0.56,
          ),
          standWorld: const (x: 0.0, y: -0.82),
        ),
        extraObstacle: null,
        sculptKind: _ParkSculptKind.fountain,
      );
    case 'item_flower':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: 2.24,
          wy: -1.22,
          hitBox: const Town3dWorldBox(
            minX: 1.94,
            minY: -1.50,
            minZ: 0.0,
            maxX: 2.54,
            maxY: -0.94,
            maxZ: 0.72,
          ),
          standWorld: const (x: 1.56, y: -1.12),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_flower_bed',
          minWx: 1.92,
          minWy: -1.52,
          maxWx: 2.56,
          maxWy: -0.92,
        ),
        sculptKind: _ParkSculptKind.flowerBed,
      );
    case 'item_ball':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: -1.12,
          wy: 1.48,
          hitBox: const Town3dWorldBox(
            minX: -1.34,
            minY: 1.26,
            minZ: 0.0,
            maxX: -0.90,
            maxY: 1.70,
            maxZ: 0.48,
          ),
          standWorld: const (x: -0.60, y: 1.48),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_ball',
          minWx: -1.38,
          minWy: 1.24,
          maxWx: -0.86,
          maxWy: 1.72,
        ),
        sculptKind: _ParkSculptKind.ball,
      );
    case 'item_bread':
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          propId: 'prop_bread',
          wx: 1.45,
          wy: 1.44,
          floorZ: 0.62,
          propScale: 0.42,
          angledHeightPx: 56,
          castShadow: false,
          standWorld: const (x: 0.70, y: 1.44),
          fallbackSize: const (w: 0.34, d: 0.28, h: 0.26),
        ),
        extraObstacle: const Town3dObstacleSpec(
          id: 'park_picnic_table',
          minWx: 1.06,
          minWy: 1.12,
          maxWx: 1.84,
          maxWy: 1.76,
        ),
        sculptKind: _ParkSculptKind.picnicTable,
      );
    default:
      final pos = _fallbackSlot(fallbackIndex);
      return (
        prop: Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          wx: pos.$1,
          wy: pos.$2,
          hitBox: Town3dWorldBox(
            minX: pos.$1 - 0.24,
            minY: pos.$2 - 0.24,
            minZ: 0.0,
            maxX: pos.$1 + 0.24,
            maxY: pos.$2 + 0.24,
            maxZ: 0.75,
          ),
          standWorld: (x: pos.$1, y: pos.$2 + 0.55),
        ),
        extraObstacle: null,
        sculptKind: _ParkSculptKind.flowerBed,
      );
  }
}

(double, double) _fallbackSlot(int index) {
  const slots = [
    (-1.35, -0.75),
    (0.0, -0.75),
    (1.35, -0.75),
    (-1.35, 0.25),
    (1.35, 0.25),
    (-1.35, 1.15),
    (1.35, 1.15),
  ];
  return slots[index % slots.length];
}

int _litRgb(
  Town3dCanvasEngine e,
  num r,
  num g,
  num b,
  double nx,
  double ny,
  double nz,
) {
  final l = 0.52 + math.max(0.0, nx * 0.30 + ny * 0.12 + nz * 0.52) * 0.54;
  return e.rgb(
    (r * l).clamp(0, 255),
    (g * l).clamp(0, 255),
    (b * l).clamp(0, 255),
  );
}

void _drawParkGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required bool isGrounds,
  required List<_ParkSculptPlacement> sculpts,
}) {
  // Custom dappled meadow grass, curved sandstone park path, stepping stones & pond.
  b.planeFace(
    [-_halfW, -_halfD, 0.002],
    [_halfW * 2, 0.0, 0.0],
    [0.0, _halfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -_halfW + u * (_halfW * 2);
      final wy = -_halfD + v * (_halfD * 2);

      if (isGrounds) {
        final px = wx / 1.12;
        final py = (wy + 1.80) / 0.58;
        final pondDist = px * px + py * py;
        if (pondDist <= 1.0) {
          if (pondDist > 0.84) {
            return TownRoom3dRenderer.shade(
              e,
              const [164, 156, 138],
              2.4,
              wx,
              wy,
            );
          }
          return TownRoom3dRenderer.shade(
            e,
            const [68, 162, 206],
            2.1 + (1.0 - pondDist) * 0.4,
            wx * 2.0,
            wy * 2.0,
            0.22,
          );
        }
      }

      final pathCenter = 0.40 * math.sin(wy * 0.85);
      final distToPath = (wx - pathCenter).abs();
      final onPath = wy > -1.15 && distToPath < 0.72;
      if (onPath) {
        if (distToPath > 0.62) {
          return TownRoom3dRenderer.shade(
            e,
            const [168, 152, 124],
            2.4,
            wx,
            wy,
          );
        }
        return TownRoom3dRenderer.shade(e, const [206, 184, 146], 2.5, wx, wy);
      }

      // Dappled sunlight & meadow grass variation.
      final patch = e.noise(wx * 1.4, wy * 1.4);
      final baseCol = patch > 0.58
          ? const [114, 178, 78]
          : (patch < 0.34 ? const [78, 142, 64] : const [96, 162, 74]);
      return TownRoom3dRenderer.shade(e, baseCol, 2.4, wx, wy, 0.14);
    },
    markGround: true,
  );

  // Rustic wooden/stone garden edging along north & far side corners (no beige counter slabs!).
  const timber = [126, 86, 52];
  const timberTop = [156, 112, 72];
  b.fastBlock(
    -_halfW,
    -_halfD - 0.04,
    0.0,
    _halfW,
    -_halfD + 0.08,
    0.18,
    timber,
    timberTop,
  );
  b.fastBlock(
    -_halfW - 0.04,
    -_halfD,
    0.0,
    -_halfW + 0.08,
    _halfD,
    0.18,
    timber,
    timberTop,
  );
  b.fastBlock(
    _halfW - 0.08,
    -_halfD,
    0.0,
    _halfW + 0.04,
    _halfD,
    0.18,
    timber,
    timberTop,
  );

  // Four lush 3D corner trees (NE is a flowering flamboyán!).
  _drawShadeTree(e, b, -2.52, -2.12, flamboyan: false);
  _drawShadeTree(e, b, 2.52, -2.12, flamboyan: true);
  _drawShadeTree(e, b, -2.58, 2.00, flamboyan: false);
  _drawShadeTree(
    e,
    b,
    isGrounds ? 2.76 : 2.58,
    isGrounds ? 1.54 : 2.00,
    flamboyan: false,
  );

  // Two sculpted wood-and-iron park benches facing the central lawn.
  _drawParkBench(b, -2.24, 0.64, faceEast: true);
  _drawParkBench(b, 2.24, 0.64, faceEast: false);

  // Classic park lamp post (NE lawn edge).
  TownRoom3dRenderer.drawFastDrum(e, b, 1.78, -2.38, 0.0, 1.96, 0.06, const [
    54,
    62,
    68,
  ]);
  b.fastBlock(1.66, -2.50, 1.96, 1.90, -2.26, 2.24, const [252, 224, 134]);

  // Ambient green shrubs & wildflowers along corners.
  _drawBushWithFlowers(e, b, -1.96, 2.24, const [246, 112, 138]);
  _drawBushWithFlowers(e, b, 1.96, 2.24, const [252, 198, 64]);

  // Ambient perched songbirds (always visible!).
  _drawSongbird(e, b, -2.28, -1.94, 2.02, const [246, 206, 58]);
  _drawSongbird(e, b, 2.28, 0.64, 0.92, const [74, 174, 232]);
  _drawSongbird(e, b, -2.36, 1.88, 1.88, const [236, 108, 86]);

  for (final s in sculpts) {
    _drawSculptedTarget(e, b, s);
  }
}

void _drawShadeTree(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double wx,
  double wy, {
  required bool flamboyan,
}) {
  TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.0, 1.24, 0.16, const [
    122,
    80,
    46,
  ]);
  final rgb = flamboyan ? const [226, 84, 48] : const [58, 146, 62];
  for (final c in [
    (wx, wy, 1.56, 0.52),
    (wx - 0.22, wy + 0.14, 1.38, 0.38),
    (wx + 0.22, wy - 0.12, 1.40, 0.38),
    (wx, wy, 1.92, 0.36),
  ]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      c.$1,
      c.$2,
      c.$3,
      c.$4,
      (nx, ny, nz) => _litRgb(e, rgb[0], rgb[1], rgb[2], nx, ny, nz),
    );
  }
}

void _drawParkBench(
  Town3dCanvasBuilder b,
  double cx,
  double cy, {
  required bool faceEast,
}) {
  const iron = [54, 60, 68];
  const wood = [166, 108, 62];
  const woodDark = [148, 94, 52];
  b.fastBlock(cx - 0.44, cy - 0.32, 0.0, cx - 0.32, cy + 0.32, 0.38, iron);
  b.fastBlock(cx + 0.32, cy - 0.32, 0.0, cx + 0.44, cy + 0.32, 0.38, iron);
  b.fastBlock(cx - 0.44, cy - 0.34, 0.38, cx + 0.44, cy + 0.34, 0.48, wood);
  if (faceEast) {
    b.fastBlock(
      cx - 0.44,
      cy - 0.34,
      0.48,
      cx - 0.32,
      cy + 0.34,
      0.88,
      woodDark,
    );
  } else {
    b.fastBlock(
      cx + 0.32,
      cy - 0.34,
      0.48,
      cx + 0.44,
      cy + 0.34,
      0.88,
      woodDark,
    );
  }
}

void _drawBushWithFlowers(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double wx,
  double wy,
  List<int> bloomRgb,
) {
  TownRoom3dRenderer.drawFastSphere(
    e,
    wx,
    wy,
    0.22,
    0.28,
    (nx, ny, nz) => _litRgb(e, 54, 146, 56, nx, ny, nz),
  );
  for (final off in const [(-0.10, -0.06), (0.08, 0.05), (0.0, -0.11)]) {
    TownRoom3dRenderer.drawFastSphere(
      e,
      wx + off.$1,
      wy + off.$2,
      0.42,
      0.07,
      (nx, ny, nz) =>
          _litRgb(e, bloomRgb[0], bloomRgb[1], bloomRgb[2], nx, ny, nz),
    );
  }
}

void _drawSongbird(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double wx,
  double wy,
  double z,
  List<int> bodyRgb,
) {
  TownRoom3dRenderer.drawFastSphere(
    e,
    wx,
    wy,
    z,
    0.09,
    (nx, ny, nz) => _litRgb(e, bodyRgb[0], bodyRgb[1], bodyRgb[2], nx, ny, nz),
  );
  TownRoom3dRenderer.drawFastSphere(
    e,
    wx + 0.06,
    wy + 0.03,
    z + 0.06,
    0.06,
    (nx, ny, nz) => _litRgb(e, bodyRgb[0], bodyRgb[1], bodyRgb[2], nx, ny, nz),
  );
  b.fastBlock(
    wx + 0.10,
    wy + 0.01,
    z + 0.05,
    wx + 0.15,
    wy + 0.05,
    z + 0.08,
    const [244, 166, 48],
  );
}

void _drawPersonSculpt(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  double wx,
  double wy, {
  required List<int> topRgb,
  required List<int> bottomRgb,
  required List<int> skinRgb,
  required List<int> hairRgb,
  bool hat = false,
  bool dress = false,
}) {
  b.fastBlock(wx - 0.14, wy - 0.10, 0.0, wx - 0.02, wy + 0.10, 0.44, bottomRgb);
  b.fastBlock(wx + 0.02, wy - 0.10, 0.0, wx + 0.14, wy + 0.10, 0.44, bottomRgb);
  if (dress) {
    b.fastBlock(wx - 0.18, wy - 0.14, 0.34, wx + 0.18, wy + 0.14, 0.94, topRgb);
  } else {
    b.fastBlock(wx - 0.17, wy - 0.12, 0.44, wx + 0.17, wy + 0.12, 0.94, topRgb);
  }
  TownRoom3dRenderer.drawFastSphere(
    e,
    wx,
    wy,
    1.12,
    0.17,
    (nx, ny, nz) => _litRgb(e, skinRgb[0], skinRgb[1], skinRgb[2], nx, ny, nz),
  );
  TownRoom3dRenderer.drawFastSphere(
    e,
    wx,
    wy - 0.03,
    1.22,
    0.16,
    (nx, ny, nz) => _litRgb(e, hairRgb[0], hairRgb[1], hairRgb[2], nx, ny, nz),
  );
  if (hat) {
    TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 1.24, 1.32, 0.25, const [
      188,
      152,
      96,
    ]);
    TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 1.32, 1.42, 0.14, const [
      144,
      108,
      62,
    ]);
  }
}

void _drawSculptedTarget(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  _ParkSculptPlacement s,
) {
  final wx = s.wx;
  final wy = s.wy;
  switch (s.kind) {
    case _ParkSculptKind.signpost:
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.0, 1.36, 0.07, const [
        118,
        78,
        44,
      ]);
      b.fastBlock(
        wx - 0.26,
        wy - 0.05,
        0.88,
        wx + 0.26,
        wy + 0.05,
        1.28,
        const [176, 124, 74],
      );
      b.fastBlock(
        wx - 0.22,
        wy - 0.06,
        0.94,
        wx + 0.22,
        wy + 0.06,
        1.22,
        const [242, 232, 204],
      );
      _drawBushWithFlowers(e, b, wx, wy + 0.18, const [248, 122, 92]);
      _drawSongbird(e, b, wx + 0.12, wy, 1.34, const [246, 206, 58]);
    case _ParkSculptKind.dog:
      b.fastBlock(wx - 0.16, wy - 0.10, 0.0, wx + 0.16, wy + 0.10, 0.22, const [
        158,
        104,
        56,
      ]);
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.34,
        0.16,
        (nx, ny, nz) => _litRgb(e, 168, 112, 62, nx, ny, nz),
      );
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx + 0.12,
        wy + 0.06,
        0.50,
        0.12,
        (nx, ny, nz) => _litRgb(e, 182, 124, 72, nx, ny, nz),
      );
    case _ParkSculptKind.cat:
      _drawBushWithFlowers(e, b, wx - 0.14, wy - 0.10, const [236, 146, 186]);
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.24,
        0.14,
        (nx, ny, nz) => _litRgb(e, 224, 142, 62, nx, ny, nz),
      );
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx + 0.08,
        wy + 0.05,
        0.40,
        0.10,
        (nx, ny, nz) => _litRgb(e, 236, 156, 74, nx, ny, nz),
      );
    case _ParkSculptKind.man:
      _drawPersonSculpt(
        e,
        b,
        wx,
        wy,
        topRgb: const [52, 138, 148],
        bottomRgb: const [56, 78, 116],
        skinRgb: const [196, 142, 102],
        hairRgb: const [48, 36, 30],
      );
    case _ParkSculptKind.woman:
      _drawPersonSculpt(
        e,
        b,
        wx,
        wy,
        topRgb: const [216, 104, 88],
        bottomRgb: const [74, 96, 134],
        skinRgb: const [208, 154, 114],
        hairRgb: const [78, 46, 32],
        dress: true,
      );
    case _ParkSculptKind.gentleman:
      _drawPersonSculpt(
        e,
        b,
        wx,
        wy,
        topRgb: const [78, 92, 118],
        bottomRgb: const [54, 58, 72],
        skinRgb: const [214, 166, 126],
        hairRgb: const [164, 162, 166],
        hat: true,
      );
    case _ParkSculptKind.lady:
      _drawPersonSculpt(
        e,
        b,
        wx,
        wy,
        topRgb: const [148, 96, 164],
        bottomRgb: const [128, 78, 142],
        skinRgb: const [184, 128, 92],
        hairRgb: const [58, 38, 28],
        hat: true,
        dress: true,
      );
    case _ParkSculptKind.birdbath:
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.0, 0.72, 0.10, const [
        186,
        180,
        166,
      ]);
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.72, 0.84, 0.24, const [
        204,
        198,
        184,
      ]);
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.80, 0.86, 0.18, const [
        78,
        168,
        214,
      ]);
      _drawSongbird(e, b, wx - 0.12, wy + 0.04, 0.92, const [246, 206, 58]);
    case _ParkSculptKind.duck:
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.16,
        0.16,
        (nx, ny, nz) => _litRgb(e, 242, 236, 218, nx, ny, nz),
      );
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx + 0.10,
        wy + 0.04,
        0.34,
        0.10,
        (nx, ny, nz) => _litRgb(e, 52, 134, 84, nx, ny, nz),
      );
      b.fastBlock(
        wx + 0.16,
        wy + 0.01,
        0.30,
        wx + 0.24,
        wy + 0.07,
        0.35,
        const [238, 162, 44],
      );
    case _ParkSculptKind.koiFish:
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.12,
        0.14,
        (nx, ny, nz) => _litRgb(e, 244, 128, 44, nx, ny, nz),
      );
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx - 0.12,
        wy - 0.04,
        0.14,
        0.09,
        (nx, ny, nz) => _litRgb(e, 248, 224, 184, nx, ny, nz),
      );
    case _ParkSculptKind.fountain:
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.0, 0.42, 0.24, const [
        186,
        180,
        166,
      ]);
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, 0.42, 0.68, 0.14, const [
        92,
        184,
        228,
      ]);
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.74,
        0.12,
        (nx, ny, nz) => _litRgb(e, 146, 214, 246, nx, ny, nz),
      );
    case _ParkSculptKind.flowerBed:
      b.fastBlock(wx - 0.30, wy - 0.30, 0.0, wx + 0.30, wy + 0.30, 0.22, const [
        178,
        170,
        152,
      ]);
      b.fastBlock(
        wx - 0.24,
        wy - 0.24,
        0.22,
        wx + 0.24,
        wy + 0.24,
        0.26,
        const [88, 60, 38],
      );
      for (var i = 0; i < 3; i++) {
        final fy = wy - 0.14 + i * 0.14;
        TownRoom3dRenderer.drawFastSphere(
          e,
          wx,
          fy,
          0.38,
          0.14,
          (nx, ny, nz) => _litRgb(e, 54, 148, 58, nx, ny, nz),
        );
        TownRoom3dRenderer.drawFastSphere(
          e,
          wx,
          fy,
          0.52,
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
    case _ParkSculptKind.ball:
      TownRoom3dRenderer.drawFastSphere(
        e,
        wx,
        wy,
        0.20,
        0.20,
        (nx, ny, nz) => nx > 0.0
            ? _litRgb(e, 232, 74, 62, nx, ny, nz)
            : _litRgb(e, 246, 206, 56, nx, ny, nz),
      );
    case _ParkSculptKind.picnicTable:
      const wood = [164, 108, 62];
      const woodTop = [188, 132, 82];
      b.fastBlock(wx - 0.28, wy - 0.22, 0.0, wx - 0.18, wy + 0.22, 0.56, wood);
      b.fastBlock(wx + 0.18, wy - 0.22, 0.0, wx + 0.28, wy + 0.22, 0.56, wood);
      b.fastBlock(
        wx - 0.36,
        wy - 0.30,
        0.54,
        wx + 0.36,
        wy + 0.30,
        0.62,
        woodTop,
      );
  }
}

void _drawParkPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake, {
  required bool isGrounds,
  required Set<String> activeFlags,
  required int animTick,
}) {
  if (isGrounds) {
    final pondP = e.project(0.0, -1.80, 0.06);
    final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
    b.drawWaterGlints(pondP.sx - 56, pondP.sy - 20, 112, 40, t);
  }
  final nightOrLit =
      activeFlags.contains('time_evening') ||
      activeFlags.contains('time_night') ||
      bake.block == TownTimeBlock.evening ||
      bake.block == TownTimeBlock.night;
  if (nightOrLit) {
    final lampP = e.project(1.78, -2.38, 2.08);
    b.drawLightPool(lampP.sx, lampP.sy, 96.0, const [
      255,
      220,
      128,
    ], strength: 0.56);
  }
}
