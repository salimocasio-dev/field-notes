import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/specs/authored_3d_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Canonical-floor <-> 3D-world mapping for `colmado_interior`.
const Town3dFloorSpace colmadoInteriorFloorSpace = Town3dFloorSpace(
  minLx: 24.0,
  maxLx: 192.0,
  minLy: 238.0,
  maxLy: 364.0,
  minWx: -3.25,
  maxWx: 3.25,
  minWy: -2.80,
  maxWy: 2.80,
);

TownPoint _toLayout(double wx, double wy) {
  final l = colmadoInteriorFloorSpace.toLayout(wx, wy);
  return (x: l.x, y: l.y);
}

/// Safe actor & guest stand spots for `colmado_interior`.
final Map<String, TownPoint> colmadoInteriorSafeSpots = Map.unmodifiable({
  'spawn': (x: 108.0, y: 330.0),
  'mama_spot': _toLayout(-1.68, 0.33),
  'clerk': _toLayout(0.0, -1.88),
  'colmado_clerk': _toLayout(0.24, -1.88),
  'counter': _toLayout(0.0, -0.58),
  'produce': _toLayout(-1.72, 0.45),
  'cooler': _toLayout(1.82, -0.35),
  'door': _toLayout(0.0, 2.52),
});

Town3dPropSpec _shelfProp(
  String id,
  String itemId,
  String? propId,
  double wx,
  double z,
) => Town3dPropSpec(
  id: id,
  touchAreaId: id,
  itemId: itemId,
  propId: propId,
  wx: wx,
  wy: -2.48,
  floorZ: z,
  propScale: 0.34,
  angledHeightPx: z > 2.0 ? 38 : 46,
  castShadow: false,
  standWorld: wx >= 1.15
      ? const (x: 1.42, y: -0.40)
      : wx >= -1.10
      ? (x: wx.clamp(-0.90, 0.90), y: -0.58)
      : (x: wx, y: -1.96),
  fallbackSize: const (w: 0.28, d: 0.24, h: 0.30),
  hitBox: propId == null
      ? Town3dWorldBox(
          minX: wx - 0.16,
          minY: -2.60,
          minZ: z,
          maxX: wx + 0.16,
          maxY: -2.36,
          maxZ: z + 0.32,
        )
      : null,
);

/// Declarative 3D room specification for `colmado_interior`.
Town3dRoomSpec colmadoInterior3dSpec({TownRoomLayout? layout}) {
  final areas = layout?.touchAreas ?? const <TownTouchArea>[];
  (String, String) findArea(
    String fakeId,
    String fakeItem,
    String defaultId,
    String defaultItemId,
  ) {
    for (final a in areas) {
      if (a.id == fakeId || a.itemId == fakeItem) {
        return (a.id, a.itemId ?? defaultItemId);
      }
    }
    return (defaultId, defaultItemId);
  }

  final (panId, panItem) = findArea(
    'colmado_pan',
    'pan',
    'ta_colmado_bread',
    'item_bread',
  );
  final (aguaId, aguaItem) = findArea(
    'colmado_agua',
    'agua',
    'ta_colmado_water',
    'item_water',
  );
  final (polloId, polloItem) = findArea(
    'colmado_pollo',
    'pollo',
    'ta_colmado_chicken',
    'item_chicken',
  );
  final (bolloId, bolloItem) = findArea(
    'colmado_bollo',
    'bollo',
    'ta_colmado_bun',
    'item_bun',
  );
  final (cafeId, cafeItem) = findArea(
    'colmado_cafe',
    'cafe',
    'ta_colmado_coffee',
    'item_coffee',
  );
  final (sopaId, sopaItem) = findArea(
    'colmado_sopa',
    'sopa',
    'ta_colmado_can',
    'item_can',
  );

  return Town3dRoomSpec(
    roomId: 'colmado_interior',
    floorSpace: colmadoInteriorFloorSpace,
    safeSpots: colmadoInteriorSafeSpots,
    scale: 134.0,
    shell: const Town3dShell.shop(
      halfW: 3.25,
      halfD: 2.80,
      floorColorA: [220, 206, 180],
      floorColorB: [200, 186, 160],
      wallColor: [232, 226, 206],
      wallBaseColor: [158, 194, 178],
      capColor: [78, 128, 114],
    ),
    obstacles: const [
      Town3dObstacleSpec(
        id: 'north_shelves',
        minWx: -2.60,
        minWy: -2.80,
        maxWx: 1.76,
        maxWy: -2.22,
      ),
      // The floor between the west wall and the west end of `north_shelves`
      // (wall to the shelves' front face) is hidden behind the rack in the SE
      // view (#1566). This footprint touches the walls and `north_shelves`
      // edge to edge without overlapping it.
      Town3dObstacleSpec(
        id: 'north_shelves_west_nook',
        minWx: -3.25,
        minWy: -2.80,
        maxWx: -2.60,
        maxWy: -2.22,
      ),
      Town3dObstacleSpec(
        id: 'shop_counter',
        minWx: -1.10,
        minWy: -1.52,
        maxWx: 1.10,
        maxWy: -0.96,
      ),
      // The clerk's staff zone behind checkout (between `north_shelves` and
      // `shop_counter`, the counter's full width) is where Don Luis stands;
      // a customer who walked in there would hide behind him (#1568). This
      // footprint touches `north_shelves`, `shop_counter` and
      // `behind_cooler_alley` edge to edge without overlapping them. Don Luis
      // keeps his fixed, un-clamped spot inside it.
      Town3dObstacleSpec(
        id: 'behind_counter_clerk_zone',
        minWx: -1.10,
        minWy: -2.22,
        maxWx: 1.10,
        maxWy: -1.52,
      ),
      Town3dObstacleSpec(
        id: 'produce_bins_north',
        minWx: -3.25,
        minWy: -1.35,
        maxWx: -2.18,
        maxWy: -0.05,
      ),
      Town3dObstacleSpec(
        id: 'produce_bins_south',
        minWx: -3.25,
        minWy: 0.25,
        maxWx: -2.18,
        maxWy: 1.55,
      ),
      Town3dObstacleSpec(
        id: 'beverage_cooler',
        minWx: 2.22,
        minWy: -2.56,
        maxWx: 3.20,
        maxWy: -0.44,
      ),
      // The floor behind the tall cooler (east of `shop_counter`, north of the
      // cooler's front face at wy -0.44, wall to wall) is hidden from every
      // camera (#1564). These footprints touch `shop_counter`,
      // `north_shelves`, `beverage_cooler`, and the walls edge to edge
      // without overlapping them, so no walkable slit is left anywhere in
      // `wx >= 1.10, wy <= -0.44`.
      Town3dObstacleSpec(
        id: 'behind_cooler_alley',
        minWx: 1.10,
        minWy: -2.22,
        maxWx: 1.76,
        maxWy: -0.44,
      ),
      Town3dObstacleSpec(
        id: 'behind_cooler_alley_shelf_end',
        minWx: 1.76,
        minWy: -2.80,
        maxWx: 2.22,
        maxWy: -0.44,
      ),
      Town3dObstacleSpec(
        id: 'behind_cooler_alley_north',
        minWx: 2.22,
        minWy: -2.80,
        maxWx: 3.25,
        maxWy: -2.56,
      ),
      Town3dObstacleSpec(
        id: 'behind_cooler_alley_east',
        minWx: 3.20,
        minWy: -2.56,
        maxWx: 3.25,
        maxWy: -0.44,
      ),
      Town3dObstacleSpec(
        id: 'supply_crate_se',
        minWx: 2.15,
        minWy: 0.56,
        maxWx: 3.25,
        maxWy: 1.44,
      ),
    ],
    doorways: const [
      Town3dDoorwaySpec(
        id: 'door_to_town_map',
        thresholdWorld: (x: 0.0, y: 2.52),
        standWorld: (x: 0.0, y: 2.40),
        hitBox: Town3dWorldBox(
          minX: -0.64,
          minY: 2.58,
          minZ: 0.0,
          maxX: 0.64,
          maxY: 2.84,
          maxZ: 2.15,
        ),
        cutawayHitBox: Town3dWorldBox(
          minX: -0.64,
          minY: 2.42,
          minZ: 0.0,
          maxX: 0.64,
          maxY: 2.80,
          maxZ: 0.30,
        ),
        visibleNormal: (x: 0.0, y: -1.0),
        worldCenter: (x: 0.0, y: 2.70, z: 0.0),
        drawMat: true,
        matRect: (x0: -0.64, y0: 2.42, x1: 0.64, y1: 2.80),
      ),
    ],
    props: [
      _shelfProp('ta_colmado_plantain', 'item_plantain', null, -2.15, 2.02),
      _shelfProp('ta_colmado_potato', 'item_potato', null, -1.28, 2.02),
      _shelfProp('ta_colmado_hot_sauce', 'item_hot_sauce', null, -0.40, 2.02),
      _shelfProp('ta_colmado_beer', 'item_beer', null, 0.48, 2.02),
      _shelfProp('ta_colmado_box', 'item_box', 'prop_moving_box', 1.36, 2.02),
      _shelfProp(polloId, polloItem, null, -2.15, 1.40),
      _shelfProp(bolloId, bolloItem, null, -1.28, 1.40),
      _shelfProp('ta_colmado_beans', 'item_beans', null, -0.40, 1.40),
      _shelfProp('ta_colmado_pineapple', 'item_pineapple', null, 0.48, 1.40),
      _shelfProp('ta_colmado_lime', 'item_lime', null, 1.36, 1.40),
      _shelfProp('ta_colmado_rice', 'item_rice', 'prop_rice_bag', -2.24, 0.76),
      _shelfProp(cafeId, cafeItem, 'prop_coffee_bag', -1.70, 0.76),
      _shelfProp(sopaId, sopaItem, 'prop_canned_food', -1.16, 0.76),
      _shelfProp('ta_colmado_egg', 'item_egg', 'prop_egg_carton', 0.48, 0.76),
      _shelfProp(panId, panItem, 'prop_bread', 1.36, 0.76),
      // East cooler (2 rows in Y x 3 shelves in Z).
      Town3dPropSpec(
        id: 'ta_colmado_juice',
        touchAreaId: 'ta_colmado_juice',
        itemId: 'item_juice',
        propId: 'prop_glass_juice',
        wx: 2.54,
        wy: -1.96,
        floorZ: 1.41,
        propScale: 0.28,
        angledHeightPx: 35,
        castShadow: false,
        standWorld: const (x: 1.66, y: -0.34),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_soda',
        touchAreaId: 'ta_colmado_soda',
        itemId: 'item_soda',
        propId: 'prop_iced_drink',
        wx: 2.54,
        wy: -1.00,
        floorZ: 1.41,
        propScale: 0.28,
        angledHeightPx: 35,
        castShadow: false,
        standWorld: const (x: 1.80, y: -0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_cheese',
        touchAreaId: 'ta_colmado_cheese',
        itemId: 'item_cheese',
        propId: 'prop_cheese',
        wx: 2.66,
        wy: -2.05,
        floorZ: 0.95,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: 1.66, y: -0.34),
      ),
      Town3dPropSpec(
        id: aguaId,
        touchAreaId: aguaId,
        itemId: aguaItem,
        propId: 'prop_water_bottle',
        wx: 2.50,
        wy: -0.78,
        floorZ: 0.95,
        propScale: 0.34,
        angledHeightPx: 46,
        castShadow: false,
        standWorld: const (x: 1.80, y: -0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_milk',
        touchAreaId: 'ta_colmado_milk',
        itemId: 'item_milk',
        propId: 'prop_milk_carton',
        wx: 2.66,
        wy: -2.05,
        floorZ: 0.44,
        propScale: 0.34,
        angledHeightPx: 46,
        castShadow: false,
        standWorld: const (x: 1.66, y: -0.34),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_butter',
        touchAreaId: 'ta_colmado_butter',
        itemId: 'item_butter',
        propId: 'prop_butter',
        wx: 2.50,
        wy: -0.78,
        floorZ: 0.44,
        propScale: 0.34,
        angledHeightPx: 40,
        castShadow: false,
        standWorld: const (x: 1.80, y: -0.24),
      ),
      // West produce crates.
      Town3dPropSpec(
        id: 'ta_colmado_apple',
        touchAreaId: 'ta_colmado_apple',
        itemId: 'item_apple',
        propId: 'prop_apple',
        wx: -2.68,
        wy: -1.14,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: -1.10),
        fallbackSize: const (w: 0.28, d: 0.28, h: 0.40),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_orange',
        touchAreaId: 'ta_colmado_orange',
        itemId: 'item_orange',
        propId: 'prop_orange',
        wx: -2.68,
        wy: -0.68,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: -0.68),
        fallbackSize: const (w: 0.24, d: 0.24, h: 0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_banana',
        touchAreaId: 'ta_colmado_banana',
        itemId: 'item_banana',
        propId: 'prop_banana',
        wx: -2.68,
        wy: -0.22,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: -0.22),
        fallbackSize: const (w: 0.24, d: 0.24, h: 0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_avocado',
        touchAreaId: 'ta_colmado_avocado',
        itemId: 'item_avocado',
        propId: 'prop_avocado',
        wx: -2.68,
        wy: 0.42,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: 0.42),
        fallbackSize: const (w: 0.24, d: 0.24, h: 0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_tomato',
        touchAreaId: 'ta_colmado_tomato',
        itemId: 'item_tomato',
        propId: 'prop_tomato',
        wx: -2.68,
        wy: 0.90,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: 0.90),
        fallbackSize: const (w: 0.24, d: 0.24, h: 0.24),
      ),
      Town3dPropSpec(
        id: 'ta_colmado_onion',
        touchAreaId: 'ta_colmado_onion',
        itemId: 'item_onion',
        propId: 'prop_onion',
        wx: -2.68,
        wy: 1.38,
        floorZ: 0.54,
        propScale: 0.34,
        angledHeightPx: 42,
        castShadow: false,
        standWorld: const (x: -1.72, y: 1.38),
        fallbackSize: const (w: 0.24, d: 0.24, h: 0.24),
      ),
      // Central counter props (cash register & pastry case are decor; cake is interactive).
      const Town3dPropSpec(
        id: 'decor_cash_register',
        propId: 'prop_cash_register',
        wx: -0.62,
        wy: -1.24,
        floorZ: 0.86,
        propScale: 0.42,
        angledHeightPx: 54,
        castShadow: false,
      ),
      const Town3dPropSpec(
        id: 'decor_pastry_case',
        propId: 'prop_pastry_case',
        wx: 0.0,
        wy: -1.24,
        floorZ: 0.86,
        propScale: 0.42,
        angledHeightPx: 52,
        castShadow: false,
      ),
      const Town3dPropSpec(
        id: 'ta_colmado_cake',
        touchAreaId: 'ta_colmado_cake',
        itemId: 'item_cake',
        propId: 'prop_cake_slice',
        wx: 0.62,
        wy: -1.24,
        floorZ: 0.86,
        propScale: 0.36,
        angledHeightPx: 44,
        castShadow: false,
        standWorld: (x: 0.56, y: -0.58),
      ),
    ],
    floorSunPatch: const (
      centerX: -0.2,
      centerY: 1.0,
      radiusX: 1.6,
      radiusY: 1.2,
    ),
    ceilingLampPool: const (wx: 0.0, wy: -0.2),
    customGeometry: drawColmadoGeometry,
    customPostActors: drawColmadoPostActors,
    avoidCompanionPocket: (wx, wy) => wx >= 1.25 && wy <= -0.44,
  );
}
