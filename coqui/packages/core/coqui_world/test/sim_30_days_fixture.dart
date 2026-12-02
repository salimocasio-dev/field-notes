import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';

/// Pure-Dart 594-item Town simulation pack (426 A2 + 168 A1 baseline) for
/// Go/No-Go Gate #1.
final class SimFixturePack implements TownPack {
  factory SimFixturePack.build() {
    final items = <String, TownItem>{};
    final a1WordIds = <String>[];
    final a2WordIds = <String>[];

    // 1. 168 A1 baseline items (61 core across all 5 NeedAreas + 107 side).
    for (var i = 0; i < 168; i++) {
      final isCore = i < 61;
      final area = isCore ? NeedArea.values[i % NeedArea.values.length] : null;
      final id = 'a1_${_pad3(i + 1)}';
      final lemma = 'aone${_alphaCode(i)}';
      items[id] = TownItem(
        id: id,
        lemma: lemma,
        kind: ItemKind.word,
        level: CefrLevel.a1,
        speakingTier: SpeakingTier.active,
        area: area,
        forms: {'singular': lemma, 'plural': '${lemma}s', 'clipId': 'clip_$id'},
        synonyms: i % 4 == 0 ? ['syn$lemma'] : const [],
        tags: {
          'a1_baseline',
          if (area != null) 'area_${area.name}',
          if (!isCore) 'side',
        },
        isCore: isCore,
      );
      a1WordIds.add(id);
    }

    // 2. 426 A2 items across s1..s10 matching docs/proyecto/30-a2-pr-lexicon.md.
    const situationSpecs =
        <
          ({
            String id,
            int total,
            int core,
            int pcicGap,
            int verbActive,
            int verbReceptive,
            int phrases,
          })
        >[
          (
            id: 's1',
            total: 44,
            core: 24,
            pcicGap: 7,
            verbActive: 3,
            verbReceptive: 1,
            phrases: 4,
          ),
          (
            id: 's2',
            total: 50,
            core: 22,
            pcicGap: 7,
            verbActive: 4,
            verbReceptive: 1,
            phrases: 5,
          ),
          (
            id: 's3',
            total: 21,
            core: 10,
            pcicGap: 0,
            verbActive: 2,
            verbReceptive: 1,
            phrases: 4,
          ),
          (
            id: 's4',
            total: 38,
            core: 12,
            pcicGap: 0,
            verbActive: 4,
            verbReceptive: 1,
            phrases: 4,
          ),
          (
            id: 's5',
            total: 46,
            core: 12,
            pcicGap: 0,
            verbActive: 4,
            verbReceptive: 1,
            phrases: 4,
          ),
          (
            id: 's6',
            total: 42,
            core: 12,
            pcicGap: 0,
            verbActive: 4,
            verbReceptive: 1,
            phrases: 4,
          ),
          (
            id: 's7',
            total: 42,
            core: 12,
            pcicGap: 0,
            verbActive: 3,
            verbReceptive: 2,
            phrases: 4,
          ),
          (
            id: 's8',
            total: 44,
            core: 12,
            pcicGap: 0,
            verbActive: 3,
            verbReceptive: 2,
            phrases: 4,
          ),
          (
            id: 's9',
            total: 49,
            core: 12,
            pcicGap: 0,
            verbActive: 3,
            verbReceptive: 2,
            phrases: 4,
          ),
          (
            id: 's10',
            total: 50,
            core: 12,
            pcicGap: 0,
            verbActive: 4,
            verbReceptive: 2,
            phrases: 4,
          ),
        ];

    // Functional home items in s1 (side items, counted in s1's 29 syllabus words).
    const homeItemDefs = <({String id, String lemma, String capability})>[
      (id: 'item_table', lemma: 'hometable', capability: 'coffee_visits'),
      (id: 'item_radio', lemma: 'homeradio', capability: 'town_news'),
      (id: 'item_fan', lemma: 'homefan', capability: 'cooling'),
    ];

    var coreCursor = 0;
    const nonVerbReceptiveTotal =
        144; // 158 total A2 receptiveFirst - 14 receptiveFirst verbs.
    const nonVerbPoolTotal = 375; // 426 A2 - 48 verbs - 3 active home items.
    var nonVerbReceptiveAcc = 0;
    var nonVerbReceptiveAssigned = 0;
    const falseFriendTarget = 33;
    const falseFriendPoolTotal = 423; // 426 A2 - 3 non-false-friend home items.
    var falseFriendAcc = 0;
    var falseFriendAssigned = 0;
    var wordSeq = 0;
    var phraseSeq = 0;
    var verbSeq = 0;
    var homeIdx = 0;

    SpeakingTier takeNonVerbTier() {
      nonVerbReceptiveAcc += nonVerbReceptiveTotal;
      if (nonVerbReceptiveAcc >= nonVerbPoolTotal) {
        nonVerbReceptiveAcc -= nonVerbPoolTotal;
        nonVerbReceptiveAssigned++;
        return SpeakingTier.receptiveFirst;
      }
      return SpeakingTier.active;
    }

    bool takeFalseFriend() {
      falseFriendAcc += falseFriendTarget;
      if (falseFriendAcc >= falseFriendPoolTotal) {
        falseFriendAcc -= falseFriendPoolTotal;
        falseFriendAssigned++;
        return true;
      }
      return false;
    }

    for (final spec in situationSpecs) {
      final verbCount = spec.verbActive + spec.verbReceptive;
      final syllabusWordCount =
          spec.total - spec.pcicGap - verbCount - spec.phrases;
      var sitCoreRemaining = spec.core;
      var sitSideRemaining = spec.total - spec.core;

      // Helper to allocate core/side consistently inside the situation.
      bool takeCore({bool forceSide = false}) {
        if (forceSide) {
          sitSideRemaining--;
          return false;
        }
        if (sitCoreRemaining > 0) {
          sitCoreRemaining--;
          return true;
        }
        sitSideRemaining--;
        return false;
      }

      // First place the 3 functional home items in s1 as side syllabus words.
      var s1WordsPlaced = 0;
      if (spec.id == 's1') {
        for (final homeDef in homeItemDefs) {
          takeCore(forceSide: true);
          s1WordsPlaced++;
          items[homeDef.id] = TownItem(
            id: homeDef.id,
            lemma: homeDef.lemma,
            kind: ItemKind.word,
            level: CefrLevel.a2,
            speakingTier: SpeakingTier.active,
            situationId: 's1',
            area: null,
            isFalseFriend: false,
            forms: {
              'singular': homeDef.lemma,
              'plural': '${homeDef.lemma}s',
              'clipId': 'clip_${homeDef.id}',
            },
            synonyms: ['syn${homeDef.lemma}'],
            tags: {'a2_syllabus', 'home_item', 'enables:${homeDef.capability}'},
            isCore: false,
          );
          a2WordIds.add(homeDef.id);
        }
      }

      // Remaining syllabus words in this situation.
      for (var w = s1WordsPlaced; w < syllabusWordCount; w++) {
        final isCore = takeCore();
        final area = isCore
            ? NeedArea.values[(coreCursor++) % NeedArea.values.length]
            : null;
        final tier = takeNonVerbTier();
        final isFf = takeFalseFriend();

        final seq = wordSeq++;
        final id = 'a2_${spec.id}_w_${_pad3(w + 1)}';
        final lemma = 'lex${_alphaCode(seq)}';
        items[id] = TownItem(
          id: id,
          lemma: lemma,
          kind: ItemKind.word,
          level: CefrLevel.a2,
          speakingTier: tier,
          situationId: spec.id,
          area: area,
          isFalseFriend: isFf,
          forms: {
            'singular': lemma,
            'plural': '${lemma}s',
            'clipId': 'clip_$id',
          },
          synonyms: seq % 4 == 0 ? ['syn$lemma'] : const [],
          tags: {
            'a2_syllabus',
            if (area != null) 'area_${area.name}',
            if (!isCore) 'side',
          },
          isCore: isCore,
        );
        a2WordIds.add(id);
      }

      // PCIC A1 gap-audit words.
      for (var g = 0; g < spec.pcicGap; g++) {
        final isCore = takeCore();
        final area = isCore
            ? NeedArea.values[(coreCursor++) % NeedArea.values.length]
            : null;
        final tier = takeNonVerbTier();
        final isFf = takeFalseFriend();

        final seq = wordSeq++;
        final id = 'a2_${spec.id}_gap_${_pad2(g + 1)}';
        final lemma = 'lex${_alphaCode(seq)}';
        items[id] = TownItem(
          id: id,
          lemma: lemma,
          kind: ItemKind.word,
          level: CefrLevel.a2,
          speakingTier: tier,
          situationId: spec.id,
          area: area,
          isFalseFriend: isFf,
          forms: {
            'singular': lemma,
            'plural': '${lemma}s',
            'clipId': 'clip_$id',
          },
          synonyms: seq % 4 == 0 ? ['syn$lemma'] : const [],
          tags: {
            'pcic_a1_gap',
            if (area != null) 'area_${area.name}',
            if (!isCore) 'side',
          },
          isCore: isCore,
        );
        a2WordIds.add(id);
      }

      // Phrases.
      for (var p = 0; p < spec.phrases; p++) {
        final isCore = takeCore();
        final area = isCore
            ? NeedArea.values[(coreCursor++) % NeedArea.values.length]
            : null;
        final tier = takeNonVerbTier();
        final isFf = takeFalseFriend();

        final seq = phraseSeq++;
        final id = 'a2_${spec.id}_phr_${_pad2(p + 1)}';
        final token = 'phr${_alphaCode(seq)}';
        final lemma = 'phrbase $token';
        items[id] = TownItem(
          id: id,
          lemma: lemma,
          kind: ItemKind.phrase,
          level: CefrLevel.a2,
          speakingTier: tier,
          situationId: spec.id,
          area: area,
          isFalseFriend: isFf,
          forms: {'singular': lemma, 'clipId': 'clip_$id'},
          synonyms: seq % 4 == 0 ? ['syn$token'] : const [],
          tags: {
            'a2_syllabus',
            if (area != null) 'area_${area.name}',
            if (!isCore) 'side',
          },
          isCore: isCore,
        );
        a2WordIds.add(id);
      }

      // Standalone verb forms.
      for (var v = 0; v < verbCount; v++) {
        final isCore = takeCore();
        final area = isCore
            ? NeedArea.values[(coreCursor++) % NeedArea.values.length]
            : null;
        final tier = v < spec.verbActive
            ? SpeakingTier.active
            : SpeakingTier.receptiveFirst;
        final isFf = takeFalseFriend();

        final seq = verbSeq++;
        final id = 'a2_${spec.id}_vrb_${_pad2(v + 1)}';
        final lemma = 'vrb${_alphaCode(seq)}';
        items[id] = TownItem(
          id: id,
          lemma: lemma,
          kind: ItemKind.verbForm,
          level: CefrLevel.a2,
          speakingTier: tier,
          situationId: spec.id,
          area: area,
          isFalseFriend: isFf,
          forms: {'singular': lemma, 'clipId': 'clip_$id'},
          synonyms: seq % 4 == 0 ? ['syn$lemma'] : const [],
          tags: {
            'a2_verb_form',
            if (area != null) 'area_${area.name}',
            if (!isCore) 'side',
          },
          isCore: isCore,
        );
        a2WordIds.add(id);
      }

      assert(sitCoreRemaining == 0);
      assert(sitSideRemaining == 0);
      homeIdx++;
    }
    assert(homeIdx == situationSpecs.length);
    assert(nonVerbReceptiveAssigned == nonVerbReceptiveTotal);
    assert(falseFriendAssigned == falseFriendTarget);

    // 3. Connected TownLayout (8 buildings, all nodes connected by streets).
    final layout = TownLayout(
      nodes: const [
        TownNode(id: 'n_home', x: 0, y: 0),
        TownNode(id: 'n_colmado', x: 100, y: 0),
        TownNode(id: 'n_plaza', x: 200, y: 0),
        TownNode(id: 'n_bank', x: 200, y: 100),
        TownNode(id: 'n_clinic', x: 100, y: 100),
        TownNode(id: 'n_shop', x: 0, y: 100),
        TownNode(id: 'n_fonda', x: 100, y: -100),
        TownNode(id: 'n_workplace', x: 300, y: 100),
      ],
      streets: [
        TownStreet(
          id: 'st_home_colmado',
          fromNodeId: 'n_home',
          toNodeId: 'n_colmado',
        ),
        TownStreet(
          id: 'st_colmado_plaza',
          fromNodeId: 'n_colmado',
          toNodeId: 'n_plaza',
        ),
        TownStreet(
          id: 'st_plaza_bank',
          fromNodeId: 'n_plaza',
          toNodeId: 'n_bank',
        ),
        TownStreet(
          id: 'st_bank_clinic',
          fromNodeId: 'n_bank',
          toNodeId: 'n_clinic',
        ),
        TownStreet(
          id: 'st_clinic_shop',
          fromNodeId: 'n_clinic',
          toNodeId: 'n_shop',
        ),
        TownStreet(
          id: 'st_shop_home',
          fromNodeId: 'n_shop',
          toNodeId: 'n_home',
        ),
        TownStreet(
          id: 'st_colmado_fonda',
          fromNodeId: 'n_colmado',
          toNodeId: 'n_fonda',
        ),
        TownStreet(
          id: 'st_bank_workplace',
          fromNodeId: 'n_bank',
          toNodeId: 'n_workplace',
        ),
      ],
      buildings: [
        TownBuilding(
          id: 'home',
          nodeId: 'n_home',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'home_room',
          primaryArea: NeedArea.messyHome,
        ),
        TownBuilding(
          id: 'colmado',
          nodeId: 'n_colmado',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'colmado_room',
          primaryArea: NeedArea.hungry,
        ),
        TownBuilding(
          id: 'plaza',
          nodeId: 'n_plaza',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'plaza_room',
          primaryArea: NeedArea.lonely,
        ),
        TownBuilding(
          id: 'bank',
          nodeId: 'n_bank',
          lockedUntilLevel: CefrLevel.a2,
          entryRoomId: 'bank_room',
          primaryArea: NeedArea.bills,
        ),
        TownBuilding(
          id: 'clinic',
          nodeId: 'n_clinic',
          lockedUntilLevel: CefrLevel.a2,
          entryRoomId: 'clinic_room',
          primaryArea: NeedArea.tired,
        ),
        TownBuilding(
          id: 'shop',
          nodeId: 'n_shop',
          lockedUntilLevel: CefrLevel.a2,
          entryRoomId: 'shop_room',
          primaryArea: null,
        ),
        TownBuilding(
          id: 'fonda',
          nodeId: 'n_fonda',
          lockedUntilLevel: CefrLevel.a2,
          entryRoomId: 'fonda_room',
          primaryArea: NeedArea.hungry,
        ),
        TownBuilding(
          id: 'workplace',
          nodeId: 'n_workplace',
          lockedUntilLevel: CefrLevel.a2,
          entryRoomId: 'workplace_room',
          primaryArea: NeedArea.bills,
        ),
      ],
    );

    // 4. Rooms with touch areas for each area's items + sign touch areas.
    List<TownTouchArea> touchAreasFor(
      String prefix,
      Iterable<TownItem> roomItems, {
      required String signId,
    }) {
      final list = <TownTouchArea>[
        TownTouchArea(id: signId, itemId: null, x: 4, y: 4, w: 20, h: 12),
      ];
      var idx = 0;
      for (final item in roomItems) {
        list.add(
          TownTouchArea(
            id: '${prefix}_${item.id}',
            itemId: item.id,
            x: 10.0 + (idx % 10) * 28,
            y: 30.0 + (idx ~/ 10) * 24,
            w: 24,
            h: 20,
          ),
        );
        idx++;
      }
      return list;
    }

    Iterable<TownItem> coreForArea(NeedArea area) =>
        items.values.where((item) => item.isCore && item.area == area);

    final shopConsumables = items.values
        .where(
          (item) =>
              item.level == CefrLevel.a2 &&
              item.situationId == 's1' &&
              !item.isCore &&
              !item.tags.contains('home_item'),
        )
        .take(3)
        .toList();
    final shopItems = <TownItem>[
      items['item_table']!,
      items['item_radio']!,
      items['item_fan']!,
      ...shopConsumables,
    ];

    final colmadoCatalog = coreForArea(NeedArea.hungry).take(6).toList();
    final fondaCatalog = items.values
        .where(
          (item) =>
              item.isCore &&
              item.area == NeedArea.hungry &&
              item.situationId == 's3',
        )
        .take(6)
        .toList();

    final rooms = <String, TownRoomLayout>{
      'home_room': TownRoomLayout(
        id: 'home_room',
        buildingId: 'home',
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 240,
        spots: const {
          'spot_table': (x: 40, y: 120),
          'spot_radio': (x: 120, y: 120),
          'spot_fan': (x: 200, y: 120),
        },
        touchAreas: touchAreasFor(
          'ta_home',
          coreForArea(NeedArea.messyHome),
          signId: 'sign_home',
        ),
        signAnchors: const [
          TownSignAnchor(
            id: 'sa_home',
            textKey: 'sign_home',
            x: 4,
            y: 4,
            w: 20,
            h: 12,
          ),
        ],
      ),
      'colmado_room': TownRoomLayout(
        id: 'colmado_room',
        buildingId: 'colmado',
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_colmado',
          coreForArea(NeedArea.hungry),
          signId: 'sign_colmado',
        ),
      ),
      'plaza_room': TownRoomLayout(
        id: 'plaza_room',
        buildingId: 'plaza',
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_plaza',
          coreForArea(NeedArea.lonely),
          signId: 'sign_plaza',
        ),
      ),
      'bank_room': TownRoomLayout(
        id: 'bank_room',
        buildingId: 'bank',
        level: CefrLevel.a2,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_bank',
          coreForArea(NeedArea.bills),
          signId: 'sign_bank',
        ),
      ),
      'clinic_room': TownRoomLayout(
        id: 'clinic_room',
        buildingId: 'clinic',
        level: CefrLevel.a2,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_clinic',
          coreForArea(NeedArea.tired),
          signId: 'sign_clinic',
        ),
      ),
      'shop_room': TownRoomLayout(
        id: 'shop_room',
        buildingId: 'shop',
        level: CefrLevel.a2,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor('ta_shop', shopItems, signId: 'sign_shop'),
      ),
      'fonda_room': TownRoomLayout(
        id: 'fonda_room',
        buildingId: 'fonda',
        level: CefrLevel.a2,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_fonda',
          coreForArea(NeedArea.hungry).where((i) => i.situationId == 's3'),
          signId: 'sign_fonda',
        ),
      ),
      'workplace_room': TownRoomLayout(
        id: 'workplace_room',
        buildingId: 'workplace',
        level: CefrLevel.a2,
        sizeW: 320,
        sizeH: 240,
        touchAreas: touchAreasFor(
          'ta_workplace',
          coreForArea(NeedArea.bills).where((i) => i.situationId == 's9'),
          signId: 'sign_workplace',
        ),
      ),
    };

    // 5. NPCs anchored to buildings.
    final appearance = CharacterAppearance(
      bodyId: 'body_1',
      skinToneId: 'tone_1',
      hairId: 'hair_1',
      hairColorId: 'hc_1',
      accentColorId: 'ac_1',
    );
    final npcs = <String, TownNpc>{
      'npc_home': TownNpc(
        id: 'npc_home',
        name: 'Elena',
        role: 'neighbor',
        level: CefrLevel.a1,
        homeBuildingId: 'home',
        appearance: appearance,
      ),
      'npc_colmado': TownNpc(
        id: 'npc_colmado',
        name: 'Rafa',
        role: 'grocer',
        level: CefrLevel.a1,
        homeBuildingId: 'colmado',
        appearance: appearance,
      ),
      'npc_plaza': TownNpc(
        id: 'npc_plaza',
        name: 'Tito',
        role: 'friend',
        level: CefrLevel.a1,
        homeBuildingId: 'plaza',
        appearance: appearance,
      ),
      'npc_bank': TownNpc(
        id: 'npc_bank',
        name: 'Carmen',
        role: 'teller',
        level: CefrLevel.a2,
        homeBuildingId: 'bank',
        appearance: appearance,
      ),
      'npc_clinic': TownNpc(
        id: 'npc_clinic',
        name: 'Dr. Sol',
        role: 'doctor',
        level: CefrLevel.a2,
        homeBuildingId: 'clinic',
        appearance: appearance,
      ),
      'npc_shop': TownNpc(
        id: 'npc_shop',
        name: 'Lola',
        role: 'merchant',
        level: CefrLevel.a2,
        homeBuildingId: 'shop',
        appearance: appearance,
      ),
      'npc_fonda': TownNpc(
        id: 'npc_fonda',
        name: 'Mateo',
        role: 'cook',
        level: CefrLevel.a2,
        homeBuildingId: 'fonda',
        appearance: appearance,
      ),
      'npc_workplace': TownNpc(
        id: 'npc_workplace',
        name: 'Sofia',
        role: 'supervisor',
        level: CefrLevel.a2,
        homeBuildingId: 'workplace',
        appearance: appearance,
      ),
    };

    // 6. Max-1-due-word dialogue rules.
    final dialogueRules = <TownDialogueRule>[
      TownDialogueRule(
        id: 'rule_greet',
        criteria: const {'event': 'greet'},
        template: 'Hello from {speaker} at {place}.',
        clipId: 'clip_greet',
      ),
      TownDialogueRule(
        id: 'rule_prompt',
        criteria: const {'event': 'prompt'},
        template: 'Find {item}.',
        clipId: 'clip_prompt',
        dueWordSlot: 'item',
      ),
      TownDialogueRule(
        id: 'rule_unrecognized',
        criteria: const {'event': 'unrecognized'},
        template: 'Repeat {item}.',
        clipId: 'clip_unrecognized',
        dueWordSlot: 'item',
      ),
      TownDialogueRule(
        id: 'rule_wrong_item',
        criteria: const {'event': 'wrong_item'},
        template: 'Is that {item}?',
        clipId: 'clip_wrong_item',
        dueWordSlot: 'item',
      ),
      TownDialogueRule(
        id: 'rule_speech_accepted',
        criteria: const {'event': 'speech_accepted'},
        template: 'Good {item}!',
        clipId: 'clip_speech_accepted',
        dueWordSlot: 'item',
      ),
      TownDialogueRule(
        id: 'rule_speech_missed',
        criteria: const {'event': 'speech_missed'},
        template: 'Here is {item}.',
        clipId: 'clip_speech_missed',
        dueWordSlot: 'item',
      ),
    ];

    // 7. Economy configuration.
    final economyConfig = TownEconomyConfig(
      itemPrices: {
        'item_table': 15,
        'item_radio': 20,
        'item_fan': 25,
        for (final c in shopConsumables) c.id: 5,
        for (final c in colmadoCatalog) c.id: 4,
        for (final c in fondaCatalog) c.id: 6,
      },
      shopCatalogByBuilding: {
        'shop': [for (final item in shopItems) item.id],
        'colmado': [for (final item in colmadoCatalog) item.id],
        'fonda': [for (final item in fondaCatalog) item.id],
      },
      homeItemCapabilities: const {
        'item_table': {'coffee_visits'},
        'item_radio': {'town_news'},
        'item_fan': {'cooling'},
      },
      buildingSituationRequirements: const {
        'bank': 's1',
        'clinic': 's1',
        'shop': 's1',
        'fonda': 's3',
        'workplace': 's9',
      },
      situationUnlockThreshold: 0.5,
    );

    final a1StoryIds = <String>[
      for (var i = 1; i <= 10; i++) 'story_a1_${_pad2(i)}',
    ];

    final sortedItemIds = items.keys.toList()..sort();
    final sortedCoreItemIds = [
      for (final id in sortedItemIds)
        if (items[id]!.isCore) id,
    ];

    return SimFixturePack._(
      layout: layout,
      items: items,
      rooms: rooms,
      npcs: npcs,
      dialogueRules: dialogueRules,
      economyConfig: economyConfig,
      a1WordIds: List<String>.unmodifiable(a1WordIds),
      a1StoryIds: List<String>.unmodifiable(a1StoryIds),
      a2WordIds: List<String>.unmodifiable(a2WordIds),
      sortedItemIds: List<String>.unmodifiable(sortedItemIds),
      sortedCoreItemIds: List<String>.unmodifiable(sortedCoreItemIds),
    );
  }

  SimFixturePack._({
    required this.layout,
    required this.items,
    required this.rooms,
    required this.npcs,
    required this.dialogueRules,
    required this.economyConfig,
    required this.a1WordIds,
    required this.a1StoryIds,
    required this.a2WordIds,
    required this.sortedItemIds,
    required this.sortedCoreItemIds,
  });

  static String _pad2(int n) => n.toString().padLeft(2, '0');
  static String _pad3(int n) => n.toString().padLeft(3, '0');

  /// Deterministic 4-letter pure-alphabetic code (`aaaa`..`zzzz`).
  static String _alphaCode(int index) {
    final c0 = (index ~/ (26 * 26 * 26)) % 26;
    final c1 = (index ~/ (26 * 26)) % 26;
    final c2 = (index ~/ 26) % 26;
    final c3 = index % 26;
    return String.fromCharCodes([97 + c0, 97 + c1, 97 + c2, 97 + c3]);
  }

  final TownEconomyConfig economyConfig;
  final List<String> a1WordIds;
  final List<String> a1StoryIds;
  final List<String> a2WordIds;
  final List<String> sortedItemIds;
  final List<String> sortedCoreItemIds;

  /// Canonical building ID serving as primary venue for [area].
  String buildingForArea(NeedArea area) => switch (area) {
    NeedArea.messyHome => 'home',
    NeedArea.hungry => 'colmado',
    NeedArea.lonely => 'plaza',
    NeedArea.bills => 'bank',
    NeedArea.tired => 'clinic',
  };

  /// NPC ID stationed at [buildingId].
  String npcForBuilding(String buildingId) => 'npc_$buildingId';

  @override
  Language get language => Language.spanish;

  @override
  final TownLayout layout;

  @override
  final Map<String, TownItem> items;

  @override
  final Map<String, TownRoomLayout> rooms;

  @override
  final Map<String, TownNpc> npcs;

  @override
  final List<TownDialogueRule> dialogueRules;

  @override
  Map<int, Map<String, String>> get countWords => const {
    1: {'default': 'uno'},
    2: {'default': 'dos'},
    3: {'default': 'tres'},
    4: {'default': 'cuatro'},
  };

  @override
  Map<String, String> get digitWords => const {
    '0': 'cero',
    '1': 'uno',
    '2': 'dos',
    '3': 'tres',
    '4': 'cuatro',
  };

  @override
  Map<String, String> get signs => const {
    'sign_home': 'Home',
    'sign_colmado': 'Corner Store',
    'sign_plaza': 'Plaza',
    'sign_bank': 'Bank',
    'sign_clinic': 'Clinic',
    'sign_shop': 'General Shop',
    'sign_fonda': 'Fonda',
    'sign_workplace': 'Workplace',
    'prompt_unrecognized': 'Repeat please',
    'prompt_wrong_item': 'Not that item',
    'option_retry': 'Retry',
    'option_confirm_wrong': 'Confirm',
  };
}
