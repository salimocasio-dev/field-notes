import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

final baseUtcMs = DateTime.utc(2026, 11, 20, 12, 0).millisecondsSinceEpoch;

class _MemKv implements KeyValueStore {
  final _v = <String, String>{};
  @override
  String? read(String key) => _v[key];
  @override
  Future<void> write(String key, String value) async => _v[key] = value;
}

class TestClock implements Clock {
  TestClock([int? nowMs]) : _nowMs = nowMs ?? baseUtcMs;
  int _nowMs;
  @override
  int nowMs() => _nowMs;
  void advanceMs(int ms) => _nowMs += ms;
  void advanceDays(int days) => _nowMs += days * kUtcDayMs;
}

typedef AnswerRec = ({String word, Skill skill, bool ok});

class TestProgress extends PalabrasStore {
  TestProgress(this._clock, {super.utcOffset}) : super(_MemKv(), _clock);

  final TestClock _clock;
  final Set<String> _met = {}, _recheck = {}, _learned = {};
  final Map<String, SkillRecord> _reads = {};
  final List<AnswerRec> answerCalls = [];
  final List<String> markMetCalls = [], heardCalls = [];

  void clearLogs() {
    answerCalls.clear();
    markMetCalls.clear();
    heardCalls.clear();
  }

  @override
  bool isMet(String w) => _met.contains(w);
  @override
  bool needsSessionRecheck(String w) => _recheck.contains(w);
  @override
  bool isFullyLearned(String w) => _learned.contains(w);

  @override
  void markMet(String w) {
    markMetCalls.add(w);
    if (_met.add(w)) _recheck.add(w);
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
    answerCalls.add((word: w, skill: skill, ok: ok));
    _met.add(w);
    if (ok) {
      _recheck.remove(w);
      if (skill == Skill.mouth) _learned.add(w);
    }
    if (skill == Skill.read) {
      final rec = _reads.putIfAbsent(w, SkillRecord.new);
      rec.n++;
      if (ok) {
        rec.bien++;
        if (rec.etapa < 2) rec.etapa = 2;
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
    if (skill != Skill.read) return super.due(skill, at: at);
    final cutoff = (at != null && at != 0) ? at : _clock.nowMs();
    return [
      for (final e in _reads.entries)
        if (e.value.etapa > 0 &&
            e.value.due != 0 &&
            e.value.due <= cutoff &&
            e.value.aparcada <= cutoff)
          e.key,
    ];
  }

  @override
  WordRecord? word(String w) {
    final base = super.word(w);
    final read = _reads[w];
    if (read == null) return base;
    return WordRecord(
      w: base?.w ?? w,
      primera: base?.primera ?? _clock.nowMs(),
      oida: base?.oida ?? 0,
      ear: base?.ear,
      mouth: base?.mouth,
      read: read,
    );
  }
}

class TestPack implements TownPack {
  TestPack({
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

CharacterAppearance testApp() => CharacterAppearance(
  bodyId: 'body_1',
  skinToneId: 'tone_1',
  hairId: 'hair_1',
  hairColorId: 'hc_1',
  accentColorId: 'ac_1',
);

TownItem tItem(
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

TownDialogueRule tRule(
  String id,
  String template, {
  Map<String, Object?> criteria = const {},
  String? clipId,
  String? dueWordSlot,
}) => TownDialogueRule(
  id: id,
  criteria: criteria,
  template: template,
  clipId: clipId,
  dueWordSlot: dueWordSlot,
);

TestPack esPack({
  List<TownDialogueRule>? rules,
  Map<String, TownItem>? extraItems,
}) {
  TownTouchArea ta(String id, String? item, double x) =>
      TownTouchArea(id: id, itemId: item, x: x, y: 20, w: 30, h: 30);
  TownRoomLayout room(String id, String b, List<TownTouchArea> areas) =>
      TownRoomLayout(
        id: id,
        buildingId: b,
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 240,
        touchAreas: areas,
      );
  return TestPack(
    language: Language.spanish,
    layout: TownLayout(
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
    ),
    items: {
      'pan': tItem(
        'pan',
        area: NeedArea.hungry,
        tags: const {'food', 'bakery'},
        core: true,
        forms: const {
          'singular': 'pan',
          'plural': 'panes',
          'clipId': 'clip_pan',
        },
      ),
      'pollo': tItem(
        'pollo',
        area: NeedArea.hungry,
        tags: const {'food', 'meat'},
        core: true,
      ),
      'bollo': tItem(
        'bollo',
        area: NeedArea.hungry,
        tags: const {'food', 'bakery'},
        core: true,
      ),
      'sopa': tItem(
        'sopa',
        area: NeedArea.hungry,
        tags: const {'food', 'hot'},
        core: true,
      ),
      'espejuelos': tItem(
        'espejuelos',
        area: NeedArea.tired,
        tags: const {'personal'},
        core: true,
        synonyms: const ['gafas', 'lentes'],
      ),
      'agua': tItem('agua', area: NeedArea.hungry, tags: const {'drink'}),
      'mesa': tItem(
        'mesa',
        area: NeedArea.messyHome,
        tags: const {'furniture'},
      ),
      ...?extraItems,
    },
    rooms: {
      'home_room': room('home_room', 'home', [
        ta('ta_mesa', 'mesa', 10),
        ta('ta_sign', null, 60),
      ]),
      'colmado_room': room('colmado_room', 'colmado', [
        ta('ta_pan', 'pan', 10),
        ta('ta_pollo', 'pollo', 50),
        ta('ta_bollo', 'bollo', 90),
        ta('ta_sopa', 'sopa', 130),
      ]),
    },
    npcs: {
      'don_rafa': TownNpc(
        id: 'don_rafa',
        name: 'Don Rafa',
        role: 'clerk',
        homeBuildingId: 'colmado',
        appearance: testApp(),
      ),
    },
    dialogueRules:
        rules ??
        [
          tRule(
            'colmado_greet',
            '¡Buenos días!',
            criteria: const {'building': 'colmado', 'speaker': 'don_rafa'},
            clipId: 'clip_greet',
          ),
          tRule(
            'colmado_ask',
            '¿Quieres {item}?',
            criteria: const {
              'building': 'colmado',
              'speaker': 'don_rafa',
              'event': 'prompt',
            },
            clipId: 'clip_ask',
            dueWordSlot: 'item',
          ),
          tRule(
            'colmado_pardon',
            '¿Perdón?',
            criteria: const {'event': 'unrecognized'},
            clipId: 'clip_pardon',
          ),
          tRule(
            'colmado_wrong_item',
            '¿Quieres {item}?',
            criteria: const {'event': 'wrong_item'},
            clipId: 'clip_wrong_item',
          ),
        ],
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

Language arLang() => Language(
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

const kShop = TownEconomyConfig(
  shopCatalogByBuilding: {
    'colmado': ['pan', 'pollo', 'bollo', 'sopa'],
  },
  itemPrices: {'pan': 3, 'pollo': 5, 'bollo': 2, 'sopa': 4},
);

TownSave mkSave(
  TestClock clock, {
  int day = 1,
  TownTimeBlock block = TownTimeBlock.morning,
  String building = 'home',
  int money = 0,
  int slump = 0,
  List<TownPlan> plans = const [],
  Map<String, Object?> flags = const {},
  Duration? utcOffset,
}) => TownSave(
  townDay: day,
  timeBlock: block,
  currentBuildingId: building,
  currentRoomId: '${building}_room',
  money: money,
  slumpLevel: slump,
  appearance: testApp(),
  normalDailyNeedTarget: 4,
  lastRealDayUtc: TownCalendar(utcOffset).dayKey(clock.nowMs()),
  activePlans: plans,
  worldFlags: flags,
);

TownWorldEngine mkEngine(
  TestClock clock,
  TestProgress progress, {
  TownPack? pack,
  int seed = 1,
  bool quiet = false,
  int money = 0,
  TownEconomyConfig economy = const TownEconomyConfig(),
  TownInteractionConfig interaction = const TownInteractionConfig(),
  TownSave? save,
  Duration? utcOffset,
}) {
  final e = TownWorldEngine(
    pack: pack ?? esPack(),
    progress: progress,
    clock: clock,
    rng: Mulberry32(seed),
    quietMode: quiet,
    initialMoney: money,
    economyConfig: economy,
    interactionConfig: interaction,
    initialSave: save,
    utcOffset: utcOffset,
  );
  addTearDown(e.dispose);
  return e;
}

({TestClock clock, TestProgress progress, TownWorldEngine engine}) mkEnv({
  TownPack? pack,
  int seed = 1,
  bool quiet = false,
  int money = 0,
  TownEconomyConfig economy = const TownEconomyConfig(),
  TownInteractionConfig interaction = const TownInteractionConfig(),
  TownSave? save,
  Duration? utcOffset,
}) {
  final clock = TestClock();
  final progress = TestProgress(clock, utcOffset: utcOffset);
  final engine = mkEngine(
    clock,
    progress,
    pack: pack,
    seed: seed,
    quiet: quiet,
    money: money,
    economy: economy,
    interaction: interaction,
    save: save,
    utcOffset: utcOffset,
  );
  return (clock: clock, progress: progress, engine: engine);
}

void dueWord(
  TestProgress p,
  TestClock c,
  String word, {
  Skill skill = Skill.ear,
}) {
  p.markMet(word);
  p.answer(word, skill, ok: false, intro: true);
  c.advanceMs(15 * 60000);
}

void dueMouthOnly(TestProgress p, TestClock c, String word) {
  p.markMet(word);
  p.answer(word, Skill.ear, ok: true);
  c.advanceDays(1);
  p.answer(word, Skill.ear, ok: true);
  p.answer(word, Skill.mouth, ok: false, intro: true);
  c.advanceMs(15 * 60000);
  p.answer(word, Skill.ear, ok: true);
}

TownSpeechOutcomeEvent say(
  TownWorldEngine e,
  List<String> alts, {
  double? confidence,
  String? error,
}) => e.dispatch(
  SubmitSpeech(
    SpeechResult(alternatives: alts, confidence: confidence, error: error),
  ),
) as TownSpeechOutcomeEvent;

TownSpeechMatchResult matchSpeech(
  TownPack p,
  List<String> alts,
  String target,
  List<String> scene,
) => matchTopOneSpeech(
  pack: p,
  result: SpeechResult(alternatives: alts),
  targetWordId: target,
  sceneItemIds: scene,
);

TownEvent tapObj(TownWorldEngine e, String id) => e.dispatch(TapObject(id));

TownDialogueEvent tapNpc(TownWorldEngine e, [String id = 'don_rafa']) =>
    e.dispatch(TapPerson(id)) as TownDialogueEvent;

TownQuietReplyEvent tapBubble(TownWorldEngine e, String optionId) =>
    e.dispatch(SubmitQuietBubble(optionId)) as TownQuietReplyEvent;

void expectNoProgress(TestProgress p) {
  expect(p.answerCalls, isEmpty);
  expect(p.markMetCalls, isEmpty);
  expect(p.heardCalls, isEmpty);
}
