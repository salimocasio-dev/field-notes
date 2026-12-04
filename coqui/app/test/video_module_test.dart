// The video module in the shell's list: it answers `VideoRoute` and nothing else, it is last (no earlier module's
// precedence changes), and every address, `/video/<id>` included, resolves through go_router's `addressPatterns`.
// The real screen builds YouTube's player (a webview), so no test here pumps it.
import 'package:app/src/addresses.dart';
import 'package:app/src/entitlements.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/switches.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/feature_video.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const _video = VideoRoute('dQw4w9WgXcQ');

const _otherRoutes = <AppRoute>[
  TabRoute('library'),
  TabRoute('words'),
  TabRoute('map'),
  TabRoute('speak'),
  TabRoute('me'),
  StoryRoute('la-lluvia'),
  ReviewRoute(),
  ReviewRoute(practice: true),
  LevelCheckRoute(),
  BookRoute('el-bizcocho'),
  CallRoute('casa'),
  VoiceTestRoute(),
  LanguagesRoute(),
  PlansRoute(),
  ImportRoute(),
  PlaceRoute('casa'),
];

List<FeatureModule> _modules() => coquiModules(
  switches: const AppSwitches(),
  bookImageUrl: (path) => 'https://example.com/$path',
  entitlements: ReleaseEntitlements.preBilling(callsAllowed: true),
);

void main() {
  Future<Services> services() async {
    final course = FakeCourseCatalog();
    await course.load();
    return fakeServices(course: course);
  }

  test('VideoRoute is answered by the video module, first and only', () async {
    final s = await services();
    final answering = [
      for (final m in _modules())
        if (m.screenFor(_video, s) != null) m,
    ];
    expect(answering, hasLength(1));
    expect(answering.first, isA<VideoModule>());
  });

  test('the video module is last and answers no other route', () async {
    final s = await services();
    expect(_modules().last, isA<VideoModule>());
    for (final r in _otherRoutes) {
      expect(const VideoModule().screenFor(r, s), isNull, reason: '$r');
    }
  });

  testWidgets('every address resolves to a go_router route, video included', (
    tester,
  ) async {
    const routes = <AppRoute>[
      ..._otherRoutes,
      StoryRoute('la-lluvia', listen: true),
      CallRoute('casa', callId: 'casa_agua'),
      _video,
      VideoRoute(
        'dQw4w9WgXcQ',
        playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
      ),
      VideosRoute(),
    ];
    for (final route in routes) {
      final router = GoRouter(
        initialLocation: '/tab/me',
        routes: [
          for (final p in addressPatterns)
            GoRoute(path: p, builder: (_, state) => Text('at:${state.uri}')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.go(addressOf(route));
      await tester.pumpAndSettle();
      final shown = tester
          .widgetList<Text>(find.textContaining('at:'))
          .single
          .data!
          .substring(3);
      // the bar's centre tab is home, by either name
      expect(
        routeOf(Uri.parse(shown)),
        route == const TabRoute('map') ? homeRoute : route,
        reason: addressOf(route),
      );
    }
  });
}
