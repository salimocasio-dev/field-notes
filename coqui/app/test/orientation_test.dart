import 'package:app/src/addresses.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/orientation.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart';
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
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    VideoRoute(:final videoId) => Center(child: Text('screen:video:$videoId')),
    _ => null,
  };
}

const _upright = ['DeviceOrientation.portraitUp'];
const _sideways = [
  'DeviceOrientation.portraitUp',
  'DeviceOrientation.landscapeLeft',
  'DeviceOrientation.landscapeRight',
];

void main() {
  test('orientationsFor widens only on a video', () {
    expect(orientationsFor(const VideoRoute('abc')), videoOrientations);
    expect(
      orientationsFor(const VideoRoute('abc', playlistId: 'PL1')),
      videoOrientations,
    );
    for (final route in const <AppRoute>[
      TabRoute('town'),
      TabRoute('library'),
      VideosRoute(),
      StoryRoute('el-jugo'),
      PlaceRoute('casa'),
    ]) {
      expect(orientationsFor(route), uprightOnly, reason: '$route');
    }
    expect(videoOrientations.first, DeviceOrientation.portraitUp);
    expect(videoOrientations, isNot(contains(DeviceOrientation.portraitDown)));
  });

  group('RouteOrientation', () {
    late List<List<DeviceOrientation>> calls;

    setUp(() => calls = []);

    Widget host(AppRoute route, {bool enabled = true}) => Directionality(
      textDirection: TextDirection.ltr,
      child: RouteOrientation(
        route: route,
        enabled: enabled,
        setOrientations: (o) async => calls.add(o),
        child: const SizedBox.shrink(),
      ),
    );

    testWidgets('applies on mount, widens on a video, restores after', (
      tester,
    ) async {
      await tester.pumpWidget(host(const TabRoute('town')));
      expect(calls, [uprightOnly]);

      await tester.pumpWidget(host(const VideoRoute('a')));
      expect(calls, [uprightOnly, videoOrientations]);

      await tester.pumpWidget(host(const VideoRoute('b')));
      expect(calls, [uprightOnly, videoOrientations]);

      await tester.pumpWidget(host(const TabRoute('library')));
      expect(calls, [uprightOnly, videoOrientations, uprightOnly]);

      await tester.pumpWidget(host(const TabRoute('words')));
      expect(calls.length, 3);
    });

    testWidgets('dispose on a video puts the phone upright', (tester) async {
      await tester.pumpWidget(host(const VideoRoute('a')));
      expect(calls, [videoOrientations]);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(calls, [videoOrientations, uprightOnly]);
    });

    testWidgets('dispose when already upright makes no call', (tester) async {
      await tester.pumpWidget(host(const TabRoute('town')));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(calls, [uprightOnly]);
    });

    testWidgets('disabled never calls', (tester) async {
      await tester.pumpWidget(host(const TabRoute('town'), enabled: false));
      await tester.pumpWidget(host(const VideoRoute('a'), enabled: false));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(calls, isEmpty);
    });
  });

  testWidgets('the shell widens on a video and restores on back and on go', (
    tester,
  ) async {
    final recorded = <List<String>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          recorded.add(List<String>.from(call.arguments as List));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final course = FakeCourseCatalog();
    await course.load();
    final nav = ShellNavigator();
    late final List<FeatureModule> modules;
    late final Services services;
    final router = GoRouter(
      initialLocation: '/tab/library',
      routes: [
        for (final path in addressPatterns)
          GoRoute(
            path: path,
            builder: (_, state) => Material(
              child: testShell(
                services: services,
                modules: modules,
                nav: nav,
                route: routeOf(state.uri)!,
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(nav.dispose);
    nav.router = router;

    modules = [for (final id in NocheTabs.order) _StubTabModule(id)];
    services = fakeServices(course: course, nav: nav);
    nav.answers = (r) => modules.any((m) => m.screenFor(r, services) != null);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('tab:library'), findsOneWidget);
    expect(recorded.last, _upright);

    nav.go(const VideoRoute('dQw4w9WgXcQ'));
    await tester.pumpAndSettle();
    expect(find.text('screen:video:dQw4w9WgXcQ'), findsOneWidget);
    expect(recorded.last, _sideways);

    nav.back();
    await tester.pumpAndSettle();
    expect(find.text('tab:library'), findsOneWidget);
    expect(recorded.last, _upright);

    nav.go(const VideoRoute('dQw4w9WgXcQ'));
    await tester.pumpAndSettle();
    expect(recorded.last, _sideways);

    nav.go(const TabRoute('words'));
    await tester.pumpAndSettle();
    expect(find.text('tab:words'), findsOneWidget);
    expect(recorded.last, _upright);
  });
}
