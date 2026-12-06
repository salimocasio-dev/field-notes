import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

const _buenaGenteYouTubePlaylistId = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';

Playlist _list({
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  bool empty = false,
  String? youTubePlaylistId,
}) => Playlist(
  id: 'pl',
  title: 'Course',
  creator: 'c',
  language: 'es',
  cefrLevel: 'A1',
  accent: 'x',
  licenseStatus: status,
  creatorContact: 'c@example.test',
  attribution: 'a',
  enabled: enabled,
  youTubePlaylistId: youTubePlaylistId,
  items: empty
      ? const []
      : const [
          VideoItem(videoId: 'aaaaaaaaaaa', title: 'One', minutes: 3),
          VideoItem(videoId: 'bbbbbbbbbbb', title: 'Two', minutes: 4),
          VideoItem(videoId: 'ccccccccccc', title: 'Three', minutes: 5),
        ],
);

/// Navigator that records every route like [FakeNavigator] and also drives a
/// route-keyed test host when [VideoRoute] changes, mirroring [AppShell].
class _RouteNavigator extends FakeNavigator {
  _RouteNavigator(this.current);

  final ValueNotifier<VideoRoute> current;

  @override
  void go(AppRoute route) {
    super.go(route);
    if (route is VideoRoute) {
      current.value = route;
    }
  }
}

void main() {
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeNavigator nav;
  late Services s;
  FakePlayer? player;

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock);
    nav = FakeNavigator();
    s = fakeServices(clock: clock, progress: progress, nav: nav);
    player = null;
  });

  Future<void> open(
    WidgetTester t, {
    String videoId = 'aaaaaaaaaaa',
    String? playlistId = 'pl',
    Playlist? list,
    bool enablePending = true,
    Services? services,
  }) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: VideoScreen(
          services: services ?? s,
          videoId: videoId,
          playlistId: playlistId,
          playlists: [list ?? _list()],
          enablePending: enablePending,
          player: (id, {required captionLanguage, bool autoPlay = false}) =>
              player = FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              ),
        ),
      ),
    );
  }

  /// Opens [VideoScreen] inside a route-driven host keyed by [VideoRoute],
  /// simulating [AppShell] replacing the screen when [_RouteNavigator.go] fires.
  Future<ValueNotifier<VideoRoute>> openRouted(
    WidgetTester t, {
    required VideoRoute initialRoute,
    List<Playlist>? playlists,
    bool enablePending = true,
  }) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final current = ValueNotifier<VideoRoute>(initialRoute);
    addTearDown(current.dispose);
    final routedNav = _RouteNavigator(current);
    nav = routedNav;
    s = fakeServices(clock: clock, progress: progress, nav: routedNav);

    await t.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<VideoRoute>(
          valueListenable: current,
          builder: (context, route, _) => VideoScreen(
            key: ValueKey(route),
            services: s,
            videoId: route.videoId,
            playlistId: route.playlistId,
            playlists: playlists ?? [_list()],
            enablePending: enablePending,
            player: (id, {required captionLanguage, bool autoPlay = false}) =>
                player = FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                ),
          ),
        ),
      ),
    );
    return current;
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
  }

  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  bool disabled(WidgetTester t, String key) =>
      t
          .widget<Pressable>(
            find.descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(Pressable),
            ),
          )
          .onPressed ==
      null;

  bool? loopSelected(WidgetTester t) => t
      .widget<Pressable>(
        find.descendant(
          of: find.byKey(const Key('video-loop')),
          matching: find.byType(Pressable),
        ),
      )
      .selected;

  testWidgets('next and previous update VideoRoute with the neighbour', (
    t,
  ) async {
    await openRouted(
      t,
      initialRoute: const VideoRoute('bbbbbbbbbbb', playlistId: 'pl'),
    );
    expect(find.byKey(const Key('video-queue')), findsOneWidget);
    expect(player!.videoId, 'bbbbbbbbbbb');

    await reveal(t, find.byKey(const Key('video-next')));
    await t.tap(find.byKey(const Key('video-next')));
    await t.pump();
    expect(nav.routes, const [VideoRoute('ccccccccccc', playlistId: 'pl')]);
    expect(player!.videoId, 'ccccccccccc');

    await reveal(t, find.byKey(const Key('video-prev')));
    await t.tap(find.byKey(const Key('video-prev')));
    await t.pump();
    expect(nav.routes, const [
      VideoRoute('ccccccccccc', playlistId: 'pl'),
      VideoRoute('bbbbbbbbbbb', playlistId: 'pl'),
    ]);
    expect(player!.videoId, 'bbbbbbbbbbb');

    await close(t);
  });

  testWidgets('last item: Next is disabled', (t) async {
    await open(t, videoId: 'ccccccccccc');
    expect(disabled(t, 'video-next'), isTrue);
    expect(disabled(t, 'video-prev'), isFalse);
    await close(t);
  });

  testWidgets('first item: Previous is disabled', (t) async {
    await open(t);
    expect(disabled(t, 'video-prev'), isTrue);
    expect(disabled(t, 'video-next'), isFalse);
    await close(t);
  });

  testWidgets(
    'tapping a queue row navigates to its VideoRoute; tapping the current row does not',
    (t) async {
      await openRouted(
        t,
        initialRoute: const VideoRoute('aaaaaaaaaaa', playlistId: 'pl'),
      );
      expect(find.byKey(const Key('video-queue-item-2')), findsNothing);

      await reveal(t, find.byKey(const Key('video-queue-toggle')));
      await t.tap(find.byKey(const Key('video-queue-toggle')));
      await t.pump();
      expect(find.byKey(const Key('video-queue-item-2')), findsOneWidget);

      await reveal(t, find.byKey(const Key('video-queue-item-0')));
      await t.tap(find.byKey(const Key('video-queue-item-0')));
      await t.pump();
      expect(nav.routes, isEmpty);

      await reveal(t, find.byKey(const Key('video-queue-item-2')));
      await t.tap(find.byKey(const Key('video-queue-item-2')));
      await t.pump();
      expect(nav.routes, const [VideoRoute('ccccccccccc', playlistId: 'pl')]);
      expect(player!.videoId, 'ccccccccccc');

      await close(t);
    },
  );

  testWidgets('the queue starts collapsed, expands and collapses rows', (
    t,
  ) async {
    await open(t);
    expect(find.byKey(const Key('video-queue-item-2')), findsNothing);
    await reveal(t, find.byKey(const Key('video-queue-toggle')));
    await t.tap(find.byKey(const Key('video-queue-toggle')));
    await t.pump();
    expect(find.byKey(const Key('video-queue-item-2')), findsOneWidget);
    await reveal(t, find.byKey(const Key('video-queue-toggle')));
    await t.tap(find.byKey(const Key('video-queue-toggle')));
    await t.pump();
    expect(find.byKey(const Key('video-queue-item-2')), findsNothing);
    await close(t);
  });

  testWidgets('canonical youTubePlaylistId is used in VideoRoute.playlistId', (
    t,
  ) async {
    expect(isYouTubePlaylistId(_buenaGenteYouTubePlaylistId), isTrue);
    await open(
      t,
      videoId: 'aaaaaaaaaaa',
      playlistId: 'pl',
      list: _list(youTubePlaylistId: _buenaGenteYouTubePlaylistId),
    );

    await reveal(t, find.byKey(const Key('video-queue-toggle')));
    await t.tap(find.byKey(const Key('video-queue-toggle')));
    await t.pump();
    await reveal(t, find.byKey(const Key('video-queue-item-2')));
    await t.tap(find.byKey(const Key('video-queue-item-2')));
    await t.pump();
    expect(nav.routes, const [
      VideoRoute('ccccccccccc', playlistId: _buenaGenteYouTubePlaylistId),
    ]);
    await close(t);
  });

  testWidgets(
    'simulated page reload comes back to the same video in playlist',
    (t) async {
      final buenaGente = playlistById('spanish-playground-buena-gente')!;
      final current = await openRouted(
        t,
        initialRoute: VideoRoute(
          buenaGente.items.first.videoId,
          playlistId: buenaGente.youTubePlaylistId,
        ),
        playlists: [buenaGente],
      );

      // Move to item 3 (index 2) via Next twice.
      await reveal(t, find.byKey(const Key('video-next')));
      await t.tap(find.byKey(const Key('video-next')));
      await t.pump();
      await reveal(t, find.byKey(const Key('video-next')));
      await t.tap(find.byKey(const Key('video-next')));
      await t.pump();
      expect(player!.autoPlay, isTrue);

      final savedRoute = current.value;
      expect(
        savedRoute,
        VideoRoute(
          buenaGente.items[2].videoId,
          playlistId: buenaGente.youTubePlaylistId,
        ),
      );

      // Toggle loop on and expand the queue before reload; neither is
      // persisted across a full reload.
      await reveal(t, find.byKey(const Key('video-loop')));
      await t.tap(find.byKey(const Key('video-loop')));
      await t.pump();
      await reveal(t, find.byKey(const Key('video-queue-toggle')));
      await t.tap(find.byKey(const Key('video-queue-toggle')));
      await t.pump();
      expect(loopSelected(t), isTrue);
      expect(find.byKey(const Key('video-queue-item-2')), findsOneWidget);

      // Tear down completely to simulate a browser page reload.
      await close(t);
      player = null;

      // Re-open from the saved VideoRoute.
      await open(
        t,
        videoId: savedRoute.videoId,
        playlistId: savedRoute.playlistId,
        list: buenaGente,
      );

      expect(player!.videoId, buenaGente.items[2].videoId);
      expect(player!.autoPlay, isFalse);
      expect(loopSelected(t), isFalse);
      expect(find.byKey(const Key('video-queue-item-2')), findsNothing);
      expect(
        find.textContaining(VideoWording.position(2, buenaGente.items.length)),
        findsOneWidget,
      );
      await reveal(t, find.byKey(const Key('video-queue-toggle')));
      await t.tap(find.byKey(const Key('video-queue-toggle')));
      await t.pump();
      expect(
        t
            .widget<Pressable>(find.byKey(const Key('video-queue-item-2')))
            .selected,
        isTrue,
      );
      expect(disabled(t, 'video-prev'), isFalse);

      await close(t);
    },
  );

  testWidgets(
    'remounted playlist navigation preserves playback, speed, loop, and queue state',
    (t) async {
      await openRouted(
        t,
        initialRoute: const VideoRoute('aaaaaaaaaaa', playlistId: 'pl'),
      );
      final before = progress.minutes;
      expect(player!.autoPlay, isFalse);
      expect(find.text('1×'), findsOneWidget);
      expect(loopSelected(t), isFalse);
      expect(find.byKey(const Key('video-queue-item-0')), findsNothing);

      await t.tap(find.byKey(const Key('video-speed')));
      await t.pump();
      expect(find.text('1.25×'), findsOneWidget);

      await t.tap(find.byKey(const Key('video-loop')));
      await t.pump();
      expect(loopSelected(t), isTrue);

      player!.report(
        const VideoPlayback(state: VideoPlayState.playing, rate: 1.25),
      );
      clock.advance(const Duration(seconds: 90));

      await reveal(t, find.byKey(const Key('video-queue-toggle')));
      await t.tap(find.byKey(const Key('video-queue-toggle')));
      await t.pump();
      expect(find.byKey(const Key('video-queue-item-0')), findsOneWidget);

      await reveal(t, find.byKey(const Key('video-next')));
      await t.tap(find.byKey(const Key('video-next')));
      await t.pump();

      expect(progress.minutes - before, closeTo(1.5, 1e-9));
      expect(player!.videoId, 'bbbbbbbbbbb');
      expect(player!.autoPlay, isTrue);
      expect(find.text('1.25×'), findsOneWidget);
      expect(player!.commands, contains('rate 1.25'));
      expect(loopSelected(t), isTrue);
      expect(find.byKey(const Key('video-queue-item-0')), findsOneWidget);

      player!.report(
        const VideoPlayback(state: VideoPlayState.playing, rate: 1.25),
      );
      player!.report(
        const VideoPlayback(state: VideoPlayState.ended, rate: 1.25),
      );
      await t.pump();
      expect(player!.commands, ['rate 1.25', 'seek 0.0', 'play']);

      player!.report(
        const VideoPlayback(state: VideoPlayState.paused, rate: 1.25),
      );
      await close(t);
    },
  );

  testWidgets(
    'in-place didUpdateWidget cues the new video, preserves speed, flushes minutes, and resumes polling',
    (t) async {
      final list = _list();
      final store = FakeKeyValueStore();
      await TranscriptStore(store).save(
        'ccccccccccc',
        '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n',
      );
      final services = fakeServices(
        clock: clock,
        progress: progress,
        nav: nav,
        storage: (space) =>
            space == videoStorageSpace ? store : FakeKeyValueStore(),
      );
      Widget host(String videoId) => MaterialApp(
        home: VideoScreen(
          services: services,
          videoId: videoId,
          playlistId: 'pl',
          playlists: [list],
          player: (id, {required captionLanguage, bool autoPlay = false}) =>
              player ??= FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              ),
        ),
      );

      t.view.physicalSize = const Size(390, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      await t.pumpWidget(host('aaaaaaaaaaa'));
      final initialPlayer = player!;
      final before = progress.minutes;

      await t.tap(find.byKey(const Key('video-speed')));
      await t.pump();
      expect(find.text('1.25×'), findsOneWidget);

      initialPlayer.report(
        const VideoPlayback(state: VideoPlayState.playing, rate: 1.25),
      );
      clock.advance(const Duration(seconds: 90));

      await t.pumpWidget(host('ccccccccccc'));
      await t.pump();

      expect(progress.minutes - before, closeTo(1.5, 1e-9));
      expect(initialPlayer.commands, [
        'rate 1.25',
        'load ccccccccccc',
        'rate 1.25',
      ]);
      expect(find.text('1.25×'), findsOneWidget);
      expect(find.textContaining(VideoWording.position(2, 3)), findsOneWidget);

      initialPlayer.at = 2;
      initialPlayer.report(
        const VideoPlayback(state: VideoPlayState.playing, rate: 1.25),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(
        t.widget<Container>(find.byKey(const Key('transcript-line-0'))).color,
        NocheColors.litSentence,
      );

      initialPlayer.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets('the queue is below the player and the player stays big', (
    t,
  ) async {
    await open(t);
    final p = t.getRect(find.byKey(const Key('video-player')));
    final q = t.getRect(find.byKey(const Key('video-queue')));
    expect(q.top, greaterThanOrEqualTo(p.bottom));
    expect(p.width, greaterThanOrEqualTo(200));
    expect(p.height, greaterThanOrEqualTo(200));
    expect(find.text(VideoWording.youTubeTerms), findsOneWidget);
    expect(find.text(VideoWording.googlePrivacy), findsOneWidget);
    await close(t);
  });

  testWidgets('no playlist id: no queue, screen unchanged', (t) async {
    await open(t, playlistId: null);
    expect(find.byKey(const Key('video-queue')), findsNothing);
    expect(find.byKey(const Key('video-play')), findsOneWidget);
    await close(t);
  });

  testWidgets('a disabled playlist shows the plain screen, no error', (
    t,
  ) async {
    await open(t, list: _list(enabled: false));
    expect(find.byKey(const Key('video-queue')), findsNothing);
    expect(find.byKey(const Key('video-player')), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a video that is not in the playlist shows the plain screen', (
    t,
  ) async {
    await open(t, videoId: 'zzzzzzzzzzz');
    expect(find.byKey(const Key('video-queue')), findsNothing);
    await close(t);
  });

  testWidgets('a playlist with items: [] shows no queue', (t) async {
    await open(t, list: _list(empty: true));
    expect(find.byKey(const Key('video-queue')), findsNothing);
    expect(find.byKey(const Key('video-player')), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('master switch false: a pending playlist shows no queue', (
    t,
  ) async {
    await open(
      t,
      list: _list(status: LicenseStatus.personalUsePendingPermission),
      enablePending: false,
    );
    expect(find.byKey(const Key('video-queue')), findsNothing);
    expect(find.byKey(const Key('video-player')), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets(
    'long playlist: controls and transcript sit right under the player above collapsed Up next',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      final items = List.generate(
        61,
        (i) => VideoItem(
          videoId: 'vid${i.toString().padLeft(8, '0')}',
          title: 'Episode ${i + 1}',
          minutes: 4,
        ),
      );
      final longList = Playlist(
        id: 'long-pl',
        title: 'Long Course',
        creator: 'c',
        language: 'es',
        cefrLevel: 'A1',
        accent: 'x',
        licenseStatus: LicenseStatus.ccBy,
        creatorContact: 'c@example.test',
        attribution: 'a',
        enabled: true,
        items: items,
      );
      final store = FakeKeyValueStore();
      await TranscriptStore(store).save(
        'vid00000000',
        '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n',
      );
      final services = fakeServices(
        clock: clock,
        progress: progress,
        nav: nav,
        storage: (space) =>
            space == videoStorageSpace ? store : FakeKeyValueStore(),
      );

      await t.pumpWidget(
        MaterialApp(
          home: VideoScreen(
            services: services,
            videoId: 'vid00000000',
            playlistId: 'long-pl',
            playlists: [longList],
            player: (id, {required captionLanguage, bool autoPlay = false}) =>
                player = FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                ),
          ),
        ),
      );
      await t.pump();

      final playerRect = t.getRect(find.byKey(const Key('video-player')));
      expect(playerRect.width, greaterThanOrEqualTo(200));
      expect(playerRect.height, greaterThanOrEqualTo(200));
      expect(playerRect.top, greaterThanOrEqualTo(0));
      expect(playerRect.bottom, lessThanOrEqualTo(844));
      expect(
        find.descendant(
          of: find.byKey(const Key('video-player')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );

      final controlsRect = t.getRect(find.byKey(const Key('video-controls')));
      expect(controlsRect.top, greaterThanOrEqualTo(playerRect.bottom));
      expect(controlsRect.bottom, lessThanOrEqualTo(844));
      expect(find.byKey(const Key('video-back5')), findsOneWidget);
      expect(find.byKey(const Key('video-speed')), findsOneWidget);
      expect(find.byKey(const Key('video-play')), findsOneWidget);
      expect(find.byKey(const Key('video-loop')), findsOneWidget);

      final transcriptRect = t.getRect(
        find.byKey(const Key('transcript-panel')),
      );
      final transcriptListRect = t.getRect(
        find.byKey(const Key('transcript-list')),
      );
      expect(transcriptRect.top, greaterThanOrEqualTo(controlsRect.bottom));
      expect(transcriptListRect.bottom, lessThanOrEqualTo(844));

      final queueRect = t.getRect(find.byKey(const Key('video-queue')));
      expect(queueRect.top, greaterThanOrEqualTo(transcriptRect.bottom));

      expect(find.byKey(const Key('video-queue-item-0')), findsNothing);
      expect(find.byKey(const Key('video-queue-item-60')), findsNothing);
      expect(find.textContaining(VideoWording.position(0, 61)), findsOneWidget);

      await reveal(t, find.byKey(const Key('video-queue-toggle')));
      await t.tap(find.byKey(const Key('video-queue-toggle')));
      await t.pump();

      expect(find.byKey(const Key('video-queue-item-0')), findsOneWidget);
      expect(find.byKey(const Key('video-queue-item-60')), findsOneWidget);

      final playerExpanded = t.getRect(find.byKey(const Key('video-player')));
      final controlsExpanded = t.getRect(
        find.byKey(const Key('video-controls')),
      );
      final transcriptExpanded = t.getRect(
        find.byKey(const Key('transcript-panel')),
      );
      final queueExpanded = t.getRect(find.byKey(const Key('video-queue')));
      expect(playerExpanded.bottom, lessThanOrEqualTo(controlsExpanded.top));
      expect(
        controlsExpanded.bottom,
        lessThanOrEqualTo(transcriptExpanded.top),
      );
      expect(transcriptExpanded.bottom, lessThanOrEqualTo(queueExpanded.top));

      expect(t.takeException(), isNull);
      await close(t);
    },
  );

  testWidgets(
    'Save playlist and Save video work on opened playlist, sync across didUpdateWidget, and show known titles on VideosScreen',
    (t) async {
      final store = FakeKeyValueStore();
      final playlist = _list(youTubePlaylistId: _buenaGenteYouTubePlaylistId);
      final services = fakeServices(
        clock: clock,
        progress: progress,
        nav: nav,
        storage: (space) =>
            space == videoStorageSpace ? store : FakeKeyValueStore(),
      );

      Widget host(String videoId) => MaterialApp(
        home: VideoScreen(
          services: services,
          videoId: videoId,
          playlistId: _buenaGenteYouTubePlaylistId,
          playlists: [playlist],
          player: (id, {required captionLanguage, bool autoPlay = false}) =>
              player ??= FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              ),
        ),
      );

      t.view.physicalSize = const Size(390, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      await t.pumpWidget(host('aaaaaaaaaaa'));
      await t.pump();

      final plSave = find.byKey(const Key('video-playlist-save'));
      final vidSave = find.byKey(const Key('video-save'));
      expect(plSave, findsOneWidget);
      expect(
        find.descendant(
          of: plSave,
          matching: find.text(VideoWording.savePlaylist),
        ),
        findsOneWidget,
      );
      expect(t.widget<Pressable>(plSave).selected, isFalse);

      // Save the playlist.
      await t.tap(plSave);
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: plSave,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );
      expect(t.widget<Pressable>(plSave).selected, isTrue);
      expect(
        t.widget<Text>(find.byKey(const Key('video-save-status'))).data,
        VideoWording.saved,
      );
      expect(
        VideoShelf(store).read().any(
          (i) =>
              i.kind == SavedKind.playlist &&
              i.id == _buenaGenteYouTubePlaylistId,
        ),
        isTrue,
      );

      // Save video aaaaaaaaaaa.
      await t.tap(vidSave);
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: vidSave,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );
      expect(
        VideoShelf(store)
            .read()
            .any((i) => i.kind == SavedKind.video && i.id == 'aaaaaaaaaaa'),
        isTrue,
      );

      // Switch to video bbbbbbbbbbb via didUpdateWidget: video save flips back
      // to Save, playlist save stays Saved, feedback clears.
      await t.pumpWidget(host('bbbbbbbbbbb'));
      await t.pump();
      expect(
        find.descendant(of: vidSave, matching: find.text(VideoWording.save)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: plSave,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('video-save-status')), findsNothing);

      // Switching back to aaaaaaaaaaa restores Saved state on video-save.
      await t.pumpWidget(host('aaaaaaaaaaa'));
      await t.pump();
      expect(
        find.descendant(
          of: vidSave,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );

      // Verify VideosScreen displays known titles for both saved items.
      await close(t);
      await t.pumpWidget(
        MaterialApp(
          home: VideosScreen(services: services, playlists: [playlist]),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(
            const Key('videos-saved-playlist-$_buenaGenteYouTubePlaylistId'),
          ),
          matching: find.text('Course'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('videos-saved-video-aaaaaaaaaaa')),
          matching: find.text('One'),
        ),
        findsOneWidget,
      );

      // Reopen playlist and remove saved playlist & video.
      await t.pumpWidget(host('aaaaaaaaaaa'));
      await t.pump();
      await t.tap(plSave);
      await t.pumpAndSettle();
      expect(
        t.widget<Text>(find.byKey(const Key('video-save-status'))).data,
        VideoWording.removed,
      );
      expect(
        find.descendant(
          of: plSave,
          matching: find.text(VideoWording.savePlaylist),
        ),
        findsOneWidget,
      );
      await t.tap(vidSave);
      await t.pumpAndSettle();
      expect(
        t.widget<Text>(find.byKey(const Key('video-save-status'))).data,
        VideoWording.removed,
      );
      expect(VideoShelf(store).read(), isEmpty);
      await close(t);
    },
  );
}
