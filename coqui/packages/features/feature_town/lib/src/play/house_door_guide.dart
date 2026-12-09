import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';

/// How cross-room doorways behave for the active step in `family_house_*`.
enum HouseDoorMode {
  /// Default calm mode: 44px plates, full opacity within 1.5m, 1-tap travel.
  quiet,

  /// Active guidance: Mamá points from frame side away from other adults,
  /// doorway frame glows, and door plate pulses with `NocheColors.next`.
  guided,

  /// Timed recall / comprehension mode: plates stay quiet with nobody pointing;
  /// flips to [guided] and sets [HouseDoorGuide.wasHelped] on 8s stall or
  /// wrong-room entry.
  unhelped,
}

/// Manages [HouseDoorMode] transitions, 8s / wrong-room fallback to Guided, and
/// Mamá's frame-side pointing spot away from any other adult in the room.
final class HouseDoorGuide {
  HouseDoorGuide({
    this.mode = HouseDoorMode.quiet,
    this.targetRoomId,
    this.wasHelped = false,
  });

  /// Canonical cross-room timeout before unhelped recall flips to guided (8s).
  static const Duration unhelpedTimeout = Duration(seconds: 8); // non-motion

  /// Distance in world meters within which Quiet house door plates reach full strength.
  static const double quietFullStrengthMeters = 1.5;

  /// Opacity for Quiet house door plates when kid is farther than [quietFullStrengthMeters].
  static const double quietCalmOpacity = 0.78;

  HouseDoorMode mode;
  String? targetRoomId;
  bool wasHelped;

  /// Enters quiet mode with no active cross-room target.
  void startQuiet() {
    mode = HouseDoorMode.quiet;
    targetRoomId = null;
  }

  /// Enters guided mode pointing toward [targetRoomId].
  void startGuided(String targetRoomId, {bool helped = false}) {
    mode = HouseDoorMode.guided;
    this.targetRoomId = targetRoomId;
    if (helped) wasHelped = true;
  }

  /// Enters unhelped mode toward [targetRoomId], resetting [wasHelped].
  void startUnhelped(String targetRoomId) {
    mode = HouseDoorMode.unhelped;
    this.targetRoomId = targetRoomId;
    wasHelped = false;
  }

  /// Called after 8s ([unhelpedTimeout]) elapses with no step toward the right
  /// doorway. Flips [mode] to [HouseDoorMode.guided] and marks [wasHelped].
  bool onNoStepTimeout() {
    if (mode != HouseDoorMode.unhelped || targetRoomId == null) return false;
    mode = HouseDoorMode.guided;
    wasHelped = true;
    return true;
  }

  /// Called when the kid moves from [fromRoomId] into [enteredRoomId].
  ///
  /// When [mode] is [HouseDoorMode.unhelped] and [enteredRoomId] is not on the
  /// shortest path toward [targetRoomId], flips to [HouseDoorMode.guided]
  /// (pointing toward the next doorway back toward [targetRoomId]) and marks
  /// [wasHelped] so the need is not recorded as proven.
  bool onRoomEntered(String fromRoomId, String enteredRoomId) {
    if (mode != HouseDoorMode.unhelped || targetRoomId == null) return false;
    if (HouseFloorPlanGraph.isOnShortestPath(
      fromRoomId,
      enteredRoomId,
      targetRoomId!,
    )) {
      return false;
    }
    mode = HouseDoorMode.guided;
    wasHelped = true;
    return true;
  }

  /// Next doorway ID on the shortest path to [targetRoomId] while in
  /// [HouseDoorMode.guided], or `null` in quiet / unhelped modes.
  String? guidedDoorwayIdFor(TownRoomLayout layout) {
    if (mode != HouseDoorMode.guided || targetRoomId == null) return null;
    return HouseFloorPlanGraph.nextDoorwayId(layout, targetRoomId!);
  }

  /// Pose name for Mamá while guiding, or `null` outside guided mode.
  String? get mamaPose => mode == HouseDoorMode.guided ? 'pointing' : null;

  /// Target ID Mamá points toward while guiding, or `null`.
  String? mamaPointTargetId(TownRoomLayout layout) =>
      guidedDoorwayIdFor(layout);

  /// Resolves Mamá's frame-side stand spot ID away from other adults for
  /// [roomId] and [doorwayId], or `null` if [roomId] has no dedicated guide spot.
  static String? mamaStandSpotIdForDoorway({
    required String roomId,
    required String doorwayId,
  }) => HouseFloorPlanGraph.mamaGuideSpotIdFor(
    roomId: roomId,
    doorwayId: doorwayId,
  );

  /// Stand spot ID for Mamá on the doorway frame side away from any other
  /// adult (such as Papá in `family_house_living`).
  String mamaStandSpotIdFor(
    TownRoomLayout layout, {
    Map<String, TownPoint>? safeSpots,
  }) {
    final doorwayId = guidedDoorwayIdFor(layout);
    bool hasSpot(String id) =>
        (safeSpots?.containsKey(id) ?? true) || layout.spots.containsKey(id);
    if (doorwayId == null) {
      return layout.spots.containsKey('mama_spot') ? 'mama_spot' : 'spawn';
    }
    final candidate = mamaStandSpotIdForDoorway(
      roomId: layout.id,
      doorwayId: doorwayId,
    );
    if (candidate != null && hasSpot(candidate)) return candidate;
    return layout.spots.containsKey('mama_spot') ? 'mama_spot' : 'spawn';
  }
}
