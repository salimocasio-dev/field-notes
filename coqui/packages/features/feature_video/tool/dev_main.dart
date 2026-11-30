// The dev entry: feature_video alone, on the fakes, with YouTube's real player.
//   flutter run -d chrome -t tool/dev_main.dart        (in this package)
//
//   ?v=<id>   the video to open (default: the id below)
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/feature_video.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final asked = Uri.base.queryParameters['v'];
  final id = asked != null && isYouTubeVideoId(asked) ? asked : 'dQw4w9WgXcQ';
  runApp(
    FeatureDevApp(
      module: const VideoModule(),
      services: fakeServices(clock: _WallClock()),
      route: VideoRoute(id),
    ),
  );
}

/// The real time, so minutes played count in the dev entry.
class _WallClock implements Clock {
  @override
  int nowMs() => DateTime.now().millisecondsSinceEpoch;
}
