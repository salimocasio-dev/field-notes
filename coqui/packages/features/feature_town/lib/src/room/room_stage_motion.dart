import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Per-room playback state for staged walks, hand-offs and framing.
final class RoomStageMotion {
  /// Returns [snapshot] switched to evening lighting when required by [script].
  static TownSnapshot effectiveSnapshot(
    TownSnapshot snapshot,
    RoomScript? script,
  ) =>
      (script?.isEveningLight == true &&
          snapshot.timeBlock != TownTimeBlock.evening)
      ? TownSnapshot(
          currentBuildingId: snapshot.currentBuildingId,
          currentRoomId: snapshot.currentRoomId,
          timeBlock: TownTimeBlock.evening,
          townDay: snapshot.townDay,
          learnerLevel: snapshot.learnerLevel,
          areaNeeds: snapshot.areaNeeds,
          buildingNeeds: snapshot.buildingNeeds,
          slumpTier: snapshot.slumpTier,
          activePrompt: snapshot.activePrompt,
          homeItemStates: snapshot.homeItemStates,
          ownedHomeItems: snapshot.ownedHomeItems,
          activePlans: snapshot.activePlans,
          money: snapshot.money,
          appearance: snapshot.appearance,
          unlockedBuildingIds: snapshot.unlockedBuildingIds,
          quietMode: snapshot.quietMode,
        )
      : snapshot;

  (String, String, TownPoint, TownPoint, Object?)? _walkKey;
  bool _isWalking = false;
  double _walkStart = 0.0;

  bool get isWalking => _isWalking;

  Map<String, TownPoint> walk(
    TownRoomVisualBundle bundle,
    Map<String, String> state,
    Object? beat,
    int tick,
    bool reduceMotion, {
    TownPoint? player,
    double? animTickFloat,
  }) {
    final id = state['walking'];
    final spots = id == null
        ? const <String, TownPoint>{}
        : bundle.scene3d.roomSafeSpots;
    final from = spots[state['from']], to = spots[state['to']];
    if (id == null || from == null || to == null) {
      _walkKey = null;
      _isWalking = false;
      return const {};
    }
    final curTick = animTickFloat ?? tick.toDouble();
    final key = (bundle.layout.id, id, from, to, beat);
    if (key != _walkKey) {
      _walkKey = key;
      _walkStart = curTick;
      _isWalking = true;
    }
    final t = reduceMotion || !_isWalking
        ? 1.0
        : ((curTick - _walkStart) / 10.0).clamp(0.0, 1.0);
    _isWalking = t < 1;
    if (!isWalking) return state['arriving'] == id ? const {} : {id: to};
    TownPoint between(TownPoint a, TownPoint b, double fraction) =>
        (x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction);
    // The straight exit is clear after a ball tap. On a resumed farewell
    // the child can instead be standing in the middle of that path.
    final via = spots['patio_passing'];
    if (via != null &&
        player != null &&
        (player.x - to.x).abs() < 18 &&
        player.y > from.y) {
      return {
        id: t < .5 ? between(from, via, 2 * t) : between(via, to, 2 * t - 1),
      };
    }
    return {id: between(from, to, t)};
  }

  Map<String, String> overrides(
    Map<String, String> base,
    Map<String, String> beat,
    TownPack pack,
    String? recipient,
  ) {
    final delivering = recipient != null && pack.npcs.containsKey(recipient);
    if (beat.isEmpty && !delivering) return base;
    return {...base, ...beat, if (delivering) 'deliveryTarget': recipient};
  }

  TownPoint? focus(
    TownRoomVisualBundle bundle,
    TownRoomCorner corner,
    TownTimeBlock block,
    Map<String, TownPicRect> actors,
    String? speaker,
    String? guide,
    Map<String, String> props,
  ) {
    final scene = bundle.scene3d;
    final actor = actors[speaker] ?? actors[guide];
    if (actor != null) {
      return (x: actor.x + actor.w / 2, y: actor.y + actor.h * .42);
    }
    if (guide == null) return null;
    final key = scene.highlightTargetAliases[guide] ?? guide;
    final rect =
        TownNpcPoses.rect3d(
          scene,
          scene.bakeFor(block, corner),
          key,
          propStates: props,
        ) ??
        bundle.projectedRectForItemOrTouchArea(
          key,
          corner: corner,
          block: block,
        );
    if (rect == null) return null;
    return (x: rect.x + rect.w / 2, y: rect.y + rect.h / 2);
  }
}
