import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';

/// 24x24 vector icons shared between the 44px `family_house` door plates and
/// the 1-tap 6-tile house floor plan overlay.
abstract final class HouseDoorIcons {
  /// Porch (`family_house_front` — "El frente"): tall glass with rim & liquid.
  static const NocheIconData frontGlass = NocheIconData([
    NocheIconShape('M7 4H17L15.6 20H8.4L7 4Z'),
    NocheIconShape('M7.8 11.5H16.2'),
  ]);

  /// Living room (`family_house_living` — "La sala"): sofa backrest & seat.
  static const NocheIconData livingSofa = NocheIconData([
    NocheIconShape('M5 10V7A2 2 0 0 1 7 5H17A2 2 0 0 1 19 7V10'),
    NocheIconShape('M4 10H20V16H4Z'),
    NocheIconShape('M6 16V19M18 16V19'),
  ]);

  /// Kitchen (`family_house_kitchen` — "La cocina"): plate & fork beside it.
  static final NocheIconData kitchenPlateFork = NocheIconData([
    NocheIconShape(nocheSvgCircle(10, 12, 5.5)),
    NocheIconShape(nocheSvgCircle(10, 12, 2.5)),
    const NocheIconShape('M18.5 5V19M17 5V9.5A1.5 1.5 0 0 0 20 9.5V5'),
  ]);

  /// Patio (`family_house_patio` — "El patio"): tropical sun & blossom petals.
  static final NocheIconData patioFlowerSun = NocheIconData([
    NocheIconShape(nocheSvgCircle(12, 12, 3.2)),
    const NocheIconShape(
      'M12 3.5V6.5M12 17.5V20.5M3.5 12H6.5M17.5 12H20.5M6 6L8.2 8.2M15.8 15.8L18 18M18 6L15.8 8.2M8.2 15.8L6 18',
    ),
  ]);

  /// Bedroom (`family_house_bedroom` — "El cuarto"): bed, headboard & pillow.
  static const NocheIconData bedroomBed = NocheIconData([
    NocheIconShape('M4 7V18M20 11V18M4 14H20'),
    NocheIconShape('M5.5 9.5H10.5V12.5H5.5Z'),
    NocheIconShape('M11 10.5H19V14H11Z'),
  ]);

  /// Bathroom (`family_house_bathroom` — "El baño"): faucet tap & soap drop.
  static const NocheIconData bathroomTapSoap = NocheIconData([
    NocheIconShape('M5 8H14A3 3 0 0 1 17 11V12'),
    NocheIconShape('M9 5V8M7 5H11'),
    NocheIconShape(
      'M17 14.5C15.5 16.5 15 17.5 15 18.5A2 2 0 0 0 19 18.5C19 17.5 18.5 16.5 17 14.5Z',
    ),
  ]);

  static NocheIconData _forKind(HouseDoorIconKind kind) => switch (kind) {
    HouseDoorIconKind.frontGlass => frontGlass,
    HouseDoorIconKind.livingSofa => livingSofa,
    HouseDoorIconKind.kitchenPlateFork => kitchenPlateFork,
    HouseDoorIconKind.patioFlowerSun => patioFlowerSun,
    HouseDoorIconKind.bedroomBed => bedroomBed,
    HouseDoorIconKind.bathroomTapSoap => bathroomTapSoap,
  };

  /// Resolves the 24x24 [NocheIconData] for a house room ID.
  static NocheIconData forRoomId(String roomId) =>
      HouseFloorPlanGraph.isHouseRoom(roomId)
      ? _forKind(HouseFloorPlanGraph.iconKindForRoom(roomId))
      : NocheIcons.map;

  /// Resolves the icon for a house doorway or `exit_to_town_map`.
  static NocheIconData forDoorwayId(String doorwayId, {String? targetRoomId}) {
    if (doorwayId == 'exit_to_town_map') return NocheIcons.map;
    if (targetRoomId != null && HouseFloorPlanGraph.isHouseRoom(targetRoomId)) {
      return forRoomId(targetRoomId);
    }
    return _forKind(
      HouseFloorPlanGraph.iconKindForDoorway(
        doorwayId,
        targetRoomId: targetRoomId,
      ),
    );
  }
}
