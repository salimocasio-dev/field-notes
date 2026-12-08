import 'dart:async';

import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_screen_host.dart';

/// The room's title plate and the caption: whether each shows, and when it
/// fades away.
final class RoomTitleCaption {
  RoomTitleCaption(this.host);

  final RoomScreenHost host;

  String? roomTitleText;
  bool roomTitleVisible = false;
  bool roomTitleMounted = false;
  Timer? _roomTitleTimer;

  bool captionVisible = true;
  bool captionMounted = true;
  Timer? _captionFadeTimer;

  /// Stops both pending fades.
  void cancelTimers() {
    _roomTitleTimer?.cancel();
    _captionFadeTimer?.cancel();
  }

  /// Keeps the caption from hiding on its own.
  void cancelCaptionFade() => _captionFadeTimer?.cancel();

  void showRoomTitle(String title) {
    _roomTitleTimer?.cancel();
    roomTitleText = title;
    roomTitleVisible = title.isNotEmpty;
    roomTitleMounted = title.isNotEmpty;
    if (!roomTitleMounted) return;
    _roomTitleTimer = Timer(TownMotion.roomTitleDisplay, () {
      if (!host.mounted) return;
      host.update(() {
        roomTitleVisible = false;
        if (host.services.reduceMotion) {
          roomTitleMounted = false;
        }
      });
    });
  }

  void showCaption({bool scheduleFadeNow = false}) {
    _captionFadeTimer?.cancel();
    captionVisible = true;
    captionMounted = true;
    if (scheduleFadeNow) {
      scheduleCaptionAutoFade();
    }
  }

  void scheduleCaptionAutoFade() {
    _captionFadeTimer?.cancel();
    _captionFadeTimer = Timer(TownMotion.captionAutoFadeDelay, () {
      if (!host.mounted) return;
      host.update(() {
        captionVisible = false;
        if (host.services.reduceMotion) {
          captionMounted = false;
        }
      });
    });
  }

  void handleRoomTitleFadeEnd() {
    if (!host.mounted || roomTitleVisible) return;
    host.update(() => roomTitleMounted = false);
  }

  void handleCaptionFadeEnd() {
    if (!host.mounted || captionVisible) return;
    host.update(() => captionMounted = false);
  }
}
