import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/specs/front_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double _sideTableTopZ = 0.76;
const TownPoint _drinkStand = (x: 1.78, y: -0.20);

/// Canonical-floor <-> 3D-world coordinate mapping for `family_house_front`.
const Town3dFloorSpace familyHouseFrontFloorSpace = Town3dFloorSpace(
  minLx: 20.0,
  maxLx: 196.0,
  minLy: 196.0,
  maxLy: 372.0,
  minWx: -3.0,
  maxWx: 3.0,
  minWy: -2.6,
  maxWy: 2.6,
);

TownPoint _toLayout(double wx, double wy) {
  final l = familyHouseFrontFloorSpace.toLayout(wx, wy);
  return (x: l.x, y: l.y);
}

/// Safe actor & guest stand spots for `family_house_front`.
final Map<String, TownPoint> familyHouseFrontSafeSpots = Map.unmodifiable({
  'spawn': (x: 108.0, y: 332.0),
  'mama_spot': _toLayout(-0.88, -0.78),
  'mama_door_spot': _toLayout(-0.82, -1.70),
  'balcony_chair': (x: 68.0, y: 248.0),
  'guest_abuela_spot': _toLayout(-1.34, -0.36),
  'abuela_threshold': _toLayout(-.28, -2.30),
  'mama_crossing_spot': _toLayout(-2.56, -.78),
  'abuela_door_spot': _toLayout(-0.56, -1.96),
  'abuela_window_spot': _toLayout(-1.83, -2.30),
  'mama_rail_spot': _toLayout(-2.12, -1.60),
  'mama_flowers_spot': _toLayout(-1.75, -0.05),
  'mama_window_chat_spot': _toLayout(-1.75, -1.62),
  'mama_serving_spot': _toLayout(0.65, 0.58),
  'chair_mama_spot': _toLayout(0.46, -0.91),
  'chair_kid_spot': _toLayout(1.36, -2.04),
});

List<Town3dHitTarget> _resolveFrontTargets(
  Town3dCornerBake bake,
  Map<String, String> propStates,
  List<Town3dHitTarget> staticTargets,
) {
  final v3Drinks = isFrontV3DrinksActive(propStates);
  final hideWater = propStates['porch_table_water'] == 'hidden';
  final hideJuice = propStates['porch_table_juice'] == 'hidden';
  final showUmbrella = isFrontChairUmbrellaVisible(propStates);
  final showChairGlass = isFrontChairEmptyGlassVisible(propStates);
  final shutterState = propStates['porch_shutters'];
  final shuttersClosed =
      shutterState == 'closed' || shutterState == 'wrong_reset';
  if (!v3Drinks &&
      !hideWater &&
      !hideJuice &&
      !showUmbrella &&
      !showChairGlass &&
      !shuttersClosed) {
    return staticTargets;
  }
  final smallThreshold = 22.0 * (bake.projection.S / 46.0);
  const standChair = (x: 0.42, y: -0.40);
  final standPoint = familyHouseFrontFloorSpace.toLayout(
    standChair.x,
    standChair.y,
  );
  return [
    for (final t in staticTargets)
      if (!(v3Drinks && t.touchAreaId == 'ta_fh_front_drinking_glass') &&
          !(hideWater && t.touchAreaId == 'ta_fh_front_water') &&
          !(hideJuice && t.touchAreaId == 'ta_fh_front_juice') &&
          !(shuttersClosed &&
              (t.id == 'ta_fh_front_window_shutter_left' ||
                  t.id == 'ta_fh_front_window_shutter_right')))
        t,
    if (showUmbrella)
      Town3dHitTarget(
        id: 'ta_fh_front_umbrella',
        touchAreaId: 'ta_fh_front_umbrella',
        itemId: 'item_umbrella',
        box: bake.projection.projectBox(
          const (x: 0.72, y: -1.16, z: 0.42),
          const (x: 1.08, y: -0.78, z: 0.78),
        ),
        worldCenter: const (x: 0.90, y: -0.96, z: 0.58),
        standPoint: (x: standPoint.x, y: standPoint.y),
        smallThreshold: smallThreshold,
      ),
    if (showChairGlass)
      Town3dHitTarget(
        id: 'ta_fh_front_chair_empty_glass',
        touchAreaId: 'ta_fh_front_chair_empty_glass',
        itemId: 'item_drinking_glass',
        box: bake.projection.projectBox(
          const (x: 0.78, y: -0.84, z: 0.42),
          const (x: 1.02, y: -0.62, z: 0.76),
        ),
        worldCenter: const (x: 0.90, y: -0.74, z: 0.56),
        standPoint: (x: standPoint.x, y: standPoint.y),
        smallThreshold: smallThreshold,
      ),
  ];
}

/// Declarative 3D room specification for `family_house_front`.
final Town3dRoomSpec familyHouseFront3dSpec = Town3dRoomSpec(
  roomId: 'family_house_front',
  supportsCornerTurn: false,
  floorSpace: familyHouseFrontFloorSpace,
  safeSpots: familyHouseFrontSafeSpots,
  obstacles: const [
    Town3dObstacleSpec(
      id: 'plant_small_pot_1',
      minWx: -2.90,
      minWy: -2.26,
      maxWx: -2.38,
      maxWy: -1.72,
    ),
    Town3dObstacleSpec(
      id: 'prop_umbrella_stand',
      minWx: 0.60,
      minWy: -2.52,
      maxWx: 0.94,
      maxWy: -2.08,
    ),
    Town3dObstacleSpec(
      id: 'plant_small_pot_2',
      minWx: 1.20,
      minWy: 0.27,
      maxWx: 1.76,
      maxWy: 0.83,
    ),
    Town3dObstacleSpec(
      id: 'prop_bistro_chair',
      minWx: 1.59,
      minWy: -2.34,
      maxWx: 2.11,
      maxWy: -1.82,
    ),
    Town3dObstacleSpec(
      id: 'prop_bistro_chair_2',
      minWx: 0.64,
      minWy: -1.17,
      maxWx: 1.16,
      maxWy: -0.65,
    ),
    Town3dObstacleSpec(
      id: 'porch_side_table',
      minWx: 1.36,
      minWy: -1.40,
      maxWx: 2.34,
      maxWy: -0.42,
    ),
    Town3dObstacleSpec(
      id: 'plant_window_box',
      minWx: -2.36,
      minWy: -2.58,
      maxWx: -1.22,
      maxWy: -2.32,
    ),
    Town3dObstacleSpec(
      id: 'plant_big_planter',
      minWx: -2.86,
      minWy: 0.35,
      maxWx: -2.10,
      maxWy: 1.65,
    ),
    Town3dObstacleSpec(
      id: 'prop_mailbox',
      minWx: 2.10,
      minWy: 1.38,
      maxWx: 2.68,
      maxWy: 1.92,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_north_wall_west',
      minWx: -3.00,
      minWy: -2.60,
      maxWx: -2.38,
      maxWy: -2.38,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_north_wall_east',
      minWx: 0.96,
      minWy: -2.60,
      maxWx: 3.00,
      maxWy: -2.38,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_west_balustrade',
      minWx: -3.00,
      minWy: -1.70,
      maxWx: -2.72,
      maxWy: 0.30,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_east_balustrade',
      minWx: 2.72,
      minWy: -2.36,
      maxWx: 3.00,
      maxWy: 2.28,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_front_fence_west',
      minWx: -3.00,
      minWy: 2.30,
      maxWx: -0.92,
      maxWy: 2.60,
    ),
    Town3dObstacleSpec(
      id: 'perimeter_front_fence_east',
      minWx: 0.92,
      minWy: 2.30,
      maxWx: 3.00,
      maxWy: 2.60,
    ),
  ],
  doorways: const [
    Town3dDoorwaySpec(
      id: 'door_to_living',
      thresholdWorld: (x: 0.0, y: -2.36),
      standWorld: (x: 0.0, y: -2.18),
      arrivalWorld: (x: 0.0, y: -1.60),
      hitBox: Town3dWorldBox(
        minX: -0.64,
        minY: -2.64,
        minZ: 0.0,
        maxX: 0.64,
        maxY: -2.46,
        maxZ: 2.15,
      ),
      cutawayHitBox: Town3dWorldBox(
        minX: -0.64,
        minY: -2.56,
        minZ: 0.0,
        maxX: 0.64,
        maxY: -2.14,
        maxZ: 0.32,
      ),
      visibleNormal: (x: 0.0, y: 1.0),
      worldCenter: (x: 0.0, y: -2.50, z: 0.0),
      touchAreaId: 'ta_fh_front_door',
      itemId: 'item_door',
      // Leave the other half of the threshold clear for the entering guest.
      touchStandWorld: (x: .82, y: -1.80),
    ),
    Town3dDoorwaySpec(
      id: 'exit_to_town_map',
      thresholdWorld: (x: 0.0, y: 2.42),
      standWorld: (x: 0.0, y: 2.35),
      hitBox: Town3dWorldBox(
        minX: -0.92,
        minY: 2.20,
        minZ: 0.0,
        maxX: 0.92,
        maxY: 2.60,
        maxZ: 0.28,
      ),
      worldCenter: (x: 0.0, y: 2.40, z: 0.0),
    ),
  ],
  windowOpening: const Town3dWindowOpeningSpec(
    id: 'ta_fh_front_window',
    touchAreaId: 'ta_fh_front_window',
    itemId: 'item_window',
    shuttersFlag: 'porch_shutters_closed',
    shuttersFixtureId: 'porch_shutters',
    guestNpcId: 'abuela',
    minX: -2.42,
    maxX: -1.24,
    minY: -2.68,
    maxY: -2.60,
    minZ: 1.05,
    maxZ: 2.20,
    glassInset: 0.04,
    visibleCorners: {TownRoomCorner.se, TownRoomCorner.sw},
    leftShutterBox: Town3dWorldBox(
      minX: -2.78,
      minY: -2.68,
      minZ: 1.05,
      maxX: -2.44,
      maxY: -2.38,
      maxZ: 2.20,
    ),
    rightShutterBox: Town3dWorldBox(
      minX: -1.22,
      minY: -2.68,
      minZ: 1.05,
      maxX: -0.88,
      maxY: -2.38,
      maxZ: 2.20,
    ),
    hitBox: Town3dWorldBox(
      minX: -2.42,
      minY: -2.64,
      minZ: 1.05,
      maxX: -1.24,
      maxY: -2.54,
      maxZ: 2.20,
    ),
    standWorld: (x: -1.82, y: -1.65),
    customRendered: true,
  ),
  seats: [
    Town3dSeatSpec(
      id: 'porch_chair_kid',
      touchAreaId: 'ta_fh_front_chair',
      wx: 1.85,
      wy: -2.08,
      seatZ: 0.42,
      facingYaw: math.pi / 2,
      standPoint: familyHouseFrontSafeSpots['chair_kid_spot']!,
      occupantActorId: 'player',
    ),
    Town3dSeatSpec(
      id: 'porch_chair_mama',
      touchAreaId: 'ta_fh_front_chair_2',
      wx: 0.90,
      wy: -0.91,
      seatZ: 0.42,
      facingYaw: 0.0,
      standPoint: familyHouseFrontSafeSpots['chair_mama_spot']!,
      occupantActorId: 'mama',
    ),
  ],
  props: [
    const Town3dPropSpec(
      id: 'ta_fh_front_house',
      touchAreaId: 'ta_fh_front_house',
      itemId: 'item_house',
      wx: 0.0,
      wy: -2.75,
      hitBox: Town3dWorldBox(
        minX: -2.95,
        minY: -2.80,
        minZ: 0.20,
        maxX: 2.95,
        maxY: -2.70,
        maxZ: 2.80,
      ),
      omitHitBoxWhenCutaway: true,
      visibleNormal: (x: 0.0, y: 1.0),
      worldCenter: (x: 0.0, y: -2.75, z: 1.50),
      standWorld: (x: 0.0, y: -1.55),
    ),
    // Place the secondary chair first so primary `ta_fh_front_chair` owns
    // `bake.itemRects['item_chair']` for highlight/guidance overlays.
    const Town3dPropSpec(
      id: 'ta_fh_front_chair_2',
      touchAreaId: 'ta_fh_front_chair_2',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: 0.90,
      wy: -0.91,
      facingYaw: 0.0,
      propScale: 0.78,
      angledHeightPx: 118,
      standWorld: (x: 0.46, y: -0.91),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: [166, 114, 70],
    ),
    const Town3dPropSpec(
      id: 'ta_fh_front_chair',
      touchAreaId: 'ta_fh_front_chair',
      itemId: 'item_chair',
      propId: 'prop_bistro_chair',
      wx: 1.85,
      wy: -2.08,
      facingYaw: math.pi / 2,
      propScale: 0.78,
      angledHeightPx: 118,
      standWorld: (x: 1.36, y: -2.04),
      fallbackSize: (w: 0.54, d: 0.54, h: 0.94),
      fallbackColor: [166, 114, 70],
    ),
    const Town3dPropSpec(
      id: 'porch_side_table',
      touchAreaId: 'porch_side_table',
      itemId: 'item_table',
      wx: 1.85,
      wy: -0.91,
      hitBox: Town3dWorldBox(
        minX: 1.54,
        minY: -1.20,
        minZ: 0.0,
        maxX: 2.16,
        maxY: -0.62,
        maxZ: _sideTableTopZ - 0.06,
      ),
      worldCenter: (x: 1.85, y: -0.91, z: _sideTableTopZ * 0.5),
      standWorld: _drinkStand,
    ),
    const Town3dPropSpec(
      id: 'ta_fh_front_drinking_glass',
      touchAreaId: 'ta_fh_front_drinking_glass',
      itemId: 'item_drinking_glass',
      wx: 1.56,
      wy: -1.12,
      hitBox: Town3dWorldBox(
        minX: 1.44,
        minY: -1.24,
        minZ: _sideTableTopZ,
        maxX: 1.68,
        maxY: -1.00,
        maxZ: _sideTableTopZ + 0.35,
      ),
      worldCenter: (x: 1.56, y: -1.12, z: _sideTableTopZ + 0.16),
      standWorld: _drinkStand,
    ),
    const Town3dPropSpec(
      id: 'ta_fh_front_juice',
      touchAreaId: 'ta_fh_front_juice',
      itemId: 'item_juice',
      wx: 1.80,
      wy: -0.60,
      hitBox: Town3dWorldBox(
        minX: 1.68,
        minY: -0.72,
        minZ: _sideTableTopZ,
        maxX: 1.92,
        maxY: -0.48,
        maxZ: _sideTableTopZ + 0.35,
      ),
      worldCenter: (x: 1.80, y: -0.60, z: _sideTableTopZ + 0.16),
      standWorld: _drinkStand,
    ),
    const Town3dPropSpec(
      id: 'ta_fh_front_water',
      touchAreaId: 'ta_fh_front_water',
      itemId: 'item_water',
      wx: 2.06,
      wy: -1.18,
      hitBox: Town3dWorldBox(
        minX: 1.93,
        minY: -1.31,
        minZ: _sideTableTopZ,
        maxX: 2.19,
        maxY: -1.05,
        maxZ: _sideTableTopZ + 0.58,
      ),
      worldCenter: (x: 2.06, y: -1.18, z: _sideTableTopZ + 0.26),
      standWorld: _drinkStand,
    ),
    const Town3dPropSpec(
      id: 'decor_mailbox',
      propId: 'prop_mailbox',
      wx: 2.38,
      wy: 1.65,
      facingYaw: math.pi,
      propScale: 0.80,
      angledHeightPx: 118,
    ),
    const Town3dPropSpec(
      id: 'decor_umbrella_stand',
      propId: 'prop_umbrella_stand',
      wx: 0.78,
      wy: -2.30,
      facingYaw: math.pi / 2,
      propScale: 0.62,
      angledHeightPx: 86,
    ),
    const Town3dPropSpec(
      id: 'plant_window_box',
      touchAreaId: 'plant_window_box',
      itemId: 'item_plant',
      wx: -1.83,
      wy: -2.43,
      hitBox: Town3dWorldBox(
        minX: -2.42,
        minY: -2.56,
        minZ: 0.0,
        maxX: -1.24,
        maxY: -2.30,
        maxZ: 0.68,
      ),
      worldCenter: (x: -1.83, y: -2.43, z: 0.34),
      standWorld: (x: -1.83, y: -1.75),
    ),
    const Town3dPropSpec(
      id: 'plant_big_planter',
      touchAreaId: 'plant_big_planter',
      itemId: 'item_plant',
      wx: -2.48,
      wy: 1.00,
      hitBox: Town3dWorldBox(
        minX: -2.84,
        minY: 0.38,
        minZ: 0.0,
        maxX: -2.12,
        maxY: 1.62,
        maxZ: 0.92,
      ),
      worldCenter: (x: -2.48, y: 1.00, z: 0.45),
      standWorld: (x: -1.75, y: 1.00),
    ),
    const Town3dPropSpec(
      id: 'plant_small_pot_1',
      touchAreaId: 'plant_small_pot_1',
      itemId: 'item_plant',
      wx: -2.64,
      wy: -1.98,
      hitBox: Town3dWorldBox(
        minX: -2.92,
        minY: -2.26,
        minZ: 0.0,
        maxX: -2.36,
        maxY: -1.70,
        maxZ: 0.80,
      ),
      worldCenter: (x: -2.64, y: -1.98, z: 0.36),
      standWorld: (x: -2.04, y: -1.72),
    ),
    const Town3dPropSpec(
      id: 'plant_small_pot_2',
      touchAreaId: 'plant_small_pot_2',
      itemId: 'item_plant',
      wx: 1.48,
      wy: 0.55,
      hitBox: Town3dWorldBox(
        minX: 1.20,
        minY: 0.27,
        minZ: 0.0,
        maxX: 1.76,
        maxY: 0.83,
        maxZ: 0.80,
      ),
      worldCenter: (x: 1.48, y: 0.55, z: 0.36),
      standWorld: (x: 0.86, y: 0.55),
    ),
  ],
  targetAliases: const {
    'porch_door': 'ta_fh_front_door',
    'porch_shutters': 'ta_fh_front_window',
    'porch_water_bottle': 'ta_fh_front_water',
    'porch_water_glass': 'ta_fh_front_drinking_glass',
    'porch_mama_juice': 'ta_fh_front_juice',
    'porch_water_glass_full': 'ta_fh_front_water',
    'porch_juice_glass_full': 'ta_fh_front_juice',
    'porch_umbrella': 'ta_fh_front_umbrella',
    'porch_chair_empty_glass': 'ta_fh_front_chair_empty_glass',
    'porch_chair_kid': 'ta_fh_front_chair',
  },
  floorSunPatch: const (
    centerX: 0.15,
    centerY: 0.70,
    radiusX: 1.95,
    radiusY: 1.50,
  ),
  ceilingLampPool: const (wx: 0.0, wy: -1.4),
  customGeometry: drawFrontPorchGeometry,
  customPreActors: drawFrontPorchPreActors,
  customDynamicTargets: _resolveFrontTargets,
  avoidCompanionPocket: (wx, wy) => wx >= 0.85 && wy <= -1.25,
);
