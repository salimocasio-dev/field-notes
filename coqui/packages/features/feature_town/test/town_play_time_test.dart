import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_play_time.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  Future<void> ensureZoomedOut(WidgetTester tester) async {
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    if (state.currentVisualBundle!.is3dRoom) {
      state.setCameraZoom(1);
      await tester.pump();
    }
  }

  Future<void> advanceClockAndPump(
    WidgetTester tester,
    FakeClock clock,
    Duration total, {
    Duration step = const Duration(seconds: 15),
  }) async {
    var remaining = total;
    while (remaining > Duration.zero) {
      final chunk = remaining > step ? step : remaining;
      clock.advance(chunk);
      await tester.pump(chunk);
      remaining -= chunk;
    }
  }

  group('TownPlayTimeCounter', () {
    test('counts nothing before visible or before first interaction', () {
      final clock = FakeClock();
      final counter = TownPlayTimeCounter(clock.nowMs);

      expect(counter.visible, isFalse);
      expect(counter.running, isFalse);
      expect(counter.playedMs, 0);

      counter.recordActivity();
      clock.advance(const Duration(minutes: 2));
      expect(counter.running, isFalse);
      expect(counter.playedMs, 0);
      expect(counter.takeMinutes(), 0.0);

      counter.setVisible(true);
      expect(counter.visible, isTrue);
      expect(counter.running, isFalse);
      clock.advance(const Duration(minutes: 5));
      expect(counter.playedMs, 0);
      expect(counter.takeMinutes(), 0.0);
    });

    test('3 minutes of play with taps every 45s adds 3.0 minutes', () {
      final clock = FakeClock();
      final counter = TownPlayTimeCounter(clock.nowMs)..setVisible(true);

      counter.recordActivity();
      for (var i = 0; i < 4; i++) {
        clock.advance(const Duration(seconds: 45));
        counter.recordActivity();
      }

      expect(counter.playedMs, 180000);
      expect(counter.takeMinutes(), closeTo(3.0, 1e-9));
      expect(counter.running, isTrue);
    });

    test('10 idle minutes (and 60 idle minutes) after a tap adds 1.0 minute; zero taps adds 0.0', () {
      final clock1 = FakeClock();
      final counter1 = TownPlayTimeCounter(clock1.nowMs)..setVisible(true);
      counter1.recordActivity();
      clock1.advance(const Duration(minutes: 10));
      expect(counter1.running, isFalse);
      expect(counter1.playedMs, 60000);
      expect(counter1.takeMinutes(), closeTo(1.0, 1e-9));

      final clock2 = FakeClock();
      final counter2 = TownPlayTimeCounter(clock2.nowMs)..setVisible(true);
      counter2.recordActivity();
      clock2.advance(const Duration(minutes: 60));
      expect(counter2.running, isFalse);
      expect(counter2.playedMs, 60000);
      expect(counter2.takeMinutes(), closeTo(1.0, 1e-9));

      final clock3 = FakeClock();
      final counter3 = TownPlayTimeCounter(clock3.nowMs)..setVisible(true);
      clock3.advance(const Duration(minutes: 10));
      expect(counter3.playedMs, 0);
      expect(counter3.takeMinutes(), 0.0);
    });

    test('resuming taps after an idle gap does not count the idle gap', () {
      final clock = FakeClock();
      final counter = TownPlayTimeCounter(clock.nowMs)..setVisible(true);

      counter.recordActivity();
      clock.advance(const Duration(minutes: 10));
      counter.recordActivity();
      clock.advance(const Duration(seconds: 30));

      expect(counter.playedMs, 90000);
      expect(counter.takeMinutes(), closeTo(1.5, 1e-9));
    });

    test(
      'takeMinutes() empties pending minutes while window keeps running',
      () {
        final clock = FakeClock();
        final counter = TownPlayTimeCounter(clock.nowMs)..setVisible(true);

        counter.recordActivity();
        clock.advance(const Duration(seconds: 30));
        expect(counter.takeMinutes(), closeTo(0.5, 1e-9));
        expect(counter.running, isTrue);
        expect(counter.takeMinutes(), 0.0);

        clock.advance(const Duration(seconds: 15));
        expect(counter.takeMinutes(), closeTo(0.25, 1e-9));
        expect(counter.playedMs, 45000);
      },
    );

    test('setVisible(false) tallies active time up to hide and ignores hidden activity', () {
      final clock = FakeClock();
      final counter = TownPlayTimeCounter(clock.nowMs)..setVisible(true);

      counter.recordActivity();
      clock.advance(const Duration(seconds: 20));
      counter.setVisible(false);

      expect(counter.visible, isFalse);
      expect(counter.running, isFalse);
      expect(counter.playedMs, 20000);

      clock.advance(const Duration(minutes: 2));
      counter.recordActivity();
      clock.advance(const Duration(seconds: 30));
      expect(counter.playedMs, 20000);
      expect(counter.takeMinutes(), closeTo(20000 / 60000, 1e-9));
    });

    test('clock going backwards counts nothing', () {
      final clock = FakeClock();
      final counter = TownPlayTimeCounter(clock.nowMs)..setVisible(true);

      counter.recordActivity();
      clock.advance(const Duration(seconds: 15));
      expect(counter.takeMinutes(), closeTo(0.25, 1e-9));

      clock.now -= 30000;
      expect(counter.running, isFalse);
      expect(counter.playedMs, 15000);
      expect(counter.takeMinutes(), 0.0);
    });
  });

  group('TownPlayTimeTracker widget integration', () {
    testWidgets(
      'three minutes of play with taps in a room adds 3 minutes and no streak day',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        await ensureZoomedOut(tester);

        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        for (var i = 0; i < 4; i++) {
          await advanceClockAndPump(tester, clock, const Duration(seconds: 45));
          await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(progress.minutes, closeTo(3.0, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets(
      'periodic flush records 0.5 minutes after 30s without leaving the room',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        await ensureZoomedOut(tester);

        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        expect(progress.minutes, 0.0);

        await advanceClockAndPump(tester, clock, const Duration(seconds: 30));

        expect(progress.minutes, closeTo(0.5, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets(
      'ten idle minutes after one tap adds at most 1.0 minute; zero taps adds 0.0',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        await ensureZoomedOut(tester);

        // Zero taps, 10 idle minutes -> 0.0
        await advanceClockAndPump(tester, clock, const Duration(minutes: 10));
        expect(progress.minutes, 0.0);
        expect(progress.streak, 0);

        // One tap, then 10 idle minutes -> 1.0
        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        await advanceClockAndPump(tester, clock, const Duration(minutes: 10));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(progress.minutes, lessThanOrEqualTo(1.0));
        expect(progress.minutes, closeTo(1.0, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets(
      'leaving a room via onOpenMap and unmount flushes immediately',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final store = FakeKeyValueStore();
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          townStore: store,
          reduceMotion: true,
        );
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultAppearance,
          clock: clock,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Tap stage in initial room, advance 20s (before 30s periodic flush), then leave to map.
        await tester.tap(find.byKey(TownRoomKeys.stagePixelViewKey));
        await tester.pump();
        await advanceClockAndPump(tester, clock, const Duration(seconds: 20));
        expect(progress.minutes, 0.0);

        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);
        expect(progress.minutes, closeTo(20 / 60, 1e-9));
        expect(progress.streak, 0);

        // Now back to room and unmount directly after 10s of activity.
        await tapWidget(tester, find.byKey(TownMapKeys.backToRoomKey));
        expect(find.byType(TownRoomScreen), findsOneWidget);
        await tester.tap(find.byKey(TownRoomKeys.stagePixelViewKey));
        await tester.pump();
        await advanceClockAndPump(tester, clock, const Duration(seconds: 10));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(progress.minutes, closeTo(30 / 60, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets(
      'TownMapScreen adds learning minutes without streak day and flushes on leave',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine();
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownMapScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        await tester.tap(find.byKey(TownMapKeys.buildingCardKey('home')));
        await tester.pump();
        await advanceClockAndPump(tester, clock, const Duration(seconds: 25));
        expect(progress.minutes, 0.0);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(progress.minutes, closeTo(25 / 60, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets('backgrounding flushes and pauses counting', (tester) async {
      setPhoneViewport(tester);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
        ),
      );
      final services = makeRoomServices(
        engine: engine,
        progress: progress,
        clock: clock,
        reduceMotion: true,
      );

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();
      await ensureZoomedOut(tester);

      await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
      await advanceClockAndPump(tester, clock, const Duration(seconds: 20));
      expect(progress.minutes, 0.0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(progress.minutes, closeTo(20 / 60, 1e-9));

      // Advancing 10 min while paused adds nothing.
      await advanceClockAndPump(tester, clock, const Duration(minutes: 10));
      expect(progress.minutes, closeTo(20 / 60, 1e-9));

      // Resuming without tapping adds nothing even after 10 min.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await advanceClockAndPump(tester, clock, const Duration(minutes: 10));
      expect(progress.minutes, closeTo(20 / 60, 1e-9));
      expect(progress.streak, 0);
    });

    testWidgets(
      'switching away via TickerMode(enabled: false) flushes and pauses',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        final tickerEnabled = ValueNotifier<bool>(true);
        addTearDown(tickerEnabled.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<bool>(
            valueListenable: tickerEnabled,
            builder: (context, enabled, _) => TickerMode(
              enabled: enabled,
              child: wrapRoom(
                TownRoomScreen(services: services, spritePack: spritePack),
              ),
            ),
          ),
        );
        await tester.pump();
        await ensureZoomedOut(tester);

        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        await advanceClockAndPump(tester, clock, const Duration(seconds: 20));
        expect(progress.minutes, 0.0);

        tickerEnabled.value = false;
        await tester.pump();
        expect(progress.minutes, closeTo(20 / 60, 1e-9));

        await advanceClockAndPump(tester, clock, const Duration(minutes: 10));
        expect(progress.minutes, closeTo(20 / 60, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets('speech and choice answers count as active play', (
      tester,
    ) async {
      setPhoneViewport(tester);
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final speech = FakeSpeechListener(results: const ['pan'], instant: true);
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
          activePrompt: TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: 'don_rafa',
            text: '¿Qué quieres hoy?',
            dueWordId: 'pan',
          ),
        ),
        onDispatch: (cmd, eng) {
          if (cmd is SubmitSpeech) {
            return const TownSpeechOutcomeEvent(
              targetWordId: 'pan',
              kind: TownSpeechOutcomeKind.accepted,
              responseText: 'Aquí tienes.',
            );
          }
          if (cmd is SubmitListeningPick) {
            return const TownListeningOutcomeEvent(
              targetWordId: 'pan',
              pickedItemId: 'pan',
              correct: true,
            );
          }
          return const TownNoOpEvent();
        },
      );
      final services = makeRoomServices(
        engine: engine,
        progress: progress,
        clock: clock,
        speech: speech,
        reduceMotion: true,
      );

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();
      await ensureZoomedOut(tester);

      await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
      await advanceClockAndPump(tester, clock, const Duration(seconds: 40));

      engine.emitSnapshot(
        copyTownSnapshot(
          engine.state,
          activePrompt: TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'don_rafa',
            text: '¿Dónde está el pan?',
            dueWordId: 'pan',
            options: const [
              TownPromptOption(id: 'pan', label: 'el pan', itemId: 'pan'),
              TownPromptOption(id: 'agua', label: 'el agua', itemId: 'agua'),
            ],
          ),
        ),
      );
      await tester.pump();

      await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
      await advanceClockAndPump(tester, clock, const Duration(seconds: 20));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(progress.minutes, closeTo(1.0, 1e-9));
      expect(progress.streak, 0);
    });

    testWidgets('quiet reply options count as active play', (tester) async {
      setPhoneViewport(tester);
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
          learnerLevel: CefrLevel.a2,
          quietMode: true,
          activePrompt: TownActivePrompt(
            kind: TownPromptKind.quietChoice,
            speakerId: 'don_rafa',
            text: '¿Qué quieres hoy?',
            dueWordId: 'pan',
            allowQuietBubbles: true,
            options: const [
              TownPromptOption(id: 'opt_a', label: 'el pan'),
              TownPromptOption(id: 'opt_b', label: 'el agua'),
            ],
          ),
        ),
        onDispatch: (cmd, eng) {
          if (cmd is SubmitQuietBubble) {
            return TownQuietReplyEvent(
              optionId: cmd.optionId,
              text: cmd.optionId,
            );
          }
          return const TownNoOpEvent();
        },
      );
      final services = makeRoomServices(
        engine: engine,
        progress: progress,
        clock: clock,
        reduceMotion: true,
      );

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();

      await tapWidget(
        tester,
        find.byKey(TownQuietReplyBubbles.optionKey('opt_a')),
      );
      await advanceClockAndPump(tester, clock, const Duration(seconds: 20));
      await tapWidget(
        tester,
        find.byKey(TownQuietReplyBubbles.optionKey('opt_a')),
      );
      await advanceClockAndPump(tester, clock, const Duration(seconds: 25));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(progress.minutes, closeTo(45 / 60, 1e-9));
      expect(progress.streak, 0);
    });

    testWidgets('TownMapScreen TickerMode(enabled: false) flushes and pauses', (
      tester,
    ) async {
      setPhoneViewport(tester);
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final engine = FakeTownEngine();
      final services = makeRoomServices(
        engine: engine,
        progress: progress,
        clock: clock,
        reduceMotion: true,
      );

      final tickerEnabled = ValueNotifier<bool>(true);
      addTearDown(tickerEnabled.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: tickerEnabled,
          builder: (context, enabled, _) => TickerMode(
            enabled: enabled,
            child: wrapRoom(
              TownMapScreen(services: services, spritePack: spritePack),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(TownMapKeys.buildingCardKey('home')));
      await tester.pump();
      await advanceClockAndPump(tester, clock, const Duration(seconds: 15));
      expect(progress.minutes, 0.0);

      tickerEnabled.value = false;
      await tester.pump();
      expect(progress.minutes, closeTo(15 / 60, 1e-9));

      await advanceClockAndPump(tester, clock, const Duration(minutes: 5));
      expect(progress.minutes, closeTo(15 / 60, 1e-9));
      expect(progress.streak, 0);
    });

    testWidgets('noRoomAvailable fallback adds zero minutes', (tester) async {
      setPhoneViewport(tester);
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final services = fakeServices(progress: progress, clock: clock);

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();

      await tester.tap(find.byType(TownRoomScreen));
      await advanceClockAndPump(tester, clock, const Duration(minutes: 2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(progress.minutes, 0.0);
      expect(progress.streak, 0);
    });

    testWidgets(
      'room switch via engine snapshot flushes previous room minutes',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.parts.host.recordPlayActivity();
        await advanceClockAndPump(tester, clock, const Duration(seconds: 20));
        expect(progress.minutes, 0.0);

        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
        );
        await tester.pump();

        expect(progress.minutes, closeTo(20 / 60, 1e-9));
        expect(progress.streak, 0);
      },
    );

    testWidgets('keyboard shortcuts in TownRoomScreen count as active play', (
      tester,
    ) async {
      setPhoneViewport(tester);
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
        ),
      );
      final services = makeRoomServices(
        engine: engine,
        progress: progress,
        clock: clock,
        reduceMotion: true,
      );

      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump();
      await advanceClockAndPump(tester, clock, const Duration(seconds: 20));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(progress.minutes, closeTo(20 / 60, 1e-9));
      expect(progress.streak, 0);
    });

    testWidgets(
      'Character creator (first-entry and edit mode) adds zero learning minutes',
      (tester) async {
        setPhoneViewport(tester);
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final store = FakeKeyValueStore();
        final engine = FakeTownEngine();
        final services = makeRoomServices(
          engine: engine,
          progress: progress,
          clock: clock,
          townStore: store,
          reduceMotion: true,
        );

        // 1. First-entry creator mode (no saved character yet)
        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        await tapWidget(tester, find.byKey(CharacterCreatorScreen.turnLeftKey));
        await advanceClockAndPump(tester, clock, const Duration(minutes: 2));
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.turnRightKey),
        );
        await advanceClockAndPump(tester, clock, const Duration(minutes: 2));

        expect(progress.minutes, 0.0);
        expect(progress.streak, 0);

        // 2. Edit-creator mode via CharacterCreatorScreen(isEditMode: true)
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        await tester.pumpWidget(
          wrapRoom(
            CharacterCreatorScreen(
              services: services,
              learnerLevel: CefrLevel.a1,
              initialAppearance: CreatorCatalog.defaultAppearance,
              isEditMode: true,
              spritePack: spritePack,
              onSaved: (_) {},
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        await tapWidget(tester, find.byKey(CharacterCreatorScreen.turnLeftKey));
        await advanceClockAndPump(tester, clock, const Duration(minutes: 3));
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.turnRightKey),
        );
        await advanceClockAndPump(tester, clock, const Duration(minutes: 1));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(progress.minutes, 0.0);
        expect(progress.streak, 0);
      },
    );
  });

  group('TownPlayTimeTracker unit', () {
    testWidgets('updateServices flushes to old store before switching', (
      tester,
    ) async {
      final clock1 = FakeClock(1000);
      final progress1 = FakeProgressStore(clock: clock1);
      final clock2 = FakeClock(50000);
      final progress2 = FakeProgressStore(clock: clock2);

      final tracker = TownPlayTimeTracker(progress: progress1, clock: clock1)
        ..setScreenVisible(true);
      addTearDown(tracker.dispose);

      tracker.recordActivity();
      clock1.advance(const Duration(seconds: 30));
      tracker.updateServices(progress: progress2, clock: clock2);

      expect(progress1.minutes, closeTo(0.5, 1e-9));
      expect(progress2.minutes, 0.0);

      tracker.recordActivity();
      clock2.advance(const Duration(seconds: 15));
      tracker.flush();

      expect(progress1.minutes, closeTo(0.5, 1e-9));
      expect(progress2.minutes, closeTo(0.25, 1e-9));
    });
  });
}
