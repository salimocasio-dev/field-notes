import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_need_icons.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../repo_root.dart';
import '../room_audio_channel_fakes.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

FakeTownPack _loadFullV3EsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final r in rawRules)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ],
    signs: signs,
  );
}

FakeTownEngine _makeHouseEngine({
  String roomId = 'family_house_front',
  CharacterSex sex = CharacterSex.male,
}) {
  final appearance = sex == CharacterSex.female
      ? CharacterAppearance(
          sex: CharacterSex.female,
          bodyId: CreatorCatalog.defaultKidAppearance.bodyId,
          skinToneId: CreatorCatalog.defaultKidAppearance.skinToneId,
          hairId: CreatorCatalog.defaultKidAppearance.hairId,
          hairColorId: CreatorCatalog.defaultKidAppearance.hairColorId,
          primaryColorId: CreatorCatalog.defaultKidAppearance.primaryColorId,
          accentColorId: CreatorCatalog.defaultKidAppearance.accentColorId,
        )
      : CreatorCatalog.defaultKidAppearance;
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: CefrLevel.a1,
      money: 25,
      appearance: appearance,
      unlockedBuildingIds: const {'family_house', 'town_square'},
    ),
    onDispatch: (cmd, eng) {
      if (cmd case TravelTo(:final buildingId, :final roomId)) {
        eng.emitSnapshot(
          copyTownSnapshot(
            eng.state,
            currentBuildingId: buildingId,
            currentRoomId: roomId ?? eng.state.currentRoomId,
          ),
        );
        return TownTravelledEvent(
          fromBuildingId: eng.state.currentBuildingId,
          toBuildingId: buildingId,
          roomId: roomId ?? eng.state.currentRoomId ?? '',
        );
      }
      return const TownNoOpEvent();
    },
  );
}

final class _ConfigurableSpeechListener implements SpeechListener {
  _ConfigurableSpeechListener({this.isAvailable = true});

  bool isAvailable;
  _CompletableSpeechTurn? activeTurn;

  @override
  Future<bool> available() async => isAvailable;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final turn = _CompletableSpeechTurn();
    activeTurn = turn;
    return turn;
  }
}

final class _CompletableSpeechTurn implements SpeechTurn {
  final Completer<SpeechResult> _result = Completer<SpeechResult>();
  final Completer<void> _speechEnd = Completer<void>();

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  void complete(SpeechResult value) {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) _result.complete(value);
  }

  @override
  void cancel() {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) {
      _result.complete(SpeechResult(error: 'aborted'));
    }
  }
}

final class _FakeTownProgressStore extends FakeProgressStore
    implements TownProgressStore {
  _FakeTownProgressStore({required super.clock});

  final Set<String> metWords = <String>{};
  final Set<String> recheckWords = <String>{};

  @override
  bool isMet(String w) => metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheckWords.contains(w);

  @override
  void markMet(String w) {
    if (metWords.add(w)) {
      recheckWords.add(w);
      put(WordRecord(w: w, primera: clock.nowMs()));
    }
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {}

  @override
  List<String> due(Skill skill, {int? at}) => const [];

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final t = clock.nowMs();
    final rec = word(w) ?? WordRecord(w: w, primera: t);
    final sr = rec.of(skill);
    sr.n++;
    sr.ultima = t;
    if (ok) {
      sr.bien++;
      sr.fallos = 0;
      sr.etapa = math.max(sr.etapa, intro ? 1 : 2);
    } else {
      sr.fallos++;
    }
    put(rec);
    return sr;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTownPack v3Pack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledPack;

  setUpAll(() async {
    v3Pack = _loadFullV3EsPack();
    creators = await CreatorSpritePack.load();
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    world = await TownWorldSpritePack.load();
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledPack = await TownAngledPropPack.load();
  });

  Future<FakeKeyValueStore> makeHouseStore({
    required String roomId,
    required FamilyHouseState state,
    bool? quietMode,
  }) async {
    final store = FakeKeyValueStore();
    final save = HouseLoopSave(questNumber: state.quest)
      ..scriptState.addAll(state.toJson());
    await store.write(
      TownSaveStore.saveKey,
      jsonEncode(
        TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'family_house',
          currentRoomId: roomId,
          money: 25,
          slumpLevel: 0,
          appearance: CreatorCatalog.defaultKidAppearance,
          worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-12-09',
        ).toJson(),
      ),
    );
    if (quietMode != null) {
      await TownSaveStore.persistQuietMode(store, quietMode);
    }
    return store;
  }

  Future<TownRoomScreenState> pumpHouseRoom(
    WidgetTester tester, {
    required String roomId,
    required FakeKeyValueStore store,
    FakeClock? clock,
    ControlledClipPlayer? clips,
    SpeechListener? speech,
    WordDictionary? dictionary,
    _FakeTownProgressStore? progress,
    Size surfaceSize = const Size(390, 844),
    bool reduceMotion = true,
  }) async {
    tester.view.physicalSize = surfaceSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final clk = clock ?? FakeClock(1000000);
    final prog = progress ?? _FakeTownProgressStore(clock: clk);
    final engine = _makeHouseEngine(roomId: roomId);
    final base = fakeServices(
      clips: clips ?? ControlledClipPlayer(),
      speech: speech ?? _ConfigurableSpeechListener(),
      progress: prog,
      clock: clk,
      reduceMotion: reduceMotion,
    );
    final services = Services(
      progress: prog,
      course: base.course,
      clips: base.clips,
      speech: base.speech,
      call: base.call,
      nav: base.nav,
      clock: clk,
      rng: base.rng,
      haptics: base.haptics,
      info: base.info,
      pictures: base.pictures,
      dictionary: dictionary,
      storage: (space) =>
          space == TownSaveStore.storageSpace ? store : base.storage(space),
      reduceMotion: reduceMotion,
      entitlements: base.entitlements,
      progressStores: base.progressStores,
      availableCourses: base.availableCourses,
      townEngine: engine,
      townPack: v3Pack,
    );
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          services: services,
          spritePack: creators,
          angledSpritePack: angledCreators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledPack,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: () {},
        ),
        surfaceSize: surfaceSize,
      ),
    );
    await tester.pump();
    await tester.pump();
    return tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  }

  Future<void> settleAudio(
    WidgetTester tester,
    ControlledClipPlayer clips, {
    int rounds = 4,
  }) async {
    for (var i = 0; i < rounds; i++) {
      clips.finishAll();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  group('P0-1 Q7 empty glass, spots, & priority tap routing', () {
    test('mama_serving_spot spacing, clear obstacles, and standChair', () {
      final serving = familyHouseFrontFloorSpace.toWorld(
        familyHouseFrontSafeSpots['mama_serving_spot']!.x,
        familyHouseFrontSafeSpots['mama_serving_spot']!.y,
      );
      final abuela = familyHouseFrontFloorSpace.toWorld(
        familyHouseFrontSafeSpots['guest_abuela_spot']!.x,
        familyHouseFrontSafeSpots['guest_abuela_spot']!.y,
      );
      final flowers = familyHouseFrontFloorSpace.toWorld(
        familyHouseFrontSafeSpots['mama_flowers_spot']!.x,
        familyHouseFrontSafeSpots['mama_flowers_spot']!.y,
      );
      double dist(TownPoint a, TownPoint b) {
        final dx = a.x - b.x;
        final dy = a.y - b.y;
        return math.sqrt(dx * dx + dy * dy);
      }

      expect(dist(serving, abuela), greaterThanOrEqualTo(2.2));
      expect(dist(serving, flowers), greaterThanOrEqualTo(2.2));
      for (final id in [
        'prop_bistro_chair_2',
        'porch_side_table',
        'plant_small_pot_2',
      ]) {
        final ob = familyHouseFront3dSpec.obstacles.firstWhere(
          (o) => o.id == id,
        );
        final inside =
            serving.x >= ob.minWx &&
            serving.x <= ob.maxWx &&
            serving.y >= ob.minWy &&
            serving.y <= ob.maxWy;
        expect(inside, isFalse, reason: 'mama_serving_spot inside $id');
      }

      final scene = createTown3dRoomScene(
        'family_house_front',
        pointPack: pointPack,
        angledPropPack: angledPack,
      ) as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final resolved = scene.resolveHitTargets(
        bake,
        propStates: const {'porch_chair_empty_glass': 'on_chair'},
      );
      final emptyGlass = resolved.firstWhere(
        (t) => t.id == 'ta_fh_front_chair_empty_glass',
      );
      final standW = familyHouseFrontFloorSpace.toWorld(
        emptyGlass.standPoint!.x,
        emptyGlass.standPoint!.y,
      );
      expect(standW.x, closeTo(0.42, 0.03));
      expect(standW.y, closeTo(-0.40, 0.03));
      expect(
        scene.isDisfavoredApproachPoint(
          familyHouseFrontFloorSpace.toLayout(0.95, -1.40),
        ),
        isTrue,
      );
    });

    testWidgets('priorityHighlightTargetId beats NPC hitbox at Q7', (
      tester,
    ) async {
      final q7State = FamilyHouseState()
        ..quest = 7
        ..step = FamilyHouseStep.q7PickGlass
        ..porchChairEmptyGlass = 'on_chair';
      final store = await makeHouseStore(
        roomId: FamilyHouseBeats.frontRoomId,
        state: q7State,
      );
      final clips = ControlledClipPlayer();
      final state = await pumpHouseRoom(
        tester,
        roomId: FamilyHouseBeats.frontRoomId,
        store: store,
        clips: clips,
      );
      await settleAudio(tester, clips);
      final bundle = state.currentVisualBundle!;
      final scene3d = bundle.scene3d!;
      final bake = scene3d.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final glassTarget = scene3d
          .resolveHitTargets(
            bake,
            propStates: const {'porch_chair_empty_glass': 'on_chair'},
          )
          .firstWhere((t) => t.id == 'ta_fh_front_chair_empty_glass');
      final glassRect = glassTarget.screenRect(bake.engine.W, bake.engine.H);
      final cx = glassRect.x + glassRect.w * 0.5;
      final cy = glassRect.y + glassRect.h * 0.5;
      final fakeOverlapMamaRect = (
        x: glassRect.x - 10,
        y: glassRect.y - 10,
        w: glassRect.w + 20,
        h: glassRect.h + 20,
      );
      final tap = RoomTapRouter.classify(
        bundle: bundle,
        dx: cx.round(),
        dy: cy.round(),
        cam: [0, 0, bake.engine.W, bake.engine.H],
        frameW: bake.engine.W,
        frameH: bake.engine.H,
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcDrawn: const {},
        npcHitRects: {'mama': fakeOverlapMamaRect},
        listeningOptionIds: null,
        targets: {
          'ta_fh_front_chair_empty_glass': const RoomTarget(
            RoomTargetKind.prop,
            'porch_chair_empty_glass',
          ),
        },
        holdingThing: false,
        kidPos: (x: 640.0, y: 540.0),
        isHome: true,
        homeItemStates: const {},
        propStates: const {'porch_chair_empty_glass': 'on_chair'},
        priorityHighlightTargetId: 'ta_fh_front_chair_empty_glass',
      );
      expect(tap, isA<RoomTapScript>());
      expect(
        (tap as RoomTapScript).touchAreaId,
        'ta_fh_front_chair_empty_glass',
      );
    });

    test('Q2 mamaFrontSpot uses mama_serving_spot', () {
      final clock = FakeClock(100000);
      final host = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.frontRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: const {},
        onLines: (_) {},
        onPersist: (_) {},
        progress: _FakeTownProgressStore(clock: clock),
        clock: clock,
      );
      addTearDown(host.dispose);
      host.script.restore({'quest': 2, 'step': 'q2OpenDoor'});
      host.tapDoor('door_to_living');
      expect(host.script.save()['mamaFrontSpot'], 'mama_serving_spot');
    });
  });

  group('P0-2 Web semantics deadlock fix', () {
    testWidgets(
      'outer Semantics is transparent and stage tap works with semantics',
      (tester) async {
        final semHandle = tester.ensureSemantics();

        final state0 = FamilyHouseState()
          ..quest = 1
          ..step = FamilyHouseStep.q1TapDoor;
        final store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: state0,
        );
        final clips = ControlledClipPlayer();
        final state = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          clips: clips,
        );
        await settleAudio(tester, clips);

        final outerSemantics = tester
            .widgetList<Semantics>(find.byType(Semantics))
            .firstWhere(
              (s) =>
                  s.properties.hitTestBehavior ==
                  SemanticsHitTestBehavior.transparent,
            );
        expect(outerSemantics.properties.button, isNot(true));
        expect(outerSemantics.properties.onTap, isNull);
        expect(
          find.ancestor(
            of: find.byType(PixelView),
            matching: find.byType(ExcludeSemantics),
          ),
          findsWidgets,
        );

        final doorRect = state.currentVisualBundle!
            .projectedRectForItemOrTouchArea(
              'ta_fh_front_door',
              corner: state.activeRoomCorner,
            )!;
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w * 0.5,
          doorRect.y + doorRect.h * 0.4,
        );
        await tester.pump();
        expect(state.roomHost!.script.save()['step'], isNot('q1TapDoor'));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        semHandle.dispose();
      },
    );
  });

  group('P0-3 Speech fallbacks, captions, & quiet mode persistence', () {
    test(
      'all speech prompts arm checkTimeout and Q06 recalls show 2 choices',
      () {
        for (final step in [
          FamilyHouseStep.q0SayHola,
          FamilyHouseStep.q3SayDeNada1,
          FamilyHouseStep.q3SayDeNada2,
          FamilyHouseStep.q4SayDeNada,
          FamilyHouseStep.q6SayPorFavor2,
          FamilyHouseStep.q6SayGracias2,
          FamilyHouseStep.q9SaySi,
          FamilyHouseStep.q9SayNo,
          FamilyHouseStep.q10SayDeNadaFinal,
          FamilyHouseStep.q12SayHolaSofia,
        ]) {
          final s = FamilyHouseState()..step = step;
          final room = switch (step) {
            FamilyHouseStep.q9SaySi ||
            FamilyHouseStep.q9SayNo => FamilyHouseBeats.kitchenRoomId,
            FamilyHouseStep.q10SayDeNadaFinal => FamilyHouseBeats.livingRoomId,
            FamilyHouseStep.q12SayHolaSofia => FamilyHouseBeats.patioRoomId,
            _ => FamilyHouseBeats.frontRoomId,
          };
          expect(
            FamilyHouseStage.checkTimeout(s, room),
            TownMotion.inRoomCheckDelay,
            reason: '${step.name} should arm 5s fallback timer',
          );
        }

        final q6Please = FamilyHouseSpeech.promptFor(
          FamilyHouseState()..step = FamilyHouseStep.q6SayPorFavor2,
          FamilyHouseBeats.frontRoomId,
          (_) => WordPhase.check,
        )!;
        expect(q6Please.bubbleChoices.map((o) => o.id).toList(), [
          'phrase_please',
          'phrase_thank_you',
        ]);
        final q6Gracias = FamilyHouseSpeech.promptFor(
          FamilyHouseState()..step = FamilyHouseStep.q6SayGracias2,
          FamilyHouseBeats.frontRoomId,
          (_) => WordPhase.check,
        )!;
        expect(q6Gracias.bubbleChoices.map((o) => o.id).toList(), [
          'phrase_please',
          'phrase_thank_you',
        ]);
      },
    );

    testWidgets(
      'mic unavailable reveals bubbles without writing English into Spanish caption & quiet mode persists',
      (tester) async {
        final s = FamilyHouseState()
          ..quest = 3
          ..step = FamilyHouseStep.q3SayDeNada1;
        final store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: s,
        );
        final speech = _ConfigurableSpeechListener(isAvailable: false);
        final clips = ControlledClipPlayer();
        final state = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          speech: speech,
          clips: clips,
        );
        await settleAudio(tester, clips);

        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        expect(state.parts.session.speechFeedbackText, isNull);
        expect(find.text(TownWording.micUnavailable), findsNothing);
        expect(
          find.byKey(
            TownRoomKeys.scriptSpeechBubbleKey('phrase_youre_welcome'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(TownRoomKeys.quietToggleKey));
        await tester.pump();
        expect(TownSaveStore.readQuietMode(store), isTrue);

        // Reload screen cleanly with the same store -> quietMode stays true.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final reloaded = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          speech: speech,
        );
        expect(reloaded.parts.session.quietMode, isTrue);
      },
    );
  });

  group('P1-1 Q05->Q06 5s check timeout & audio.isBusy + blocked walk', () {
    testWidgets('Q05->Q06 waits for q05_5_6_u2 then fires checkTimeout at 5s', (
      tester,
    ) async {
      final s = FamilyHouseState()
        ..quest = 5
        ..step = FamilyHouseStep.q5WaterSmall
        ..heldItemId = 'item_water'
        ..heldPropId = 'porch_water_bottle';
      final store = await makeHouseStore(
        roomId: FamilyHouseBeats.frontRoomId,
        state: s,
      );
      final clips = ControlledClipPlayer();
      final state = await pumpHouseRoom(
        tester,
        roomId: FamilyHouseBeats.frontRoomId,
        store: store,
        clips: clips,
      );
      await settleAudio(tester, clips);

      final host = state.roomHost!;
      expect(state.audio.isBusy, isFalse);
      state.parts.bridge.actInRoom((h) => h.tapProp('plant_small_pot_1'));
      await tester.pump();
      expect(host.script.save()['step'], 'q6NeedThirstWater');
      expect(clips.played, isNotEmpty);

      // Pump 5s while audio is still busy: checkTimeout must wait cleanly.
      await tester.pump(TownMotion.inRoomCheckDelay);
      expect(host.script.save()['helpShown'], isFalse);

      // Finish playing audio + any walk -> onActivitySettled arms 5s timer -> fires cleanly!
      await settleAudio(tester, clips);
      for (var i = 0; i < 60 && state.parts.npc.target != null; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(TownMotion.inRoomCheckDelay);
      expect(host.script.save()['helpShown'], isTrue);
      expect(state.parts.npc.target, isNull);
    });
  });

  group('P1-2, P1-3, P1-4, P1-5 Polish & Word-Tap Regressions', () {
    test(
      'P1-2 closed Porch window resolves main frame box, not left shutter',
      () {
        final scene3d = createTown3dRoomScene(
          'family_house_front',
          pointPack: pointPack,
          angledPropPack: angledPack,
        ) as Town3dSpecRoomScene;
        final bake = scene3d.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
        final target = TownNpcPoses.find3dHitTarget(
          scene3d,
          bake,
          'ta_fh_front_window',
          propStates: const {'porch_shutters': 'closed'},
        );
        expect(target?.id, 'ta_fh_front_window');
        final closedTargets = scene3d.resolveHitTargets(
          bake,
          propStates: const {'porch_shutters': 'closed'},
        );
        expect(
          closedTargets.any((t) => t.id == 'ta_fh_front_window_shutter_left'),
          isFalse,
        );
        final openTargets = scene3d.resolveHitTargets(
          bake,
          propStates: const {'porch_shutters': 'open'},
        );
        expect(
          openTargets.any((t) => t.id == 'ta_fh_front_window_shutter_left'),
          isTrue,
        );
      },
    );

    test('P1-3 pixel-art pointing arm & clean messy thought icon', () {
      final base = Uint32List(48 * 64);
      // Paint small torso center silhouette so arm attaches neatly.
      for (var y = 26; y <= 46; y++) {
        for (var x = 20; x <= 28; x++) {
          base[y * 48 + x] = 0xFF335577;
        }
      }
      final pointed = TownNpcPoses.applyPointingPoseToSpriteCopy(
        base,
        appearance: CreatorCatalog.defaultKidAppearance,
        pointAngleRad: 0.0,
      );
      var diffCount = 0;
      for (var i = 0; i < base.length; i++) {
        if (pointed.px[i] != base[i]) diffCount++;
      }
      expect(diffCount, greaterThan(10));
      expect(diffCount, lessThan(220));

      final messySprite = TownNeedIcons.buildNeedIconSprite(RoomNeedIcon.messy);
      var nonTransparent = 0;
      for (final p in messySprite.px) {
        if ((p >>> 24) > 0) nonTransparent++;
      }
      expect(messySprite.w, 18);
      expect(messySprite.h, 18);
      expect(nonTransparent, inInclusiveRange(40, 180));
    });

    test(
      'P1-4 syllable tokens, PR vocative glosses, & delivery canDrink=false',
      () {
        final lookup = TownWordLookup.forPack(v3Pack);
        final tokens = lookup.tokenize(
          'Ma — mi? ¡Ho — la! De — na — da. Por fa — vor.',
        );
        expect(tokens.map((t) => t.displayText).toList(), [
          'Ma — mi?',
          '¡Ho — la!',
          'De — na — da.',
          'Por fa — vor.',
        ]);
        expect(lookup.lookup('Ma — mi?')?.id, 'item_mom');
        expect(lookup.lookup('De — na — da.')?.id, 'phrase_youre_welcome');
        expect(lookup.lookup('Por fa — vor.')?.id, 'phrase_please');

        expect(
          TownWordLookup.prVocativeMeaningOverride(
            pack: v3Pack,
            item: v3Pack.items['item_dad']!,
            rawWord: 'papá?',
            roomId: FamilyHouseBeats.frontRoomId,
            speakerId: 'mama',
            fullSubtitle: '¿Cómo estás, papá?',
          ),
          TownWording.prVocativePapaMeaning,
        );
        expect(
          TownWordLookup.prVocativeMeaningOverride(
            pack: v3Pack,
            item: v3Pack.items['item_mom']!,
            rawWord: 'Mami?',
            roomId: FamilyHouseBeats.frontRoomId,
            speakerId: 'papa',
            fullSubtitle: '¿Mami?',
          ),
          isNull,
        );

        final s3 =
            FamilyHouseScript(
              roomId: FamilyHouseBeats.frontRoomId,
              pack: v3Pack,
            )..restore({
              'quest': 3,
              'step': 'q3GiveAbuela1',
              'heldItemId': 'item_water',
              'heldPropId': 'porch_water_glass_full',
              'heldLiquidId': 'water',
              'heldCanDrink': true,
            });
        expect(s3.heldItem, isNotNull);
        expect(s3.heldItem?.canDrink, isFalse);

        final s6 =
            FamilyHouseScript(
              roomId: FamilyHouseBeats.frontRoomId,
              pack: v3Pack,
            )..restore({
              'quest': 6,
              'step': 'q6NeedThirstWater',
              'heldItemId': 'item_water',
              'heldPropId': 'porch_water_glass_full',
              'heldLiquidId': 'water',
              'heldCanDrink': true,
            });
        expect(s6.heldItem?.canDrink, isTrue);

        // In-room check room-gating: q9CheckPorFavor is kitchen-only, q11NeedMessy is living-only.
        final q9WrongRoom = FamilyHouseState()
          ..quest = 9
          ..step = FamilyHouseStep.q9CheckPorFavor;
        expect(
          FamilyHouseStage.checkTimeout(
            q9WrongRoom,
            FamilyHouseBeats.frontRoomId,
          ),
          isNull,
        );
        expect(
          FamilyHouseStage.isCheckStepActive(
            q9WrongRoom,
            FamilyHouseBeats.frontRoomId,
          ),
          isFalse,
        );
        expect(
          FamilyHouseStage.isCheckStepActive(
            q9WrongRoom,
            FamilyHouseBeats.kitchenRoomId,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'compact 375x667 mic <= 76px, floor plan hides title plate + locked feedback, word bubble dismisses & zero vertical jump',
      (tester) async {
        final s = FamilyHouseState()
          ..quest = 3
          ..step = FamilyHouseStep.q3SayDeNada1
          ..bubblesForced = true;
        final store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: s,
        );
        final clips = ControlledClipPlayer();
        final state = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          clips: clips,
          surfaceSize: const Size(375, 667),
        );
        await settleAudio(tester, clips);

        final discRect = tester.getRect(
          find.byKey(const ValueKey<String>('noche_mic_disc')),
        );
        expect(discRect.height, lessThanOrEqualTo(76.0));
        final micRectBefore = tester.getRect(
          find.byKey(TownRoomKeys.micButtonKey),
        );

        // Tap a word token to open word bubble -> then fold caption -> bubble auto-dismisses & mic doesn't jump!
        final wordFinder = find.byType(RoomCaptionWord).first;
        await tester.tap(wordFinder);
        await tester.pump();
        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);

        state.parts.titles.cancelTimers();
        state.parts.host.update(
          () => state.parts.titles.captionVisible = false,
        );
        await tester.pump();
        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);
        final micRectAfterFold = tester.getRect(
          find.byKey(TownRoomKeys.micButtonKey),
        );
        expect(
          micRectAfterFold.top,
          greaterThanOrEqualTo(micRectBefore.top - 0.1),
        );

        // Open floor plan -> title plate hides; tap locked bedroom tile -> calm hint shown.
        await tester.tap(find.byKey(TownRoomKeys.roomTitlePlateKey));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.roomTitlePlateKey), findsNothing);

        await tester.tap(
          find.byKey(TownRoomKeys.housePlanTileKey('family_house_bedroom')),
        );
        await tester.pump();
        expect(
          find.byKey(TownRoomKeys.housePlanLockedFeedbackKey),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Q1 shutters stay open during q01_1_6_u1, idle nudge keeps caption, and Mami/reload restores caption',
      (tester) async {
        final s = FamilyHouseState()
          ..quest = 1
          ..step = FamilyHouseStep.q1TapWindow;
        final store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: s,
        );
        final clips = ControlledClipPlayer();
        final state = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          clips: clips,
        );
        await settleAudio(tester, clips);

        // Tap window -> opens shutters & advances to q1SayHolaAbuela, then speak 'Hola'
        // -> Abuela speaks q01_1_6_u1 while shutters must stay open in renderer!
        state.parts.bridge.actInRoom((h) => h.tapProp('porch_shutters'));
        await tester.pump();
        await settleAudio(tester, clips);
        state.parts.bridge.actInRoom(
          (h) => h.submitSpeechReply(transcript: 'Hola', recognized: true),
        );
        await tester.pump();
        expect(state.audio.current?.lineKey, 'q01_1_6_u1');
        expect(
          state.roomHost!.script.forceWindowGuestForBeat('q01_1_6_u1'),
          isTrue,
        );
        expect(
          state.roomHost!.script.propStateOverridesForBeat('q01_1_6_u1'),
          const {'porch_shutters': 'open'},
        );
        expect(state.roomHost!.script.propStates['porch_shutters'], 'closed');
        expect(state.parts.renderer.npcHitRects.containsKey('abuela'), isTrue);

        await settleAudio(tester, clips);
        expect(state.parts.renderer.npcHitRects.containsKey('abuela'), isFalse);
        final promptClipBefore = state.parts.session.lastSpokenClipId;
        final promptTextBefore = state.parts.session.companionPokeText;

        // Idle nudge in FamilyHouseScript must not overwrite caption or replay clip.
        await tester.pump(const Duration(seconds: 20));
        expect(state.parts.session.companionPokeText, promptTextBefore);
        expect(state.parts.session.lastSpokenClipId, promptClipBefore);

        // Fade caption manually, tap Mami -> restores prompt caption & replay button!
        state.parts.host.update(() {
          state.parts.titles.captionVisible = false;
          state.parts.titles.captionMounted = false;
        });
        await tester.pump();
        state.parts.stageTaps.dispatchTapNpc('mama', canSetState: true);
        await tester.pump();
        expect(state.parts.titles.captionMounted, isTrue);
        expect(find.byKey(TownRoomKeys.captionReplayKey), findsOneWidget);

        // Browser reload mid-step restores the active prompt caption + replay button!
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final reloaded = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: store,
          clips: clips,
        );
        expect(reloaded.parts.titles.captionMounted, isTrue);
        expect(reloaded.parts.session.lastSpokenClipId, isNotNull);
        expect(find.byKey(TownRoomKeys.captionReplayKey), findsOneWidget);
      },
    );
  });

  group('PR #1314 cross-model review regressions', () {
    test('q10GivePapaJuice room transition skips entry replay and Mami tap uses room prompt', () {
      final clock = FakeClock(200000);
      final progress = _FakeTownProgressStore(clock: clock);
      final frontLines = <RoomLine>[];
      var sharedFlags = <String, Object?>{};

      final hostFront = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.frontRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: sharedFlags,
        onLines: frontLines.addAll,
        onPersist: (next) => sharedFlags = next,
        progress: progress,
        clock: clock,
      );
      addTearDown(hostFront.dispose);
      hostFront.script.restore({
        'quest': 10,
        'step': 'q10GoFrontJuice',
        'lastEnteredRoomId': FamilyHouseBeats.livingRoomId,
      });
      hostFront.enter();
      frontLines.clear();

      // Pick up juice on the porch -> advances to q10GivePapaJuice.
      expect(hostFront.tapProp('porch_juice_glass_full'), isTrue);
      expect(hostFront.script.save()['step'], 'q10GivePapaJuice');
      expect(
        hostFront.script.save()['lastEnteredRoomId'],
        FamilyHouseBeats.frontRoomId,
      );

      // Tapping Mami on porch speaks q10_10_2_u1 ("Papi está en la sala.").
      frontLines.clear();
      hostFront.tapNpc('mama');
      expect(frontLines.map((l) => l.lineKey), ['q10_10_2_u1']);

      // Transition into living room: must NOT speak q10_10_6_u1 on entry.
      final livingLines = <RoomLine>[];
      final hostLiving = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.livingRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: sharedFlags,
        onLines: livingLines.addAll,
        onPersist: (next) => sharedFlags = next,
        progress: progress,
        clock: clock,
      );
      addTearDown(hostLiving.dispose);
      hostLiving.enter();
      expect(livingLines, isEmpty);

      // Tapping Mami in living room speaks q10_10_5_u1 (from guestPapaId), not q10_10_6_u1.
      hostLiving.tapNpc('mama');
      expect(livingLines.map((l) => l.lineKey), ['q10_10_5_u1']);
      expect(livingLines.single.speakerId, FamilyHouseBeats.guestPapaId);

      // Tapping Mami in kitchen speaks q10_10_2_u1 (from companionMamaId).
      final kitchenLines = <RoomLine>[];
      final hostKitchen = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.kitchenRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: sharedFlags,
        onLines: kitchenLines.addAll,
        onPersist: (next) => sharedFlags = next,
        progress: progress,
        clock: clock,
      );
      addTearDown(hostKitchen.dispose);
      hostKitchen.enter();
      expect(kitchenLines, isEmpty);
      hostKitchen.tapNpc('mama');
      expect(kitchenLines.map((l) => l.lineKey), ['q10_10_2_u1']);
      expect(kitchenLines.single.speakerId, FamilyHouseBeats.companionMamaId);
    });

    test('q13GoBath and q14GoFront normal room transitions do not re-speak intro when introSpokenForStep is true', () {
      final clock = FakeClock(210000);
      final progress = _FakeTownProgressStore(clock: clock);

      final q13State = FamilyHouseState()
        ..quest = 13
        ..step = FamilyHouseStep.q13GoBath
        ..introSpokenForStep = true
        ..lastEnteredRoomId = FamilyHouseBeats.livingRoomId
        ..lastPromptLineKey = 'q13_13_2_u1'
        ..lastPromptSpeakerId = FamilyHouseBeats.companionMamaId;
      final q13Lines = <RoomLine>[];
      final q13Kitchen = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.kitchenRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: {
          HouseLoopSave.worldFlagKey: (HouseLoopSave(
            questNumber: 13,
          )..scriptState.addAll(q13State.toJson())).toJson(),
        },
        onLines: q13Lines.addAll,
        onPersist: (_) {},
        progress: progress,
        clock: clock,
      );
      addTearDown(q13Kitchen.dispose);
      q13Kitchen.enter();
      expect(q13Lines, isEmpty);

      final q14State = FamilyHouseState()
        ..quest = 14
        ..step = FamilyHouseStep.q14GoFront
        ..introSpokenForStep = true
        ..lastEnteredRoomId = FamilyHouseBeats.bathroomRoomId
        ..lastPromptLineKey = 'q14_14_1_u1'
        ..lastPromptSpeakerId = FamilyHouseBeats.companionMamaId;
      final q14Lines = <RoomLine>[];
      final q14Living = RoomScriptHost(
        script: FamilyHouseScript(
          roomId: FamilyHouseBeats.livingRoomId,
          pack: v3Pack,
        ),
        pack: v3Pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(0)),
        worldFlags: {
          HouseLoopSave.worldFlagKey: (HouseLoopSave(
            questNumber: 14,
          )..scriptState.addAll(q14State.toJson())).toJson(),
        },
        onLines: q14Lines.addAll,
        onPersist: (_) {},
        progress: progress,
        clock: clock,
      );
      addTearDown(q14Living.dispose);
      q14Living.enter();
      expect(q14Lines, isEmpty);
    });

    test('PR vocative papá/mamá precision matches only true vocatives', () {
      final lookup = TownWordLookup.forPack(v3Pack);
      String? resolveWord(
        String subtitle,
        int index, {
        String speakerId = 'mama',
      }) {
        final tokens = lookup.tokenize(subtitle);
        return TownWordLookup.resolvePackWordGloss(
          pack: v3Pack,
          rawWord: tokens[index].displayText,
          fullSubtitle: subtitle,
          wordIndex: index,
          roomId: FamilyHouseBeats.frontRoomId,
          speakerId: speakerId,
        )?.meaning;
      }

      // True PR vocatives -> PR vocative gloss.
      expect(
        resolveWord('¡Hola, papá! Soy Mami.', 1),
        TownWording.prVocativePapaMeaning,
      );
      expect(
        resolveWord('¿Cómo estás, mamá?', 2, speakerId: 'papa'),
        TownWording.prVocativeMamaMeaning,
      );
      expect(
        resolveWord('¡Papá! ¡Abre la ventana!', 0),
        TownWording.prVocativePapaMeaning,
      );

      // Non-vocatives / excluded forms -> normal "dad" / "mom".
      expect(resolveWord('¿Y papá?', 1), 'dad');
      expect(resolveWord('¡Hola, Papá! ¿Cómo estás?', 1), 'dad');
      expect(resolveWord('¡Mira quién está aquí! ¡Papá!', 4), 'dad');
      expect(resolveWord('Mira la familia: mamá, papá, abuelo.', 4), 'dad');
      expect(resolveWord('Mira la familia: mamá, papá, abuelo.', 3), 'mom');
    });

    testWidgets(
      'no-speech error on scripted check step routes to submitSpeechReply(recognized: false)',
      (tester) async {
        // 1) Check step (q4CheckBien): grades failed check + speaks silent hint instead of only setting bubblesForced.
        final q4State = FamilyHouseState()
          ..quest = 4
          ..step = FamilyHouseStep.q4CheckBien;
        final q4Store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: q4State,
        );
        final q4Speech = _ConfigurableSpeechListener(isAvailable: true);
        final q4Clips = ControlledClipPlayer();
        final clk = FakeClock(220000);
        final progress = _FakeTownProgressStore(clock: clk);
        final wellKey = v3Pack.items['adv_well']!.progressKey;
        progress.markMet(wellKey);
        final screen = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: q4Store,
          clock: clk,
          speech: q4Speech,
          clips: q4Clips,
          progress: progress,
        );
        await settleAudio(tester, q4Clips);

        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        expect(q4Speech.activeTurn, isNotNull);
        q4Speech.activeTurn!.complete(SpeechResult(error: 'no-speech'));
        await tester.pump();

        expect(progress.word(wellKey)?.ear.fallos, 1);
        expect(screen.roomHost?.script.save()['helpShown'], isTrue);
        expect(screen.parts.session.micState, NocheMicState.notYet);
        await settleAudio(tester, q4Clips);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // 2) Two-try silentCount step (q0SayHola): first no_speech increments silentCount without forcing bubbles.
        final q0State = FamilyHouseState()
          ..quest = 0
          ..step = FamilyHouseStep.q0SayHola;
        final q0Store = await makeHouseStore(
          roomId: FamilyHouseBeats.frontRoomId,
          state: q0State,
        );
        final q0Speech = _ConfigurableSpeechListener(isAvailable: true);
        final q0Clips = ControlledClipPlayer();
        final q0Screen = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.frontRoomId,
          store: q0Store,
          speech: q0Speech,
          clips: q0Clips,
        );
        await settleAudio(tester, q0Clips);

        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        q0Speech.activeTurn!.complete(SpeechResult(error: 'no_speech'));
        await tester.pump();

        expect(q0Screen.roomHost?.script.save()['silentCount'], 1);
        expect(q0Screen.roomHost?.script.save()['bubblesForced'], isFalse);
        await settleAudio(tester, q0Clips);
      },
    );

    test('RoomAudioChannel invokes onBecameIdle without onSequenceEnd when guard drops beat or cancel() runs', () async {
      final clips = ControlledClipPlayer();
      var sequenceEnds = 0;
      var becameIdleCalls = 0;
      final channel = RoomAudioChannel(
        clips: clips,
        unrecordedClipIds: <String>{},
        onSequenceEnd: () => sequenceEnds++,
        onBecameIdle: () => becameIdleCalls++,
      );
      addTearDown(channel.dispose);

      await channel.say([RoomBeat(clipId: 'clip_1', guard: () => false)]);
      expect(channel.isBusy, isFalse);
      expect(sequenceEnds, 0);
      expect(becameIdleCalls, 1);

      final playing = channel.say([const RoomBeat(clipId: 'clip_2')]);
      await Future<void>.delayed(Duration.zero);
      expect(channel.isBusy, isTrue);
      channel.cancel();
      await playing;
      expect(channel.isBusy, isFalse);
      expect(sequenceEnds, 0);
      expect(becameIdleCalls, 2);
    });
  });
}
