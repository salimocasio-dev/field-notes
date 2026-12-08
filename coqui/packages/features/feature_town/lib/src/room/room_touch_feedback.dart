import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Shared helpers for 3D held-prop picking exclusions and instant touch-down
/// visual/audio/haptic feedback.
abstract final class RoomTouchFeedback {
  /// Touch area IDs whose prop is currently held and must be skipped in picking.
  static Set<String> excludedTouchAreaIdsForScript(RoomScript? script) {
    final held = script?.heldItem;
    if (script == null || held == null) return const {};
    return {
      for (final e in script.targets.entries)
        if (e.value.kind == RoomTargetKind.prop && e.value.id == held.id) e.key,
    };
  }

  /// Immediate (<100ms) visual, audio, and haptic feedback on pointer-down.
  static void applyTouchDownFeedback({
    required RoomScreenHost host,
    required RoomSession session,
    required RoomTap tap,
    required int dx,
    required int dy,
    required TownRoomVisualBundle bundle,
  }) {
    session.tapRingPicPos = RoomTapRouter.toPicture(
      bundle,
      host.currentCamera,
      dx,
      dy,
      frameW: host.currentFrame.w,
      frameH: host.currentFrame.h,
    );
    session.tapRingTicks = host.services.reduceMotion ? 1 : 8;
    session.tapRingIsInteractive = tap is! RoomTapFloor;
    session.tappedTargetHighlightId = switch (tap) {
      RoomTapProp(:final area) => area.id,
      RoomTapBound(:final touchAreaId) => touchAreaId,
      RoomTapDoor(:final doorway) => doorway.id,
      RoomTapNpc(:final npcId) => npcId,
      RoomTapHomeItem(:final itemId) => itemId,
      RoomTapSelf() || RoomTapFloor() => null,
    };
    if (tap is RoomTapFloor) {
      host.services.clips.tone(330.0, dur: 0.04, wave: 'sine', vol: 0.02);
    } else {
      host.services.clips.tone(523.25, dur: 0.055, wave: 'sine', vol: 0.035);
      host.services.haptics.tick();
    }
    session.tapAckPlayedOnDown = true;
    host.render();
  }
}
