import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Per-room playback state for staged walks, hand-offs and framing.
final class RoomStageMotion {
  Object? _walkingBeat;
  int _walkStart = 0;

  Map<String, TownPoint> walk(
    TownRoomVisualBundle bundle,
    Map<String, String> state,
    Object? beat,
    int tick,
    bool reduceMotion,
  ) {
    final id = state['walking'];
    if (id == null) {
      _walkingBeat = null;
      return const {};
    }
    final spots = bundle.scene3d?.roomSafeSpots;
    final from = spots?[state['from']], to = spots?[state['to']];
    if (from == null || to == null) return const {};
    if (!identical(beat, _walkingBeat)) {
      _walkingBeat = beat;
      _walkStart = tick;
    }
    final t = reduceMotion ? 1.0 : ((tick - _walkStart) / 10).clamp(0.0, 1.0);
    if (t >= 1) return state['arriving'] == id ? const {} : {id: to};
    return {
      id: (x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t),
    };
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
    if (scene == null) return null;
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
