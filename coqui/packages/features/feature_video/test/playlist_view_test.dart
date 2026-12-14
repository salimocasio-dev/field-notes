import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlist_screen.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

Playlist _threeVideoPlaylist() => Playlist(
  id: 'three-pl',
  title: 'Short Series',
  creator: 'Spanish Playground',
  language: 'es',
  cefrLevel: 'A1',
  accent: 'Mexico (Guanajuato)',
  licenseStatus: LicenseStatus.ccBy,
  creatorContact: 'c@example.test',
  attribution: 'Spanish Playground, spanishplayground.net',
  enabled: true,
  youTubePlaylistId: 'PLthreeVideosList123',
  items: List.generate(
    3,
    (i) => VideoItem(
      videoId: 'thr${i.toString().padLeft(8, '0')}',
      title: 'Part ${i + 1}',
      minutes: i + 2,
    ),
  ),
);

Playlist _nineVideoPlaylist() => Playlist(
  id: 'nine-pl',
  title: 'Buena Gente, season 1',
  creator: 'Spanish Playground',
  language: 'es',
  cefrLevel: 'A1',
  accent: 'Mexico (Guanajuato)',
  licenseStatus: LicenseStatus.ccBy,
  creatorContact: 'c@example.test',
  attribution: 'Spanish Playground, spanishplayground.net',
  enabled: true,
  youTubePlaylistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
  items: List.generate(
    9,
    (i) => VideoItem(
      videoId: 'vid${i.toString().padLeft(8, '0')}',
      title: 'Episode ${i + 1}',
      minutes: i + 2,
      transcriptAsset: i == 0 ? 'ep1.vtt' : null,
    ),
  ),
);

List<AppRoute> _seedStack(AppRoute initial) => switch (initial) {
  VideoRoute(:final playlistId?) => [
    const VideosRoute(),
    PlaylistRoute(playlistId),
    initial,
  ],
  PlaylistRoute() => [const VideosRoute(), initial],
  _ => [initial],
};

/// Minimal route host that mirrors [ShellNavigator] + [AppShell] for
/// `VideosRoute`, `PlaylistRoute`, and `VideoRoute` so full round-trip Back
/// tests run in-package.
class _StackNavigator extends FakeNavigator {
  _StackNavigator({required AppRoute initial})
    : stack = ValueNotifier(_seedStack(initial));

  final ValueNotifier<List<AppRoute>> stack;

  @override
  void go(AppRoute route) {
    super.go(route);
    final current = stack.value;
    if (route is VideosRoute) {
      stack.value = [route];
    } else if (route is PlaylistRoute) {
      if (current.isNotEmpty && current.last is PlaylistRoute) {
        stack.value = [...current.sublist(0, current.length - 1), route];
      } else {
        stack.value = [...current, route];
      }
    } else if (route is VideoRoute) {
      if (current.isNotEmpty && current.last is VideoRoute) {
        stack.value = [...current.sublist(0, current.length - 1), route];
      } else {
        stack.value = [...current, route];
      }
    }
  }

  @override
  void back() {
    super.back();
    final current = stack.value;
    if (current.length > 1) {
      stack.value = current.sublist(0, current.length - 1);
    }
  }
}

void main() {
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeKeyValueStore store;
  late FakeNavigator nav;
  late Services s;

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock);
    store = FakeKeyValueStore();
    nav = FakeNavigator();
    s = fakeServices(
      clock: clock,
      progress: progress,
      nav: nav,
      storage: (space) =>
          space == videoStorageSpace ? store : FakeKeyValueStore(),
    );
  });

  group('PlaylistPlaceStore', () {
    test('malformed or non-map JSON returns null without throwing', () async {
      final places = PlaylistPlaceStore(store);
      final p = _nineVideoPlaylist();
      expect(places.indexFor(p), -1);

      await store.write('playlist_places', '{bad json');
      expect(places.read(p.youTubePlaylistId!, alternateId: p.id), isNull);
      expect(places.indexFor(p), -1);

      await store.write('playlist_places', '[1, 2, 3]');
      expect(places.read(p.youTubePlaylistId!, alternateId: p.id), isNull);
      expect(places.indexFor(p), -1);
    });

    test(
      'saving under canonical playlistId cleans up stale alternateId key',
      () async {
        final places = PlaylistPlaceStore(store);
        final p = _nineVideoPlaylist();

        await places.save(p.id, 'vid00000001');
        expect(
          places.read(p.youTubePlaylistId!, alternateId: p.id),
          'vid00000001',
        );
        expect(places.indexFor(p), 1);

        await places.save(
          p.youTubePlaylistId!,
          'vid00000002',
          alternateId: p.id,
        );
        expect(places.read(p.id), isNull);
        expect(places.read(p.youTubePlaylistId!), 'vid00000002');
        expect(places.indexFor(p), 2);
        final decoded =
            jsonDecode(store.read('playlist_places')!) as Map<String, dynamic>;
        expect(decoded.containsKey(p.id), isFalse);
        expect(decoded[p.youTubePlaylistId!], 'vid00000002');
      },
    );

    test(
      'indexFor returns -1 when stored videoId is no longer in playlist.items',
      () async {
        final places = PlaylistPlaceStore(store);
        final p = _nineVideoPlaylist();
        await places.save(p.youTubePlaylistId!, 'removedVideoId');
        expect(places.read(p.youTubePlaylistId!), 'removedVideoId');
        expect(places.indexFor(p), -1);
      },
    );
  });

  group('PlaylistScreen', () {
    testWidgets(
      'shows title, channel, Save/Saved toggle, thumbnails, lengths, Start/Continue, and no checkmarks on earlier videos',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();

        await t.pumpWidget(
          MaterialApp(
            home: PlaylistScreen(services: s, playlistId: p.id, playlists: [p]),
          ),
        );
        await t.pumpAndSettle();

        expect(find.text('Buena Gente, season 1'), findsOneWidget);
        expect(find.text('Spanish Playground'), findsOneWidget);
        expect(find.text('9 videos · 54 min'), findsOneWidget);
        expect(find.text('Start · 1 of 9'), findsOneWidget);

        // Save toggle updates VideoShelf.
        await t.tap(find.byKey(const Key('playlist-save')));
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('playlist-save')),
            matching: find.text(VideoWording.savedLabel),
          ),
          findsOneWidget,
        );
        expect(
          VideoShelf(store).read().any(
            (i) => i.kind == SavedKind.playlist && i.id == p.youTubePlaylistId,
          ),
          isTrue,
        );

        // YouTube thumbnail URL matches mqdefault.jpg.
        final img = t.widget<Image>(
          find.byKey(const Key('playlist-thumb-vid00000000')),
        );
        expect(
          (img.image as NetworkImage).url,
          'https://i.ytimg.com/vi/vid00000000/mqdefault.jpg',
        );

        // Tapping CTA opens item 0 via VideoRoute and saves place.
        await t.tap(find.byKey(const Key('playlist-go')));
        await t.pumpAndSettle();
        expect(
          nav.last,
          VideoRoute('vid00000000', playlistId: p.youTubePlaylistId),
        );
        expect(PlaylistPlaceStore(store).indexFor(p), 0);

        // Seed place at video 3 (index 2) and rebuild PlaylistScreen.
        await PlaylistPlaceStore(store)
            .save(p.youTubePlaylistId!, 'vid00000002');
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(
          MaterialApp(
            home: PlaylistScreen(
              services: s,
              playlistId: p.youTubePlaylistId!,
              playlists: [p],
            ),
          ),
        );
        await t.pumpAndSettle();

        expect(find.text('Continue · 3 of 9'), findsOneWidget);
        expect(find.textContaining(VideoWording.youAreHere), findsOneWidget);
        expect(find.textContaining('Watched'), findsNothing);

        // Rows 1 and 2 show 1-based numbers and zero checkmarks/NocheIcons inside row 0/1.
        for (final idx in [0, 1]) {
          final row = find.byKey(Key('playlist-item-$idx'));
          expect(
            find.descendant(of: row, matching: find.text('${idx + 1}')),
            findsOneWidget,
          );
          final icons = t.widgetList<NocheIcon>(
            find.descendant(of: row, matching: find.byType(NocheIcon)),
          );
          expect(icons.where((ic) => ic.data == NocheIcons.check), isEmpty);
        }

        // Tapping row 1 opens item 1 via VideoRoute and saves place.
        await t.tap(find.byKey(const Key('playlist-item-1')));
        await t.pumpAndSettle();
        expect(
          nav.last,
          VideoRoute('vid00000001', playlistId: p.youTubePlaylistId),
        );
        expect(PlaylistPlaceStore(store).indexFor(p), 1);

        // Tapping Back invokes nav.back().
        final backsBefore = nav.backs;
        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(nav.backs, backsBefore + 1);
      },
    );

    testWidgets(
      'empty curated playlist and unknown playlist link via PlaylistRoute show empty card, Open in YouTube, Save toggle, and Back',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        const emptyPlaylist = Playlist(
          id: 'empty-pl',
          title: 'VideoEle A1',
          creator: 'VideoEle',
          language: 'es',
          cefrLevel: 'A1',
          accent: 'Spain',
          licenseStatus: LicenseStatus.ccBy,
          creatorContact: 'c@example.test',
          attribution: 'VideoEle',
          enabled: true,
          items: [],
        );
        final openedUrls = <Uri>[];
        Future<bool> fakeOpener(Uri url) async {
          openedUrls.add(url);
          return true;
        }

        final stackNav = _StackNavigator(initial: const VideosRoute());
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() => VideosScreen(
                    key: const ValueKey('videos-hub'),
                    services: stackedServices,
                    playlists: const [emptyPlaylist],
                    openExternalUrl: fakeOpener,
                  ),
                  PlaylistRoute(:final playlistId) => PlaylistScreen(
                    key: ValueKey('playlist-$playlistId'),
                    services: stackedServices,
                    playlistId: playlistId,
                    playlists: const [emptyPlaylist],
                    openExternalUrl: fakeOpener,
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        // A direct route still works even though the hub omits this playlist.
        expect(find.byKey(const Key('videos-card-empty-pl')), findsNothing);
        stackNav.go(const PlaylistRoute('empty-pl'));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, const PlaylistRoute('empty-pl'));
        expect(find.text(VideoWording.noQueueableVideos), findsOneWidget);
        await t.tap(find.byKey(const Key('playlist-open-youtube')));
        await t.pumpAndSettle();
        expect(openedUrls.last, youTubePlaylistUrl(title: 'VideoEle A1'));

        // Go back to hub -> nav.back() called.
        final backsBeforeEmpty = stackNav.backs;
        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(stackNav.backs, backsBeforeEmpty + 1);
        expect(stackNav.stack.value.last, const VideosRoute());

        // Paste unknown YouTube playlist link -> PlaylistRoute -> PlaylistScreen empty state.
        const unknownListId = 'PLunknownunknown123';
        await t.enterText(
          find.byKey(const Key('videos-link')),
          'https://www.youtube.com/playlist?list=$unknownListId',
        );
        await t.pump();
        await t.tap(find.byKey(const Key('videos-open')));
        await t.pumpAndSettle();

        expect(stackNav.stack.value.last, const PlaylistRoute(unknownListId));
        expect(find.text(VideoWording.noQueueableVideos), findsOneWidget);
        await t.tap(find.byKey(const Key('playlist-open-youtube')));
        await t.pumpAndSettle();
        expect(openedUrls.last, youTubePlaylistUrl(playlistId: unknownListId));

        // Save toggle works on unknown playlist route.
        await t.tap(find.byKey(const Key('playlist-save')));
        await t.pumpAndSettle();
        expect(
          VideoShelf(store).read().any(
            (i) => i.kind == SavedKind.playlist && i.id == unknownListId,
          ),
          isTrue,
        );

        // Back calls nav.back() and returns to VideosScreen.
        final backsBeforeUnknown = stackNav.backs;
        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(stackNav.backs, backsBeforeUnknown + 1);
        expect(stackNav.stack.value.last, const VideosRoute());
      },
    );

    testWidgets(
      'curated playlist with >=13-char slug and null youTubePlaylistId opens YouTube search and unsaves legacy saved id',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        const curatedPlaylist = Playlist(
          id: 'videoele-spanish-a1',
          title: 'VideoEle A1',
          creator: 'VideoEle (Agustín Iruela)',
          language: 'es',
          cefrLevel: 'A1',
          accent: 'Spain',
          licenseStatus: LicenseStatus.ccBy,
          creatorContact: 'https://videoele.com/Contacto.html',
          attribution: 'VideoEle',
          enabled: true,
        );
        expect(isYouTubePlaylistId(curatedPlaylist.id), isTrue);

        await VideoShelf(store).save(SavedKind.playlist, 'videoele-a1', 1);

        final openedUrls = <Uri>[];
        Future<bool> fakeOpener(Uri url) async {
          openedUrls.add(url);
          return true;
        }

        await t.pumpWidget(
          MaterialApp(
            home: PlaylistScreen(
              services: s,
              playlistId: 'videoele-spanish-a1',
              playlists: const [curatedPlaylist],
              openExternalUrl: fakeOpener,
            ),
          ),
        );
        await t.pumpAndSettle();

        // Empty curated playlist with >=13-char slug opens YouTube search, not ?list=<slug>.
        await t.tap(find.byKey(const Key('playlist-open-youtube')));
        await t.pumpAndSettle();
        expect(openedUrls, [youTubePlaylistUrl(title: 'VideoEle A1')]);
        expect(openedUrls.single.path, '/results');
        expect(
          openedUrls.single.queryParameters['search_query'],
          'VideoEle A1',
        );

        // Legacy saved 'videoele-a1' item displays as Saved and removes cleanly.
        expect(
          find.descendant(
            of: find.byKey(const Key('playlist-save')),
            matching: find.text(VideoWording.savedLabel),
          ),
          findsOneWidget,
        );

        await t.tap(find.byKey(const Key('playlist-save')));
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('playlist-save')),
            matching: find.text(VideoWording.save),
          ),
          findsOneWidget,
        );
        expect(
          VideoShelf(store).read().where((i) => i.kind == SavedKind.playlist),
          isEmpty,
        );
      },
    );

    testWidgets(
      'saved known playlist shows current place on VideosScreen, saved unknown playlist opens PlaylistRoute, and default Open in YouTube copies URL',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        String? copied;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copied = (call.arguments as Map)['text'] as String?;
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final p = _nineVideoPlaylist();
        await VideoShelf(store)
            .save(SavedKind.playlist, p.youTubePlaylistId!, 1);
        await VideoShelf(store)
            .save(SavedKind.playlist, 'PLunknownsaved123', 2);
        await PlaylistPlaceStore(store)
            .save(p.youTubePlaylistId!, 'vid00000002');

        final stackNav = _StackNavigator(initial: const VideosRoute());
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() => VideosScreen(
                    key: const ValueKey('videos-hub'),
                    services: stackedServices,
                    playlists: [p],
                  ),
                  PlaylistRoute(:final playlistId) => PlaylistScreen(
                    key: ValueKey('playlist-$playlistId'),
                    services: stackedServices,
                    playlistId: playlistId,
                    playlists: [p],
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        final knownRow = find.byKey(
          Key('videos-saved-playlist-${p.youTubePlaylistId}'),
        );
        expect(
          find.descendant(of: knownRow, matching: find.text('3 of 9')),
          findsOneWidget,
        );

        // Saved unknown playlist is tappable and opens PlaylistRoute empty state.
        await t.tap(
          find.byKey(const Key('videos-saved-playlist-PLunknownsaved123')),
        );
        await t.pumpAndSettle();
        expect(
          stackNav.stack.value.last,
          const PlaylistRoute('PLunknownsaved123'),
        );
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text(VideoWording.noQueueableVideos), findsOneWidget);

        await t.tap(find.byKey(const Key('playlist-open-youtube')));
        await t.pumpAndSettle();
        expect(
          copied,
          'https://www.youtube.com/playlist?list=PLunknownsaved123',
        );
        expect(find.text(VideoWording.youTubeLinkCopied), findsOneWidget);
      },
    );

    for (final size in const [Size(1280, 800), Size(390, 844)]) {
      testWidgets(
        'regional subtitle renders in full without truncation at ${size.width.toInt()}x${size.height.toInt()}',
        (t) async {
          final p = _nineVideoPlaylist();
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);

          await t.pumpWidget(
            MaterialApp(
              home: PlaylistScreen(
                services: s,
                playlistId: p.id,
                playlists: [p],
              ),
            ),
          );
          await t.pumpAndSettle();

          final subtitleFinder = find.byKey(const Key('playlist-level-accent'));
          expect(subtitleFinder, findsOneWidget);
          final subtitle = t.widget<Text>(subtitleFinder);
          expect(subtitle.data, 'Level A1 · Mexico (Guanajuato)');
          expect(subtitle.maxLines, isNull);
          expect(subtitle.overflow, isNull);

          final rect = t.getRect(subtitleFinder);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(t.takeException(), isNull);
        },
      );
    }
  });

  group('Pinned player, back navigation, and failed state', () {
    testWidgets(
      'pinned player stays fixed at 16:9 while scroll pane scrolls, and queue has no checkmarks',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();
        final cues = StringBuffer('WEBVTT\n\n');
        for (var i = 0; i < 20; i++) {
          cues.writeln(
            '00:00:${(i * 2).toString().padLeft(2, '0')}.000 --> '
            '00:00:${(i * 2 + 1).toString().padLeft(2, '0')}.500',
          );
          cues.writeln('Linea numero $i de prueba\n');
        }
        await TranscriptStore(store).save('vid00000002', cues.toString());

        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: 'vid00000002',
              playlistId: p.youTubePlaylistId,
              playlists: [p],
              player: (id, {required captionLanguage, bool autoPlay = false}) =>
                  FakePlayer(
                    id,
                    captionLanguage: captionLanguage,
                    autoPlay: autoPlay,
                  ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final beforePlayer = t.getRect(find.byKey(const Key('video-player')));
        expect(beforePlayer.width, 390);
        expect(beforePlayer.height, closeTo(390 * 9 / 16, 0.01));
        expect(beforePlayer.width, greaterThanOrEqualTo(200));
        expect(beforePlayer.height, greaterThanOrEqualTo(200));
        expect(
          find.descendant(
            of: find.byKey(const Key('video-player')),
            matching: find.byType(Text),
          ),
          findsNothing,
        );

        // Expand the queue so the page has plenty of scrollable content below
        // the player, then reset scroll to 0 before dragging by 400 px.
        await t.ensureVisible(find.byKey(const Key('video-queue-toggle')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('video-queue-toggle')));
        await t.pumpAndSettle();

        final scrollable = t.state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('video-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(0);
        await t.pumpAndSettle();

        final beforeControlsTop = t
            .getRect(find.byKey(const Key('video-controls')))
            .top;

        await t.dragFrom(const Offset(195, 700), const Offset(0, -400));
        await t.pumpAndSettle();

        final afterPlayer = t.getRect(find.byKey(const Key('video-player')));
        expect(afterPlayer, beforePlayer);
        final afterControlsTop = t
            .getRect(find.byKey(const Key('video-controls')))
            .top;
        expect(afterControlsTop, lessThan(beforeControlsTop));

        expect(find.textContaining('Watched'), findsNothing);
        for (final idx in [0, 1]) {
          final row = find.byKey(Key('video-queue-item-$idx'));
          expect(
            find.descendant(of: row, matching: find.text('${idx + 1}')),
            findsOneWidget,
          );
          final icons = t.widgetList<NocheIcon>(
            find.descendant(of: row, matching: find.byType(NocheIcon)),
          );
          expect(icons.where((ic) => ic.data == NocheIcons.check), isEmpty);
        }
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'landscape 844x390 pins 16:9 >=200x200 player with zero overflow',
      (t) async {
        t.view.physicalSize = const Size(844, 390);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();
        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: 'vid00000000',
              playlistId: p.youTubePlaylistId,
              playlists: [p],
              player: (id, {required captionLanguage, bool autoPlay = false}) =>
                  FakePlayer(
                    id,
                    captionLanguage: captionLanguage,
                    autoPlay: autoPlay,
                  ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final rect = t.getRect(find.byKey(const Key('video-player')));
        expect(rect.width, greaterThanOrEqualTo(200));
        expect(rect.height, greaterThanOrEqualTo(200));
        expect(rect.width / rect.height, closeTo(16 / 9, 0.01));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'back navigation: Videos -> Playlist -> Video -> Back -> Playlist -> Back -> Videos -> Back',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();
        final stackNav = _StackNavigator(initial: const VideosRoute());
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() => VideosScreen(
                    key: ValueKey('videos-${routes.length}'),
                    services: stackedServices,
                    playlists: [p],
                  ),
                  PlaylistRoute(:final playlistId) => PlaylistScreen(
                    key: ValueKey('playlist-$playlistId'),
                    services: stackedServices,
                    playlistId: playlistId,
                    playlists: [p],
                  ),
                  VideoRoute(:final videoId, :final playlistId) => VideoScreen(
                    key: ValueKey('video-$videoId'),
                    services: stackedServices,
                    videoId: videoId,
                    playlistId: playlistId,
                    playlists: [p],
                    player:
                        (
                          id, {
                          required captionLanguage,
                          bool autoPlay = false,
                        }) => FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        // Tap suggested card -> PlaylistRoute -> PlaylistScreen.
        await t.tap(find.byKey(Key('videos-card-${p.id}')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);

        // Tap Start -> VideoRoute -> VideoScreen.
        await t.tap(find.byKey(const Key('playlist-go')));
        await t.pumpAndSettle();
        expect(
          stackNav.stack.value.last,
          VideoRoute(p.items.first.videoId, playlistId: p.youTubePlaylistId),
        );
        expect(find.byKey(const Key('video-player')), findsOneWidget);

        // Back from VideoScreen -> PlaylistRoute -> PlaylistScreen (Continue · 1 of 9).
        await t.tap(find.byKey(const Key('video-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text('Continue · 1 of 9'), findsOneWidget);

        // Back from PlaylistScreen -> VideosRoute -> VideosScreen.
        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, const VideosRoute());
        expect(find.byKey(const Key('videos-list')), findsOneWidget);

        // Back from VideosScreen -> nav.back() called once.
        final backsBefore = stackNav.backs;
        await t.tap(find.byKey(const Key('videos-back')));
        await t.pumpAndSettle();
        expect(stackNav.backs, backsBefore + 1);
      },
    );

    testWidgets(
      'VideoModule.screenFor routes Videos -> Playlist -> Video -> Back -> Playlist -> Back -> Videos',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = playlistById('spanish-playground-buena-gente')!;
        final stackNav = _StackNavigator(initial: const VideosRoute());
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );
        const module = VideoModule();

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() ||
                  PlaylistRoute() => module.screenFor(top, stackedServices)!,
                  VideoRoute(:final videoId, :final playlistId) => VideoScreen(
                    key: ValueKey('video-$videoId'),
                    services: stackedServices,
                    videoId: videoId,
                    playlistId: playlistId,
                    player:
                        (
                          id, {
                          required captionLanguage,
                          bool autoPlay = false,
                        }) => FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        await t.tap(find.byKey(Key('videos-card-${p.id}')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text(p.title), findsOneWidget);

        await t.tap(find.byKey(const Key('playlist-go')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('video-player')), findsOneWidget);

        await t.tap(find.byKey(const Key('video-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text('Continue · 1 of ${p.items.length}'), findsOneWidget);

        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, const VideosRoute());
        expect(find.byKey(const Key('videos-list')), findsOneWidget);
      },
    );

    testWidgets(
      'reload on VideoRoute(item3, listId): Back returns to PlaylistRoute at Continue · 3 of 9, then VideosScreen',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();
        final stackNav = _StackNavigator(
          initial: VideoRoute('vid00000002', playlistId: p.youTubePlaylistId),
        );
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() => VideosScreen(
                    key: const ValueKey('videos-hub'),
                    services: stackedServices,
                    playlists: [p],
                  ),
                  PlaylistRoute(:final playlistId) => PlaylistScreen(
                    key: ValueKey('playlist-$playlistId'),
                    services: stackedServices,
                    playlistId: playlistId,
                    playlists: [p],
                  ),
                  VideoRoute(:final videoId, :final playlistId) => VideoScreen(
                    key: ValueKey('video-$videoId'),
                    services: stackedServices,
                    videoId: videoId,
                    playlistId: playlistId,
                    playlists: [p],
                    player:
                        (
                          id, {
                          required captionLanguage,
                          bool autoPlay = false,
                        }) => FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        // Reload saved 3 of 9 place.
        expect(PlaylistPlaceStore(store).indexFor(p), 2);
        expect(find.textContaining('3 of 9'), findsOneWidget);

        // Back steps VideoRoute -> PlaylistRoute at Continue · 3 of 9 with You are here on row 2.
        await t.tap(find.byKey(const Key('video-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(stackNav.backs, 1);
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text('Continue · 3 of 9'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('playlist-item-2')),
            matching: find.textContaining(VideoWording.youAreHere),
          ),
          findsOneWidget,
        );

        // Back from PlaylistScreen returns to VideosScreen hub.
        await t.tap(find.byKey(const Key('playlist-back')));
        await t.pumpAndSettle();
        expect(stackNav.stack.value.last, const VideosRoute());
        expect(find.byKey(const Key('videos-list')), findsOneWidget);
      },
    );

    testWidgets(
      'failed player state shows recovery banner below player, Open in YouTube works, Try again creates fresh player',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final players = <FakePlayer>[];
        final openedUrls = <Uri>[];
        final p = _nineVideoPlaylist();

        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: 'vid00000002',
              playlistId: p.youTubePlaylistId,
              playlists: [p],
              openExternalUrl: (url) async {
                openedUrls.add(url);
                return true;
              },
              player: (id, {required captionLanguage, bool autoPlay = false}) {
                final created = FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                );
                players.add(created);
                return created;
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(players, hasLength(1));

        // Report failed playback.
        players.first.report(const VideoPlayback(state: VideoPlayState.failed));
        await t.pumpAndSettle();

        final failedBanner = find.byKey(const Key('video-player-failed'));
        expect(failedBanner, findsOneWidget);
        expect(find.text(VideoWording.playerLoadFailed), findsOneWidget);
        final playerRect = t.getRect(find.byKey(const Key('video-player')));
        final bannerRect = t.getRect(failedBanner);
        expect(bannerRect.top, greaterThanOrEqualTo(playerRect.bottom));
        expect(
          find.descendant(
            of: find.byKey(const Key('video-player')),
            matching: find.text(VideoWording.playerLoadFailed),
          ),
          findsNothing,
        );

        // Tap Open in YouTube.
        await t.tap(find.byKey(const Key('video-open-youtube')));
        await t.pumpAndSettle();
        expect(openedUrls, [
          youTubeVideoUrl('vid00000002', playlistId: p.youTubePlaylistId),
        ]);

        // Tap Try again: closes failed player, creates new one, clears banner.
        await t.tap(find.byKey(const Key('video-retry')));
        await t.pumpAndSettle();
        expect(players.first.closed, isTrue);
        expect(players, hasLength(2));
        expect(failedBanner, findsNothing);

        players.last.report(const VideoPlayback(state: VideoPlayState.paused));
        await t.pumpAndSettle();
        expect(failedBanner, findsNothing);

        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'wide screen 720x800 with open keyboard keeps 16:9 >=200x200 player pinned with >=120px scrollable space above keyboard',
      (t) async {
        t.view.physicalSize = const Size(720, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _nineVideoPlaylist();
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  size: const Size(720, 800),
                  viewInsets: const EdgeInsets.only(bottom: 300),
                ),
                child: VideoScreen(
                  services: s,
                  videoId: 'vid00000000',
                  playlistId: p.youTubePlaylistId,
                  playlists: [p],
                  player:
                      (id, {required captionLanguage, bool autoPlay = false}) =>
                          FakePlayer(
                            id,
                            captionLanguage: captionLanguage,
                            autoPlay: autoPlay,
                          ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final beforePlayer = t.getRect(find.byKey(const Key('video-player')));
        const boxBottomAboveKeyboard = 800.0 - 300.0;
        expect(beforePlayer.width, greaterThanOrEqualTo(200));
        expect(beforePlayer.height, greaterThanOrEqualTo(200));
        expect(beforePlayer.width / beforePlayer.height, closeTo(16 / 9, 0.01));
        expect(
          boxBottomAboveKeyboard - beforePlayer.bottom,
          greaterThanOrEqualTo(120),
        );
        expect(t.takeException(), isNull);

        // Scroll below the pinned header and confirm the player remains fixed.
        final beforeControlsTop = t
            .getRect(find.byKey(const Key('video-controls')))
            .top;
        final scrollable = t.state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('video-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(80);
        await t.pumpAndSettle();

        expect(t.getRect(find.byKey(const Key('video-player'))), beforePlayer);
        expect(
          t.getRect(find.byKey(const Key('video-controls'))).top,
          lessThan(beforeControlsTop),
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'Hub -> playlist -> video -> Next -> Back invokes nav.back() and returns to PlaylistScreen at Continue · 2 of 3',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final p = _threeVideoPlaylist();
        final stackNav = _StackNavigator(initial: const VideosRoute());
        addTearDown(stackNav.stack.dispose);
        final stackedServices = fakeServices(
          clock: clock,
          progress: progress,
          nav: stackNav,
          storage: (space) =>
              space == videoStorageSpace ? store : FakeKeyValueStore(),
        );

        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<List<AppRoute>>(
              valueListenable: stackNav.stack,
              builder: (context, routes, _) {
                final top = routes.last;
                return switch (top) {
                  VideosRoute() => VideosScreen(
                    key: ValueKey('videos-${routes.length}'),
                    services: stackedServices,
                    playlists: [p],
                  ),
                  PlaylistRoute(:final playlistId) => PlaylistScreen(
                    key: ValueKey('playlist-$playlistId'),
                    services: stackedServices,
                    playlistId: playlistId,
                    playlists: [p],
                  ),
                  VideoRoute(:final videoId, :final playlistId) => VideoScreen(
                    key: ValueKey('video-$videoId'),
                    services: stackedServices,
                    videoId: videoId,
                    playlistId: playlistId,
                    playlists: [p],
                    player:
                        (
                          id, {
                          required captionLanguage,
                          bool autoPlay = false,
                        }) => FakePlayer(
                          id,
                          captionLanguage: captionLanguage,
                          autoPlay: autoPlay,
                        ),
                  ),
                  _ => const SizedBox(),
                };
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        // Hub -> PlaylistScreen -> Start (video 1 of 3).
        await t.tap(find.byKey(Key('videos-card-${p.id}')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('playlist-go')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('video-player')), findsOneWidget);

        // Advance via Next to video 2 of 3.
        await t.ensureVisible(find.byKey(const Key('video-next')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('video-next')));
        await t.pumpAndSettle();
        expect(find.textContaining('2 of 3'), findsOneWidget);

        // Back invokes nav.back() and returns to PlaylistRoute at Continue · 2 of 3.
        final backsBefore = stackNav.backs;
        await t.tap(find.byKey(const Key('video-back')));
        await t.pumpAndSettle();
        expect(stackNav.backs, backsBefore + 1);
        expect(stackNav.stack.value.last, PlaylistRoute(p.youTubePlaylistId!));
        expect(find.byKey(const Key('playlist-list')), findsOneWidget);
        expect(find.text('Continue · 2 of 3'), findsOneWidget);

        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'retry after failed player resumes transcript position sync on playing',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        await TranscriptStore(store).save(
          'vid00000002',
          '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n',
        );

        final players = <FakePlayer>[];
        final p = _nineVideoPlaylist();

        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: 'vid00000002',
              playlistId: p.youTubePlaylistId,
              playlists: [p],
              player: (id, {required captionLanguage, bool autoPlay = false}) {
                final created = FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                );
                players.add(created);
                return created;
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(players, hasLength(1));

        // Fail initial player, then tap Try again.
        players.first.report(const VideoPlayback(state: VideoPlayState.failed));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('video-player-failed')), findsOneWidget);

        await t.tap(find.byKey(const Key('video-retry')));
        await t.pumpAndSettle();
        expect(players, hasLength(2));
        expect(players.first.closed, isTrue);

        // New player reports playing at t=2s; transcript line 0 highlights after poll.
        players.last.at = 2;
        players.last.report(const VideoPlayback(state: VideoPlayState.playing));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));

        expect(
          t.widget<Container>(find.byKey(const Key('transcript-line-0'))).color,
          NocheColors.litSentence,
        );

        players.last.report(const VideoPlayback(state: VideoPlayState.paused));
        await t.pumpWidget(const SizedBox());
      },
    );
  });
}
