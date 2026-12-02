import 'dart:convert';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:app/src/addresses.dart';
import 'package:app/src/app.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_bench_metrics.dart';
import 'package:app/src/town_bench_scene.dart';
import 'package:app/src/town_bench_screen.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart'
    show PixelFrameMetrics, PixelView;
import 'package:feature_profile/feature_profile.dart' show WelcomeGate;
import 'package:flutter/services.dart'
    show Clipboard, SystemChannels, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  group('town bench gating & switches', () {
    test(
      'townBenchAllowed gates off production builds without opt-in flags',
      () {
        const bare = AppSwitches();
        expect(
          townBenchAllowed(
            switches: bare,
            build: '42',
            forceTestSwitches: false,
            forceTownBench: false,
          ),
          isFalse,
        );
        expect(
          townBenchAllowed(
            switches: bare,
            build: 'dev',
            forceTestSwitches: false,
            forceTownBench: false,
          ),
          isTrue,
        );
        expect(
          townBenchAllowed(
            switches: bare,
            build: '42',
            forceTestSwitches: true,
            forceTownBench: false,
          ),
          isTrue,
        );
        expect(
          townBenchAllowed(
            switches: bare,
            build: '42',
            forceTestSwitches: false,
            forceTownBench: true,
          ),
          isTrue,
        );
        expect(
          townBenchAllowed(
            switches: AppSwitches.fromQuery(const {'perf': '1'}),
            build: '42',
            forceTestSwitches: false,
            forceTownBench: false,
          ),
          isTrue,
        );
        expect(
          townBenchAllowed(
            switches: AppSwitches.fromQuery(const {'bench': '1'}),
            build: '42',
            forceTestSwitches: false,
            forceTownBench: false,
          ),
          isTrue,
        );
      },
    );

    test('TownBenchConfig.fromQuery parses defaults and clamps overrides', () {
      final defaults = TownBenchConfig.fromQuery(const {});
      expect(defaults.durationMs, 180000);
      expect(defaults.toggleIntervalMs, 10000);
      expect(defaults.travelDurationMs, 750);
      expect(defaults.targetFps, 14);
      expect(defaults.autoStart, isFalse);

      final custom = TownBenchConfig.fromQuery(const {
        'duration': '30',
        'toggle': '5',
        'travel': '800',
        'autostart': '1',
      });
      expect(custom.durationMs, 30000);
      expect(custom.toggleIntervalMs, 5000);
      expect(custom.travelDurationMs, 800);
      expect(custom.autoStart, isTrue);

      final clamped = TownBenchConfig.fromQuery(const {
        'duration': '9999',
        'toggle': '-4',
        'travel': '10',
      });
      expect(clamped.durationMs, 600000);
      expect(clamped.toggleIntervalMs, 10000);
      expect(clamped.travelDurationMs, 50);
    });

    testWidgets(
      'CoquiApp redirects /dev/town-bench to /tab/map when allowTownBench is false',
      (tester) async {
        final app = TestApp(tester);
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        app.spaces = Spaces({progressKey: seed('curso')});
        app.speech = FakeSpeechListener();
        app.call = FakeCallSession();
        addTearDown(app.call.dispose);

        await tester.pumpWidget(
          CoquiApp(
            platform: app.platform(),
            switches: const AppSwitches(),
            initialLocation: townBenchPath,
            allowTownBench: false,
          ),
        );
        await app.settle(rounds: 10);

        expect(find.byType(TownBenchScreen), findsNothing);
        expect(app.tabBarShown, isTrue);
        expect(app.selectedTab, 'map');
        expect(findShellTab('map'), findsOneWidget);
      },
    );

    testWidgets(
      'CoquiApp opens TownBenchScreen directly without WelcomeGate when allowTownBench is true',
      (tester) async {
        final app = TestApp(tester);
        tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        app.spaces = Spaces();
        app.speech = FakeSpeechListener();
        app.call = FakeCallSession();
        addTearDown(app.call.dispose);

        await tester.pumpWidget(
          CoquiApp(
            platform: app.platform(),
            switches: const AppSwitches(),
            initialLocation: townBenchPath,
            allowTownBench: true,
          ),
        );
        await tester.pump();

        expect(find.byType(TownBenchScreen), findsOneWidget);
        expect(find.byKey(TownBenchKeys.startButton), findsOneWidget);
        expect(find.byType(WelcomeGate), findsNothing);
        expect(find.byType(NocheTabBar), findsNothing);
      },
    );
  });

  group('TownBenchRecorder & Gate #2 criteria', () {
    const config = TownBenchConfig(
      durationMs: 180000,
      toggleIntervalMs: 10000,
      travelDurationMs: 750,
      targetFps: 14,
    );
    const platform = TownBenchPlatformInfo(
      isWeb: false,
      targetPlatform: 'android',
      build: 'dev',
      devicePixelRatio: 2.625,
      viewportWidth: 412.0,
      viewportHeight: 915.0,
    );

    TownBenchRecorder seedValidRecorder({
      double tickMs = 4.2,
      double uploadMs = 2.1,
      double frameSpanMs = 14.0,
      double frameGapMs = 16.7,
    }) {
      final r = TownBenchRecorder()..markTravelStarted();
      r.recordRoomBake(
        stateKey: 'manana-shut-0',
        durationMs: 22.5,
        isCached: false,
      );
      r.recordRoomBake(
        stateKey: 'manana-shut-0',
        durationMs: 0.3,
        isCached: true,
      );
      r.markPlayStarted();
      for (var i = 0; i < 20; i++) {
        r.recordTickCompute(tickMs);
        r.recordUpload(PixelFrameMetrics(tickMs: 71.4, uploadMs: uploadMs));
        r.recordFrameTiming(
          buildMs: 1.5,
          rasterMs: 4.5,
          totalSpanMs: frameSpanMs,
        );
        r.recordPlayFrameGap(frameGapMs);
      }
      r.recordOverlayToggle();
      return r;
    }

    test('passes at exact Gate #2 limits and round-trips JSON report', () {
      final r = seedValidRecorder(
        tickMs: 8.0,
        uploadMs: 100.0,
        frameSpanMs: 100.0,
        frameGapMs: 100.0,
      );
      final report = r.buildReport(
        config: config,
        platform: platform,
        elapsedMs: 180000,
      );

      expect(report.p95TickMs, 8.0);
      expect(report.p95TickPassed, isTrue);
      expect(report.maxPlayPauseMs, 100.0);
      expect(report.maxPlayPausePassed, isTrue);
      expect(report.firstBakeHiddenInTravel, isTrue);
      expect(report.passed, isTrue);

      final decoded = jsonDecode(report.toPrettyJson()) as Map<String, dynamic>;
      expect(decoded['schema_version'], 1);
      expect(decoded['bench'], 'town_phone_speed_gate_2');
      expect(decoded['room'], 'colmado_dentro');
      expect(decoded['overlay_toggles'], 1);

      final criteria = decoded['criteria'] as Map<String, dynamic>;
      expect(criteria['p95_tick_ms'], 8.0);
      expect(criteria['p95_tick_limit_ms'], 8.0);
      expect(criteria['p95_tick_passed'], isTrue);
      expect(criteria['max_play_pause_ms'], 100.0);
      expect(criteria['max_play_pause_limit_ms'], 100.0);
      expect(criteria['max_play_pause_passed'], isTrue);
      expect(criteria['first_bake_hidden_in_travel'], isTrue);
      expect(criteria['passed'], isTrue);

      final series = decoded['series'] as Map<String, dynamic>;
      expect((series['tick_compute_ms'] as Map)['count'], 20);
      expect((series['texture_upload_ms'] as Map)['count'], 20);
      expect((series['frame_timings_ms'] as Map)['count'], 20);
      final bake = series['room_bake_ms'] as Map<String, dynamic>;
      expect(bake['first_bake_ms'], 22.5);
      expect(bake['cached_bake_ms'], 0.3);
      expect(bake['bakes_during_play'], 0);
    });

    test('fails when p95 tick exceeds 8.0 ms', () {
      final r = seedValidRecorder(tickMs: 8.01);
      final report = r.buildReport(
        config: config,
        platform: platform,
        elapsedMs: 180000,
      );
      expect(report.p95TickPassed, isFalse);
      expect(report.passed, isFalse);
    });

    test('fails when max play pause exceeds 100.0 ms', () {
      final r = seedValidRecorder(frameGapMs: 100.1);
      final report = r.buildReport(
        config: config,
        platform: platform,
        elapsedMs: 180000,
      );
      expect(report.maxPlayPauseMs, 100.1);
      expect(report.maxPlayPausePassed, isFalse);
      expect(report.passed, isFalse);
    });

    test(
      'fails when a cold bake happens during play or none happened in travel',
      () {
        final bakeDuringPlay = seedValidRecorder();
        bakeDuringPlay.recordRoomBake(
          stateKey: 'tarde-open-1',
          durationMs: 18.0,
          isCached: false,
        );
        final playReport = bakeDuringPlay.buildReport(
          config: config,
          platform: platform,
          elapsedMs: 180000,
        );
        expect(playReport.bakesDuringPlay, 1);
        expect(playReport.firstBakeHiddenInTravel, isFalse);
        expect(playReport.passed, isFalse);

        final noTravelBake = TownBenchRecorder()
          ..markTravelStarted()
          ..markPlayStarted()
          ..recordTickCompute(2.0);
        final noBakeReport = noTravelBake.buildReport(
          config: config,
          platform: platform,
          elapsedMs: 1000,
        );
        expect(noBakeReport.firstBakeHiddenInTravel, isFalse);
        expect(noBakeReport.passed, isFalse);
      },
    );

    test('fails when tick series is empty', () {
      final empty = TownBenchRecorder()
        ..markTravelStarted()
        ..recordRoomBake(
          stateKey: 'manana-shut-0',
          durationMs: 12,
          isCached: false,
        )
        ..markPlayStarted();
      final report = empty.buildReport(
        config: config,
        platform: platform,
        elapsedMs: 0,
      );
      expect(report.p95TickPassed, isFalse);
      expect(report.maxPlayPausePassed, isFalse);
      expect(report.passed, isFalse);
    });
  });

  group('TownBenchRunner & TownBenchScreen on real mostrador', () {
    test('TownBenchRunner real-stopwatch sanity check on mostrador', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final runner = TownBenchRunner(bundle: rootBundle);
      addTearDown(runner.dispose);

      final recorder = TownBenchRecorder()..markTravelStarted();
      await runner.init();
      runner.prebakeDuringTravel(recorder);
      runner.renderInitialFrame();

      final initialPositions = List.of(runner.actorPositions);
      expect(initialPositions, hasLength(4));

      recorder.markPlayStarted();
      for (var i = 0; i < 16; i++) {
        runner.stepTick(
          elapsedPlayMs: i * 100,
          toggleIntervalMs: 500,
          recorder: recorder,
        );
      }

      for (var i = 0; i < 4; i++) {
        expect(runner.actorPositions[i], isNot(initialPositions[i]));
      }
      expect(runner.signRects, hasLength(1));
      expect(runner.signRects.single.visible, isTrue);

      final report = recorder.buildReport(
        config: const TownBenchConfig(
          durationMs: 1600,
          toggleIntervalMs: 500,
          travelDurationMs: 120,
        ),
        platform: const TownBenchPlatformInfo(
          isWeb: false,
          targetPlatform: 'linux',
          build: 'dev',
          devicePixelRatio: 2.0,
          viewportWidth: 390,
          viewportHeight: 844,
        ),
        elapsedMs: 1600,
      );

      expect(report.firstBakeMs, greaterThan(0));
      expect(report.cachedBakeMs, lessThan(report.firstBakeMs));
      expect(report.bakesDuringPlay, 0);
      expect(report.firstBakeHiddenInTravel, isTrue);
      expect(report.overlayToggles, 3);
      expect(report.tickCompute.count, 16);
    });

    testWidgets(
      'TownBenchScreen runs travel pre-bake, 14 fps mostrador loop, sign overlay, FrameTiming, and copies valid Gate #2 JSON',
      (tester) async {
        tester.view.physicalSize = const Size(390 * 2.0, 844 * 2.0);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        String? copiedClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedClipboard = args['text'] as String?;
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        var nowUs = 1000000;
        int nextNowMicros() => nowUs += 1200;

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: TownBenchScreen(
              bundle: rootBundle,
              appInfo: FakeAppInfo(build: 'dev'),
              config: const TownBenchConfig(
                durationMs: 2500,
                toggleIntervalMs: 800,
                travelDurationMs: 120,
                targetFps: 14,
              ),
              debugNowMicros: nextNowMicros,
              debugFrameTimingFilter: (t) =>
                  t.timestampInMicroseconds(FramePhase.vsyncStart) < 10000000,
            ),
          ),
        );

        expect(find.byKey(TownBenchKeys.startButton), findsOneWidget);
        await tester.tap(find.byKey(TownBenchKeys.startButton));
        await tester.pump();

        expect(find.byKey(TownBenchKeys.travelOverlay), findsOneWidget);

        // Pump through travel + cold pre-bake until play stage mounts.
        for (var i = 0; i < 40; i++) {
          if (find.byKey(TownBenchKeys.pixelStage).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }

        expect(find.byKey(TownBenchKeys.pixelStage), findsOneWidget);
        expect(find.byType(PixelView), findsOneWidget);
        expect(find.byKey(TownBenchKeys.signOverlay), findsOneWidget);
        expect(find.text('OPEN · SHOP'), findsOneWidget);

        // Step 14 fps play ticks and emit real FrameTiming reports until completion.
        var frameNumber = 1;
        for (var i = 0; i < 200; i++) {
          if (find.byKey(TownBenchKeys.summaryCard).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          if (i % 2 == 0) {
            tester.binding.platformDispatcher.onReportTimings?.call([
              FrameTiming(
                vsyncStart: frameNumber * 16000,
                buildStart: frameNumber * 16000,
                buildFinish: frameNumber * 16000 + 900,
                rasterStart: frameNumber * 16000 + 1000,
                rasterFinish: frameNumber * 16000 + 3800,
                rasterFinishWallTime: frameNumber * 16000 + 3800,
                layerCacheCount: 0,
                layerCacheBytes: 0,
                pictureCacheCount: 0,
                pictureCacheBytes: 0,
                frameNumber: frameNumber,
              ),
            ]);
            frameNumber++;
          }
        }

        expect(find.byKey(TownBenchKeys.summaryCard), findsOneWidget);
        expect(find.byKey(TownBenchKeys.verdictBadge), findsOneWidget);
        expect(find.text('PASS'), findsOneWidget);
        expect(find.byKey(TownBenchKeys.jsonPreview), findsOneWidget);

        await tester.ensureVisible(find.byKey(TownBenchKeys.copyJsonButton));
        await tester.tap(find.byKey(TownBenchKeys.copyJsonButton));
        await tester.pump();

        expect(find.byKey(TownBenchKeys.copiedLabel), findsOneWidget);
        expect(copiedClipboard, isNotNull);

        // Verify Clipboard.getData was not needed; decode copied JSON directly.
        final decoded = jsonDecode(copiedClipboard!) as Map<String, dynamic>;
        final criteria = decoded['criteria'] as Map<String, dynamic>;
        expect(criteria['p95_tick_ms'], lessThanOrEqualTo(8.0));
        expect(criteria['max_play_pause_ms'], lessThanOrEqualTo(100.0));
        expect(criteria['first_bake_hidden_in_travel'], isTrue);
        expect(criteria['passed'], isTrue);

        expect(decoded['overlay_toggles'] as int, greaterThanOrEqualTo(2));

        final series = decoded['series'] as Map<String, dynamic>;
        final tickSeries = series['tick_compute_ms'] as Map<String, dynamic>;
        final uploadSeries =
            series['texture_upload_ms'] as Map<String, dynamic>;
        final frameSeries = series['frame_timings_ms'] as Map<String, dynamic>;
        final bakeSeries = series['room_bake_ms'] as Map<String, dynamic>;

        expect(tickSeries['count'] as int, greaterThan(0));
        expect(uploadSeries['count'] as int, greaterThan(0));
        expect(frameSeries['count'] as int, greaterThan(0));
        expect(bakeSeries['first_bake_ms'] as num, greaterThan(0));
        expect(bakeSeries['cached_bake_ms'] as num, greaterThanOrEqualTo(0));
        expect(bakeSeries['bakes_during_play'], 0);

        // Ensure Clipboard symbol import is intentionally exercised if needed.
        expect(Clipboard.kTextPlain, 'text/plain');
      },
    );
  });
}
