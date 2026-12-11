// A playlist (`#/playlist/<id>`) opened from the Videos page is a step above it, and a video opened from the playlist a
// step above that: back steps Video -> Playlist -> Videos -> the tab. [ShellNavigator] is driven on the web path (its
// `historyBack` is a browser-like history, [FakeBrowserHistory]) and on the phone path (no browser history).
//
// The router is made as `videos_back_test.dart` makes it (the same address patterns, one page whose screen calls
// `arrive`, and a `PopScope` that turns the system back on a screen into `back()`, as the shell's does).
import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/browser_history.dart';

const _playlistId = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';
const _videoId = 'dQw4w9WgXcQ';
const _playlist = PlaylistRoute(_playlistId);
const _video = VideoRoute(_videoId, playlistId: _playlistId);

const _videosAt = '/videos';
const _playlistAt = '/playlist/$_playlistId';
const _videoAt = '/video/$_videoId?list=$_playlistId';

bool _answersAll(AppRoute r) =>
    r is VideosRoute ||
    r is PlaylistRoute ||
    r is VideoRoute ||
    r is StoryRoute;

class _Screen extends StatefulWidget {
  const _Screen({required this.nav, required this.route});
  final ShellNavigator nav;
  final AppRoute route;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  late AppRoute _shown = widget.nav.arrive(widget.route);

  @override
  void didUpdateWidget(_Screen old) {
    super.didUpdateWidget(old);
    if (widget.route != old.route) _shown = widget.nav.arrive(widget.route);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _shown is TabRoute,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.nav.back();
    },
    child: Text('at:${addressOf(_shown)}'),
  );
}

Future<ShellNavigator> _open(
  WidgetTester tester, {
  FakeBrowserHistory? history,
  String initialLocation = '/tab/library',
  bool Function(AppRoute route) answers = _answersAll,
}) async {
  final nav = ShellNavigator(historyBack: history?.back)..answers = answers;
  addTearDown(nav.dispose);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      for (final p in addressPatterns)
        GoRoute(
          path: p,
          pageBuilder: (_, state) => NoTransitionPage(
            key: const ValueKey('coqui'),
            child: _Screen(nav: nav, route: routeOf(state.uri)!),
          ),
        ),
    ],
  );
  addTearDown(router.dispose);
  nav.router = router;
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return nav;
}

// lets the browser's answers, the navigator's moves and the guard's time go by. A frame is drawn after each answer, as
// in a browser: a way back of several steps would else have its guard run out in the one long pump, between an answer
// and its frame.
Future<void> _land(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<void> _go(WidgetTester tester, ShellNavigator nav, AppRoute r) async {
  nav.go(r);
  await tester.pumpAndSettle();
  expect(nav.current, r);
}

void _expectShown(ShellNavigator nav, AppRoute route) {
  expect(nav.current, route);
  expect(find.text('at:${addressOf(route)}'), findsOneWidget);
}

// the library tab -> the Videos page -> a playlist -> one of its videos
Future<ShellNavigator> _videoFromPlaylist(
  WidgetTester tester, {
  FakeBrowserHistory? history,
}) async {
  final nav = await _open(tester, history: history);
  await _go(tester, nav, const VideosRoute());
  await _go(tester, nav, _playlist);
  await _go(tester, nav, _video);
  _expectShown(nav, _video);
  expect(nav.hubs, const [VideosRoute(), _playlist]);
  return nav;
}

void main() {
  group('web: a playlist between the Videos page and a video', () {
    testWidgets('the screen\'s X steps to the playlist, Videos, the tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromPlaylist(tester, history: history);
      expect(history.stack, ['/tab/library', _videosAt, _playlistAt, _videoAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, _playlist);
      expect(nav.hubs, const [VideosRoute()]);
      expect(history.backs, 1);
      expect(history.stack, ['/tab/library', _videosAt, _playlistAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(nav.hubs, isEmpty);
      expect(history.backs, 2);
      expect(history.stack, ['/tab/library', _videosAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.backs, 3);
      expect(history.stack, ['/tab/library']);
    });

    testWidgets('the browser\'s back steps to the playlist, Videos, the tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromPlaylist(tester, history: history);

      history.back();
      await _land(tester);
      _expectShown(nav, _playlist);
      expect(history.shown, _playlistAt);
      expect(nav.hubs, const [VideosRoute()]);

      history.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(history.shown, _videosAt);
      expect(nav.hubs, isEmpty);

      history.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.shown, '/tab/library');
    });

    testWidgets('the old map asked for from the video is the Town', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(
        tester,
        history: history,
        initialLocation: townPath,
      );
      await _go(tester, nav, const TabRoute('words'));
      await _go(tester, nav, const VideosRoute());
      await _go(tester, nav, _playlist);
      await _go(tester, nav, _video);

      nav.go(const TabRoute('map'));
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(nav.hubs, isEmpty);
      expect(history.stack, [townPath]);
    });

    testWidgets('a tab asked for from the video lands on that tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromPlaylist(tester, history: history);

      nav.go(const TabRoute('words'));
      await _land(tester);
      _expectShown(nav, const TabRoute('words'));
      expect(nav.hubs, isEmpty);
      expect(history.shown, '/tab/words');
    });

    testWidgets('the Videos page asked for from the video is stepped back to', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromPlaylist(tester, history: history);

      nav.go(const VideosRoute());
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(nav.hubs, isEmpty);
      expect(history.stack, ['/tab/library', _videosAt]);
    });

    testWidgets('a playlist opened by its address: Videos, then home', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(
        tester,
        history: history,
        initialLocation: _playlistAt,
      );
      _expectShown(nav, _playlist);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(history.backs, 0);
      expect(history.stack, [_videosAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(history.backs, 0);
      expect(history.stack, [townPath]);
    });

    testWidgets('a video opened on a playlist opened by its address', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(
        tester,
        history: history,
        initialLocation: _playlistAt,
      );
      await _go(tester, nav, _video);

      nav.back();
      await _land(tester);
      _expectShown(nav, _playlist);
      expect(history.stack, [_playlistAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(history.stack, [_videosAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(history.stack, [townPath]);
    });

    testWidgets('a playlist address no screen answers opens the Town', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(
        tester,
        history: history,
        initialLocation: _playlistAt,
        answers: (r) => r is! PlaylistRoute,
      );
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(nav.hubs, isEmpty);
      expect(history.stack, [townPath]);
    });

    testWidgets('a playlist video opened by its address goes back in place', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(
        tester,
        history: history,
        initialLocation: _videoAt,
      );
      _expectShown(nav, _video);

      nav.back();
      await _land(tester);
      _expectShown(nav, _playlist);
      expect(history.stack, [_playlistAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(history.stack, [_videosAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(history.stack, [townPath]);
      expect(history.backs, 0);
    });

    testWidgets('a playlist opened from a tab returns to that tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(tester, history: history);
      await _go(tester, nav, _playlist);
      expect(history.stack, ['/tab/library', _playlistAt]);

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.stack, ['/tab/library']);
    });
  });

  group('phone: a playlist between the Videos page and a video', () {
    testWidgets('the screen\'s X steps to the playlist, Videos, the tab', (
      tester,
    ) async {
      final nav = await _videoFromPlaylist(tester);

      nav.back();
      await _land(tester);
      _expectShown(nav, _playlist);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(nav.hubs, isEmpty);
    });

    testWidgets('the system back steps to the playlist, Videos, the tab', (
      tester,
    ) async {
      final nav = await _videoFromPlaylist(tester);

      await tester.binding.handlePopRoute();
      await _land(tester);
      _expectShown(nav, _playlist);

      await tester.binding.handlePopRoute();
      await _land(tester);
      _expectShown(nav, const VideosRoute());

      await tester.binding.handlePopRoute();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(nav.hubs, isEmpty);
    });
  });

  group('addresses', () {
    test('a playlist and a playlist video go there and back', () {
      expect(addressOf(_playlist), _playlistAt);
      expect(routeOf(Uri.parse(_playlistAt)), _playlist);
      expect(addressOf(_video), _videoAt);
      expect(routeOf(Uri.parse(_videoAt)), _video);
    });

    test('a short registry slug names a playlist', () {
      for (final id in ['abc', 'videoele-a1', 'a' * 12, 'a1-b2']) {
        final playlist = PlaylistRoute(id);
        final video = VideoRoute(_videoId, playlistId: id);
        expect(routeOf(Uri.parse('/playlist/$id')), playlist, reason: id);
        expect(
          routeOf(Uri.parse('/video/$_videoId?list=$id')),
          video,
          reason: id,
        );
        expect(routeOf(Uri.parse(addressOf(playlist))), playlist, reason: id);
        expect(routeOf(Uri.parse(addressOf(video))), video, reason: id);
      }
    });

    test('a YouTube playlist id names a playlist', () {
      for (final id in ['PLHWAe4rFdBzy_x9', 'UU${'A' * 22}']) {
        expect(isYouTubePlaylistId(id), isTrue, reason: id);
        final playlist = PlaylistRoute(id);
        final video = VideoRoute(_videoId, playlistId: id);
        expect(routeOf(Uri.parse('/playlist/$id')), playlist, reason: id);
        expect(
          routeOf(Uri.parse('/video/$_videoId?list=$id')),
          video,
          reason: id,
        );
        expect(routeOf(Uri.parse(addressOf(playlist))), playlist, reason: id);
        expect(routeOf(Uri.parse(addressOf(video))), video, reason: id);
      }
    });

    test('an invalid playlist id names no route', () {
      // neither a registry slug (`^[a-z0-9][a-z0-9-]*$`) nor a YouTube id
      // (13 to 64 letters, digits, `-` or `_`)
      final invalid = [
        ' ',
        'PLshort',
        '-lead',
        'under_sc',
        'A' * 65,
        'bad id with spaces',
        'PLHWAe4rFdBzy!',
      ];
      for (final id in invalid) {
        expect(isYouTubePlaylistId(id), isFalse, reason: '"$id"');
        final encoded = Uri.encodeComponent(id);
        expect(
          routeOf(Uri.parse('/playlist/$encoded')),
          isNull,
          reason: '"$id"',
        );
        expect(
          routeOf(Uri.parse('/video/$_videoId?list=$encoded')),
          isNull,
          reason: '"$id"',
        );
      }
      expect(routeOf(Uri.parse('/playlist/')), isNull);
      expect(routeOf(Uri.parse('/video/$_videoId?list=')), isNull);
    });

    test('an extra segment or a second list names no route', () {
      expect(routeOf(Uri.parse('$_playlistAt/extra')), isNull);
      expect(routeOf(Uri.parse('$_videoAt&list=$_playlistId')), isNull);
    });
  });
}
