import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Spatial routing helpers and the compact 6-tile house floor plan overlay.
abstract final class HouseFloorPlan {
  static List<String> get houseRoomIds => HouseFloorPlanGraph.houseRoomIds;

  /// Whether [roomId] is one of the 6 house rooms.
  static bool isHouseRoom(String roomId) =>
      HouseFloorPlanGraph.isHouseRoom(roomId);

  /// Computes shortest room sequence from [fromRoomId] to [toRoomId].
  static List<String> shortestPath(String fromRoomId, String toRoomId) =>
      HouseFloorPlanGraph.shortestPath(fromRoomId, toRoomId);

  /// Returns doorway ID connecting [fromRoomId] to [toRoomId].
  static String? doorwayBetween(String fromRoomId, String toRoomId) =>
      HouseFloorPlanGraph.doorwayBetween(fromRoomId, toRoomId);

  /// Resolves the next doorway ID from [layout] toward [targetRoomId].
  static String? nextDoorwayId(TownRoomLayout layout, String targetRoomId) =>
      HouseFloorPlanGraph.nextDoorwayId(layout, targetRoomId);

  /// Whether stepping from [fromRoomId] into [enteredRoomId] stays on path.
  static bool isOnShortestPath(
    String fromRoomId,
    String enteredRoomId,
    String targetRoomId,
  ) => HouseFloorPlanGraph.isOnShortestPath(
    fromRoomId,
    enteredRoomId,
    targetRoomId,
  );

  /// Resolves short localized room name from [pack.signs], falling back cleanly.
  static String labelForRoom(String roomId, TownPack pack) {
    final signKey = HouseFloorPlanGraph.signKeys[roomId];
    final raw = signKey != null ? pack.signs[signKey]?.trim() : null;
    if (raw != null && raw.isNotEmpty) {
      final head = raw.split(' — ').first.trim();
      if (head.isNotEmpty) return head;
    }
    return TownWording.roomFallbackLabel(roomId);
  }

  static TownRoomDoorway? directDoorway(
    TownRoomLayout? layout,
    String roomId,
    Set<String> hiddenDoorwayIds,
  ) => layout?.doorways
      .where(
        (d) =>
            d.targetKind == TownDoorwayTargetKind.room &&
            d.targetRoomId == roomId &&
            !hiddenDoorwayIds.contains(d.id) &&
            RoomWalkStep.isActionableDoorway(d, canOpenMap: false),
      )
      .firstOrNull;

  /// Mounts the house floor plan overlay and routes room tile taps cleanly.
  static Widget buildOverlay({
    required RoomScreenHost host,
    required RoomSession session,
    required RoomActorsController actors,
    required TownRoomVisualBundle bundle,
    required TownPack pack,
  }) {
    final hiddenDoors =
        session.activeScript?.hiddenDoorwayIds ?? const <String>{};
    final script = session.activeScript;
    return HouseFloorPlanOverlay(
      unlockedRoomIds: script is FamilyHouseScript
          ? script.unlockedRoomIds
          : null,
      currentRoomId: bundle.layout.id,
      layout: bundle.layout,
      hiddenDoorwayIds: hiddenDoors,
      pack: pack,
      onDismiss: () => host.update(() => session.floorPlanOpen = false),
      onLockedTap: () =>
          host.services.clips.tone(240.0, dur: 0.06, wave: 'sine', vol: 0.03),
      onSelectRoom: (targetRoomId) {
        host.update(() {
          session.floorPlanOpen = false;
          if (targetRoomId == bundle.layout.id) {
            session.plannedRoomQueue.clear();
            return;
          }
          final activeHidden =
              session.activeScript?.hiddenDoorwayIds ?? const <String>{};
          final direct = directDoorway(
            bundle.layout,
            targetRoomId,
            activeHidden,
          );
          final path = direct == null
              ? shortestPath(bundle.layout.id, targetRoomId)
              : [targetRoomId];
          if (path.isEmpty) return;
          final doorway =
              direct ?? directDoorway(bundle.layout, path.first, activeHidden);
          if (doorway != null) {
            session.plannedRoomQueue = List<String>.of(path);
            session.lastPlannedQueueRoomId = bundle.layout.id;
            actors.walkAlongDoorway(doorway, bundle);
          } else {
            session.plannedRoomQueue.clear();
          }
        });
      },
    );
  }
}

/// Compact 6-tile floor plan overlay anchored beneath the top house title plate.
///
/// Calm neutral surface: shows each room's shared [HouseDoorIcons] 22px icon,
/// Spanish room name, and a small neutral dot exclusively on [currentRoomId]
/// (never glows a target or answer tile).
class HouseFloorPlanOverlay extends StatefulWidget {
  const HouseFloorPlanOverlay({
    super.key,
    required this.currentRoomId,
    required this.pack,
    required this.onSelectRoom,
    required this.onDismiss,
    this.onLockedTap,
    this.layout,
    this.hiddenDoorwayIds = const <String>{},
    this.unlockedRoomIds,
  });

  final String currentRoomId;
  final TownPack pack;
  final ValueChanged<String> onSelectRoom;
  final VoidCallback onDismiss;
  final VoidCallback? onLockedTap;
  final TownRoomLayout? layout;
  final Set<String> hiddenDoorwayIds;
  final Set<String>? unlockedRoomIds;

  @override
  State<HouseFloorPlanOverlay> createState() => _HouseFloorPlanOverlayState();
}

class _HouseFloorPlanOverlayState extends State<HouseFloorPlanOverlay> {
  String? _lockedFeedback;

  bool _isRoomDisabled(String roomId) {
    if (roomId == widget.currentRoomId) return false;
    if (HouseFloorPlan.directDoorway(
          widget.layout,
          roomId,
          widget.hiddenDoorwayIds,
        ) !=
        null) {
      return false;
    }
    final path = HouseFloorPlanGraph.shortestPath(widget.currentRoomId, roomId);
    final String? firstDoorId;
    if (widget.layout != null) {
      firstDoorId = HouseFloorPlanGraph.nextDoorwayId(widget.layout!, roomId);
    } else {
      firstDoorId = path.isEmpty
          ? null
          : HouseFloorPlanGraph.doorwayBetween(
              widget.currentRoomId,
              path.first,
            );
    }
    if (path.isEmpty ||
        firstDoorId == null ||
        widget.hiddenDoorwayIds.contains(firstDoorId)) {
      return true;
    }
    final unlocked = widget.unlockedRoomIds;
    if (unlocked == null) return false;
    if (unlocked.contains(roomId)) return false;
    // Allow 2-hop travel through an already-unlocked La sala hub once the
    // learner has progressed past the front porch into the house interior.
    if (path.length >= 2 &&
        path.first == HouseFloorPlanGraph.livingRoomId &&
        unlocked.contains(HouseFloorPlanGraph.livingRoomId) &&
        widget.currentRoomId != HouseFloorPlanGraph.frontRoomId) {
      final hubLayout = widget.pack.rooms[HouseFloorPlanGraph.livingRoomId];
      if (hubLayout != null &&
          HouseFloorPlan.directDoorway(
                hubLayout,
                roomId,
                widget.hiddenDoorwayIds,
              ) !=
              null) {
        return false;
      }
    }
    return true;
  }

  void _handleTileTap(String roomId, bool disabled) {
    if (!disabled) {
      if (_lockedFeedback != null) {
        setState(() => _lockedFeedback = null);
      }
      widget.onSelectRoom(roomId);
      return;
    }
    widget.onLockedTap?.call();
    final label = HouseFloorPlan.labelForRoom(roomId, widget.pack);
    setState(
      () => _lockedFeedback = TownWording.housePlanRoomLockedHint(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget tileFor(String roomId) {
      final disabled = _isRoomDisabled(roomId);
      return _HousePlanTile(
        roomId: roomId,
        currentRoomId: widget.currentRoomId,
        disabled: disabled,
        pack: widget.pack,
        onTap: (id) => _handleTileTap(id, disabled),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: TownWording.housePlanCloseSemantic,
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDismiss,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topCenter,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                10.0,
                58.0,
                10.0,
                16.0,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 368.0),
                child: Material(
                  key: TownRoomKeys.housePlanOverlayKey,
                  color: NocheColors.panel.withValues(alpha: 0.96),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(NocheSize.cardRadius),
                    side: BorderSide(color: NocheColors.line, width: 1.5),
                  ),
                  elevation: 4.0,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(8.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Center(
                                child: SizedBox(
                                  width: 112.0,
                                  child: tileFor(
                                    HouseFloorPlanGraph.patioRoomId,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6.0),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: tileFor(HouseFloorPlanGraph.kitchenRoomId),
                            ),
                            const SizedBox(width: 6.0),
                            Expanded(
                              child: tileFor(HouseFloorPlanGraph.livingRoomId),
                            ),
                            const SizedBox(width: 6.0),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  tileFor(HouseFloorPlanGraph.bedroomRoomId),
                                  const SizedBox(height: 6.0),
                                  tileFor(HouseFloorPlanGraph.bathroomRoomId),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6.0),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Center(
                                child: SizedBox(
                                  width: 112.0,
                                  child: tileFor(
                                    HouseFloorPlanGraph.frontRoomId,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_lockedFeedback case final feedback?) ...[
                          const SizedBox(height: 8.0),
                          Text(
                            feedback,
                            key: TownRoomKeys.housePlanLockedFeedbackKey,
                            textAlign: TextAlign.center,
                            style: NocheType.forScript(
                              NocheType.label,
                              widget.pack.language.script,
                            ).copyWith(color: NocheColors.label),
                          ),
                        ],
                      ],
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

class _HousePlanTile extends StatelessWidget {
  const _HousePlanTile({
    required this.roomId,
    required this.currentRoomId,
    required this.disabled,
    required this.pack,
    required this.onTap,
  });

  final String roomId;
  final String currentRoomId;
  final bool disabled;
  final TownPack pack;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final label = HouseFloorPlan.labelForRoom(roomId, pack);
    final isCurrent = roomId == currentRoomId;
    final fg = disabled
        ? NocheColors.text.withValues(alpha: 0.38)
        : NocheColors.text;
    final bg = isCurrent
        ? NocheColors.chip.withValues(alpha: 0.96)
        : NocheColors.chip.withValues(alpha: disabled ? 0.36 : 0.72);
    final borderColor = isCurrent
        ? NocheColors.text
        : (disabled
              ? NocheColors.line.withValues(alpha: 0.45)
              : NocheColors.line);
    return Semantics(
      button: true,
      enabled: !disabled,
      selected: isCurrent,
      label: TownWording.housePlanRoomSemantic(label, isCurrent: isCurrent),
      child: Material(
        key: TownRoomKeys.housePlanTileKey(roomId),
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          side: BorderSide(color: borderColor, width: isCurrent ? 1.5 : 1.0),
        ),
        child: InkWell(
          onTap: () => onTap(roomId),
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44.0),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 6.0,
                vertical: 6.0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NocheIcon(
                    HouseDoorIcons.forRoomId(roomId),
                    size: 18.0,
                    color: fg,
                  ),
                  const SizedBox(width: 4.0),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: NocheType.forScript(
                          NocheType.label,
                          pack.language.script,
                        ).copyWith(color: fg),
                      ),
                    ),
                  ),
                  if (disabled) NocheIcon(NocheIcons.lock, size: 13, color: fg),
                  if (isCurrent) ...[
                    const SizedBox(width: 4.0),
                    Container(
                      key: TownRoomKeys.housePlanCurrentDotKey(roomId),
                      width: 6.0,
                      height: 6.0,
                      decoration: BoxDecoration(
                        color: fg,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
