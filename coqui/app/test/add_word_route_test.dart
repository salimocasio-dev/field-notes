// #877: `#/agregar` (`AddWordRoute()`) opens the add-word sheet over the Words tab, which stays on screen behind it,
// wherever it was opened from (the Words tab, the Town, Repaso, or the address typed directly). Its close, its scrim
// and the phone's back return to the Words tab. Also driven on the web path (`FakeBrowserHistory`).
import 'package:app/src/navigator.dart';
import 'package:app/src/shell.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/browser_history.dart';
import 'support/harness.dart';

void main() {
  const add = AddWordRoute();
  const words = TabRoute('words');
  final sheet = find.byKey(const Key('add-word-sheet'));

  ShellNavigator navOf(TestApp app) => app.services.nav as ShellNavigator;

  void expectSheetOverWords(TestApp app) {
    expect(navOf(app).current, add);
    expect(findShellRoute(add), findsOneWidget);
    expect(sheet, findsOneWidget);
    expect(find.byKey(ShellKeys.tab('words')), findsOneWidget);
    expect(app.tabBarShown, isFalse);
  }

  void expectOnWords(TestApp app) {
    expect(navOf(app).current, words);
    expect(findShellRoute(add), findsNothing);
    expect(sheet, findsNothing);
    expect(app.tabBarShown, isTrue);
    expect(app.selectedTab, 'words');
    expect(findShellTab('words').hitTestable(), findsOneWidget);
  }

  Future<TestApp> openOnWords(WidgetTester tester) async {
    final app = TestApp(tester);
    await app.open(stored: seed('curso'), speechAvailable: false);
    await app.openTab('words');
    return app;
  }

  testWidgets('from the Words tab: the tab stays behind, back returns to it', (
    tester,
  ) async {
    final app = await openOnWords(tester);
    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expectSheetOverWords(app);

    app.services.nav.back();
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  testWidgets('from the Town: Palabras is behind it, back lands on Palabras', (
    tester,
  ) async {
    final app = TestApp(tester);
    await app.open(stored: seed('curso'), speechAvailable: false);
    await app.openTab('map');
    expect(app.townShown, isTrue);
    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expectSheetOverWords(app);

    app.services.nav.back();
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  testWidgets('from Repaso: back lands on Palabras', (tester) async {
    final app = await openOnWords(tester);
    await app.go(const ReviewRoute());
    expect(findShellRoute(const ReviewRoute()), findsOneWidget);
    // Repaso's "add" button
    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expectSheetOverWords(app);

    app.services.nav.back();
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  testWidgets('the sheet\'s scrim closes it to Palabras', (tester) async {
    final app = await openOnWords(tester);
    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expectSheetOverWords(app);

    await tester.tapAt(tester.getTopLeft(sheet) + const Offset(10, 10));
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  testWidgets('the phone\'s back closes it to Palabras', (tester) async {
    final app = await openOnWords(tester);
    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expectSheetOverWords(app);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  testWidgets('on the web: #/agregar is one step, back is the browser\'s', (
    tester,
  ) async {
    final app = TestApp(tester);
    final history = FakeBrowserHistory(tester);
    app.historyBack = history.back;
    await app.open(stored: seed('curso'), speechAvailable: false);
    await app.openTab('words');

    app.services.nav.go(add);
    await app.settle(rounds: 10);
    expect(history.shown, '/agregar');
    expectSheetOverWords(app);

    app.services.nav.back();
    await app.settle(rounds: 10);
    await app.advance(1000);
    await app.settle(rounds: 5);
    expect(history.backs, 1);
    expect(history.shown, '/tab/words');
    expectOnWords(app);
  });

  testWidgets('the address typed directly: back lands on Palabras', (
    tester,
  ) async {
    final app = TestApp(tester);
    await app.open(
      stored: seed('curso'),
      speechAvailable: false,
      location: '/agregar',
    );
    expectSheetOverWords(app);

    app.services.nav.back();
    await app.settle(rounds: 10);
    expectOnWords(app);
  });

  group('the browser\'s own back from the sheet', () {
    Future<(TestApp, FakeBrowserHistory)> openWeb(WidgetTester tester) async {
      final app = TestApp(tester);
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await app.open(stored: seed('curso'), speechAvailable: false);
      return (app, history);
    }

    Future<void> browserBack(TestApp app, FakeBrowserHistory history) async {
      history.back();
      await app.settle(rounds: 10);
      await app.advance(1000);
      await app.settle(rounds: 5);
    }

    testWidgets('from the Town: lands on Palabras, Town behind it', (
      tester,
    ) async {
      final (app, history) = await openWeb(tester);
      await app.openTab('map');
      app.services.nav.go(add);
      await app.settle(rounds: 10);
      expectSheetOverWords(app);

      await browserBack(app, history);
      expect(history.shown, '/tab/words');
      expect(history.stack, ['/town', '/tab/words']);
      expectOnWords(app);
    });

    testWidgets('from Repaso opened from the Town', (tester) async {
      final (app, history) = await openWeb(tester);
      await app.openTab('map');
      await app.go(const ReviewRoute());
      app.services.nav.go(add);
      await app.settle(rounds: 10);
      expectSheetOverWords(app);

      await browserBack(app, history);
      expect(history.shown, '/tab/words');
      expectOnWords(app);
    });

    testWidgets('from Repaso opened from Palabras', (tester) async {
      final (app, history) = await openWeb(tester);
      await app.openTab('words');
      await app.go(const ReviewRoute());
      app.services.nav.go(add);
      await app.settle(rounds: 10);
      expectSheetOverWords(app);

      await browserBack(app, history);
      expect(history.shown, '/tab/words');
      expectOnWords(app);
    });

    testWidgets('from the Library tab', (tester) async {
      final (app, history) = await openWeb(tester);
      await app.openTab('library');
      app.services.nav.go(add);
      await app.settle(rounds: 10);
      expectSheetOverWords(app);

      await browserBack(app, history);
      expect(history.shown, '/tab/words');
      expectOnWords(app);
    });
  });
}
