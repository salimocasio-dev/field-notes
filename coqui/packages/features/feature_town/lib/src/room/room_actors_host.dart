import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Where the kid goes to use the surface tray that a tap opened.
typedef RoomTrayOpening = ({String touchAreaId, String? standSpotId});

void _noop() {}
void _noopDoor(TownRoomDoorway d) {}
void _noopReached(TownRoomDoorway d, {required bool react}) {}
RoomTrayOpening? _noTray(RoomTapBound tap) => null;

/// What the screen does for [RoomActorsController]. Everything that is not
/// the kid's own walking stays on the screen side of this line.
final class RoomActorsHost {
  const RoomActorsHost({
    required this.reduceMotion,
    required this.canOpenMap,
    required this.timeBlock,
    this.isScriptDoorway = _never,
    this.spotById = _nullSpot,
    this.npcStandSpot = _nullSpot,
    this.npcOrigin = _nullSpot,
    this.propStates = _emptyStates,
    this.walkBeforeNpcAct = _neverBool,
    this.turnCorner = _noopCorner,
    this.requestRender = _noop,
    this.onTapAck = _noop,
    this.onPlayerMoved = _noopPoint,
    this.onPropTap = _noopProp,
    this.onNpcTap = _noopNpc,
    this.onScriptAct = _noopAct,
    this.onDrinkHeld = _noop,
    this.onFloorTap = _noopFloor,
    this.onDoorwayActivated = _noop,
    this.cancelRoute = _noop,
    this.scriptedHouse = _neverBool,
    this.onScriptDoorReached = _noopReached,
    this.onEnterDoorway = _noopDoor,
    this.openTrayFor = _noTray,
  });

  static Map<String, String> _emptyStates() => const {};
  static bool _never(String id) => false;
  static bool _neverBool() => false;
  static TownPoint? _nullSpot(String id) => null;
  static void _noopCorner(TownRoomCorner c) {}
  static void _noopPoint(TownPoint p) {}
  static void _noopProp(String touchAreaId, String? itemId) {}
  static void _noopNpc(String npcId) {}
  static void _noopAct(RoomTapBound tap) {}
  static void _noopFloor({required bool is3d, required VoidCallback walk}) =>
      walk();

  final bool Function() reduceMotion;
  final bool Function() canOpenMap;
  final TownTimeBlock Function() timeBlock;

  /// Whether the room script decides what [doorwayId] does.
  final bool Function(String doorwayId) isScriptDoorway;

  final TownPoint? Function(String spotId) spotById;
  final TownPoint? Function(String npcId) npcStandSpot;
  final bool Function() walkBeforeNpcAct;
  final TownPoint? Function(String) npcOrigin;
  final Map<String, String> Function() propStates;
  final void Function(TownRoomCorner corner) turnCorner;
  final VoidCallback requestRender;

  /// A soft tone: the tap was heard and its action waits for the kid.
  final VoidCallback onTapAck;

  final void Function(TownPoint dest) onPlayerMoved;
  final void Function(String touchAreaId, String? itemId) onPropTap;
  final void Function(String npcId) onNpcTap;
  final void Function(RoomTapBound tap) onScriptAct;
  final VoidCallback onDrinkHeld;

  final void Function({required bool is3d, required VoidCallback walk})
  onFloorTap;
  final VoidCallback onDoorwayActivated;
  final VoidCallback cancelRoute;
  final bool Function() scriptedHouse;

  /// The kid is at a script doorway; the script may then send them through.
  final void Function(TownRoomDoorway door, {required bool react})
  onScriptDoorReached;
  final void Function(TownRoomDoorway door) onEnterDoorway;

  /// A tap on a script target: opens the surface tray when the tap should and
  /// says where the kid walks (then nothing else happens); null otherwise.
  final RoomTrayOpening? Function(RoomTapBound tap) openTrayFor;
}
