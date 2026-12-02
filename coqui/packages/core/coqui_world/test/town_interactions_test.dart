import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

class _MutableClock implements Clock {
  _MutableClock(this._nowMs);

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

class _RecordedAnswer {
  const _RecordedAnswer(this.word, this.skill, this.ok);

  final String word;
  final Skill skill;
  final bool ok;
}

class _TestTownProgressStore implements ProgressStore, TownProgressStore {
  _TestTownProgressStore(this._clock)
    : _inner = PalabrasStore(_MemoryKeyValueStore(), _clock);

  final _MutableClock _clock;
  final PalabrasStore _inner;
  final Set<String> _met = <String>{};
  final Set<String> _needsRecheck = <String>{};
  final Set<String> _fullyLearned = <String>{};
  final Map<String, SkillRecord> _readRecords = <String, SkillRecord>{};

  final List<_RecordedAnswer> answerCalls = <_RecordedAnswer>[];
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
    answerCalls.add(_RecordedAnswer(w, skill, ok));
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

class _TestTownPack implements TownPack {
  _TestTownPack({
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

CharacterAppearance _appearance() => CharacterAppearance(
  bodyId: 'body_1',
  skinToneId: 'tone_1',
  hairId: 'hair_1',
  hairColorId: 'hc_1',
  accentColorId: 'ac_1',
);

_TestTownPack _buildSpanishPack({List<TownDialogueRule>? extraRules}) {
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
      appearance: _appearance(),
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

  return _TestTownPack(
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

Language _arabicLanguage() => Language(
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

TownEconomyConfig _shopConfig() => const TownEconomyConfig(
  shopCatalogByBuilding: {
    'colmado': ['pan', 'pollo', 'bollo', 'sopa'],
  },
  itemPrices: {'pan': 3, 'pollo': 5, 'bollo': 2, 'sopa': 4},
);

void _makeWordDue(
  _TestTownProgressStore progress,
  _MutableClock clock,
  String word, {
  Skill skill = Skill.ear,
}) {
  progress.markMet(word);
  progress.answer(word, skill, ok: false, intro: true);
  clock.advanceMs(15 * 60000);
}

void main() {
  final baseUtcMs = DateTime.utc(2026, 11, 20, 12, 0).millisecondsSinceEpoch;

  group('Free tapping (TapObject outside challenge)', () {
    test('emits TownObjectReactedEvent and never touches ProgressStore', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
      );
      addTearDown(engine.dispose);

      progress.clearLogs();
      final event = engine.dispatch(const TapObject('ta_mesa'));
      expect(
        event,
        const TownObjectReactedEvent(
          touchAreaId: 'ta_mesa',
          itemId: 'mesa',
          clipId: 'clip_mesa',
          label: 'mesa',
        ),
      );

      final signEvent = engine.dispatch(const TapObject('ta_sign'));
      expect(
        signEvent,
        const TownObjectReactedEvent(
          touchAreaId: 'ta_sign',
          itemId: null,
          clipId: null,
          label: 'Casa dulce',
        ),
      );

      expect(
        engine.dispatch(const TapObject('ta_missing')),
        const TownNoOpEvent(reason: 'unknown_touch_area'),
      );
      expect(progress.answerCalls, isEmpty);
      expect(progress.markMetCalls, isEmpty);
      expect(progress.heardCalls, isEmpty);
    });
  });

  group('Listening challenges, RepeatPrompt & WalkAway', () {
    test('auto-picks 3-4 plausible options deterministically, grades first pick only, clears need & steps down slump', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final pack = _buildSpanishPack();
      final saveWithSlump = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(42),
      );
      addTearDown(saveWithSlump.dispose);

      // Two engines with same seed produce identical listening options.
      final e1 = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(99),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      final e2 = TownWorldEngine(
        pack: pack,
        progress: _TestTownProgressStore(clock),
        clock: clock,
        rng: Mulberry32(99),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(e1.dispose);
      addTearDown(e2.dispose);

      final p1 = e1.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final p2 = e2.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(p1.kind, TownPromptKind.listening);
      expect(p1.options.length, inInclusiveRange(3, 4));
      expect(p1.options.any((o) => o.itemId == 'pan'), isTrue);
      expect(p1.options, p2.options);
      expect(e1.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));

      // RepeatPrompt replays dialogue without touching ProgressStore or closing prompt.
      final repeat = e1.dispatch(const RepeatPrompt());
      expect(repeat, isA<TownDialogueEvent>());
      expect((repeat as TownDialogueEvent).dueWordId, 'pan');
      expect(e1.state.activePrompt, isNotNull);
      expect(progress.answerCalls, isEmpty);

      // First pick wrong: grades Skill.ear false once, keeps prompt & need open.
      final wrongId = p1.options.firstWhere((o) => o.itemId != 'pan').itemId!;
      final wrongEvent = e1.dispatch(SubmitListeningPick(wrongId));
      expect(
        wrongEvent,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'bollo',
          correct: false,
          correctionClipId: 'clip_pan',
        ).letOrMatch(wrongId),
      );
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isFalse);
      expect(e1.state.activePrompt, isNotNull);
      expect(e1.needsClearedToday, 0);
      expect(e1.slumpLevel, 2);

      // Second pick right via TapObject: does NOT grade Skill.ear a second time!
      final secondPick = e1.dispatch(const TapObject('ta_pan'));
      expect(
        secondPick,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls.length, 1);
      expect(e1.state.activePrompt, isNull);
      // Still 0 needs cleared because first pick was wrong; word comes back due in 10 min.
      expect(e1.needsClearedToday, 0);
      clock.advanceMs(11 * 60000);
      e1.syncClock();
      expect(e1.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('first pick right clears need, steps down slump, closes prompt', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final pack = _buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(3),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(engine.dispose);

      engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final outcome = engine.dispatch(const TapObject('ta_pan'));
      expect(
        outcome,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isTrue);
      expect(engine.slumpLevel, 1);
      expect(engine.needsClearedToday, 1);
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
    });

    test('WalkAway closes prompt without grading or clearing need', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(5),
      );
      addTearDown(engine.dispose);

      engine.startListeningChallenge(targetWordId: 'pan');
      expect(engine.state.activePrompt, isNotNull);

      final event = engine.dispatch(const WalkAway());
      expect(event, const TownNoOpEvent(reason: 'walked_away'));
      expect(engine.state.activePrompt, isNull);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('re-answering an already-cleared item does not double-credit needsClearedToday or slump recovery while another item in the area remains due', () {
      // Listening case: two hungry items ('pan' and 'pollo') are ear-due.
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'pan');
      _makeWordDue(progress, clock, 'pollo');
      progress.clearLogs();

      final pack = _buildSpanishPack();
      final listeningEngine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(31),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(listeningEngine.dispose);

      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final firstListen = listeningEngine.dispatch(const TapObject('ta_pan'));
      expect((firstListen as TownListeningOutcomeEvent).correct, isTrue);
      expect(listeningEngine.needsClearedToday, 1);
      expect(listeningEngine.slumpLevel, 1);
      expect(
        listeningEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      // Re-running and answering the already-cleared 'pan' must NOT credit again.
      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final secondListen = listeningEngine.dispatch(const TapObject('ta_pan'));
      expect((secondListen as TownListeningOutcomeEvent).correct, isTrue);
      expect(listeningEngine.needsClearedToday, 1);
      expect(listeningEngine.slumpLevel, 1);

      // Speaking case: 'pan' is speaking-eligible & mouth-due; 'pollo' remains ear-due.
      final speechClock = _MutableClock(baseUtcMs);
      final speechProgress = _TestTownProgressStore(speechClock);
      speechProgress.markMet('pan');
      speechProgress.answer('pan', Skill.ear, ok: true);
      speechClock.advanceDays(1);
      speechProgress.answer('pan', Skill.ear, ok: true);
      speechProgress.answer('pan', Skill.mouth, ok: false, intro: true);
      speechClock.advanceMs(15 * 60000);
      // Keep ear non-due while mouth is due, and make 'pollo' ear-due in same area.
      speechProgress.answer('pan', Skill.ear, ok: true);
      _makeWordDue(speechProgress, speechClock, 'pollo', skill: Skill.ear);
      speechProgress.clearLogs();

      final speakingEngine = TownWorldEngine(
        pack: pack,
        progress: speechProgress,
        clock: speechClock,
        rng: Mulberry32(32),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(speechClock.nowMs()),
        ),
      );
      addTearDown(speakingEngine.dispose);

      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final firstSpeech = speakingEngine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (firstSpeech as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(speakingEngine.needsClearedToday, 1);
      expect(speakingEngine.slumpLevel, 1);
      expect(
        speakingEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      // Re-running and answering the already-cleared 'pan' must NOT credit again.
      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final secondSpeech = speakingEngine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (secondSpeech as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(speakingEngine.needsClearedToday, 1);
      expect(speakingEngine.slumpLevel, 1);
    });
  });

  group('Speaking grading & normalization', () {
    test('top-1 only: never accepts alternatives[1..n]', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(1),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
        sceneItemIds: const ['pollo', 'bollo', 'pan'],
      );

      // alternatives[0] is 'bollo', alternatives[1] is 'pollo' -> must treat as wrongValidItem 'bollo'.
      final wrongTop1 = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['bollo', 'pollo'])),
      );
      expect(wrongTop1, isA<TownSpeechOutcomeEvent>());
      final ev1 = wrongTop1 as TownSpeechOutcomeEvent;
      expect(ev1.kind, TownSpeechOutcomeKind.wrongValidItem);
      expect(ev1.matchedItemId, 'bollo');
      expect(progress.answerCalls, isEmpty);

      // Return to speaking, then test garble + 'pollo' in alternatives[1] -> unrecognized.
      engine.retrySpeakingPrompt();
      final unrec = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['xyzgarble', 'pollo'])),
      );
      expect(
        (unrec as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(progress.answerCalls, isEmpty);
    });

    test('digit-to-word normalization, token boundaries, and synonyms', () {
      final pack = _buildSpanishPack();
      expect(normalizeTownSpeech(pack, '3 panes!'), ' tres panes ');
      expect(normalizeTownSpeech(pack, '2 panes'), ' dos panes ');

      // Token boundary: 'empanada' does not contain ' pan '.
      final subBoundary = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['empanada']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'bollo'],
      );
      expect(subBoundary.kind, TownSpeechOutcomeKind.unrecognized);

      // '3 panes' matches 'pan' (plural surface form).
      final digitMatch = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['3 panes']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'bollo'],
      );
      expect(digitMatch.kind, TownSpeechOutcomeKind.accepted);

      // Synonym 'gafas' matches 'espejuelos'.
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'espejuelos', skill: Skill.mouth);
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(2),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(
        targetWordId: 'espejuelos',
        sceneItemIds: const ['espejuelos', 'pan'],
      );
      final res = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['quiero gafas'])),
      );
      expect(
        (res as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isTrue);
      expect(progress.isFullyLearned('espejuelos'), isTrue);
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.none);
    });

    test('wrongValidItem -> retry succeeds cleanly OR confirm/BuyItem records clean mouth miss (ear untouched)', () async {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      progress.markMet('pollo');
      progress.answer('pollo', Skill.ear, ok: true);
      progress.answer('pollo', Skill.ear, ok: true);
      // Make pollo mouth due & ear NOT due.
      clock.advanceDays(3);
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(11),
        economyConfig: _shopConfig(),
        initialMoney: 20,
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));

      // Case A: wrong item -> immediate voice retry -> accepted with zero miss!
      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
      );
      final wrong1 = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['bollo'])),
      );
      expect(
        (wrong1 as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.wrongValidItem,
      );
      expect(engine.state.activePrompt?.kind, TownPromptKind.wrongItemConfirm);
      expect(progress.answerCalls, isEmpty);

      final retryAccepted = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pollo'])),
      );
      expect(
        (retryAccepted as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.ok, isTrue);

      // Case B: wrong item -> BuyItem('pan') records clean mouth miss, ear untouched, need stays open.
      progress.clearLogs();
      _makeWordDue(progress, clock, 'sopa');
      progress.clearLogs();

      final emittedEvents = <TownEvent>[];
      final sub = engine.events.listen(emittedEvents.add);
      addTearDown(sub.cancel);

      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      final wrongSafeWord = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (wrongSafeWord as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.wrongValidItem,
      );
      expect(wrongSafeWord.matchedItemId, 'pan');

      final buyEvent = engine.dispatch(const BuyItem('pan'));
      expect(buyEvent, isA<TownInventoryChangedEvent>());
      await Future<void>.delayed(Duration.zero);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.word, 'sopa');
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isFalse);
      expect(progress.answerCalls.any((c) => c.skill == Skill.ear), isFalse);
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
      expect(
        emittedEvents.any(
          (e) =>
              e is TownSpeechOutcomeEvent &&
              e.targetWordId == 'sopa' &&
              e.kind == TownSpeechOutcomeKind.missed &&
              e.matchedItemId == 'pan',
        ),
        isTrue,
      );

      // Case C: confirmWrongSpokenItem() also records clean mouth miss.
      progress.clearLogs();
      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['bollo'])));
      final missed = engine.confirmWrongSpokenItem();
      expect(
        (missed as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.missed,
      );
      expect(progress.answerCalls.single.word, 'sopa');
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isFalse);
    });

    test('unrecognized / low-confidence / empty / error ASR carry zero penalty; null confidence allowed', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(4),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(targetWordId: 'pan', speakerId: 'don_rafa');

      final badCases = [
        SpeechResult(alternatives: ['pan'], confidence: 0.2),
        SpeechResult(alternatives: ['pan'], confidence: double.nan),
        SpeechResult(alternatives: ['   ']),
        SpeechResult(alternatives: [], error: 'no-speech'),
        SpeechResult(alternatives: ['blabla']),
      ];
      for (final bad in badCases) {
        final ev = engine.dispatch(SubmitSpeech(bad)) as TownSpeechOutcomeEvent;
        expect(ev.kind, TownSpeechOutcomeKind.unrecognized);
        expect(ev.responseText, '¿Perdón?');
        expect(ev.clipId, 'clip_pardon');
      }
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePrompt?.kind, TownPromptKind.speaking);

      // Null confidence is permitted by browsers and accepted.
      final okEv = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: null)),
      ) as TownSpeechOutcomeEvent;
      expect(okEv.kind, TownSpeechOutcomeKind.accepted);
      expect(progress.answerCalls.length, 1);
    });

    test('Arabic / RTL pack speech normalization & digit expansion works', () {
      final arPack = _TestTownPack(
        language: _arabicLanguage(),
        layout: TownLayout(
          nodes: const [TownNode(id: 'n_home', x: 0, y: 0)],
          buildings: [
            TownBuilding(
              id: 'home',
              nodeId: 'n_home',
              entryRoomId: 'home_room',
            ),
          ],
        ),
        items: {
          'khobz': TownItem(
            id: 'khobz',
            lemma: 'خبز',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            forms: const {'singular': 'خبز', 'plural': 'أرغفة'},
          ),
          'shai': TownItem(
            id: 'shai',
            lemma: 'شاي',
            kind: ItemKind.word,
            level: CefrLevel.a1,
          ),
        },
        rooms: const {},
        npcs: const {},
        digitWords: const {'٣': 'ثلاثة'},
      );

      expect(normalizeTownSpeech(arPack, '٣ أَرْغِفَة'), ' ثلاثة ارغفة ');
      final matched = matchTopOneSpeech(
        pack: arPack,
        result: SpeechResult(alternatives: ['٣ أَرْغِفَة']),
        targetWordId: 'khobz',
        sceneItemIds: const ['khobz', 'shai'],
      );
      expect(matched.kind, TownSpeechOutcomeKind.accepted);
    });
  });

  group('Max-1-due-word guard', () {
    test('rejects >1 due word IDs, due line words, and multi-slot rules', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      _makeWordDue(progress, clock, 'pan');
      _makeWordDue(progress, clock, 'sopa');

      final pack = _buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
      );
      addTearDown(engine.dispose);

      expect(
        () => engine.startListeningChallenge(
          targetWordId: 'pan',
          dueWordIds: const ['pan', 'sopa'],
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => engine.startSpeakingChallenge(
          targetWordId: 'pan',
          lineWordIds: const ['pan', 'sopa'],
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(id: 'bad_slot', template: 'x', dueWordSlot: 'a, b'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(id: 'bad_placeholders', template: '{itemA} {itemB}'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(
            id: 'bad_criteria',
            template: '{item}',
            criteria: const {'maxDueWords': 2},
          ),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      // 1 due word alongside non-due known words and context slots passes.
      progress.answer('sopa', Skill.ear, ok: true);
      final okPrompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        lineWordIds: const ['pan', 'sopa'],
        rule: TownDialogueRule(
          id: 'ok_rule',
          template: '{speaker} {place} {item} {count}',
          dueWordSlot: 'item',
        ),
      );
      expect(okPrompt.dueWordId, 'pan');
    });
  });

  group('Plans & real-clock-only grading', () {
    test('resolveScheduledSlot computes laterToday, tomorrow, recurring', () {
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.morning,
          kind: TownPlanKind.laterToday,
        ),
        (townDay: 1, timeBlock: TownTimeBlock.midday),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.night,
          kind: TownPlanKind.laterToday,
        ),
        (townDay: 2, timeBlock: TownTimeBlock.morning),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.afternoon,
          kind: TownPlanKind.tomorrow,
        ),
        (townDay: 2, timeBlock: TownTimeBlock.morning),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 3,
          currentTimeBlock: TownTimeBlock.evening,
          kind: TownPlanKind.recurring,
        ),
        (townDay: 4, timeBlock: TownTimeBlock.evening),
      );
    });

    test('in-world plans resolve on arrival/expiry, recurring reschedules, and grading obeys real UTC clock only', () async {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(15),
      );
      addTearDown(engine.dispose);

      final planEvents = <TownPlanResolvedEvent>[];
      final sub = engine.events.listen((e) {
        if (e is TownPlanResolvedEvent) planEvents.add(e);
      });
      addTearDown(sub.cancel);

      // 1. Word NOT due on real clock -> plays out in-world, gradedOnRealClock: false.
      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday, // day 1 midday
      );
      engine.completeStop(); // day 1 midday at home (still not at colmado)
      engine.dispatch(
        const TravelTo('colmado'),
      ); // arrives at colmado day 1 midday
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isTrue);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isFalse);
      expect(progress.answerCalls, isEmpty);

      // 2. Make 'pan' due on real clock from an earlier UTC day; schedule recurring plan for tomorrow morning.
      _makeWordDue(progress, clock, 'pan');
      clock.advanceDays(3);
      engine.syncClock();
      progress.clearLogs();

      engine.dispatch(const TravelTo('home'));
      final recurring = engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.recurring,
        timeBlock: TownTimeBlock.morning,
      );
      expect(recurring.townDay, 2);

      // Sleep to Town day 2 morning (still same real UTC day!), travel to colmado -> remembered & graded!
      engine.dispatch(const SleepAtHome());
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      final firstResolution = engine.lastResolvedPlans.single;
      expect(firstResolution.remembered, isTrue);
      expect(firstResolution.gradedOnRealClock, isTrue);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isTrue);
      // Recurring plan automatically rescheduled for Town day 3 morning.
      expect(engine.state.activePlans.length, 1);
      expect(engine.state.activePlans.single.townDay, 3);

      // 3. Second Town day on SAME real UTC day: miss recurring plan -> zero extra penalty!
      progress.clearLogs();
      engine.dispatch(const TravelTo('home'));
      engine.dispatch(const SleepAtHome()); // Town day 3 morning at home
      engine.completeStop(); // Town day 3 midday at home -> expires colmado morning plan
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isFalse);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isFalse);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePlans.single.townDay, 4);

      // 4. Save/load round-trip preserves activePlans & recurring IDs & graded today state.
      final savedJson = jsonEncode(engine.exportSave().toJson());
      final restored = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(15),
        initialSave: TownSave.fromJson(
          jsonDecode(savedJson) as Map<String, dynamic>,
        ),
      );
      addTearDown(restored.dispose);
      expect(restored.exportSave(), engine.exportSave());

      // 5. Advance real UTC clock by 3 days so 'pan' is due again -> miss on real clock grades false!
      clock.advanceDays(3);
      restored.dispatch(const SleepAtHome()); // Town day 4 morning
      restored
          .completeStop(); // Town day 4 midday -> expires colmado morning plan
      expect(restored.lastResolvedPlans.single.remembered, isFalse);
      expect(restored.lastResolvedPlans.single.gradedOnRealClock, isTrue);
      expect(progress.answerCalls.single.ok, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(planEvents.length, 3);
    });

    test('recurring plan loaded from past day resolves forgotten and reschedules into the future', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSpanishPack();

      // Past recurring plan (townDay 1 morning) loaded on townDay 5 morning -> schedules townDay 6 morning.
      final engineSameBlock = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(16),
        initialSave: TownSave(
          townDay: 5,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 0,
          slumpLevel: 0,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
          activePlans: const [
            TownPlan(
              id: 'plan_1',
              wordId: 'pan',
              buildingId: 'colmado',
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
            ),
          ],
          worldFlags: const {
            'world.recurringPlanIds': ['plan_1'],
            'world.nextPlanSeq': 1,
          },
        ),
      );
      addTearDown(engineSameBlock.dispose);

      final resolvedSameBlock = engineSameBlock.resolvePlans();
      expect(resolvedSameBlock.length, 1);
      expect(resolvedSameBlock.single.remembered, isFalse);
      expect(engineSameBlock.state.activePlans.length, 1);
      final nextSameBlock = engineSameBlock.state.activePlans.single;
      expect(nextSameBlock.townDay, greaterThanOrEqualTo(5));
      expect(nextSameBlock.townDay, 6);
      expect(nextSameBlock.timeBlock, TownTimeBlock.morning);

      // Past recurring plan (townDay 1 evening) loaded on townDay 5 morning -> schedules townDay 5 evening.
      final engineEarlierBlock = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(17),
        initialSave: TownSave(
          townDay: 5,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 0,
          slumpLevel: 0,
          appearance: _appearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
          activePlans: const [
            TownPlan(
              id: 'plan_1',
              wordId: 'pan',
              buildingId: 'colmado',
              townDay: 1,
              timeBlock: TownTimeBlock.evening,
            ),
          ],
          worldFlags: const {
            'world.recurringPlanIds': ['plan_1'],
            'world.nextPlanSeq': 1,
          },
        ),
      );
      addTearDown(engineEarlierBlock.dispose);

      final resolvedEarlierBlock = engineEarlierBlock.resolvePlans();
      expect(resolvedEarlierBlock.length, 1);
      expect(resolvedEarlierBlock.single.remembered, isFalse);
      expect(engineEarlierBlock.state.activePlans.length, 1);
      final nextEarlierBlock = engineEarlierBlock.state.activePlans.single;
      expect(nextEarlierBlock.townDay, 5);
      expect(nextEarlierBlock.timeBlock, TownTimeBlock.evening);
    });
  });

  group('Quiet mode & A1 vs A2+ bubbles', () {
    test('Quiet mode routes speaking challenges to listening, rejects SubmitSpeech, never grades mouth or sets isFullyLearned', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      progress.markMet('pan');
      progress.answer('pan', Skill.ear, ok: true);
      clock.advanceDays(1);
      progress.answer('pan', Skill.ear, ok: true);
      progress.answer('pan', Skill.mouth, ok: false, intro: true);
      clock.advanceDays(5);
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(8),
        quietMode: true,
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));

      // TapPerson with due word starts listening even if mouth is due & eligible.
      final dlg = engine.dispatch(const TapPerson('don_rafa'));
      expect(dlg, isA<TownDialogueEvent>());
      expect(engine.state.activePrompt?.kind, TownPromptKind.listening);

      // SubmitSpeech rejected in Quiet mode.
      expect(
        engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['pan']))),
        const TownNoOpEvent(reason: 'quiet_mode_no_speaking'),
      );

      // Tapping object grades Skill.ear ONLY, never Skill.mouth or isFullyLearned.
      final pick = engine.dispatch(const TapObject('ta_pan'));
      expect((pick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.isFullyLearned('pan'), isFalse);

      // Explicit startSpeakingChallenge also downgrades to listening in Quiet mode.
      final downgraded = engine.startSpeakingChallenge(targetWordId: 'sopa');
      expect(downgraded.kind, TownPromptKind.listening);
    });

    test('A1 strictly forbids Quiet reply bubbles', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        quietMode: true,
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Gracias', clipId: 'c_q2'),
            ],
          },
        ),
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));

      expect(
        engine.startQuietBubblePrompt(
          speakerId: 'don_rafa',
          promptText: '¿Cómo estás?',
          options: const [
            TownPromptOption(id: 'q1', label: 'Bien'),
            TownPromptOption(id: 'q2', label: 'Gracias'),
          ],
        ),
        isNull,
      );

      final tap = engine.dispatch(const TapPerson('don_rafa'));
      expect(tap, isA<TownDialogueEvent>());
      expect(engine.state.activePrompt, isNull);
      expect(
        engine.dispatch(const SubmitQuietBubble('q1')),
        const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1'),
      );
    });

    test('A2+ Quiet reply bubbles offer 2-3 options, preview on 1st tap, commit on 2nd tap, and give ZERO progress credit', () {
      final clock = _MutableClock(baseUtcMs);
      final progress = _TestTownProgressStore(clock);
      progress.setCefr('A2', a1Done: true);

      final engine = TownWorldEngine(
        pack: _buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(10),
        quietMode: true,
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Muy bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Más o menos', clipId: 'c_q2'),
              TownPromptOption(id: 'q3', label: 'Cansado', clipId: 'c_q3'),
            ],
          },
        ),
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));
      progress.clearLogs();

      final tap = engine.dispatch(const TapPerson('don_rafa'));
      expect(tap, isA<TownDialogueEvent>());
      final prompt = engine.state.activePrompt!;
      expect(prompt.kind, TownPromptKind.quietChoice);
      expect(prompt.allowQuietBubbles, isTrue);
      expect(prompt.options.length, 3);
      expect(prompt.dueWordId, isNull);

      // First tap previews/arms q1.
      final preview1 = engine.dispatch(const SubmitQuietBubble('q1'));
      expect(
        preview1,
        const TownQuietReplyEvent(
          optionId: 'q1',
          text: 'Muy bien',
          clipId: 'c_q1',
        ),
      );
      expect(engine.isQuietBubbleArmed('q1'), isTrue);
      expect(engine.state.activePrompt, isNotNull);

      // Tapping a different option switches armed preview to q2.
      final preview2 = engine.dispatch(const SubmitQuietBubble('q2'));
      expect(
        preview2,
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, 'q2');
      expect(engine.state.activePrompt, isNotNull);

      // Second tap on q2 commits reply and closes prompt.
      final commit = engine.dispatch(const SubmitQuietBubble('q2'));
      expect(
        commit,
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, isNull);
      expect(engine.state.activePrompt, isNull);

      // ZERO progress credit.
      expect(progress.answerCalls, isEmpty);
      expect(progress.markMetCalls, isEmpty);
      expect(progress.heardCalls, isEmpty);
    });

    test('TapPerson skips ungradable due items (mouth-only in Quiet, read-only or speaking-ineligible mouth-only in normal) in favor of actionable due items', () {
      final pack = _buildSpanishPack();

      // 1. Quiet mode: 'bollo' (alphabetically first) is ONLY Skill.mouth-due; 'pan' is Skill.ear-due.
      final quietClock = _MutableClock(baseUtcMs);
      final quietProgress = _TestTownProgressStore(quietClock);
      quietProgress.markMet('bollo');
      quietProgress.answer('bollo', Skill.ear, ok: true);
      quietClock.advanceDays(1);
      quietProgress.answer('bollo', Skill.ear, ok: true);
      quietProgress.answer('bollo', Skill.mouth, ok: false, intro: true);
      quietClock.advanceMs(15 * 60000);
      quietProgress.answer('bollo', Skill.ear, ok: true);
      _makeWordDue(quietProgress, quietClock, 'pan', skill: Skill.ear);

      final quietEngine = TownWorldEngine(
        pack: pack,
        progress: quietProgress,
        clock: quietClock,
        rng: Mulberry32(41),
        quietMode: true,
      );
      addTearDown(quietEngine.dispose);
      quietEngine.dispatch(const TravelTo('colmado'));

      final quietDlg = quietEngine.dispatch(
        const TapPerson('don_rafa'),
      ) as TownDialogueEvent;
      expect(quietDlg.dueWordId, 'pan');
      expect(quietEngine.state.activePrompt?.kind, TownPromptKind.listening);

      // 2. Normal mode: 'bollo' is ONLY Skill.read-due; 'pan' is Skill.ear-due.
      final readClock = _MutableClock(baseUtcMs);
      final readProgress = _TestTownProgressStore(readClock);
      readProgress.markMet('bollo');
      readProgress.answer('bollo', Skill.read, ok: true);
      readClock.advanceDays(2);
      _makeWordDue(readProgress, readClock, 'pan', skill: Skill.ear);

      final readEngine = TownWorldEngine(
        pack: pack,
        progress: readProgress,
        clock: readClock,
        rng: Mulberry32(42),
      );
      addTearDown(readEngine.dispose);
      readEngine.dispatch(const TravelTo('colmado'));

      final readDlg =
          readEngine.dispatch(const TapPerson('don_rafa')) as TownDialogueEvent;
      expect(readDlg.dueWordId, 'pan');
      expect(readEngine.state.activePrompt?.kind, TownPromptKind.listening);

      // 3. Normal mode: 'bollo' is Skill.mouth-due ONLY, but speaking-ineligible (receptiveFirst with 0 ear passes); 'pan' is Skill.ear-due.
      final receptiveFirstPack = _TestTownPack(
        language: pack.language,
        layout: pack.layout,
        items: {
          ...pack.items,
          'bollo': TownItem(
            id: 'bollo',
            lemma: 'bollo',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            speakingTier: SpeakingTier.receptiveFirst,
            area: NeedArea.hungry,
            forms: const {'singular': 'bollo', 'clipId': 'clip_bollo'},
            tags: const {'food', 'bakery'},
            isCore: true,
          ),
        },
        rooms: pack.rooms,
        npcs: pack.npcs,
        dialogueRules: pack.dialogueRules,
        countWords: pack.countWords,
        digitWords: pack.digitWords,
        signs: pack.signs,
      );
      final ineligibleClock = _MutableClock(baseUtcMs);
      final ineligibleProgress = _TestTownProgressStore(ineligibleClock);
      ineligibleProgress.markMet('bollo');
      ineligibleProgress.answer('bollo', Skill.mouth, ok: false, intro: true);
      _makeWordDue(
        ineligibleProgress,
        ineligibleClock,
        'pan',
        skill: Skill.ear,
      );

      final ineligibleEngine = TownWorldEngine(
        pack: receptiveFirstPack,
        progress: ineligibleProgress,
        clock: ineligibleClock,
        rng: Mulberry32(43),
      );
      addTearDown(ineligibleEngine.dispose);
      ineligibleEngine.dispatch(const TravelTo('colmado'));

      expect(
        isWordDueInProgress(
          ineligibleProgress,
          receptiveFirstPack,
          'bollo',
          atMs: ineligibleClock.nowMs(),
          skill: Skill.mouth,
        ),
        isTrue,
      );
      expect(ineligibleEngine.isItemEligibleForSpeaking('bollo'), isFalse);
      final ineligibleDlg = ineligibleEngine.dispatch(
        const TapPerson('don_rafa'),
      ) as TownDialogueEvent;
      expect(ineligibleDlg.dueWordId, 'pan');
      expect(
        ineligibleEngine.state.activePrompt?.kind,
        TownPromptKind.listening,
      );
    });
  });
}

extension on TownListeningOutcomeEvent {
  TownListeningOutcomeEvent letOrMatch(String pickedId) =>
      TownListeningOutcomeEvent(
        targetWordId: targetWordId,
        pickedItemId: pickedId,
        correct: correct,
        correctionClipId: correctionClipId,
      );
}
