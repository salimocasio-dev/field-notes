import 'dart:async';

import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_frame_renderer.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Turning the room to another corner, with its short fade, and the zoom.
final class RoomCornerSwitch {
  RoomCornerSwitch(this.host, {required this.camera, required this.renderer});

  final RoomScreenHost host;
  final RoomCameraController camera;
  final RoomFrameRenderer renderer;

  /// Opacity of the picture while a corner switch fades.
  double fadeOpacity = 1.0;

  /// Whether a corner-switch fade is in flight.
  bool isTransitioning = false;

  Timer? _fadeTimer;

  /// Stops the pending end of the fade.
  void cancel() => _fadeTimer?.cancel();

  /// Back to the entry view of a new room, with no fade in flight.
  void resetForRoom({required bool is3d}) {
    _fadeTimer?.cancel();
    camera.resetForRoom(is3d: is3d);
    fadeOpacity = 1.0;
    isTransitioning = false;
  }

  /// Switches the active 3D room corner view (pinning it by default so auto-orbit stops overriding).
  void setRoomCorner(TownRoomCorner corner, {bool pin = true}) {
    triggerCornerSwitch(corner, pin: pin);
  }

  /// Cycles the active 3D room corner view by [step] quarter-turns.
  void cycleRoomCorner({int step = 1}) {
    setRoomCorner(camera.corner.rotated(step), pin: true);
  }

  /// Sets the whole-number 3D room zoom (`1` or `2`).
  void setCameraZoom(int zoom, {bool pin = true}) {
    if (!camera.setZoom(zoom, pin: pin)) return;
    host.update(() {
      renderer.sync3dFrameForZoom(camera.zoom);
      host.render();
    });
  }

  /// Toggles the 3D room camera zoom between `1×` and `2×`.
  void toggleCameraZoom() {
    setCameraZoom(camera.zoom == 1 ? 2 : 1, pin: true);
  }

  void triggerCornerSwitch(TownRoomCorner nextCorner, {bool pin = false}) {
    if (host.currentVisualBundle?.supportsCornerTurn == false) return;
    if (!camera.setCorner(nextCorner, pin: pin)) return;
    _fadeTimer?.cancel();
    if (host.services.reduceMotion) {
      host.update(() {
        fadeOpacity = 1.0;
        isTransitioning = false;
        host.render();
      });
      return;
    }
    host.update(() {
      fadeOpacity = 0.72;
      isTransitioning = true;
      host.render();
    });
    _fadeTimer = Timer(TownMotion.cornerSwitchFade, () {
      if (!host.mounted) return;
      host.update(() {
        fadeOpacity = 1.0;
        isTransitioning = false;
      });
    });
  }
}
