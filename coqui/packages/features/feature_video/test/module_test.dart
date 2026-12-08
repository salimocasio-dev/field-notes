import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/youtube_caption_transcript.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:flutter_test/flutter_test.dart';

const _hasPersonalDefine = bool.hasEnvironment('COQUI_PERSONAL_TRANSCRIPTS');

Services _withOverrides(
  Services s, {
  WebPageFetcher? webPages,
  ExternalUrlOpener? openExternalUrl,
}) => Services(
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
  webPages: webPages ?? s.webPages,
  openExternalUrl: openExternalUrl ?? s.openExternalUrl,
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

  test('gates YouTubeCaptionTranscriptProvider and screens via personalUseTranscripts', () {
    final sWithWeb = _withOverrides(s, webPages: FakeWebPageFetcher());

    const personalOff = VideoModule(
      captionProxyUrl: 'https://captions.example.test/v1',
      personalUseTranscripts: false,
    );
    final offVideo =
        personalOff.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    final offHub =
        personalOff.screenFor(const VideosRoute(), sWithWeb)! as VideosScreen;
    expect(offVideo.autoTranscriptProvider, isNull);
    expect(offVideo.autoFetchTranscript, isFalse);
    expect(offVideo.personalUseTranscripts, isFalse);
    expect(offHub.personalUseTranscripts, isFalse);

    const personalOn = VideoModule(
      captionProxyUrl: 'https://captions.example.test/v1',
      personalUseTranscripts: true,
    );
    final onVideo =
        personalOn.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    final onHub =
        personalOn.screenFor(const VideosRoute(), sWithWeb)! as VideosScreen;
    expect(
      onVideo.autoTranscriptProvider,
      isA<YouTubeCaptionTranscriptProvider>(),
    );
    expect(onVideo.autoFetchTranscript, isFalse);
    expect(onVideo.personalUseTranscripts, isTrue);
    expect(onHub.personalUseTranscripts, isTrue);

    // Without proxy URL, no auto provider is wired even when personal is on.
    const noProxy = VideoModule(personalUseTranscripts: true);
    final noProxyVideo =
        noProxy.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    expect(noProxyVideo.autoTranscriptProvider, isNull);
    expect(noProxyVideo.autoFetchTranscript, isFalse);

    // Default VideoModule follows kPersonalUseTranscripts.
    if (!_hasPersonalDefine) {
      expect(kPersonalUseTranscripts, isFalse);
    }
    const defaultConfigured = VideoModule(
      captionProxyUrl: 'https://captions.example.test/v1',
    );
    final defaultVideo =
        defaultConfigured.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    final defaultHub =
        defaultConfigured.screenFor(const VideosRoute(), sWithWeb)!
            as VideosScreen;
    expect(defaultVideo.personalUseTranscripts, kPersonalUseTranscripts);
    expect(defaultHub.personalUseTranscripts, kPersonalUseTranscripts);
    expect(
      defaultVideo.autoTranscriptProvider,
      kPersonalUseTranscripts
          ? isA<YouTubeCaptionTranscriptProvider>()
          : isNull,
    );
    expect(defaultVideo.autoFetchTranscript, isFalse);
  });

  test('wires Services.openExternalUrl into VideosScreen and VideoScreen', () {
    Future<bool> opener(Uri url) async => true;
    final wired = _withOverrides(s, openExternalUrl: opener);
    final hub = module.screenFor(const VideosRoute(), wired)! as VideosScreen;
    final video =
        module.screenFor(const VideoRoute('dQw4w9WgXcQ'), wired)!
            as VideoScreen;
    expect(hub.openExternalUrl, same(opener));
    expect(video.openExternalUrl, same(opener));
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
