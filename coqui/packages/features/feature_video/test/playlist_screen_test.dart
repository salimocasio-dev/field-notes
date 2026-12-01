import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

Playlist _list({
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  bool empty = false,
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
  items: empty
      ? const []
      : const [
          VideoItem(videoId: 'aaaaaaaaaaa', title: 'One', minutes: 3),
          VideoItem(videoId: 'bbbbbbbbbbb', title: 'Two', minutes: 4),
          VideoItem(videoId: 'ccccccccccc', title: 'Three', minutes: 5),
        ],
);

void main() {
  late Services s;
  FakePlayer? player;

  setUp(() {
    final clock = FakeClock();
    s = fakeServices(
      clock: clock,
      progress: FakeProgressStore(clock: clock),
      nav: FakeNavigator(),
    );
    player = null;
  });

  Future<void> open(
    WidgetTester t, {
    String videoId = 'aaaaaaaaaaa',
    String? playlistId = 'pl',
    Playlist? list,
    bool enablePending = true,
  }) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: VideoScreen(
          services: s,
          videoId: videoId,
          playlistId: playlistId,
          playlists: [list ?? _list()],
          enablePending: enablePending,
          player: (id, {required captionLanguage}) =>
              player = FakePlayer(id, captionLanguage: captionLanguage),
        ),
      ),
    );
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

  testWidgets('next and previous cue the neighbours in the same player', (
    t,
  ) async {
    await open(t, videoId: 'bbbbbbbbbbb');
    expect(find.byKey(const Key('video-queue')), findsOneWidget);
    await t.tap(find.byKey(const Key('video-next')));
    await t.pump();
    expect(player!.commands, contains('load ccccccccccc'));
    await t.tap(find.byKey(const Key('video-prev')));
    await t.pump();
    expect(player!.commands, contains('load bbbbbbbbbbb'));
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

  testWidgets('the queue collapses and a row jumps to its video', (t) async {
    await open(t);
    expect(find.byKey(const Key('video-queue-item-2')), findsOneWidget);
    await t.tap(find.byKey(const Key('video-queue-item-2')));
    await t.pump();
    expect(player!.commands, contains('load ccccccccccc'));
    await t.tap(find.byKey(const Key('video-queue-toggle')));
    await t.pump();
    expect(find.byKey(const Key('video-queue-item-2')), findsNothing);
    await close(t);
  });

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
}
