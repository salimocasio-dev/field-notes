import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

class _MemKv implements KeyValueStore {
  final _v = <String, String>{};
  @override
  String? read(String key) => _v[key];
  @override
  Future<void> write(String key, String value) async => _v[key] = value;
}

class _LevelStore implements ProgressStore, LevelProgressStore {
  _LevelStore(TestClock clock) : _inner = PalabrasStore(_MemKv(), clock);
  final PalabrasStore _inner;
  String _cefr = 'A1';
  bool _a1Done = false;

  @override
  String get cefrLevel => _cefr;

  @override
  bool get a1Done => _a1Done;

  @override
  void markA1Done() {
    _a1Done = true;
    if (_cefr == 'A1') {
      _cefr = 'A2';
    }
  }

  void setLevelDirect(String cefr, {bool a1Done = false}) {
    _cefr = cefr;
    _a1Done = a1Done;
  }

  @override
  void add(String wordOrGoal) => _inner.add(wordOrGoal);
  @override
  List<String> get added => _inner.added;
  @override
  void addMinutes(double m) => _inner.addMinutes(m);
  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => _inner.answer(w, skill, ok: ok, ms: ms, intro: intro);
  @override
  Stream<void> get changes => _inner.changes;
  @override
  List<String> due(Skill skill, {int? at}) => _inner.due(skill, at: at);
  @override
  String export() => _inner.export();
  @override
  bool hasRead(String id) => _inner.hasRead(id);
  @override
  WordRecord heard(String w) => _inner.heard(w);
  @override
  void import(String json) => _inner.import(json);
  @override
  Map<String, dynamic>? get levelResult => null;
  @override
  void listened(String id) => _inner.listened(id);
  @override
  void markRead(String id) => _inner.markRead(id);
  @override
  double get minutes => _inner.minutes;
  @override
  bool openForSpeaking(String w) => _inner.openForSpeaking(w);
  @override
  bool played(String id) => _inner.played(id);
  @override
  void presume(List<String> words, List<String> stories, List<Object?> log) =>
      _inner.presume(words, stories, log);
  @override
  Map<String, dynamic> get raw => _inner.raw;
  @override
  void reset() => _inner.reset();
  @override
  void setSetting(String key, Object value) => _inner.setSetting(key, value);
  @override
  Object? setting(String key) => _inner.setting(key);
  @override
  StoryRecord? story(String id) => _inner.story(id);
  @override
  void storyFinished(StoryResult r) => _inner.storyFinished(r);
  @override
  int get streak => _inner.streak;
  @override
  WordRecord? word(String w) => _inner.word(w);
  @override
  Iterable<WordRecord> get words => _inner.words;
}

TestPack _buildA1KidPack({
  List<TownDialogueRule>? rules,
  Map<String, TownNpc>? npcs,
  List<TownBuilding>? extraBuildings,
  Map<String, TownRoomLayout>? extraRooms,
  Map<String, TownItem>? extraItems,
}) {
  TownTouchArea ta(String id, String itemId, double x) =>
      TownTouchArea(id: id, itemId: itemId, x: x, y: 20, w: 30, h: 30);

  TownItem stageItem(
    String id,
    String stage, {
    bool core = true,
    NeedArea? area,
    String? lemma,
    Map<String, String>? forms,
    List<String> synonyms = const [],
    SpeakingTier tier = SpeakingTier.active,
  }) => tItem(
    id,
    lemma: lemma ?? id,
    core: core,
    area: area,
    tier: tier,
    tags: {'stage:$stage', 'countable'},
    forms:
        forms ??
        {
          'singular': lemma ?? id,
          'plural': '${lemma ?? id}s',
          'clipId': 'clip_$id',
        },
    synonyms: synonyms,
  );

  final items = <String, TownItem>{
    // Stage a1_1 (4 core items -> 3/4 = 75% unlocks a1_2)
    'puerta': stageItem('puerta', 'a1_1', area: NeedArea.tired),
    'mesa': stageItem('mesa', 'a1_1', area: NeedArea.messyHome),
    'silla': stageItem('silla', 'a1_1', area: NeedArea.tired),
    'agua': stageItem(
      'agua',
      'a1_1',
      area: NeedArea.hungry,
      forms: const {
        'singular': 'agua',
        'plural': 'aguas',
        'clipId': 'clip_agua',
      },
      synonyms: const ['liquido'],
    ),
    'luz_a1': stageItem('luz_a1', 'a1_1', core: false, area: NeedArea.bills),
    'factura_core': stageItem('factura_core', 'a1_1', area: NeedArea.bills),

    // Stage a1_2 (4 core items in town_park -> 3/4 = 75% unlocks a1_3)
    'arbol': stageItem('arbol', 'a1_2', area: NeedArea.lonely),
    'flor': stageItem('flor', 'a1_2', area: NeedArea.lonely),
    'perro': stageItem('perro', 'a1_2', area: NeedArea.lonely),
    'gato': stageItem('gato', 'a1_2', area: NeedArea.lonely),

    // Stage a1_3 (in town_beach)
    'arena': stageItem('arena', 'a1_3', area: NeedArea.lonely),
    'mar': stageItem('mar', 'a1_3', area: NeedArea.lonely),

    // Stage a1_10 (tests natural sort a1_2 < a1_10)
    'fiesta': stageItem('fiesta', 'a1_10', area: NeedArea.lonely),

    // A2 items
    'llave_casa': TownItem(
      id: 'llave_casa',
      lemma: 'llave',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      situationId: 's1',
      area: NeedArea.bills,
      isCore: true,
      forms: const {'singular': 'llave', 'clipId': 'clip_llave'},
    ),
    ...?extraItems,
  };

  final buildings = <TownBuilding>[
    TownBuilding(
      id: 'home',
      nodeId: 'n_home',
      lockedUntilLevel: CefrLevel.a1,
      entryRoomId: 'home_room',
      primaryArea: NeedArea.bills,
    ),
    TownBuilding(
      id: 'family_house',
      nodeId: 'n_family_house',
      lockedUntilLevel: CefrLevel.a1,
      entryRoomId: 'family_house_front',
      primaryArea: NeedArea.lonely,
    ),
    TownBuilding(
      id: 'town_park',
      nodeId: 'n_town_park',
      lockedUntilLevel: CefrLevel.a1,
      entryRoomId: 'park_path',
      primaryArea: NeedArea.lonely,
    ),
    TownBuilding(
      id: 'town_beach',
      nodeId: 'n_town_beach',
      lockedUntilLevel: CefrLevel.a1,
      entryRoomId: 'beach_shore',
      primaryArea: NeedArea.lonely,
    ),
    TownBuilding(
      id: 'diner',
      nodeId: 'n_diner',
      lockedUntilLevel: CefrLevel.a1,
      unlockWords: const ['agua'],
      entryRoomId: 'diner_room',
      primaryArea: NeedArea.hungry,
    ),
    TownBuilding(
      id: 'town_fort',
      nodeId: 'n_town_fort',
      lockedUntilLevel: CefrLevel.a1,
      entryRoomId: 'fort_wall',
      primaryArea: NeedArea.lonely,
    ),
    ...?extraBuildings,
  ];

  final rooms = <String, TownRoomLayout>{
    'home_room': TownRoomLayout(
      id: 'home_room',
      buildingId: 'home',
      level: CefrLevel.a2,
      sizeW: 200,
      sizeH: 200,
      touchAreas: [ta('ta_llave', 'llave_casa', 10)],
    ),
    'family_house_front': TownRoomLayout(
      id: 'family_house_front',
      buildingId: 'family_house',
      level: CefrLevel.a1,
      sizeW: 200,
      sizeH: 200,
      spots: const {'mama_spot': (x: 40, y: 120)},
      touchAreas: [
        ta('ta_puerta', 'puerta', 10),
        ta('ta_mesa', 'mesa', 50),
        ta('ta_silla', 'silla', 90),
        ta('ta_agua', 'agua', 130),
        ta('ta_factura', 'factura_core', 170),
      ],
    ),
    'park_path': TownRoomLayout(
      id: 'park_path',
      buildingId: 'town_park',
      level: CefrLevel.a1,
      sizeW: 200,
      sizeH: 200,
      touchAreas: [
        ta('ta_arbol', 'arbol', 10),
        ta('ta_flor', 'flor', 50),
        ta('ta_perro', 'perro', 90),
        ta('ta_gato', 'gato', 130),
      ],
    ),
    'beach_shore': TownRoomLayout(
      id: 'beach_shore',
      buildingId: 'town_beach',
      level: CefrLevel.a1,
      sizeW: 200,
      sizeH: 200,
      touchAreas: [ta('ta_arena', 'arena', 10), ta('ta_mar', 'mar', 50)],
    ),
    'diner_room': TownRoomLayout(
      id: 'diner_room',
      buildingId: 'diner',
      level: CefrLevel.a1,
      sizeW: 200,
      sizeH: 200,
      touchAreas: [ta('ta_agua_diner', 'agua', 10)],
    ),
    'fort_wall': TownRoomLayout(
      id: 'fort_wall',
      buildingId: 'town_fort',
      level: CefrLevel.a1,
      sizeW: 200,
      sizeH: 200,
      touchAreas: [ta('ta_fiesta', 'fiesta', 10)],
    ),
    ...?extraRooms,
  };

  return TestPack(
    language: Language.spanish,
    layout: TownLayout(
      nodes: const [
        TownNode(id: 'n_home', x: 0, y: 0),
        TownNode(id: 'n_family_house', x: 10, y: 0),
        TownNode(id: 'n_town_park', x: 20, y: 0),
        TownNode(id: 'n_town_beach', x: 30, y: 0),
        TownNode(id: 'n_diner', x: 40, y: 0),
        TownNode(id: 'n_town_fort', x: 50, y: 0),
      ],
      streets: [
        TownStreet(
          id: 'st_fh_home',
          fromNodeId: 'n_family_house',
          toNodeId: 'n_home',
        ),
        TownStreet(
          id: 'st_fh_park',
          fromNodeId: 'n_family_house',
          toNodeId: 'n_town_park',
        ),
        TownStreet(
          id: 'st_park_beach',
          fromNodeId: 'n_town_park',
          toNodeId: 'n_town_beach',
        ),
        TownStreet(
          id: 'st_fh_diner',
          fromNodeId: 'n_family_house',
          toNodeId: 'n_diner',
        ),
        TownStreet(
          id: 'st_beach_fort',
          fromNodeId: 'n_town_beach',
          toNodeId: 'n_town_fort',
        ),
      ],
      buildings: buildings,
    ),
    items: items,
    rooms: rooms,
    npcs:
        npcs ??
        {
          'mama': TownNpc(
            id: 'mama',
            name: 'Mamá',
            role: 'mother',
            level: CefrLevel.a1,
            homeBuildingId: 'family_house',
            appearance: testApp(),
          ),
          'duena': TownNpc(
            id: 'duena',
            name: 'Doña Carmen',
            role: 'landlord',
            level: CefrLevel.a2,
            homeBuildingId: 'home',
            appearance: testApp(),
          ),
        },
    dialogueRules:
        rules ??
        [
          tRule(
            'poke_safe_1',
            '¡Aquí estoy contigo!',
            criteria: const {'event': 'poke', 'speaker': 'mama', 'level': 'a1'},
            clipId: 'clip_poke_1',
          ),
          tRule(
            'poke_safe_2',
            'Mira alrededor con calma.',
            criteria: const {
              'event': 'warm_poke',
              'speaker': 'mama',
              'level': 'a1',
            },
            clipId: 'clip_poke_2',
          ),
          tRule(
            'poke_pet_name',
            'Mi amor, sigue así.',
            criteria: const {
              'event': 'poke',
              'speaker': 'mama',
              'petName': true,
            },
            clipId: 'clip_pet',
          ),
          tRule(
            'poke_dating',
            'Vamos a salir esta noche.',
            criteria: const {
              'event': 'warm_poke',
              'speaker': 'mama',
              'dating': true,
            },
            clipId: 'clip_dating',
          ),
          tRule(
            'mama_intro',
            'Mira, aquí está {item:singular}.',
            criteria: const {
              'event': 'intro',
              'speaker': 'mama',
              'level': 'a1',
            },
            clipId: 'clip_intro',
            dueWordSlot: 'item',
          ),
          tRule(
            'mama_listen',
            '¿Dónde está {item:singular}?',
            criteria: const {
              'event': 'prompt',
              'speaker': 'mama',
              'level': 'a1',
              'promptKind': 'listening',
            },
            clipId: 'clip_listen',
            dueWordSlot: 'item',
          ),
          tRule(
            'mama_speak',
            '¿Qué es esto?',
            criteria: const {
              'event': 'prompt',
              'speaker': 'mama',
              'level': 'a1',
              'promptKind': 'speaking',
            },
            clipId: 'clip_speak',
            dueWordSlot: 'item',
          ),
          tRule(
            'stage_2_greet',
            '¡Qué lindo el parque en etapa 2!',
            criteria: const {
              'event': 'greet',
              'speaker': 'mama',
              'a1Stage': 'a1_2',
            },
            clipId: 'clip_stage2_greet',
          ),
        ],
  );
}

TestPack _buildWordKeyPack({List<TownDialogueRule> rules = const []}) {
  TownRoomLayout room(String building, String item) => TownRoomLayout(
    id: '${building}_room',
    buildingId: building,
    level: CefrLevel.a1,
    sizeW: 200,
    sizeH: 200,
    touchAreas: [
      TownTouchArea(id: 'prop', itemId: item, x: 0, y: 0, w: 20, h: 20),
    ],
  );

  return TestPack(
    language: Language.spanish,
    layout: esPack().layout,
    dialogueRules: rules,
    items: {
      'item_bed': tItem(
        'item_bed',
        lemma: 'cama',
        area: NeedArea.tired,
        core: true,
      ),
      'item_table': tItem('item_table', lemma: 'mesa'),
      'item_chair': tItem('item_chair', lemma: 'silla'),
      'item_park_bench': tItem('item_park_bench', lemma: 'banco'),
      'item_bank': tItem('item_bank', lemma: 'banco'),
    },
    rooms: {
      'home_room': room('home', 'item_bed'),
      'colmado_room': room('colmado', 'item_park_bench'),
    },
  );
}

void main() {
  group('Canonical word progress', () {
    late TestPack pack;
    late TestClock clock;
    late PalabrasStore progress;
    late TownWorldEngine engine;

    TownWorldEngine makeEngine(ProgressStore store) {
      final engine = TownWorldEngine(
        pack: pack,
        progress: store,
        clock: clock,
        rng: Mulberry32(1),
      );
      addTearDown(engine.dispose);
      return engine;
    }

    setUp(() {
      pack = _buildWordKeyPack();
      clock = TestClock();
      progress = PalabrasStore(_MemKv(), clock);
      engine = makeEngine(progress);
    });

    void expectOnlyCama() {
      expect(progress.words.map((word) => word.w), ['cama']);
      expect(progress.word('item_bed'), isNull);
    }

    test('an A1 intro and ear recheck save cama through a full Town day', () {
      final intro = engine.startA1ExtraIntroPrompt();
      expect(intro?.dueWordId, 'item_bed');
      final introPick = engine.dispatch(const SubmitListeningPick('item_bed'));
      expect(
        introPick,
        const TownListeningOutcomeEvent(
          targetWordId: 'item_bed',
          pickedItemId: 'item_bed',
          correct: true,
        ),
      );
      expectOnlyCama();
      expect(progress.isMet('cama'), isTrue);
      expect(progress.needsSessionRecheck('cama'), isTrue);
      expect(progress.word('cama')!.ear.n, 0);

      final recheck = engine.startA1SessionRecheckPrompt();
      expect(recheck?.dueWordId, 'item_bed');
      final recheckPick = engine.dispatch(
        const SubmitListeningPick('item_bed'),
      );
      expect((recheckPick as TownListeningOutcomeEvent).correct, isTrue);
      expectOnlyCama();
      expect(progress.needsSessionRecheck('cama'), isFalse);
      expect(progress.word('cama')!.ear.bien, 1);
      expect(progress.word('cama')!.mouth.n, 0);

      engine.dispatch(const CompleteStop(countsAsNeed: false));
      engine.dispatch(const TravelTo('colmado'));
      final benchIntro = engine.startA1ExtraIntroPrompt();
      expect(benchIntro?.dueWordId, 'item_park_bench');
      final benchPick = engine.dispatch(
        const SubmitListeningPick('item_park_bench'),
      );
      expect((benchPick as TownListeningOutcomeEvent).correct, isTrue);
      engine.dispatch(const CompleteStop(countsAsNeed: false));
      engine.dispatch(const TravelTo('home'));
      engine.recordWordMet('item_table');
      engine.dispatch(const CompleteStop(countsAsNeed: false));
      engine.dispatch(const CompleteStop(countsAsNeed: false));
      expect(engine.state.timeBlock, TownTimeBlock.night);
      expect(engine.dispatch(const SleepAtHome()), isA<TownDayAdvancedEvent>());
      expect(engine.state.townDay, 2);
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      final saved = (progress.raw['palabras'] as Map).keys.toSet();
      expect(saved, {'cama', 'banco', 'mesa'});
      expect(saved.intersection(pack.items.keys.toSet()), isEmpty);
    });

    test('legacy ProgressStore intro answers also grade cama', () {
      final legacy = _LevelStore(clock);
      final legacyEngine = makeEngine(legacy);
      expect(legacyEngine.startA1ExtraIntroPrompt()?.dueWordId, 'item_bed');
      final pick = legacyEngine.dispatch(const SubmitListeningPick('item_bed'));
      expect((pick as TownListeningOutcomeEvent).correct, isTrue);
      expect(legacy.words.map((word) => word.w), ['cama']);
      expect(legacy.word('item_bed'), isNull);
      expect(legacy.word('cama')!.ear.bien, 1);
      expect(isA1ItemMet(legacy, pack.items['item_bed']!), isTrue);
    });

    test('Town mouth grade shares the Classic cama record and preserves its ear grade', () {
      progress.answer('cama', Skill.ear, ok: true);
      final before = progress.word('cama')!.ear.toJson();

      final prompt = engine.startSpeakingChallenge(targetWordId: 'item_bed');
      expect(prompt.dueWordId, 'item_bed');
      final outcome = say(engine, ['cama']);
      expect(outcome.kind, TownSpeechOutcomeKind.accepted);
      expect(outcome.targetWordId, 'item_bed');
      expectOnlyCama();
      expect(progress.word('cama')!.mouth.bien, 1);
      expect(progress.word('cama')!.ear.toJson(), before);
    });

    test(
      'confirming a wrong item grades only the intended cama mouth skill',
      () {
        engine.startSpeakingChallenge(
          targetWordId: 'item_bed',
          sceneItemIds: ['item_bed', 'item_table'],
        );
        final wrong = say(engine, ['mesa']);
        expect(wrong.kind, TownSpeechOutcomeKind.wrongValidItem);
        expect(wrong.matchedItemId, 'item_table');
        expect(progress.words, isEmpty);
        final outcome = engine.dispatch(
          const SubmitListeningPick(kWrongItemConfirmOptionId),
        ) as TownSpeechOutcomeEvent;
        expect(outcome.kind, TownSpeechOutcomeKind.missed);
        expect(outcome.targetWordId, 'item_bed');
        expect(outcome.matchedItemId, 'item_table');
        expectOnlyCama();
        expect(progress.word('cama')!.mouth.n, 1);
        expect(progress.word('cama')!.mouth.bien, 0);
        expect(progress.word('cama')!.ear.n, 0);
        expect(progress.word('mesa'), isNull);
      },
    );

    for (final remembered in [true, false]) {
      test('${remembered ? 'remembered' : 'missed'} plan grades cama ear', () {
        progress.answer('cama', Skill.ear, ok: false, intro: true);
        clock.advanceDays(1);
        expect(progress.due(Skill.ear, at: clock.nowMs()), ['cama']);
        final before = progress.word('cama')!.ear.n;

        final scheduled = engine.dispatch(
          const SchedulePlan(
            wordId: 'item_bed',
            buildingId: 'colmado',
            kind: TownPlanKind.laterToday,
          ),
        ) as TownPlanScheduledEvent;
        expect(scheduled.plan.wordId, 'item_bed');
        engine.dispatch(const CompleteStop(countsAsNeed: false));
        if (remembered) {
          engine.dispatch(const TravelTo('colmado'));
        } else {
          engine.dispatch(const CompleteStop(countsAsNeed: false));
        }
        final resolved = engine.lastResolvedPlans.single;
        expect(resolved.plan.wordId, 'item_bed');
        expect(resolved.remembered, remembered);
        expect(resolved.gradedOnRealClock, isTrue);
        expectOnlyCama();
        expect(progress.word('cama')!.ear.n, before + 1);
        expect(progress.word('cama')!.ear.bien, remembered ? 1 : 0);
        expect(progress.word('cama')!.mouth.n, 0);
        expect(engine.exportSave().worldFlags['world.gradedPlanWordsToday'], [
          'cama',
        ]);
      });
    }

    test('banco due review prefers the room item, then the lowest ID', () {
      // Both the pack order and the preferred room item put the bench first.
      expect(
        pack.items.keys.where((id) => pack.items[id]!.progressKey == 'banco'),
        ['item_park_bench', 'item_bank'],
      );
      progress.answer('banco', Skill.ear, ok: false, intro: true);
      clock.advanceMs(15 * 60000);
      final fallback = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(fallback?.dueWordId, 'item_bank');

      engine.dispatch(const TravelTo('colmado'));
      final local = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(local?.dueWordId, 'item_park_bench');
      final pick = engine.dispatch(
        const SubmitListeningPick('item_park_bench'),
      );
      expect((pick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.words.map((word) => word.w), ['banco']);
      expect(progress.word('banco')!.ear.bien, 1);
    });

    test('dialogue counts shared saved words once and ignores stale IDs', () {
      pack = _buildWordKeyPack(
        rules: [
          tRule(
            'bench_line',
            'Preferred line about {item}.',
            criteria: const {
              'event': 'prompt',
              'itemId': 'item_park_bench',
              'lineWordIds': ['item_bank', 'item_bed'],
            },
            dueWordSlot: 'item',
          ),
          tRule(
            'fallback',
            'Short line about {item}.',
            criteria: const {'event': 'prompt'},
            dueWordSlot: 'item',
          ),
        ],
      );
      engine = makeEngine(progress);
      progress.answer('banco', Skill.ear, ok: false, intro: true);
      progress.answer('item_bed', Skill.ear, ok: false, intro: true);
      clock.advanceMs(15 * 60000);

      void startBench() {
        engine.startListeningChallenge(
          targetWordId: 'item_park_bench',
          lineWordIds: const ['item_bank'],
        );
      }

      startBench();
      expect(
        (engine.dispatch(const RepeatPrompt()) as TownDialogueEvent).ruleId,
        'bench_line',
      );
      progress.answer('cama', Skill.ear, ok: false, intro: true);
      clock.advanceMs(15 * 60000);
      startBench();
      expect(
        (engine.dispatch(const RepeatPrompt()) as TownDialogueEvent).ruleId,
        'fallback',
      );
    });

    test(
      'public recordWordMet resolves item IDs and leaves raw words as supplied',
      () {
        engine.recordWordMet('item_bed');
        expectOnlyCama();
        expect(progress.isMet('cama'), isTrue);
        expect(itemWordKeys(pack.items['item_bed']!), ['cama']);
        engine.recordWordMet('Raw word');
        expect(progress.isMet('Raw word'), isTrue);
        expect(progress.words.map((word) => word.w), ['cama', 'Raw word']);
      },
    );
  });

  group('1. Life stage, persistence, A1 Kid -> A2 Adult move-out', () {
    test('starts at family_house in a1_kid, locks adult home at A1, persists flags, and moves out to home at A2', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(
        pack: pack,
        economy: const TownEconomyConfig(
          homeItemCapabilities: {
            'mesa': {'cook'},
          },
        ),
        money: 50,
      );

      expect(engine.lifeStage, kTownLifeStageKid);
      expect(engine.movedOut, isFalse);
      expect(engine.isA1KidMode, isTrue);
      expect(engine.a1Stage, 'a1_1');
      expect(engine.activeHomeBuildingId, 'family_house');
      expect(engine.companionNpc?.id, 'mama');
      expect(engine.state.currentBuildingId, 'family_house');
      expect(engine.state.currentRoomId, 'family_house_front');

      // Adult home is locked at A1.
      expect(engine.isBuildingUnlocked('home'), isFalse);
      expect(engine.state.unlockedBuildingIds, contains('family_house'));
      expect(engine.state.unlockedBuildingIds, isNot(contains('home')));
      expect(
        engine.dispatch(const TravelTo('home')),
        const TownNoOpEvent(reason: 'building_locked'),
      );

      // SleepAtHome works at family_house while in a1_kid.
      final slept = engine.dispatch(const SleepAtHome());
      expect(
        slept,
        const TownDayAdvancedEvent(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
          passedOut: false,
        ),
      );

      // Round-trip save JSON preserves lifeStage, movedOut, a1Stage.
      final save = engine.exportSave();
      expect(save.worldFlags['lifeStage'], 'a1_kid');
      expect(save.worldFlags['movedOut'], isFalse);
      expect(save.worldFlags['a1Stage'], 'a1_1');

      final roundTripped = TownSave.fromJson(
        jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>,
      );
      final restored = mkEngine(
        clock,
        progress,
        pack: pack,
        save: roundTripped,
      );
      expect(restored.lifeStage, 'a1_kid');
      expect(restored.movedOut, isFalse);
      expect(restored.a1Stage, 'a1_1');
      expect(restored.activeHomeBuildingId, 'family_house');

      // Advance to A2 via markA1Done / setCefr('A2'): adult home unlocks!
      progress.setCefr('A2', a1Done: true);
      restored.syncClock();
      expect(restored.isBuildingUnlocked('home'), isTrue);
      expect(
        restored.lifeStage,
        'a1_kid',
      ); // Not moved out until TravelTo('home')!

      // TravelTo('home') transitions lifeStage -> a2_adult and movedOut -> true.
      final moved = restored.dispatch(const TravelTo('home'));
      expect(
        moved,
        const TownTravelledEvent(
          fromBuildingId: 'family_house',
          toBuildingId: 'home',
          roomId: 'home_room',
          routeStreetIds: ['st_fh_home'],
        ),
      );
      expect(restored.lifeStage, kTownLifeStageAdult);
      expect(restored.movedOut, isTrue);
      expect(restored.isA1KidMode, isFalse);
      expect(restored.activeHomeBuildingId, 'home');

      // family_house stays unlocked & visitable without reverting lifeStage!
      expect(restored.isBuildingUnlocked('family_house'), isTrue);
      final visitFamily = restored.dispatch(const TravelTo('family_house'));
      expect(visitFamily, isA<TownTravelledEvent>());
      expect(restored.lifeStage, kTownLifeStageAdult);
      expect(restored.movedOut, isTrue);
      // SleepAtHome rejects family_house once moved out, and works at home.
      expect(
        restored.dispatch(const SleepAtHome()),
        const TownNoOpEvent(reason: 'not_at_home'),
      );
      restored.dispatch(const TravelTo('home'));
      expect(
        restored.dispatch(const SleepAtHome()),
        isA<TownDayAdvancedEvent>(),
      );

      final adultSave = restored.exportSave();
      expect(adultSave.worldFlags['lifeStage'], 'a2_adult');
      expect(adultSave.worldFlags['movedOut'], isTrue);
    });

    test('resolveLearnerLevel honors LevelProgressStore and isWordKnown handles non-TownProgressStore', () {
      final clock = TestClock();
      final store = _LevelStore(clock);
      expect(resolveLearnerLevel(store), CefrLevel.a1);
      store.setLevelDirect('A2', a1Done: true);
      expect(resolveLearnerLevel(store), CefrLevel.a2);

      // Passive heard does NOT make word known.
      store.heard('agua');
      expect(isWordKnown(store, 'agua'), isFalse);

      // ear.bien > 0 makes word known even without TownProgressStore.
      store.answer('agua', Skill.ear, ok: true);
      expect(isWordKnown(store, 'agua'), isTrue);

      // presume sets ear.presunta != null -> known without TownProgressStore.
      store.presume(['puerta'], const [], const []);
      expect(isWordKnown(store, 'puerta'), isTrue);
    });
  });

  group('2. NeedArea.bills suppression in a1_kid', () {
    test('suppresses NeedArea.bills in areaNeeds, buildingNeeds, inspectNeeds, and slump rollover until moved to a2_adult', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      // Make core bills word 'factura_core' met and due.
      dueWord(progress, clock, 'factura_core', skill: Skill.ear);
      engine.syncClock();

      expect(engine.state.areaNeeds[NeedArea.bills], NeedSeverity.none);
      expect(
        engine.state.buildingNeeds.values.expand((s) => s),
        isNot(contains(NeedArea.bills)),
      );
      final report = engine.inspectNeeds();
      expect(report.areaNeeds[NeedArea.bills], NeedSeverity.none);
      expect(report.hasAnyNeed, isFalse);

      // Skipping days with only bills due never escalates slump in a1_kid!
      clock.advanceDays(3);
      engine.syncClock();
      expect(engine.slumpLevel, 0);

      // Graduate to A2 and move to adult 'home' -> bills immediately restored!
      progress.setCefr('A2', a1Done: true);
      engine.syncClock();
      engine.dispatch(const TravelTo('home'));
      expect(engine.lifeStage, 'a2_adult');
      expect(engine.state.areaNeeds[NeedArea.bills], NeedSeverity.high);
      expect(engine.state.buildingNeeds['home'], contains(NeedArea.bills));
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
    });
  });

  group('3. Word-gated A1 stage unlocking and building unlockWords', () {
    test('natural stage ordering, 75% core met gate, passive heard ignored, sequential gate, and unlockWords', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      expect(engine.a1Stages.map((s) => s.id).toList(), [
        'a1_1',
        'a1_2',
        'a1_3',
        'a1_10',
      ]);
      expect(engine.unlockedA1Stages, {'a1_1'});
      expect(engine.isA1StageUnlocked('a1_1'), isTrue);
      expect(engine.isA1StageUnlocked('a1_2'), isFalse);
      expect(engine.isBuildingUnlocked('town_park'), isFalse);
      expect(engine.isBuildingUnlocked('town_beach'), isFalse);
      expect(
        engine.isBuildingUnlocked('diner'),
        isFalse,
      ); // unlockWords: ['agua']

      // Passive heard on all a1_1 items does NOT unlock a1_2 or diner.
      for (final id in ['puerta', 'mesa', 'silla', 'agua']) {
        progress.heard(pack.items[id]!.progressKey);
      }
      engine.syncClock();
      expect(engine.unlockedA1Stages, {'a1_1'});
      expect(engine.isBuildingUnlocked('town_park'), isFalse);
      expect(engine.isBuildingUnlocked('diner'), isFalse);

      // Note: a1_1 has 5 core items (puerta, mesa, silla, agua, factura_core).
      // 3/5 = 60% < 75% stays locked; 4/5 = 80% >= 75% unlocks a1_2!
      engine.recordWordMet('puerta');
      engine.recordWordMet('mesa');
      engine.recordWordMet('silla');
      expect(engine.unlockedA1Stages, {'a1_1'});
      expect(engine.isBuildingUnlocked('town_park'), isFalse);

      // Even if a1_2 items are met early, a1_3 stays locked until a1_2 unlocks.
      engine.recordWordMet('arbol');
      engine.recordWordMet('flor');
      engine.recordWordMet('perro');
      expect(engine.unlockedA1Stages, {'a1_1'});
      expect(engine.isBuildingUnlocked('town_beach'), isFalse);

      // Meet 4th core item in a1_1 ('agua') -> 4/5 = 80% >= 75% unlocks a1_2,
      // AND since a1_2 already has 3/4 = 75%, a1_3 unlocks sequentially too!
      engine.recordWordMet('agua');
      expect(engine.unlockedA1Stages, {'a1_1', 'a1_2', 'a1_3'});
      expect(engine.a1Stage, 'a1_3');
      expect(engine.exportSave().worldFlags['a1Stage'], 'a1_3');
      expect(engine.isBuildingUnlocked('town_park'), isTrue);
      expect(engine.isBuildingUnlocked('town_beach'), isTrue);
      expect(engine.isBuildingUnlocked('town_fort'), isFalse);

      // diner requires unlockWords: ['agua'] to be KNOWN (not just recheck pending).
      expect(isWordKnown(progress, 'agua', pack: pack), isFalse);
      expect(engine.isBuildingUnlocked('diner'), isFalse);
      progress.answer('agua', Skill.ear, ok: true);
      engine.syncClock();
      expect(engine.isBuildingUnlocked('diner'), isTrue);
    });

    test(
      'exact 75% threshold (2/4 locked, 3/4 unlocked) and graduation readiness',
      () {
        final pack = _buildA1KidPack();
        // Remove factura_core so a1_1 has 4 core items exact.
        final trimmedItems = Map<String, TownItem>.from(pack.items)
          ..remove('factura_core');
        final trimmedPack = TestPack(
          language: pack.language,
          layout: pack.layout,
          items: trimmedItems,
          rooms: pack.rooms,
          npcs: pack.npcs,
          dialogueRules: pack.dialogueRules,
        );
        final (:clock, :progress, :engine) = mkEnv(pack: trimmedPack);

        engine.recordWordMet('puerta');
        engine.recordWordMet('mesa');
        expect(engine.unlockedA1Stages, {'a1_1'}); // 2/4 = 50%

        engine.recordWordMet('silla');
        expect(engine.unlockedA1Stages, {'a1_1', 'a1_2'}); // 3/4 = 75%
        expect(engine.a1Stage, 'a1_2');
        expect(engine.isA1GraduationReady, isFalse);

        for (final id in [
          'agua',
          'arbol',
          'flor',
          'perro',
          'gato',
          'arena',
          'mar',
          'fiesta',
        ]) {
          engine.recordWordMet(id);
        }
        expect(engine.isA1GraduationReady, isTrue);
      },
    );
  });

  group('4. Strict A1 Quiet mode guards', () {
    test('allowQuietBubbles is always false at A1, startQuietBubblePrompt returns null, and SubmitQuietBubble rejects with zero progress mutation', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(
        pack: pack,
        quiet: true,
        interaction: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'mama': [
              TownPromptOption(id: 'q1', label: 'Sí'),
              TownPromptOption(id: 'q2', label: 'No'),
            ],
          },
        ),
      );

      final listening = engine.startListeningChallenge(
        targetWordId: 'puerta',
        speakerId: 'mama',
      );
      expect(listening.allowQuietBubbles, isFalse);

      final speakingRedirect = engine.startSpeakingChallenge(
        targetWordId: 'puerta',
        speakerId: 'mama',
      );
      expect(speakingRedirect.kind, TownPromptKind.listening);
      expect(speakingRedirect.allowQuietBubbles, isFalse);

      expect(
        engine.startQuietBubblePrompt(
          speakerId: 'mama',
          promptText: '¿Cómo estás?',
          options: const [
            TownPromptOption(id: 'q1', label: 'Bien'),
            TownPromptOption(id: 'q2', label: 'Mal'),
          ],
        ),
        isNull,
      );

      engine.dispatch(const WalkAway());
      progress.clearLogs();
      expect(
        engine.dispatch(const SubmitQuietBubble('q1')),
        const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1'),
      );
      expectNoProgress(progress);

      // Even with no warm-poke rules, TapPerson in Quiet mode never opens quietChoice at A1.
      final noPokePack = TestPack(
        language: pack.language,
        layout: pack.layout,
        items: pack.items,
        rooms: pack.rooms,
        npcs: pack.npcs,
        dialogueRules: [
          tRule(
            'greet_mama',
            '¡Hola!',
            criteria: const {'event': 'greet', 'speaker': 'mama'},
          ),
        ],
      );
      final env2 = mkEnv(
        pack: noPokePack,
        quiet: true,
        interaction: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'mama': [
              TownPromptOption(id: 'q1', label: 'Sí'),
              TownPromptOption(id: 'q2', label: 'No'),
            ],
          },
        ),
      );
      final tap = env2.engine.dispatch(const TapPerson('mama'));
      expect(tap, isA<TownDialogueEvent>());
      expect(env2.engine.state.activePrompt, isNull);
    });
  });

  group('5. Companion TapPerson warm-poke & anti-spoiler guards', () {
    test('companion follows on outings, fires safe warm-poke without mutating progress or spoiling dueWordId, and excludes petName/dating', () {
      final pack = _buildA1KidPack(
        rules: [
          tRule(
            'poke_spoils_lemma',
            'Mira el agua fresca.',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
          ),
          tRule(
            'poke_spoils_plural',
            'Toma dos aguas.',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
          ),
          tRule(
            'poke_spoils_synonym',
            'Es un líquido claro.',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
          ),
          tRule(
            'poke_pet',
            'Mi amor, ven.',
            criteria: const {
              'event': 'poke',
              'speaker': 'mama',
              'petName': true,
            },
          ),
          tRule(
            'poke_dating',
            'Cena romántica.',
            criteria: const {
              'event': 'warm_poke',
              'speaker': 'mama',
              'dating': true,
            },
          ),
          tRule(
            'poke_safe',
            '¡Estoy contigo, tú puedes!',
            criteria: const {'event': 'warm_poke', 'speaker': 'mama'},
            clipId: 'clip_safe_poke',
          ),
        ],
      );
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      // Unlock a1_2 and travel to town_park: mama is NOT homeBuildingId=town_park,
      // yet TapPerson('mama') succeeds because she is the companion!
      for (final id in ['puerta', 'mesa', 'silla', 'agua', 'factura_core']) {
        engine.recordWordMet(id);
      }
      expect(
        engine.dispatch(const TravelTo('town_park')),
        isA<TownTravelledEvent>(),
      );

      // Start an active listening prompt on 'agua'.
      final prompt = engine.startListeningChallenge(
        targetWordId: 'agua',
        speakerId: 'mama',
      );
      progress.clearLogs();

      // TapPerson('mama') picks only poke_safe (ignoring lemma, plural, synonym, petName, dating)
      // and leaves activePrompt & progress untouched!
      final poke = engine.dispatch(const TapPerson('mama'));
      expect(
        poke,
        const TownDialogueEvent(
          speakerId: 'mama',
          text: '¡Estoy contigo, tú puedes!',
          clipId: 'clip_safe_poke',
          ruleId: 'poke_safe',
        ),
      );
      expect(engine.state.activePrompt, prompt);
      expectNoProgress(progress);

      // If only unsafe petName/dating rules exist, returns no_safe_warm_poke (never leaks!).
      final unsafeOnlyPack = _buildA1KidPack(
        rules: [
          tRule(
            'poke_pet',
            'Mi amor.',
            criteria: const {
              'event': 'poke',
              'speaker': 'mama',
              'petName': true,
            },
          ),
          tRule(
            'poke_dating',
            'Cita.',
            criteria: const {
              'event': 'warm_poke',
              'speaker': 'mama',
              'dating': true,
            },
          ),
        ],
      );
      final env2 = mkEnv(pack: unsafeOnlyPack);
      expect(
        env2.engine.dispatch(const TapPerson('mama')),
        const TownNoOpEvent(reason: 'no_safe_warm_poke'),
      );
      expectNoProgress(env2.progress);

      // Arabic script anti-spoiler normalization check (no literal Arabic in lib).
      final arabicItem = TownItem(
        id: 'ar_book',
        lemma: 'كِتَاب',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        forms: const {'singular': 'كتاب', 'plural': 'كتب'},
      );
      expect(
        lineSpoilsTargetWord('أين الكتاب؟', arabicItem, language: arLang()),
        isFalse,
      );
      expect(
        lineSpoilsTargetWord('أين كتاب جديد؟', arabicItem, language: arLang()),
        isTrue,
      );
      expect(
        lineSpoilsTargetWord('أين كِتَاب؟', arabicItem, language: arLang()),
        isTrue,
      );
    });
  });

  group('6. A1 prompt emission (recheck, due, extra-intro)', () {
    test('startA1DuePrompt prioritizes same-session recheck, then ear before mouth, skipping locked stages and respecting quiet mode', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      // Mark 'puerta' met -> needsSessionRecheck == true.
      engine.recordWordMet('puerta');
      final recheckPrompt = engine.startA1DuePrompt();
      expect(recheckPrompt, isNotNull);
      expect(recheckPrompt!.kind, TownPromptKind.listening);
      expect(recheckPrompt.dueWordId, 'puerta');
      expect(recheckPrompt.allowQuietBubbles, isFalse);
      // Distractors should prefer unlocked a1_1 items rather than locked a1_2 items.
      final optionIds = [for (final o in recheckPrompt.options) o.itemId];
      expect(optionIds, contains('puerta'));
      expect(
        optionIds,
        everyElement(
          isIn(['puerta', 'mesa', 'silla', 'agua', 'luz_a1', 'factura_core']),
        ),
      );

      // Answering correctly clears session recheck.
      final pickRight = engine.dispatch(const SubmitListeningPick('puerta'));
      expect(
        pickRight,
        const TownListeningOutcomeEvent(
          targetWordId: 'puerta',
          pickedItemId: 'puerta',
          correct: true,
        ),
      );
      expect(progress.needsSessionRecheck('puerta'), isFalse);

      // Make locked-stage item 'arbol' due, plus eligible mouth-only item 'mesa',
      // plus ear-due item 'silla'. Ear comes before mouth and locked 'arbol' is skipped.
      dueWord(progress, clock, 'arbol', skill: Skill.ear);
      dueMouthOnly(progress, clock, 'mesa');
      dueWord(progress, clock, 'silla', skill: Skill.ear);
      final earPrompt = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(earPrompt?.dueWordId, 'silla');
      expect(earPrompt?.kind, TownPromptKind.listening);
      expect(earPrompt?.allowQuietBubbles, isFalse);

      // Answer silla -> next due is 'mesa' (mouth in normal mode).
      engine.dispatch(const SubmitListeningPick('silla'));
      final mouthPrompt = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(mouthPrompt?.dueWordId, 'mesa');
      expect(mouthPrompt?.kind, TownPromptKind.speaking);
      expect(mouthPrompt?.allowQuietBubbles, isFalse);

      // In Quiet mode, mouth-only due reviews are skipped (returns null when only
      // mouth-only 'mesa' is due, never looping on mouth-only items).
      engine.setQuietMode(true);
      expect(engine.startA1DuePrompt(includeSessionRecheck: false), isNull);

      // When both mouth-only 'mesa' and ear-due non-core 'luz_a1' exist in Quiet
      // mode, startA1DuePrompt selects the ear-due word and then returns null once
      // answered (never unlocking a1_2 or looping on mouth-only 'mesa').
      dueWord(progress, clock, 'luz_a1', skill: Skill.ear);
      final quietEar = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(quietEar?.dueWordId, 'luz_a1');
      expect(quietEar?.kind, TownPromptKind.listening);
      expect(quietEar?.allowQuietBubbles, isFalse);
      engine.dispatch(const SubmitListeningPick('luz_a1'));
      expect(engine.startA1DuePrompt(includeSessionRecheck: false), isNull);
    });

    test('nextA1ExtraIntroBatch and startA1ExtraIntroPrompt emit up to 3 unmet unlocked items preferring current room', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      // Mark 'agua' met so it's excluded from unmet batch.
      engine.recordWordMet('agua');
      final batch = engine.nextA1ExtraIntroBatch();
      expect(batch.length, 3);
      for (final item in batch) {
        expect(item.id, isNot('agua'));
        expect(engine.isItemUnlocked(item.id), isTrue);
      }
      // All 3 come from family_house_front touchAreas (in-room preference) and a1_1.
      expect(batch.map((i) => i.id).toList(), [
        'factura_core',
        'mesa',
        'puerta',
      ]);

      final p1 = engine.startA1ExtraIntroPrompt();
      expect(p1?.kind, TownPromptKind.listening);
      expect(p1?.dueWordId, 'factura_core');
      expect(p1?.allowQuietBubbles, isFalse);
      expect(p1?.text, 'Mira, aquí está factura_core.');
      expect(engine.pendingA1ExtraIntroIds, ['mesa', 'puerta']);

      // Mark 'mesa' met externally -> queue prunes 'mesa' and pops 'puerta' next.
      engine.recordWordMet('mesa');
      final p2 = engine.startA1ExtraIntroPrompt();
      expect(p2?.dueWordId, 'puerta');
      expect(engine.pendingA1ExtraIntroIds, isEmpty);
    });
  });

  group('7. Review fixes regression coverage', () {
    test('isBuildingUnlocked with unlockedA1Stages: null computes stage unlocks accurately', () {
      final pack = _buildA1KidPack();
      final clock = TestClock();
      final progress = TestProgress(clock);
      final townPark = pack.layout.buildingById('town_park')!;
      const config = TownEconomyConfig();

      // Initially stage a1_2 (town_park) is locked.
      expect(
        isBuildingUnlocked(
          building: townPark,
          homeBuildingId: 'family_house',
          pack: pack,
          progress: progress,
          learnerLevel: CefrLevel.a1,
          unlockedSituations: const {},
          config: config,
          unlockedA1Stages: null,
          isA1KidMode: true,
        ),
        isFalse,
      );

      // Meet 4/5 (80% >= 75%) core items in a1_1 -> a1_2 unlocks.
      for (final id in ['puerta', 'mesa', 'silla', 'agua']) {
        progress.markMet(id);
      }

      // Passing unlockedA1Stages: null still unlocks stage-2 town_park.
      expect(
        isBuildingUnlocked(
          building: townPark,
          homeBuildingId: 'family_house',
          pack: pack,
          progress: progress,
          learnerLevel: CefrLevel.a1,
          unlockedSituations: const {},
          config: config,
          unlockedA1Stages: null,
          isA1KidMode: true,
        ),
        isTrue,
      );
    });

    test(
      'A1 item with A2 Town situationId (s1-s10) is not treated as an A1 stage',
      () {
        final s1Item = TownItem(
          id: 'hola_s1',
          lemma: 'hola',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          situationId: 's1',
          isCore: true,
          forms: const {'singular': 'hola', 'clipId': 'clip_hola'},
        );
        final pack = TestPack(
          language: Language.spanish,
          layout: TownLayout(
            nodes: const [TownNode(id: 'n_home', x: 0, y: 0)],
            streets: const [],
            buildings: [
              TownBuilding(
                id: 'home',
                nodeId: 'n_home',
                lockedUntilLevel: CefrLevel.a2,
                entryRoomId: 'home_room',
                primaryArea: NeedArea.bills,
              ),
            ],
          ),
          items: {'hola_s1': s1Item},
          rooms: {
            'home_room': TownRoomLayout(
              id: 'home_room',
              buildingId: 'home',
              level: CefrLevel.a2,
              sizeW: 200,
              sizeH: 200,
              touchAreas: [
                TownTouchArea(
                  id: 'ta_hola',
                  itemId: 'hola_s1',
                  x: 10,
                  y: 20,
                  w: 30,
                  h: 30,
                ),
              ],
            ),
          },
        );

        expect(itemA1StageKeys(s1Item), isEmpty);
        expect(extractA1Stages(pack), isEmpty);
        expect(packSupportsA1KidMode(pack), isFalse);
      },
    );

    test('findCompanionNpc prefers companion role (mother) over alphabetically earlier NPC with <id>_spot', () {
      final room = TownRoomLayout(
        id: 'family_house_front',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 200,
        sizeH: 200,
        spots: const {'abuela_spot': (x: 20, y: 100)},
        touchAreas: const [],
      );
      final pack = _buildA1KidPack(
        npcs: {
          'abuela': TownNpc(
            id: 'abuela',
            name: 'Abuela',
            role: 'villager',
            level: CefrLevel.a1,
            homeBuildingId: 'family_house',
            appearance: testApp(),
          ),
          'mama': TownNpc(
            id: 'mama',
            name: 'Mamá',
            role: 'mother',
            level: CefrLevel.a1,
            homeBuildingId: 'family_house',
            appearance: testApp(),
          ),
        },
        extraRooms: {'family_house_front': room},
      );

      final companion = findCompanionNpc(pack, room: room);
      expect(companion?.id, 'mama');
    });

    test('non-TownProgressStore unlocks building unlockWords after active answer and keeps locked after passive heard', () {
      final pack = _buildA1KidPack();
      final clock = TestClock();
      final store = _LevelStore(clock);
      final diner = pack.layout.buildingById('diner')!;
      const config = TownEconomyConfig();

      // Passive heard keeps diner (unlockWords: ['agua']) locked.
      store.heard('agua');
      expect(isWordKnown(store, 'agua', pack: pack), isFalse);
      expect(
        isBuildingUnlocked(
          building: diner,
          homeBuildingId: 'family_house',
          pack: pack,
          progress: store,
          learnerLevel: CefrLevel.a1,
          unlockedSituations: const {},
          config: config,
          unlockedA1Stages: const {'a1_1'},
          isA1KidMode: true,
        ),
        isFalse,
      );

      // Active answer(..., ok: true) marks 'agua' known and unlocks diner.
      store.answer('agua', Skill.ear, ok: true);
      expect(isWordKnown(store, 'agua', pack: pack), isTrue);
      expect(
        isBuildingUnlocked(
          building: diner,
          homeBuildingId: 'family_house',
          pack: pack,
          progress: store,
          learnerLevel: CefrLevel.a1,
          unlockedSituations: const {},
          config: config,
          unlockedA1Stages: const {'a1_1'},
          isA1KidMode: true,
        ),
        isTrue,
      );
    });
  });

  group('8. Round-2 review fixes regression coverage', () {
    test('A1 item with situationId s1 and no stage tag is returned by nextA1SessionRecheckItem and nextA1DueReview at A1', () {
      final s1Item = TownItem(
        id: 'hola_s1',
        lemma: 'hola',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 's1',
        isCore: true,
        forms: const {'singular': 'hola', 'clipId': 'clip_hola'},
      );
      final pack = TestPack(
        language: Language.spanish,
        layout: TownLayout(
          nodes: const [TownNode(id: 'n_home', x: 0, y: 0)],
          streets: const [],
          buildings: [
            TownBuilding(
              id: 'home',
              nodeId: 'n_home',
              lockedUntilLevel: CefrLevel.a1,
              entryRoomId: 'home_room',
              primaryArea: NeedArea.lonely,
            ),
          ],
        ),
        items: {'hola_s1': s1Item},
        rooms: {
          'home_room': TownRoomLayout(
            id: 'home_room',
            buildingId: 'home',
            level: CefrLevel.a1,
            sizeW: 200,
            sizeH: 200,
            touchAreas: [
              TownTouchArea(
                id: 'ta_hola',
                itemId: 'hola_s1',
                x: 10,
                y: 20,
                w: 30,
                h: 30,
              ),
            ],
          ),
        },
      );
      final clock = TestClock();
      final progress = TestProgress(clock);

      progress.markMet('hola');
      final recheck = nextA1SessionRecheckItem(
        pack: pack,
        progress: progress,
        learnerLevel: CefrLevel.a1,
        currentRoomId: 'home_room',
      );
      expect(recheck?.item.id, 'hola_s1');
      expect(recheck?.progressKey, 'hola');

      dueWord(progress, clock, 'hola', skill: Skill.ear);
      final due = nextA1DueReview(
        pack: pack,
        progress: progress,
        nowMs: clock.nowMs(),
        learnerLevel: CefrLevel.a1,
        currentRoomId: 'home_room',
      );
      expect(due?.item.id, 'hola_s1');
      expect(due?.skill, Skill.ear);
      expect(due?.progressKey, 'hola');
    });

    test('A2+ learner reviewing A1 item with A1 stage situationId is unlocked and returned by A1 selectors', () {
      final a1StageItem = TownItem(
        id: 'puerta_stage',
        lemma: 'puerta',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        situationId: 'a1_1',
        isCore: true,
        forms: const {'singular': 'puerta', 'clipId': 'clip_puerta'},
      );
      final a2S1Item = TownItem(
        id: 'llave_s1',
        lemma: 'llave',
        kind: ItemKind.word,
        level: CefrLevel.a2,
        situationId: 's1',
        isCore: true,
        forms: const {'singular': 'llave', 'clipId': 'clip_llave'},
      );
      final pack = TestPack(
        language: Language.spanish,
        layout: TownLayout(
          nodes: const [TownNode(id: 'n_home', x: 0, y: 0)],
          streets: const [],
          buildings: [
            TownBuilding(
              id: 'home',
              nodeId: 'n_home',
              lockedUntilLevel: CefrLevel.a1,
              entryRoomId: 'home_room',
              primaryArea: NeedArea.bills,
            ),
          ],
        ),
        items: {'puerta_stage': a1StageItem, 'llave_s1': a2S1Item},
        rooms: {
          'home_room': TownRoomLayout(
            id: 'home_room',
            buildingId: 'home',
            level: CefrLevel.a1,
            sizeW: 200,
            sizeH: 200,
            touchAreas: [
              TownTouchArea(
                id: 'ta_puerta',
                itemId: 'puerta_stage',
                x: 10,
                y: 20,
                w: 30,
                h: 30,
              ),
            ],
          ),
        },
      );
      final clock = TestClock();
      final progress = TestProgress(clock);
      progress.setCefr('A2', a1Done: true);

      expect(
        isItemUnlocked(
          item: a1StageItem,
          learnerLevel: CefrLevel.a2,
          unlockedSituations: const {'s1'},
          unlockedA1Stages: const {'a1_1'},
        ),
        isTrue,
      );

      progress.markMet('puerta');
      final recheck = nextA1SessionRecheckItem(
        pack: pack,
        progress: progress,
        learnerLevel: CefrLevel.a2,
        currentRoomId: 'home_room',
      );
      expect(recheck?.item.id, 'puerta_stage');
      expect(recheck?.progressKey, 'puerta');

      dueWord(progress, clock, 'puerta', skill: Skill.ear);
      final due = nextA1DueReview(
        pack: pack,
        progress: progress,
        nowMs: clock.nowMs(),
        learnerLevel: CefrLevel.a2,
        currentRoomId: 'home_room',
      );
      expect(due?.item.id, 'puerta_stage');
      expect(due?.skill, Skill.ear);
      expect(due?.progressKey, 'puerta');
    });

    test('extra-intro listening marks item met and preserves needsSessionRecheck until recheck is answered', () {
      final pack = _buildA1KidPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      final intro = engine.startA1ExtraIntroPrompt();
      expect(intro, isNotNull);
      final targetId = intro!.dueWordId!;
      final targetKey = pack.items[targetId]!.progressKey;
      final distractorId = intro.options
          .firstWhere((o) => o.itemId != targetId)
          .itemId!;

      progress.clearLogs();

      // Wrong pick during extra-intro does not mutate progress.
      final wrongPick = engine.dispatch(SubmitListeningPick(distractorId));
      expect(wrongPick, isA<TownListeningOutcomeEvent>());
      expect((wrongPick as TownListeningOutcomeEvent).correct, isFalse);
      expectNoProgress(progress);
      expect(progress.isMet(targetKey), isFalse);
      expect(engine.state.activePrompt?.dueWordId, targetId);

      // Right pick during extra-intro marks met WITHOUT calling answer,
      // preserving needsSessionRecheck == true.
      final rightPick = engine.dispatch(SubmitListeningPick(targetId));
      expect(
        rightPick,
        TownListeningOutcomeEvent(
          targetWordId: targetId,
          pickedItemId: targetId,
          correct: true,
        ),
      );
      expect(progress.isMet(targetKey), isTrue);
      expect(progress.needsSessionRecheck(targetKey), isTrue);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePrompt, isNull);

      // Same-session recheck prompt immediately picks it up and clears recheck when answered.
      final recheck = engine.startA1SessionRecheckPrompt();
      expect(recheck?.dueWordId, targetId);
      final recheckPick = engine.dispatch(SubmitListeningPick(targetId));
      expect((recheckPick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.needsSessionRecheck(targetKey), isFalse);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.word, targetKey);
    });

    test('A1 prompts grade the saved key and ignore a stale item ID', () {
      final aliasedItem = TownItem(
        id: 'ventana_a1',
        lemma: '  Ventana  ',
        kind: ItemKind.word,
        level: CefrLevel.a1,
        area: NeedArea.tired,
        isCore: true,
        tags: const {'stage:a1_1'},
        forms: const {'singular': 'ventana', 'clipId': 'clip_ventana'},
      );
      final pack = _buildA1KidPack(extraItems: {'ventana_a1': aliasedItem});
      final (:clock, :progress, :engine) = mkEnv(pack: pack);

      // An old ID record must neither unlock a recheck nor become a due prompt.
      dueWord(progress, clock, 'ventana_a1');
      final item = pack.items['ventana_a1']!;
      expect(isItemMet(progress, item), isFalse);
      expect(isA1ItemMet(progress, item), isFalse);
      expect(
        isWordDueInProgress(progress, pack, item.id, atMs: clock.nowMs()),
        isFalse,
      );
      expect(engine.startA1SessionRecheckPrompt(), isNull);
      expect(engine.startA1DuePrompt(includeSessionRecheck: false), isNull);

      progress.markMet('ventana');
      expect(progress.needsSessionRecheck('ventana'), isTrue);

      final recheck = engine.startA1SessionRecheckPrompt();
      expect(recheck?.dueWordId, 'ventana_a1');
      progress.clearLogs();

      final recheckPick = engine.dispatch(
        const SubmitListeningPick('ventana_a1'),
      );
      expect((recheckPick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.needsSessionRecheck('ventana'), isFalse);
      expect(progress.answerCalls.single.word, 'ventana');

      // Both records are due, but the prompt may grade only the saved key.
      progress.answer('ventana', Skill.ear, ok: false, intro: true);
      clock.advanceMs(15 * 60000);
      expect(
        progress.due(Skill.ear, at: clock.nowMs()),
        unorderedEquals(['ventana', 'ventana_a1']),
      );

      final duePrompt = engine.startA1DuePrompt(includeSessionRecheck: false);
      expect(duePrompt?.dueWordId, 'ventana_a1');
      progress.clearLogs();

      final duePick = engine.dispatch(const SubmitListeningPick('ventana_a1'));
      expect((duePick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.answerCalls.single.word, 'ventana');
      expect(progress.due(Skill.ear, at: clock.nowMs()), ['ventana_a1']);
    });

    test('legacy save standing in adult home without lifeStage/movedOut migrates to a2_adult without stranding', () {
      final pack = _buildA1KidPack();
      final clock = TestClock();
      final progress = TestProgress(clock);
      final legacySave = mkSave(
        clock,
        building: 'home',
        flags: const {'world.quietMode': false},
      );

      final engine = mkEngine(clock, progress, pack: pack, save: legacySave);

      expect(engine.lifeStage, kTownLifeStageAdult);
      expect(engine.movedOut, isTrue);
      expect(engine.isA1KidMode, isFalse);
      expect(engine.state.currentBuildingId, 'home');
      expect(engine.isBuildingUnlocked('home'), isTrue);
      expect(engine.state.unlockedBuildingIds, contains('home'));
    });

    test('isWordKnown on TownProgressStore does not unlock on presunta while needsSessionRecheck is true', () {
      final pack = _buildA1KidPack();
      final clock = TestClock();
      final progress = TestProgress(clock);

      progress.markMet('agua');
      progress.presume(['agua'], const [], const []);
      expect(progress.needsSessionRecheck('agua'), isTrue);
      expect(progress.word('agua')?.ear.presunta, isNotNull);
      expect(isWordKnown(progress, 'agua', pack: pack), isFalse);

      progress.answer('agua', Skill.ear, ok: true);
      expect(progress.needsSessionRecheck('agua'), isFalse);
      expect(isWordKnown(progress, 'agua', pack: pack), isTrue);
    });
  });
}
