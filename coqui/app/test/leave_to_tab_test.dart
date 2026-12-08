// #462 (#451, #452): going to a tab from a screen that is not a tab ends on that tab, whatever history is behind
// the screen. Driven on the web path: the navigator's `historyBack` is a browser-like history ([FakeBrowserHistory])
// that answers with the address behind.
import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/browser_history.dart';
import 'support/harness.dart';

void main() {
  Future<(TestApp, FakeBrowserHistory)> openWeb(
    WidgetTester tester, {
    String? stored,
  }) async {
    final app = TestApp(tester);
    final history = FakeBrowserHistory(tester);
    app.historyBack = history.back;
    await app.open(stored: stored);
    return (app, history);
  }

  ShellNavigator navOf(TestApp app) => app.services.nav as ShellNavigator;

  // lets the browser's answer, the shell's move and the guard's time go by
  Future<void> land(TestApp app) async {
    await app.settle(rounds: 10);
    await app.advance(1000);
    await app.settle(rounds: 5);
  }

  void expectOnTab(TestApp app, FakeBrowserHistory history, String tab) {
    expect(navOf(app).current, TabRoute(tab));
    expect(app.tabBarShown, isTrue);
    expect(app.selectedTab, tab);
    expect(findShellTab(tab).hitTestable(), findsOneWidget);
    expect(history.shown, '/tab/$tab');
  }

  // "To the map" sends `TabRoute('map')`, which is home
  void expectHome(TestApp app, FakeBrowserHistory history) {
    expect(navOf(app).current, homeRoute);
    expect(app.townShown, isTrue);
    expect(history.shown, townPath);
  }

  group('level check: "To the map" opens the Town (#451)', () {
    testWidgets('started from the first-run welcome, Plans behind it', (
      tester,
    ) async {
      final (app, history) = await openWeb(tester);
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-next-button')));
      await app.tap(find.byKey(const Key('welcome-some-button')));
      await app.settle(rounds: 10);
      expect(findShellRoute(const LevelCheckRoute()), findsOneWidget);
      expect(history.shown, '/nivel');

      history.rewriteBehind(['/town', '/planes']);
      // the level check's "To the map" (`_toMap`)
      app.services.nav.go(const TabRoute('map'));
      await land(app);

      expect(history.backs, 1);
      expect(findShellRoute(const PlansRoute()), findsNothing);
      expectHome(app, history);
    });

    testWidgets('started from the Yo tab, Plans behind it', (tester) async {
      final (app, history) = await openWeb(tester, stored: seed('curso'));
      await app.openTab('me');
      final levelCheck = find.byKey(const Key('yo-level-check'));
      await tester.ensureVisible(levelCheck);
      await app.tap(levelCheck);
      await app.settle(rounds: 10);
      expect(findShellRoute(const LevelCheckRoute()), findsOneWidget);
      expect(history.stack, ['/tab/me', '/nivel']);

      history.rewriteBehind(['/tab/me', '/planes']);
      app.services.nav.go(const TabRoute('map'));
      await land(app);

      expect(findShellRoute(const PlansRoute()), findsNothing);
      expectHome(app, history);
    });

    testWidgets('started from the Yo tab, the history as the app made it', (
      tester,
    ) async {
      final (app, history) = await openWeb(tester, stored: seed('curso'));
      await app.openTab('me');
      await app.go(const LevelCheckRoute());
      app.services.nav.go(const TabRoute('map'));
      await land(app);
      expectHome(app, history);
      expect(history.stack, ['/town']);
    });

    testWidgets('opened by its address, nothing behind it', (tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await app.open(stored: seed('curso'), location: '/nivel');
      expect(findShellRoute(const LevelCheckRoute()), findsOneWidget);
      app.services.nav.go(const TabRoute('map'));
      await land(app);
      expectHome(app, history);
    });
  });

  group('any other screen behind (#462)', () {
    for (final behind in ['/libro/la-lluvia', '/repaso', '/tab/words']) {
      testWidgets('a book left for the Palabras tab, $behind behind it', (
        tester,
      ) async {
        final (app, history) = await openWeb(tester, stored: seed('curso'));
        await app.go(const BookRoute('la-familia'));
        history.rewriteBehind(['/town', behind]);
        app.services.nav.go(const TabRoute('words'));
        await land(app);
        expectOnTab(app, history, 'words');
      });
    }

    testWidgets(
      'a lesson opened from the Videos page, left for the Town: Videos page then tab',
      (tester) async {
        final (app, history) = await openWeb(tester, stored: seed('curso'));
        await app.go(const VideosRoute());
        await app.go(const BookRoute('la-familia'));
        expect(history.stack, ['/tab/me', '/videos', '/libro/la-familia']);
        app.services.nav.go(const TabRoute('map'));
        await land(app);
        expect(history.backs, 2);
        expectHome(app, history);
        expect(history.stack, ['/town']);
      },
    );
  });

  group('kept', () {
    testWidgets('the lesson X returns to the tab that opened it, on the web', (
      tester,
    ) async {
      final (app, history) = await openWeb(tester, stored: seed('curso'));
      await app.openTab('words');
      expect(history.stack, ['/tab/words']);
      await app.go(const ReviewRoute());
      expect(history.stack, ['/tab/words', '/repaso']);
      app.services.nav.back();
      await land(app);
      expectOnTab(app, history, 'words');
      expect(history.stack, ['/tab/words']);
    });

    testWidgets(
      'the X of a lesson opened from the Videos page returns to the Videos page',
      (tester) async {
        final (app, history) = await openWeb(tester, stored: seed('curso'));
        await app.go(const VideosRoute());
        await app.go(const BookRoute('la-familia'));
        app.services.nav.back();
        await land(app);
        expect(navOf(app).current, const VideosRoute());
        expect(findShellRoute(const VideosRoute()), findsOneWidget);
        expect(history.stack, ['/tab/me', '/videos']);
      },
    );

    testWidgets('switching tabs adds no history step', (tester) async {
      final (app, history) = await openWeb(tester, stored: seed('curso'));
      await app.openTab('words');
      await app.openTab('me');
      await app.openTab('map');
      expect(history.stack, ['/town']);
      expect(history.backs, 0);
    });
  });
}
