// The tab bar goes at once when a Town room or the first-run creator fills home (no sinking over the room's
// dialogue), and a sheet that keeps a tab behind it (`#/idiomas`, `#/agregar`) is painted over the bar.
import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/motion.dart';
import 'package:app/src/shell.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

const _languagesSheet = ValueKey<String>('test-languages-sheet');
const _addWordSheet = ValueKey<String>('test-add-word-sheet');
const _plansScreen = ValueKey<String>('test-plans-screen');

class _Module implements FeatureModule {
  const _Module(this.id);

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
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    AddWordRoute() => const SizedBox.expand(key: _addWordSheet),
    PlansRoute() => const SizedBox.expand(key: _plansScreen),
    _ => null,
  };
}

GoRouter _router() => GoRouter(
  initialLocation: '/tab/map',
  routes: [
    for (final path in const ['/tab/:id', '/idiomas', '/agregar', '/planes'])
      GoRoute(path: path, builder: (_, _) => const SizedBox.shrink()),
  ],
);

class _Shell {
  _Shell(this.tester);

  final WidgetTester tester;
  final ValueNotifier<AppRoute> route = ValueNotifier(const TabRoute('map'));
  final ValueNotifier<bool> inRoom = ValueNotifier(false);
  final ValueNotifier<bool> onboarding = ValueNotifier(false);

  Future<void> open() async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final course = FakeCourseCatalog();
    await course.load();
    final nav = ShellNavigator();
    final router = _router();
    addTearDown(router.dispose);
    addTearDown(nav.dispose);
    addTearDown(route.dispose);
    addTearDown(inRoom.dispose);
    addTearDown(onboarding.dispose);
    nav.router = router;
    final services = fakeServices(course: course, nav: nav);
    final modules = [for (final id in NocheTabs.order) _Module(id)];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([route, inRoom, onboarding]),
            builder: (_, _) => testShell(
              services: services,
              modules: modules,
              nav: nav,
              route: route.value,
              languages: const SizedBox.expand(key: _languagesSheet),
              townInRoom: inRoom.value,
              townOnboarding: onboarding.value,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
}

/// The children of the shell's stack, the one that holds the bar.
List<Widget> _stackChildren(WidgetTester tester) {
  final stack = find
      .ancestor(of: find.byKey(ShellKeys.tabBar), matching: find.byType(Stack))
      .first;
  return tester.widget<Stack>(stack).children;
}

int _indexOfKey(List<Widget> children, bool Function(Key key) match) =>
    children.indexWhere((c) => c.key != null && match(c.key!));

bool _isBar(Key k) => k == ShellKeys.tabBar;

void main() {
  for (final (label, set) in [
    ('a Town room', (_Shell s) => s.inRoom.value = true),
    ('the first-run creator', (_Shell s) => s.onboarding.value = true),
  ]) {
    testWidgets('$label filling home takes the bar off on that very frame, '
        'and leaving it brings the bar back by rising', (tester) async {
      final shell = _Shell(tester);
      await shell.open();
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);

      set(shell);
      await tester.pump();
      expect(
        find.byKey(ShellKeys.tabBar),
        findsNothing,
        reason: 'no sinking frames over the room',
      );

      shell.inRoom.value = false;
      shell.onboarding.value = false;
      await tester.pump();
      expect(find.byKey(ShellKeys.tabBar), findsOneWidget);
      final dy = tester
          .widget<Transform>(find.byKey(ShellKeys.tabBarMotion))
          .transform
          .getTranslation()
          .y;
      expect(dy, ShellMotion.tabBarSinkDistance, reason: 'it rises from below');
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester
            .widget<Transform>(find.byKey(ShellKeys.tabBarMotion))
            .transform
            .getTranslation()
            .y,
        0,
      );
    });
  }

  testWidgets('another screen still sinks the bar over its frames', (
    tester,
  ) async {
    final shell = _Shell(tester);
    await shell.open();
    shell.route.value = const PlansRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      find.byKey(ShellKeys.tabBar),
      findsOneWidget,
      reason: 'sinking, not gone',
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(ShellKeys.tabBar), findsNothing);
  });

  testWidgets('#/idiomas is painted over the bar, even while the bar sinks', (
    tester,
  ) async {
    final shell = _Shell(tester);
    await shell.open();
    shell.route.value = const LanguagesRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.byKey(ShellKeys.tabBar), findsOneWidget, reason: 'mid-sink');
    expect(find.byKey(_languagesSheet), findsOneWidget);
    final children = _stackChildren(tester);
    final bar = _indexOfKey(children, _isBar);
    final sheet = _indexOfKey(
      children,
      (k) => k is ValueKey<String> && k.value == 'lesson:languages',
    );
    expect(bar, isNonNegative);
    expect(sheet, isNonNegative);
    expect(sheet, greaterThan(bar), reason: 'the sheet comes after the bar');
  });

  testWidgets('#/agregar is painted over the bar', (tester) async {
    final shell = _Shell(tester);
    await shell.open();
    shell.route.value = const AddWordRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.byKey(ShellKeys.tabBar), findsOneWidget, reason: 'mid-sink');
    expect(find.byKey(_addWordSheet), findsOneWidget);
    final children = _stackChildren(tester);
    final bar = _indexOfKey(children, _isBar);
    final sheet = _indexOfKey(
      children,
      (k) =>
          k is ValueKey<String> &&
          k.value.endsWith(addressOf(const AddWordRoute())),
    );
    expect(sheet, isNonNegative);
    expect(sheet, greaterThan(bar));
  });

  testWidgets('a screen that keeps no tab behind it stays under the bar', (
    tester,
  ) async {
    final shell = _Shell(tester);
    await shell.open();
    shell.route.value = const PlansRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    final children = _stackChildren(tester);
    final bar = _indexOfKey(children, _isBar);
    final screen = _indexOfKey(
      children,
      (k) =>
          k is ValueKey<String> &&
          k.value.endsWith(addressOf(const PlansRoute())),
    );
    expect(screen, isNonNegative);
    expect(screen, lessThan(bar));
  });
}
