import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';

/// The one list of scripted rooms.
abstract final class RoomScripts {
  /// The script for [roomId], or null when the room plays without one.
  static RoomScript? forRoom(
    String roomId,
    TownPack pack, {
    required bool isA1KidMode,
  }) =>
      FamilyHouseScript.forRoom(roomId, pack, isA1KidMode: isA1KidMode) ??
      PorchRoomScript.forRoom(roomId, pack, isA1KidMode: isA1KidMode);
}
