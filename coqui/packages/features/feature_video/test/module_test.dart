import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/transcripts/youtube_caption_transcript.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:flutter_test/flutter_test.dart';

Services _withWebPages(Services s, WebPageFetcher webPages) => Services(
  progress: s.progress,
  course: s.course,
  clips: s.clips,
  speech: s.speech,
  call: s.call,
  nav: s.nav,
  clock: s.clock,
  rng: s.rng,
  haptics: s.haptics,
  info: s.info,
  pictures: s.pictures,
  storage: s.storage,
  entitlements: s.entitlements,
  webPages: webPages,
);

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

  test(
    'answers VideosRoute with the Videos hub and bundled transcript loader',
    () {
      final w = module.screenFor(const VideosRoute(), s);
      expect(w, isA<VideosScreen>());
      expect((w! as VideosScreen).loadTranscript, isNotNull);
    },
  );

  test(
    'wires YouTubeCaptionTranscriptProvider when captionProxyUrl is configured',
    () {
      final sWithWeb = _withWebPages(s, FakeWebPageFetcher());
      const configured = VideoModule(
        captionProxyUrl: 'https://captions.example.test/v1',
      );
      final w =
          configured.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
              as VideoScreen;
      expect(w.autoTranscriptProvider, isA<YouTubeCaptionTranscriptProvider>());
      expect(w.autoFetchTranscript, isTrue);

      // Without proxy URL, no auto provider is wired.
      final unconfigured =
          module.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
              as VideoScreen;
      expect(unconfigured.autoTranscriptProvider, isNull);
      expect(unconfigured.autoFetchTranscript, isFalse);
    },
  );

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
