// A Town room fills home: the chips, the bar and the clearances for them go
// (`Services.onTownRoomModeChanged`, `AppShell.townInRoom`).
import 'dart:io';

import 'package:app/src/addresses.dart';
import 'package:app/src/app.dart';
import 'package:app/src/home_chips.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/orientation.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

class _StubTabModule implements FeatureModule {
  const _StubTabModule(this.id);

  @override
  final String id;

  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: id,
    label: id,
    icon: Icons.circle,
    builder: (_) => Center(child: Text('tab:$id')),
  );

  @override
  Widget? screenFor(AppRoute route, Services s) => null;
}

Future<void> _loadNocheFonts() async {
  final dir = '$repoRoot/coqui/packages/core/coqui_ui';
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in const ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(File('$dir/$path').readAsBytesSync()),
          ),
        );
      }
      await loader.load();
    }
  }
}

void main() {
  setUpAll(_loadNocheFonts);

  group('the full app', () {
    Services townServices(WidgetTester tester) {
      final services = TownHostScreen.debugServicesOf(
        tester.element(find.byKey(TownHostKeys.screen)),
      );
      expect(services, isNotNull);
      return services!;
    }

    EdgeInsets surfacePadding(WidgetTester tester) =>
        MediaQuery.paddingOf(tester.element(find.byKey(TownHostKeys.screen)));

    EdgeInsets hostPadding(WidgetTester tester) =>
        MediaQuery.paddingOf(tester.element(find.byType(TownHostScreen)));

    Future<TestApp> openTown(WidgetTester tester) async {
      final app = TestApp(tester);
      await app.open(parts: false, size: const Size(412, 915));
      await app.until(
        () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
        what: 'TownHostScreen ready',
      );
      await app.settle(rounds: 5);
      // the bar shows on home once the character is made
      await app.makeCharacter();
      return app;
    }

    void expectChrome(WidgetTester tester, {required bool shown}) {
      expect(find.byType(HomeChips), shown ? findsOneWidget : findsNothing);
      expect(
        find.byKey(ShellKeys.tabBar),
        shown ? findsOneWidget : findsNothing,
      );
      expect(find.byType(NocheTabBar), shown ? findsOneWidget : findsNothing);
      final base = hostPadding(tester);
      final padding = surfacePadding(tester);
      expect(
        padding.top,
        shown ? base.top + homeChipsClearance : base.top,
        reason: 'the top clearance for the chips',
      );
      expect(
        padding.bottom,
        shown ? base.bottom + NocheSize.aboveTabBar : base.bottom,
        reason: 'the bottom clearance for the bar',
      );
    }

    testWidgets('a room hides the chips and the bar and their clearances; '
        'the map brings them back', (tester) async {
      final app = await openTown(tester);
      expectChrome(tester, shown: true);

      townServices(tester).onTownRoomModeChanged!(true);
      await app.settle(rounds: 10);
      expectChrome(tester, shown: false);

      townServices(tester).onTownRoomModeChanged!(false);
      await app.settle(rounds: 10);
      expectChrome(tester, shown: true);
    });

    testWidgets(
      'a report made during the frame throws nothing and lands after it',
      (tester) async {
        final app = await openTown(tester);
        final report = townServices(tester).onTownRoomModeChanged!;

        var fire = true;
        tester.binding.addPersistentFrameCallback((_) {
          if (!fire) return;
          fire = false;
          report(true);
        });
        // the map has no animation of its own: ask for the frame the report is made in
        tester.binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
        await app.settle(rounds: 10);

        expect(tester.takeException(), isNull);
        expectChrome(tester, shown: false);
      },
    );

    testWidgets('a reload of the Town puts the chips and the bar back', (
      tester,
    ) async {
      final app = await openTown(tester);
      final services = townServices(tester);
      services.onTownRoomModeChanged!(true);
      await app.settle(rounds: 10);
      expectChrome(tester, shown: false);

      services.progressStores!.currentLanguageCode = 'fr';
      await app.until(
        () => find.byType(HomeChips).evaluate().isNotEmpty,
        what: 'the reloaded Town with its chips',
      );
      await app.settle(rounds: 10);
      expect(find.byType(HomeChips), findsOneWidget);
      // French has no character yet: its creator fills home, the bar waits
      expect(find.byKey(ShellKeys.tabBar), findsNothing);
      await app.makeCharacter();
      expect(find.byType(HomeChips), findsOneWidget);
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
    });
  });

  group('AppShell alone', () {
    late ShellNavigator nav;
    late ValueNotifier<AppRoute> route;
    late ValueNotifier<bool> inRoom;

    setUp(() {
      nav = ShellNavigator();
      route = ValueNotifier<AppRoute>(homeRoute);
      inRoom = ValueNotifier<bool>(false);
    });

    tearDown(() {
      route.dispose();
      inRoom.dispose();
    });

    Future<void> pumpShell(WidgetTester tester) async {
      final router = GoRouter(
        initialLocation: '/tab/map',
        routes: [
          GoRoute(path: '/tab/:id', builder: (_, _) => const SizedBox.shrink()),
        ],
      );
      addTearDown(router.dispose);
      addTearDown(nav.dispose);
      nav.router = router;
      final services = fakeServices(nav: nav);
      final modules = [for (final id in NocheTabs.order) _StubTabModule(id)];
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ListenableBuilder(
              listenable: Listenable.merge([route, inRoom]),
              builder: (_, _) => testShell(
                services: services,
                modules: modules,
                nav: nav,
                route: route.value,
                townInRoom: inRoom.value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // the shell's own PopScope: the one directly under RouteOrientation
    bool shellCanPop(WidgetTester tester) {
      final scope = find
          .descendant(
            of: find.byType(RouteOrientation),
            matching: find.byWidgetPredicate((w) => w is PopScope),
          )
          .first;
      return (tester.widget(scope) as PopScope).canPop;
    }

    testWidgets(
      'townInRoom hides the bar on home, not on another tab, and false '
      'restores it',
      (tester) async {
        await pumpShell(tester);
        expect(find.byKey(ShellKeys.tabBar), findsOneWidget);

        inRoom.value = true;
        await tester.pumpAndSettle();
        expect(find.byKey(ShellKeys.tabBar), findsNothing);

        route.value = const TabRoute('words');
        await tester.pumpAndSettle();
        expect(find.byKey(ShellKeys.tabBar), findsOneWidget);

        route.value = homeRoute;
        await tester.pumpAndSettle();
        expect(find.byKey(ShellKeys.tabBar), findsNothing);

        inRoom.value = false;
        await tester.pumpAndSettle();
        expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
      },
    );

    testWidgets("a room on home keeps the phone's back in the app", (
      tester,
    ) async {
      await pumpShell(tester);
      expect(shellCanPop(tester), isTrue);

      inRoom.value = true;
      await tester.pumpAndSettle();
      expect(shellCanPop(tester), isFalse);

      inRoom.value = false;
      await tester.pumpAndSettle();
      expect(shellCanPop(tester), isTrue);
    });
  });
}
