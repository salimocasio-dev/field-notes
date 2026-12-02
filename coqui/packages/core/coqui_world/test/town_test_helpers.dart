import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

class MemoryKeyValueStore implements KeyValueStore {
  final _values = <String, String>{};
  @override
  String? read(String key) => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

class MutableClock implements Clock {
  MutableClock(this._nowMs);
  int _nowMs;
  @override
  int nowMs() => _nowMs;
  void advanceMs(int ms) => _nowMs += ms;
  void advanceDays(int days) => _nowMs += days * kUtcDayMs;
}

class RecordedAnswer {
  const RecordedAnswer(this.word, this.skill, this.ok);
  final String word;
  final Skill skill;
  final bool ok;
}

class TestTownProgressStore extends PalabrasStore {
  TestTownProgressStore(this._clock) : super(MemoryKeyValueStore(), _clock);

  final MutableClock _clock;
  final Set<String> _met = {};
  final Set<String> _needsRecheck = {};
  final Set<String> _fullyLearned = {};
  final Map<String, SkillRecord> _readRecords = {};
  final List<RecordedAnswer> answerCalls = [];
  final List<String> markMetCalls = [];
  final List<String> heardCalls = [];

  void clearLogs() {
    answerCalls.clear();
    markMetCalls.clear();
    heardCalls.clear();
  }

  @override
  bool isMet(String w) => _met.contains(w);
  @override
  bool needsSessionRecheck(String w) => _needsRecheck.contains(w);
  @override
  void markMet(String w) {
    markMetCalls.add(w);
    if (_met.add(w)) _needsRecheck.add(w);
  }

  @override
  bool isFullyLearned(String w) => _fullyLearned.contains(w);

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
    String? cefr,
  }) {
    super.presumeSpread(
      words,
      stories,
      log,
      rng: rng,
      minDays: minDays,
      maxDays: maxDays,
      cefr: cefr,
    );
    for (final w in words) {
      _met.add(w);
      _needsRecheck.remove(w);
    }
  }

  void setCefr(String cefr, {bool a1Done = false}) {
    super.presume(const [], const [], const [], cefr: cefr);
    if (a1Done) markA1Done();
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    answerCalls.add(RecordedAnswer(w, skill, ok));
    _met.add(w);
    if (ok) {
      _needsRecheck.remove(w);
      if (skill == Skill.mouth) _fullyLearned.add(w);
    }
    if (skill == Skill.read) {
      final rec = _readRecords.putIfAbsent(w, SkillRecord.new);
      rec.n++;
      if (ok) {
        rec.bien++;
        rec.etapa = rec.etapa < 2 ? 2 : rec.etapa;
        rec.gap = rec.gap <= 0 ? 1 : rec.gap * 2.5;
        rec.due = _clock.nowMs() + (rec.gap * kUtcDayMs).round();
      } else {
        rec.due = _clock.nowMs() + 10 * 60000;
      }
      return rec;
    }
    return super.answer(w, skill, ok: ok, ms: ms, intro: intro);
  }

  @override
  WordRecord heard(String w, {bool save = true}) {
    heardCalls.add(w);
    return super.heard(w, save: save);
  }

  @override
  List<String> due(Skill skill, {int? at}) {
    if (skill == Skill.read) {
      final cutoff = (at != null && at != 0) ? at : _clock.nowMs();
      return [
        for (final e in _readRecords.entries)
          if (e.value.etapa > 0 &&
              e.value.due != 0 &&
              e.value.due <= cutoff &&
              e.value.aparcada <= cutoff)
            e.key,
      ];
    }
    return super.due(skill, at: at);
  }

  @override
  void presume(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    String? cefr,
  }) {
    super.presume(words, stories, log, cefr: cefr);
    for (final w in words) {
      _met.add(w);
      _needsRecheck.remove(w);
    }
  }

  @override
  void reset() {
    _met.clear();
    _needsRecheck.clear();
    _fullyLearned.clear();
    _readRecords.clear();
    clearLogs();
    super.reset();
  }

  @override
  WordRecord? word(String w) {
    final base = super.word(w);
    final read = _readRecords[w];
    if (base == null && read == null) return null;
    if (base != null && read == null) return base;
    if (base == null) {
      return WordRecord(w: w, primera: _clock.nowMs(), read: read);
    }
    return WordRecord(
      w: base.w,
      primera: base.primera,
      oida: base.oida,
      ear: base.ear,
      mouth: base.mouth,
      read: read,
    );
  }
}

class TestTownPack implements TownPack {
  TestTownPack({
    required this.language,
    required this.layout,
    required this.items,
    this.rooms = const {},
    this.npcs = const {},
    this.dialogueRules = const [],
    this.countWords = const {},
    this.digitWords = const {},
    this.signs = const {},
  });

  @override
  final Language language;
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
  final Map<int, Map<String, String>> countWords;
  @override
  final Map<String, String> digitWords;
  @override
  final Map<String, String> signs;
}

CharacterAppearance testAppearance() => CharacterAppearance(
  bodyId: 'body_1',
  skinToneId: 'tone_1',
  hairId: 'hair_1',
  hairColorId: 'hc_1',
  accentColorId: 'ac_1',
);

TownItem townTestItem(
  String id, {
  String? lemma,
  NeedArea? area,
  SpeakingTier tier = SpeakingTier.active,
  Set<String> tags = const {},
  bool core = false,
  Map<String, String>? forms,
  List<String> synonyms = const [],
}) => TownItem(
  id: id,
  lemma: lemma ?? id,
  kind: ItemKind.word,
  level: CefrLevel.a1,
  speakingTier: tier,
  area: area,
  forms: forms ?? {'singular': lemma ?? id, 'clipId': 'clip_$id'},
  synonyms: synonyms,
  tags: tags,
  isCore: core,
);

TestTownPack buildSpanishPack({
  List<TownDialogueRule>? dialogueRules,
  Map<String, TownItem>? extraItems,
}) {
  TownTouchArea ta(String id, String? item, double x) =>
      TownTouchArea(id: id, itemId: item, x: x, y: 20, w: 30, h: 30);
  final layout = TownLayout(
    nodes: const [
      TownNode(id: 'n_home', x: 0, y: 0),
      TownNode(id: 'n_colmado', x: 10, y: 0),
    ],
    streets: [
      TownStreet(id: 'st_main', fromNodeId: 'n_home', toNodeId: 'n_colmado'),
    ],
    buildings: [
      TownBuilding(
        id: 'home',
        nodeId: 'n_home',
        entryRoomId: 'home_room',
        primaryArea: NeedArea.messyHome,
      ),
      TownBuilding(
        id: 'colmado',
        nodeId: 'n_colmado',
        entryRoomId: 'colmado_room',
        primaryArea: NeedArea.hungry,
      ),
    ],
  );
  final items = <String, TownItem>{
    'pan': townTestItem(
      'pan',
      area: NeedArea.hungry,
      tags: const {'food', 'bakery'},
      core: true,
      forms: const {'singular': 'pan', 'plural': 'panes', 'clipId': 'clip_pan'},
    ),
    'pollo': townTestItem(
      'pollo',
      area: NeedArea.hungry,
      tags: const {'food', 'meat'},
      core: true,
    ),
    'bollo': townTestItem(
      'bollo',
      area: NeedArea.hungry,
      tags: const {'food', 'bakery'},
      core: true,
    ),
    'sopa': townTestItem(
      'sopa',
      area: NeedArea.hungry,
      tags: const {'food', 'hot'},
      core: true,
    ),
    'espejuelos': townTestItem(
      'espejuelos',
      area: NeedArea.tired,
      tags: const {'personal'},
      core: true,
      synonyms: const ['gafas', 'lentes'],
    ),
    'agua': townTestItem('agua', area: NeedArea.hungry, tags: const {'drink'}),
    'mesa': townTestItem(
      'mesa',
      area: NeedArea.messyHome,
      tags: const {'furniture'},
    ),
    ...?extraItems,
  };
  final rooms = {
    'home_room': TownRoomLayout(
      id: 'home_room',
      buildingId: 'home',
      level: CefrLevel.a1,
      sizeW: 320,
      sizeH: 240,
      touchAreas: [ta('ta_mesa', 'mesa', 10), ta('ta_sign', null, 60)],
    ),
    'colmado_room': TownRoomLayout(
      id: 'colmado_room',
      buildingId: 'colmado',
      level: CefrLevel.a1,
      sizeW: 320,
      sizeH: 240,
      touchAreas: [
        ta('ta_pan', 'pan', 10),
        ta('ta_pollo', 'pollo', 50),
        ta('ta_bollo', 'bollo', 90),
        ta('ta_sopa', 'sopa', 130),
      ],
    ),
  };
  final npcs = {
    'don_rafa': TownNpc(
      id: 'don_rafa',
      name: 'Don Rafa',
      role: 'clerk',
      homeBuildingId: 'colmado',
      appearance: testAppearance(),
    ),
  };
  final rules =
      dialogueRules ??
      [
        TownDialogueRule(
          id: 'colmado_greet',
          criteria: const {'building': 'colmado', 'speaker': 'don_rafa'},
          template: '¡Buenos días!',
          clipId: 'clip_greet',
        ),
        TownDialogueRule(
          id: 'colmado_ask',
          criteria: const {
            'building': 'colmado',
            'speaker': 'don_rafa',
            'event': 'prompt',
          },
          template: '¿Quieres {item}?',
          clipId: 'clip_ask',
          dueWordSlot: 'item',
        ),
        TownDialogueRule(
          id: 'colmado_pardon',
          criteria: const {'event': 'unrecognized'},
          template: '¿Perdón?',
          clipId: 'clip_pardon',
        ),
        TownDialogueRule(
          id: 'colmado_wrong_item',
          criteria: const {'event': 'wrong_item'},
          template: '¿Quieres {item}?',
          clipId: 'clip_wrong_item',
        ),
      ];
  return TestTownPack(
    language: Language.spanish,
    layout: layout,
    items: items,
    rooms: rooms,
    npcs: npcs,
    dialogueRules: rules,
    countWords: const {
      2: {'default': 'dos'},
      3: {'default': 'tres'},
      4: {'default': 'cuatro'},
    },
    digitWords: const {'1': 'uno', '3': 'tres'},
    signs: const {
      'ta_sign': 'Casa dulce',
      'prompt_unrecognized': '¿Perdón?',
      'prompt_wrong_item': 'Eso no es',
      'option_retry': 'Otra vez',
    },
  );
}

Language arabicLanguage() => Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'ar_agent',
  micWords: const {
    'ready': 'اضغط',
    'listening': 'أسمعك',
    'thinking': 'لحظة',
    'theySpeak': 'اسمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'مكتبة',
    'words': 'كلمات',
    'map': 'خريطة',
    'speak': 'تكلم',
    'me': 'أنا',
  },
);

TownEconomyConfig shopConfig() => const TownEconomyConfig(
  shopCatalogByBuilding: {
    'colmado': ['pan', 'pollo', 'bollo', 'sopa'],
  },
  itemPrices: {'pan': 3, 'pollo': 5, 'bollo': 2, 'sopa': 4},
);

TownSave testSave(
  MutableClock clock, {
  int day = 1,
  TownTimeBlock block = TownTimeBlock.morning,
  String building = 'home',
  int money = 0,
  int slump = 0,
  List<TownPlan> plans = const [],
  Map<String, Object?> flags = const {},
}) => TownSave(
  townDay: day,
  timeBlock: block,
  currentBuildingId: building,
  currentRoomId: '${building}_room',
  money: money,
  slumpLevel: slump,
  appearance: testAppearance(),
  normalDailyNeedTarget: 4,
  lastRealDayUtc: utcDayKey(clock.nowMs()),
  activePlans: plans,
  worldFlags: flags,
);

TownWorldEngine createTestEngine(
  MutableClock clock,
  TestTownProgressStore progress, {
  TownPack? pack,
  int seed = 1,
  bool quiet = false,
  int money = 0,
  TownEconomyConfig economy = const TownEconomyConfig(),
  TownInteractionConfig interaction = const TownInteractionConfig(),
  TownSave? save,
}) {
  final engine = TownWorldEngine(
    pack: pack ?? buildSpanishPack(),
    progress: progress,
    clock: clock,
    rng: Mulberry32(seed),
    quietMode: quiet,
    initialMoney: money,
    economyConfig: economy,
    interactionConfig: interaction,
    initialSave: save,
  );
  addTearDown(engine.dispose);
  return engine;
}

void makeWordDue(
  TestTownProgressStore progress,
  MutableClock clock,
  String word, {
  Skill skill = Skill.ear,
}) {
  progress.markMet(word);
  progress.answer(word, skill, ok: false, intro: true);
  clock.advanceMs(15 * 60000);
}

void makeMouthDueKeepEarClear(
  TestTownProgressStore progress,
  MutableClock clock,
  String word,
) {
  progress.markMet(word);
  progress.answer(word, Skill.ear, ok: true);
  clock.advanceDays(1);
  progress.answer(word, Skill.ear, ok: true);
  progress.answer(word, Skill.mouth, ok: false, intro: true);
  clock.advanceMs(15 * 60000);
  progress.answer(word, Skill.ear, ok: true);
}

TownSpeechOutcomeEvent saySpeech(
  TownWorldEngine engine,
  List<String> alts, {
  double? confidence,
  String? error,
}) => engine.dispatch(
  SubmitSpeech(
    SpeechResult(alternatives: alts, confidence: confidence, error: error),
  ),
) as TownSpeechOutcomeEvent;

TownDialogueEvent tapNpc(TownWorldEngine engine, [String npcId = 'don_rafa']) =>
    engine.dispatch(TapPerson(npcId)) as TownDialogueEvent;

TownQuietReplyEvent tapBubble(TownWorldEngine engine, String optionId) =>
    engine.dispatch(SubmitQuietBubble(optionId)) as TownQuietReplyEvent;

void expectNoProgressCalls(TestTownProgressStore progress) {
  expect(progress.answerCalls, isEmpty);
  expect(progress.markMetCalls, isEmpty);
  expect(progress.heardCalls, isEmpty);
}
