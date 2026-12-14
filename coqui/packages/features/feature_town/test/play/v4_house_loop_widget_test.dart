import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_point_pack.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart'
    show NocheColors, NocheIcon, NocheMicState, coquiTheme;
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../repo_root.dart';
import '../town_porch_helpers.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';
import 'first_quest_tip_cases.dart';
import 'first_quest_addition_cases.dart';

final class _EsV4Pack implements TownPack, HouseTurnsTownPack {
  _EsV4Pack._({
    required this.base,
    required this.dialogueRules,
    required this.signs,
    required this.houseTurns,
    required this.language,
  });

  static _EsV4Pack load({Language? language}) {
    final base = TownShotContent.load('es');
    final dir = '${repoRoot().path}/content/town/es';
    Map<String, dynamic> readJson(String name) =>
        jsonDecode(File('$dir/$name').readAsStringSync())
            as Map<String, dynamic>;

    final rules = <TownDialogueRule>[
      for (final r in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ];
    final signsRaw = readJson('signs.json');
    final signs = <String, String>{
      for (final e in signsRaw.entries)
        if (e.value is String) e.key: e.value as String,
    };
    final turns = HouseTurns.fromJson(readJson('house_v4_turns.json'));
    return _EsV4Pack._(
      base: base.pack,
      dialogueRules: rules,
      signs: signs,
      houseTurns: turns,
      language: language ?? base.pack.language,
    );
  }

  final FakeTownPack base;
  @override
  final List<TownDialogueRule> dialogueRules;
  @override
  final Map<String, String> signs;
  @override
  final HouseTurns houseTurns;

  @override
  final Language language;
  @override
  TownLayout get layout => base.layout;
  @override
  Map<String, TownItem> get items => base.items;
  @override
  Map<String, TownRoomLayout> get rooms => base.rooms;
  @override
  Map<String, TownNpc> get npcs => base.npcs;
  @override
  Map<int, Map<String, String>> get countWords => base.countWords;
  @override
  Map<String, String> get digitWords => base.digitWords;
}

class _DelayedPlayer extends FakeClipPlayer {
  _DelayedPlayer(this.delayed);
  final String delayed;
  final gate = Completer<bool>();

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    await super.play(clipId, limit: limit);
    return clipId == delayed ? gate.future : true;
  }
}

class _ControlledListener extends FakeSpeechListener implements SpeechTurn {
  final answer = Completer<SpeechResult>();
  final end = Completer<void>();
  bool cancelled = false;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) => this;

  @override
  Future<SpeechResult> get result => answer.future;

  @override
  Future<void> get speechEnd => end.future;

  @override
  void cancel() => cancelled = true;
}

class _BedStore extends FakeKeyValueStore {
  bool fail = false;
  bool drop = false;
  int active = 0;
  int peak = 0;
  @override
  Future<void> write(String key, String value) async {
    active++;
    if (active > peak) peak = active;
    try {
      await Future<void>.value();
      if (fail) throw StateError('offline');
      if (!drop) await super.write(key, value);
    } finally {
      active--;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late _EsV4Pack pack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    pack = _EsV4Pack.load();
  });

  Future<TownRoomScreenState> pumpFrontWithState(
    WidgetTester tester,
    FamilyHouseState houseState, {
    FakeSpeechListener? speech,
    FakeKeyValueStore? storage,
    FakeTownEngine? engine,
    FakeProgressStore? progress,
    FakeClock? clock,
    int frames = 4,
    FakeClipPlayer? clips,
    CreatorSpritePack? angledSpritePack,
    Size? phoneSize,
    int? zoom = 1,
    bool reduceMotion = true,
    TextDirection direction = TextDirection.ltr,
    Language? packLanguage,
    double textScale = 1,
    GlobalKey? captureRoot,
    Map<String, Object?>? scriptState,
  }) async {
    setPhoneViewport(tester);
    if (phoneSize != null) tester.view.physicalSize = phoneSize;
    final store = storage ?? FakeKeyValueStore();
    await TownSaveStore.persistWorldFlags(
      store: store,
      worldFlags: {
        HouseLoopSave.worldFlagKey: HouseLoopSave(
          questNumber: houseState.quest,
          scriptState: scriptState ?? houseState.toJson(),
        ).toJson(),
      },
      clock: FakeClock(),
    );
    final room = TownRoomScreen(
      key: UniqueKey(),
      services: makeRoomServices(
        engine: engine ?? FakeTownEngine(initialState: porchSnapshot()),
        pack: packLanguage == null
            ? pack
            : _EsV4Pack.load(language: packLanguage),
        clips: clips ?? FakeClipPlayer(),
        speech: speech,
        townStore: store,
        progress: progress,
        clock: clock,
        reduceMotion: reduceMotion,
      ),
      spritePack: creators,
      angledSpritePack: phoneSize == null ? angledSpritePack : angledCreators,
      worldSprites: world,
      pointPack: pointPack,
      angledPropPack: angledProps,
      lifeStage: TownSaveStore.lifeStageKid,
      onOpenMap: () {},
    );
    await tester.pumpWidget(
      phoneSize == null
          ? wrapRoom(room)
          : MaterialApp(
              theme: coquiTheme(),
              builder: (context, child) => RepaintBoundary(
                key: captureRoot,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: phoneSize,
                    padding: const EdgeInsets.only(top: 24, bottom: 16),
                    viewPadding: const EdgeInsets.only(top: 24, bottom: 16),
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: reduceMotion,
                  ),
                  child: Directionality(
                    textDirection: direction,
                    child: child!,
                  ),
                ),
              ),
              home: Scaffold(body: room),
            ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    if (zoom != null) state.setCameraZoom(zoom, pin: true);
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return state;
  }

  testWidgets(
    'house selector permits visible direct doors and keeps hidden and indirect locks',
    (tester) async {
      final pack = _EsV4Pack.load();
      const room = FamilyHouseBeats.livingRoomId;
      final chosen = <String>[];
      var locked = 0;
      Future<void> open(Set<String> hidden) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HouseFloorPlanOverlay(
              currentRoomId: room,
              pack: pack,
              layout: pack.rooms[room],
              hiddenDoorwayIds: hidden,
              unlockedRoomIds: const {room},
              onDismiss: () {},
              onLockedTap: () => locked++,
              onSelectRoom: chosen.add,
            ),
          ),
        ),
      );

      await open(const {'door_to_bathroom'});
      for (final id in [
        FamilyHouseBeats.patioRoomId,
        FamilyHouseBeats.bedroomRoomId,
      ]) {
        await tester.tap(find.byKey(TownRoomKeys.housePlanTileKey(id)));
      }
      await tester.tap(
        find.byKey(
          TownRoomKeys.housePlanTileKey(FamilyHouseBeats.bathroomRoomId),
        ),
      );
      expect(locked, 1);
      expect(chosen, [
        FamilyHouseBeats.patioRoomId,
        FamilyHouseBeats.bedroomRoomId,
      ]);
      await open(const {});
      await tester.tap(
        find.byKey(
          TownRoomKeys.housePlanTileKey(FamilyHouseBeats.bathroomRoomId),
        ),
      );
      expect(chosen.last, FamilyHouseBeats.bathroomRoomId);

      // From the porch, a bathroom route goes through the living room.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HouseFloorPlanOverlay(
              currentRoomId: FamilyHouseBeats.frontRoomId,
              pack: pack,
              layout: pack.rooms[FamilyHouseBeats.frontRoomId],
              unlockedRoomIds: const {FamilyHouseBeats.frontRoomId},
              onDismiss: () {},
              onLockedTap: () => locked++,
              onSelectRoom: chosen.add,
            ),
          ),
        ),
      );
      await tester.tap(
        find.byKey(
          TownRoomKeys.housePlanTileKey(FamilyHouseBeats.bathroomRoomId),
        ),
      );
      expect(locked, 2);
      expect(chosen, hasLength(3));
    },
  );

  group('first quest tips', () => firstQuestTipCases(pumpFrontWithState));

  for (final pot in ['plant_small_pot_1', 'plant_small_pot_2']) {
    testWidgets('Q05 taps $pot and the pitcher through the kid', (
      tester,
    ) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 5
          ..step = FamilyHouseStep.q5TapSmall
          ..plantBig = 'watered'
          ..abuelaAt = 'porch'
          ..abuelaSpot = 'mama_flowers_spot'
          ..mamaFrontSpot = 'mama_serving_spot',
        angledSpritePack: angledCreators,
      );
      state.setCameraZoom(2);
      final script = state.activeScript! as FamilyHouseScript;
      final bundle = state.currentVisualBundle!;
      Future<void> tapThroughKid(String area) async {
        final corner = state.activeRoomCorner;
        final rect = bundle.projectedRectForItemOrTouchArea(
          area,
          corner: corner,
        )!;
        final x = rect.x + rect.w / 2;
        final y = rect.y + rect.h / 2;
        // Stand between the camera and the prop with the kid's head over it.
        final feet = bundle.unprojectFloor(x, y + 100, corner: corner);
        state.parts.actors.movePlayerTo(feet, bundle);
        state.render();
        await tester.pump();
        final kid = state.parts.renderer.playerHitRect!;
        expect(x, inInclusiveRange(kid.x, kid.x + kid.w));
        expect(y, inInclusiveRange(kid.y, kid.y + kid.h));
        await tapScenePixel(tester, x, y);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(state.parts.actors.facePropKey, area);
      }

      await tapThroughKid(pot);
      expect(script.debugState.step, FamilyHouseStep.q5PickWater2);
      await tapThroughKid('ta_fh_front_water');
      expect(script.debugState.step, FamilyHouseStep.q5WaterSmall);
      await tapThroughKid(pot);
      expect(script.propStates[pot], 'watered');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'real house_v4 rules place abuela and papa in npcHitRects at Q01.3, Q03.2, Q08.3, and Q14.10',
    (tester) async {
      // Q01.3: Abuela at window with shutters open
      final q01State = FamilyHouseState()
        ..step = FamilyHouseStep.q1MeetAbuela
        ..quest = 1
        ..porchShutters = 'open'
        ..abuelaAt = 'at_window'
        ..abuelaSpot = 'guest_abuela_spot';
      final sQ01 = await pumpFrontWithState(tester, q01State);
      expect(sQ01.roomHost?.script, isA<FamilyHouseScript>());
      expect(sQ01.npcHitRects['abuela'], isNotNull);
      expect(sQ01.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ01.npcHitRects['abuela']!.h, greaterThan(0));

      // Q03.2: Abuela on porch with held water glass
      final q03State = FamilyHouseState()
        ..step = FamilyHouseStep.q3GiveAbuela1
        ..quest = 3
        ..porchDoor = 'closed'
        ..porchShutters = 'open'
        ..abuelaAt = 'porch'
        ..abuelaSpot = 'guest_abuela_spot'
        ..porchTableWater = 'hidden'
        ..setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
        );
      final sQ03 = await pumpFrontWithState(tester, q03State);
      expect(sQ03.npcHitRects['abuela'], isNotNull);
      expect(sQ03.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ03.npcHitRects['abuela']!.h, greaterThan(0));

      // Q08.3: Papá at window with shutters open
      final q08State = FamilyHouseState()
        ..step = FamilyHouseStep.q8GreetPapi
        ..quest = 8
        ..porchShutters = 'open'
        ..papaAt = 'at_window';
      final sQ08 = await pumpFrontWithState(tester, q08State);
      expect(sQ08.npcHitRects['papa'], isNotNull);
      expect(sQ08.npcHitRects['papa']!.w, greaterThan(0));
      expect(sQ08.npcHitRects['papa']!.h, greaterThan(0));

      // Q14.10: Abuela at window at dusk & Mami seated in porch chair
      final q14State = FamilyHouseState()
        ..step = FamilyHouseStep.q14AbuelaRests
        ..quest = 14
        ..porchDoor = 'closed'
        ..porchShutters = 'open'
        ..abuelaAt = 'at_window'
        ..mamaSeatRoomId = FamilyHouseBeats.frontRoomId
        ..mamaSeatId = 'porch_chair_mama';
      final sQ14 = await pumpFrontWithState(tester, q14State);
      expect(sQ14.npcHitRects['abuela'], isNotNull);
      expect(sQ14.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ14.npcHitRects['mama'], isNotNull);
      expect(sQ14.npcHitRects['mama']!.w, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'room entry probes speech availability so Q00 uses non-mic completion path',
    (tester) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: FakeSpeechListener(isAvailable: false),
        phoneSize: const Size(1280, 800),
      );
      state.roomHost!.tapNpc('mama');
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      final script = state.roomHost!.script as FamilyHouseScript;
      expect(script.debugState.step, FamilyHouseStep.q1TapDoor);
      expect(script.npcs['mama']?.pose, isNot('kneeling_point'));
      expect(script.speechPrompt, isNull);
      final notice = find.text(TownWording.micUnavailable);
      expect(notice, findsOneWidget);
      expect(tester.widget<Text>(notice).style!.color, NocheColors.text);
      final stage = tester.getRect(find.byKey(TownRoomKeys.stageViewKey));
      expect(tester.getTopLeft(notice).dx, greaterThanOrEqualTo(stage.left));
      expect(tester.getTopLeft(notice).dx, closeTo((1280 - 560) / 2 + 8, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'transient speech.available() == false recovers on next probeAvailability and capture failures allow a zero-strike retry',
    (tester) async {
      final speech = FakeSpeechListener(
        isAvailable: false,
        instant: true,
        scriptedResults: [SpeechResult(error: 'audio-capture')],
      );
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: speech,
      );

      // Initial probe on room entry saw available == false without latching session unavailable.
      expect(state.parts.session.speechProbedAvailable, isFalse);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isFalse);

      // Transient offline blip clears -> subsequent probeAvailability recovers live speech availability.
      speech.isAvailable = true;
      await state.parts.speech.probeAvailability();
      expect(state.parts.session.speechProbedAvailable, isTrue);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isTrue);

      // If speechProbedAvailable was false and mic recovers on press without re-entering,
      // _runMicTurn sets speechProbedAvailable = true immediately.
      state.parts.session.speechProbedAvailable = false;
      speech.scriptedResults!.insert(0, SpeechResult(error: 'aborted'));
      final recoverMicFuture = state.parts.speech.handleMicPressed();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await recoverMicFuture;
      expect(state.parts.session.speechProbedAvailable, isTrue);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isTrue);

      // A single capture failure leaves the turn available for retry.
      state.roomHost!.tapNpc('mama');
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(state.activeScript?.speechPrompt, isNotNull);
      final micFuture = state.parts.speech.handleMicPressed();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await micFuture;
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isTrue);
      expect(state.activeScript?.speechPrompt, isNotNull);
      expect(
        (state.activeScript as FamilyHouseScript).debugState.q00Strikes,
        0,
      );
      speech.scriptedResults!.add(SpeechResult(error: 'not-allowed'));
      final denied = state.parts.speech.handleMicPressed();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      await denied;
      expect(state.parts.session.speechUnavailableThisSession, isTrue);
      expect(state.roomHost!.isSpeechAvailable, isFalse);
      await state.parts.speech.probeAvailability();
      expect(state.roomHost!.isSpeechAvailable, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final error in [
    'language-not-supported',
    'permission-denied',
    'no-microphone',
  ]) {
    testWidgets('Q00 continues without a retry on $error', (tester) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: FakeSpeechListener.scripted([
          SpeechResult(error: error),
        ], instant: true),
      );
      state.roomHost!.tapNpc('mama');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(state.activeScript?.speechPrompt, isNotNull);
      final mic = state.parts.speech.handleMicPressed();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      await mic;
      final script = state.activeScript! as FamilyHouseScript;
      expect(state.parts.session.speechUnavailableThisSession, isTrue);
      expect(script.debugState.q00Strikes, 0);
      expect(script.debugState.step, FamilyHouseStep.q1TapDoor);
      expect(script.showMicUnavailable, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final stalled in [false, true]) {
    testWidgets(
      'Q00 waits through recognizer completion but bounds a stall (stalled=$stalled)',
      (tester) async {
        final speech = _ControlledListener();
        final state = await pumpFrontWithState(
          tester,
          FamilyHouseState(),
          speech: speech,
        );
        state.roomHost!.tapNpc('mama');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(state.activeScript?.speechPrompt, isNotNull);
        final mic = state.parts.speech.handleMicPressed();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 17900));
        speech.end.complete();
        await tester.pump(const Duration(milliseconds: 2500));
        expect(speech.cancelled, isFalse);
        expect(state.parts.session.micState, NocheMicState.thinking);
        if (stalled) {
          await tester.pump(const Duration(seconds: 25));
          expect(speech.cancelled, isTrue);
          expect(state.parts.session.activeSpeechTurn, isNull);
          expect(state.activeScript?.speechPrompt, isNotNull);
        } else {
          speech.answer.complete(
            SpeechResult(alternatives: [pack.items['item_mom']!.lemma]),
          );
          await tester.pump();
          expect(
            (state.activeScript! as FamilyHouseScript).debugState.step,
            FamilyHouseStep.q1TapDoor,
          );
          expect(speech.cancelled, isFalse);
        }
        await mic;
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Q14 seats the child with no invisible tray and picks the glass directly',
    (tester) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 14
          ..step = FamilyHouseStep.q14NeedTired,
      );
      final parts = state.parts;
      final bundle = state.currentVisualBundle!;
      final script = state.activeScript! as FamilyHouseScript;
      final player = parts.actors.playerPos;
      const chair = 'ta_fh_front_chair';
      expect(parts.tray.restingOn('porch_chair_kid'), isEmpty);
      expect(script.surfaceProps, isNot(contains('porch_chair_kid')));
      parts.stageTaps.handleRoomTap(
        RoomTapSeat(chair, script.targets[chair]!, null, player),
        bundle,
      );
      expect(parts.tray.openSurfaceId, isNull);
      expect(script.debugState.step, FamilyHouseStep.q14CheckCasa);
      await tester.pump();
      script.restore(
        (FamilyHouseState()
              ..quest = 14
              ..step = FamilyHouseStep.q14CheckVaso
              ..porchChairEmptyGlass = 'on_chair'
              ..porchUmbrella = 'on_chair')
            .toJson(),
      );
      const glass = 'ta_fh_front_chair_empty_glass';
      expect(parts.tray.restingOn('porch_chair_mama'), hasLength(2));
      parts.stageTaps.handleRoomTap(
        RoomTapScript(glass, script.targets[glass]!, null, player),
        bundle,
      );
      expect(parts.tray.openSurfaceId, isNull);
      expect(script.debugState.porchChairEmptyGlass, 'on_table');
      expect(parts.tray.restingOn('porch_chair_mama'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Q02 silent replay never replays its recorded predecessor or blocks the door',
    (tester) async {
      final clips = FakeClipPlayer();
      String clip(String beat) => pack.dialogueRules
          .singleWhere((rule) => rule.criteria['beat'] == beat)
          .clipId!;
      clips.failing.add(clip('q02_3_u1'));
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 2
          ..step = FamilyHouseStep.q2OpenDoor,
        clips: clips,
      );
      final parts = state.parts;
      final session = parts.session;
      expect(session.replayLine?.line.lineKey, 'q02_2_u1');
      final bundle = state.currentVisualBundle!;
      final door = bundle.layout.doorways.firstWhere(
        (d) => d.id == 'door_to_living',
      );
      void tapDoor() =>
          parts.stageTaps.handleRoomTap(RoomTapDoor(door), bundle);
      tapDoor();
      await tester.pump();
      expect(clips.played.last, clip('q02_2_u2'));
      await tester.pump(const Duration(milliseconds: 300));
      final record = session.replayLine!;
      expect(record.line.lineKey, 'q02_3_u1');
      expect(record.clipId, isNull);
      expect(session.lastSpokenClipId, isNull);
      expect(session.captionAsksForAction, isTrue);
      await tester.pump(const Duration(seconds: 4));
      final before = state.activeScript!.save();
      clips.played.clear();
      parts.homeActions.handleRepeat();
      await tester.pump();
      expect(clips.played, isEmpty);
      expect(session.companionPokeText, record.line.text);
      expect(parts.voice.audio.isBusy, isTrue);
      expect(state.activeScript!.save(), before);
      tapDoor();
      expect(
        (state.activeScript! as FamilyHouseScript).debugState.step,
        FamilyHouseStep.q3PickWater1,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Q06 dock shows equally neutral choices', (tester) async {
    await pumpFrontWithState(
      tester,
      FamilyHouseState()
        ..quest = 6
        ..step = FamilyHouseStep.q6JuiceOffer,
    );
    for (final key in [
      TownRoomKeys.choiceDockNodKey,
      TownRoomKeys.choiceDockDeclineKey,
    ]) {
      final icon = tester.widget<NocheIcon>(
        find.descendant(of: find.byKey(key), matching: find.byType(NocheIcon)),
      );
      expect(icon.color, NocheColors.text);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Q00 mic stays hidden during greeting and capture excludes replay and duplicate listens',
    (tester) async {
      final speech = FakeSpeechListener(results: ['none']);
      final clips = FakeClipPlayer();
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: speech,
        clips: clips,
      );
      final parts = state.parts;
      state.roomHost!.tapNpc('mama');
      expect(state.activeScript!.speechPrompt, isNull);
      expect(state.activeScript!.npcs['mama']?.pose, isNot('kneeling_point'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.activeScript!.speechPrompt, isNotNull);
      final capture = parts.speech.handleMicPressed();
      await tester.pump();
      await parts.speech.handleMicPressed();
      clips.played.clear();
      parts.homeActions.handleRepeat();
      await tester.pump();
      expect(speech.listens, hasLength(1));
      expect(clips.played, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      await capture;
      expect(parts.session.micState, isNot(NocheMicState.right));
      expect(parts.session.sparkleTicks, 0);
      expect(
        (state.activeScript! as FamilyHouseScript).debugState.q00Strikes,
        0,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final drop in [false, true]) {
    testWidgets(
      'bedtime retries a failed goodnight write (drop=$drop) and clears morning UI',
      (tester) async {
        final store = _BedStore();
        final engine = FakeTownEngine(
          initialState: porchSnapshot(roomId: FamilyHouseBeats.bedroomRoomId),
          onDispatch: (command, engine) {
            if (command is SleepAtHome) {
              final s = engine.state;
              engine.emitSnapshot(
                TownSnapshot(
                  currentBuildingId: s.currentBuildingId,
                  currentRoomId: s.currentRoomId,
                  timeBlock: TownTimeBlock.morning,
                  townDay: s.townDay + 1,
                  learnerLevel: s.learnerLevel,
                  money: s.money,
                  appearance: s.appearance,
                  unlockedBuildingIds: s.unlockedBuildingIds,
                ),
              );
            }
            return const TownNoOpEvent(reason: 'fake');
          },
        );
        final state = await pumpFrontWithState(
          tester,
          FamilyHouseState()
            ..quest = 15
            ..step = FamilyHouseStep.q15SleepBed,
          storage: store,
          engine: engine,
        );
        final parts = state.parts;
        final script = state.activeScript! as FamilyHouseScript;
        store.fail = !drop;
        store.drop = drop;
        expect(state.roomHost!.tapProp('bedroom_bed'), isTrue);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(script.debugState.pendingSleepFromDay, isNull);
        expect(script.debugState.bedroomBed, isNot('tucked_in'));
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(parts.session.replayLine?.line.asksForAction, isTrue);
        store.fail = false;
        store.drop = false;
        expect(state.roomHost!.tapProp('bedroom_bed'), isTrue);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(store.peak, 1);
        expect(engine.commands.whereType<SleepAtHome>(), hasLength(1));
        expect(script.debugState.step, FamilyHouseStep.q15Done);
        expect(parts.session.companionPokeText, isNull);
        expect(parts.session.dialogueText, isNull);
        expect(parts.session.replayLine, isNull);
        expect(parts.session.lastSpokenClipId, isNull);
        expect(parts.wordMeaning.selection, isNull);
        expect(parts.titles.captionMounted, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('Q03 cancellation before the request unlocks without teaching', (
    tester,
  ) async {
    final state = await pumpFrontWithState(
      tester,
      FamilyHouseState()
        ..quest = 2
        ..step = FamilyHouseStep.q2CloseDoor
        ..porchDoor = 'open',
    );
    final h = state.roomHost!;
    h.tapDoor('door_to_living');
    expect(h.tapProp('porch_table_water'), isFalse);
    state.parts.voice.audio.cancel();
    await tester.pump();
    expect(h.tapProp('porch_table_water'), isTrue);
    final key = pack.items['item_water']!.progressKey;
    expect(h.houseSave.taughtLedger, isNot(contains(key)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Q06 cancellation re-presents the question and preserves a committed no',
    (tester) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 6
          ..step = FamilyHouseStep.q6DrinkWater
          ..heldItemId = 'item_water'
          ..heldLiquidId = 'item_water'
          ..heldCanDrink = true,
      );
      final h = state.roomHost!;
      expect(h.drinkHeld(), isTrue);
      state.parts.voice.audio.cancel();
      await tester.pump();
      expect(h.pickChoice('yes'), isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(h.pickChoice('no'), isTrue);
      await tester.pump();
      h.checkTimeout();
      state.parts.voice.audio.cancel();
      await tester.pump();
      expect(h.pickChoice('yes'), isFalse);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 300));
      final script = h.script as FamilyHouseScript;
      expect(script.debugState.q06ChoseYes, isFalse);
      expect(script.debugState.step, FamilyHouseStep.q7PickGlass);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Q14 interrupted cleanup resumes praise before granting water', (
    tester,
  ) async {
    final state = await pumpFrontWithState(
      tester,
      FamilyHouseState()
        ..quest = 14
        ..step = FamilyHouseStep.q14CheckVaso
        ..porchChairEmptyGlass = 'on_chair',
    );
    final h = state.roomHost!;
    expect(h.tapProp('porch_chair_empty_glass'), isTrue);
    state.parts.voice.audio.cancel();
    await tester.pump();
    expect(h.script.heldItem, isNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(h.script.heldItem?.itemId, 'item_water');
    expect(h.drinkHeld(), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Q15 replacing open-door praise leaves a usable doorway', (
    tester,
  ) async {
    final state = await pumpFrontWithState(
      tester,
      FamilyHouseState()
        ..quest = 15
        ..step = FamilyHouseStep.q15CheckAbre
        ..porchDoor = 'closed',
    );
    final h = state.roomHost!;
    expect(h.tapDoor('door_to_living'), isTrue);
    expect(h.tapDoor('door_to_living'), isFalse);
    state.parts.voice.sayClip(null);
    await tester.pump();
    expect(h.script.guidedDoorwayId, 'door_to_living');
    expect(h.tapDoor('door_to_living'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Q03 blocks early stage taps until the request appears, then names the recipient',
    (tester) async {
      TownDialogueRule rule(String beat) => pack.dialogueRules.singleWhere(
        (rule) => rule.criteria['beat'] == beat,
      );
      final desire = rule('q03_1_u1');
      final clips = _DelayedPlayer(desire.clipId!);
      clips.failing.add(rule('q03_1_u2').clipId!);
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 2
          ..step = FamilyHouseStep.q2CloseDoor
          ..porchDoor = 'open',
        clips: clips,
      );
      final script = state.activeScript! as FamilyHouseScript;
      final parts = state.parts;
      final session = parts.session;
      final bundle = state.currentVisualBundle!;
      void pick() => parts.stageTaps.handleRoomTap(
        RoomTapScript(
          'ta_fh_front_water',
          script.targets['ta_fh_front_water']!,
          null,
          parts.actors.playerPos,
        ),
        bundle,
      );
      state.roomHost!.tapDoor('door_to_living');
      await tester.pump();
      for (final wait in [0, 100, 400]) {
        await tester.pump(Duration(milliseconds: wait));
        pick();
        expect(script.heldItem, isNull);
        expect(script.activeNeedCue, isNull);
        expect(script.highlightTargetId, isNull);
      }
      expect(clips.played.last, desire.clipId);
      expect(session.dialogueText, desire.template);
      clips.gate.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(session.companionPokeText, rule('q03_1_u2').template);
      expect(script.highlightTargetId, 'ta_fh_front_water');
      expect(session.captionAsksForAction, isTrue);
      expect(parts.voice.audio.isBusy, isTrue);
      pick();
      expect(script.heldItem?.itemId, 'item_water');
      expect(session.companionPokeText, isNot(rule('q03_1_u2').template));
      await tester.pump();
      expect(session.companionPokeText, rule('q03_2_u1').template);
      expect(script.highlightTargetId, 'abuela');
      expect(parts.titles.captionVisible, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'the active house script owns the need bubble even on a high engine need',
    (tester) async {
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          porchSnapshot(),
          areaNeeds: const {NeedArea.hungry: NeedSeverity.high},
        ),
      );
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState()
          ..quest = 14
          ..step = FamilyHouseStep.q14NeedTired,
        engine: engine,
      );
      expect(state.activeScript!.activeNeedCue, isNotNull);
      expect(state.parts.renderer.displayedTopNeed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  group(
    'first quest tutorial additions',
    () => firstQuestAdditionCases(
      pumpFrontWithState,
      (beat) => pack.dialogueRules
          .singleWhere((r) => r.criteria['beat'] == beat)
          .clipId!,
    ),
  );
}
