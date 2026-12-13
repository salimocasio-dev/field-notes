// DeferredModule: it answers exactly the routes and the tab the real module answers (while its library is still
// loading), and it shows the loading surface, then the real screen, or the failed surface and a retry.
import 'dart:async';

import 'package:app/src/addresses.dart';
import 'package:app/src/check_content.dart';
import 'package:app/src/deferred_modules.dart';
import 'package:app/src/loading.dart';
import 'package:app/src/modules.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_review/feature_review.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_words/feature_words.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Exhaustive on purpose: a new route type is a compile error here, so it gets a sample below.
String _kind(AppRoute r) => switch (r) {
  StoryRoute() => 'story',
  ReviewRoute() => 'review',
  LevelCheckRoute() => 'levelCheck',
  StageExamRoute() => 'stageExam',
  BookRoute() => 'book',
  CallRoute() => 'call',
  VoiceTestRoute() => 'voiceTest',
  TabRoute() => 'tab',
  LanguagesRoute() => 'languages',
  PlansRoute() => 'plans',
  ImportRoute() => 'import',
  AddWordRoute() => 'addWord',
  PlaceRoute() => 'place',
  VideosRoute() => 'videos',
  VideoRoute() => 'video',
  PlaylistRoute() => 'playlist',
};

const _samples = <AppRoute>[
  StoryRoute('s1'),
  StoryRoute('s1', listen: true),
  ReviewRoute(),
  ReviewRoute(practice: true),
  LevelCheckRoute(),
  StageExamRoute(CheckLevel.a1),
  BookRoute('el-bizcocho'),
  CallRoute('casa'),
  CallRoute('casa', callId: 'casa_agua'),
  VoiceTestRoute(),
  TabRoute('library'),
  TabRoute('words'),
  TabRoute('map'),
  TabRoute('speak'),
  TabRoute('me'),
  TabRoute('nothing'),
  LanguagesRoute(),
  PlansRoute(),
  ImportRoute(),
  AddWordRoute(),
  PlaceRoute('casa'),
  VideosRoute(),
  VideoRoute('dQw4w9WgXcQ'),
  VideoRoute('dQw4w9WgXcQ', playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
  PlaylistRoute('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
  PlaylistRoute('not-a-playlist'),
];

// A progress store with no added words: `supportsAddedWords` is false on it.
class _LegacyProgress implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  @override
  Widget build(BuildContext context) => const Text('counter');
}

class _RealStateful implements FeatureModule {
  @override
  String get id => 'real';
  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: 'real',
    label: 'x',
    icon: Icons.circle,
    builder: (_) => const _Counter(),
  );
  @override
  Widget? screenFor(AppRoute route, Services s) =>
      route is ReviewRoute ? const _Counter() : null;
}

class _Real implements FeatureModule {
  @override
  String get id => 'real';
  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: 'real',
    label: 'x',
    icon: Icons.circle,
    builder: (_) => const Text('real tab'),
  );
  @override
  Widget? screenFor(AppRoute route, Services s) =>
      route is ReviewRoute ? const Text('real screen') : null;
}

DeferredModule _wrap(
  DeferredPart part,
  FeatureModule Function() make,
  bool Function(AppRoute, Services) owns, {
  String? tabId,
}) => DeferredModule(id: 'm', part: part, make: make, owns: owns, tabId: tabId);

void main() {
  test('the samples cover every route type', () {
    expect(_samples.map(_kind).toSet(), hasLength(16));
  });

  Future<Services> services({bool addedWords = true}) async {
    final course = FakeCourseCatalog();
    await course.load();
    return fakeServices(
      course: course,
      progress: addedWords ? null : _LegacyProgress(),
    );
  }

  // The wrappers modules.dart builds, against the real modules, with a library that never arrives.
  for (final addedWords in [true, false]) {
    test('parity with the real modules (added words: $addedWords)', () async {
      final s = await services(addedWords: addedWords);
      DeferredPart never() => DeferredPart(() => Completer<void>().future);
      final cases = <(String, DeferredModule, FeatureModule, String?)>[
        ('library', deferredLibrary(never()), const LibraryModule(), 'library'),
        (
          'words',
          deferredWords(never(), bookImageUrl: (p) => p),
          const WordsModule(),
          'words',
        ),
        (
          'check',
          deferredCheck(
            never(),
            check: const CheckContent.none(),
            imageUrl: (p) => p,
          ),
          const CheckModule(),
          null,
        ),
        (
          'review',
          deferredReview(never(), bookImageUrl: (p) => p),
          const ReviewModule(),
          null,
        ),
        ('video', deferredVideo(never()), const VideoModule(), null),
      ];
      for (final (name, wrapper, real, tabId) in cases) {
        for (final r in _samples) {
          // The real ReviewModule still answers the level check, but the shell hands that route to CheckModule: the
          // review wrapper must not answer it (the old picture quiz is unreachable).
          final expected = name == 'review' && r is LevelCheckRoute
              ? false
              : real.screenFor(r, s) != null;
          expect(wrapper.screenFor(r, s) != null, expected, reason: '$name $r');
        }
        expect(wrapper.tab(s)?.id, real.tab(s)?.id, reason: name);
        expect(wrapper.tabId, tabId, reason: name);
      }
    });
  }

  test('the review wrapper does not answer the level check, the check wrapper does', () async {
    final s = await services();
    DeferredPart never() => DeferredPart(() => Completer<void>().future);
    final review = deferredReview(never(), bookImageUrl: (p) => p);
    final check = deferredCheck(
      never(),
      check: const CheckContent.none(),
      imageUrl: (p) => p,
    );
    expect(review.screenFor(const LevelCheckRoute(), s), isNull);
    expect(review.screenFor(const ReviewRoute(), s), isNotNull);
    expect(check.screenFor(const LevelCheckRoute(), s), isNotNull);
    expect(check.screenFor(const StageExamRoute(CheckLevel.a1), s), isNotNull);
    expect(check.screenFor(const ReviewRoute(), s), isNull);
  });

  test('coquiModules puts the check module before Repaso', () {
    final ids = [for (final m in coquiModules(bookImageUrl: (p) => p)) m.id];
    expect(ids, contains('check'));
    expect(ids.indexOf('check'), lessThan(ids.indexOf('review')));
  });

  test('coquiModules gives Palabras the book image address', () async {
    String url(String p) => 'base/$p';
    final m = coquiModules(
      bookImageUrl: url,
    ).firstWhere((m) => m.id == 'words') as DeferredModule;
    await m.load();
    final real = m.real as WordsModule;
    expect(identical(real.imageUrl, url), isTrue);
    expect(real.imageUrl('word_assets/casa.png'), 'base/word_assets/casa.png');
  });

  testWidgets('shows the loading surface, then the real screen', (
    tester,
  ) async {
    final s = await services();
    final done = Completer<void>();
    final part = DeferredPart(() => done.future);
    final m = _wrap(part, _Real.new, (r, s) => r is ReviewRoute, tabId: 'real');
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Expanded(child: m.screenFor(const ReviewRoute(), s)!),
            Expanded(child: Builder(builder: m.tab(s)!.builder)),
          ],
        ),
      ),
    );
    expect(find.byType(ShellLoading), findsNWidgets(2));
    done.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(ShellLoading), findsNothing);
    expect(find.text('real screen'), findsOneWidget);
    expect(find.text('real tab'), findsOneWidget);
    // loaded now: the wrapper stays around the real screen, which builds straight away
    expect(
      m.screenFor(const ReviewRoute(), s)!.runtimeType.toString(),
      '_DeferredScreen',
    );
  });

  testWidgets('a failed load shows LoadFailed, and Try again loads', (
    tester,
  ) async {
    final s = await services();
    var attempts = 0;
    final part = DeferredPart(() async {
      attempts++;
      if (attempts == 1) throw StateError('offline');
    });
    final m = _wrap(part, _Real.new, (r, s) => r is ReviewRoute);
    await tester.pumpWidget(
      MaterialApp(home: m.screenFor(const ReviewRoute(), s)!),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(LoadFailed), findsOneWidget);
    expect(part.isLoaded, isFalse);

    await tester.tap(find.byKey(LoadFailed.retryKey));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2);
    expect(find.byType(LoadFailed), findsNothing);
    expect(find.text('real screen'), findsOneWidget);
  });

  testWidgets('Back to Town on a failed load goes home through the nav', (
    tester,
  ) async {
    final s = await services();
    final part = DeferredPart(() async => throw StateError('offline'));
    final m = _wrap(part, _Real.new, (r, s) => r is ReviewRoute);
    await tester.pumpWidget(
      MaterialApp(home: m.screenFor(const ReviewRoute(), s)!),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(LoadFailed.homeKey));
    expect((s.nav as FakeNavigator).last, homeRoute);
  });

  testWidgets('a route the real module refuses goes home', (tester) async {
    final s = await services();
    final part = DeferredPart(() async {});
    final m = _wrap(part, _Real.new, (r, s) => r is VideosRoute);
    await tester.pumpWidget(
      MaterialApp(home: m.screenFor(const VideosRoute(), s)!),
    );
    await tester.pump();
    await tester.pump();
    expect((s.nav as FakeNavigator).last, homeRoute);
  });

  testWidgets('a screen opened before its library arrived keeps its State', (
    tester,
  ) async {
    final s = await services();
    final done = Completer<void>();
    final part = DeferredPart(() => done.future);
    final m = _wrap(
      part,
      _RealStateful.new,
      (r, s) => r is ReviewRoute,
      tabId: 'real',
    );
    Widget app() => MaterialApp(
      home: Column(
        children: [
          Expanded(child: m.screenFor(const ReviewRoute(), s)!),
          Expanded(child: Builder(builder: m.tab(s)!.builder)),
        ],
      ),
    );
    await tester.pumpWidget(app());
    expect(find.byType(_Counter), findsNothing);
    done.complete();
    await tester.pump();
    await tester.pump();
    final first = tester.stateList<State>(find.byType(_Counter)).toList();
    expect(first, hasLength(2));

    // A fresh screenFor and tab in the same place: the same States.
    await tester.pumpWidget(app());
    final second = tester.stateList<State>(find.byType(_Counter)).toList();
    expect(second, hasLength(2));
    expect(identical(second[0], first[0]), isTrue);
    expect(identical(second[1], first[1]), isTrue);

    // Loaded: still wrapped, for the screen and for the tab.
    expect(
      m.screenFor(const ReviewRoute(), s)!.runtimeType.toString(),
      '_DeferredScreen',
    );
    expect(
      m
          .tab(s)!
          .builder(tester.element(find.byType(Column)))
          .runtimeType
          .toString(),
      '_DeferredScreen',
    );
    expect(m.tab(s)!.id, 'real');
    expect(m.screenFor(const VideosRoute(), s), isNull);
  });
}
