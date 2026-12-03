// The Videos page (`#/videos`) is a step above the tab that opened it, and a video opened from it a step above it:
// back from the video returns to the Videos page, and back again to the tab. [ShellNavigator] is driven on the web path
// (its `historyBack` is a browser-like history, [FakeBrowserHistory]) and on the phone path (no browser history).
//
// The real video screen builds YouTube's player (a webview), which no widget test can build, so the navigator moves a
// router made as the app makes its own (the same address patterns, one page whose screen calls `arrive`, and a
// `PopScope` that turns the system back on a screen into `back()`, as the shell's does).
import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/browser_history.dart';

// the id the video module's own tests use
const _video = VideoRoute('dQw4w9WgXcQ');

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
}) async {
  final nav = ShellNavigator(historyBack: history?.back)
    ..answers = (r) => r is VideosRoute || r is VideoRoute || r is StoryRoute;
  addTearDown(nav.dispose);
  final router = GoRouter(
    initialLocation: '/tab/library',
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

// lets the browser's answer, the navigator's move and the guard's time go by
Future<void> _land(WidgetTester tester) async {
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

Future<ShellNavigator> _videoFromVideosPage(
  WidgetTester tester, {
  FakeBrowserHistory? history,
}) async {
  final nav = await _open(tester, history: history);
  await _go(tester, nav, const VideosRoute());
  await _go(tester, nav, _video);
  _expectShown(nav, _video);
  return nav;
}

void main() {
  group('web: back from a video opened on the Videos page', () {
    testWidgets('the screen\'s X returns to the Videos page, then the tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromVideosPage(tester, history: history);
      expect(history.stack, ['/tab/library', '/videos', '/video/dQw4w9WgXcQ']);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());
      expect(history.backs, 1);
      expect(history.stack, ['/tab/library', '/videos']);

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.backs, 2);
      expect(history.stack, ['/tab/library']);
    });

    testWidgets(
      'the browser\'s back returns to the Videos page, then the tab',
      (tester) async {
        final history = FakeBrowserHistory(tester);
        final nav = await _videoFromVideosPage(tester, history: history);

        history.back();
        await _land(tester);
        _expectShown(nav, const VideosRoute());
        expect(history.shown, '/videos');

        history.back();
        await _land(tester);
        _expectShown(nav, const TabRoute('library'));
        expect(history.shown, '/tab/library');
      },
    );

    testWidgets('a tab asked for from the video lands on that tab (#462)', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromVideosPage(tester, history: history);

      nav.go(const TabRoute('words'));
      await _land(tester);
      _expectShown(nav, const TabRoute('words'));
      expect(history.shown, '/tab/words');
    });

    testWidgets('the old map asked for from the video is the Town', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _videoFromVideosPage(tester, history: history);

      nav.go(const TabRoute('map'));
      await _land(tester);
      _expectShown(nav, homeRoute);
      expect(history.shown, townPath);
    });

    testWidgets('a video opened from a tab returns to that tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(tester, history: history);
      await _go(tester, nav, _video);
      expect(history.stack, ['/tab/library', '/video/dQw4w9WgXcQ']);

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.stack, ['/tab/library']);
    });

    testWidgets('a story opened from a tab still returns to that tab', (
      tester,
    ) async {
      final history = FakeBrowserHistory(tester);
      final nav = await _open(tester, history: history);
      await _go(tester, nav, const StoryRoute('la-lluvia'));

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
      expect(history.stack, ['/tab/library']);
    });
  });

  group('phone: back from a video opened on the Videos page', () {
    testWidgets('the screen\'s X returns to the Videos page, then the tab', (
      tester,
    ) async {
      final nav = await _videoFromVideosPage(tester);

      nav.back();
      await _land(tester);
      _expectShown(nav, const VideosRoute());

      nav.back();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
    });

    testWidgets('the system back returns to the Videos page, then the tab', (
      tester,
    ) async {
      final nav = await _videoFromVideosPage(tester);

      await tester.binding.handlePopRoute();
      await _land(tester);
      _expectShown(nav, const VideosRoute());

      await tester.binding.handlePopRoute();
      await _land(tester);
      _expectShown(nav, const TabRoute('library'));
    });
  });
}
