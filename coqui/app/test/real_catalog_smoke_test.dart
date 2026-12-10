// Real-catalog end-to-end smoke test: boots the real CoquiApp against historia/,
// exercises all five tabs, opens a book, Repaso and the Videos page by their routes, and returns to the
// Town via system back. Driven strictly by keys (zero feature
// wording, zero type-name probes).
//
// Pass --dart-define=COQUI_SKIP_SMOKE=true to skip on fast feature-lane runs
// while keeping it active on main and release checks.
import 'package:app/src/home_chips.dart';
import 'package:app/src/shell.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/widgets.dart' show ErrorWidget;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

const bool _skipSmoke = bool.fromEnvironment('COQUI_SKIP_SMOKE');

void main() {
  testWidgets(
    'real-catalog smoke: boots against historia/, visits all five tabs, opens a book, Repaso and Videos, and returns to the Town',
    (tester) async {
      final app = TestApp(tester);
      await app.open(
        stored: seed('vacio'),
        speechAvailable: false,
        parts: false,
      );

      // the bar shows on home once the character is made
      await app.makeCharacter();
      expect(findShellTab('map').hitTestable(), findsOneWidget);
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
      expect(find.byKey(HomeChipKeys.language).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final id in const ['library', 'words', 'speak', 'me', 'map']) {
        await app.openTab(id);
        await app.until(
          () => findShellTab(id).evaluate().isNotEmpty,
          what: 'tab $id',
        );
        await app.settle(rounds: 5);
        expect(app.selectedTab, id);
        expect(findShellTab(id).hitTestable(), findsOneWidget, reason: id);
        expect(tester.takeException(), isNull, reason: id);
      }

      // a book, Repaso and the Videos page of the real catalog, each opened by its route from the Town: its screen
      // mounts under ShellKeys.route with no exception and no ErrorWidget, and system back returns to the Town
      for (final route in const <AppRoute>[
        BookRoute('la-familia'),
        ReviewRoute(),
        VideosRoute(),
      ]) {
        await app.go(route);
        await app.until(
          () => findShellRoute(route).evaluate().isNotEmpty,
          what: '$route',
        );
        expect(findShellRoute(route), findsOneWidget, reason: '$route');
        expect(find.byType(ErrorWidget), findsNothing, reason: '$route');
        expect(tester.takeException(), isNull, reason: '$route');

        expect(await tester.binding.handlePopRoute(), isTrue, reason: '$route');
        await app.settle(rounds: 5);
        await app.advance(5000);
        expect(findShellRoute(route), findsNothing, reason: '$route');
        expect(app.townShown, isTrue, reason: '$route');
        expect(tester.takeException(), isNull, reason: '$route');
      }

      expect(app.tabBarShown, isTrue);
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
      expect(app.selectedTab, 'map');
      expect(findShellTab('map').hitTestable(), findsOneWidget);
      expect(app.townShown, isTrue);
      expect(tester.takeException(), isNull);
    },
    skip: _skipSmoke,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
