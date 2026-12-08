import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/playlist_screen.dart';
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

  test('answers PlaylistRoute with PlaylistScreen for known YouTube id, short registry slug, and unknown YouTube playlist id', () {
    const knownYouTubeId = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';
    final knownYouTube = module.screenFor(
      const PlaylistRoute(knownYouTubeId),
      s,
    );
    expect(knownYouTube, isA<PlaylistScreen>());
    expect((knownYouTube! as PlaylistScreen).playlistId, knownYouTubeId);

    const routeSafeSlug = 'videoele-spanish-a1';
    final knownSlug = module.screenFor(const PlaylistRoute(routeSafeSlug), s);
    expect(knownSlug, isA<PlaylistScreen>());
    expect((knownSlug! as PlaylistScreen).playlistId, routeSafeSlug);

    const legacySlug = 'videoele-a1';
    final legacyScreen = module.screenFor(const PlaylistRoute(legacySlug), s);
    expect(legacyScreen, isA<PlaylistScreen>());
    expect((legacyScreen! as PlaylistScreen).playlistId, legacySlug);

    const unknownYouTubeId = 'PLunknownunknown123';
    final unknownYouTube = module.screenFor(
      const PlaylistRoute(unknownYouTubeId),
      s,
    );
    expect(unknownYouTube, isA<PlaylistScreen>());
    expect((unknownYouTube! as PlaylistScreen).playlistId, unknownYouTubeId);
  });

  test('falls back to VideosScreen when PlaylistRoute has an invalid or unrecognized non-YouTube id', () {
    for (final badId in ['', '   ', 'bad/id', 'short-id']) {
      final w = module.screenFor(PlaylistRoute(badId), s);
      expect(w, isA<VideosScreen>(), reason: 'badId="$badId"');
      expect((w! as VideosScreen).loadTranscript, isNotNull);
    }
  });

  test('gates YouTubeCaptionTranscriptProvider and screens via personalUseTranscripts', () {
    final sWithWeb = _withOverrides(s, webPages: FakeWebPageFetcher());
    const validListRoute = PlaylistRoute('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U');

    const personalOff = VideoModule(
      captionProxyUrl: 'https://captions.example.test/v1',
      personalUseTranscripts: false,
    );
    final offVideo =
        personalOff.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    final offHub =
        personalOff.screenFor(const VideosRoute(), sWithWeb)! as VideosScreen;
    final offPlaylist =
        personalOff.screenFor(validListRoute, sWithWeb)! as PlaylistScreen;
    expect(offVideo.autoTranscriptProvider, isNull);
    expect(offVideo.autoFetchTranscript, isFalse);
    expect(offVideo.personalUseTranscripts, isFalse);
    expect(offHub.personalUseTranscripts, isFalse);
    expect(offPlaylist.personalUseTranscripts, isFalse);

    const personalOn = VideoModule(
      captionProxyUrl: 'https://captions.example.test/v1',
      personalUseTranscripts: true,
    );
    final onVideo =
        personalOn.screenFor(const VideoRoute('dQw4w9WgXcQ'), sWithWeb)!
            as VideoScreen;
    final onHub =
        personalOn.screenFor(const VideosRoute(), sWithWeb)! as VideosScreen;
    final onPlaylist =
        personalOn.screenFor(validListRoute, sWithWeb)! as PlaylistScreen;
    expect(
      onVideo.autoTranscriptProvider,
      isA<YouTubeCaptionTranscriptProvider>(),
    );
    expect(onVideo.autoFetchTranscript, isFalse);
    expect(onVideo.personalUseTranscripts, isTrue);
    expect(onHub.personalUseTranscripts, isTrue);
    expect(onPlaylist.personalUseTranscripts, isTrue);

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
    final defaultPlaylist =
        defaultConfigured.screenFor(validListRoute, sWithWeb)!
            as PlaylistScreen;
    expect(defaultVideo.personalUseTranscripts, kPersonalUseTranscripts);
    expect(defaultHub.personalUseTranscripts, kPersonalUseTranscripts);
    expect(defaultPlaylist.personalUseTranscripts, kPersonalUseTranscripts);
    expect(
      defaultVideo.autoTranscriptProvider,
      kPersonalUseTranscripts
          ? isA<YouTubeCaptionTranscriptProvider>()
          : isNull,
    );
    expect(defaultVideo.autoFetchTranscript, isFalse);
  });

  test('wires Services.openExternalUrl into VideosScreen, PlaylistScreen, and VideoScreen', () {
    Future<bool> opener(Uri url) async => true;
    final wired = _withOverrides(s, openExternalUrl: opener);
    final hub = module.screenFor(const VideosRoute(), wired)! as VideosScreen;
    final playlist =
        module.screenFor(
              const PlaylistRoute('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
              wired,
            )!
            as PlaylistScreen;
    final video =
        module.screenFor(const VideoRoute('dQw4w9WgXcQ'), wired)!
            as VideoScreen;
    expect(hub.openExternalUrl, same(opener));
    expect(playlist.openExternalUrl, same(opener));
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
