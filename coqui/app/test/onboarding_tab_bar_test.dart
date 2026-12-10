// The first-run character creator fills home: the bar is hidden until Start
// (`TownHostScreen.onCreatingCharacterChanged`, `AppShell.townOnboarding`).
import 'dart:io';

import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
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

  const creatorScreenKey = ValueKey<String>('town_character_creator_screen');
  const homeEntryScreenKey = ValueKey<String>('town_home_entry_screen');
  const creatorConfirmKey = ValueKey<String>('town_character_creator_confirm');

  testWidgets('a fresh install hides the bar while the creator shows, and '
      'Start brings it back on the map', (tester) async {
    final app = TestApp(tester);
    await app.open(parts: false, size: const Size(412, 915));
    await app.until(
      () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
      what: 'TownHostScreen ready',
    );
    await app.finishWelcomeIfShown();
    await app.until(
      () => find.byKey(creatorScreenKey).evaluate().isNotEmpty,
      what: 'the character creator',
    );
    await app.settle(rounds: 10);

    expect(find.byKey(creatorScreenKey), findsOneWidget);
    expect(app.townOnboarding, isTrue);
    expect(app.tabBarShown, isFalse);

    final confirm = find.byKey(creatorConfirmKey);
    await tester.ensureVisible(confirm);
    await tester.pump();
    await app.tap(confirm);
    await app.settle(rounds: 10);
    await app.until(
      () => find.byKey(homeEntryScreenKey).evaluate().isNotEmpty,
      what: 'the home entry room',
    );
    expect(app.townOnboarding, isFalse);
    expect(app.tabBarShown, isFalse, reason: 'room mode hides the bar');

    await app.leaveTownRoom();
    expect(app.tabBarShown, isTrue);
    expect(find.byType(NocheTabBar), findsOneWidget);
    for (final id in NocheTabs.order) {
      expect(find.byKey(NocheTabBar.itemKey(id)), findsOneWidget);
    }
  });

  group('AppShell alone', () {
    late ShellNavigator nav;
    late ValueNotifier<AppRoute> route;
    late ValueNotifier<bool> onboarding;

    setUp(() {
      nav = ShellNavigator();
      route = ValueNotifier<AppRoute>(homeRoute);
      onboarding = ValueNotifier<bool>(false);
    });

    tearDown(() {
      route.dispose();
      onboarding.dispose();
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
              listenable: Listenable.merge([route, onboarding]),
              builder: (_, _) => testShell(
                services: services,
                modules: modules,
                nav: nav,
                route: route.value,
                townOnboarding: onboarding.value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('townOnboarding hides the bar on home, not on another tab, '
        'and false restores it', (tester) async {
      await pumpShell(tester);
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);

      onboarding.value = true;
      await tester.pumpAndSettle();
      expect(find.byKey(ShellKeys.tabBar), findsNothing);

      route.value = const TabRoute('words');
      await tester.pumpAndSettle();
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);

      route.value = homeRoute;
      await tester.pumpAndSettle();
      expect(find.byKey(ShellKeys.tabBar), findsNothing);

      onboarding.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
    });
  });
}
