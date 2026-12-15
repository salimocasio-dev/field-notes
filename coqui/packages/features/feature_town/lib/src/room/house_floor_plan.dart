import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_walk_step.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Spatial routing helpers and the 6-tile house switcher sheet/popover.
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

  /// Mounts the house switcher overlay and routes room tile taps cleanly.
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

/// 6-tile house switcher: bottom sheet on phone (`< 720` px) or 360 px
/// popover under the HUD row on desktop (`>= 720` px).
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

class _HouseFloorPlanOverlayState extends State<HouseFloorPlanOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enterController = AnimationController(
    vsync: this,
    duration: NocheMotion.pageIn,
  );
  late final CurvedAnimation _enterCurve = CurvedAnimation(
    parent: _enterController,
    curve: NocheMotion.enter,
  );
  double _dragOffset = 0.0;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = NocheMotion.of(context).reduced;
    if (!_initialized) {
      _initialized = true;
      if (reduced) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward(from: 0.0);
      }
    } else if (reduced && _enterController.isAnimating) {
      _enterController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _enterCurve.dispose();
    _enterController.dispose();
    super.dispose();
  }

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

  Widget _buildGrid() {
    Widget tileFor(String roomId) {
      final disabled = _isRoomDisabled(roomId);
      return _HousePlanTile(
        roomId: roomId,
        currentRoomId: widget.currentRoomId,
        disabled: disabled,
        pack: widget.pack,
        onTap: () {
          if (disabled) {
            widget.onLockedTap?.call();
          } else {
            widget.onSelectRoom(roomId);
          }
        },
      );
    }

    return Directionality(
      textDirection: widget.pack.language.uiTextDirection,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              const SizedBox(width: 8.0),
              Expanded(child: tileFor(HouseFloorPlanGraph.patioRoomId)),
              const SizedBox(width: 8.0),
              const Expanded(child: SizedBox.shrink()),
            ],
          ),
          const SizedBox(height: 8.0),
          Row(
            children: [
              Expanded(child: tileFor(HouseFloorPlanGraph.kitchenRoomId)),
              const SizedBox(width: 8.0),
              Expanded(child: tileFor(HouseFloorPlanGraph.livingRoomId)),
              const SizedBox(width: 8.0),
              Expanded(child: tileFor(HouseFloorPlanGraph.bedroomRoomId)),
            ],
          ),
          const SizedBox(height: 8.0),
          Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              const SizedBox(width: 8.0),
              Expanded(child: tileFor(HouseFloorPlanGraph.frontRoomId)),
              const SizedBox(width: 8.0),
              Expanded(child: tileFor(HouseFloorPlanGraph.bathroomRoomId)),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final motion = NocheMotion.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 720.0;
        final grid = _buildGrid();

        final Widget surface = isDesktop
            ? Padding(
                padding: EdgeInsetsDirectional.only(
                  top: pad.top + 8.0 + NocheSize.touch + 8.0,
                ),
                child: Align(
                  alignment: AlignmentDirectional.topCenter,
                  child: Container(
                    key: TownRoomKeys.housePlanOverlayKey,
                    width: 360.0,
                    padding: const EdgeInsetsDirectional.all(16.0),
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      borderRadius: BorderRadius.circular(NocheSize.cardRadius),
                    ),
                    child: grid,
                  ),
                ),
              )
            : Align(
                alignment: AlignmentDirectional.bottomCenter,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) {
                    _dragOffset = math.max(0.0, _dragOffset + details.delta.dy);
                  },
                  onVerticalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0.0;
                    if (velocity > 150.0 || _dragOffset > 40.0) {
                      _dragOffset = 0.0;
                      widget.onDismiss();
                    } else {
                      _dragOffset = 0.0;
                    }
                  },
                  onVerticalDragCancel: () => _dragOffset = 0.0,
                  child: Container(
                    key: TownRoomKeys.housePlanOverlayKey,
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: NocheColors.panel,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(NocheSize.cardRadius),
                      ),
                    ),
                    padding: EdgeInsetsDirectional.fromSTEB(
                      16.0,
                      8.0,
                      16.0,
                      16.0 + pad.bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 32.0,
                          height: 4.0,
                          decoration: BoxDecoration(
                            color: NocheColors.line,
                            borderRadius: BorderRadius.circular(2.0),
                          ),
                        ),
                        const SizedBox(height: 12.0),
                        grid,
                      ],
                    ),
                  ),
                ),
              );

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: Semantics(
                label: TownWording.housePlanCloseSemantic,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onDismiss,
                  child: const ColoredBox(color: NocheColors.scrim),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _enterCurve,
              builder: (context, child) {
                final t = motion.reduced ? 1.0 : _enterCurve.value;
                final dy = (isDesktop || motion.reduced)
                    ? 0.0
                    : (1.0 - t) * NocheMotion.page;
                return Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0.0, dy),
                    child: child,
                  ),
                );
              },
              child: surface,
            ),
          ],
        );
      },
    );
  }
}

class _HousePlanTile extends StatefulWidget {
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
  final VoidCallback onTap;

  @override
  State<_HousePlanTile> createState() => _HousePlanTileState();
}

class _HousePlanTileState extends State<_HousePlanTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: NocheMotion.move,
  );
  Timer? _flashTimer;
  bool _flashLock = false;

  @override
  void dispose() {
    _flashTimer?.cancel();
    _shakeController.dispose();
    super.dispose();
  }

  void _handlePress() {
    widget.onTap();
    if (!widget.disabled) return;
    if (NocheMotion.of(context).reduced) {
      _flashTimer?.cancel();
      setState(() => _flashLock = true);
      _flashTimer = Timer(NocheMotion.quick, () {
        if (mounted) setState(() => _flashLock = false);
      });
    } else {
      _shakeController.forward(from: 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = HouseFloorPlan.labelForRoom(widget.roomId, widget.pack);
    final isCurrent = widget.roomId == widget.currentRoomId;
    final bg = widget.disabled
        ? NocheColors.ground.withValues(alpha: 0.5)
        : (isCurrent ? NocheColors.chip : NocheColors.ground);
    final fg = widget.disabled ? NocheColors.label : NocheColors.text;
    final iconFg = (widget.disabled && _flashLock) ? NocheColors.text : fg;
    final icon = widget.disabled
        ? NocheIcons.lock
        : HouseDoorIcons.forRoomId(widget.roomId);
    final semantic = widget.disabled
        ? TownWording.lockedPlaceSemantic(label)
        : TownWording.housePlanRoomSemantic(label, isCurrent: isCurrent);

    return AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        final t = _shakeController.isAnimating ? _shakeController.value : 0.0;
        final dx = math.sin(t * math.pi * 4.0) * 4.0;
        return Transform.translate(offset: Offset(dx, 0.0), child: child);
      },
      child: Semantics(
        key: TownRoomKeys.housePlanTileKey(widget.roomId),
        container: true,
        button: true,
        selected: isCurrent,
        enabled: !widget.disabled,
        label: semantic,
        onTap: _handlePress,
        child: ExcludeSemantics(
          child: Pressable(
            onPressed: _handlePress,
            rimRadius: BorderRadius.circular(NocheSize.tileRadius),
            builder: (context, pressed) => Container(
              height: 72.0,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 6.0),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NocheIcon(icon, size: 24.0, color: iconFg),
                  const SizedBox(height: 8.0),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    locale: Locale(widget.pack.language.code),
                    textDirection: widget.pack.language.uiTextDirection,
                    style: NocheType.forScript(
                      NocheType.buttonStrong,
                      widget.pack.language.script,
                    ).copyWith(color: fg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
