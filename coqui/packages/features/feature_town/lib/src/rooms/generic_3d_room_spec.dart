import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/generic_3d_templates.dart';
import 'package:feature_town/src/rooms/shells_generic.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_item_sprites.dart';
import 'package:feature_town/src/town_room_art.dart';

/// Town rooms routed through the archetype-based 3D room generator.
const Set<String> generic3dTownRoomIds = {
  'bank_lobby',
  'beach_shade',
  'beach_shore',
  'bus_stop_platform',
  'clinic_reception',
  'clothing_shop_interior',
  'diner_interior',
  'fort_approach',
  'fort_wall',
  'garage_bay',
  'park_grounds',
  'park_path',
  'pharmacy_counter',
  'workplace_office',
};

const double _halfW = 3.15;
const double _halfD = 2.75;
const double _wallH = 2.65;
const double _wallT = 0.18;
const double _doorGapHalf = 0.68;

const Set<String> _giantPropIds = {
  'prop_bed',
  'prop_sofa',
  'prop_fridge',
  'prop_stove',
  'prop_dining_table',
  'prop_clothes_rack',
  'prop_mirror_stand',
};

const Set<String> _known3dPropIds = {
  'prop_alarm_clock',
  'prop_apple',
  'prop_avocado',
  'prop_banana',
  'prop_bandage_box',
  'prop_bills_mail',
  'prop_bistro_chair',
  'prop_blanket_folded',
  'prop_bread',
  'prop_broom',
  'prop_bucket',
  'prop_butter',
  'prop_cake_slice',
  'prop_canned_food',
  'prop_cash_register',
  'prop_cheese',
  'prop_clipboard',
  'prop_coffee_bag',
  'prop_coffee_cup_takeaway',
  'prop_cooking_pot',
  'prop_croissant_plate',
  'prop_cutlery',
  'prop_desk_lamp',
  'prop_dirty_dishes',
  'prop_egg_carton',
  'prop_espresso_machine',
  'prop_fan',
  'prop_folders',
  'prop_for_sale_sign',
  'prop_frying_pan',
  'prop_gift_box',
  'prop_glass_juice',
  'prop_hammer',
  'prop_houseplant',
  'prop_iced_drink',
  'prop_keys',
  'prop_laptop',
  'prop_lightbulb',
  'prop_mailbox',
  'prop_medicine_bottle',
  'prop_menu_board',
  'prop_milk_carton',
  'prop_mop',
  'prop_moving_box',
  'prop_mug',
  'prop_office_chair',
  'prop_onion',
  'prop_orange',
  'prop_padlock',
  'prop_paint_can',
  'prop_paper_grocery_bag',
  'prop_pastry_case',
  'prop_phone',
  'prop_plate',
  'prop_radio',
  'prop_rice_bag',
  'prop_screwdriver',
  'prop_serving_tray',
  'prop_shirt_stack',
  'prop_shoebox',
  'prop_soup_bowl',
  'prop_suitcase',
  'prop_thermometer',
  'prop_tissue_box',
  'prop_tomato',
  'prop_toolbox',
  'prop_toothbrush_soap',
  'prop_trash_bin',
  'prop_umbrella_stand',
  'prop_water_bottle',
  'prop_wedding_cake',
  'prop_wrench',
};

bool _isCompact3dProp(String propId) =>
    propId.startsWith('prop_') &&
    !_giantPropIds.contains(propId) &&
    _known3dPropIds.contains(propId);

int _hashId(String s) {
  var v = 7;
  for (final c in s.codeUnits) {
    v = (v * 33 + c) & 0x7fffffff;
  }
  return v;
}

/// Resolves which 3D shell preset archetype ([home], [shop], or [outdoor]) applies to [layout].
Town3dShellKind generic3dTemplateKind(
  TownRoomLayout layout,
  TownRoomArchetype archetype,
) {
  final isShop = layout.id
      .split('_')
      .any(const {'shop', 'store', 'kiosk'}.contains);
  if (archetype == TownRoomArchetype.plaza ||
      (archetype != TownRoomArchetype.home &&
          namedOutdoorKind(layout.id) != null &&
          !isShop)) {
    return Town3dShellKind.outdoor;
  }
  if (archetype == TownRoomArchetype.home) return Town3dShellKind.home;
  return Town3dShellKind.shop;
}

enum _SlotZone {
  north,
  west,
  east,
  southWest,
  southEast,
  islandNorth,
  islandSouth,
}

typedef _DisplaySlot = ({
  _SlotZone zone,
  double wx,
  double wy,
  double floorZ,
  TownPoint standWorld,
  double facingYaw,
  bool alongYAxis,
});

/// Builds a deterministic, non-overlapping 4-corner 3D room specification from [layout] and [archetype].
Town3dRoomSpec generic3dRoomSpec(
  TownRoomLayout layout,
  TownRoomArchetype archetype, {
  Map<String, TownItem>? itemsById,
  Map<String, String> propIdOverrides = const {},
}) {
  final kind = generic3dTemplateKind(layout, archetype);
  final outdoorKind = outdoorKindOf(layout.id);
  final variantSeed = _hashId(layout.id);

  final sx = layout.sizeW / 216.0;
  final sy = layout.sizeH / 384.0;
  final floorSpace = Town3dFloorSpace(
    minLx: 20.0 * sx,
    maxLx: 196.0 * sx,
    minLy: 194.0 * sy,
    maxLy: 368.0 * sy,
    minWx: -_halfW,
    maxWx: _halfW,
    minWy: -_halfD,
    maxWy: _halfD,
  );

  final doorwayResult = _buildDoorways(layout.doorways, kind);
  final surfaceZ = kind == Town3dShellKind.outdoor ? 0.42 : 0.72;
  final slots = _selectDisplaySlots(
    touchCount: layout.touchAreas.length,
    surfaceZ: surfaceZ,
    doorCentersByEdge: doorwayResult.centersByEdge,
  );

  final props = <Town3dPropSpec>[];
  final easels = <Generic3dEaselPlacement>[];
  final occupiedZones = <_SlotZone>{};

  for (var i = 0; i < layout.touchAreas.length && i < slots.length; i++) {
    final ta = layout.touchAreas[i];
    final slot = slots[i];
    occupiedZones.add(slot.zone);

    final resolvedPropId = _resolveTouchAreaPropId(
      ta,
      itemsById: itemsById,
      propIdOverrides: propIdOverrides,
    );

    if (resolvedPropId != null) {
      props.add(
        Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          propId: resolvedPropId,
          wx: slot.wx,
          wy: slot.wy,
          floorZ: slot.floorZ,
          propScale: 0.34,
          angledHeightPx: 66,
          facingYaw: slot.facingYaw,
          standWorld: slot.standWorld,
          fallbackSize: const (w: 0.30, d: 0.30, h: 0.34),
        ),
      );
    } else {
      final artKey = ta.itemId ?? ta.id;
      easels.add(
        Generic3dEaselPlacement(
          itemId: artKey,
          wx: slot.wx,
          wy: slot.wy,
          floorZ: slot.floorZ,
          alongYAxis: slot.alongYAxis,
        ),
      );
      final hitHalfX = slot.alongYAxis ? 0.14 : 0.16;
      final hitHalfY = slot.alongYAxis ? 0.16 : 0.14;
      props.add(
        Town3dPropSpec(
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          propId: null,
          wx: slot.wx,
          wy: slot.wy,
          floorZ: slot.floorZ,
          standWorld: slot.standWorld,
          hitBox: Town3dWorldBox(
            minX: slot.wx - hitHalfX,
            minY: slot.wy - hitHalfY,
            minZ: slot.floorZ,
            maxX: slot.wx + hitHalfX,
            maxY: slot.wy + hitHalfY,
            maxZ: slot.floorZ + 0.34,
          ),
        ),
      );
    }
  }

  final northWanted =
      kind == Town3dShellKind.shop || occupiedZones.contains(_SlotZone.north);
  final northSegments = northWanted
      ? _splitInterval(
          -2.72,
          2.72,
          doorwayResult.centersByEdge[TownDoorwayDirection.north] ?? const [],
        )
      : const <(double, double)>[];
  final westSegments = occupiedZones.contains(_SlotZone.west)
      ? _splitInterval(
          -2.02,
          2.02,
          doorwayResult.centersByEdge[TownDoorwayDirection.west] ?? const [],
        )
      : const <(double, double)>[];
  final eastSegments = occupiedZones.contains(_SlotZone.east)
      ? _splitInterval(
          -2.02,
          2.02,
          doorwayResult.centersByEdge[TownDoorwayDirection.east] ?? const [],
        )
      : const <(double, double)>[];
  final southCenters =
      doorwayResult.centersByEdge[TownDoorwayDirection.south] ?? const [];
  final southFlankSegments = <(double, double)>[
    if (occupiedZones.contains(_SlotZone.southWest))
      ..._splitInterval(-2.72, -0.98, southCenters),
    if (occupiedZones.contains(_SlotZone.southEast))
      ..._splitInterval(0.98, 2.72, southCenters),
  ];

  final islandRowNorth = occupiedZones.contains(_SlotZone.islandNorth);
  final islandRowSouth = occupiedZones.contains(_SlotZone.islandSouth);

  final obstacles = <Town3dObstacleSpec>[
    for (var i = 0; i < northSegments.length; i++)
      Town3dObstacleSpec(
        id: 'generic_north_$i',
        minWx: northSegments[i].$1,
        minWy: -2.72,
        maxWx: northSegments[i].$2,
        maxWy: -2.10,
      ),
    for (var i = 0; i < westSegments.length; i++)
      Town3dObstacleSpec(
        id: 'generic_west_$i',
        minWx: -3.12,
        minWy: westSegments[i].$1,
        maxWx: -2.50,
        maxWy: westSegments[i].$2,
      ),
    for (var i = 0; i < eastSegments.length; i++)
      Town3dObstacleSpec(
        id: 'generic_east_$i',
        minWx: 2.50,
        minWy: eastSegments[i].$1,
        maxWx: 3.12,
        maxWy: eastSegments[i].$2,
      ),
    for (var i = 0; i < southFlankSegments.length; i++)
      Town3dObstacleSpec(
        id: 'generic_south_$i',
        minWx: southFlankSegments[i].$1,
        minWy: 2.10,
        maxWx: southFlankSegments[i].$2,
        maxWy: 2.72,
      ),
    if (islandRowNorth)
      const Town3dObstacleSpec(
        id: 'generic_island_north',
        minWx: -1.52,
        minWy: -0.53,
        maxWx: 1.52,
        maxWy: -0.17,
      ),
    if (islandRowSouth)
      const Town3dObstacleSpec(
        id: 'generic_island_south',
        minWx: -1.52,
        minWy: 0.37,
        maxWx: 1.52,
        maxWy: 0.73,
      ),
  ];

  final safeSpots = _resolveSafeSpots(
    layout: layout,
    floorSpace: floorSpace,
    obstacles: obstacles,
  );

  final geometryPlan = Generic3dGeometryPlan(
    halfW: _halfW,
    halfD: _halfD,
    wallH: _wallH,
    wallT: _wallT,
    surfaceZ: surfaceZ,
    variantSeed: variantSeed,
    outdoorKind: outdoorKind,
    doorways: doorwayResult.placements,
    northSegments: northSegments,
    westSegments: westSegments,
    eastSegments: eastSegments,
    southFlankSegments: southFlankSegments,
    islandRowNorth: islandRowNorth,
    islandRowSouth: islandRowSouth,
    easels: easels,
  );

  return Town3dRoomSpec(
    roomId: layout.id,
    floorSpace: floorSpace,
    safeSpots: safeSpots,
    obstacles: obstacles,
    doorways: doorwayResult.specs,
    props: props,
    shell: buildGeneric3dShell(
      kind: kind,
      outdoorKind: outdoorKind,
      variantSeed: variantSeed,
      halfW: _halfW,
      halfD: _halfD,
      wallH: _wallH,
      wallT: _wallT,
    ),
    floorSunPatch: kind == Town3dShellKind.outdoor
        ? const (centerX: 0.0, centerY: 0.0, radiusX: 2.2, radiusY: 1.9)
        : const (centerX: 0.4, centerY: -0.4, radiusX: 1.5, radiusY: 1.2),
    ceilingLampPool: kind == Town3dShellKind.outdoor
        ? null
        : const (wx: 0.0, wy: -0.1),
    width: 1260,
    height: 1080,
    scale: 136.0,
    originX: 0.0,
    originY: 156.0,
    customGeometry: (e, b, _, _, _, _) =>
        drawGeneric3dRoomGeometry(e, b, kind, geometryPlan),
  );
}

String? _resolveTouchAreaPropId(
  TownTouchArea ta, {
  Map<String, TownItem>? itemsById,
  required Map<String, String> propIdOverrides,
}) {
  final override = propIdOverrides[ta.id];
  if (override != null && override.isNotEmpty) return override;
  final itemId = ta.itemId;
  if (itemId == null) return null;
  final tags = itemsById?[itemId]?.tags ?? const <String>[];
  return TownItemSprites.spriteFor(itemId, has: _isCompact3dProp, tags: tags);
}

({
  List<Town3dDoorwaySpec> specs,
  List<Generic3dDoorwayPlacement> placements,
  Map<TownDoorwayDirection, List<double>> centersByEdge,
})
_buildDoorways(List<TownRoomDoorway> doorways, Town3dShellKind kind) {
  final isOutdoor = kind == Town3dShellKind.outdoor;
  final grouped = <TownDoorwayDirection, List<TownRoomDoorway>>{};
  for (final d in doorways) {
    final edge = d.direction == TownDoorwayDirection.exit
        ? TownDoorwayDirection.south
        : d.direction;
    (grouped[edge] ??= []).add(d);
  }

  final specs = <Town3dDoorwaySpec>[];
  final placements = <Generic3dDoorwayPlacement>[];
  final centersByEdge = <TownDoorwayDirection, List<double>>{};

  for (final entry in grouped.entries) {
    final edge = entry.key;
    final list = entry.value;
    final edgeCenters = <double>[];
    for (var i = 0; i < list.length; i++) {
      final d = list[i];
      final c = list.length == 1 ? 0.0 : -1.5 + (3.0 * i) / (list.length - 1);
      edgeCenters.add(c);
      placements.add(
        Generic3dDoorwayPlacement(direction: edge, centerAlongWall: c),
      );
      specs.add(_doorwaySpecForEdge(d.id, edge, c, isOutdoor: isOutdoor));
    }
    centersByEdge[edge] = edgeCenters;
  }

  return (specs: specs, placements: placements, centersByEdge: centersByEdge);
}

Town3dDoorwaySpec _doorwaySpecForEdge(
  String id,
  TownDoorwayDirection edge,
  double c, {
  required bool isOutdoor,
}) {
  switch (edge) {
    case TownDoorwayDirection.south || TownDoorwayDirection.exit:
      final mat = (x0: c - 0.58, y0: _halfD - 0.50, x1: c + 0.58, y1: _halfD);
      final threshold = (x: c, y: _halfD - 0.34);
      final stand = (x: c, y: _halfD - 0.62);
      return Town3dDoorwaySpec(
        id: id,
        thresholdWorld: threshold,
        standWorld: stand,
        hitBox: isOutdoor
            ? Town3dWorldBox(
                minX: c - 0.61,
                minY: _halfD - 0.50,
                minZ: 0.0,
                maxX: c + 0.61,
                maxY: _halfD,
                maxZ: 0.44,
              )
            : Town3dWorldBox(
                minX: c - 0.60,
                minY: _halfD - 0.12,
                minZ: 0.0,
                maxX: c + 0.60,
                maxY: _halfD + 0.08,
                maxZ: 2.05,
              ),
        cutawayHitBox: isOutdoor
            ? null
            : Town3dWorldBox(
                minX: c - 0.60,
                minY: _halfD - 0.50,
                minZ: 0.0,
                maxX: c + 0.60,
                maxY: _halfD,
                maxZ: 0.38,
              ),
        visibleNormal: isOutdoor ? null : const (x: 0.0, y: -1.0),
        worldCenter: (x: c, y: _halfD - 0.20, z: 0.0),
        drawMat: true,
        matRect: mat,
      );
    case TownDoorwayDirection.north:
      final mat = (x0: c - 0.58, y0: -_halfD, x1: c + 0.58, y1: -_halfD + 0.50);
      final threshold = (x: c, y: -_halfD + 0.34);
      final stand = (x: c, y: -_halfD + 0.62);
      return Town3dDoorwaySpec(
        id: id,
        thresholdWorld: threshold,
        standWorld: stand,
        hitBox: isOutdoor
            ? Town3dWorldBox(
                minX: c - 0.61,
                minY: -_halfD,
                minZ: 0.0,
                maxX: c + 0.61,
                maxY: -_halfD + 0.50,
                maxZ: 0.44,
              )
            : Town3dWorldBox(
                minX: c - 0.60,
                minY: -_halfD - 0.08,
                minZ: 0.0,
                maxX: c + 0.60,
                maxY: -_halfD + 0.12,
                maxZ: 2.05,
              ),
        cutawayHitBox: isOutdoor
            ? null
            : Town3dWorldBox(
                minX: c - 0.60,
                minY: -_halfD,
                minZ: 0.0,
                maxX: c + 0.60,
                maxY: -_halfD + 0.50,
                maxZ: 0.38,
              ),
        visibleNormal: isOutdoor ? null : const (x: 0.0, y: 1.0),
        worldCenter: (x: c, y: -_halfD + 0.20, z: 0.0),
        drawMat: true,
        matRect: mat,
      );
    case TownDoorwayDirection.west:
      final mat = (x0: -_halfW, y0: c - 0.58, x1: -_halfW + 0.50, y1: c + 0.58);
      final threshold = (x: -_halfW + 0.34, y: c);
      final stand = (x: -_halfW + 0.62, y: c);
      return Town3dDoorwaySpec(
        id: id,
        thresholdWorld: threshold,
        standWorld: stand,
        hitBox: isOutdoor
            ? Town3dWorldBox(
                minX: -_halfW,
                minY: c - 0.61,
                minZ: 0.0,
                maxX: -_halfW + 0.50,
                maxY: c + 0.61,
                maxZ: 0.44,
              )
            : Town3dWorldBox(
                minX: -_halfW - 0.08,
                minY: c - 0.60,
                minZ: 0.0,
                maxX: -_halfW + 0.12,
                maxY: c + 0.60,
                maxZ: 2.05,
              ),
        cutawayHitBox: isOutdoor
            ? null
            : Town3dWorldBox(
                minX: -_halfW,
                minY: c - 0.60,
                minZ: 0.0,
                maxX: -_halfW + 0.50,
                maxY: c + 0.60,
                maxZ: 0.38,
              ),
        visibleNormal: isOutdoor ? null : const (x: 1.0, y: 0.0),
        worldCenter: (x: -_halfW + 0.20, y: c, z: 0.0),
        drawMat: true,
        matRect: mat,
      );
    case TownDoorwayDirection.east:
      final mat = (x0: _halfW - 0.50, y0: c - 0.58, x1: _halfW, y1: c + 0.58);
      final threshold = (x: _halfW - 0.34, y: c);
      final stand = (x: _halfW - 0.62, y: c);
      return Town3dDoorwaySpec(
        id: id,
        thresholdWorld: threshold,
        standWorld: stand,
        hitBox: isOutdoor
            ? Town3dWorldBox(
                minX: _halfW - 0.50,
                minY: c - 0.61,
                minZ: 0.0,
                maxX: _halfW,
                maxY: c + 0.61,
                maxZ: 0.44,
              )
            : Town3dWorldBox(
                minX: _halfW - 0.12,
                minY: c - 0.60,
                minZ: 0.0,
                maxX: _halfW + 0.08,
                maxY: c + 0.60,
                maxZ: 2.05,
              ),
        cutawayHitBox: isOutdoor
            ? null
            : Town3dWorldBox(
                minX: _halfW - 0.50,
                minY: c - 0.60,
                minZ: 0.0,
                maxX: _halfW,
                maxY: c + 0.60,
                maxZ: 0.38,
              ),
        visibleNormal: isOutdoor ? null : const (x: -1.0, y: 0.0),
        worldCenter: (x: _halfW - 0.20, y: c, z: 0.0),
        drawMat: true,
        matRect: mat,
      );
  }
}

List<_DisplaySlot> _selectDisplaySlots({
  required int touchCount,
  required double surfaceZ,
  required Map<TownDoorwayDirection, List<double>> doorCentersByEdge,
}) {
  bool clearOfDoors(TownDoorwayDirection edge, double coord) {
    final doors = doorCentersByEdge[edge];
    if (doors == null) return true;
    for (final dc in doors) {
      if ((coord - dc).abs() < 0.85) return false;
    }
    return true;
  }

  const northXs = [-2.40, -1.80, -1.20, -0.60, 0.0, 0.60, 1.20, 1.80, 2.40];
  const sideYs = [-1.74, -1.16, -0.58, 0.0, 0.58, 1.16, 1.74];
  const southXs = [-2.40, -1.80, -1.20, 1.20, 1.80, 2.40];
  const islandXs = [-1.20, -0.40, 0.40, 1.20];

  final north = [
    for (final wx in northXs)
      if (clearOfDoors(TownDoorwayDirection.north, wx))
        (
          zone: _SlotZone.north,
          wx: wx,
          wy: -2.38,
          floorZ: surfaceZ,
          standWorld: (x: wx, y: -1.78),
          facingYaw: math.pi / 2,
          alongYAxis: false,
        ),
  ];
  final west = [
    for (final wy in sideYs)
      if (clearOfDoors(TownDoorwayDirection.west, wy))
        (
          zone: _SlotZone.west,
          wx: -2.80,
          wy: wy,
          floorZ: surfaceZ,
          standWorld: (x: -2.18, y: wy),
          facingYaw: 0.0,
          alongYAxis: true,
        ),
  ];
  final east = [
    for (final wy in sideYs)
      if (clearOfDoors(TownDoorwayDirection.east, wy))
        (
          zone: _SlotZone.east,
          wx: 2.80,
          wy: wy,
          floorZ: surfaceZ,
          standWorld: (x: 2.18, y: wy),
          facingYaw: math.pi,
          alongYAxis: true,
        ),
  ];
  final south = [
    for (final wx in southXs)
      if (clearOfDoors(TownDoorwayDirection.south, wx))
        (
          zone: wx < 0 ? _SlotZone.southWest : _SlotZone.southEast,
          wx: wx,
          wy: 2.38,
          floorZ: surfaceZ,
          standWorld: (x: wx, y: 1.82),
          facingYaw: -math.pi / 2,
          alongYAxis: false,
        ),
  ];

  final perimeter = touchCount <= 9
      ? _balancedPerimeterOrder(north, west, east, south)
      : [...north, ...west, ...east, ...south];

  if (touchCount <= perimeter.length) {
    return perimeter;
  }

  return [
    ...perimeter,
    for (final wx in islandXs)
      (
        zone: _SlotZone.islandNorth,
        wx: wx,
        wy: -0.35,
        floorZ: surfaceZ,
        standWorld: (x: wx, y: -0.80),
        facingYaw: math.pi / 2,
        alongYAxis: false,
      ),
    for (final wx in islandXs)
      (
        zone: _SlotZone.islandSouth,
        wx: wx,
        wy: 0.55,
        floorZ: surfaceZ,
        standWorld: (x: wx, y: 1.00),
        facingYaw: math.pi / 2,
        alongYAxis: false,
      ),
  ];
}

List<_DisplaySlot> _balancedPerimeterOrder(
  List<_DisplaySlot> north,
  List<_DisplaySlot> west,
  List<_DisplaySlot> east,
  List<_DisplaySlot> south,
) {
  List<_DisplaySlot> centerOut(List<_DisplaySlot> list) {
    final copy = List<_DisplaySlot>.of(list);
    copy.sort((a, b) {
      final da = (a.zone == _SlotZone.west || a.zone == _SlotZone.east)
          ? a.wy.abs()
          : a.wx.abs();
      final db = (b.zone == _SlotZone.west || b.zone == _SlotZone.east)
          ? b.wy.abs()
          : b.wx.abs();
      return da.compareTo(db);
    });
    return copy;
  }

  final n = centerOut(north);
  final w = centerOut(west);
  final e = centerOut(east);
  final out = <_DisplaySlot>[];
  final maxLen = math.max(n.length, math.max(w.length, e.length));
  for (var i = 0; i < maxLen; i++) {
    if (i < n.length) out.add(n[i]);
    if (i < w.length) out.add(w[i]);
    if (i < e.length) out.add(e[i]);
  }
  out.addAll(south);
  return out;
}

List<(double, double)> _splitInterval(
  double lo,
  double hi,
  List<double> doorCenters,
) {
  var segments = <(double, double)>[(lo, hi)];
  for (final c in doorCenters) {
    final cutLo = c - _doorGapHalf;
    final cutHi = c + _doorGapHalf;
    final next = <(double, double)>[];
    for (final seg in segments) {
      if (cutHi <= seg.$1 || cutLo >= seg.$2) {
        next.add(seg);
      } else {
        if (cutLo - seg.$1 >= 0.18) next.add((seg.$1, cutLo));
        if (seg.$2 - cutHi >= 0.18) next.add((cutHi, seg.$2));
      }
    }
    segments = next;
  }
  return segments;
}

Map<String, TownPoint> _resolveSafeSpots({
  required TownRoomLayout layout,
  required Town3dFloorSpace floorSpace,
  required List<Town3dObstacleSpec> obstacles,
}) {
  final minWx = -_halfW + 0.45;
  final maxWx = _halfW - 0.45;
  final minWy = -_halfD + 0.45;
  final maxWy = _halfD - 0.45;

  bool isClear(double wx, double wy) {
    if (wx < minWx || wx > maxWx || wy < minWy || wy > maxWy) return false;
    for (final o in obstacles) {
      if (wx >= o.minWx - 0.16 &&
          wx <= o.maxWx + 0.16 &&
          wy >= o.minWy - 0.16 &&
          wy <= o.maxWy + 0.16) {
        return false;
      }
    }
    return true;
  }

  TownPoint resolveOne(TownPoint raw) {
    final w = floorSpace.toWorld(raw.x, raw.y);
    var wx = w.x.clamp(minWx, maxWx);
    var wy = w.y.clamp(minWy, maxWy);

    if (!isClear(wx, wy)) {
      const targetX = 0.0;
      const targetY = 0.35;
      var resolved = false;
      for (var step = 1; step <= 20; step++) {
        final t = step / 20.0;
        final cx = wx + (targetX - wx) * t;
        final cy = wy + (targetY - wy) * t;
        if (isClear(cx, cy)) {
          wx = cx;
          wy = cy;
          resolved = true;
          break;
        }
      }
      if (!resolved) {
        for (var r = 0.25; r <= 2.5 && !resolved; r += 0.25) {
          for (var a = 0; a < 16; a++) {
            final ang = a * (math.pi * 2 / 16);
            final cx = targetX + math.cos(ang) * r;
            final cy = targetY + math.sin(ang) * r;
            if (isClear(cx, cy)) {
              wx = cx;
              wy = cy;
              resolved = true;
              break;
            }
          }
        }
      }
    }
    final l = floorSpace.toLayout(wx, wy);
    return (x: l.x, y: l.y);
  }

  final out = <String, TownPoint>{};
  for (final e in layout.spots.entries) {
    out[e.key] = resolveOne(e.value);
  }
  out.putIfAbsent(
    'spawn',
    () => resolveOne((x: layout.sizeW * 0.5, y: layout.sizeH * 0.85)),
  );
  return Map.unmodifiable(out);
}
