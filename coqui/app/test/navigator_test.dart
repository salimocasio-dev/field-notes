// [ShellNavigator]'s history rules with the Town as home, on a router made as the app makes its own, where the
// app's own tests do not reach: the longest way home, an address asked about twice, a touch while the browser's back
// is on its way, a phone build.
import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/browser_history.dart';

const _video = VideoRoute('dQw4w9WgXcQ');
const _words = TabRoute('words');
const _me = TabRoute('me');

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
  Widget build(BuildContext context) => Text('at:${addressOf(_shown)}');
}

Future<(ShellNavigator, GoRouter)> _open(
  WidgetTester tester, {
  FakeBrowserHistory? history,
  String at = townPath,
}) async {
  final nav = ShellNavigator(historyBack: history?.back);
  addTearDown(nav.dispose);
  final router = GoRouter(
    initialLocation: at,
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
  return (nav, router);
}

// Short steps, so that each answer of the browser comes before the navigator gives up on it; then past that time.
Future<void> _land(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<void> _go(WidgetTester tester, ShellNavigator nav, AppRoute r) async {
  nav.go(r);
  await _land(tester);
}

void main() {
  test('home has the Town\'s address, and /tab/town names nothing', () {
    expect(addressOf(homeRoute), '/town');
    expect(routeOf(Uri.parse('/town')), homeRoute);
    expect(routeOf(Uri.parse('/town?pack=fr')), homeRoute);
    expect(routeOf(Uri.parse('/tab/town')), isNull);
    expect(routeOf(Uri.parse('/town/x')), isNull);
    expect(addressPatterns.first, townPath);
  });

  testWidgets('a video over the Videos page over a tab: three steps to home', (
    tester,
  ) async {
    final history = FakeBrowserHistory(tester);
    final (nav, _) = await _open(tester, history: history);
    await _go(tester, nav, _words);
    await _go(tester, nav, const VideosRoute());
    await _go(tester, nav, _video);
    expect(history.stack, [
      '/town',
      '/tab/words',
      '/videos',
      '/video/dQw4w9WgXcQ',
    ]);

    await _go(tester, nav, const TabRoute('map'));
    expect(nav.current, homeRoute);
    expect(history.backs, 3);
    expect(history.stack, ['/town']);
  });

  testWidgets('back at home does nothing; back from a tab is home', (
    tester,
  ) async {
    final history = FakeBrowserHistory(tester);
    final (nav, _) = await _open(tester, history: history);
    nav.back();
    await _land(tester);
    expect(nav.current, homeRoute);
    expect(history.backs, 0);

    await _go(tester, nav, _words);
    await _go(tester, nav, _me);
    expect(history.stack, ['/town', '/tab/me']);
    nav.back();
    await _land(tester);
    expect(nav.current, homeRoute);
    expect(history.stack, ['/town']);
  });

  testWidgets('a tab opened by its address takes home\'s place going home', (
    tester,
  ) async {
    final history = FakeBrowserHistory(tester);
    final (nav, _) = await _open(tester, history: history, at: '/tab/words');
    nav.back();
    await _land(tester);
    expect(nav.current, homeRoute);
    expect(history.backs, 0);
    expect(history.stack, ['/town']);
  });

  testWidgets(
    'a tab touched while the way home is in flight is where it ends',
    (tester) async {
      final history = FakeBrowserHistory(tester);
      final (nav, _) = await _open(tester, history: history);
      await _go(tester, nav, _words);
      nav.go(homeRoute);
      nav.go(_me);
      await _land(tester);
      expect(nav.current, _me);
      expect(history.stack, ['/town', '/tab/me']);
      expect(find.text('at:/tab/me'), findsOneWidget);
    },
  );

  testWidgets(
    'until the services are made every lesson is accepted; asked again, one no module answers shows its origin',
    (tester) async {
      final history = FakeBrowserHistory(tester);
      final (nav, _) = await _open(tester, history: history);
      const lesson = StoryRoute('no-such-story');
      await _go(tester, nav, lesson);
      expect(nav.current, lesson);

      // the same address again, still answered: nothing moves
      expect(nav.arrive(lesson), lesson);

      nav.answers = (_) => false;
      // the shell asks from a frame, which what it does next waits for
      tester.binding.scheduleFrame();
      expect(nav.arrive(lesson), homeRoute);
      await _land(tester);
      expect(nav.current, homeRoute);
      expect(find.text('at:/town'), findsOneWidget);
      // a tab is never asked about
      await _go(tester, nav, _words);
      expect(nav.arrive(_words), _words);
    },
  );

  testWidgets('an address asked about twice leaves a lesson once', (
    tester,
  ) async {
    final history = FakeBrowserHistory(tester);
    final (nav, _) = await _open(tester, history: history);
    await _go(tester, nav, _words);
    await _go(tester, nav, const PlaceRoute('casa'));
    await _go(tester, nav, const StoryRoute('la-lluvia'));
    nav.back();
    await _land(tester);
    expect(nav.current, const PlaceRoute('casa'));
    expect(nav.arrive(const PlaceRoute('casa')), const PlaceRoute('casa'));
    expect(history.backs, 1);
    expect(history.stack, ['/town', '/tab/words', '/lugar/casa']);
  });

  testWidgets('a phone build: no history, the same places', (tester) async {
    final (nav, router) = await _open(tester);
    String shown() => router.routeInformationProvider.value.uri.toString();
    await _go(tester, nav, _words);
    nav.back();
    await _land(tester);
    expect(shown(), '/town');

    await _go(tester, nav, const ReviewRoute());
    await _go(tester, nav, _words);
    expect(shown(), '/tab/words');
    await _go(tester, nav, const TabRoute('map'));
    expect(shown(), '/town');
  });
}
