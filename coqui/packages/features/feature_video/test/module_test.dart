import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final s = fakeServices();
  const module = VideoModule();

  test('has no tab', () {
    expect(module.tab(s), isNull);
  });

  test('answers VideoRoute with the video screen for that video', () {
    final w = module.screenFor(const VideoRoute('dQw4w9WgXcQ'), s);
    expect(w, isA<VideoScreen>());
    expect((w! as VideoScreen).videoId, 'dQw4w9WgXcQ');
  });

  test('passes the playlist id to the video screen', () {
    final w = module.screenFor(
      const VideoRoute('dQw4w9WgXcQ', playlistId: 'PLfake'),
      s,
    );
    expect((w! as VideoScreen).playlistId, 'PLfake');
  });

  test('answers VideosRoute with the Videos hub', () {
    expect(module.screenFor(const VideosRoute(), s), isA<VideosScreen>());
  });

  test('answers nothing else', () {
    for (final r in <AppRoute>[
      const StoryRoute('x'),
      const BookRoute('x'),
      const ReviewRoute(),
      const ImportRoute(),
      const TabRoute('library'),
      const PlaceRoute('colmado'),
      const LanguagesRoute(),
    ]) {
      expect(module.screenFor(r, s), isNull, reason: '$r');
    }
  });
}
