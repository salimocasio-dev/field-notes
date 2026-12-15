import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_town/src/room/room_doorway_layout.dart'
    show RoomDoorwayViewport;

/// The layer over the stage that holds [under] and, above it, one [NocheTag]
/// per doorway the kid can use (plus any momentarily locked doorway).
class RoomDoorwaySigns extends StatelessWidget {
  const RoomDoorwaySigns({
    super.key,
    required this.under,
    required this.viewport,
    required this.bundle,
    required this.pack,
    required this.locale,
    required this.corner,
    required this.block,
    required this.canOpenMap,
    required this.hiddenDoorwayIds,
    required this.guidedDoorwayId,
    required this.ignoreTaps,
    required this.onTapDoorway,
    this.hideTownMapDoorways = false,
    this.hideAllTags = false,
    this.characterRects = const [],
    this.avoidRects = const [],
    this.propCenters = const [],
    this.needBadge,
    this.doorMode = HouseDoorMode.quiet,
    this.playerWorldPos,
    this.tappedDoorwayId,
    this.lockedDoorwayId,
    this.suppressedDoorwayIds = const {},
    this.reduceMotion = false,
  });

  /// Rotates world doorway [direction] into screen-relative placement for [corner].
  static TownDoorwayDirection screenDirectionForCorner(
    TownDoorwayDirection direction,
    TownRoomCorner corner,
  ) => RoomDoorwayLayout.screenDirectionForCorner(direction, corner);

  final List<Widget> under;
  final RoomDoorwayViewport viewport;
  final TownRoomVisualBundle bundle;
  final TownPack pack;
  final Locale locale;
  final TownRoomCorner corner;
  final TownTimeBlock block;
  final bool canOpenMap;
  final Set<String> hiddenDoorwayIds;
  final String? guidedDoorwayId;
  final bool ignoreTaps;
  final ValueChanged<TownRoomDoorway> onTapDoorway;
  final HouseDoorMode doorMode;
  final TownPoint? playerWorldPos;
  final String? tappedDoorwayId;
  final String? lockedDoorwayId;
  final Set<String> suppressedDoorwayIds;
  final bool reduceMotion;
  final bool hideTownMapDoorways;
  final bool hideAllTags;
  final List<Rect> characterRects;
  final List<Rect> avoidRects;
  final List<Rect> propCenters;
  final Rect? needBadge;

  @override
  Widget build(BuildContext context) {
    final dir = pack.language.uiTextDirection;
    final isHouse = HouseFloorPlan.isHouseRoom(bundle.layout.id);
    final slots = RoomDoorwayLayout.resolveRoomSlots(
      viewport: viewport,
      bundle: bundle,
      pack: pack,
      locale: locale,
      corner: corner,
      block: block,
      canOpenMap: canOpenMap,
      hiddenDoorwayIds: hiddenDoorwayIds,
      guidedDoorwayId: guidedDoorwayId,
      isHouse: isHouse,
      doorMode: doorMode,
      hideTownMapDoorways: hideTownMapDoorways,
      playerWorldPos: playerWorldPos,
      tappedDoorwayId: tappedDoorwayId,
      lockedDoorwayId: lockedDoorwayId,
      suppressedDoorwayIds: suppressedDoorwayIds,
      characterRects: [...characterRects, ?needBadge],
      avoidRects: avoidRects,
      propCenters: propCenters,
      labelFor: (d) => TownDoorwaySign.resolveLabel(d, pack),
    );
    final orderedSlots = [
      for (final slot in slots)
        if (slot.state == NocheTagState.rest ||
            slot.state == NocheTagState.locked)
          slot,
      for (final slot in slots)
        if (slot.state != NocheTagState.rest &&
            slot.state != NocheTagState.locked)
          slot,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        ...under,
        for (final slot in orderedSlots)
          PositionedDirectional(
            start: slot.slotLeft,
            top: slot.slotTop,
            width: slot.slotWidth,
            height: NocheSize.touch,
            child: IgnorePointer(
              ignoring: ignoreTaps || hideAllTags,
              child: ExcludeSemantics(
                excluding: hideAllTags,
                child: AnimatedOpacity(
                  opacity: hideAllTags ? 0.0 : 1.0,
                  duration: reduceMotion ? Duration.zero : NocheMotion.quick,
                  child: Directionality(
                    textDirection: dir,
                    child: Align(
                      alignment: NocheTag.anchorFor(slot.growToward),
                      child: TownDoorwaySign(
                        key: TownRoomKeys.doorwaySignKey(slot.doorway.id),
                        doorway: slot.doorway,
                        pack: pack,
                        dir: dir,
                        locale: locale,
                        state: slot.state,
                        growToward: slot.growToward,
                        isHousePlate: isHouse,
                        onTap: slot.state == NocheTagState.locked
                            ? null
                            : () => onTapDoorway(slot.doorway),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
