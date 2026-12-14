import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

void main() {
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeNavigator nav;
  late FakeKeyValueStore store;
  late Services s;
  FakePlayer? player;

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock);
    nav = FakeNavigator();
    store = FakeKeyValueStore();
    s = fakeServices(
      clock: clock,
      progress: progress,
      nav: nav,
      storage: (space) =>
          space == videoStorageSpace ? store : FakeKeyValueStore(),
    );
    player = null;
  });

  Future<FakePlayer> open(
    WidgetTester t, {
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: VideoScreen(
          services: s,
          videoId: 'dQw4w9WgXcQ',
          player: (id, {required captionLanguage, bool autoPlay = false}) =>
              player = FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              ),
        ),
      ),
    );
    return player!;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
  }

  const playing = VideoPlayback(state: VideoPlayState.playing);
  const paused = VideoPlayback(state: VideoPlayState.paused);

  testWidgets(
    'the player gets the video, at least 200 by 200, nothing over it',
    (t) async {
      final p = await open(t);
      expect(p.videoId, 'dQw4w9WgXcQ');
      final box = t.getSize(find.byKey(const Key('video-player')));
      expect(box.width, greaterThanOrEqualTo(200));
      expect(box.height, greaterThanOrEqualTo(200));
      // Nothing else is drawn inside the player's box.
      expect(
        find.descendant(
          of: find.byKey(const Key('video-player')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      await close(t);
    },
  );

  testWidgets('on a narrow phone the player is still 200 high', (t) async {
    await open(t, size: const Size(320, 640));
    final box = t.getSize(find.byKey(const Key('video-player')));
    expect(box.width, 320);
    expect(box.height, 200);
    expect(player!.lastAspectRatio, closeTo(320 / 200, 1e-9));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a short screen scrolls instead of overflowing', (t) async {
    await open(t, size: const Size(844, 390));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('subtitles: a preference for the course language, no limit', (
    t,
  ) async {
    final p = await open(t);
    expect(p.captionLanguage, s.course.language.code);
    await close(t);
  });

  testWidgets('back goes back', (t) async {
    await open(t);
    await t.tap(find.byKey(const Key('video-back')));
    expect(nav.backs, 1);
    await close(t);
  });

  testWidgets(
    'portrait VideoScreen omits duplicate play and playlist-save controls and keeps 4 learning buttons',
    (t) async {
      await open(t);
      expect(find.byKey(const Key('video-play')), findsNothing);
      expect(find.byKey(const Key('video-playlist-save')), findsNothing);
      expect(find.byKey(const Key('video-back5')), findsOneWidget);
      expect(find.byKey(const Key('video-speed')), findsOneWidget);
      expect(find.byKey(const Key('video-loop')), findsOneWidget);
      expect(find.byKey(const Key('video-save')), findsOneWidget);
      await close(t);
    },
  );

  testWidgets('5 s back seeks five seconds back, never before the start', (
    t,
  ) async {
    final p = await open(t);
    p.at = 42;
    await t.tap(find.byKey(const Key('video-back5')));
    await t.pump();
    p.at = 3;
    await t.tap(find.byKey(const Key('video-back5')));
    await t.pump();
    expect(p.commands, ['seek 37.0', 'seek 0.0']);
    await close(t);
  });

  testWidgets('speed steps 1, 1.25, 0.75, 1', (t) async {
    final p = await open(t);
    expect(find.text('1×'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const Key('video-speed')));
      await t.pump();
    }
    expect(p.commands, ['rate 1.25', 'rate 0.75', 'rate 1.0']);
    expect(find.text('1×'), findsOneWidget);
    // A speed chosen in YouTube's own menu shows too.
    p.report(const VideoPlayback(state: VideoPlayState.playing, rate: 0.75));
    await t.pump();
    expect(find.text('0.75×'), findsOneWidget);
    await close(t);
  });

  testWidgets('loop: when on, the end starts the video again', (t) async {
    final p = await open(t);
    p.report(const VideoPlayback(state: VideoPlayState.ended));
    await t.pump();
    expect(p.commands, isEmpty);

    await t.tap(find.byKey(const Key('video-loop')));
    await t.pump();
    p.report(playing);
    p.report(const VideoPlayback(state: VideoPlayState.ended));
    await t.pump();
    expect(p.commands, ['seek 0.0', 'play']);
    await close(t);
  });

  testWidgets('minutes played count as listening; paused time does not', (
    t,
  ) async {
    final p = await open(t);
    final before = progress.minutes;
    p.report(playing);
    clock.advance(const Duration(seconds: 90));
    p.report(paused);
    expect(progress.streak, 0);
    clock.advance(const Duration(minutes: 10));
    p.report(const VideoPlayback(state: VideoPlayState.buffering));
    clock.advance(const Duration(minutes: 1));
    expect(progress.minutes - before, closeTo(1.5, 1e-9));
    await t.pump();
    expect(find.text('Counts as listening'), findsNothing);
    expect(find.byKey(const Key('video-minutes')), findsNothing);
    await close(t);
    expect(progress.minutes - before, closeTo(1.5, 1e-9));
    expect(progress.streak, 0);
  });

  testWidgets('leaving the screen while playing counts the minutes so far', (
    t,
  ) async {
    final p = await open(t);
    final before = progress.minutes;
    p.report(playing);
    clock.advance(const Duration(seconds: 30));
    await close(t);
    expect(progress.minutes - before, closeTo(0.5, 1e-9));
    expect(progress.streak, 0);
    expect(p.closed, isTrue);
  });

  testWidgets(
    'watching adds learning minutes (even 1 second) and never marks a streak day',
    (t) async {
      expect(progress.streak, 0);
      final p = await open(t);
      p.report(playing);
      clock.advance(const Duration(seconds: 1));
      p.report(paused);

      expect(progress.minutes, closeTo(1 / 60, 1e-9));
      expect(
        progress.minutesOn(DateTime.fromMillisecondsSinceEpoch(clock.nowMs())),
        closeTo(1 / 60, 1e-9),
      );
      expect(progress.streak, 0);

      p.report(playing);
      clock.advance(const Duration(seconds: 15));
      await t.pump(const Duration(seconds: 15));
      clock.advance(const Duration(seconds: 5));
      await close(t);

      expect(progress.minutes, closeTo(21 / 60, 1e-9));
      expect(
        progress.minutesOn(DateTime.fromMillisecondsSinceEpoch(clock.nowMs())),
        closeTo(21 / 60, 1e-9),
      );
      expect(progress.streak, 0);
    },
  );

  testWidgets('words are not counted', (t) async {
    final p = await open(t);
    final words = progress.words.length;
    p.report(playing);
    clock.advance(const Duration(minutes: 2));
    await close(t);
    expect(progress.words.length, words);
  });

  testWidgets('shows the length and title YouTube gives', (t) async {
    final p = await open(t);
    p.report(
      const VideoPlayback(
        state: VideoPlayState.paused,
        title: 'La receta de mi abuela',
        author: 'Cocina',
        duration: Duration(minutes: 8, seconds: 30),
      ),
    );
    await t.pump();
    expect(find.text('La receta de mi abuela'), findsOneWidget);
    expect(
      find.text('Cocina · 9 min · ${VideoWording.onYouTube}'),
      findsOneWidget,
    );
    expect(find.text('Counts as listening'), findsNothing);
    expect(find.byKey(const Key('video-minutes')), findsNothing);
    await close(t);
  });

  testWidgets(
    'Save button toggles video saved state, storage, and live status',
    (t) async {
      await open(t);
      final saveButton = find.byKey(const Key('video-save'));
      expect(saveButton, findsOneWidget);
      expect(
        find.descendant(of: saveButton, matching: find.text(VideoWording.save)),
        findsOneWidget,
      );
      expect(
        t
            .widget<Pressable>(
              find.descendant(of: saveButton, matching: find.byType(Pressable)),
            )
            .selected,
        isFalse,
      );
      expect(find.byKey(const Key('video-save-status')), findsNothing);
      expect(find.byKey(const Key('video-playlist-save')), findsNothing);

      await t.tap(saveButton);
      await t.pumpAndSettle();

      expect(
        find.descendant(
          of: saveButton,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<Pressable>(
              find.descendant(of: saveButton, matching: find.byType(Pressable)),
            )
            .selected,
        isTrue,
      );
      final savedItems = VideoShelf(store).read();
      expect(savedItems, hasLength(1));
      expect(savedItems.single.kind, SavedKind.video);
      expect(savedItems.single.id, 'dQw4w9WgXcQ');
      final statusFinder = find.byKey(const Key('video-save-status'));
      expect(statusFinder, findsOneWidget);
      expect(t.widget<Text>(statusFinder).data, VideoWording.saved);
      expect(
        t.getSemantics(statusFinder),
        matchesSemantics(label: VideoWording.saved, isLiveRegion: true),
      );

      // Reopening a saved video starts in Saved state.
      await close(t);
      await open(t);
      expect(
        find.descendant(
          of: saveButton,
          matching: find.text(VideoWording.savedLabel),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<Pressable>(
              find.descendant(of: saveButton, matching: find.byType(Pressable)),
            )
            .selected,
        isTrue,
      );

      // Tapping again removes it.
      await t.tap(saveButton);
      await t.pumpAndSettle();
      expect(
        find.descendant(of: saveButton, matching: find.text(VideoWording.save)),
        findsOneWidget,
      );
      expect(
        t
            .widget<Pressable>(
              find.descendant(of: saveButton, matching: find.byType(Pressable)),
            )
            .selected,
        isFalse,
      );
      expect(VideoShelf(store).read(), isEmpty);
      expect(t.widget<Text>(statusFinder).data, VideoWording.removed);
      expect(
        t.getSemantics(statusFinder),
        matchesSemantics(label: VideoWording.removed, isLiveRegion: true),
      );

      await close(t);
    },
  );

  testWidgets(
    '4 control buttons do not overflow at 320x640 or 320x568 with 2x text',
    (t) async {
      await open(t, size: const Size(320, 640));
      expect(find.byKey(const Key('video-play')), findsNothing);
      expect(find.byKey(const Key('video-back5')), findsOneWidget);
      expect(find.byKey(const Key('video-speed')), findsOneWidget);
      expect(find.byKey(const Key('video-loop')), findsOneWidget);
      expect(find.byKey(const Key('video-save')), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);

      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, size: const Size(320, 568));
      expect(find.byKey(const Key('video-play')), findsNothing);
      expect(find.byKey(const Key('video-back5')), findsOneWidget);
      expect(find.byKey(const Key('video-speed')), findsOneWidget);
      expect(find.byKey(const Key('video-loop')), findsOneWidget);
      expect(find.byKey(const Key('video-save')), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    },
  );

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets(
      'playlist video fits player, 4 controls, and Previous/Next inside ${size.width.toInt()}x${size.height.toInt()}',
      (t) async {
        final buenaGente = playlistById('spanish-playground-buena-gente')!;
        final first = buenaGente.items.first;
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: first.videoId,
              playlistId: buenaGente.youTubePlaylistId,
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

        expect(find.byKey(const Key('video-play')), findsNothing);
        expect(find.byKey(const Key('video-playlist-save')), findsNothing);
        expect(find.byKey(const Key('video-save')), findsOneWidget);

        final playerRect = t.getRect(find.byKey(const Key('video-player')));
        expect(playerRect.width, greaterThanOrEqualTo(200));
        expect(playerRect.height, greaterThanOrEqualTo(200));
        expect(playerRect.width / playerRect.height, closeTo(16 / 9, 0.02));
        expect(
          find.descendant(
            of: find.byKey(const Key('video-player')),
            matching: find.byType(Text),
          ),
          findsNothing,
        );

        final prevRect = t.getRect(find.byKey(const Key('video-prev')));
        final nextRect = t.getRect(find.byKey(const Key('video-next')));
        for (final rect in [prevRect, nextRect]) {
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
        }

        if (size == const Size(1280, 800)) {
          final toggleRect = t.getRect(
            find.byKey(const Key('video-queue-toggle')),
          );
          expect(toggleRect.top, greaterThanOrEqualTo(0));
          expect(toggleRect.bottom, lessThanOrEqualTo(size.height));
        }

        expect(t.takeException(), isNull);
        await close(t);
      },
    );
  }
}
