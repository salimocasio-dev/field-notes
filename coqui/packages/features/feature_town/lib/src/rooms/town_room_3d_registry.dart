import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/generic_3d_room_spec.dart';
import 'package:feature_town/src/rooms/specs/bathroom.dart';
import 'package:feature_town/src/rooms/specs/bedroom.dart';
import 'package:feature_town/src/rooms/specs/colmado_interior.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/specs/home_doorstep.dart';
import 'package:feature_town/src/rooms/specs/home_kitchen.dart';
import 'package:feature_town/src/rooms/specs/home_living.dart';
import 'package:feature_town/src/rooms/specs/kitchen.dart';
import 'package:feature_town/src/rooms/specs/living.dart';
import 'package:feature_town/src/rooms/specs/park.dart';
import 'package:feature_town/src/rooms/specs/patio.dart';
import 'package:feature_town/src/rooms/specs/plaza_square.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_room_art.dart';

/// Builds the true 3D 4-corner diorama scene for [roomId], falling back to
/// the archetype-based [generic3dRoomSpec] for all non-authored room IDs.
Town3dRoomScene createTown3dRoomScene(
  String roomId, {
  TownPointPack? pointPack,
  TownAngledPropPack? angledPropPack,
  TownRoomLayout? layout,
  TownRoomArchetype? archetype,
  Map<String, TownItem>? itemsById,
  Map<String, String> propIdOverrides = const {},
}) {
  switch (roomId) {
    case 'family_house_kitchen':
      return Town3dSpecRoomScene(
        spec: familyHouseKitchen3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'family_house_front':
      return Town3dSpecRoomScene(
        spec: familyHouseFront3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'family_house_living':
      return Town3dSpecRoomScene(
        spec: familyHouseLiving3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'family_house_patio':
      return Town3dSpecRoomScene(
        spec: familyHousePatio3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'family_house_bedroom':
      return Town3dSpecRoomScene(
        spec: familyHouseBedroom3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'family_house_bathroom':
      return Town3dSpecRoomScene(
        spec: familyHouseBathroom3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'colmado_interior':
      return Town3dSpecRoomScene(
        spec: colmadoInterior3dSpec(layout: layout),
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'plaza_square':
      return Town3dSpecRoomScene(
        spec: plazaSquare3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'home_living':
      return Town3dSpecRoomScene(
        spec: homeLiving3dSpec(layout: layout),
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'home_kitchen':
      return Town3dSpecRoomScene(
        spec: homeKitchen3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'home_doorstep':
      return Town3dSpecRoomScene(
        spec: homeDoorstep3dSpec,
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
    case 'park_path':
    case 'park_grounds':
      return Town3dSpecRoomScene(
        spec: parkRoom3dSpec(
          layout ??
              TownRoomLayout(
                id: roomId,
                buildingId: 'town_park',
                level: CefrLevel.a1,
                sizeW: 216,
                sizeH: 384,
              ),
          itemsById: itemsById,
          propIdOverrides: propIdOverrides,
        ),
        pointPack: pointPack,
        angledPropPack: angledPropPack,
      );
  }
  final effectiveLayout =
      layout ??
      TownRoomLayout(
        id: roomId,
        buildingId: roomId,
        level: CefrLevel.a1,
        sizeW: 216,
        sizeH: 384,
      );
  final effectiveArchetype =
      archetype ??
      TownRoomArt.classifyArchetype(
        layout: effectiveLayout,
        isHomeBuilding: false,
      );
  return Town3dSpecRoomScene(
    spec: generic3dRoomSpec(
      effectiveLayout,
      effectiveArchetype,
      itemsById: itemsById,
      propIdOverrides: propIdOverrides,
    ),
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  );
}
