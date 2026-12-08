import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlist_screen.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

Services _withExternalUrl(Services s, ExternalUrlOpener? openExternalUrl) =>
    Services(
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
      openExternalUrl: openExternalUrl,
    );

Playlist _emptyPlaylist() => const Playlist(
  id: 'empty-pl',
  title: 'Empty List',
  creator: 'Creator',
  language: 'es',
  cefrLevel: 'A1',
  accent: 'Spain',
  licenseStatus: LicenseStatus.ccBy,
  creatorContact: 'creator@example.test',
  attribution: 'Attribution',
  enabled: true,
  youTubePlaylistId: 'PLemptyTestList123',
  items: [],
);

void main() {
  group('openExternalUrlWithFallback', () {
    final testUri = Uri.https('www.youtube.com', '/watch', {
      'v': 'dQw4w9WgXcQ',
    });

    test(
      'returns false without calling fallback when opener returns true',
      () async {
        var fallbackCalled = false;
        final copied = await openExternalUrlWithFallback(
          testUri,
          opener: (uri) async {
            expect(uri, testUri);
            return true;
          },
          fallback: (_) async {
            fallbackCalled = true;
            return true;
          },
        );
        expect(copied, isFalse);
        expect(fallbackCalled, isFalse);
      },
    );

    test('calls fallback when opener returns false', () async {
      var fallbackCalled = false;
      final copied = await openExternalUrlWithFallback(
        testUri,
        opener: (_) async => false,
        fallback: (uri) async {
          fallbackCalled = true;
          expect(uri, testUri);
          return true;
        },
      );
      expect(copied, isTrue);
      expect(fallbackCalled, isTrue);
    });

    test('calls fallback when opener throws', () async {
      var fallbackCalled = false;
      final copied = await openExternalUrlWithFallback(
        testUri,
        opener: (_) async => throw StateError('launch failed'),
        fallback: (_) async {
          fallbackCalled = true;
          return true;
        },
      );
      expect(copied, isTrue);
      expect(fallbackCalled, isTrue);
    });

    test('calls fallback when opener is null', () async {
      var fallbackCalled = false;
      final copied = await openExternalUrlWithFallback(
        testUri,
        opener: null,
        fallback: (_) async {
          fallbackCalled = true;
          return true;
        },
      );
      expect(copied, isTrue);
      expect(fallbackCalled, isTrue);
    });

    test('returns false when both opener and fallback throw', () async {
      final copied = await openExternalUrlWithFallback(
        testUri,
        opener: (_) async => throw StateError('opener failed'),
        fallback: (_) async => throw StateError('clipboard failed'),
      );
      expect(copied, isFalse);
    });
  });

  group(
    'PlaylistScreen & VideosScreen / VideoModule external URL delegation',
    () {
      late String? copiedText;

      void installClipboardMock(WidgetTester t) {
        copiedText = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copiedText = (call.arguments as Map)['text'] as String?;
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );
      }

      testWidgets(
        'standalone PlaylistScreen delegates to Services.openExternalUrl when returning true without touching clipboard',
        (t) async {
          installClipboardMock(t);
          final opened = <Uri>[];
          final s = _withExternalUrl(fakeServices(), (uri) async {
            opened.add(uri);
            return true;
          });

          await t.pumpWidget(
            MaterialApp(
              home: PlaylistScreen(
                services: s,
                playlistId: 'empty-pl',
                playlists: [_emptyPlaylist()],
                onBack: () {},
                onOpenVideo: (_, _) {},
              ),
            ),
          );
          await t.pumpAndSettle();

          await t.tap(find.byKey(const Key('playlist-open-youtube')));
          await t.pumpAndSettle();

          expect(opened, [
            youTubePlaylistUrl(playlistId: 'PLemptyTestList123'),
          ]);
          expect(copiedText, isNull);
          expect(find.text(VideoWording.youTubeLinkCopied), findsNothing);
        },
      );

      testWidgets(
        'VideosScreen / VideoModule delegates PlaylistScreen Open in YouTube to Services.openExternalUrl',
        (t) async {
          installClipboardMock(t);
          final opened = <Uri>[];
          final s = _withExternalUrl(fakeServices(), (uri) async {
            opened.add(uri);
            return true;
          });

          final hub =
              const VideoModule().screenFor(const VideosRoute(), s)!
                  as VideosScreen;
          await t.pumpWidget(
            MaterialApp(
              home: VideosScreen(
                services: s,
                playlists: [_emptyPlaylist()],
                openExternalUrl: hub.openExternalUrl,
              ),
            ),
          );
          await t.pumpAndSettle();

          await t.tap(find.byKey(const Key('videos-card-empty-pl')));
          await t.pumpAndSettle();
          await t.tap(find.byKey(const Key('playlist-open-youtube')));
          await t.pumpAndSettle();

          expect(opened, [
            youTubePlaylistUrl(playlistId: 'PLemptyTestList123'),
          ]);
          expect(copiedText, isNull);
          expect(find.text(VideoWording.youTubeLinkCopied), findsNothing);
        },
      );

      testWidgets(
        'PlaylistScreen falls back to clipboard when Services.openExternalUrl is null, returns false, or throws',
        (t) async {
          installClipboardMock(t);

          for (final opener in <ExternalUrlOpener?>[
            null,
            (_) async => false,
            (_) async => throw StateError('boom'),
          ]) {
            copiedText = null;
            final s = _withExternalUrl(fakeServices(), opener);
            await t.pumpWidget(
              MaterialApp(
                home: PlaylistScreen(
                  key: UniqueKey(),
                  services: s,
                  playlistId: 'empty-pl',
                  playlists: [_emptyPlaylist()],
                  onBack: () {},
                  onOpenVideo: (_, _) {},
                ),
              ),
            );
            await t.pumpAndSettle();

            await t.tap(find.byKey(const Key('playlist-open-youtube')));
            await t.pumpAndSettle();

            expect(
              copiedText,
              'https://www.youtube.com/playlist?list=PLemptyTestList123',
            );
            expect(find.text(VideoWording.youTubeLinkCopied), findsOneWidget);
          }
        },
      );

      testWidgets(
        'widget-level openExternalUrl overrides Services.openExternalUrl on PlaylistScreen and VideoScreen',
        (t) async {
          t.view.physicalSize = const Size(390, 1200);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);

          final serviceCalls = <Uri>[];
          final widgetCalls = <Uri>[];
          final s = _withExternalUrl(fakeServices(), (uri) async {
            serviceCalls.add(uri);
            return true;
          });

          await t.pumpWidget(
            MaterialApp(
              home: PlaylistScreen(
                services: s,
                playlistId: 'empty-pl',
                playlists: [_emptyPlaylist()],
                openExternalUrl: (uri) async {
                  widgetCalls.add(uri);
                  return true;
                },
                onBack: () {},
                onOpenVideo: (_, _) {},
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.byKey(const Key('playlist-open-youtube')));
          await t.pumpAndSettle();
          expect(serviceCalls, isEmpty);
          expect(widgetCalls, hasLength(1));

          widgetCalls.clear();
          late FakePlayer player;
          await t.pumpWidget(
            MaterialApp(
              home: VideoScreen(
                services: s,
                videoId: 'dQw4w9WgXcQ',
                openExternalUrl: (uri) async {
                  widgetCalls.add(uri);
                  return true;
                },
                player:
                    (id, {required captionLanguage, bool autoPlay = false}) =>
                        player = FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
              ),
            ),
          );
          await t.pumpAndSettle();
          player.report(const VideoPlayback(state: VideoPlayState.failed));
          await t.pumpAndSettle();

          await t.tap(find.byKey(const Key('video-open-youtube')));
          await t.pumpAndSettle();
          expect(serviceCalls, isEmpty);
          expect(widgetCalls, [youTubeVideoUrl('dQw4w9WgXcQ')]);
        },
      );

      testWidgets(
        'VideoScreen recovery card delegates to Services.openExternalUrl and falls back to clipboard on null/false/throw',
        (t) async {
          t.view.physicalSize = const Size(390, 1200);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          installClipboardMock(t);

          // Returning true delegates cleanly with no clipboard write.
          final opened = <Uri>[];
          final sWired = _withExternalUrl(fakeServices(), (uri) async {
            opened.add(uri);
            return true;
          });
          late FakePlayer player;
          await t.pumpWidget(
            MaterialApp(
              home: VideoScreen(
                services: sWired,
                videoId: 'dQw4w9WgXcQ',
                player:
                    (id, {required captionLanguage, bool autoPlay = false}) =>
                        player = FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
              ),
            ),
          );
          await t.pumpAndSettle();
          player.report(const VideoPlayback(state: VideoPlayState.failed));
          await t.pumpAndSettle();
          await t.tap(find.byKey(const Key('video-open-youtube')));
          await t.pumpAndSettle();
          expect(opened, [youTubeVideoUrl('dQw4w9WgXcQ')]);
          expect(copiedText, isNull);
          expect(find.text(VideoWording.youTubeLinkCopied), findsNothing);

          // Null, false, and throw fall back to clipboard and show feedback.
          for (final opener in <ExternalUrlOpener?>[
            null,
            (_) async => false,
            (_) async => throw StateError('boom'),
          ]) {
            copiedText = null;
            final sFallback = _withExternalUrl(fakeServices(), opener);
            late FakePlayer fallbackPlayer;
            await t.pumpWidget(
              MaterialApp(
                home: VideoScreen(
                  key: UniqueKey(),
                  services: sFallback,
                  videoId: 'dQw4w9WgXcQ',
                  player:
                      (id, {required captionLanguage, bool autoPlay = false}) =>
                          fallbackPlayer = FakePlayer(
                            id,
                            captionLanguage: captionLanguage,
                            autoPlay: autoPlay,
                          ),
                ),
              ),
            );
            await t.pumpAndSettle();
            fallbackPlayer.report(
              const VideoPlayback(state: VideoPlayState.failed),
            );
            await t.pumpAndSettle();
            await t.tap(find.byKey(const Key('video-open-youtube')));
            await t.pumpAndSettle();

            expect(copiedText, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
            expect(find.text(VideoWording.youTubeLinkCopied), findsOneWidget);
          }
        },
      );
    },
  );
}
