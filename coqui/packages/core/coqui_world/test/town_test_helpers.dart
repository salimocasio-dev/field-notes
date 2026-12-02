import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

class MutableClock implements Clock {
  MutableClock(this._nowMs);

  int _nowMs;

  @override
  int nowMs() => _nowMs;

  void advanceMs(int ms) {
    _nowMs += ms;
  }

  void advanceDays(int days) {
    _nowMs += days * kUtcDayMs;
  }
}

class RecordedAnswer {
  const RecordedAnswer(this.word, this.skill, this.ok);

  final String word;
  final Skill skill;
  final bool ok;
}

class TestTownProgressStore implements ProgressStore, TownProgressStore {
  TestTownProgressStore(this._clock)
    : _inner = PalabrasStore(MemoryKeyValueStore(), _clock);

  final MutableClock _clock;
  final PalabrasStore _inner;
  final Set<String> _met = <String>{};
  final Set<String> _needsRecheck = <String>{};
  final Set<String> _fullyLearned = <String>{};
  final Map<String, SkillRecord> _readRecords = <String, SkillRecord>{};

  final List<RecordedAnswer> answerCalls = <RecordedAnswer>[];
  final List<String> markMetCalls = <String>[];
  final List<String> heardCalls = <String>[];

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
    if (_met.add(w)) {
      _needsRecheck.add(w);
    }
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
  }) {
    _inner.presume(words, stories, log);
    for (final w in words) {
      _met.add(w);
      _needsRecheck.remove(w);
    }
  }

  void setCefr(String cefr, {bool a1Done = false}) {
    _inner.presume(const [], const [], const [], cefr: cefr);
    if (a1Done) {
      _inner.markA1Done();
    }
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
      if (skill == Skill.mouth) {
        _fullyLearned.add(w);
      }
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
    return _inner.answer(w, skill, ok: ok, ms: ms, intro: intro);
  }

  @override
  WordRecord heard(String w) {
    heardCalls.add(w);
    return _inner.heard(w);
  }

  @override
  void add(String wordOrGoal) => _inner.add(wordOrGoal);

  @override
  List<String> get added => _inner.added;

  @override
  void addMinutes(double m) => _inner.addMinutes(m);

  @override
  Stream<void> get changes => _inner.changes;

  @override
  List<String> due(Skill skill, {int? at}) {
    if (skill == Skill.read) {
      final cutoff = (at != null && at != 0) ? at : _clock.nowMs();
      return [
        for (final entry in _readRecords.entries)
          if (entry.value.etapa > 0 &&
              entry.value.due != 0 &&
              entry.value.due <= cutoff &&
              entry.value.aparcada <= cutoff)
            entry.key,
      ];
    }
    return _inner.due(skill, at: at);
  }

  @override
  String export() => _inner.export();

  @override
  bool hasRead(String id) => _inner.hasRead(id);

  @override
  void import(String json) => _inner.import(json);

  @override
  Map<String, dynamic>? get levelResult => _inner.levelResult;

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
  void presume(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    String? cefr,
  }) {
    _inner.presume(words, stories, log, cefr: cefr);
    for (final w in words) {
      _met.add(w);
      _needsRecheck.remove(w);
    }
  }

  @override
  Map<String, dynamic> get raw => _inner.raw;

  @override
  void reset() {
    _met.clear();
    _needsRecheck.clear();
    _fullyLearned.clear();
    _readRecords.clear();
    clearLogs();
    _inner.reset();
  }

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
  WordRecord? word(String w) {
    final base = _inner.word(w);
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

  @override
  Iterable<WordRecord> get words => _inner.words;
}

class TestTownPack implements TownPack {
  TestTownPack({
    required this.language,
    required this.layout,
    required this.items,
    required this.rooms,
    required this.npcs,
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

TestTownPack buildSpanishPack({
  List<TownDialogueRule>? extraRules,
  Map<String, TownItem>? extraItems,
}) {
  final buildings = [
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
  ];

  final layout = TownLayout(
    nodes: const [
      TownNode(id: 'n_home', x: 0, y: 0),
      TownNode(id: 'n_colmado', x: 10, y: 0),
    ],
    streets: [
      TownStreet(id: 'st_main', fromNodeId: 'n_home', toNodeId: 'n_colmado'),
    ],
    buildings: buildings,
  );

  final items = <String, TownItem>{
    'pan': TownItem(
      id: 'pan',
      lemma: 'pan',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'pan', 'plural': 'panes', 'clipId': 'clip_pan'},
      tags: const {'food', 'bakery'},
      isCore: true,
    ),
    'pollo': TownItem(
      id: 'pollo',
      lemma: 'pollo',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'pollo', 'clipId': 'clip_pollo'},
      tags: const {'food', 'meat'},
      isCore: true,
    ),
    'bollo': TownItem(
      id: 'bollo',
      lemma: 'bollo',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'bollo', 'clipId': 'clip_bollo'},
      tags: const {'food', 'bakery'},
      isCore: true,
    ),
    'sopa': TownItem(
      id: 'sopa',
      lemma: 'sopa',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'sopa', 'clipId': 'clip_sopa'},
      tags: const {'food', 'hot'},
      isCore: true,
    ),
    'espejuelos': TownItem(
      id: 'espejuelos',
      lemma: 'espejuelos',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.tired,
      forms: const {'singular': 'espejuelos', 'clipId': 'clip_espejuelos'},
      synonyms: const ['gafas', 'lentes'],
      tags: const {'personal'},
      isCore: true,
    ),
    'agua': TownItem(
      id: 'agua',
      lemma: 'agua',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'agua', 'clipId': 'clip_agua'},
      tags: const {'drink'},
    ),
    'mesa': TownItem(
      id: 'mesa',
      lemma: 'mesa',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.messyHome,
      forms: const {'singular': 'mesa', 'clipId': 'clip_mesa'},
      tags: const {'furniture'},
    ),
    ...?extraItems,
  };

  final rooms = <String, TownRoomLayout>{
    'home_room': TownRoomLayout(
      id: 'home_room',
      buildingId: 'home',
      level: CefrLevel.a1,
      sizeW: 320,
      sizeH: 240,
      touchAreas: const [
        TownTouchArea(
          id: 'ta_mesa',
          itemId: 'mesa',
          x: 10,
          y: 10,
          w: 40,
          h: 40,
        ),
        TownTouchArea(id: 'ta_sign', itemId: null, x: 60, y: 10, w: 30, h: 30),
      ],
    ),
    'colmado_room': TownRoomLayout(
      id: 'colmado_room',
      buildingId: 'colmado',
      level: CefrLevel.a1,
      sizeW: 320,
      sizeH: 240,
      touchAreas: const [
        TownTouchArea(id: 'ta_pan', itemId: 'pan', x: 10, y: 20, w: 30, h: 30),
        TownTouchArea(
          id: 'ta_pollo',
          itemId: 'pollo',
          x: 50,
          y: 20,
          w: 30,
          h: 30,
        ),
        TownTouchArea(
          id: 'ta_bollo',
          itemId: 'bollo',
          x: 90,
          y: 20,
          w: 30,
          h: 30,
        ),
        TownTouchArea(
          id: 'ta_sopa',
          itemId: 'sopa',
          x: 130,
          y: 20,
          w: 30,
          h: 30,
        ),
      ],
    ),
  };

  final npcs = <String, TownNpc>{
    'don_rafa': TownNpc(
      id: 'don_rafa',
      name: 'Don Rafa',
      role: 'clerk',
      homeBuildingId: 'colmado',
      appearance: testAppearance(),
    ),
  };

  final rules = <TownDialogueRule>[
    TownDialogueRule(
      id: 'colmado_greet',
      criteria: const {'building': 'colmado', 'speaker': 'don_rafa'},
      template: '¡Buenos días!',
      clipId: 'clip_greet',
      cooldownTicks: 0,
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
    ...?extraRules,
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
