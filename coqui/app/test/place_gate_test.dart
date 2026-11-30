// The place gate: a story opens only once its place's scenes are loaded (on the web they are a download); a failed
// download shows the failed surface, and "Try again" asks again.
import 'dart:async';

import 'package:app/src/loading.dart';
import 'package:app/src/place_gate.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _innerKey = ValueKey('inner-story-screen');

int _inits = 0;

class _Counting extends StatefulWidget {
  const _Counting({super.key});

  @override
  State<_Counting> createState() => _CountingState();
}

class _CountingState extends State<_Counting> {
  @override
  void initState() {
    super.initState();
    _inits++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _InnerCounting extends _Inner {
  @override
  Widget? screenFor(AppRoute route, Services s) =>
      route is StoryRoute ? const _Counting(key: _innerKey) : null;
}

class _Inner implements FeatureModule {
  @override
  String get id => 'story';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) =>
      route is StoryRoute ? const SizedBox(key: _innerKey) : null;
}

void main() {
  late FakeCourseCatalog course;
  late Services services;
  late String place;
  late StoryRoute route;

  setUp(() async {
    course = FakeCourseCatalog();
    await course.load();
    services = fakeServices(course: course);
    final p = course.places.firstWhere((p) => p.stories.isNotEmpty);
    place = p.id;
    route = StoryRoute(p.stories.first);
  });

  Future<void> show(WidgetTester tester, Widget? screen) => tester.pumpWidget(
    MaterialApp(home: Scaffold(body: screen ?? const SizedBox())),
  );

  testWidgets(
    'a story of a place not loaded shows the loading surface while it loads, then the story',
    (tester) async {
      final done = Completer<void>();
      final asked = <String>[];
      final gate = PlaceCodeGate(
        _Inner(),
        load: (id) {
          asked.add(id);
          return done.future;
        },
        loaded: (_) => false,
      );
      await show(tester, gate.screenFor(route, services));
      expect(find.byKey(shellLoadingKey), findsOneWidget);
      expect(find.byKey(_innerKey), findsNothing);
      expect(asked, [place]);
      done.complete();
      await tester.pump();
      expect(find.byKey(_innerKey), findsOneWidget);
      expect(find.byKey(shellLoadingKey), findsNothing);
      expect(asked, [place]);
    },
  );

  testWidgets(
    'a failed load shows the failed surface; Try again asks again and the story opens',
    (tester) async {
      var calls = 0;
      final second = Completer<void>();
      final gate = PlaceCodeGate(
        _Inner(),
        load: (id) {
          calls++;
          if (calls == 1) return Future.error(StateError('no network'));
          return second.future;
        },
        loaded: (_) => false,
      );
      await show(tester, gate.screenFor(route, services));
      await tester.pump();
      expect(calls, 1);
      expect(find.byKey(LoadFailed.screenKey), findsOneWidget);
      expect(find.byKey(_innerKey), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.byKey(LoadFailed.retryKey));
      await tester.pump();
      expect(calls, 2);
      expect(find.byKey(shellLoadingKey), findsOneWidget);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);

      second.complete();
      await tester.pump();
      expect(find.byKey(_innerKey), findsOneWidget);
      expect(find.byKey(LoadFailed.screenKey), findsNothing);
    },
  );

  testWidgets(
    'a story of a place already loaded shows the story at once, with no load',
    (tester) async {
      var calls = 0;
      final gate = PlaceCodeGate(
        _Inner(),
        load: (_) {
          calls++;
          return Future.value();
        },
        loaded: (id) => id == place,
      );
      await show(tester, gate.screenFor(route, services));
      expect(find.byKey(_innerKey), findsOneWidget);
      expect(find.byKey(shellLoadingKey), findsNothing);
      expect(calls, 0);
    },
  );

  testWidgets(
    'a story in no place, and a route that is not a story, are the module\'s as they are',
    (tester) async {
      var calls = 0;
      final gate = PlaceCodeGate(
        _Inner(),
        load: (_) {
          calls++;
          return Future.value();
        },
        loaded: (_) => false,
      );
      await show(
        tester,
        gate.screenFor(const StoryRoute('no-such-story'), services),
      );
      expect(find.byKey(_innerKey), findsOneWidget);
      expect(gate.screenFor(const PlaceRoute('casa'), services), isNull);
      expect(gate.id, 'story');
      expect(calls, 0);
    },
  );

  // The shell asks screenFor again on every rebuild; the story's State must survive that.
  Future<void> rebuildKeepsState(
    WidgetTester tester,
    PlaceCodeGate gate,
  ) async {
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Scaffold(body: gate.screenFor(route, services));
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(_innerKey), findsOneWidget);
    expect(_inits, 1);
    final first = tester.state(find.byKey(_innerKey));
    rebuild(() {});
    await tester.pump();
    expect(identical(tester.state(find.byKey(_innerKey)), first), isTrue);
    expect(_inits, 1);
  }

  testWidgets(
    'after the load, a rebuild that asks screenFor again keeps the story\'s state',
    (tester) async {
      _inits = 0;
      var calls = 0;
      var isLoaded = false;
      final gate = PlaceCodeGate(
        _InnerCounting(),
        load: (_) async {
          calls++;
          isLoaded = true;
        },
        loaded: (_) => isLoaded,
      );
      await rebuildKeepsState(tester, gate);
      expect(calls, 1);
    },
  );

  testWidgets(
    'a place already loaded goes straight to the story, with no load, and keeps its state across a rebuild',
    (tester) async {
      _inits = 0;
      var calls = 0;
      final gate = PlaceCodeGate(
        _InnerCounting(),
        load: (_) async {
          calls++;
        },
        loaded: (_) => true,
      );
      await rebuildKeepsState(tester, gate);
      expect(calls, 0);
    },
  );

  testWidgets(
    'a second screenFor with a new but equal StoryRoute keeps the story\'s state, with one load',
    (tester) async {
      _inits = 0;
      var calls = 0;
      var isLoaded = false;
      final gate = PlaceCodeGate(
        _InnerCounting(),
        load: (_) async {
          calls++;
          isLoaded = true;
        },
        loaded: (_) => isLoaded,
      );
      var current = route;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Scaffold(body: gate.screenFor(current, services));
            },
          ),
        ),
      );
      await tester.pump();
      final first = tester.state(find.byKey(_innerKey));
      final other = StoryRoute(route.id, listen: route.listen);
      expect(identical(other, route), isFalse);
      expect(other, route);
      rebuild(() => current = other);
      await tester.pump();
      expect(identical(tester.state(find.byKey(_innerKey)), first), isTrue);
      expect(_inits, 1);
      expect(calls, 1);
    },
  );
}
