import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_scripts.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../repo_root.dart';
import '../room_audio_channel_fakes.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

/// Strict SRS tracker: `intro: true` only reaches `etapa = 1`; ONLY
/// `ok: true, intro: false` (passing a CHECK) advances `etapa >= 2`, and
/// misses always schedule 10-minute retry without 7-day parking (`aparcada == 0`).
final class _StrictV3ProgressStore extends FakeProgressStore
    implements TownProgressStore {
  _StrictV3ProgressStore({required super.clock});

  static const int dayMs = 24 * 60 * 60 * 1000;
  static const int tenMinMs = 10 * 60 * 1000;

  final Set<String> metWords = <String>{};
  final Set<String> recheckWords = <String>{};
  final List<({String word, Skill skill, bool ok, bool intro})> answerLog = [];

  @override
  bool isMet(String w) => metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheckWords.contains(w);

  @override
  void markMet(String w) {
    if (metWords.contains(w)) return;
    metWords.add(w);
    recheckWords.add(w);
    if (word(w) == null) {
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
  List<String> due(Skill skill, {int? at}) {
    final t = at ?? clock.nowMs();
    final out = <String>[];
    for (final rec in words) {
      final s = rec.of(skill);
      if (s.due > 0 && s.due <= t && !(s.aparcada > t)) {
        out.add(rec.w);
      }
    }
    return out;
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    answerLog.add((word: w, skill: skill, ok: ok, intro: intro));
    final t = clock.nowMs();
    final rec = word(w) ?? WordRecord(w: w, primera: t);
    final sr = rec.of(skill);
    sr.n++;
    sr.ultima = t;
    if (intro && ok) {
      if (sr.etapa < 1) sr.etapa = 1;
      if (sr.gap == 0) sr.gap = 1;
      sr.due = t + dayMs;
    } else if (skill == Skill.ear && recheckWords.contains(w) && ok) {
      recheckWords.remove(w);
      sr.bien++;
      sr.fallos = 0;
      if (sr.etapa < 2) sr.etapa = 2;
      if (sr.gap == 0) sr.gap = 1;
      sr.due = t + dayMs;
      sr.aciertos.add(t);
    } else if (ok) {
      sr.bien++;
      sr.fallos = 0;
      sr.seguidas++;
      if (sr.etapa < 2) sr.etapa = 2;
      if (sr.aciertos.isNotEmpty && sr.etapa < 3) sr.etapa = 3;
      sr.gap = sr.gap > 0 ? sr.gap * 2.5 : 1.0;
      sr.due = (t + sr.gap * dayMs).round();
      sr.aciertos.add(t);
    } else {
      sr.seguidas = 0;
      sr.fallos++;
      sr.aparcada = 0;
      sr.due = t + tenMinMs;
      if (sr.fallos >= 3) {
        sr.marca = 1;
        sr.fallos = 0;
      }
    }
    put(rec);
    return sr;
  }
}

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
  late final FakeTownEngine engine;
  engine = FakeTownEngine(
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
  return engine;
}

void main() {
  late FakeTownPack v3Pack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledPack;
  late Map<String, dynamic> manifestClips;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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
    final rawManifest = jsonDecode(
      File('${repoRoot().path}/content/town/es/audio_manifest.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    manifestClips = rawManifest['clips'] as Map<String, dynamic>;
  });

  group('1. Manifest coverage, registration & gendered clips', () {
    test(
      'all 200 house_v3 rules & 187 unique clips resolve for both boy and girl',
      () {
        final v3Rules = [
          for (final r in v3Pack.dialogueRules)
            if (r.criteria['quest'] == FamilyHouseBeats.questGroupKey &&
                r.criteria['room'] == FamilyHouseBeats.dialogueRoomId)
              r,
        ];
        expect(v3Rules, hasLength(200));

        final ruleBeats = {
          for (final r in v3Rules) r.criteria['beat'] as String,
        };
        final uniqueRuleClips = {for (final r in v3Rules) r.clipId};
        expect(uniqueRuleClips, hasLength(187));

        final expectedRuleBeats = <String>{};
        for (final beat in FamilyHouseBeats.allBaseBeatKeys) {
          if (ruleBeats.contains(beat)) {
            expectedRuleBeats.add(beat);
          } else {
            expect(
              ruleBeats,
              contains('${beat}_boy'),
              reason: 'Missing ${beat}_boy',
            );
            expect(
              ruleBeats,
              contains('${beat}_girl'),
              reason: 'Missing ${beat}_girl',
            );
            expectedRuleBeats
              ..add('${beat}_boy')
              ..add('${beat}_girl');
          }
        }
        expect(expectedRuleBeats, equals(ruleBeats));

        final deck = TownA1LineDeck(rng: FakeRng(0));
        for (final sex in CharacterSex.values) {
          final store = _StrictV3ProgressStore(clock: FakeClock());
          final clock = FakeClock();
          final host = RoomScriptHost(
            script: FamilyHouseScript(
              roomId: FamilyHouseBeats.frontRoomId,
              pack: v3Pack,
            ),
            pack: v3Pack,
            lineDeck: deck,
            worldFlags: const {},
            learnerSex: sex,
            onLines: (_) {},
            onPersist: (_) {},
            progress: store,
            clock: clock,
          );
          addTearDown(host.dispose);
          for (final beat in FamilyHouseBeats.allBaseBeatKeys) {
            expect(
              host.hasLine(beat),
              isTrue,
              reason: 'Beat $beat should resolve for $sex',
            );
            final resolved = <RoomLine>[];
            final checkHost = RoomScriptHost(
              script: FamilyHouseScript(
                roomId: FamilyHouseBeats.frontRoomId,
                pack: v3Pack,
              ),
              pack: v3Pack,
              lineDeck: deck,
              worldFlags: const {},
              learnerSex: sex,
              onLines: resolved.addAll,
              onPersist: (_) {},
              progress: store,
              clock: clock,
            );
            checkHost.say(beat);
            checkHost.idle();
            expect(
              resolved,
              isNotEmpty,
              reason: 'Beat $beat produced zero lines',
            );
            expect(
              manifestClips.containsKey(resolved.first.clipId),
              isTrue,
              reason:
                  'Clip ${resolved.first.clipId} for $beat missing in manifest',
            );
            checkHost.dispose();
          }
        }

        final store = _StrictV3ProgressStore(clock: FakeClock());
        final boyLines = <RoomLine>[];
        final girlLines = <RoomLine>[];
        final boyHost = RoomScriptHost(
          script: FamilyHouseScript(
            roomId: FamilyHouseBeats.frontRoomId,
            pack: v3Pack,
          ),
          pack: v3Pack,
          lineDeck: deck,
          worldFlags: const {},
          learnerSex: CharacterSex.male,
          onLines: boyLines.addAll,
          onPersist: (_) {},
          progress: store,
          clock: FakeClock(),
        )..onSayLine('q00_0_1_u1', FamilyHouseBeats.companionMamaId);
        final girlHost = RoomScriptHost(
          script: FamilyHouseScript(
            roomId: FamilyHouseBeats.frontRoomId,
            pack: v3Pack,
          ),
          pack: v3Pack,
          lineDeck: deck,
          worldFlags: const {},
          learnerSex: CharacterSex.female,
          onLines: girlLines.addAll,
          onPersist: (_) {},
          progress: store,
          clock: FakeClock(),
        )..onSayLine('q00_0_1_u1', FamilyHouseBeats.companionMamaId);
        expect(boyLines.first.clipId, isNot(equals(girlLines.first.clipId)));
        expect(boyLines.first.text, isNot(equals(girlLines.first.text)));
        boyHost.dispose();
        girlHost.dispose();
      },
    );

    test('RoomScripts.forRoom registers FamilyHouseScript for all 6 rooms and resolves all 16 quest titles', () {
      for (final roomId in HouseFloorPlanGraph.houseRoomIds) {
        final script = RoomScripts.forRoom(roomId, v3Pack, isA1KidMode: true);
        expect(script, isA<FamilyHouseScript>(), reason: 'Room $roomId');
        expect(RoomScripts.forRoom(roomId, v3Pack, isA1KidMode: false), isNull);
      }

      final allCards = FamilyHouseBeats.buildQuests(
        quest: FamilyHouseBeats.questDefs.length - 1,
        stepIndex: 0,
        completedQuests: {for (final d in FamilyHouseBeats.questDefs) d.id},
      );
      final cards = TownQuestCardItem.fromCards(allCards, v3Pack);
      expect(cards, hasLength(16));
      for (final c in cards) {
        expect(c.sentence, isNotEmpty);
      }
    });
  });

  group('2. End-to-end 390x844 playthrough of Quests 0-15 across all 6 rooms', () {
    testWidgets(
      'completes all 16 quests, teaches+checks all 25 Porch words (ear.etapa>=2 & mouth.bien>0 for spoken), proves all 7 needs, shows evening+bedtime dim',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clock = FakeClock(1000000);
        final progress = _StrictV3ProgressStore(clock: clock);
        final store = FakeKeyValueStore();
        final clips = ControlledClipPlayer();
        final speech = FakeSpeechListener(
          results: const [
            'Mami', // 0.2
            'hola', // 0.4
            'hola', // 1.5
            'bien', // 2.1
            'de nada', // 3.6
            'de nada', // 3.8
            'bien', // 4.1 CHECK (ear + mouth)
            'de nada', // 4.5
            'por favor', // 6.3
            'gracias', // 6.5
            'por favor', // 6.6a
            'gracias', // 6.6b
            'adiós', // 7.10
            'hola', // 8.4 CHECK + need talk (ear + mouth)
            'sí', // 9.5
            'por favor', // 9.6 CHECK (ear + mouth)
            'gracias', // 9.8 CHECK (ear + mouth)
            'no', // 9.11
            'de nada', // 10.4 CHECK (ear + mouth)
            'de nada', // 10.8
            'hola', // 12.3
            'sí', // 12.4 CHECK (ear + mouth)
            'no', // 12.6 CHECK (ear + mouth)
            'adiós', // 12.9 CHECK (ear + mouth)
          ],
          confidences: List.filled(24, 0.95),
          instant: true,
        );
        final engine = _makeHouseEngine(roomId: 'family_house_front');
        final base = fakeServices(
          clips: clips,
          speech: speech,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );
        final services = Services(
          progress: progress,
          course: base.course,
          clips: clips,
          speech: speech,
          call: base.call,
          nav: base.nav,
          clock: clock,
          rng: base.rng,
          haptics: base.haptics,
          info: base.info,
          pictures: base.pictures,
          storage: (space) =>
              space == TownSaveStore.storageSpace ? store : base.storage(space),
          reduceMotion: true,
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
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        Future<void> flushAudio() async {
          for (var i = 0; i < 6; i++) {
            clips.finishAll();
            await tester.runAsync(() => settle(4));
            await tester.pump(const Duration(milliseconds: 250));
          }
        }

        Future<void> sayMic() async {
          await flushAudio();
          final micFinder = find.byKey(TownRoomKeys.micButtonKey);
          expect(micFinder, findsOneWidget);
          await tester.tap(micFinder);
          await tester.pump();
          await tester.runAsync(() => settle(6));
          await tester.pump();
          await flushAudio();
        }

        bool tapProp(String propId) {
          var ok = false;
          state.parts.bridge.actInRoom(
            (h) => ok = h.tapProp(propId),
            sparkle: true,
          );
          return ok;
        }

        bool tapNpc(String npcId) {
          var ok = false;
          state.parts.bridge.actInRoom(
            (h) => ok = h.tapNpc(npcId),
            sparkle: true,
          );
          return ok;
        }

        bool tapChair(String chairId) {
          var ok = false;
          state.parts.bridge.actInRoom(
            (h) => ok = h.tapChair(chairId),
            sparkle: true,
          );
          return ok;
        }

        bool tapSelf() {
          var ok = false;
          state.parts.bridge.actInRoom((h) => ok = h.tapSelf(), sparkle: true);
          return ok;
        }

        Future<void> goDoor(String doorwayId) async {
          await flushAudio();
          state.parts.bridge.actInRoom((h) => h.tapDoor(doorwayId));
          await tester.pump();
          await tester.pump();
          await flushAudio();
        }

        RoomScript activeScript() => state.parts.session.roomHost!.script;

        // ---- Quest 0: 0.1–0.5 Mic tutorial + syllable caption ----
        expect(activeScript().speechPrompt?.isMicRevealTutorial, isTrue);
        expect(activeScript().speechPrompt?.highlightSyllables, isTrue);
        expect(activeScript().speechPrompt?.bubbleChoices, hasLength(1));
        await flushAudio();
        state.parts.session.roomHost!.checkTimeout();
        await tester.pump();
        expect(activeScript().speechPrompt?.pulseMicLarger, isTrue);
        expect(activeScript().speechPrompt?.showBubblesNow, isFalse);
        state.parts.session.roomHost!.checkTimeout();
        await tester.pump();
        expect(activeScript().speechPrompt?.showBubblesNow, isTrue);
        expect(find.byKey(TownRoomKeys.scriptSpeechBubblesKey), findsOneWidget);
        expect(
          find.byKey(TownRoomKeys.scriptSpeechBubbleKey('mama')),
          findsOneWidget,
        );
        await sayMic(); // "Mami" -> 0.4 "hola"
        expect(activeScript().speechPrompt?.id, FamilyHouseStep.q0SayHola.name);
        await sayMic(); // "hola" -> Q1
        expect(state.parts.session.roomHost!.houseSave.questNumber, 1);

        // ---- Quest 1: 1.1–1.7 ----
        expect(tapProp('door_to_living'), isTrue);
        await tester.pump();
        expect(tapProp('porch_shutters'), isTrue);
        await tester.pump();
        await sayMic(); // 1.5 "hola"
        expect(
          tapProp('porch_shutters'),
          isTrue,
        ); // 1.7 close -> opens & finishes Q1
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 2);

        // ---- Quest 2: 2.1–2.5 ----
        await sayMic(); // 2.1 "bien"
        expect(
          tapProp('door_to_living'),
          isTrue,
        ); // 2.4 opens door -> finishes Q2
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 3);

        // ---- Quest 3: 3.1–3.8 ----
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapNpc('abuela'), isTrue);
        await tester.pump();
        await sayMic(); // 3.6 "de nada"
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapNpc('abuela'), isTrue);
        await tester.pump();
        await sayMic(); // 3.8 "de nada" -> Q4
        expect(state.parts.session.roomHost!.houseSave.questNumber, 4);

        // ---- Quest 4: 4.1 CHECK bien + 4.2–4.7 ----
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(activeScript().checkTimeout, TownMotion.inRoomCheckDelay);
        expect(activeScript().speechPrompt?.bubbleChoices, hasLength(2));
        await sayMic(); // 4.1 "bien"
        expect(tapProp('porch_juice_glass_full'), isTrue);
        expect(tapNpc('abuela'), isTrue);
        await tester.pump();
        await sayMic(); // 4.5 "de nada"
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapNpc('mama'), isTrue);
        expect(tapProp('porch_juice_glass_full'), isTrue);
        expect(tapNpc('mama'), isTrue);
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 5);

        // ---- Quest 5: 5.1–5.6 ----
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapProp('plant_big_planter'), isTrue);
        expect(tapProp('plant_small_pot_1'), isTrue);
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapProp('plant_small_pot_1'), isTrue);
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 6);

        // ---- Quest 6: 6.1 NEED CHECK thirstWater + 6.2–6.6 ----
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(activeScript().activeNeedCue?.icon, RoomNeedIcon.thirstWater);
        expect(tapProp('porch_water_glass_full'), isTrue);
        expect(tapSelf(), isTrue);
        await tester.pump();
        await sayMic(); // 6.3 "por favor"
        expect(tapNpc('mama'), isTrue); // 6.4 take juice
        await tester.pump();
        await sayMic(); // 6.5 "gracias"
        await sayMic(); // 6.6a "por favor"
        expect(tapNpc('mama'), isTrue);
        await tester.pump();
        await sayMic(); // 6.6b "gracias"
        expect(state.parts.session.roomHost!.houseSave.questNumber, 7);

        // ---- Quest 7: 7.1–7.11 (including CHECK ventana) ----
        expect(tapProp('porch_chair_empty_glass'), isTrue);
        expect(tapProp('porch_side_table'), isTrue);
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(tapProp('porch_shutters'), isTrue); // 7.5 CHECK ventana
        expect(tapProp('porch_shutters'), isTrue); // 7.6 cierra
        expect(tapProp('porch_shutters'), isTrue); // 7.7 abre
        expect(tapProp('porch_shutters'), isTrue); // 7.8a
        expect(tapProp('porch_shutters'), isTrue); // 7.8b
        await tester.pump();
        await sayMic(); // 7.10 "adiós"
        expect(tapProp('porch_shutters'), isTrue); // 7.11 close shutters
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 8);

        // ---- Quest 8: 8.1–8.7 (Papi at window + talk need + opens door -> living) ----
        expect(tapProp('ta_fh_front_house'), isTrue); // 8.2 casa
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(tapProp('door_to_living'), isTrue); // 8.3 CHECK puerta + toca
        await tester.pump();
        expect(activeScript().npcs['papa']?.location, 'at_window');
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 8.4 CHECK hola + NEED talk
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('door_to_living'), isTrue); // 8.5 CHECK abre
        await goDoor('door_to_living'); // 8.7 -> living completes Q8!
        expect(engine.state.currentRoomId, 'family_house_living');
        expect(state.parts.session.roomHost!.houseSave.questNumber, 9);

        // ---- Quest 9: living -> kitchen ----
        await goDoor('door_to_kitchen');
        expect(engine.state.currentRoomId, 'family_house_kitchen');
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(tapNpc('abuela'), isTrue); // 9.3 CHECK abuela
        await tester.pump();
        await sayMic(); // 9.5 "sí"
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 9.6 CHECK "por favor"
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('kitchen_guineo'), isTrue); // 9.7 CHECK toma
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 9.8 CHECK "gracias"
        expect(tapSelf(), isTrue); // 9.9 eat guineo
        await tester.pump();
        await sayMic(); // 9.11 "no" -> Q10
        expect(state.parts.session.roomHost!.houseSave.questNumber, 10);

        // ---- Quest 10: kitchen -> living -> front -> living ----
        expect(tapProp('kitchen_guineo'), isTrue); // 10.2 second guineo
        await goDoor('door_to_living'); // -> living with banana in hand
        expect(find.byKey(TownRoomKeys.handBadgeKey), findsOneWidget);
        expect(activeScript().softOutlineTargetIds, contains('papa'));
        expect(tapNpc('papa'), isTrue); // 10.4
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 10.4 CHECK "de nada"
        await goDoor('door_to_front'); // 10.6 -> front for juice
        expect(engine.state.currentRoomId, 'family_house_front');
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(
          tapProp('porch_juice_glass_full'),
          isTrue,
        ); // 10.7 CHECK jugo + quiero
        await goDoor('door_to_living'); // -> living with juice
        expect(tapNpc('papa'), isTrue); // 10.8 give juice
        await tester.pump();
        await sayMic(); // 10.8 "de nada" -> Q11
        expect(state.parts.session.roomHost!.houseSave.questNumber, 11);

        // ---- Quest 11: living ----
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(tapProp('living_empty_glass'), isTrue);
        expect(tapProp('ta_fh_living_table'), isTrue); // 11.1 NEED messyThing
        await tester.pump();
        expect(tapChair('living_chair_seat'), isTrue); // 11.3 kid sits
        expect(tapChair('living_chair_seat'), isTrue); // 11.4 Mami sits
        expect(
          tapChair('living_sofa_seat'),
          isTrue,
        ); // 11.5 kid sits on sofa -> Q12
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 12);

        // ---- Quest 12: living -> front -> living -> patio ----
        expect(activeScript().checkTimeout, HouseDoorGuide.unhelpedTimeout);
        await goDoor('door_to_front'); // 12.1a
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('porch_water_glass_full'), isTrue); // 12.1b CHECK agua
        await goDoor('door_to_living');
        await goDoor('door_to_patio');
        expect(engine.state.currentRoomId, 'family_house_patio');
        await sayMic(); // 12.3 "hola"
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 12.4 CHECK "sí"
        expect(tapProp('patio_flowers'), isTrue); // 12.5 water flowers
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 12.6 CHECK "no"
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('patio_ball_big'), isTrue); // 12.7 CHECK grande
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('patio_ball_small'), isTrue); // 12.8 CHECK pequeña
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        await sayMic(); // 12.9 CHECK "adiós" -> Q13
        expect(state.parts.session.roomHost!.houseSave.questNumber, 13);

        // ---- Quest 13: patio -> living -> bathroom -> living -> kitchen ----
        await goDoor('door_to_living');
        await goDoor('door_to_bathroom');
        expect(engine.state.currentRoomId, 'family_house_bathroom');
        expect(tapProp('bathroom_sink'), isTrue); // 13.3 wash hands
        await tester.pump();
        expect(
          activeScript().checkTimeout,
          HouseDoorGuide.unhelpedTimeout,
        ); // 13.4 NEED hungry
        await goDoor('door_to_living');
        await goDoor('door_to_kitchen');
        expect(tapProp('kitchen_guineo'), isTrue);
        expect(tapSelf(), isTrue); // 13.4 eat -> Q14
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 14);

        // ---- Quest 14: kitchen -> living -> front ----
        await goDoor('door_to_living');
        await goDoor('door_to_front');
        expect(engine.state.currentRoomId, 'family_house_front');
        expect(activeScript().isCheckStepActive, isTrue);
        expect(activeScript().highlightTargetId, isNull);
        expect(tapChair('porch_chair_kid'), isTrue); // 14.2 NEED tired
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('door_to_living'), isTrue); // 14.3 CHECK cierra
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        // Verify Q14.4 door/window tap is non-graded re-ask, then casa passes!
        expect(tapProp('door_to_living'), isFalse);
        expect(tapProp('ta_fh_front_house'), isTrue); // 14.4 CHECK casa
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('porch_juice_glass_full'), isTrue);
        expect(tapNpc('abuela'), isTrue); // 14.5 NEED thirstJuice
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapChair('porch_chair_kid'), isTrue); // 14.6 CHECK silla
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(tapProp('porch_chair_empty_glass'), isTrue); // 14.7 CHECK vaso
        expect(tapProp('porch_side_table'), isTrue);
        await tester.pump();
        expect(activeScript().isCheckStepActive, isTrue);
        expect(
          tapChair('porch_chair_kid'),
          isTrue,
        ); // 14.8 CHECK se sienta -> Q15
        await tester.pump();
        expect(state.parts.session.roomHost!.houseSave.questNumber, 15);

        // ---- Quest 15: front -> living -> bathroom -> living -> bedroom ----
        expect(activeScript().isEveningLight, isTrue);
        await goDoor('door_to_living'); // opens front door -> living
        await goDoor('door_to_bathroom');
        expect(tapProp('bathroom_sink'), isTrue); // 15.1 NEED messySelf
        await goDoor('door_to_living');
        await goDoor('door_to_bedroom');
        expect(engine.state.currentRoomId, 'family_house_bedroom');
        expect(tapChair('bedroom_bed_seat'), isTrue); // 15.3 sleep in bed
        await tester.pump();

        expect(activeScript().isDimmed, isTrue);
        expect(find.byKey(TownRoomKeys.bedtimeDimOverlayKey), findsOneWidget);

        final finalSave = state.parts.session.roomHost!.houseSave;
        expect(
          finalSave.provenNeeds,
          containsAll([for (final f in HouseNeedFlag.values) f.key]),
        );

        for (final wordId in FamilyHouseBeats.porch25WordIds) {
          final key = v3Pack.items[wordId]!.progressKey;
          final rec = progress.word(key);
          expect(
            rec?.ear.etapa ?? 0,
            greaterThanOrEqualTo(2),
            reason: 'Word $wordId ($key) ear.etapa=${rec?.ear.etapa}',
          );
        }

        for (final spokenWord in const [
          'phrase_hello',
          'adv_well',
          'phrase_youre_welcome',
          'phrase_please',
          'phrase_thank_you',
          'phrase_goodbye',
          'adv_yes',
          'adv_no',
        ]) {
          final key = v3Pack.items[spokenWord]!.progressKey;
          expect(
            progress.word(key)?.mouth.bien ?? 0,
            greaterThan(0),
            reason: 'Spoken word $spokenWord ($key) missing Skill.mouth credit',
          );
        }
      },
    );
  });

  RoomScriptHost makeDirectHost({
    required String roomId,
    required _StrictV3ProgressStore progress,
    required FakeClock clock,
    required List<RoomLine> lines,
    Map<String, Object?> worldFlags = const {},
    void Function(Map<String, Object?>)? onPersist,
  }) => RoomScriptHost(
    script: FamilyHouseScript(roomId: roomId, pack: v3Pack),
    pack: v3Pack,
    lineDeck: TownA1LineDeck(rng: FakeRng(0)),
    worldFlags: worldFlags,
    onLines: lines.addAll,
    onPersist: onPersist ?? (_) {},
    progress: progress,
    clock: clock,
  );

  String keyOf(String itemId) => v3Pack.items[itemId]!.progressKey;

  group('3. Wrong-tap SRS retry, pair-cancel rules, and patio ball swap', () {
    test('wrong-tap on CHECK keeps word on 10-min SRS retry (never 7-day park) and plays natural redirect', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      final lines = <RoomLine>[];
      progress.markMet(keyOf('item_window'));
      final initState = FamilyHouseState()
        ..quest = 7
        ..step = FamilyHouseStep.q7CheckVentana
        ..porchDoor = 'closed'
        ..porchShutters = 'closed';
      final save = HouseLoopSave(questNumber: 7)
        ..scriptState.addAll(initState.toJson());
      final host = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
      );
      addTearDown(host.dispose);
      host.enter();
      lines.clear();

      expect(host.tapProp('door_to_living'), isFalse);
      expect(lines, isNotEmpty);
      expect(lines.first.lineKey, 'q07_7_5_if_taps_the_door');
      expect(
        (lines.first.text ?? '').split(RegExp(r'\s+')).length,
        greaterThan(1),
      );

      final rec = progress.word(keyOf('item_window'))!;
      expect(rec.ear.due, clock.nowMs() + _StrictV3ProgressStore.tenMinMs);
      expect(rec.ear.aparcada, 0);
      expect(rec.mouth.n, 0);

      expect(host.tapProp('porch_shutters'), isTrue);
    });

    test('pair cancel rules: Q12 si->no, Q12 grande->pequena, and Q14.2 timeout->silla+se sienta', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      final lines = <RoomLine>[];
      for (final w in [
        'adv_yes',
        'adv_no',
        'adj_big',
        'adj_small',
        'item_chair',
        'verb_sit_down',
      ]) {
        progress.markMet(keyOf(w));
      }

      final q12State = FamilyHouseState()
        ..quest = 12
        ..step = FamilyHouseStep.q12CheckSi
        ..setHeld(itemId: 'item_water', propId: 'porch_water_glass_full');
      final q12Save = HouseLoopSave(questNumber: 12)
        ..scriptState.addAll(q12State.toJson());
      final h12 = makeDirectHost(
        roomId: FamilyHouseBeats.patioRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: {HouseLoopSave.worldFlagKey: q12Save.toJson()},
      );
      addTearDown(h12.dispose);
      h12.enter();

      h12.checkTimeout();
      expect(progress.word(keyOf('adv_yes'))!.ear.fallos, 1);
      expect(h12.pickQuietBubble('adv_yes'), isTrue);
      expect(h12.tapProp('patio_flowers'), isTrue); // 12.5 -> 12.6

      expect(h12.pickQuietBubble('adv_no'), isTrue);
      expect(progress.word(keyOf('adv_no'))!.ear.bien, 0);

      h12.checkTimeout();
      expect(progress.word(keyOf('adj_big'))!.ear.fallos, 1);
      expect(h12.tapProp('patio_ball_big'), isTrue);
      expect(h12.tapProp('patio_ball_small'), isTrue); // 12.8
      expect(progress.word(keyOf('adj_small'))!.ear.bien, 0);

      final q14State = FamilyHouseState()
        ..quest = 14
        ..step = FamilyHouseStep.q14NeedTired
        ..porchDoor = 'open'
        ..porchUmbrella = 'on_chair'
        ..porchChairEmptyGlass = 'on_chair';
      final q14Save = HouseLoopSave(questNumber: 14)
        ..scriptState.addAll(q14State.toJson());
      final h14 = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: {HouseLoopSave.worldFlagKey: q14Save.toJson()},
      );
      addTearDown(h14.dispose);
      h14.enter();
      h14.checkTimeout();
      expect(
        h14.houseSave.provenNeeds,
        isNot(contains(HouseNeedFlag.tired.key)),
      );
      expect(h14.tapChair('porch_chair_kid'), isTrue); // 14.2 -> 14.3
      expect(h14.tapProp('door_to_living'), isTrue); // 14.3 -> 14.4
      expect(h14.tapProp('ta_fh_front_house'), isTrue); // 14.4 -> 14.5
      expect(h14.tapProp('porch_juice_glass_full'), isTrue);
      expect(h14.tapNpc('abuela'), isTrue); // 14.5 -> 14.6
      expect(h14.tapChair('porch_chair_kid'), isTrue); // 14.6
      expect(h14.tapProp('porch_chair_empty_glass'), isTrue);
      expect(h14.tapProp('porch_side_table'), isTrue); // 14.7 -> 14.8
      expect(h14.tapChair('porch_chair_kid'), isTrue); // 14.8
      expect(progress.word(keyOf('item_chair'))!.ear.bien, 0);
      expect(progress.word(keyOf('verb_sit_down'))!.ear.bien, 0);
    });

    test('patio ball swap flips prompt order after Quest 12 finishes', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      final lines = <RoomLine>[];
      final swappedState = FamilyHouseState()
        ..quest = 12
        ..step = FamilyHouseStep.q12CheckBall1
        ..q12SwapSmallFirst = true;
      final save = HouseLoopSave(questNumber: 12)
        ..scriptState.addAll(swappedState.toJson());
      final host = makeDirectHost(
        roomId: FamilyHouseBeats.patioRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
      );
      addTearDown(host.dispose);
      host.enter();

      expect(host.tapProp('patio_ball_big'), isFalse);
      expect(lines.last.lineKey, 'q12_12_8_if_taps_the_big_ball');
      expect(host.tapProp('patio_ball_small'), isTrue);
      expect(host.tapProp('patio_ball_big'), isTrue);
    });
  });

  group('4. Mic listening check-timeout suspension & quest stepsDone', () {
    testWidgets(
      'suspends 5s speech-check timeout while mic is listening and passes once recognition finishes',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clock = FakeClock(1000000);
        final progress = _StrictV3ProgressStore(clock: clock);
        final wellKey = v3Pack.items['adv_well']!.progressKey;
        final howAreYouKey = v3Pack.items['phrase_how_are_you']!.progressKey;
        progress.markMet(wellKey);
        progress.markMet(howAreYouKey);

        final q4State = FamilyHouseState()
          ..quest = 4
          ..step = FamilyHouseStep.q4CheckBien
          ..porchDoor = 'open'
          ..abuelaAt = 'inside';
        final q4Save = HouseLoopSave(questNumber: 4)
          ..scriptState.addAll(q4State.toJson());
        final store = FakeKeyValueStore();
        await store.write(
          TownSaveStore.saveKey,
          jsonEncode(
            TownSave(
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
              currentBuildingId: 'family_house',
              currentRoomId: 'family_house_front',
              money: 25,
              slumpLevel: 0,
              appearance: CreatorCatalog.defaultKidAppearance,
              worldFlags: {HouseLoopSave.worldFlagKey: q4Save.toJson()},
              normalDailyNeedTarget: 3,
              lastRealDayUtc: '2026-12-09',
            ).toJson(),
          ),
        );

        final clips = ControlledClipPlayer();
        final speech = _HoldableSpeechListener();
        final engine = _makeHouseEngine(roomId: 'family_house_front');
        final base = fakeServices(
          clips: clips,
          speech: speech,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );
        final services = Services(
          progress: progress,
          course: base.course,
          clips: clips,
          speech: speech,
          call: base.call,
          nav: base.nav,
          clock: clock,
          rng: base.rng,
          haptics: base.haptics,
          info: base.info,
          pictures: base.pictures,
          storage: (space) =>
              space == TownSaveStore.storageSpace ? store : base.storage(space),
          reduceMotion: true,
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
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        for (var i = 0; i < 6; i++) {
          clips.finishAll();
          await tester.runAsync(() => settle(4));
          await tester.pump(const Duration(milliseconds: 250));
        }

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          state.parts.session.roomHost!.script.speechPrompt?.id,
          FamilyHouseStep.q4CheckBien.name,
        );
        expect(state.parts.session.roomHost!.script.isCheckStepActive, isTrue);

        // Advance to t = 4s after audio settles (1.5s flush + 2.5s wait),
        // before the 5s check deadline, then tap the mic.
        await tester.pump(const Duration(milliseconds: 2500));
        expect(progress.answerLog, isEmpty);

        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        await tester.pump();
        expect(speech.activeTurn, isNotNull);
        expect(state.parts.session.micState, NocheMicState.listening);

        // Hold recognition open past the 5s deadline (t = 7s total).
        await tester.pump(const Duration(seconds: 3));
        expect(
          progress.answerLog,
          isEmpty,
          reason: 'Check timeout must stay suspended while mic is listening',
        );
        expect(
          state.parts.session.roomHost!.script.speechPrompt?.id,
          FamilyHouseStep.q4CheckBien.name,
        );

        // Complete recognition with the valid spoken answer after the deadline.
        speech.activeTurn!.complete(
          SpeechResult(alternatives: const ['bien'], confidence: 0.95),
        );
        await tester.pump();
        await tester.runAsync(() => settle(6));
        await tester.pump();

        expect(progress.word(wellKey)!.ear.etapa, greaterThanOrEqualTo(2));
        expect(progress.word(wellKey)!.mouth.bien, greaterThan(0));
        expect(state.parts.session.roomHost!.script.speechPrompt, isNull);
        expect(
          progress.answerLog.where((e) => !e.ok),
          isEmpty,
          reason: 'No timeout failure should be recorded',
        );
      },
    );

    test(
      'quest stepsDone tracks intermediate progress across multi-step quests',
      () {
        final clock = FakeClock(100000);
        final progress = _StrictV3ProgressStore(clock: clock);

        RoomScriptHost makeHost(FamilyHouseState init, String roomId) {
          final save = HouseLoopSave(questNumber: init.quest)
            ..scriptState.addAll(init.toJson());
          return RoomScriptHost(
            script: FamilyHouseScript(roomId: roomId, pack: v3Pack),
            pack: v3Pack,
            lineDeck: TownA1LineDeck(rng: FakeRng(0)),
            worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
            onLines: (_) {},
            onPersist: (_) {},
            progress: progress,
            clock: clock,
          )..enter();
        }

        // Quest 0: 0.2 -> 0.4 -> done
        final h0 = makeHost(
          FamilyHouseState()
            ..quest = 0
            ..step = FamilyHouseStep.q0SayMami,
          FamilyHouseBeats.frontRoomId,
        );
        addTearDown(h0.dispose);
        expect(h0.script.quests.last.stepsDone, 0);
        expect(h0.script.quests.last.stepsTotal, 2);
        expect(
          h0.submitSpeechReply(transcript: 'Mami', recognized: true),
          isTrue,
        );
        expect(h0.script.quests.last.stepsDone, 1);
        expect(h0.script.quests.last.isDone, isFalse);
        expect(
          h0.submitSpeechReply(transcript: 'hola', recognized: true),
          isTrue,
        );
        expect(h0.script.quests.first.isDone, isTrue);
        expect(h0.script.quests.first.stepsDone, 2);

        // Quest 1: 1.1 -> 1.3 -> 1.5 -> 1.7
        final h1 = makeHost(
          FamilyHouseState()
            ..quest = 1
            ..step = FamilyHouseStep.q1TapDoor,
          FamilyHouseBeats.frontRoomId,
        );
        addTearDown(h1.dispose);
        expect(h1.script.quests.last.stepsDone, 0);
        expect(h1.tapProp('door_to_living'), isTrue);
        expect(h1.script.quests.last.stepsDone, 1);
        expect(h1.tapProp('porch_shutters'), isTrue);
        expect(h1.script.quests.last.stepsDone, 2);
        expect(
          h1.submitSpeechReply(transcript: 'hola', recognized: true),
          isTrue,
        );
        expect(h1.script.quests.last.stepsDone, 3);
        expect(h1.script.quests.last.stepsTotal, 4);

        // Quest 3: 3.1 -> 3.3 -> 3.6 -> 3.7 -> 3.8
        final h3 = makeHost(
          FamilyHouseState()
            ..quest = 3
            ..step = FamilyHouseStep.q3PickWater1
            ..porchDoor = 'open',
          FamilyHouseBeats.frontRoomId,
        );
        addTearDown(h3.dispose);
        expect(h3.script.quests.last.stepsDone, 0);
        expect(h3.tapProp('porch_water_glass_full'), isTrue);
        expect(h3.script.quests.last.stepsDone, 1);
        expect(h3.tapNpc('abuela'), isTrue);
        expect(h3.script.quests.last.stepsDone, 2);
        expect(
          h3.submitSpeechReply(transcript: 'de nada', recognized: true),
          isTrue,
        );
        expect(h3.script.quests.last.stepsDone, 3);
        expect(h3.tapProp('porch_water_glass_full'), isTrue);
        expect(h3.script.quests.last.stepsDone, 4);
        expect(h3.tapNpc('abuela'), isTrue);
        expect(h3.script.quests.last.stepsDone, 5);
        expect(h3.script.quests.last.stepsTotal, 6);

        // Quest 9: 9.3 -> 9.5 -> 9.6 -> 9.7 -> 9.8 -> 9.9 -> 9.11
        final h9 = makeHost(
          FamilyHouseState()
            ..quest = 9
            ..step = FamilyHouseStep.q9CheckAbuela,
          FamilyHouseBeats.kitchenRoomId,
        );
        addTearDown(h9.dispose);
        expect(h9.script.quests.last.stepsDone, 1);
        expect(h9.tapNpc('abuela'), isTrue);
        expect(h9.script.quests.last.stepsDone, 2);
        expect(
          h9.submitSpeechReply(transcript: 'sí', recognized: true),
          isTrue,
        );
        expect(h9.script.quests.last.stepsDone, 3);
        expect(
          h9.submitSpeechReply(transcript: 'por favor', recognized: true),
          isTrue,
        );
        expect(h9.script.quests.last.stepsDone, 4);
        expect(h9.tapProp('kitchen_guineo'), isTrue);
        expect(h9.script.quests.last.stepsDone, 5);
        expect(
          h9.submitSpeechReply(transcript: 'gracias', recognized: true),
          isTrue,
        );
        expect(h9.script.quests.last.stepsDone, 6);
        expect(h9.tapSelf(), isTrue);
        expect(h9.script.quests.last.stepsDone, 7);
        expect(h9.script.quests.last.stepsTotal, 8);

        // Quest 14: 14.2 -> 14.3 -> 14.4 -> 14.5 -> 14.6 -> 14.7 -> 14.8
        final h14 = makeHost(
          FamilyHouseState()
            ..quest = 14
            ..step = FamilyHouseStep.q14NeedTired
            ..porchDoor = 'open'
            ..porchUmbrella = 'on_chair'
            ..porchChairEmptyGlass = 'on_chair',
          FamilyHouseBeats.frontRoomId,
        );
        addTearDown(h14.dispose);
        expect(h14.script.quests.last.stepsDone, 1);
        expect(h14.tapChair('porch_chair_kid'), isTrue);
        expect(h14.script.quests.last.stepsDone, 2);
        expect(h14.tapProp('door_to_living'), isTrue);
        expect(h14.script.quests.last.stepsDone, 3);
        expect(h14.tapProp('ta_fh_front_house'), isTrue);
        expect(h14.script.quests.last.stepsDone, 4);
        expect(h14.tapProp('porch_juice_glass_full'), isTrue);
        expect(h14.tapNpc('abuela'), isTrue);
        expect(h14.script.quests.last.stepsDone, 5);
        expect(h14.tapChair('porch_chair_kid'), isTrue);
        expect(h14.script.quests.last.stepsDone, 6);
        expect(h14.tapProp('porch_chair_empty_glass'), isTrue);
        expect(h14.script.quests.last.stepsDone, 7);
        expect(h14.tapProp('porch_side_table'), isTrue);
        expect(h14.script.quests.last.stepsDone, 8);
        expect(h14.script.quests.last.stepsTotal, 9);
      },
    );
  });

  group('5. Review polish regressions', () {
    RoomScriptHost hostAt(
      FamilyHouseState init,
      String roomId,
      _StrictV3ProgressStore progress,
      FakeClock clock,
      List<RoomLine> lines, {
      void Function(Map<String, Object?>)? onPersist,
    }) {
      final save = HouseLoopSave(questNumber: init.quest)
        ..scriptState.addAll(init.toJson());
      return makeDirectHost(
        roomId: roomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
        onPersist: onPersist,
      )..enter();
    }

    test('Q11.1 5s timeout plays help line, glows+points glass then table, and leaves messyThing unproven', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      final lines = <RoomLine>[];
      final host = hostAt(
        FamilyHouseState()
          ..quest = 11
          ..step = FamilyHouseStep.q11NeedMessy
          ..livingEmptyGlass = 'on_sofa',
        FamilyHouseBeats.livingRoomId,
        progress,
        clock,
        lines,
      );
      addTearDown(host.dispose);

      expect(host.script.checkTimeout, TownMotion.inRoomCheckDelay);
      expect(host.script.highlightTargetId, isNull);
      expect(host.script.npcs['papa']!.pose, 'idle');

      host.checkTimeout();
      expect(lines.last.lineKey, 'q11_11_1_if_nothing_for_5_s');
      expect(host.script.highlightTargetId, 'ta_fh_living_empty_glass');
      expect(host.script.npcs['papa']!.pose, 'pointing');
      expect(
        host.script.npcs['papa']!.pointTargetId,
        'ta_fh_living_empty_glass',
      );
      expect(host.script.checkTimeout, isNull);

      expect(host.tapProp('living_empty_glass'), isTrue);
      expect(host.script.highlightTargetId, 'ta_fh_living_table');
      expect(host.script.npcs['papa']!.pose, 'pointing');
      expect(host.script.npcs['papa']!.pointTargetId, 'ta_fh_living_table');

      expect(host.tapProp('ta_fh_living_table'), isTrue);
      expect(
        host.houseSave.provenNeeds,
        isNot(contains(HouseNeedFlag.messyThing.key)),
      );
    });

    test('Q8.3 window tap misses item_door and cancels verb_knock so helped door tap does not pass verb_knock', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      progress.markMet(keyOf('item_door'));
      progress.markMet(keyOf('verb_knock'));
      final lines = <RoomLine>[];
      final host = hostAt(
        FamilyHouseState()
          ..quest = 8
          ..step = FamilyHouseStep.q8CheckPuertaToca,
        FamilyHouseBeats.frontRoomId,
        progress,
        clock,
        lines,
      );
      addTearDown(host.dispose);

      expect(host.tapProp('porch_shutters'), isFalse);
      expect(lines.last.lineKey, 'q08_8_3_if_taps_the_window');
      expect(progress.word(keyOf('item_door'))!.ear.fallos, 1);

      expect(host.tapProp('door_to_living'), isTrue);
      expect(progress.word(keyOf('verb_knock'))!.ear.bien, 0);
      expect(progress.word(keyOf('verb_knock'))!.ear.fallos, 0);
    });

    test('girl learner quest titles for Quests 0, 2, and 14 resolve to mamá form without papá', () {
      final allCards = FamilyHouseBeats.buildQuests(
        quest: FamilyHouseBeats.questDefs.length - 1,
        stepIndex: 0,
        completedQuests: const {},
      );
      final girlCards = TownQuestCardItem.fromCards(
        allCards,
        v3Pack,
        learnerSex: CharacterSex.female,
      );
      final byId = {for (final c in girlCards) c.id: c.sentence};
      for (final id in const [
        'quest_house_00',
        'quest_house_02',
        'quest_house_14',
      ]) {
        final text = byId[id]!.toLowerCase();
        expect(text, contains('mamá'), reason: '$id -> $text');
        expect(text, isNot(contains('papá')), reason: '$id -> $text');
      }
    });

    testWidgets(
      'pickScriptBubble cancels in-flight mic recognition so delayed q9SaySi transcript does not fail q9CheckPorFavor',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clock = FakeClock(1000000);
        final progress = _StrictV3ProgressStore(clock: clock);
        final pleaseKey = keyOf('phrase_please');
        progress.markMet(pleaseKey);

        final q9State = FamilyHouseState()
          ..quest = 9
          ..step = FamilyHouseStep.q9SaySi
          ..bubblesForced = true;
        final q9Save = HouseLoopSave(questNumber: 9)
          ..scriptState.addAll(q9State.toJson());
        final store = FakeKeyValueStore();
        await store.write(
          TownSaveStore.saveKey,
          jsonEncode(
            TownSave(
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
              currentBuildingId: 'family_house',
              currentRoomId: FamilyHouseBeats.kitchenRoomId,
              money: 25,
              slumpLevel: 0,
              appearance: CreatorCatalog.defaultKidAppearance,
              worldFlags: {HouseLoopSave.worldFlagKey: q9Save.toJson()},
              normalDailyNeedTarget: 3,
              lastRealDayUtc: '2026-12-09',
            ).toJson(),
          ),
        );

        final clips = ControlledClipPlayer();
        final speech = _HoldableSpeechListener();
        final engine = _makeHouseEngine(roomId: FamilyHouseBeats.kitchenRoomId);
        final base = fakeServices(
          clips: clips,
          speech: speech,
          progress: progress,
          clock: clock,
          reduceMotion: true,
        );
        final services = Services(
          progress: progress,
          course: base.course,
          clips: clips,
          speech: speech,
          call: base.call,
          nav: base.nav,
          clock: clock,
          rng: base.rng,
          haptics: base.haptics,
          info: base.info,
          pictures: base.pictures,
          storage: (space) =>
              space == TownSaveStore.storageSpace ? store : base.storage(space),
          reduceMotion: true,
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
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          state.parts.session.roomHost!.script.speechPrompt?.id,
          FamilyHouseStep.q9SaySi.name,
        );

        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        await tester.pump();
        final staleTurn = speech.activeTurn!;
        expect(state.parts.session.micState, NocheMicState.listening);

        await tester.tap(
          find.byKey(TownRoomKeys.scriptSpeechBubbleKey('adv_yes')),
        );
        await tester.pump();
        expect(
          state.parts.session.roomHost!.script.speechPrompt?.id,
          FamilyHouseStep.q9CheckPorFavor.name,
        );
        expect(state.parts.session.micState, NocheMicState.ready);

        // Even if the cancelled turn later resolves with the old transcript,
        // it must be ignored and must not grade q9CheckPorFavor as missed.
        staleTurn.complete(
          SpeechResult(alternatives: const ['sí'], confidence: 0.95),
        );
        await tester.pump();
        await tester.runAsync(() => settle(4));
        await tester.pump();

        expect(progress.answerLog, isEmpty);
        expect(
          state.parts.session.roomHost!.script.speechPrompt?.id,
          FamilyHouseStep.q9CheckPorFavor.name,
        );
        expect(state.parts.session.micState, NocheMicState.ready);

        // Confirm idle check timer resumed cleanly for q9CheckPorFavor (10s).
        for (var i = 0; i < 4; i++) {
          clips.finishAll();
          await tester.runAsync(() => settle(2));
          await tester.pump(const Duration(milliseconds: 250));
        }
        await tester.pump(
          TownMotion.inRoomCheckDelay + const Duration(seconds: 1),
        );
        await tester.pump();
        expect(progress.word(pleaseKey)!.ear.fallos, 1);
      },
    );

    test('silence timeout at Q8.5, Q9.3, Q12.7, Q14.3, Q14.6, Q14.7 replays calm prompts and Q14.6 planter tap does not say table', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      for (final w in [
        'verb_open',
        'item_grandmother',
        'adj_big',
        'verb_close',
        'item_chair',
        'item_drinking_glass',
        'phrase_youre_welcome',
        'phrase_hello',
      ]) {
        progress.markMet(keyOf(w));
      }

      final cases =
          <(FamilyHouseState state, String roomId, String expectedKey)>[
            (
              FamilyHouseState()
                ..quest = 8
                ..step = FamilyHouseStep.q8CheckAbre
                ..porchShutters = 'open',
              FamilyHouseBeats.frontRoomId,
              'q08_8_5_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 9
                ..step = FamilyHouseStep.q9CheckAbuela,
              FamilyHouseBeats.kitchenRoomId,
              'q09_9_3_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 12
                ..step = FamilyHouseStep.q12CheckBall1,
              FamilyHouseBeats.patioRoomId,
              'q12_12_7_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 14
                ..step = FamilyHouseStep.q14CheckCierra
                ..porchDoor = 'open',
              FamilyHouseBeats.frontRoomId,
              'q14_14_3_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 14
                ..step = FamilyHouseStep.q14CheckSilla
                ..porchDoor = 'closed'
                ..porchShutters = 'open'
                ..abuelaAt = 'at_window',
              FamilyHouseBeats.frontRoomId,
              'q14_14_6_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 14
                ..step = FamilyHouseStep.q14CheckVaso
                ..porchDoor = 'closed'
                ..porchChairEmptyGlass = 'on_chair',
              FamilyHouseBeats.frontRoomId,
              'q14_14_7_u1',
            ),
            (
              FamilyHouseState()
                ..quest = 10
                ..step = FamilyHouseStep.q10SayDeNadaFinal,
              FamilyHouseBeats.livingRoomId,
              'q10_10_4_if_silent_5_s',
            ),
            (
              FamilyHouseState()
                ..quest = 12
                ..step = FamilyHouseStep.q12SayHolaSofia,
              FamilyHouseBeats.patioRoomId,
              'q01_1_5_if_silent_5_s',
            ),
          ];

      for (final c in cases) {
        final lines = <RoomLine>[];
        final host = hostAt(c.$1, c.$2, progress, clock, lines);
        expect(
          host.script.checkTimeout,
          TownMotion.inRoomCheckDelay,
          reason:
              'Missing ${TownMotion.inRoomCheckDelay} timeout for ${c.$1.step}',
        );
        host.checkTimeout();
        expect(
          lines.last.lineKey,
          c.$3,
          reason: 'Wrong timeout line for ${c.$1.step}',
        );
        host.dispose();
      }

      // Q14.6 planter tap replays q14_14_6_u1; unrelated prop is silent; table plays table line.
      final q14Lines = <RoomLine>[];
      final hSilla = hostAt(
        FamilyHouseState()
          ..quest = 14
          ..step = FamilyHouseStep.q14CheckSilla
          ..porchDoor = 'closed',
        FamilyHouseBeats.frontRoomId,
        progress,
        clock,
        q14Lines,
      );
      addTearDown(hSilla.dispose);

      expect(hSilla.tapProp('plant_big_planter'), isFalse);
      expect(q14Lines.last.lineKey, 'q14_14_6_u1');
      q14Lines.clear();

      expect(hSilla.tapProp('porch_umbrella'), isFalse);
      expect(q14Lines, isEmpty);

      expect(hSilla.tapProp('porch_side_table'), isFalse);
      expect(q14Lines.last.lineKey, 'q14_14_6_if_taps_the_table');
    });

    test('rebuilding RoomScriptHost after Q14.2 timeout keeps item_chair and verb_sit_down ungraded at Q14.6 and Q14.8', () {
      final clock = FakeClock(100000);
      final progress = _StrictV3ProgressStore(clock: clock);
      progress.markMet(keyOf('item_chair'));
      progress.markMet(keyOf('verb_sit_down'));

      final lines = <RoomLine>[];
      Map<String, Object?> persisted = {
        HouseLoopSave.worldFlagKey:
            (HouseLoopSave(questNumber: 14)
                  ..scriptState.addAll(
                    (FamilyHouseState()
                          ..quest = 14
                          ..step = FamilyHouseStep.q14NeedTired
                          ..porchDoor = 'open'
                          ..porchUmbrella = 'on_chair'
                          ..porchChairEmptyGlass = 'on_chair')
                        .toJson(),
                  ))
                .toJson(),
      };

      final h1 = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: persisted,
        onPersist: (flags) => persisted = Map<String, Object?>.from(flags),
      )..enter();
      h1.checkTimeout();
      h1.dispose();

      final h2 = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        progress: progress,
        clock: clock,
        lines: lines,
        worldFlags: persisted,
      )..enter();
      addTearDown(h2.dispose);

      expect(h2.wordPhase('item_chair'), isNot(WordPhase.check));
      expect(h2.wordPhase('verb_sit_down'), isNot(WordPhase.check));

      expect(h2.tapChair('porch_chair_kid'), isTrue); // 14.2 -> 14.3
      expect(h2.tapProp('door_to_living'), isTrue); // 14.3 -> 14.4
      expect(h2.tapProp('ta_fh_front_house'), isTrue); // 14.4 -> 14.5
      expect(h2.tapProp('porch_juice_glass_full'), isTrue);
      expect(h2.tapNpc('abuela'), isTrue); // 14.5 -> 14.6
      expect(h2.tapChair('porch_chair_kid'), isTrue); // 14.6
      expect(h2.tapProp('porch_chair_empty_glass'), isTrue);
      expect(h2.tapProp('porch_side_table'), isTrue); // 14.7 -> 14.8
      expect(h2.tapChair('porch_chair_kid'), isTrue); // 14.8

      expect(progress.word(keyOf('item_chair'))!.ear.bien, 0);
      expect(progress.word(keyOf('item_chair'))!.ear.fallos, 0);
      expect(progress.word(keyOf('verb_sit_down'))!.ear.bien, 0);
      expect(progress.word(keyOf('verb_sit_down'))!.ear.fallos, 0);
    });
  });
}

final class _HoldableSpeechListener implements SpeechListener {
  _HoldableSpeechTurn? activeTurn;

  @override
  Future<bool> available() async => true;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final turn = _HoldableSpeechTurn();
    activeTurn = turn;
    return turn;
  }
}

final class _HoldableSpeechTurn implements SpeechTurn {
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

extension on RoomScriptHost {
  void onSayLine(String lineKey, String speakerId) {
    say(lineKey, speakerId: speakerId);
    idle();
  }
}
