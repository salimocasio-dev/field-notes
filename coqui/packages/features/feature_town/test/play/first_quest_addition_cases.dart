import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/first_quest_tip.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/first_quest_tips.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_porch_helpers.dart';

typedef PumpFirstQuestRoom = Future<TownRoomScreenState> Function(
  WidgetTester tester,
  FamilyHouseState state, {
  FakeKeyValueStore? storage,
  FakeTownEngine? engine,
  int frames,
  FakeClipPlayer? clips,
  Size? phoneSize,
  int? zoom,
  bool reduceMotion,
  TextDirection direction,
  Language? packLanguage,
  double textScale,
  GlobalKey? captureRoot,
  Map<String, Object?>? scriptState,
});

const _large = Size(390, 844);
const _small = Size(360, 640);
const _front = FamilyHouseBeats.frontRoomId;
const _chairGlass = 'ta_fh_front_chair_empty_glass';
const _useHeld = FamilyHouseStep.q6DrinkWater;
const _cleanup = FamilyHouseStep.q7PickGlass;
const _putGlass = FamilyHouseStep.q7PutGlass;
const _stageKey = TownRoomKeys.stageViewKey;
const _captureEvidence = bool.fromEnvironment('COQUI_CAPTURE_TIP_EVIDENCE');

FamilyHouseState _at(FamilyHouseStep step) => FamilyHouseState()
  ..quest = step.questNumber
  ..step = step
  ..porchShutters = 'closed'
  ..porchDoor = 'closed'
  ..abuelaAt = 'porch'
  ..abuelaSpot = 'guest_abuela_spot'
  ..mamaFrontSpot = 'mama_serving_spot';

FamilyHouseState _withWater() => _at(_useHeld)
  ..heldItemId = 'item_water'
  ..heldPropId = 'porch_water_glass_full'
  ..heldLiquidId = 'water'
  ..heldCanDrink = true
  ..porchTableWater = 'hidden';

FamilyHouseState _withCleanup({bool juice = true}) => _at(_cleanup)
  ..porchChairEmptyGlass = 'on_chair'
  ..porchTableWater = 'shown'
  ..porchTableJuice = 'shown'
  ..q06ChoseYes = juice;

FamilyHouseScript _script(TownRoomScreenState state) =>
    state.activeScript! as FamilyHouseScript;

Finder _copy((String, String, String) copy) =>
    find.text(copy.$1 + copy.$2 + copy.$3, findRichText: true);

Finder get _handTip => _copy(TownWording.useHeldTip);
Finder get _cleanupTip => _copy(TownWording.cleanupTip);

class _GatedLine extends FakeClipPlayer {
  _GatedLine(this.clip);
  final String clip;
  final started = Completer<void>();
  final finish = Completer<bool>();

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    await super.play(clipId, limit: limit);
    if (clipId != clip) return true;
    if (!started.isCompleted) started.complete();
    return finish.future;
  }
}

class _UnavailableSound extends FakeClipPlayer {
  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    await super.play(clipId, limit: limit);
    return false;
  }
}

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 120 && !ready(); i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(ready(), isTrue);
  await tester.pump();
}

Future<void> _frames(WidgetTester tester, [int count = 4]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _stop(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

Rect _onScreen(WidgetTester tester, TownRoomScreenState state, TownPicRect r) {
  final stage = tester.getRect(find.byKey(_stageKey));
  final cam = state.parts.renderer.frame3d!.cam;
  final sx = stage.width / cam[2], sy = stage.height / cam[3];
  return Rect.fromLTWH(
    stage.left + (r.x - cam[0]) * sx,
    stage.top + (r.y - cam[1]) * sy,
    r.w * sx,
    r.h * sy,
  );
}

Rect _bubble(WidgetTester tester, TownRoomScreenState state) =>
    _onScreen(tester, state, state.parts.renderer.needBadge!);

TownPicRect _liveProp(TownRoomScreenState state, String id) {
  final scene = state.currentVisualBundle!.scene3d;
  return TownNpcPoses.rect3d(
    scene,
    scene.bakeFor(state.snapshot!.timeBlock, state.activeRoomCorner),
    id,
    propStates: _script(state).propStates,
  )!;
}

Offset _finger(WidgetTester tester, TownRoomScreenState state, Offset point) {
  final stage = tester.getRect(find.byKey(_stageKey));
  final frame = state.currentFrame;
  final cam = state.parts.renderer.frame3d!.cam;
  final x = ((point.dx - stage.left) * frame.w / stage.width).floor();
  final y = ((point.dy - stage.top) * frame.h / stage.height).floor();
  final picture = RoomTapRouter.toPicture(
    state.currentVisualBundle!,
    cam,
    x,
    y,
    frameW: frame.w,
    frameH: frame.h,
  );
  return Offset(picture.x, picture.y);
}

Rect _card(WidgetTester tester, Finder copy) {
  final card = find
      .ancestor(of: copy, matching: find.byType(CustomPaint))
      .first;
  return tester.getRect(card);
}

void _clearOfStage(
  WidgetTester tester,
  TownRoomScreenState state,
  Rect card,
  Size size,
) {
  expect((Offset.zero & size).deflate(6).contains(card.center), isTrue);
  expect(card.top, greaterThanOrEqualTo(84));
  final parts = state.parts;
  for (final rect in [
    ?parts.renderer.playerHitRect,
    ...parts.renderer.npcHitRects.values,
  ]) {
    expect(card.overlaps(_onScreen(tester, state, rect)), isFalse);
  }
  for (final key in [
    TownRoomKeys.roomTitlePlateKey,
    TownRoomKeys.mapButtonKey,
    TownRoomKeys.goalRingKey,
    parts.subtitleAnchor,
  ]) {
    final finder = find.byKey(key);
    if (finder.evaluate().isNotEmpty) {
      expect(card.overlaps(tester.getRect(finder)), isFalse, reason: '$key');
    }
  }
}

Future<void> _evidence(WidgetTester tester, GlobalKey root, String name) async {
  if (!_captureEvidence) return;
  // Allow the canvas sprite and texture uploads to complete in the real zone.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final file = File('test/evidence/first_quest/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    image.dispose();
  });
  expect(tester.takeException(), isNull);
}

Map<String, dynamic> _history(FakeKeyValueStore store) =>
    jsonDecode(store.read(TownSaveStore.tipsKey)!) as Map<String, dynamic>;

Future<void> _openHelp(WidgetTester tester) async {
  await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
  await tester.pumpAndSettle();
  final entry = find.text(TownWording.howItWorks);
  await tester.ensureVisible(entry);
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

Future<void> _reachCleanup(
  WidgetTester tester,
  TownRoomScreenState state, {
  required bool yes,
  required _GatedLine request,
}) async {
  final script = _script(state);
  final room = state.roomHost!;
  await _until(tester, () => script.debugState.acceptingChoice);
  state.parts.bridge.actInRoom((h) => h.pickChoice(yes ? 'yes' : 'no'));
  if (yes) {
    await _until(tester, () => !state.parts.host.audio.isBusy);
    await tester.tap(find.byKey(TownRoomKeys.handBadgeKey));
  }
  await _until(tester, () => request.started.isCompleted);
  expect(room.script, same(script));
  expect(script.debugState.q06ChoseYes, yes);
  expect(script.currentStep, _cleanup);
  expect(_cleanupTip, findsNothing);
  request.finish.complete(true);
  await _until(tester, () => !state.parts.host.audio.isBusy);
  await _frames(tester, 2);
}

void firstQuestAdditionCases(
  PumpFirstQuestRoom pump,
  String Function(String) clipForBeat,
) {
  setUpAll(() async {
    final root = repoRoot().path;
    for (final entry in nocheFontFiles.entries) {
      for (final prefix in ['', 'packages/coqui_ui/']) {
        final loader = FontLoader('$prefix${entry.key}');
        for (final font in entry.value.values) {
          final bytes = File('$root/coqui/packages/core/coqui_ui/$font')
              .readAsBytesSync();
          loader.addFont(Future.value(ByteData.sublistView(bytes)));
        }
        await loader.load();
      }
    }
  });

  for (final size in [_large, _small]) {
    testWidgets('held-water tip on the first quiet frame, ${size.width}px', (
      tester,
    ) async {
      final line = _GatedLine(clipForBeat('q06_2_u3'));
      final root = GlobalKey();
      final state = await pump(
        tester,
        _at(FamilyHouseStep.q6AskWater),
        phoneSize: size,
        zoom: null,
        frames: 0,
        clips: line,
        captureRoot: root,
      );
      await _until(tester, () => line.started.isCompleted);
      expect(_handTip, findsNothing);
      line.finish.complete(true);
      await _until(tester, () => _script(state).currentStep == _useHeld);
      await tester.pump();
      expect(_handTip, findsOneWidget);
      expect(_script(state).debugState.badgePulseShown, isFalse);
      _clearOfStage(tester, state, _card(tester, _handTip), size);
      if (size == _large) await _evidence(tester, root, 'held-water');
      await tester.tap(find.bySemanticsLabel(TownWording.closeTip));
      await tester.pump();
      expect(_handTip, findsNothing);
      expect(_script(state).currentStep, _useHeld);
      await _stop(tester);
    });

    for (final juice in [true, false]) {
      for (final reduceMotion in [true, false]) {
        for (final tapBubble in [true, false]) {
          testWidgets(
            '${size.width}px Q7 juice=$juice reduceMotion=$reduceMotion one real ${tapBubble ? 'bubble' : 'glass'} tap',
            (tester) async {
              final line = _GatedLine(clipForBeat('q07_1_u1'));
              final root = GlobalKey();
              final state = await pump(
                tester,
                _at(FamilyHouseStep.q6JuiceOffer),
                phoneSize: size,
                zoom: null,
                frames: 0,
                clips: line,
                reduceMotion: reduceMotion,
                captureRoot: root,
              );
              await _reachCleanup(tester, state, yes: juice, request: line);
              expect(_cleanupTip, findsOneWidget);
              final bundle = state.currentVisualBundle!;
              expect(
                bundle.projectedRectForItemOrTouchArea(
                  _chairGlass,
                  corner: state.activeRoomCorner,
                ),
                isNull,
              );
              final glass = _onScreen(
                tester,
                state,
                _liveProp(state, _chairGlass),
              );
              final bubble = _bubble(tester, state);
              final card = _card(tester, _cleanupTip);
              expect(card.size, const Size(140, 109));
              expect(card.overlaps(glass), isFalse);
              expect(card.overlaps(bubble), isFalse);
              _clearOfStage(tester, state, card, size);
              if (size == _large && juice && reduceMotion && tapBubble) {
                await _evidence(tester, root, 'cleanup');
              }
              final point = tapBubble
                  ? _bubble(tester, state).center
                  : _onScreen(
                      tester,
                      state,
                      _liveProp(state, _chairGlass),
                    ).center;
              if (tapBubble) {
                expect(
                  Town3dBubbles.thoughtCloudContains(
                    Town3dCanvasFeedback.activeNeedCueRect(
                      state.parts.renderer.frame3d!,
                    )!,
                    _finger(tester, state, point),
                  ),
                  isTrue,
                );
              }
              final before = List<int>.of(state.currentCamera);
              final gesture = await tester.startGesture(point);
              expect(state.parts.session.tappedTargetHighlightId, _chairGlass);
              state.parts.camera.dragBy(
                screenDx: -30,
                screenDy: -12,
                displayW: tester.getSize(find.byKey(_stageKey)).width,
                cam: before,
              );
              state.render();
              await tester.pump();
              expect(state.currentCamera, isNot(before));
              await gesture.up();
              await _until(
                tester,
                () => _script(state).currentStep == _putGlass,
              );
              expect(_cleanupTip, findsNothing);
              await _stop(tester);
            },
          );
        }
      }
    }

    for (final juice in [true, false]) {
      testWidgets('${size.width}px overview cleanup with juice=$juice', (
        tester,
      ) async {
        final state = await pump(
          tester,
          _withCleanup(juice: juice),
          phoneSize: size,
        );
        await _until(tester, () => !state.parts.host.audio.isBusy);
        expect(_cleanupTip, findsOneWidget);
        final card = _card(tester, _cleanupTip);
        expect(card.size, const Size(140, 109));
        expect(card.overlaps(_bubble(tester, state)), isFalse);
        expect(
          card.overlaps(
            _onScreen(tester, state, _liveProp(state, _chairGlass)),
          ),
          isFalse,
        );
        _clearOfStage(tester, state, card, size);
        await _stop(tester);
      });
    }
  }

  for (final what in ['badge', 'kid', 'before layout']) {
    testWidgets('water: $what consumes the tip, native glow leaves it up', (
      tester,
    ) async {
      final storage = FakeKeyValueStore();
      final state = await pump(
        tester,
        _withWater(),
        phoneSize: _large,
        storage: storage,
        frames: 0,
        zoom: null,
      );
      if (what == 'before layout') {
        state.parts.bridge.actInRoom((h) => h.drinkHeld());
      } else {
        await _until(tester, () => _handTip.evaluate().isNotEmpty);
        state.parts.bridge.actInRoom((h) {
          h.checkTimeout();
          return true;
        });
        await _frames(tester);
        expect(_script(state).debugState.badgePulseShown, isTrue);
        expect(_handTip, findsOneWidget);
        if (what == 'badge') {
          await tester.tap(find.byKey(TownRoomKeys.handBadgeKey));
        } else {
          final kid = _onScreen(
            tester,
            state,
            state.parts.renderer.playerHitRect!,
          );
          await tester.tapAt(kid.center);
        }
      }
      await tester.pump();
      expect(_script(state).currentStep, FamilyHouseStep.q6JuiceOffer);
      expect(_handTip, findsNothing);
      expect(_history(storage)['used'], contains('useHeld'));
      await _stop(tester);
    });
  }
  for (final action in [
    'cancel',
    'drag',
    'multitouch',
    'target',
    'step',
    'replay',
    'room',
  ]) {
    testWidgets(
      'a $action change drops the captured prop tap and its acknowledgment',
      (tester) async {
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final state = await pump(
          tester,
          _withCleanup(),
          phoneSize: _large,
          zoom: null,
          engine: engine,
        );
        final scene = _script(state);
        final start = _onScreen(
          tester,
          state,
          _liveProp(state, _chairGlass),
        ).center;
        final gesture = await tester.startGesture(start);
        expect(state.parts.session.tapAckPlayedOnDown, isTrue);
        switch (action) {
          case 'cancel':
            await gesture.cancel();
          case 'drag':
            await gesture.moveBy(const Offset(-65, 20));
            await gesture.moveBy(const Offset(-23, 10));
            await gesture.up();
          case 'multitouch':
            final extra = await tester.startGesture(
              start + const Offset(-55, 0),
            );
            await extra.up();
            await gesture.up();
          case 'target':
            scene.debugState.porchChairEmptyGlass = 'on_table';
            state.render();
            expect(state.parts.session.tapAckPlayedOnDown, isFalse);
            scene.debugState.porchChairEmptyGlass = 'on_chair';
            state.render();
            await gesture.up();
          case 'step':
            scene.debugState.step = FamilyHouseStep.q7Goodbye;
            state.render();
            expect(state.parts.session.tapAckPlayedOnDown, isFalse);
            scene.debugState.step = _cleanup;
            state.render();
            await gesture.up();
          case 'replay':
            state.parts.session.replayStarting = true;
            state.render();
            expect(state.parts.session.tapAckPlayedOnDown, isFalse);
            state.parts.session.replayStarting = false;
            state.render();
            await gesture.up();
          case 'room':
            engine.emitSnapshot(
              porchSnapshot(roomId: FamilyHouseBeats.livingRoomId),
            );
            await _frames(tester);
            expect(
              state.currentVisualBundle!.layout.id,
              FamilyHouseBeats.livingRoomId,
            );
            await gesture.up();
        }
        await tester.pump();
        expect(state.parts.session.tapAckPlayedOnDown, isFalse);
        expect(scene.currentStep, _cleanup);
        expect(scene.heldItem, isNull);
        if (action != 'room') {
          final fresh = _onScreen(tester, state, _liveProp(state, _chairGlass));
          await tester.tapAt(fresh.center);
          expect(scene.currentStep, _putGlass);
        }
        await _stop(tester);
      },
    );
  }

  for (final showsFirst in [true, false]) {
    for (final water in [true, false]) {
      testWidgets(
        '${water ? 'water' : 'cleanup'} reload after ${showsFirst ? 'shown' : 'unseen'} tip and failed audio',
        (tester) async {
          final store = FakeKeyValueStore();
          final line = _GatedLine(clipForBeat(water ? 'q06_2_u3' : 'q07_1_u1'));
          FamilyHouseState resume() => water ? _withWater() : _withCleanup();
          final tip = water ? _handTip : _cleanupTip;
          final first = await pump(
            tester,
            resume(),
            phoneSize: _large,
            storage: store,
            clips: line,
            frames: 0,
            zoom: null,
          );
          await _until(tester, () => line.started.isCompleted);
          expect(tip, findsNothing);
          if (showsFirst) {
            line.finish.complete(true);
            await _until(tester, () => tip.evaluate().isNotEmpty);
          }
          await _stop(tester);
          if (!showsFirst) line.finish.complete(true);

          final reloaded = await pump(
            tester,
            resume(),
            phoneSize: _large,
            storage: store,
            clips: _UnavailableSound(),
            frames: 0,
            zoom: null,
          );
          await _until(tester, () => !reloaded.parts.host.audio.isBusy);
          await _frames(tester);
          expect(_script(reloaded).currentStep, water ? _useHeld : _cleanup);
          expect(tip, showsFirst ? findsNothing : findsOneWidget);
          expect(
            _history(store)['used'],
            contains(water ? 'useHeld' : 'cleanup'),
          );
          expect(first, isNot(same(reloaded)));
          await _stop(tester);
        },
      );
    }
  }

  testWidgets('pickup before the request finishes uses the cleanup tip', (
    tester,
  ) async {
    final store = FakeKeyValueStore();
    final request = _GatedLine(clipForBeat('q07_1_u1'));
    final state = await pump(
      tester,
      _withCleanup(),
      phoneSize: _large,
      storage: store,
      clips: request,
      frames: 0,
      zoom: null,
    );
    await _until(tester, () => request.started.isCompleted);
    expect(_cleanupTip, findsNothing);
    await tester.tapAt(
      _onScreen(tester, state, _liveProp(state, _chairGlass)).center,
    );
    expect(_script(state).currentStep, _putGlass);
    expect(_history(store)['used'], contains('cleanup'));
    request.finish.complete(true);
    await _frames(tester);
    expect(_cleanupTip, findsNothing);
    await _stop(tester);
  });

  for (final (step, roomId, item, liquid) in [
    (FamilyHouseStep.q6DrinkJuice, _front, 'item_juice', 'juice'),
    (
      FamilyHouseStep.q9EatGuineo,
      FamilyHouseBeats.kitchenRoomId,
      'item_banana',
      null,
    ),
    (
      FamilyHouseStep.q9EatSecondGuineo,
      FamilyHouseBeats.kitchenRoomId,
      'item_banana',
      null,
    ),
    (
      FamilyHouseStep.q13TakeEat,
      FamilyHouseBeats.kitchenRoomId,
      'item_banana',
      null,
    ),
    (FamilyHouseStep.q14CheckToma, _front, 'item_water', 'water'),
    (FamilyHouseStep.q13GoBath, FamilyHouseBeats.kitchenRoomId, null, null),
    (FamilyHouseStep.q14CheckVaso, _front, null, null),
    (
      FamilyHouseStep.q15NeedMessySelf,
      FamilyHouseBeats.livingRoomId,
      null,
      null,
    ),
  ]) {
    testWidgets('neither new tip at ${step.name}', (tester) async {
      final save = _at(step)
        ..heldItemId = item
        ..heldLiquidId = liquid
        ..heldCanDrink = item != null;
      final store = FakeKeyValueStore();
      await store.write(TownSaveStore.tipsKey, '{"v":2,"used":[]}');
      final state = await pump(
        tester,
        save,
        phoneSize: _large,
        storage: store,
        engine: FakeTownEngine(initialState: porchSnapshot(roomId: roomId)),
      );
      expect(_script(state).currentStep, step);
      expect(_handTip, findsNothing);
      expect(_cleanupTip, findsNothing);
      expect(
        _history(store)['used'],
        isNot(contains(anyOf('useHeld', 'cleanup'))),
      );
      await _stop(tester);
    });
  }

  for (final size in [_large, _small]) {
    testWidgets(
      '${size.width}px mirrored host places both tips and its Skip note inward',
      (tester) async {
        final state = await pump(
          tester,
          _withWater(),
          phoneSize: size,
          direction: TextDirection.rtl,
          zoom: null,
        );
        expect(_handTip, findsOneWidget);
        final hand = tester.getRect(find.byKey(state.parts.handAnchor));
        final card = _card(tester, _handTip);
        expect(hand.center.dx, lessThan(size.width / 2));
        if (size == _large) {
          expect(card.top, closeTo(hand.bottom + 10, 0.01));
        } else {
          expect(card.top, closeTo(hand.bottom + 10, 0.01));
          expect(card.left, greaterThanOrEqualTo(6.0));
        }
        await tester.tap(find.text(TownWording.skipTips));
        await tester.pump();
        final note = _card(
          tester,
          find.byWidgetPredicate(
            (w) =>
                w is RichText && w.text.toPlainText().startsWith('Tips off.'),
          ),
        );
        final ring = tester.getRect(find.byKey(TownRoomKeys.goalRingKey));
        final map = tester.getRect(find.byKey(TownRoomKeys.mapButtonKey));
        expect(note.left, greaterThan(ring.right));
        expect(note.right, lessThan(map.left));
        await _stop(tester);

        final cleanup = await pump(
          tester,
          _withCleanup(),
          phoneSize: size,
          direction: TextDirection.rtl,
          zoom: null,
        );
        expect(_cleanupTip, findsOneWidget);
        _clearOfStage(tester, cleanup, _card(tester, _cleanupTip), size);
        await _stop(tester);
      },
    );

    testWidgets(
      '${size.width}px right-to-left pack in the LTR shell keeps the badge on the right',
      (tester) async {
        final es = Language.spanish;
        final rtl = Language(
          code: es.code,
          englishName: es.englishName,
          nativeName: es.nativeName,
          recognitionLocale: es.recognitionLocale,
          direction: LanguageDirection.rtl,
          script: es.script,
          partnerName: es.partnerName,
          callAgentId: '',
          micWords: es.micWords,
          tabNames: es.tabNames,
        );
        final state = await pump(
          tester,
          _withWater(),
          phoneSize: size,
          packLanguage: rtl,
          zoom: null,
        );
        final hand = tester.getRect(find.byKey(state.parts.handAnchor));
        final ring = tester.getRect(find.byKey(TownRoomKeys.goalRingKey));
        expect(hand.center.dx, greaterThan(size.width / 2));
        expect(ring.center.dx, greaterThan(size.width / 2));
        expect(_handTip, findsOneWidget);
        _clearOfStage(tester, state, _card(tester, _handTip), size);
        await _stop(tester);
      },
    );

    for (final scale in [1.3, 2.0]) {
      testWidgets(
        '${size.width}px ${scale}x keeps tips clear and all eight help lines reachable',
        (tester) async {
          final store = FakeKeyValueStore();
          for (final water in [true, false]) {
            final state = await pump(
              tester,
              water ? _withWater() : _withCleanup(),
              phoneSize: size,
              textScale: scale,
              zoom: null,
              storage: store,
            );
            final tip = water ? _handTip : _cleanupTip;
            if (tip.evaluate().isNotEmpty) {
              final card = _card(tester, tip);
              _clearOfStage(tester, state, card, size);
              if (!water) {
                expect(card.overlaps(_bubble(tester, state)), isFalse);
                expect(
                  card.overlaps(
                    _onScreen(tester, state, _liveProp(state, _chairGlass)),
                  ),
                  isFalse,
                );
              }
            }
            if (!water) {
              await _openHelp(tester);
              expect(TownWording.instructions, hasLength(8));
              for (final line in TownWording.instructions) {
                final row = find.text(line);
                expect(row, findsOneWidget);
                await tester.ensureVisible(row);
                await tester.pumpAndSettle();
                expect(row.hitTestable(), findsOneWidget);
              }
              final reset = find.text(TownWording.showAgain);
              await tester.ensureVisible(reset);
              await tester.pumpAndSettle();
              await tester.tap(reset);
              await tester.pumpAndSettle();
              expect(find.text(TownWording.showingAgain), findsOneWidget);
              expect(_history(store)['used'], isEmpty);
              expect(_history(store)['v'], 2);
            }
            await _stop(tester);
          }
        },
      );
    }
  }

  testWidgets('How it works shows eight instructions over the rendered room', (
    tester,
  ) async {
    final root = GlobalKey();
    await pump(
      tester,
      _withCleanup(),
      phoneSize: _large,
      zoom: null,
      captureRoot: root,
    );
    await _openHelp(tester);
    expect(
      TownWording.instructions
          .map(find.text)
          .every((f) => f.evaluate().isNotEmpty),
      isTrue,
    );
    await _evidence(tester, root, 'how-it-works');
    await _stop(tester);
  });

  for (final help in [false, true]) {
    for (final held in [false, true]) {
      testWidgets(
        'Q11 check bubble falls through with help=$help and holding glass=$held',
        (tester) async {
          final state = await pump(
            tester,
            _at(FamilyHouseStep.q11NeedMessy)
              ..helpShown = help
              ..papaAt = 'inside'
              ..livingEmptyGlass = held ? 'held' : 'on_sofa'
              ..heldItemId = held ? 'item_drinking_glass' : null,
            phoneSize: _large,
            engine: FakeTownEngine(
              initialState: porchSnapshot(
                roomId: FamilyHouseBeats.livingRoomId,
              ),
            ),
          );
          final script = _script(state);
          expect(script.isCheckStepActive, isTrue);
          expect(script.debugState.helpShown, help);
          expect(_cleanupTip, findsNothing);
          final point = _bubble(tester, state).center;
          final target = script.activeNeedCue!.targetId;
          final gesture = await tester.startGesture(point);
          expect(state.parts.session.tappedTargetHighlightId, isNot(target));
          await gesture.up();
          expect(script.currentStep, FamilyHouseStep.q11NeedMessy);
          expect(script.heldItem?.itemId, held ? 'item_drinking_glass' : null);
          await _stop(tester);
        },
      );
    }
  }

  for (final (step, roomId, expectedId) in [
    (FamilyHouseStep.q5WaterBig, _front, 'plant_big_planter'),
    (FamilyHouseStep.q5WaterSmall, _front, 'plant_small_pot_1'),
    (_cleanup, _front, _chairGlass),
    (
      FamilyHouseStep.q12WaterFlowers,
      FamilyHouseBeats.patioRoomId,
      'ta_fh_patio_flower',
    ),
  ]) {
    testWidgets(
      '${step.name} painted prop bubble routes to $expectedId with tips off',
      (tester) async {
        final store = FakeKeyValueStore();
        await store.write(
          TownSaveStore.tipsKey,
          '{"v":2,"enabled":false,"used":[]}',
        );
        final save = step == _cleanup
            ? _withCleanup()
            : (_at(step)
                ..heldItemId = 'item_water'
                ..heldPropId = 'porch_water_glass_full'
                ..heldLiquidId = 'water');
        final state = await pump(
          tester,
          save,
          phoneSize: _large,
          storage: store,
          zoom: 1,
          engine: FakeTownEngine(initialState: porchSnapshot(roomId: roomId)),
        );
        final script = _script(state);
        expect(script.isCheckStepActive, isFalse);
        expect(script.activeNeedCue!.targetId, expectedId);
        expect(script.highlightTargetId, expectedId);
        final gesture = await tester.startGesture(
          _bubble(tester, state).center,
        );
        expect(state.parts.session.tappedTargetHighlightId, expectedId);
        await gesture.up();
        await tester.pump();
        expect(_cleanupTip, findsNothing);
        expect(script.currentStep != step || script.heldItem == null, isTrue);
        await _stop(tester);
      },
    );
  }
  group('tip history', () {
    late FakeTownPack historyPack;
    setUpAll(() => historyPack = loadPorchEsPack());

    FirstQuestTips load(FakeKeyValueStore store, FamilyHouseState state) {
      final room = RoomScriptHost(
        script: FamilyHouseScript(roomId: _front, pack: historyPack),
        pack: historyPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(42)),
        worldFlags: {
          HouseLoopSave.worldFlagKey: HouseLoopSave(
            questNumber: state.quest,
            scriptState: state.toJson(),
          ).toJson(),
        },
        onLines: (_) {},
        onPersist: (_) {},
        progress: FakeProgressStore(),
        clock: FakeClock(),
      );
      addTearDown(room.dispose);
      return FirstQuestTips(store, (store, raw) {
        unawaited(store.write(TownSaveStore.tipsKey, raw));
      })..attach(room);
    }

    for (final version in [null, 1]) {
      for (final (state, wasPastHeld, wasPastCleanup) in [
        (_at(FamilyHouseStep.q4PickJuice), false, false),
        (_withWater(), false, false),
        (_at(FamilyHouseStep.q6JuiceOffer), true, false),
        (_withCleanup(), true, false),
        (_at(_putGlass)..porchChairEmptyGlass = 'held', true, true),
        (_at(FamilyHouseStep.q8TapHouse), true, true),
        (_at(FamilyHouseStep.q15Done)..firstHouseVisitDone = true, true, true),
        (
          _at(FamilyHouseStep.q0SayMami)
            ..lap = 2
            ..lapRunning = true,
          true,
          true,
        ),
      ]) {
        test(
          'v=$version at ${state.step.name} lap ${state.lap} tops up once and respects reset',
          () async {
            final store = FakeKeyValueStore();
            final old = {
              'v': ?version,
              'used': ['greeting', 'bed'],
              'enabled': false,
              'openedTasks': true,
              'tappedWord': true,
              'firstShown': true,
              'retryPending': true,
              'retired': true,
            };
            await store.write(TownSaveStore.tipsKey, jsonEncode(old));
            final tips = load(store, state);
            final migrated = _history(store);
            expect(migrated, {
              ...old,
              'v': 2,
              'used': [
                'greeting',
                'bed',
                if (wasPastHeld) 'useHeld',
                if (wasPastCleanup) 'cleanup',
              ],
            });
            final identicalLoad = store.read(TownSaveStore.tipsKey);
            load(store, state);
            expect(store.read(TownSaveStore.tipsKey), identicalLoad);
            tips.showAgain();
            load(store, state);
            expect(_history(store), {
              ...migrated,
              'used': [],
              'enabled': true,
              'firstShown': false,
              'retryPending': false,
              'retired': false,
            });
          },
        );
      }
    }

    test(
      'v3 keeps unknown flags and marks on toggles and reset, with no top-up',
      () async {
        final store = FakeKeyValueStore();
        const data = {
          'v': 3,
          'used': ['bed', 'futureTip'],
          'futureFlag': true,
          'enabled': true,
        };
        await store.write(TownSaveStore.tipsKey, jsonEncode(data));
        final tips = load(store, _at(FamilyHouseStep.q15Done));
        expect(_history(store), data);
        tips.setEnabled(false);
        expect(_history(store), containsPair('v', 3));
        expect(_history(store), containsPair('futureFlag', true));
        expect(_history(store), containsPair('used', ['bed', 'futureTip']));
        expect(_history(store), containsPair('enabled', false));
        tips.showAgain();
        load(store, _at(FamilyHouseStep.q15Done));
        expect(_history(store), containsPair('used', ['futureTip']));
        expect(_history(store), containsPair('v', 3));
        expect(_history(store), containsPair('futureFlag', true));
        expect(_history(store), containsPair('enabled', true));
      },
    );

    test('an incompatible future record is read-only', () async {
      final store = FakeKeyValueStore();
      const original = '{"v":3,"used":{"futureTip":true},"futureFlag":true}';
      await store.write(TownSaveStore.tipsKey, original);
      load(store, _at(FamilyHouseStep.q15Done))
        ..setEnabled(false)
        ..showAgain()
        ..display(FirstQuestTip.useHeld);
      expect(store.read(TownSaveStore.tipsKey), original);
    });

    test('no history at a fresh start and unreadable history recover from the visit', () async {
      final store = FakeKeyValueStore();
      load(store, FamilyHouseState());
      expect(_history(store), containsPair('v', 2));
      expect(_history(store), containsPair('used', isEmpty));
      await store.write(TownSaveStore.tipsKey, 'broken json');
      load(store, _at(_putGlass));
      expect(_history(store), containsPair('v', 2));
      expect(
        _history(store),
        containsPair('used', containsAll(['greeting', 'useHeld', 'cleanup'])),
      );
    });
  });

  testWidgets('V3 quest put-down restores to pickup and can show cleanup', (
    tester,
  ) async {
    final store = FakeKeyValueStore();
    await store.write(TownSaveStore.tipsKey, '{"v":1,"used":[]}');
    final state = await pump(
      tester,
      _at(_putGlass),
      phoneSize: _large,
      storage: store,
      scriptState: const {
        'scriptVersion': 3,
        'quest': 7,
        'step': 'q7PutGlass',
        'porchChairEmptyGlass': 'held',
      },
    );
    expect(_script(state).currentStep, _cleanup);
    expect(_script(state).debugState.porchChairEmptyGlass, 'on_chair');
    expect(_cleanupTip, findsOneWidget);
    await _stop(tester);
  });

  testWidgets(
    'highlighted glass keeps its exact stage hit through viewport and DPR changes',
    (tester) async {
      final state = await pump(
        tester,
        _withCleanup(),
        phoneSize: _large,
        zoom: null,
      );
      Town3dFrameState? previous;
      for (final (size, dpr) in [
        (_large, 1.0),
        (const Size(1280, 800), 1.0),
        (_large, 2.0),
        (_large, 2.001),
      ]) {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = size * dpr;
        await tester.pump();
        final rendered = state.currentFrame3d!;
        expect(rendered, isNot(same(previous)));
        previous = rendered;
        final target = rendered.feedback.guidedRect!;
        final point = _onScreen(tester, state, target).center;
        final gesture = await tester.startGesture(point);
        expect(
          state.parts.session.tappedTargetHighlightId,
          _chairGlass,
          reason: '$size @ $dpr',
        );
        final ring = state.parts.session.tapRingPicPos!;
        expect(ring.x, closeTo(target.x + target.w / 2, .01));
        expect(ring.y, closeTo(target.y + target.h / 2, .01));
        await gesture.cancel();
      }
      await _stop(tester);
    },
  );

  testWidgets('the porch thought cloud clears the selector and keeps its tap', (
    tester,
  ) async {
    final state = await pump(
      tester,
      _withCleanup(),
      phoneSize: _large,
      zoom: null,
    );
    final bubble = _bubble(tester, state);
    final selector = find.byKey(TownRoomKeys.roomTitlePlateKey);
    expect(bubble.top, greaterThan(tester.getRect(selector).bottom));
    final tap = await tester.startGesture(bubble.center);
    expect(state.parts.session.tappedTargetHighlightId, _chairGlass);
    await tap.cancel();
    await _stop(tester);
  });

  testWidgets(
    'painted cloud beats actor overlay but transparent corner and tail gaps retain actor and prop routes',
    (tester) async {
      final state = await pump(
        tester,
        _withCleanup(),
        phoneSize: _large,
        zoom: null,
      );
      final box = _bubble(tester, state);
      final renderer = state.parts.renderer;
      final bundle = state.currentVisualBundle!;
      final pictureBox = Town3dCanvasFeedback.activeNeedCueRect(
        renderer.frame3d!,
      )!;
      final scene = _script(state);
      final actorId = scene.companionId;
      // Put the actor's hit box under the cloud to exercise the actor overlay
      // even when this camera and the cloud placement keep them apart.
      state.parts.host.update(() {
        renderer.npcHitRects = {
          ...renderer.npcHitRects,
          actorId: (
            x: pictureBox.left - 2,
            y: pictureBox.top - 2,
            w: pictureBox.width + 4,
            h: pictureBox.height + 4,
          ),
        };
        renderer.npcDrawn.remove(actorId);
      });
      await tester.pump();
      final gap = box.topLeft + const Offset(3, 3);
      expect(
        Town3dBubbles.thoughtCloudContains(
          pictureBox,
          _finger(tester, state, gap),
        ),
        isFalse,
      );
      final actorTap = await tester.startGesture(gap);
      expect(state.parts.session.tappedTargetHighlightId, actorId);
      await actorTap.cancel();
      // Reapply the overlap after touch feedback rebuilt the live frame.
      final overlap = Town3dCanvasFeedback.activeNeedCueRect(
        renderer.frame3d!,
      )!;
      state.parts.host.update(() {
        renderer.npcHitRects = {
          ...renderer.npcHitRects,
          actorId: (
            x: overlap.left,
            y: overlap.top,
            w: overlap.width,
            h: overlap.height,
          ),
        };
      });
      await tester.pump();
      final cloudTap = await tester.startGesture(_bubble(tester, state).center);
      expect(state.parts.session.tappedTargetHighlightId, _chairGlass);
      await cloudTap.cancel();

      final bubble = _bubble(tester, state);
      final cloud = Town3dCanvasFeedback.activeNeedCueRect(renderer.frame3d!)!;
      (Offset, String)? ordinaryProp;
      for (double dy = .8; dy < 1 && ordinaryProp == null; dy += .025) {
        for (double dx = .05; dx < 1; dx += .025) {
          final pixel =
              bubble.topLeft + Offset(bubble.width * dx, bubble.height * dy);
          final point = _finger(tester, state, pixel);
          if (Town3dBubbles.thoughtCloudContains(cloud, point)) continue;
          final hit = bundle.hitTest3d(
            point.dx,
            point.dy,
            corner: state.activeRoomCorner,
            block: state.snapshot!.timeBlock,
            propStates: scene.propStates,
          );
          final id = hit?.touchAreaId;
          if (id != null &&
              id != _chairGlass &&
              !renderer.npcHitRects.values.any(
                (r) => Rect.fromLTWH(r.x, r.y, r.w, r.h).contains(point),
              )) {
            ordinaryProp = (pixel, id);
            break;
          }
        }
      }
      expect(ordinaryProp, isNotNull);
      final tap = await tester.startGesture(ordinaryProp!.$1);
      expect(state.parts.session.tappedTargetHighlightId, ordinaryProp.$2);
      await tap.up();
      expect(scene.currentStep, _cleanup);
      await _stop(tester);
    },
  );

  for (final (step, id) in [
    (FamilyHouseStep.q7Goodbye, FamilyHouseBeats.guestAbuelaId),
    (FamilyHouseStep.q11SitKidChair, 'player'),
  ]) {
    testWidgets('${step.name} cue over $id keeps ordinary routing', (
      tester,
    ) async {
      final room = id == 'player' ? FamilyHouseBeats.livingRoomId : _front;
      final state = await pump(
        tester,
        _at(step),
        phoneSize: _large,
        engine: FakeTownEngine(initialState: porchSnapshot(roomId: room)),
      );
      final script = _script(state);
      expect(script.activeNeedCue!.targetId, id);
      final point = _bubble(tester, state).center;
      final pixel = tester.getRect(find.byKey(_stageKey));
      final frame = state.currentFrame;
      final ordinary = RoomTapRouter.classify(
        bundle: state.currentVisualBundle!,
        dx: ((point.dx - pixel.left) * frame.w / pixel.width).floor(),
        dy: ((point.dy - pixel.top) * frame.h / pixel.height).floor(),
        cam: state.currentCamera,
        frameW: frame.w,
        frameH: frame.h,
        corner: state.activeRoomCorner,
        block: state.snapshot!.timeBlock,
        npcDrawn: state.parts.renderer.npcDrawn,
        npcHitRects: state.npcHitRects,
        listeningOptionIds: null,
        targets: script.targets,
        holdingThing: false,
        kidPos: state.parts.actors.playerPos,
        isHome: true,
        homeItemStates: state.snapshot!.homeItemStates,
        propStates: script.propStates,
        priorityHighlightTargetId: script.highlightTargetId,
      );
      final expectedId = switch (ordinary) {
        RoomTapNpc(:final npcId) => npcId,
        RoomTapProp(:final area) => area.id,
        RoomTapBound(:final touchAreaId) => touchAreaId,
        RoomTapDoor(:final doorway) => doorway.id,
        RoomTapHomeItem(:final itemId) => itemId,
        RoomTapFloor() || RoomTapSelf() => null,
      };
      final gesture = await tester.startGesture(point);
      expect(state.parts.session.tappedTargetHighlightId, expectedId);
      await gesture.up();
      await _stop(tester);
    });
  }
}
