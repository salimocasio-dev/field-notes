import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:material_ui/material_ui.dart';

/// feature_video's module: no tab; it answers [VideoRoute] with the video screen
/// and [VideosRoute] with the Videos hub.
class VideoModule implements FeatureModule {
  const VideoModule();

  @override
  String get id => 'video';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    VideosRoute() => VideosScreen(key: const ValueKey('videos'), services: s),
    VideoRoute(:final videoId, :final playlistId) => VideoScreen(
      key: ValueKey('video:$videoId'),
      services: s,
      videoId: videoId,
      playlistId: playlistId,
    ),
    _ => null,
  };
}
