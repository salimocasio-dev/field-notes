import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_room_runtime.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

class _FlakyKeyValueStore extends FakeKeyValueStore {
  bool failNextWrite = false;

  @override
  Future<void> write(String key, String value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('disk full');
    }
    await super.write(key, value);
  }
}

class _LevelFakeProgressStore extends FakeProgressStore
    implements LevelProgressStore {
  _LevelFakeProgressStore();

  String _cefrLevel = 'A1';
  bool _a1Done = false;
  int markA1DoneCalls = 0;
  VoidCallback? onMarkA1Done;

  @override
  String get cefrLevel => _cefrLevel;

  @override
  bool get a1Done => _a1Done;

  @override
  void markA1Done() {
    markA1DoneCalls++;
    if (!_a1Done) {
      _a1Done = true;
      if (_cefrLevel == 'A1') {
        _cefrLevel = 'A2';
      }
    }
    onMarkA1Done?.call();
  }
}

class _LemmaTrackingProgressStore extends FakeProgressStore
    implements TownProgressStore {
  _LemmaTrackingProgressStore({super.clock});

  final Set<String> metWords = <String>{};
  final Set<String> recheckWords = <String>{};

  @override
  bool isMet(String w) => metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheckWords.contains(w);

  @override
  void markMet(String w) {
    metWords.add(w);
    recheckWords.add(w);
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 2,
    int maxDays = 10,
  }) {}

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final res = super.answer(w, skill, ok: ok, ms: ms, intro: intro);
    if (ok) {
      metWords.add(w);
      recheckWords.remove(w);
      final rec = word(w);
      if (rec != null) {
        final futureDue = clock.nowMs() + 86400000;
        final updatedEar = skill == Skill.ear
            ? SkillRecord(
                etapa: rec.ear.etapa < 3 ? 3 : rec.ear.etapa,
                n: rec.ear.n,
                bien: rec.ear.bien,
                paso: rec.ear.paso,
                due: futureDue,
                ultima: rec.ear.ultima,
              )
            : rec.ear;
        final updatedMouth = skill == Skill.mouth
            ? SkillRecord(
                etapa: rec.mouth.etapa < 2 ? 2 : rec.mouth.etapa,
                n: rec.mouth.n,
                bien: rec.mouth.bien,
                paso: rec.mouth.paso,
                due: futureDue,
                ultima: rec.mouth.ultima,
              )
            : rec.mouth;
        put(
          WordRecord(
            w: rec.w,
            primera: rec.primera,
            oida: rec.oida,
            ear: updatedEar,
            mouth: updatedMouth,
            read: rec.read,
          ),
        );
      }
    }
    return res;
  }
}

FakeTownPack _makeUnifiedA1Pack({
  Language? language,
  String companionId = 'mama',
  String companionName = 'Mamá',
  String companionRole = 'mother',
  Set<String> companionTags = const {'a1_companion', 'family'},
  bool includeCompanion = true,
  bool includeCompanionSpot = true,
  List<TownDialogueRule>? extraRules,
}) {
  final layout = TownLayout(
    nodes: const [
      TownNode(id: 'node_family', x: 60, y: 140),
      TownNode(id: 'node_park', x: 160, y: 140),
      TownNode(id: 'node_grocery', x: 260, y: 140),
      TownNode(id: 'node_home', x: 60, y: 240),
      TownNode(id: 'node_bank', x: 260, y: 240),
    ],
    streets: [
      TownStreet(
        id: 'st_1',
        fromNodeId: 'node_family',
        toNodeId: 'node_park',
        waypoints: const [(x: 110.0, y: 140.0)],
      ),
      TownStreet(
        id: 'st_2',
        fromNodeId: 'node_park',
        toNodeId: 'node_grocery',
        waypoints: const [(x: 210.0, y: 140.0)],
      ),
      TownStreet(
        id: 'st_3',
        fromNodeId: 'node_family',
        toNodeId: 'node_home',
        waypoints: const [(x: 60.0, y: 190.0)],
      ),
      TownStreet(
        id: 'st_4',
        fromNodeId: 'node_grocery',
        toNodeId: 'node_bank',
        waypoints: const [(x: 260.0, y: 190.0)],
      ),
    ],
    buildings: [
      TownBuilding(
        id: 'family_house',
        nodeId: 'node_family',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'family_room',
        primaryArea: NeedArea.tired,
      ),
      TownBuilding(
        id: 'town_park',
        nodeId: 'node_park',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'park_exterior',
        primaryArea: NeedArea.lonely,
      ),
      TownBuilding(
        id: 'grocery_store',
        nodeId: 'node_grocery',
        lockedUntilLevel: CefrLevel.a1,
        entryRoomId: 'grocery_interior',
        primaryArea: NeedArea.hungry,
      ),
      TownBuilding(
        id: 'home',
        nodeId: 'node_home',
        lockedUntilLevel: CefrLevel.a2,
        entryRoomId: 'adult_home_room',
        primaryArea: NeedArea.tired,
      ),
      TownBuilding(
        id: 'bank',
        nodeId: 'node_bank',
        lockedUntilLevel: CefrLevel.a2,
        unlockWords: const ['item_bank'],
        entryRoomId: 'bank_interior',
        primaryArea: NeedArea.bills,
      ),
    ],
  );

  final items = <String, TownItem>{
    'item_bed': TownItem(
      id: 'item_bed',
      lemma: 'cama',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_1',
      area: NeedArea.tired,
      tags: const {'bed'},
      isCore: true,
    ),
    'item_table': TownItem(
      id: 'item_table',
      lemma: 'mesa',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_1',
      area: NeedArea.messyHome,
      tags: const {'table'},
      isCore: true,
    ),
    'item_water': TownItem(
      id: 'item_water',
      lemma: 'agua',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_1',
      area: NeedArea.hungry,
      tags: const {'drink'},
      isCore: true,
    ),
    'item_lamp': TownItem(
      id: 'item_lamp',
      lemma: 'lámpara',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_1',
      tags: const {'lamp'},
      isCore: true,
    ),
    'item_bench': TownItem(
      id: 'item_bench',
      lemma: 'banco',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_2',
      tags: const {'bench'},
      isCore: true,
    ),
    'item_tree': TownItem(
      id: 'item_tree',
      lemma: 'árbol',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_2',
      tags: const {'tree'},
      isCore: true,
    ),
    'item_bread': TownItem(
      id: 'item_bread',
      lemma: 'pan',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      situationId: 'a1_3',
      area: NeedArea.hungry,
      tags: const {'food'},
      isCore: true,
    ),
    'item_bank': TownItem(
      id: 'item_bank',
      lemma: 'cuenta',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      area: NeedArea.bills,
      tags: const {'bills'},
      isCore: true,
    ),
  };

  final familySpots = <String, TownPoint>{
    'spawn': const (x: 108.0, y: 270.0),
    'bed': const (x: 48.0, y: 210.0),
    'table': const (x: 150.0, y: 240.0),
    'door': const (x: 108.0, y: 340.0),
    if (includeCompanionSpot) '${companionId}_spot': const (x: 80.0, y: 270.0),
  };

  final rooms = <String, TownRoomLayout>{
    'family_room': TownRoomLayout(
      id: 'family_room',
      buildingId: 'family_house',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
      spots: familySpots,
      touchAreas: const [
        TownTouchArea(
          id: 'ta_family_table',
          itemId: 'item_table',
          x: 132,
          y: 220,
          w: 44,
          h: 34,
        ),
        TownTouchArea(
          id: 'ta_family_water',
          itemId: 'item_water',
          x: 78,
          y: 220,
          w: 28,
          h: 28,
        ),
        TownTouchArea(
          id: 'ta_family_lamp',
          itemId: 'item_lamp',
          x: 140,
          y: 184,
          w: 24,
          h: 28,
        ),
        TownTouchArea(
          id: 'ta_family_bed',
          itemId: 'item_bed',
          x: 24,
          y: 190,
          w: 50,
          h: 44,
        ),
        TownTouchArea(
          id: 'ta_family_a2_bills',
          itemId: 'item_bank',
          x: 156,
          y: 266,
          w: 24,
          h: 20,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'sign_anchor_family',
          textKey: 'sign_family_house',
          x: 56,
          y: 34,
          w: 104,
          h: 20,
        ),
      ],
      walkablePolygon: const [
        (x: 24.0, y: 210.0),
        (x: 192.0, y: 210.0),
        (x: 192.0, y: 350.0),
        (x: 24.0, y: 350.0),
      ],
    ),
    'park_exterior': TownRoomLayout(
      id: 'park_exterior',
      buildingId: 'town_park',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 310.0),
        'bench': (x: 54.0, y: 228.0),
        'fountain': (x: 108.0, y: 176.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'ta_park_bench',
          itemId: 'item_bench',
          x: 26,
          y: 210,
          w: 52,
          h: 28,
        ),
        TownTouchArea(
          id: 'ta_park_tree',
          itemId: 'item_tree',
          x: 146,
          y: 198,
          w: 40,
          h: 44,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'sign_anchor_park',
          textKey: 'sign_town_park',
          x: 56,
          y: 24,
          w: 104,
          h: 22,
        ),
      ],
      walkablePolygon: const [
        (x: 20.0, y: 200.0),
        (x: 196.0, y: 200.0),
        (x: 196.0, y: 360.0),
        (x: 20.0, y: 360.0),
      ],
    ),
    'grocery_interior': TownRoomLayout(
      id: 'grocery_interior',
      buildingId: 'grocery_store',
      level: CefrLevel.a1,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 310.0),
        'counter': (x: 108.0, y: 210.0),
        'clerk': (x: 108.0, y: 168.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'ta_grocery_bread',
          itemId: 'item_bread',
          x: 42,
          y: 184,
          w: 32,
          h: 24,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'sign_anchor_grocery',
          textKey: 'sign_grocery_store',
          x: 48,
          y: 28,
          w: 120,
          h: 22,
        ),
      ],
      walkablePolygon: const [
        (x: 20.0, y: 220.0),
        (x: 196.0, y: 220.0),
        (x: 196.0, y: 360.0),
        (x: 20.0, y: 360.0),
      ],
    ),
    'adult_home_room': TownRoomLayout(
      id: 'adult_home_room',
      buildingId: 'home',
      level: CefrLevel.a2,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 260.0),
        'bed': (x: 48.0, y: 210.0),
        'table': (x: 150.0, y: 240.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'ta_home_table',
          itemId: 'item_table',
          x: 132,
          y: 220,
          w: 44,
          h: 34,
        ),
        TownTouchArea(
          id: 'ta_home_mirror',
          itemId: 'item_mirror',
          x: 56,
          y: 176,
          w: 32,
          h: 42,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'sign_anchor_home',
          textKey: 'sign_home',
          x: 64,
          y: 36,
          w: 88,
          h: 20,
        ),
      ],
      walkablePolygon: const [
        (x: 24.0, y: 210.0),
        (x: 192.0, y: 210.0),
        (x: 192.0, y: 350.0),
        (x: 24.0, y: 350.0),
      ],
    ),
    'bank_interior': TownRoomLayout(
      id: 'bank_interior',
      buildingId: 'bank',
      level: CefrLevel.a2,
      sizeW: 216,
      sizeH: 384,
      spots: const {
        'spawn': (x: 108.0, y: 310.0),
        'counter': (x: 108.0, y: 210.0),
      },
      touchAreas: const [
        TownTouchArea(
          id: 'ta_bank_bills',
          itemId: 'item_bank',
          x: 92,
          y: 220,
          w: 32,
          h: 24,
        ),
      ],
      signAnchors: const [
        TownSignAnchor(
          id: 'sign_anchor_bank',
          textKey: 'sign_bank',
          x: 64,
          y: 28,
          w: 88,
          h: 22,
        ),
      ],
      walkablePolygon: const [
        (x: 20.0, y: 220.0),
        (x: 196.0, y: 220.0),
        (x: 196.0, y: 360.0),
        (x: 20.0, y: 360.0),
      ],
    ),
  };

  final npcs = <String, TownNpc>{
    if (includeCompanion)
      companionId: TownNpc(
        id: companionId,
        name: companionName,
        role: companionRole,
        level: CefrLevel.a1,
        homeBuildingId: 'family_house',
        appearance: FakeTownPack.defaultClerkAppearance,
        tags: companionTags,
      ),
    'clerk_grocery': TownNpc(
      id: 'clerk_grocery',
      name: 'Don Rafa',
      role: 'clerk',
      level: CefrLevel.a1,
      homeBuildingId: 'grocery_store',
      appearance: FakeTownPack.defaultClerkAppearance,
    ),
  };

  final rules = <TownDialogueRule>[
    TownDialogueRule(
      id: 'warm_poke_safe_1',
      criteria: {'speaker': companionId, 'event': 'warm_poke'},
      template: 'Aquí estoy contigo.',
      clipId: 'clip_warm_1',
    ),
    TownDialogueRule(
      id: 'warm_poke_spoils_mesa',
      criteria: {'speaker': companionId, 'event': 'warm_poke'},
      template: 'Mira la mesa allá.',
      clipId: 'clip_warm_mesa',
    ),
    TownDialogueRule(
      id: 'warm_poke_pet_name_blocked',
      criteria: {'speaker': companionId, 'event': 'warm_poke', 'petName': true},
      template: 'mi amor',
      clipId: 'clip_pet_blocked',
    ),
    TownDialogueRule(
      id: 'listen_prompt_rule',
      criteria: {
        'speaker': companionId,
        'event': 'listen_prompt',
        'skill': 'ear',
      },
      template: '¿Dónde está {item}?',
      clipId: 'clip_listen_prompt',
      dueWordSlot: 'item',
    ),
    TownDialogueRule(
      id: 'speak_prompt_rule',
      criteria: {
        'speaker': companionId,
        'event': 'speak_prompt',
        'skill': 'mouth',
      },
      template: '¿Qué es esto? ({item})',
      clipId: 'clip_speak_prompt',
      dueWordSlot: 'item',
    ),
    TownDialogueRule(
      id: 'grow_up_sendoff_rule',
      criteria: const {'event': 'grow_up_sendoff'},
      template: '¡Ya creciste! Tu casa nueva te espera.',
      clipId: 'clip_sendoff',
    ),
    ...?extraRules,
  ];

  return FakeTownPack(
    language: language ?? Language.spanish,
    layout: layout,
    items: items,
    rooms: rooms,
    npcs: npcs,
    dialogueRules: rules,
    signs: const {
      'sign_family_house': 'Casa familiar',
      'sign_town_park': 'El parque',
      'sign_grocery_store': 'El colmado',
      'sign_home': 'Mi casa',
      'sign_bank': 'El banco',
    },
  );
}

FakeTownEngine _makeA1Engine({
  required FakeTownPack pack,
  CefrLevel learnerLevel = CefrLevel.a1,
  String currentBuildingId = 'family_house',
  String currentRoomId = 'family_room',
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  Map<String, Set<NeedArea>> buildingNeeds = const {},
  Set<String>? unlockedBuildingIds,
  TownActivePrompt? activePrompt,
  bool quietMode = false,
  CharacterAppearance? appearance,
}) {
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: currentBuildingId,
      currentRoomId: currentRoomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: learnerLevel,
      areaNeeds: areaNeeds,
      buildingNeeds: buildingNeeds,
      activePrompt: activePrompt,
      money: 20,
      appearance: appearance ?? CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds:
          unlockedBuildingIds ??
          const {'family_house', 'town_park', 'grocery_store', 'home', 'bank'},
      quietMode: quietMode,
    ),
    onDispatch: (cmd, eng) {
      final s = eng.state;
      switch (cmd) {
        case UpdateAppearance(:final appearance):
          eng.emitSnapshot(copyTownSnapshot(s, appearance: appearance));
          return TownAppearanceUpdatedEvent(appearance: appearance);
        case TravelTo(:final buildingId):
          final b = pack.layout.buildingById(buildingId);
          final nextUnlocked = {...s.unlockedBuildingIds, buildingId};
          eng.emitSnapshot(
            copyTownSnapshot(
              s,
              currentBuildingId: buildingId,
              currentRoomId: b?.entryRoomId,
              clearPrompt: true,
              unlockedBuildingIds: nextUnlocked,
            ),
          );
          return TownTravelledEvent(
            fromBuildingId: s.currentBuildingId,
            toBuildingId: buildingId,
            roomId: b?.entryRoomId ?? '',
          );
        case SubmitQuietBubble(:final optionId):
          return TownQuietReplyEvent(optionId: optionId, text: optionId);
        default:
          return const TownNoOpEvent();
      }
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  group('1. Kid/toddler start -> A2 adult transition', () {
    testWidgets(
      'A1 first entry saves kid stage, then reaching A2 launches Send-Off -> Adult Creator preserving identity and moving to home',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // First entry opens Character Creator on kid outfits (Boy/Girl, body_child).
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.text(TownWording.sexBoy), findsOneWidget);
        expect(find.text(TownWording.sexGirl), findsOneWidget);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_child')),
          findsOneWidget,
        );

        // Customize girl + overalls + glasses and tap Start.
        await tapWidget(tester, find.text(TownWording.sexGirl));
        await tapWidget(
          tester,
          find.byKey(CharacterPartPicker.optionKey('body_kid_overalls')),
        );
        await tapWidget(
          tester,
          find.byKey(CharacterPartPicker.optionKey('acc_glasses_round')),
        );
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        final kidSave = TownSaveStore.read(store);
        expect(kidSave, isNotNull);
        expect(kidSave!.appearance.sex, CharacterSex.female);
        expect(kidSave.appearance.bodyId, 'body_kid_overalls');
        expect(kidSave.appearance.gearIds, contains('acc_glasses_round'));
        expect(
          kidSave.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageKid,
        );
        expect(kidSave.worldFlags[TownSaveStore.movedOutFlag], isFalse);
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);

        // Emit A2 snapshot -> triggers Send-Off step automatically.
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, learnerLevel: CefrLevel.a2),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
        expect(find.text(TownWording.growUpTitle), findsOneWidget);
        expect(find.text('Mamá'), findsOneWidget);

        // Step 2: Advance to Adult Character Creator.
        await tapWidget(tester, find.byKey(TownEntryScreen.growUpContinueKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.text(TownWording.sexFemale), findsOneWidget);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_work_shirt')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_child')),
          findsNothing,
        );

        // Confirm move-out -> UpdateAppearance + TravelTo('home') + adult save.
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        expect(engine.commands.whereType<UpdateAppearance>(), isNotEmpty);
        expect(
          engine.commands.whereType<TravelTo>(),
          contains(const TravelTo('home')),
        );
        expect(engine.state.currentBuildingId, 'home');
        expect(engine.state.unlockedBuildingIds, contains('family_house'));

        final adultSave = TownSaveStore.read(store)!;
        expect(adultSave.appearance.sex, CharacterSex.female);
        expect(adultSave.appearance.bodyId, 'body_work_shirt');
        expect(adultSave.appearance.gearIds, contains('acc_glasses_round'));
        expect(
          adultSave.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageAdult,
        );
        expect(adultSave.worldFlags[TownSaveStore.movedOutFlag], isTrue);

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isA1KidMode, isFalse);
      },
    );

    testWidgets(
      'reaching >= 80% A1 core word mastery without a1Done hides Grow Up pill until progress.markA1Done() triggers Send-Off',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final progress = FakeProgressStore();
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          townStore: store,
          reduceMotion: true,
        );

        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        // Mark 6 of 7 A1 core items met (85.7% >= 80%).
        for (final id in [
          'item_bed',
          'item_table',
          'item_water',
          'item_lamp',
          'item_bench',
          'item_tree',
        ]) {
          progress.answer(
            pack.items[id]!.progressKey,
            Skill.ear,
            ok: true,
            intro: true,
          );
        }

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownRoomKeys.a1GrowUpButtonKey), findsNothing);
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsNothing);

        progress.markA1Done();
        await tester.pump();
        await tester.pump();
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
      },
    );
  });

  group('2. Companion following, kneeling & warm poke reactions', () {
    testWidgets(
      'language-agnostic companion follows in outings, kneels on warm poke/intro, and never spoils active target word',
      (tester) async {
        setPhoneViewport(tester);
        final frenchLang = Language(
          code: 'fr',
          englishName: 'French',
          nativeName: 'Français',
          recognitionLocale: 'fr-FR',
          direction: LanguageDirection.ltr,
          script: 'Latn',
          partnerName: 'Camille',
          callAgentId: 'agent_fr',
          micWords: Language.spanish.micWords,
          tabNames: Language.spanish.tabNames,
        );
        final pack = _makeUnifiedA1Pack(
          language: frenchLang,
          companionId: 'guide_fr',
          companionName: 'Maman',
          companionRole: 'guardian',
          companionTags: const {'companion'},
          includeCompanionSpot: false,
        );
        final progress = FakeProgressStore(language: frenchLang);
        final clips = FakeClipPlayer();

        // Start in outing room (town_park) where companion does not have homeBuildingId.
        final engine = _makeA1Engine(
          pack: pack,
          currentBuildingId: 'town_park',
          currentRoomId: 'park_exterior',
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          clips: clips,
          progress: progress,
          reduceMotion: false,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.isA1KidMode, isTrue);
        expect(state.activeCompanionId, 'guide_fr');
        expect(find.byKey(TownRoomKeys.npcKey('guide_fr')), findsOneWidget);

        final initialCompPos = state.companionPosition!;
        final parkLayout = pack.rooms['park_exterior']!;
        final runtime = TownRoomRuntime(layout: parkLayout);
        expect(runtime.isWalkable(initialCompPos.x, initialCompPos.y), isTrue);

        // Walk kid across room -> companion trails inside walkable polygon.
        await tapScenePixel(tester, 170, 260);
        await tester.pump(const Duration(milliseconds: 700));

        final movedCompPos = state.companionPosition!;
        expect(movedCompPos != initialCompPos, isTrue);
        expect(runtime.isWalkable(movedCompPos.x, movedCompPos.y), isTrue);

        // Compare standing vs kneeling pixel buffers directly.
        final standingSprite = TownRoomArt.composeNpcSprite(
          spritePack: spritePack,
          appearance: FakeTownPack.defaultClerkAppearance,
          frameIndex: 0,
          pose: TownNpcPose.idle,
        );
        final kneelingSprite = TownRoomArt.composeNpcSprite(
          spritePack: spritePack,
          appearance: FakeTownPack.defaultClerkAppearance,
          frameIndex: 0,
          pose: TownNpcPose.kneeling,
          warmReaction: true,
        );
        expect(buffersEqual(standingSprite.px, kneelingSprite.px), isFalse);

        // Warm poke outside graded round -> safe warm line, zero pet names, zero progress writes.
        await tapScenePixel(tester, 0, 0, npc: 'guide_fr');
        expect(state.companionPose, TownNpcPose.kneeling);
        expect(state.isCompanionWarmReactionActive, isTrue);
        expect(state.companionPokeText, isNotNull);
        expect(
          state.companionPokeText!.toLowerCase(),
          isNot(
            anyOf(
              contains('mi amor'),
              contains('nene'),
              contains('nena'),
              contains('cariño'),
            ),
          ),
        );
        expect(clips.played.isNotEmpty || clips.tones.isNotEmpty, isTrue);
        expect(progress.saves, 0);

        // Now open an active graded prompt with target 'item_table' ('mesa')
        // and poke companion -> MUST NOT pick 'Mira la mesa allá.' and keeps prompt open.
        final gradedPrompt = TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'guide_fr',
          text: '¿Dónde está mesa?',
          clipId: 'clip_ask_mesa',
          dueWordId: 'item_table',
          options: const [
            TownPromptOption(
              id: 'item_table',
              label: 'mesa',
              itemId: 'item_table',
            ),
            TownPromptOption(
              id: 'item_water',
              label: 'agua',
              itemId: 'item_water',
            ),
          ],
          allowQuietBubbles: false,
        );
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, activePrompt: gradedPrompt),
        );
        await tester.pump();

        await tapScenePixel(tester, 0, 0, npc: 'guide_fr');
        expect(state.companionPose, TownNpcPose.kneeling);
        expect(state.effectiveActivePrompt, gradedPrompt);
        if (state.companionPokeText != null) {
          expect(
            TownA1Layer.lineSpoilsTargetWord(
              state.companionPokeText!,
              pack.items['item_table']!,
              language: pack.language,
            ),
            isFalse,
          );
        }
        expect(progress.saves, 0);
      },
    );
  });

  group('3. Word-gated A1 unlocks, Minimum due review, Extra intro & Bills suppression', () {
    testWidgets(
      'stage progression gates buildings/A2 items, Extra intro queues re-check, Minimum grades 1 word (ear before mouth), and bills are suppressed',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = _makeA1Engine(
          pack: pack,
          areaNeeds: const {
            NeedArea.hungry: NeedSeverity.low,
            NeedArea.bills: NeedSeverity.high,
          },
          buildingNeeds: const {
            'family_house': {NeedArea.hungry, NeedArea.bills},
            'bank': {NeedArea.bills},
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          clips: clips,
          reduceMotion: true,
        );

        // Map check: initially only family_house is open; town_park, grocery_store, and bank are locked.
        // Also verify bills need is suppressed in A1 kid mode.
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownMapKeys.buildingLockKey('family_house')),
          findsNothing,
        );
        for (final lockedId in const ['town_park', 'grocery_store', 'bank']) {
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsNothing,
          );
          await tester.tap(find.byKey(TownMapKeys.buildingCardKey(lockedId)));
          await tester.pump();
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsOneWidget,
          );
        }
        await tester.pump(NocheMotion.lockHold);

        // Bills need is suppressed on TownMapScreen in a1_kid mode; hungry badge shows instead.
        final familyBadge = tester.widget<TownNeedBadge>(
          find.byKey(TownMapKeys.needBadgeKey('family_house')),
        );
        expect(familyBadge.kind, TownNeedKind.hungry);
        for (final t in tester.widgetList<Text>(find.byType(Text))) {
          expect(RegExp(r'\d').hasMatch(t.data ?? ''), isFalse);
        }

        // Enter family_room in TownRoomScreen.
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.displayedTopNeed, NeedArea.hungry);
        expect(
          roomState.activeVisualFlags,
          isNot(contains(TownVisualFlags.needBills)),
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );
        // Open-room props are NEVER locked inside an open room (Fix 3).
        expect(roomState.lockedTouchAreaIds, isEmpty);

        // Tapping an A2 item inside an open room reacts cleanly with zero locked hint and zero progress writes.
        await tapScenePixel(tester, 168, 276, area: 'ta_family_a2_bills');
        expect(find.byKey(TownRoomKeys.lockedInteractionHintKey), findsNothing);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);
        expect(progress.saves, 0);

        // Zero dead Learn more button wall; tapping Mamá directly advances A1 program.
        expect(find.byKey(TownRoomKeys.a1ExtraIntroButtonKey), findsNothing);
        // With active hungry need and no kitchen doorway in this minimal room,
        // Mamá guides to the in-room hungry item (item_water): Mode 1 -> Mode 2.
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(find.byKey(TownRoomKeys.companionWarmBannerKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.a1ExtraIntroButtonKey), findsNothing);
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_water');
        expect(roomState.companionPose, TownNpcPose.kneeling);

        // Wrong pick -> companion holds correction item with zero buzzer and records miss.
        final waterKey = pack.items['item_water']!.progressKey;
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        expect(roomState.heldCorrectionItemId, 'item_water');
        expect(clips.noises, isEmpty);
        expect(progress.word(waterKey)?.ear.n, 1);
        expect(progress.word(waterKey)?.ear.bien, 0);
        expect(progress.word('item_water'), isNull);

        // Confirmation tap clears correction WITHOUT marking item_water met.
        await tapScenePixel(tester, 0, 0, area: 'ta_family_water');
        expect(progress.word(waterKey)?.ear.bien, 0);
        expect(roomState.effectiveActivePrompt, isNull);

        // Tap item_table twice (Show -> Cheer, 1/4 met) and item_lamp twice
        // (Show -> Cheer, 2/4 met = 50% < 75% and transitions to Ask/Find).
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        expect(
          TownA1Layer.isItemMetInProgress(progress, pack.items['item_table']!),
          isTrue,
        );

        await tapScenePixel(tester, 0, 0, area: 'ta_family_lamp');
        await tapScenePixel(tester, 0, 0, area: 'ta_family_lamp');
        expect(
          TownA1Layer.isItemMetInProgress(progress, pack.items['item_lamp']!),
          isTrue,
        );
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
        await tapWidget(tester, find.byKey(TownRoomKeys.walkAwayButtonKey));

        // Still only 2/4 met (50%), so town_park remains locked.
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );

        // Clean Show -> Cheer on item_water reaches 3/4 (75%) and unlocks town_park.
        await tapScenePixel(tester, 0, 0, area: 'ta_family_water');
        await tapScenePixel(tester, 0, 0, area: 'ta_family_water');
        expect(
          TownA1Layer.isItemMetInProgress(progress, pack.items['item_water']!),
          isTrue,
        );

        // Stage a1_2 (town_park) unlocked automatically at 75%+ while grocery_store & bank stay locked.
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isTrue,
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('grocery_store')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('bank')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );

        // Same-session re-check is queued under Mamá when companion is present
        // (Review pill stays hidden when Mamá is in the room); hungry need
        // prioritizes the hungry re-check item (item_water) first.
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_water');
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
        await tapScenePixel(tester, 0, 0, area: 'ta_family_water');

        // Seed a due mouth word and verify Skill.ear takes priority over Skill.mouth,
        // and Skill.mouth only prompts once openForSpeaking is true.
        final now = services.clock.nowMs();
        progress.put(
          WordRecord(
            w: pack.items['item_table']!.progressKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
            mouth: SkillRecord(etapa: 1, due: now - 5000),
          ),
        );
        final earFirst = TownA1Layer.nextDueReview(
          pack: pack,
          progress: progress,
          nowMs: now,
          learnerLevel: CefrLevel.a1,
          snapshot: engine.state,
          currentRoomId: 'family_room',
        );
        expect(earFirst?.item.id, 'item_table');
        expect(earFirst?.skill, Skill.ear);
      },
    );

    test(
      'Bedroom Review never echoes a Spanish A1 prompt, even in Quiet mode',
      () {
        final pack = TownShotContent.load('es').pack;
        final room = pack.rooms['family_house_bedroom']!;
        for (final item in pack.items.values.where(
          (item) => item.level == CefrLevel.a1,
        )) {
          final prompt = TownA1Layer.buildA1InteractionPrompt(
            pack: pack,
            targetItem: item,
            skill: Skill.ear,
            quietMode: true,
            room: room,
          );
          if (prompt.options.every(
            (opt) => room.touchAreas.any((area) => area.itemId == opt.id),
          )) {
            continue;
          }
          expect(
            prompt.options.map((opt) => opt.label.toLowerCase()),
            isNot(contains(prompt.text.toLowerCase())),
            reason: item.id,
          );
        }
      },
    );

    test('Bedroom Review keeps the clip when the meaning repeats the word', () {
      final pack = TownShotContent.load('es').pack;
      final item = pack.items['adv_no']!;
      expect(item.meaning, item.lemma);
      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: pack,
        targetItem: item,
        skill: Skill.ear,
        quietMode: false,
        room: pack.rooms['family_house_bedroom'],
      );
      expect(prompt.clipId, item.forms['clipId']);
      expect(prompt.text, TownWording.a1ListenQuestion);
      expect(prompt.options.map((opt) => opt.label), contains(item.lemma));
    });

    testWidgets('Bedroom Review never prints the answer among its choices', (
      tester,
    ) async {
      setPhoneViewport(tester);
      final content = await tester.runAsync(
        () async => TownShotContent.load('es'),
      );
      final pack = content!.castPack(
        content.rooms['family_house_bedroom']!,
        [],
      );
      final item = pack.items['adj_big']!;
      final progress = FakeProgressStore();
      final now = progress.clock.nowMs();
      progress.put(
        WordRecord(
          w: item.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );
      final engine = _makeA1Engine(
        pack: pack,
        currentRoomId: 'family_house_bedroom',
      );
      await tester.pumpWidget(
        wrapRoom(
          TownRoomScreen(
            services: makeRoomServices(
              engine: engine,
              pack: pack,
              progress: progress,
              reduceMotion: true,
            ),
            spritePack: spritePack,
            lifeStage: TownSaveStore.lifeStageKid,
          ),
        ),
      );
      await tester.pump();
      await tapWidget(tester, find.byKey(TownRoomKeys.a1DueReviewButtonKey));
      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      final prompt = state.effectiveActivePrompt!;
      expect(prompt.dueWordId, item.id);
      expect(prompt.clipId, item.forms['clipId']);
      expect(prompt.text, item.lemma);
      expect(prompt.options.length, greaterThan(1));
      for (final opt in prompt.options) {
        final pick = find.byKey(TownRoomKeys.listeningOptionKey(opt.id));
        expect(pick, findsOneWidget);
        final label = tester.widget<NochePill>(pick).label;
        expect(label, isNot(prompt.text));
        expect(label, pack.items[opt.id]!.meaning);
      }
      await tapWidget(
        tester,
        find.byKey(TownRoomKeys.listeningOptionKey(item.id)),
      );
      expect(progress.word(item.progressKey)?.ear.bien, 1);
    });

    testWidgets(
      'when no companion is present in room, Review pill IS shown and starts due review',
      (tester) async {
        setPhoneViewport(tester);
        final basePack = _makeUnifiedA1Pack();
        final pack = FakeTownPack(
          language: basePack.language,
          layout: basePack.layout,
          items: basePack.items,
          rooms: basePack.rooms,
          npcs: const {},
          dialogueRules: basePack.dialogueRules,
          signs: basePack.signs,
        );
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final now = clock.nowMs();
        progress.put(
          WordRecord(
            w: pack.items['item_table']!.progressKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );
        final engine = _makeA1Engine(
          pack: pack,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.activeCompanionId, isNull);
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsOneWidget);
        await tapWidget(tester, find.byKey(TownRoomKeys.a1DueReviewButtonKey));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_table');
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
      },
    );
  });

  group('4. Quiet mode strictly blocks reply bubbles at CefrLevel.a1', () {
    testWidgets(
      'at A1 with Quiet mode ON, TownQuietReplyBubbles never renders and SubmitQuietBubble is never dispatched; A2 enables it',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final clips = FakeClipPlayer();
        final prompt = TownActivePrompt(
          kind: TownPromptKind.quietChoice,
          speakerId: 'mama',
          text: '¿Quieres agua?',
          clipId: 'clip_q',
          dueWordId: 'item_water',
          allowQuietBubbles: true,
          options: const [
            TownPromptOption(
              id: 'item_water',
              label: 'Sí, agua.',
              itemId: 'item_water',
            ),
            TownPromptOption(
              id: 'item_table',
              label: 'No, mesa.',
              itemId: 'item_table',
            ),
          ],
        );
        final engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a1,
          activePrompt: prompt,
          quietMode: true,
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          clips: clips,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(clips.muted, isFalse);
        expect(find.byKey(TownRoomKeys.micButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsNothing);
        expect(engine.commands.whereType<SubmitQuietBubble>(), isEmpty);

        // Also test buildA1InteractionPrompt strictly disables allowQuietBubbles.
        final built = TownA1Layer.buildA1InteractionPrompt(
          pack: pack,
          targetItem: pack.items['item_water']!,
          skill: Skill.mouth,
          quietMode: true,
        );
        expect(built.kind, TownPromptKind.listening);
        expect(built.allowQuietBubbles, isFalse);

        // Upgrading to A2 unlocks TownQuietReplyBubbles.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            learnerLevel: CefrLevel.a2,
            activePrompt: prompt,
          ),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);
      },
    );
  });

  group('5. Language-agnostic French (LTR) & Arabic (RTL) proof packs', () {
    testWidgets(
      'French LTR (no companion) and Arabic RTL (with companion) render cleanly in Entry/Room/Map without exceptions',
      (tester) async {
        setPhoneViewport(tester);

        // French LTR without companion (like #542 epicier).
        final frLang = Language(
          code: 'fr',
          englishName: 'French',
          nativeName: 'Français',
          recognitionLocale: 'fr-FR',
          direction: LanguageDirection.ltr,
          script: 'Latn',
          partnerName: 'Camille',
          callAgentId: 'agent_fr',
          micWords: Language.spanish.micWords,
          tabNames: Language.spanish.tabNames,
        );
        final frPack = _makeUnifiedA1Pack(
          language: frLang,
          includeCompanion: false,
        );
        final frEngine = _makeA1Engine(
          pack: frPack,
          currentBuildingId: 'grocery_store',
          currentRoomId: 'grocery_interior',
        );
        expect(TownA1Layer.findCompanionNpc(frPack), isNull);

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(engine: frEngine, pack: frPack),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Arabic RTL with pack-defined companion.
        final arLang = Language(
          code: 'ar',
          englishName: 'Arabic',
          nativeName: 'العربية',
          recognitionLocale: 'ar-SA',
          direction: LanguageDirection.rtl,
          script: 'Arab',
          partnerName: 'سلمى',
          callAgentId: 'agent_ar',
          micWords: Language.spanish.micWords,
          tabNames: Language.spanish.tabNames,
        );
        final arPack = _makeUnifiedA1Pack(
          language: arLang,
          companionId: 'ommi',
          companionName: 'أمي',
          companionRole: 'mother',
          companionTags: const {'a1_companion'},
          extraRules: [
            TownDialogueRule(
              id: 'ar_warm',
              criteria: const {'speaker': 'ommi', 'event': 'warm_poke'},
              template: 'أنا معك دائماً.',
              clipId: 'clip_ar_warm',
            ),
          ],
        );
        final arStore = FakeKeyValueStore();
        final arServices = makeRoomServices(
          engine: _makeA1Engine(pack: arPack),
          pack: arPack,
          townStore: arStore,
          reduceMotion: true,
        );
        await TownSaveStore.persistAppearance(
          store: arStore,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: arServices.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        await tester.pumpWidget(
          wrapRoom(
            TownEntryScreen(services: arServices, spritePack: spritePack),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(TownRoomKeys.npcKey('ommi')), findsOneWidget);

        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('ommi')));
        expect(tester.takeException(), isNull);

        await tapWidget(tester, find.byKey(TownRoomKeys.mapButtonKey));
        expect(find.byKey(TownMapKeys.screenKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('6. Claude review regression fixes', () {
    testWidgets(
      'legacy A2+ save without lifeStage/movedOut flags stays a2_adult across persistAppearance and CharacterCreatorScreen edits',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final clock = FakeClock();
        final legacySave = TownSave(
          townDay: 3,
          timeBlock: TownTimeBlock.afternoon,
          currentBuildingId: 'home',
          currentRoomId: 'adult_home_room',
          money: 50,
          slumpLevel: 0,
          appearance: CreatorCatalog.defaultAdultAppearance,
          worldFlags: const {TownSaveStore.characterCreatedFlag: true},
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-12-01',
        );
        await store.write(
          TownSaveStore.saveKey,
          jsonEncode(legacySave.toJson()),
        );

        // Direct persistAppearance without engine and without explicit lifeStage.
        final directUpdated = await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultAdultAppearance.copyWith(
            hairId: 'hair_bob',
          ),
          clock: clock,
        );
        expect(
          directUpdated.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageAdult,
        );
        expect(directUpdated.worldFlags[TownSaveStore.movedOutFlag], isTrue);
        expect(
          directUpdated.worldFlags.containsKey(TownSaveStore.a1StageFlag),
          isFalse,
        );

        // Re-seed clean legacy save without lifeStage/movedOut flags and edit via UI.
        await store.write(
          TownSaveStore.saveKey,
          jsonEncode(legacySave.toJson()),
        );
        final engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a2,
          currentBuildingId: 'home',
          currentRoomId: 'adult_home_room',
          appearance: CreatorCatalog.defaultAdultAppearance,
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Opens directly in adult room (no kid mode, no grow-up trigger).
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        var roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isA1KidMode, isFalse);

        // Open Mirror & closet via in-world mirror prop, change hair, and save.
        await tapScenePixel(tester, 0, 0, area: 'ta_home_mirror');
        await tapWidget(tester, find.byKey(TownEntryScreen.closetButtonKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        await tapWidget(
          tester,
          find.byKey(CharacterPartPicker.optionKey('hair_bob')),
        );
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        final savedAfterEdit = TownSaveStore.read(store)!;
        expect(savedAfterEdit.appearance.hairId, 'hair_bob');
        expect(
          savedAfterEdit.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageAdult,
        );
        expect(savedAfterEdit.worldFlags[TownSaveStore.movedOutFlag], isTrue);
        expect(
          savedAfterEdit.worldFlags.containsKey(TownSaveStore.a1StageFlag),
          isFalse,
        );

        roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isA1KidMode, isFalse);
      },
    );

    testWidgets(
      'empty unlockedBuildingIds opens only currentBuildingId for both A1 and A2 on TownA1Layer and TownMapScreen',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final progress = FakeProgressStore();
        // Even if stage a1_1 is fully met, empty unlockedBuildingIds only opens currentBuildingId.
        for (final id in [
          'item_bed',
          'item_table',
          'item_water',
          'item_lamp',
        ]) {
          progress.answer(
            pack.items[id]!.progressKey,
            Skill.ear,
            ok: true,
            intro: true,
          );
        }

        final a1Engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a1,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
          unlockedBuildingIds: const {},
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('family_house')!,
            snapshot: a1Engine.state,
            pack: pack,
            progress: progress,
          ),
          isTrue,
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: a1Engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: a1Engine,
                pack: pack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownMapKeys.buildingLockKey('family_house')),
          findsNothing,
        );
        for (final lockedId in const ['town_park', 'grocery_store']) {
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsNothing,
          );
          await tester.tap(find.byKey(TownMapKeys.buildingCardKey(lockedId)));
          await tester.pump();
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsOneWidget,
          );
        }
        await tester.pump(NocheMotion.lockHold);

        // A2 with empty unlockedBuildingIds also opens only currentBuildingId ('home').
        final a2Engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a2,
          currentBuildingId: 'home',
          currentRoomId: 'adult_home_room',
          unlockedBuildingIds: const {},
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('home')!,
            snapshot: a2Engine.state,
            pack: pack,
            progress: progress,
          ),
          isTrue,
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('family_house')!,
            snapshot: a2Engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              key: const ValueKey<String>('a2_empty_unlocked_map'),
              services: makeRoomServices(
                engine: a2Engine,
                pack: pack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownMapKeys.buildingLockKey('home')), findsNothing);
        for (final lockedId in const ['family_house', 'town_park']) {
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsNothing,
          );
          await tester.tap(find.byKey(TownMapKeys.buildingCardKey(lockedId)));
          await tester.pump();
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedId)),
            findsOneWidget,
          );
        }
        await tester.pump(NocheMotion.lockHold);
      },
    );

    testWidgets(
      'legacy A1 kid save triggers grow-up at A2 and performs only ONE TownSaveStore write on move-out confirm',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final legacyKidSave = TownSave(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
          money: 20,
          slumpLevel: 0,
          appearance: CreatorCatalog.defaultKidAppearance,
          worldFlags: const {TownSaveStore.characterCreatedFlag: true},
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-12-01',
        );
        await store.write(
          TownSaveStore.saveKey,
          jsonEncode(legacyKidSave.toJson()),
        );

        final engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a2,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
          reduceMotion: true,
        );

        expect(
          TownA1Layer.shouldTriggerGrowUp(
            snapshot: engine.state,
            progress: services.progress,
            save: legacyKidSave,
            alreadyHandledInSession: false,
          ),
          isTrue,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
        await tapWidget(tester, find.byKey(TownEntryScreen.growUpContinueKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        final writesBeforeConfirm = store.writes.length;
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        expect(store.writes.length - writesBeforeConfirm, 1);
        expect(engine.state.currentBuildingId, 'home');
        final persisted = TownSaveStore.read(store)!;
        expect(
          persisted.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageAdult,
        );
        expect(persisted.worldFlags[TownSaveStore.movedOutFlag], isTrue);
        expect(persisted.currentBuildingId, 'home');
        expect(persisted.currentRoomId, 'adult_home_room');
      },
    );

    test('buildA1InteractionPrompt never includes locked or A2+ items as distractors', () {
      final base = _makeUnifiedA1Pack();
      final constrainedPack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: {
          'item_bed': base.items['item_bed']!,
          'item_table': base.items['item_table']!,
          'item_bench': base.items['item_bench']!,
          'item_bank': base.items['item_bank']!,
        },
        rooms: base.rooms,
        npcs: base.npcs,
        dialogueRules: base.dialogueRules,
        signs: base.signs,
      );
      final progress = FakeProgressStore();
      final engine = _makeA1Engine(
        pack: constrainedPack,
        learnerLevel: CefrLevel.a1,
      );

      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: constrainedPack,
        targetItem: constrainedPack.items['item_bed']!,
        skill: Skill.ear,
        quietMode: false,
        speaker: constrainedPack.npcs['mama'],
        room: constrainedPack.rooms['family_room'],
        snapshot: engine.state,
        progress: progress,
      );

      final optionIds = {for (final o in prompt.options) o.id};
      expect(optionIds, equals({'item_bed', 'item_table'}));
      expect(optionIds, isNot(contains('item_bench')));
      expect(optionIds, isNot(contains('item_bank')));
      expect(prompt.allowQuietBubbles, isFalse);
    });

    testWidgets(
      'closet edit after Grow-Up keeps adult stage when engine learnerLevel is still A1 and never re-triggers Send-Off',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final progress = FakeProgressStore();
        final engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a1,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          townStore: store,
          reduceMotion: true,
        );

        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        // Mark 6 of 7 A1 core items met (>= 80%) so graduation CTA appears while engine stays at A1.
        for (final id in [
          'item_bed',
          'item_table',
          'item_water',
          'item_lamp',
          'item_bench',
          'item_tree',
        ]) {
          progress.answer(
            pack.items[id]!.progressKey,
            Skill.ear,
            ok: true,
            intro: true,
          );
        }

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Trigger Grow-Up via progress.markA1Done() while engine.state.learnerLevel is still A1.
        progress.markA1Done();
        await tester.pump();
        await tester.pump();
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
        await tapWidget(tester, find.byKey(TownEntryScreen.growUpContinueKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        expect(engine.state.learnerLevel, CefrLevel.a1);
        expect(engine.state.currentBuildingId, 'home');
        var roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isA1KidMode, isFalse);

        // Open Mirror & closet via in-world mirror prop while engine.state.learnerLevel is STILL A1!
        await tapScenePixel(tester, 0, 0, area: 'ta_home_mirror');
        await tapWidget(tester, find.byKey(TownEntryScreen.closetButtonKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.text(TownWording.sexMale), findsOneWidget);
        expect(find.text(TownWording.sexFemale), findsOneWidget);
        expect(find.text(TownWording.sexBoy), findsNothing);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_work_shirt')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_child')),
          findsNothing,
        );

        // Switch outfit in closet and save.
        await tapWidget(
          tester,
          find.byKey(CharacterPartPicker.optionKey('body_work_shirt')),
        );
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        // Must remain a2_adult / movedOut: true and never re-trigger Send-Off.
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsNothing);
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        final saved = TownSaveStore.read(store)!;
        expect(saved.appearance.bodyId, 'body_work_shirt');
        expect(
          saved.worldFlags[TownSaveStore.lifeStageFlag],
          TownSaveStore.lifeStageAdult,
        );
        expect(saved.worldFlags[TownSaveStore.movedOutFlag], isTrue);
        roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isA1KidMode, isFalse);
      },
    );

    testWidgets(
      'local A1 listening prompt wrong-then-right records single miss with zero unlock/graduation credit, while clean hit grants credit',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          clips: clips,
          reduceMotion: true,
        );

        // Pre-seed 2/4 items in a1_1 (50%). One more met item would hit 75% (3/4) and unlock town_park!
        progress.answer(
          pack.items['item_table']!.progressKey,
          Skill.ear,
          ok: true,
          intro: true,
        );
        progress.answer(
          pack.items['item_water']!.progressKey,
          Skill.ear,
          ok: true,
          intro: true,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Tap Mamá twice (Mode 1 Introduce -> Mode 2 Point & Find) -> prompts unmet item_lamp.
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_lamp');

        // First wrong pick -> records miss once (n == 1, bien == 0) and holds correction.
        final lampKey = pack.items['item_lamp']!.progressKey;
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        expect(roomState.heldCorrectionItemId, 'item_lamp');
        expect(clips.noises, isEmpty);
        expect(progress.word(lampKey)?.ear.n, 1);
        expect(progress.word(lampKey)?.ear.bien, 0);
        expect(progress.word('item_lamp'), isNull);

        // Repeat wrong pick -> does NOT double-penalize (n stays 1).
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        expect(progress.word(lampKey)?.ear.n, 1);
        expect(progress.word(lampKey)?.ear.bien, 0);

        // Tapping highlighted right answer clears prompt WITHOUT marking met or recording ok: true.
        await tapScenePixel(tester, 0, 0, area: 'ta_family_lamp');
        expect(progress.word(lampKey)?.ear.n, 1);
        expect(progress.word(lampKey)?.ear.bien, 0);
        expect(
          TownA1Layer.isItemMetInProgress(progress, pack.items['item_lamp']!),
          isFalse,
        );
        // Must NOT unlock stage a1_2 (town_park)!
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isFalse,
        );

        // Advance Mamá to next unintroduced unmet item (item_bed):
        // clean first-pick hit DOES mark met and unlock town_park!
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_bed');
        await tapScenePixel(tester, 0, 0, area: 'ta_family_bed');
        expect(
          TownA1Layer.isItemMetInProgress(progress, pack.items['item_bed']!),
          isTrue,
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: pack.layout.buildingById('town_park')!,
            snapshot: engine.state,
            pack: pack,
            progress: progress,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'progress.a1Done flipping via progress.changes triggers Send-Off automatically with no engine snapshot',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = FakeKeyValueStore();
        final progress = FakeProgressStore();
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          townStore: store,
          reduceMotion: true,
        );

        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);

        // Flip progress.a1Done without emitting any TownEngine snapshot.
        progress.import(
          jsonEncode({
            ...progress.raw,
            'nivel': {'a1Done': true},
          }),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);
      },
    );

    test('lineSpoilsTargetWord uses passed non-Spanish Language.normalize and falls back cleanly when omitted', () {
      final frenchLang = Language(
        code: 'fr',
        englishName: 'French',
        nativeName: 'Français',
        recognitionLocale: 'fr-FR',
        direction: LanguageDirection.ltr,
        script: 'Latn',
        partnerName: 'Camille',
        callAgentId: 'agent_fr',
        micWords: Language.spanish.micWords,
        tabNames: Language.spanish.tabNames,
      );
      final eggItem = TownItem(
        id: 'item_egg',
        lemma: 'œuf',
        kind: ItemKind.word,
        level: CefrLevel.a1,
      );
      // French ligature œ folds to oe via language.normalize!
      expect(
        TownA1Layer.lineSpoilsTargetWord(
          'Prends un oeuf ici.',
          eggItem,
          language: frenchLang,
        ),
        isTrue,
      );
      expect(
        TownA1Layer.lineSpoilsTargetWord(
          'Je suis avec toi.',
          eggItem,
          language: frenchLang,
        ),
        isFalse,
      );

      // Without language, lowercase/word-boundary matching works diacritic-preserving.
      final cafeItem = TownItem(
        id: 'item_cafe',
        lemma: 'café',
        kind: ItemKind.word,
        level: CefrLevel.a1,
      );
      expect(
        TownA1Layer.lineSpoilsTargetWord('Voici le Café!', cafeItem),
        isTrue,
      );
      expect(
        TownA1Layer.lineSpoilsTargetWord(
          'Voici le cafe!',
          cafeItem,
          language: frenchLang,
        ),
        isTrue,
      );
    });

    testWidgets(
      'Grow-Up persist failure keeps engine and storage in sync and allows clean retry',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = _FlakyKeyValueStore();
        final engine = _makeA1Engine(
          pack: pack,
          learnerLevel: CefrLevel.a2,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          townStore: store,
          reduceMotion: true,
        );
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        await tapWidget(tester, find.byKey(TownEntryScreen.growUpContinueKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        store.failNextWrite = true;
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        // Persistence failed -> engine must NOT have travelled or updated appearance, user stays on creator.
        expect(engine.commands.whereType<UpdateAppearance>(), isEmpty);
        expect(engine.commands.whereType<TravelTo>(), isEmpty);
        expect(engine.state.currentBuildingId, 'family_house');
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        // Retry succeeds cleanly.
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();
        expect(engine.state.currentBuildingId, 'home');
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(
          TownSaveStore.read(store)?.worldFlags[TownSaveStore.movedOutFlag],
          isTrue,
        );
      },
    );

    testWidgets(
      'CharacterCreatorScreen didUpdateWidget transitions kid appearance to adult on null -> A2 level update',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final engine = _makeA1Engine(pack: pack, learnerLevel: CefrLevel.a1);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(
            CharacterCreatorScreen(
              services: services,
              initialAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                bodyId: 'body_kid_overalls',
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(find.text(TownWording.sexBoy), findsOneWidget);

        // Rebuild with explicit CefrLevel.a2 (previous widget had learnerLevel: null).
        await tester.pumpWidget(
          wrapRoom(
            CharacterCreatorScreen(
              services: services,
              learnerLevel: CefrLevel.a2,
              initialAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                bodyId: 'body_kid_overalls',
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(find.text(TownWording.sexMale), findsOneWidget);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_work_shirt')),
          findsOneWidget,
        );
      },
    );
  });

  group('10. Local speech first-attempt grading, Grow-Up markA1Done & UX, and lemma keys', () {
    testWidgets(
      'local A1 speech: unrecognized has zero penalty; missed grades once and accepted retry does not log ok: true; clean hit logs ok: true',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final speech = FakeSpeechListener(
          scriptedResults: [
            SpeechResult(error: 'no-speech'),
            SpeechResult(alternatives: const ['']),
            SpeechResult(alternatives: const ['cama'], confidence: 0.2),
            SpeechResult(alternatives: const ['zapato']),
            SpeechResult(alternatives: const ['perro']),
            SpeechResult(alternatives: const ['cama']),
            SpeechResult(alternatives: const ['mesa']),
          ],
          instant: true,
        );
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          speech: speech,
          reduceMotion: true,
        );

        final now = services.clock.nowMs();
        final bedKey = pack.items['item_bed']!.progressKey;
        final tableKey = pack.items['item_table']!.progressKey;
        progress.put(
          WordRecord(
            w: bedKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            mouth: SkillRecord(etapa: 1, due: now - 2000),
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Start due speaking review for item_bed by tapping Mamá.
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_bed');

        // 1-3. Unrecognized speech (error, empty, low confidence) -> zero penalty.
        for (var i = 0; i < 3; i++) {
          await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
          await tester.pump(const Duration(milliseconds: 10));
          await tester.pump();
          expect(progress.word(bedKey)?.mouth.n, 0);
          expect(progress.word(bedKey)?.mouth.bien, 0);
          expect(roomState.effectiveActivePrompt?.dueWordId, 'item_bed');
        }

        // 4. First missed speech -> records Skill.mouth ok: false once (n == 1, bien == 0).
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(progress.word(bedKey)?.mouth.n, 1);
        expect(progress.word(bedKey)?.mouth.bien, 0);
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_bed');

        // 5. Second missed speech -> does NOT increment n.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(progress.word(bedKey)?.mouth.n, 1);
        expect(progress.word(bedKey)?.mouth.bien, 0);

        // 6. Subsequent accepted retry -> clears prompt WITHOUT logging ok: true.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(roomState.effectiveActivePrompt, isNull);
        expect(progress.word(bedKey)?.mouth.n, 1);
        expect(progress.word(bedKey)?.mouth.bien, 0);

        // Now test clean first-attempt accepted speech on item_table.
        progress.put(
          WordRecord(
            w: bedKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            mouth: SkillRecord(etapa: 1, n: 1, bien: 0, due: now + 86400000),
          ),
        );
        progress.put(
          WordRecord(
            w: tableKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            mouth: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );

        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_table');

        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(roomState.effectiveActivePrompt, isNull);
        expect(progress.word(tableKey)?.mouth.n, 1);
        expect(progress.word(tableKey)?.mouth.bien, 1);
        expect(progress.word('item_table'), isNull);
      },
    );

    testWidgets(
      'local A1 speech wrongValidItem offers retry/confirm_wrong and only grades confirm_wrong once',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final clock = FakeClock();
        final progress = FakeProgressStore(clock: clock);
        final speech = FakeSpeechListener(
          results: const ['agua', 'agua'],
          instant: true,
        );
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          speech: speech,
          reduceMotion: true,
        );

        final now = services.clock.nowMs();
        final bedKey = pack.items['item_bed']!.progressKey;
        progress.put(
          WordRecord(
            w: bedKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            mouth: SkillRecord(etapa: 1, due: now - 2000),
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_bed');

        // Say another room item ('agua') -> wrongItemConfirm, zero grade yet.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(
          roomState.effectiveActivePrompt?.kind,
          TownPromptKind.wrongItemConfirm,
        );
        expect(roomState.counterPlacedItemId, 'item_water');
        expect(progress.word(bedKey)?.mouth.n, 0);

        // Tap retry -> returns to speaking without grading.
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.wrongItemOptionKey('retry')),
        );
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(roomState.counterPlacedItemId, isNull);
        expect(progress.word(bedKey)?.mouth.n, 0);

        // Say 'agua' again, then confirm_wrong -> grades Skill.mouth ok: false once.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.wrongItemOptionKey('confirm_wrong')),
        );
        expect(roomState.effectiveActivePrompt, isNull);
        expect(roomState.counterPlacedItemId, isNull);
        expect(progress.word(bedKey)?.mouth.n, 1);
        expect(progress.word(bedKey)?.mouth.bien, 0);
        expect(progress.word('item_bed'), isNull);
      },
    );

    testWidgets(
      'Codex P1: Grow-Up calls progress.markA1Done() BEFORE UpdateAppearance and TravelTo(home), and shows/clears persist error + Send-Off Back',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final store = _FlakyKeyValueStore();
        final progress = _LevelFakeProgressStore();
        final eventsOrder = <String>[];
        progress.onMarkA1Done = () => eventsOrder.add('markA1Done');

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_room',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a2,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {
              'family_house',
              'town_park',
              'grocery_store',
              'home',
              'bank',
            },
          ),
          onDispatch: (cmd, eng) {
            final s = eng.state;
            switch (cmd) {
              case UpdateAppearance(:final appearance):
                expect(progress.cefrLevel, 'A2');
                expect(progress.a1Done, isTrue);
                eventsOrder.add('UpdateAppearance');
                eng.emitSnapshot(copyTownSnapshot(s, appearance: appearance));
                return TownAppearanceUpdatedEvent(appearance: appearance);
              case TravelTo(:final buildingId):
                expect(progress.cefrLevel, 'A2');
                expect(progress.a1Done, isTrue);
                eventsOrder.add('TravelTo:$buildingId');
                final roomId =
                    pack.layout.buildingById(buildingId)?.entryRoomId ??
                    s.currentRoomId;
                eng.emitSnapshot(
                  copyTownSnapshot(
                    s,
                    currentBuildingId: buildingId,
                    currentRoomId: roomId,
                  ),
                );
                return TownTravelledEvent(
                  fromBuildingId: s.currentBuildingId,
                  toBuildingId: buildingId,
                  roomId: roomId ?? '',
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          townStore: store,
          reduceMotion: true,
        );
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultKidAppearance,
          clock: services.clock,
          lifeStage: TownSaveStore.lifeStageKid,
          movedOut: false,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_room',
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);

        // Send-Off Back button returns cleanly to room without re-triggering Send-Off.
        await tapWidget(tester, find.byKey(TownEntryScreen.growUpBackKey));
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsNothing);
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        engine.emitSnapshot(engine.state);
        await tester.pump();
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsNothing);

        // Trigger Send-Off again via engine snapshot (simulated re-entry via room button / manual flow).
        // Let's also verify growUpErrorKey on persist failure -> retry clears error and calls markA1Done first.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();
        expect(find.byKey(TownEntryScreen.growUpSendOffKey), findsOneWidget);

        await tapWidget(tester, find.byKey(TownEntryScreen.growUpContinueKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        store.failNextWrite = true;
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        expect(find.byKey(TownEntryScreen.growUpErrorKey), findsOneWidget);
        expect(find.text(TownWording.growUpSaveError), findsOneWidget);
        expect(progress.markA1DoneCalls, 0);
        expect(progress.a1Done, isFalse);
        expect(eventsOrder, isEmpty);

        // Retry succeeds, clears error, calls markA1Done() BEFORE UpdateAppearance and TravelTo('home').
        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
        );
        await tester.pump();

        expect(find.byKey(TownEntryScreen.growUpErrorKey), findsNothing);
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(progress.markA1DoneCalls, 1);
        expect(progress.cefrLevel, 'A2');
        expect(progress.a1Done, isTrue);
        expect(eventsOrder, [
          'markA1Done',
          'UpdateAppearance',
          'TravelTo:home',
        ]);
      },
    );

    testWidgets(
      'Codex P2: lemma-keyed due and recheck records resolve to original progressKey and grade lemma without duplicating itemId',
      (tester) async {
        setPhoneViewport(tester);
        final pack = _makeUnifiedA1Pack();
        final clock = FakeClock();
        final progress = _LemmaTrackingProgressStore(clock: clock);
        final speech = FakeSpeechListener(
          results: const ['mesa'],
          instant: true,
        );
        final engine = _makeA1Engine(pack: pack);
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          progress: progress,
          speech: speech,
          reduceMotion: true,
        );

        final now = services.clock.nowMs();
        // Seed lemma-keyed record ('mesa') for TownItem(id: 'item_table', lemma: 'mesa').
        progress.put(
          WordRecord(
            w: 'mesa',
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 2000),
            mouth: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );

        final dueEar = TownA1Layer.nextDueReview(
          pack: pack,
          progress: progress,
          nowMs: now,
          learnerLevel: CefrLevel.a1,
          snapshot: engine.state,
          currentRoomId: 'family_room',
        );
        expect(dueEar?.item.id, 'item_table');
        expect(dueEar?.skill, Skill.ear);
        expect(dueEar?.progressKey, 'mesa');

        // Also check nextSessionRecheckItem returns progressKey == 'mesa' when marked for recheck.
        progress.recheckWords.add('mesa');
        final recheck = TownA1Layer.nextSessionRecheckItem(
          pack: pack,
          progress: progress,
          localRecheckIds: const <String>{},
          snapshot: engine.state,
          currentRoomId: 'family_room',
        );
        expect(recheck?.item.id, 'item_table');
        expect(recheck?.progressKey, 'mesa');
        progress.recheckWords.remove('mesa');

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // 1. Listening review grades 'mesa' (Skill.ear), not 'item_table'.
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_table');
        await tapScenePixel(tester, 0, 0, area: 'ta_family_table');
        expect(progress.word('mesa')?.ear.bien, 2);
        expect(progress.word('item_table'), isNull);

        // 2. Now Skill.mouth on 'mesa' is next due review -> speaking review grades 'mesa'.
        final dueMouth = TownA1Layer.nextDueReview(
          pack: pack,
          progress: progress,
          nowMs: now,
          learnerLevel: CefrLevel.a1,
          snapshot: engine.state,
          currentRoomId: 'family_room',
        );
        expect(dueMouth?.item.id, 'item_table');
        expect(dueMouth?.skill, Skill.mouth);
        expect(dueMouth?.progressKey, 'mesa');

        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(roomState.effectiveActivePrompt?.dueWordId, 'item_table');

        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();

        expect(progress.word('mesa')?.mouth.bien, 1);
        expect(progress.word('item_table'), isNull);
        expect(
          TownA1Layer.nextDueReview(
            pack: pack,
            progress: progress,
            nowMs: now,
            learnerLevel: CefrLevel.a1,
            snapshot: engine.state,
            currentRoomId: 'family_room',
          ),
          isNull,
        );
        expect(
          TownA1Layer.nextSessionRecheckItem(
            pack: pack,
            progress: progress,
            localRecheckIds: const <String>{},
            snapshot: engine.state,
            currentRoomId: 'family_room',
          ),
          isNull,
        );
      },
    );
  });

  group('6. Codex P1: SlotRenderer-compatible A1 dialogue rendering & rule filtering', () {
    test('renderDialogueTemplate renders {item:measureWord} and {count} {item:measurePlural} cleanly', () {
      final base = _makeUnifiedA1Pack();
      final pack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: base.items,
        rooms: base.rooms,
        npcs: base.npcs,
        dialogueRules: base.dialogueRules,
        signs: base.signs,
        countWords: const {
          1: {'m': 'un', 'f': 'una', 'default': 'un'},
          2: {'m': 'dos', 'f': 'dos', 'default': 'dos'},
        },
      );
      final juice = TownItem(
        id: 'item_juice',
        lemma: 'jugo',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 'a1_3',
        area: NeedArea.hungry,
        tags: const {'drink', 'measurable', 'measure_m'},
        forms: const {
          'singular': 'jugo',
          'plural': 'jugos',
          'measureWord': 'vaso de jugo',
          'measurePlural': 'vasos de jugo',
          'measureGender': 'm',
        },
        isCore: true,
      );

      final renderedSingular = TownA1Layer.renderDialogueTemplate(
        pack: pack,
        template: 'Dame un {item:measureWord}, por favor.',
        targetItem: juice,
        dueWordSlot: 'item',
        count: 1,
        room: pack.rooms['grocery_interior'],
      );
      expect(renderedSingular, 'Dame un vaso de jugo, por favor.');
      expect(renderedSingular, isNot(contains('{')));
      expect(renderedSingular, isNot(contains('}')));

      final renderedPlural = TownA1Layer.renderDialogueTemplate(
        pack: pack,
        template: 'Dame {count} {item:measurePlural}, por favor.',
        targetItem: juice,
        dueWordSlot: 'item',
        count: 2,
        room: pack.rooms['grocery_interior'],
      );
      expect(renderedPlural, 'Dame dos vasos de jugo, por favor.');
      expect(renderedPlural, isNot(contains('{')));
      expect(renderedPlural, isNot(contains('}')));
    });

    test('buildA1InteractionPrompt selects and renders {item:measureWord} in grocery_store for measurable drink', () {
      final base = _makeUnifiedA1Pack();
      final juice = TownItem(
        id: 'item_juice',
        lemma: 'jugo',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 'a1_3',
        area: NeedArea.hungry,
        tags: const {'drink', 'measurable', 'measure_m'},
        forms: const {
          'singular': 'jugo',
          'plural': 'jugos',
          'measureWord': 'vaso de jugo',
          'measureGender': 'm',
        },
        isCore: true,
      );
      final pack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: {...base.items, juice.id: juice},
        rooms: base.rooms,
        npcs: base.npcs,
        signs: base.signs,
        dialogueRules: [
          TownDialogueRule(
            id: 'rule_shop_drink_1_m',
            criteria: const {
              'building': 'grocery_store',
              'event': 'orderDrink',
              'count': 1,
              'itemTags': ['drink', 'measurable', 'measure_m'],
            },
            template: 'Dame un {item:measureWord}, por favor.',
            dueWordSlot: 'item',
          ),
        ],
      );

      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: pack,
        targetItem: juice,
        skill: Skill.ear,
        quietMode: false,
        room: pack.rooms['grocery_interior'],
      );

      expect(prompt.text, 'Dame un vaso de jugo, por favor.');
      expect(prompt.text, isNot(contains('{')));
      expect(prompt.text, isNot(contains('}')));
    });

    test('rule_shop_drink_1_m is NOT selected for Mamá in family_house on non-drink item and falls back cleanly', () {
      final base = _makeUnifiedA1Pack();
      final door = TownItem(
        id: 'item_door',
        lemma: 'puerta',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 'a1_1',
        tags: const {'house', 'countable'},
        forms: const {'singular': 'puerta'},
        isCore: true,
      );
      final pack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: {...base.items, door.id: door},
        rooms: base.rooms,
        npcs: base.npcs,
        signs: base.signs,
        dialogueRules: [
          TownDialogueRule(
            id: 'rule_shop_drink_1_m',
            criteria: const {
              'building': 'grocery_store',
              'event': 'orderDrink',
              'count': 1,
              'itemTags': ['drink', 'measurable', 'measure_m'],
            },
            template: 'Dame un {item:measureWord}, por favor.',
            dueWordSlot: 'item',
          ),
          TownDialogueRule(
            id: 'rule_wrong_item_general',
            criteria: const {
              'promptKind': 'wrongItemConfirm',
              'itemTags': ['countable'],
            },
            template: '¿{item:singular}? No, eso no es lo que pediste.',
            dueWordSlot: 'item',
          ),
        ],
      );

      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: pack,
        targetItem: door,
        skill: Skill.ear,
        quietMode: false,
        speaker: pack.npcs['mama'],
        room: pack.rooms['family_room'],
      );

      expect(prompt.text, 'puerta');
      expect(prompt.clipId, isNull);
      expect(prompt.text, isNot(contains('{')));
      expect(prompt.text, isNot(contains('}')));
    });

    test('rules with unresolvable {unknownSlot} placeholders are rejected and fall back cleanly', () {
      final base = _makeUnifiedA1Pack();
      final door = TownItem(
        id: 'item_door',
        lemma: 'puerta',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 'a1_1',
        forms: const {'singular': 'puerta'},
        isCore: true,
      );
      final pack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: {...base.items, door.id: door},
        rooms: base.rooms,
        npcs: base.npcs,
        signs: base.signs,
        dialogueRules: [
          TownDialogueRule(
            id: 'broken_slot_rule',
            criteria: const {
              'speaker': 'mama',
              'building': 'family_house',
              'event': 'listen_prompt',
              'skill': 'ear',
            },
            template: 'Mira {unknownSlot} aquí.',
            clipId: 'clip_broken',
            dueWordSlot: 'item',
          ),
        ],
      );

      expect(
        TownA1Layer.renderDialogueTemplate(
          pack: pack,
          template: 'Mira {unknownSlot} aquí.',
          targetItem: door,
          dueWordSlot: 'item',
          speaker: pack.npcs['mama'],
          room: pack.rooms['family_room'],
        ),
        isNull,
      );

      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: pack,
        targetItem: door,
        skill: Skill.ear,
        quietMode: false,
        speaker: pack.npcs['mama'],
        room: pack.rooms['family_room'],
      );

      expect(prompt.text, 'puerta');
      expect(prompt.clipId, isNull);
      expect(prompt.text, isNot(contains('unknownSlot')));
      expect(prompt.text, isNot(contains('{')));
    });

    test('rules with non-empty clipId are preferred over clip-less rules when both match', () {
      final base = _makeUnifiedA1Pack();
      final pack = FakeTownPack(
        language: base.language,
        layout: base.layout,
        items: base.items,
        rooms: base.rooms,
        npcs: base.npcs,
        signs: base.signs,
        dialogueRules: [
          TownDialogueRule(
            id: 'clipless_rule',
            criteria: const {
              'speaker': 'mama',
              'building': 'family_house',
              'event': 'listen_prompt',
              'skill': 'ear',
            },
            template: 'Sin audio: {item}.',
            dueWordSlot: 'item',
          ),
          TownDialogueRule(
            id: 'clipped_rule',
            criteria: const {
              'speaker': 'mama',
              'building': 'family_house',
              'event': 'listen_prompt',
              'skill': 'ear',
            },
            template: 'Con audio: {item}.',
            clipId: 'clip_mama_listen',
            dueWordSlot: 'item',
          ),
        ],
      );

      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: pack,
        targetItem: pack.items['item_table']!,
        skill: Skill.ear,
        quietMode: false,
        speaker: pack.npcs['mama'],
        room: pack.rooms['family_room'],
      );

      expect(prompt.text, 'Con audio: mesa.');
      expect(prompt.clipId, 'clip_mama_listen');
    });
  });
}
