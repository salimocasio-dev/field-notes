import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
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

  static bool _isTargetedScriptDoor(RoomScript? script, String doorwayId) {
    if (script == null) return false;
    return script.targets.values.any(
      (t) => t.kind == RoomTargetKind.door && t.id == doorwayId,
    );
  }

  /// Immediate (<100ms) visual, audio, and haptic feedback on pointer-down.
  static void applyTouchDownFeedback({
    required RoomScreenHost host,
    required RoomSession session,
    required RoomTap tap,
    required int dx,
    required int dy,
    required TownRoomVisualBundle bundle,
    TownPoint? picturePoint,
  }) {
    if (tap is RoomTapDoor &&
        !_isTargetedScriptDoor(session.activeScript, tap.doorway.id) &&
        session.activeScript?.hiddenDoorwayIds.contains(tap.doorway.id) ==
            true) {
      return;
    }
    session.tapRingPicPos =
        picturePoint ??
        RoomTapRouter.toPicture(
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

  /// Plays a soft, prop-appropriate synthesized sound effect via [clips.tone].
  /// Never plays speech clips.
  static void playPropSoundEffect(
    ClipPlayer clips, {
    required String touchAreaId,
    String? itemId,
    TownItem? item,
  }) {
    final probe =
        '${touchAreaId.toLowerCase()} ${(itemId ?? '').toLowerCase()} ${(item?.tags.join(' ') ?? '').toLowerCase()}';
    if (_hasAny(probe, const [
      'door',
      'chair',
      'table',
      'bed',
      'bench',
      'shutters',
      'wood',
    ])) {
      clips.tone(240.0, dur: 0.045, wave: 'triangle', vol: 0.03);
      return;
    }
    if (_hasAny(probe, const [
      'glass',
      'water',
      'juice',
      'drink',
      'bottle',
      'vaso',
      'dishes',
    ])) {
      clips.tone(880.0, dur: 0.045, wave: 'sine', vol: 0.025);
      return;
    }
    if (_hasAny(probe, const ['plant', 'flower', 'tree', 'mata'])) {
      clips.tone(392.0, dur: 0.05, wave: 'sine', vol: 0.022);
      return;
    }
    clips.tone(440.0, dur: 0.05, wave: 'sine', vol: 0.025);
  }

  static bool _hasAny(String haystack, List<String> needles) {
    for (final needle in needles) {
      if (haystack.contains(needle)) return true;
    }
    return false;
  }

  /// Tactile free-tap prop feedback: ring, subtle bounce, and soft prop sound.
  /// Never plays voice or touches caption text.
  static void applyFreeTapPropFeedback({
    required RoomScreenHost host,
    required RoomSession session,
    required String touchAreaId,
    String? itemId,
    TownItem? item,
    TownRoomVisualBundle? bundle,
  }) {
    playPropSoundEffect(
      host.services.clips,
      touchAreaId: touchAreaId,
      itemId: itemId,
      item: item,
    );
    final rect = bundle?.projectedRectForItemOrTouchArea(
      touchAreaId,
      corner: host.activeRoomCorner,
    );
    if (session.tapRingPicPos == null && rect != null) {
      session.tapRingPicPos = (
        x: rect.x + rect.w * 0.5,
        y: rect.y + rect.h * 0.5,
      );
    }
    session.tapRingIsInteractive = true;
    final ticks = host.services.reduceMotion ? 0 : 6;
    session.tapRingTicks = ticks;
    session.tapBounceTargetId = touchAreaId;
    session.tapBounceTicks = ticks;
    host.services.haptics.tick();
  }

  /// Updates doorway tag open/locked state for [tap]. Returns `true` when
  /// [tap] hit a directly locked doorway so walking is skipped.
  static bool handleDoorwayTagTap({
    required RoomScreenHost host,
    required RoomSession session,
    required RoomActorsController actors,
    required RoomTap tap,
  }) {
    if (tap is RoomTapFloor) {
      session.tappedDoorwayId = null;
      return false;
    }
    if (tap is! RoomTapDoor) return false;
    final hidden =
        session.activeScript?.hiddenDoorwayIds.contains(tap.doorway.id) == true;
    if (hidden &&
        !_isTargetedScriptDoor(session.activeScript, tap.doorway.id)) {
      host.services.clips.tone(240.0, dur: 0.06, wave: 'sine', vol: 0.03);
      host.update(() {
        session.showLockedDoorway(tap.doorway.id, () {
          if (host.mounted) host.update(() {});
        });
      });
      return true;
    }
    if (!hidden) {
      session.entrySuppressedDoorwayIds.remove(tap.doorway.id);
      actors.disarmedDoorwayIds.remove(tap.doorway.id);
      session.tappedDoorwayId = tap.doorway.id;
      session.clearLockedDoorway();
      host.update(() {});
    }
    return false;
  }
}
