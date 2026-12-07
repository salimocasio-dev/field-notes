import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_bathroom_3d.dart';
import 'package:feature_town/src/rooms/town_bedroom_3d.dart';
import 'package:feature_town/src/rooms/town_kitchen_3d.dart';
import 'package:feature_town/src/rooms/town_living_3d.dart';
import 'package:feature_town/src/rooms/town_patio_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';

/// Builds the true 3D 4-corner diorama scene for [roomId], or `null` for 2D rooms.
Town3dRoomScene? createTown3dRoomScene(
  String roomId, {
  TownPointPack? pointPack,
  TownAngledPropPack? angledPropPack,
}) => switch (roomId) {
  'family_house_kitchen' => TownKitchen3dScene(
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  'family_house_front' => Town3dSpecRoomScene(
    spec: familyHouseFront3dSpec,
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  'family_house_living' => TownLiving3dScene(
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  'family_house_patio' => TownPatio3dScene(
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  'family_house_bedroom' => TownBedroom3dScene(
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  'family_house_bathroom' => TownBathroom3dScene(
    pointPack: pointPack,
    angledPropPack: angledPropPack,
  ),
  _ => null,
};
