import 'dart:async';
import 'dart:convert';

import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../town_porch_helpers.dart';
import '../town_room_test_helpers.dart';

typedef PumpHouseRoom = Future<TownRoomScreenState> Function(
  WidgetTester tester,
  FamilyHouseState state, {
  FakeSpeechListener? speech,
  FakeKeyValueStore? storage,
  FakeTownEngine? engine,
  FakeProgressStore? progress,
  FakeClock? clock,
  FakeClipPlayer? clips,
  int frames,
});

class _HoldClip extends FakeClipPlayer {
  final gate = Completer<bool>();
  @override
  Future<bool> play(String clipId, {Duration? limit}) => gate.future;
}

FamilyHouseState _at(FamilyHouseStep step) => FamilyHouseState()
  ..quest = step.questNumber
  ..step = step
  ..abuelaAt = 'porch'
  ..abuelaSpot = 'guest_abuela_spot'
  ..mamaFrontSpot = 'mama_serving_spot';

Map<String, dynamic> _saved(FakeKeyValueStore store) =>
    jsonDecode(store.read(TownSaveStore.tipsKey)!) as Map<String, dynamic>;

void _tip(String? text) {
  expect(
    find.text(TownWording.skipTips),
    text == null ? findsNothing : findsOneWidget,
  );
  if (text != null) {
    expect(find.textContaining(text, findRichText: true), findsOneWidget);
  }
}

Future<void> _tick(WidgetTester tester, [int ms = 300]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(TownWording.closeTip));
  await tester.pump();
  _tip(null);
}

Future<void> _help(WidgetTester tester) async {
  await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
  await tester.pumpAndSettle();
  _tip(null);
  await tester.tap(find.text(TownWording.howItWorks));
  await tester.pumpAndSettle();
  for (final line in TownWording.instructions) {
    expect(find.text(line), findsOneWidget);
  }
}

Future<void> _exit(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(TownWording.closeLabel).last);
  await tester.pumpAndSettle();
}

void firstQuestTipCases(PumpHouseRoom pump) {
  const first = FamilyHouseStep.q1TapWindow;
  const second = FamilyHouseStep.q1TapWindowAgain;
  const water = FamilyHouseStep.q3PickWater1;
  const juice = FamilyHouseStep.q4PickJuice;
  const thirst = FamilyHouseStep.q6NeedThirst;
  const bed = FamilyHouseStep.q15SleepBed;

  testWidgets(
    'heart glows immediately, delay, Skip, stray tap and one idle greeting',
    (tester) async {
      final storage = FakeKeyValueStore();
      final speech = FakeSpeechListener();
      final state = await pump(
        tester,
        FamilyHouseState(),
        storage: storage,
        speech: speech,
        frames: 0,
      );
      expect(
        state.activeScript!.highlightTargetId,
        state.activeScript!.companionId,
      );
      await _tick(tester, 599);
      _tip(null);
      await _tick(tester, 1);
      _tip('Tap her.');
      await tester.tap(find.text(TownWording.skipTips));
      await _tick(tester, 2999);
      _tip(null);
      expect(find.bySemanticsLabel(TownWording.tipsOff), findsOneWidget);
      await _tick(tester, 1);
      expect(find.bySemanticsLabel(TownWording.tipsOff), findsNothing);
      expect(state.activeScript!.activeNeedCue, isNotNull);
      await tester.tapAt(const Offset(75, 240));
      await _tick(tester, 9900);
      expect(state.activeScript!.activeNeedCue, isNotNull);
      await _tick(tester, 100);
      expect(state.activeScript!.activeNeedCue, isNull);
      expect(state.parts.session.idleEscalationStage, 0);
      await _tick(tester);
      expect(state.activeScript!.speechPrompt, isNotNull);
      expect(speech.listens, isEmpty);
      _tip(null);
      await pump(tester, FamilyHouseState(), storage: storage);
      expect(_saved(storage)['enabled'], isFalse);
      _tip(null);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('narrow screen can place the greeting above the heart', (
    tester,
  ) async {
    await pump(tester, FamilyHouseState(), frames: 0);
    tester.view.physicalSize = const Size(320, 650);
    await _tick(tester, 650);
    _tip('Tap her.');
    await _close(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('floor plan pauses greeting, close only retires this tip', (
    tester,
  ) async {
    final clock = FakeClock();
    final state = await pump(tester, FamilyHouseState(), clock: clock);
    _tip('Tap her.');
    clock.advance(const Duration(seconds: 2));
    state.parts.homeActions.toggleFloorPlan();
    await _tick(tester, 12000);
    _tip(null);
    expect(state.activeScript!.activeNeedCue, isNotNull);
    state.parts.homeActions.toggleFloorPlan();
    await _tick(tester, 0);
    _tip('Tap her.');
    await _close(tester);
    await _tick(tester, 7999);
    expect(state.activeScript!.activeNeedCue, isNotNull);
    await _tick(tester, 1);
    expect(state.activeScript!.activeNeedCue, isNull);
    expect(state.parts.session.hasEverTapped, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final action in [
    'mic',
    'headphones',
    'walk',
    'missing',
    'quiet',
    'speaking off',
  ]) {
    testWidgets('Q00 model and $action', (tester) async {
      final store = FakeKeyValueStore();
      if (action == 'quiet') await TownSaveStore.persistQuietMode(store, true);
      final progress = FakeProgressStore();
      if (action == 'speaking off') progress.setSetting('habla', 0);
      final speech = FakeSpeechListener(
        isAvailable: action != 'missing',
        results: ['none'],
      );
      final state = await pump(
        tester,
        FamilyHouseState(),
        storage: store,
        speech: speech,
        progress: progress,
        frames: 0,
      );
      await tapScenePixel(tester, 0, 0, npc: FamilyHouseBeats.companionMamaId);
      await tester.pump();
      _tip(null);
      await _tick(tester);
      final script = state.activeScript! as FamilyHouseScript;
      if (['quiet', 'missing', 'speaking off'].contains(action)) {
        _tip(null);
        expect(find.byKey(TownRoomKeys.micButtonKey), findsNothing);
        expect(script.currentStep, FamilyHouseStep.q1TapDoor);
        if (action == 'missing') {
          expect(find.text(TownWording.micUnavailable), findsOneWidget);
        }
      } else {
        _tip(TownWording.quietTip);
        expect(find.byKey(TownRoomKeys.micButtonKey), findsOneWidget);
        if (action == 'mic') {
          await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
          await tester.pump();
          _tip(null);
          await _tick(tester, 1000);
          expect(speech.listens, hasLength(1));
        } else if (action == 'headphones') {
          await tester.tap(find.byKey(TownRoomKeys.quietToggleKey));
          await _tick(tester);
          expect(TownSaveStore.readQuietMode(store), isTrue);
        } else {
          state.parts.bridge.actInRoom((h) => h.walkAway());
          await _tick(tester);
        }
        _tip(null);
        expect(_saved(store)['used'], contains('microphone'));
      }
      expect(_saved(store)['used'], contains('greeting'));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final action in [
    'first word',
    'second word',
    'close',
    'skip',
    'window',
    'reload',
  ]) {
    testWidgets('first window, $action, persisted retry and retirement', (
      tester,
    ) async {
      final store = FakeKeyValueStore();
      final state = await pump(tester, _at(first), storage: store);
      _tip(TownWording.wordTip.$2);
      expect(_saved(store)['firstShown'], isTrue);
      if (action.endsWith('word')) {
        final words = find.byType(TownCaptionWord);
        await tester.tap(action == 'first word' ? words.at(2) : words.last);
        await tester.pump();
        expect(state.parts.wordMeaning.selectedWordMeaning, isNotNull);
        expect(_saved(store)['tappedWord'], isTrue);
        _tip(null);
        state.parts.wordMeaning.clearSelectedWordMeaning();
      } else if (action == 'close') {
        await _close(tester);
      } else if (action == 'skip') {
        await tester.tap(find.text(TownWording.skipTips));
        await tester.pump();
      } else if (action == 'reload') {
        await pump(tester, _at(first), storage: store);
        _tip(null);
      }
      if (action != 'reload') {
        state.parts.bridge.actInRoom(
          (h) => h.tapProp(FamilyHouseBeats.shutterPropId),
        );
        await _tick(tester);
        _tip(null);
      }
      expect(_saved(store)['retryPending'], action == 'window');
      await pump(tester, _at(second), storage: store);
      _tip(action == 'window' ? TownWording.wordTip.$2 : null);
      if (action == 'window') {
        expect(_saved(store)['retired'], isTrue);
        expect(_saved(store)['retryPending'], isFalse);
        await pump(tester, _at(second), storage: store);
        _tip(null);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a silent caption gets its full reading time', (tester) async {
    final player = _HoldClip();
    await pump(tester, _at(first), clips: player, frames: 0);
    player.gate.complete(false);
    await _tick(tester, 1400);
    _tip(null);
    await _tick(tester, 1900);
    _tip(TownWording.wordTip.$2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('show again remembers a word tapped before the tip', (
    tester,
  ) async {
    final player = _HoldClip();
    final store = FakeKeyValueStore();
    final state = await pump(tester, _at(first), storage: store, clips: player);
    _tip(null);
    await tester.tap(find.byType(TownCaptionWord).last);
    await tester.pump();
    expect(state.parts.wordMeaning.selectedWordMeaning, isNotNull);
    player.gate.complete(true);
    await _tick(tester);
    state.parts.wordMeaning.clearSelectedWordMeaning();
    await _help(tester);
    await tester.tap(find.text(TownWording.showAgain));
    await tester.pump();
    await _exit(tester);
    expect(_saved(store)['tappedWord'], isTrue);
    expect(_saved(store)['firstShown'], isFalse);
    _tip(null);
    await pump(tester, _at(first), storage: store);
    _tip(null);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final early in [false, true]) {
    testWidgets(
      'only after water line settles, pickup ends it (early=$early)',
      (tester) async {
        final player = _HoldClip();
        final store = FakeKeyValueStore();
        final state = await pump(
          tester,
          _at(water),
          clips: player,
          storage: store,
        );
        _tip(null);
        expect(state.parts.renderer.needBadge, isNotNull);
        void pick() =>
            state.parts.bridge.actInRoom((h) => h.tapProp('porch_table_water'));
        if (early) pick();
        player.gate.complete(true);
        await _tick(tester);
        if (!early) {
          _tip('The bubble shows what');
          pick();
          await _tick(tester);
        }
        _tip(null);
        expect(_saved(store)['used'], contains('need'));
        expect(state.activeScript!.heldItem, isNotNull);
        state.parts.bridge.actInRoom(
          (h) => h.tapNpc(FamilyHouseBeats.guestAbuelaId),
        );
        await _tick(tester);
        _tip(null);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('ring, Skip, saved switch, back, reset keeps real use', (
    tester,
  ) async {
    final store = FakeKeyValueStore();
    await pump(tester, _at(juice), storage: store);
    _tip(TownWording.ringTip.$2);
    await tester.tap(find.text(TownWording.skipTips));
    await tester.pump();
    await _help(tester);
    expect(_saved(store)['enabled'], isFalse);
    await tester.tap(find.bySemanticsLabel(TownWording.backToTasks));
    await tester.pumpAndSettle();
    expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);
    await tester.tap(find.text(TownWording.howItWorks));
    await tester.pumpAndSettle();
    await tester.tap(find.text(TownWording.tipsWhilePlaying));
    await tester.pump();
    expect(_saved(store)['enabled'], isTrue);
    await tester.tap(find.text(TownWording.showAgain));
    await tester.pump();
    expect(find.text(TownWording.showingAgain), findsOneWidget);
    await _exit(tester);
    _tip(null);
    expect(_saved(store)['openedTasks'], isTrue);
    await pump(tester, _at(juice), storage: store);
    _tip(null);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('closed hint can be reset in place, juice pickup clears ring', (
    tester,
  ) async {
    final state = await pump(tester, _at(juice));
    _tip(TownWording.ringTip.$2);
    state.parts.bridge.actInRoom((h) => h.tapProp('porch_table_juice'));
    await _tick(tester);
    _tip(null);
    await pump(tester, _at(water));
    await _close(tester);
    await _help(tester);
    await tester.tap(find.text(TownWording.showAgain));
    await tester.pump();
    await _exit(tester);
    _tip('The bubble shows what');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final action in ['ask', 'juice', 'idle']) {
    testWidgets('silent need ends at $action and stays away', (tester) async {
      final store = FakeKeyValueStore();
      final state = await pump(tester, _at(thirst), storage: store);
      _tip(TownWording.ownNeedTip.$2);
      expect(state.activeScript!.highlightTargetId, isNull);
      if (action == 'idle') {
        await _tick(tester, 10000);
      } else {
        state.parts.bridge.actInRoom(
          (h) => action == 'ask'
              ? h.tapNpc(FamilyHouseBeats.guestAbuelaId)
              : h.tapProp('porch_table_juice'),
        );
      }
      await _tick(tester);
      _tip(null);
      if (action != 'ask') {
        expect(
          state.activeScript!.highlightTargetId,
          FamilyHouseBeats.guestAbuelaId,
        );
      }
      await pump(tester, _at(thirst), storage: store);
      _tip(null);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('bed needs the right room and light, tap retires before sleep', (
    tester,
  ) async {
    final store = FakeKeyValueStore();
    await pump(tester, _at(bed), storage: store);
    _tip(null);
    final state = await pump(
      tester,
      _at(bed),
      storage: store,
      engine: FakeTownEngine(
        initialState: porchSnapshot(roomId: FamilyHouseBeats.bedroomRoomId),
      ),
    );
    _tip(TownWording.bedTip.$2);
    state.parts.bridge.actInRoom((h) => h.tapProp('bedroom_bed'));
    await tester.pump();
    _tip(null);
    expect(_saved(store)['used'], contains('bed'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('existing completed visit on a later lap has no tips', (
    tester,
  ) async {
    final store = FakeKeyValueStore();
    await pump(
      tester,
      _at(first)
        ..lap = 2
        ..lapRunning = true
        ..firstHouseVisitDone = true,
      storage: store,
    );
    _tip(null);
    expect(_saved(store)['retired'], isTrue);
    expect(
      _saved(store)['used'],
      containsAll(['greeting', 'microphone', 'need', 'ring', 'ownNeed', 'bed']),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
