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

/// Test progress store wrapping [PalabrasStore] and implementing
/// [TownProgressStore] so engine tests exercise real SRS spacing alongside
/// met/recheck/fully-learned gates.
class _TestTownProgressStore implements ProgressStore, TownProgressStore {
  _TestTownProgressStore(this._clock)
    : _inner = PalabrasStore(_MemoryKeyValueStore(), _clock);

  final _MutableClock _clock;
  final PalabrasStore _inner;
  final Set<String> _met = <String>{};
  final Set<String> _needsRecheck = <String>{};
  final Set<String> _fullyLearned = <String>{};
  final Map<String, SkillRecord> _readRecords = <String, SkillRecord>{};

  @override
  bool isMet(String w) => _met.contains(w);

  @override
  bool needsSessionRecheck(String w) => _needsRecheck.contains(w);

  @override
  void markMet(String w) {
    if (_met.add(w)) {
      _needsRecheck.add(w);
    }
  }

  void clearRecheck(String w) {
    _needsRecheck.remove(w);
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
  WordRecord heard(String w) => _inner.heard(w);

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
    required this.layout,
    required this.items,
    required this.rooms,
    required this.npcs,
  });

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
  List<TownDialogueRule> get dialogueRules => const [];

  @override
  Map<int, Map<String, String>> get countWords => const {};

  @override
  Map<String, String> get digitWords => const {};

  @override
  Map<String, String> get signs => const {};
}

CharacterAppearance _appearance([List<String> gearIds = const []]) =>
    CharacterAppearance(
      bodyId: 'body_1',
      skinToneId: 'tone_1',
      hairId: 'hair_1',
      hairColorId: 'hc_1',
      accentColorId: 'ac_1',
      gearIds: gearIds,
    );

_TestTownPack _buildSamplePack({
  Map<String, TownItem>? extraItems,
  List<TownBuilding>? extraBuildings,
}) {
  final buildings = [
    TownBuilding(
      id: 'home',
      nodeId: 'n_home',
      entryRoomId: 'home_room',
      primaryArea: NeedArea.messyHome,
    ),
    TownBuilding(
      id: 'market',
      nodeId: 'n_market',
      entryRoomId: 'market_room',
      primaryArea: NeedArea.hungry,
    ),
    TownBuilding(
      id: 'cafe',
      nodeId: 'n_cafe',
      entryRoomId: 'cafe_room',
      primaryArea: NeedArea.lonely,
      unlockWords: const ['coffee'],
    ),
    TownBuilding(
      id: 'clinic',
      nodeId: 'n_clinic',
      entryRoomId: 'clinic_room',
      primaryArea: NeedArea.tired,
      lockedUntilLevel: CefrLevel.a2,
    ),
    TownBuilding(
      id: 'office',
      nodeId: 'n_office',
      entryRoomId: 'office_room',
      primaryArea: NeedArea.bills,
    ),
    ...?extraBuildings,
  ];

  final nodes = [
    const TownNode(id: 'n_home', x: 0, y: 0),
    const TownNode(id: 'n_market', x: 10, y: 0),
    const TownNode(id: 'n_cafe', x: 20, y: 0),
    const TownNode(id: 'n_clinic', x: 20, y: 10),
    const TownNode(id: 'n_office', x: 10, y: 10),
    const TownNode(id: 'n_plaza', x: 30, y: 10),
  ];

  final streets = [
    TownStreet(id: 'st_1', fromNodeId: 'n_home', toNodeId: 'n_market'),
    TownStreet(id: 'st_2', fromNodeId: 'n_market', toNodeId: 'n_cafe'),
    TownStreet(id: 'st_3', fromNodeId: 'n_cafe', toNodeId: 'n_clinic'),
    TownStreet(id: 'st_4', fromNodeId: 'n_market', toNodeId: 'n_office'),
    TownStreet(id: 'st_5', fromNodeId: 'n_clinic', toNodeId: 'n_plaza'),
  ];

  final rooms = {
    'home_room': TownRoomLayout(
      id: 'home_room',
      buildingId: 'home',
      level: CefrLevel.a1,
      sizeW: 100,
      sizeH: 80,
      spots: const {
        'corner': (x: 10, y: 10),
        'shelf': (x: 20, y: 15),
        'wall': (x: 30, y: 5),
      },
    ),
    'market_room': TownRoomLayout(
      id: 'market_room',
      buildingId: 'market',
      level: CefrLevel.a1,
      sizeW: 120,
      sizeH: 80,
      touchAreas: const [
        TownTouchArea(
          id: 'ta_bread',
          itemId: 'bread',
          x: 5,
          y: 5,
          w: 10,
          h: 10,
        ),
        TownTouchArea(
          id: 'ta_apple',
          itemId: 'apple',
          x: 20,
          y: 5,
          w: 10,
          h: 10,
        ),
        TownTouchArea(
          id: 'ta_table',
          itemId: 'table',
          x: 35,
          y: 5,
          w: 10,
          h: 10,
        ),
        TownTouchArea(
          id: 'ta_radio',
          itemId: 'radio',
          x: 50,
          y: 5,
          w: 10,
          h: 10,
        ),
        TownTouchArea(id: 'ta_fan', itemId: 'fan', x: 65, y: 5, w: 10, h: 10),
      ],
    ),
    'cafe_room': TownRoomLayout(
      id: 'cafe_room',
      buildingId: 'cafe',
      level: CefrLevel.a1,
      sizeW: 100,
      sizeH: 80,
    ),
    'clinic_room': TownRoomLayout(
      id: 'clinic_room',
      buildingId: 'clinic',
      level: CefrLevel.a2,
      sizeW: 100,
      sizeH: 80,
    ),
    'office_room': TownRoomLayout(
      id: 'office_room',
      buildingId: 'office',
      level: CefrLevel.a1,
      sizeW: 100,
      sizeH: 80,
    ),
  };

  final items = <String, TownItem>{
    'bread': TownItem(
      id: 'bread',
      lemma: 'bread',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      isCore: true,
    ),
    'apple': TownItem(
      id: 'apple',
      lemma: 'apple',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      isCore: true,
    ),
    'coffee': TownItem(
      id: 'coffee',
      lemma: 'coffee',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.lonely,
      isCore: true,
    ),
    'nap': TownItem(
      id: 'nap',
      lemma: 'nap',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.tired,
      isCore: true,
    ),
    'broom': TownItem(
      id: 'broom',
      lemma: 'broom',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.messyHome,
      isCore: true,
    ),
    'invoice': TownItem(
      id: 'invoice',
      lemma: 'invoice',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.bills,
      isCore: true,
    ),
    'table': TownItem(
      id: 'table',
      lemma: 'table',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'home_item', 'enables:coffee_visits'},
    ),
    'radio': TownItem(
      id: 'radio',
      lemma: 'radio',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'home_item', 'enables:town_news'},
    ),
    'fan': TownItem(
      id: 'fan',
      lemma: 'fan',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'home_item', 'enables:room_cooling'},
    ),
    ...?extraItems,
  };

  final npcs = {
    'npc_ana': TownNpc(
      id: 'npc_ana',
      name: 'Ana',
      role: 'baker',
      homeBuildingId: 'market',
      appearance: _appearance(),
    ),
    'npc_luis': TownNpc(
      id: 'npc_luis',
      name: 'Luis',
      role: 'clerk',
      homeBuildingId: 'office',
      appearance: _appearance(),
    ),
    'npc_sol': TownNpc(
      id: 'npc_sol',
      name: 'Sol',
      role: 'neighbor',
      appearance: _appearance(),
    ),
  };

  return _TestTownPack(
    layout: TownLayout(nodes: nodes, streets: streets, buildings: buildings),
    items: items,
    rooms: rooms,
    npcs: npcs,
  );
}

void main() {
  final baseTime = DateTime.utc(2026, 12, 1, 14).millisecondsSinceEpoch;

  group('1. Two clocks & sleep refresh determinism', () {
    test('real clock advances due needs without changing townDay', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(42),
        initialAppearance: _appearance(),
      );

      engine.recordWordMet('bread');
      progress.answer('bread', Skill.ear, ok: true, intro: true);
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
      expect(engine.state.townDay, 1);

      // Advance real clock by 2 days without sleeping in Town.
      clock.advanceDays(2);
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.high);
      expect(engine.state.townDay, 1);
    });

    test('town clock steps morning -> night and clamps; sleep refreshes', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();

      final engineA1 = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
        initialAppearance: _appearance(),
      );
      final engineA2 = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
        initialAppearance: _appearance(),
      );
      final engineB = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(999),
        initialAppearance: _appearance(),
      );

      expect(engineA1.dailyState, engineA2.dailyState);

      // Step through time blocks and clamp at night.
      expect(engineA1.state.timeBlock, TownTimeBlock.morning);
      expect(engineA1.completeStop().timeBlock, TownTimeBlock.midday);
      expect(engineA1.completeStop().timeBlock, TownTimeBlock.afternoon);
      expect(engineA1.completeStop().timeBlock, TownTimeBlock.evening);
      expect(engineA1.completeStop().timeBlock, TownTimeBlock.night);
      expect(engineA1.completeStop().timeBlock, TownTimeBlock.night);
      expect(engineA1.stopsCompletedInTownDay, 5);
      expect(engineA1.state.townDay, 1);

      // Cannot sleep away from home.
      expect(
        engineA1.dispatch(const TravelTo('market')),
        isA<TownTravelledEvent>(),
      );
      expect(
        engineA1.dispatch(const SleepAtHome()),
        const TownNoOpEvent(reason: 'not_at_home'),
      );

      // Return home and sleep -> townDay 2, morning, cooldowns tick down,
      // and same-seed engines produce identical dailyState.
      expect(
        engineA1.dispatch(const TravelTo('home')),
        isA<TownTravelledEvent>(),
      );
      final saveWithCooldown = TownSave(
        townDay: engineA1.state.townDay,
        timeBlock: engineA1.state.timeBlock,
        currentBuildingId: engineA1.state.currentBuildingId,
        currentRoomId: engineA1.state.currentRoomId,
        money: engineA1.state.money,
        slumpLevel: engineA1.slumpLevel,
        appearance: engineA1.state.appearance,
        dialogueCooldowns: const {'rule_a': 2, 'rule_b': 1},
        worldFlags: engineA1.exportSave().worldFlags,
        normalDailyNeedTarget: engineA1.normalDailyNeedTarget,
        lastRealDayUtc: engineA1.lastRealDayUtc,
      );
      engineA1.loadSave(saveWithCooldown);

      final sleepEvent = engineA1.dispatch(const SleepAtHome());
      expect(
        sleepEvent,
        const TownDayAdvancedEvent(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
          passedOut: false,
        ),
      );
      expect(engineA1.stopsCompletedInTownDay, 0);
      expect(engineA1.exportSave().dialogueCooldowns, {'rule_a': 1});

      // Same seed on engineA2 sleep gives identical dailyState; different seed diverges.
      engineA2.dispatch(const SleepAtHome());
      engineB.dispatch(const SleepAtHome());
      expect(engineA1.dailyState, engineA2.dailyState);
      expect(engineA1.dailyState == engineB.dailyState, isFalse);
    });
  });

  group('2. Five need areas & unmet-word-zero-need rule', () {
    test('unmet words and non-core words produce zero need', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final extra = {
        'non_core_snack': TownItem(
          id: 'non_core_snack',
          lemma: 'non_core_snack',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          area: NeedArea.hungry,
          isCore: false,
        ),
      };
      final pack = _buildSamplePack(extraItems: extra);
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(1),
        initialAppearance: _appearance(),
      );

      // Non-core word is met and due, but unmet core words must keep need at none.
      engine.recordWordMet('non_core_snack');
      progress.answer('non_core_snack', Skill.ear, ok: true, intro: true);
      clock.advanceDays(2);
      engine.syncClock();

      for (final area in NeedArea.values) {
        expect(engine.state.areaNeeds[area], NeedSeverity.none);
      }
      expect(engine.state.buildingNeeds, isEmpty);
    });

    test('capped share severity across all five areas and buildingNeeds filtering', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final extraItems = <String, TownItem>{
        for (var i = 1; i <= 8; i++)
          'food_$i': TownItem(
            id: 'food_$i',
            lemma: 'food_$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.hungry,
            isCore: true,
          ),
        for (var i = 1; i <= 3; i++)
          'bill_$i': TownItem(
            id: 'bill_$i',
            lemma: 'bill_$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.bills,
            isCore: true,
          ),
        for (var i = 1; i <= 3; i++)
          'clean_$i': TownItem(
            id: 'clean_$i',
            lemma: 'clean_$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.messyHome,
            isCore: true,
          ),
        for (var i = 1; i <= 29; i++)
          'rest_$i': TownItem(
            id: 'rest_$i',
            lemma: 'rest_$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.tired,
            isCore: true,
          ),
      };
      final pack = _buildSamplePack(extraItems: extraItems);
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(1),
        initialAppearance: _appearance(),
      );

      // Hungry: 10 met, 1 due -> 10% -> low.
      for (final id in [
        'bread',
        'apple',
        for (var i = 1; i <= 8; i++) 'food_$i',
      ]) {
        engine.recordWordMet(id);
        progress.answer(id, Skill.ear, ok: true, intro: true);
      }
      // Bills: 4 met, 1 due -> 25% -> medium.
      for (final id in ['invoice', 'bill_1', 'bill_2', 'bill_3']) {
        engine.recordWordMet(id);
        progress.answer(id, Skill.ear, ok: true, intro: true);
      }
      // MessyHome: 4 met, 3 due -> 75% -> high.
      for (final id in ['broom', 'clean_1', 'clean_2', 'clean_3']) {
        engine.recordWordMet(id);
        progress.answer(id, Skill.ear, ok: true, intro: true);
      }
      // Tired: 30 met, 30 due -> 100% -> capped at high. (clinic is locked at A1!)
      for (final id in ['nap', for (var i = 1; i <= 29; i++) 'rest_$i']) {
        engine.recordWordMet(id);
        progress.answer(id, Skill.ear, ok: true, intro: true);
      }
      // Lonely: 1 met, 1 due -> 100% -> high. (cafe locked until coffee known!)
      engine.recordWordMet('coffee');
      progress.answer('coffee', Skill.ear, ok: true, intro: true);

      // Push future due dates out for the non-due subset by answering right again.
      clock.advanceDays(2);
      for (final id in ['apple', for (var i = 1; i <= 8; i++) 'food_$i']) {
        progress.answer(id, Skill.ear, ok: true);
      }
      for (final id in ['bill_1', 'bill_2', 'bill_3']) {
        progress.answer(id, Skill.ear, ok: true);
      }
      progress.answer('clean_3', Skill.ear, ok: true);

      engine.syncClock();

      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.low);
      expect(engine.state.areaNeeds[NeedArea.bills], NeedSeverity.medium);
      expect(engine.state.areaNeeds[NeedArea.messyHome], NeedSeverity.high);
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.high);
      expect(engine.state.areaNeeds[NeedArea.lonely], NeedSeverity.high);

      // Clinic is locked at A1 so omitted from buildingNeeds; cafe is unlocked
      // because coffee was answered right (no longer needsSessionRecheck).
      expect(engine.state.buildingNeeds['market'], {NeedArea.hungry});
      expect(engine.state.buildingNeeds['office'], {NeedArea.bills});
      expect(engine.state.buildingNeeds['home'], {NeedArea.messyHome});
      expect(engine.state.buildingNeeds['cafe'], {NeedArea.lonely});
      expect(engine.state.buildingNeeds.containsKey('clinic'), isFalse);

      // TownSnapshot exposes only qualitative NeedSeverity (never raw counts).
      expect(engine.state.areaNeeds.keys.toSet(), NeedArea.values.toSet());
    });
  });

  group('3. Binge-day slump immunity', () {
    test(
      'binge batch + normalDailyNeedTarget cleared next day keeps slump at 0',
      () {
        final clock = _MutableClock(baseTime);
        final progress = _TestTownProgressStore(clock);
        final bingeItems = <String, TownItem>{
          for (var i = 1; i <= 25; i++)
            'binge_$i': TownItem(
              id: 'binge_$i',
              lemma: 'binge_$i',
              kind: ItemKind.word,
              level: CefrLevel.a1,
              area: NeedArea.hungry,
              isCore: true,
            ),
        };
        final pack = _buildSamplePack(extraItems: bingeItems);
        final engine = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(5),
          initialAppearance: _appearance(),
        );

        // Day 1: meet 25 new words.
        for (var i = 1; i <= 25; i++) {
          final w = 'binge_$i';
          engine.recordWordMet(w);
          progress.answer(w, Skill.ear, ok: true, intro: true);
        }

        // Day 2: 25 binge reviews become due; clear 4 needs (normalDailyNeedTarget).
        clock.advanceDays(1);
        engine.syncClock();
        expect(engine.slumpLevel, 0);
        expect(engine.bingeImmunityActive, isTrue);

        for (var i = 0; i < 4; i++) {
          engine.completeStop(clearedNeedArea: NeedArea.hungry);
        }

        // Day 3: slump remains 0 despite 21 binge reviews remaining due.
        clock.advanceDays(1);
        engine.syncClock();
        expect(engine.slumpLevel, 0);
        expect(engine.state.slumpTier, SlumpTier.none);
      },
    );

    test(
      'binge batch + fewer than target cleared next day escalates slump',
      () {
        final clock = _MutableClock(baseTime);
        final progress = _TestTownProgressStore(clock);
        final bingeItems = <String, TownItem>{
          for (var i = 1; i <= 25; i++)
            'binge_$i': TownItem(
              id: 'binge_$i',
              lemma: 'binge_$i',
              kind: ItemKind.word,
              level: CefrLevel.a1,
              area: NeedArea.hungry,
              isCore: true,
            ),
        };
        final pack = _buildSamplePack(extraItems: bingeItems);
        final engine = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(5),
          initialAppearance: _appearance(),
        );

        for (var i = 1; i <= 25; i++) {
          final w = 'binge_$i';
          engine.recordWordMet(w);
          progress.answer(w, Skill.ear, ok: true, intro: true);
        }

        // Day 2: binge reviews become due; clear only 1 (< target 4).
        clock.advanceDays(1);
        engine.syncClock();
        expect(engine.slumpLevel, 0);
        engine.completeStop(clearedNeedArea: NeedArea.hungry);

        clock.advanceDays(1);
        engine.syncClock();
        expect(engine.slumpLevel, 1);
        expect(engine.state.slumpTier, SlumpTier.mild);
      },
    );
  });

  group('4. Slump state machine, zero-cost pass-out & recovery', () {
    test('zero met words never escalates slump even after 10 skipped days', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: _buildSamplePack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(3),
        initialAppearance: _appearance(),
      );

      clock.advanceDays(10);
      expect(engine.syncClock(), isNull);
      expect(engine.slumpLevel, 0);
      expect(engine.state.slumpTier, SlumpTier.none);
    });

    test('missed days escalate smoothly, pass-out is zero-cost, recovery steps 1 by 1', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(12),
        initialMoney: 40,
        initialAppearance: _appearance(),
        economyConfig: const TownEconomyConfig(
          itemPrices: {'table': 15},
          shopCatalogByBuilding: {
            'market': ['table'],
          },
        ),
      );

      // Buy and place a home item, then travel away to market.
      engine.dispatch(const TravelTo('market'));
      engine.dispatch(const BuyItem('table'));
      engine.dispatch(const TravelTo('home'));
      engine.dispatch(const PlaceHomeItem('table', spotId: 'corner'));
      engine.dispatch(const TravelTo('market'));

      // Meet a word so needs become due starting tomorrow.
      engine.recordWordMet('bread');
      progress.answer('bread', Skill.ear, ok: true, intro: true);
      final wordSnapshotBefore = progress.export();

      // Advance 1 day so 'bread' becomes due on Day 2 -> Day 3 causes 1 escalation.
      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.slumpLevel, 0);

      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.slumpLevel, 1);
      expect(engine.state.slumpTier, SlumpTier.mild);

      // Skip 2 more days -> level 3 (heavy).
      clock.advanceDays(2);
      engine.syncClock();
      expect(engine.slumpLevel, 3);
      expect(engine.state.slumpTier, SlumpTier.heavy);

      // Skip 3 more days -> level 6 (passedOut!), wakes up at home!
      clock.advanceDays(3);
      final passOut = engine.syncClock();
      expect(
        passOut,
        const TownDayAdvancedEvent(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
          passedOut: true,
        ),
      );
      expect(engine.slumpLevel, kMaxSlumpLevel);
      expect(engine.state.slumpTier, SlumpTier.passedOut);
      expect(engine.state.currentBuildingId, 'home');
      expect(engine.state.currentRoomId, 'home_room');
      expect(engine.state.timeBlock, TownTimeBlock.morning);

      // Zero-cost guarantee: money, owned items, placement, and progress untouched.
      expect(engine.state.money, 25);
      expect(engine.state.ownedHomeItems, ['table']);
      expect(engine.state.homeItemStates, {'table': true});
      expect(engine.hasHomeCapability('coffee_visits'), isTrue);
      expect(progress.export(), wordSnapshotBefore);

      // Incremental recovery: 6 -> 5 -> 4 -> 3 -> 2 -> 1 -> 0.
      const expectedTiers = [
        SlumpTier.heavy, // 5
        SlumpTier.heavy, // 4
        SlumpTier.heavy, // 3
        SlumpTier.mild, // 2
        SlumpTier.mild, // 1
        SlumpTier.none, // 0
      ];
      for (var i = 0; i < expectedTiers.length; i++) {
        engine.completeStop(clearedNeedArea: NeedArea.hungry);
        expect(engine.slumpLevel, 5 - i);
        expect(engine.state.slumpTier, expectedTiers[i]);
      }
    });

    test('active daily player at slump 0 meeting normalDailyNeedTarget stays at slump 0 (no oscillation)', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final items = <String, TownItem>{
        for (var i = 1; i <= 6; i++)
          'snack_$i': TownItem(
            id: 'snack_$i',
            lemma: 'snack_$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.hungry,
            isCore: true,
          ),
      };
      final pack = _buildSamplePack(extraItems: items);
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(4),
        normalDailyNeedTarget: 4,
        initialAppearance: _appearance(),
      );

      // Meet 6 words (< binge threshold 8) so binge immunity is NOT active.
      for (var i = 1; i <= 6; i++) {
        final w = 'snack_$i';
        engine.recordWordMet(w);
        progress.answer(w, Skill.ear, ok: true, intro: true);
      }

      // Day 2: words are due, binge immunity is false, slump is 0.
      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.slumpLevel, 0);
      expect(engine.bingeImmunityActive, isFalse);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.high);

      // Meet normalDailyNeedTarget (4) while due words remain.
      for (var i = 0; i < 4; i++) {
        engine.completeStop(clearedNeedArea: NeedArea.hungry);
      }
      expect(engine.needsClearedToday, 4);
      expect(engine.slumpLevel, 0);

      // Day 3 & Day 4: stays at slump 0 (SlumpTier.none) with no 0->1->0->1 oscillation.
      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.slumpLevel, 0);
      expect(engine.state.slumpTier, SlumpTier.none);

      for (var i = 0; i < 4; i++) {
        engine.completeStop(clearedNeedArea: NeedArea.hungry);
      }
      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.slumpLevel, 0);
      expect(engine.state.slumpTier, SlumpTier.none);
    });
  });

  group('5. Economy, unlocks, S1-S10 & SpeakingTier', () {
    test('building locks (level, unlockWords, situation) & BFS routeStreetIds', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final items = <String, TownItem>{
        's1_a': TownItem(
          id: 's1_a',
          lemma: 's1_a',
          kind: ItemKind.word,
          level: CefrLevel.a2,
          situationId: 's1',
          isCore: true,
        ),
        's1_b': TownItem(
          id: 's1_b',
          lemma: 's1_b',
          kind: ItemKind.word,
          level: CefrLevel.a2,
          situationId: 's1',
          isCore: true,
        ),
        's2_a': TownItem(
          id: 's2_a',
          lemma: 's2_a',
          kind: ItemKind.word,
          level: CefrLevel.a2,
          situationId: 's2',
          isCore: true,
        ),
      };
      final extraBuilding = TownBuilding(
        id: 'plaza',
        nodeId: 'n_plaza',
        entryRoomId: 'plaza_room',
      );
      final pack = _buildSamplePack(
        extraItems: items,
        extraBuildings: [extraBuilding],
      );
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        initialAppearance: _appearance(),
        economyConfig: const TownEconomyConfig(
          buildingSituationRequirements: {'plaza': 's2'},
        ),
      );

      // At A1: cafe (unlockWords: coffee), clinic (A2), plaza (s2) are locked.
      expect(
        engine.dispatch(const TravelTo('cafe')),
        const TownNoOpEvent(reason: 'building_locked'),
      );
      expect(
        engine.dispatch(const TravelTo('clinic')),
        const TownNoOpEvent(reason: 'building_locked'),
      );
      expect(
        engine.dispatch(const TravelTo('plaza')),
        const TownNoOpEvent(reason: 'building_locked'),
      );
      expect(engine.unlockedSituations, isEmpty);

      // Market is unlocked at A1; route home -> market uses st_1.
      expect(
        engine.dispatch(const TravelTo('market')),
        const TownTravelledEvent(
          fromBuildingId: 'home',
          toBuildingId: 'market',
          roomId: 'market_room',
          routeStreetIds: ['st_1'],
        ),
      );

      // Learn 'coffee' -> cafe unlocks; promote to A2 -> clinic & s1 unlock, s2 still locked.
      engine.recordWordMet('coffee');
      progress.answer('coffee', Skill.ear, ok: true, intro: true);
      progress.setCefr('A2', a1Done: true);
      engine.syncClock();

      expect(engine.isBuildingUnlocked('cafe'), isTrue);
      expect(engine.isBuildingUnlocked('clinic'), isTrue);
      expect(engine.unlockedSituations, {'s1'});
      expect(engine.isItemUnlocked('s1_a'), isTrue);
      expect(engine.isItemUnlocked('s2_a'), isFalse);
      expect(engine.isBuildingUnlocked('plaza'), isFalse);

      // Travel market -> clinic uses BFS ['st_2', 'st_3'].
      expect(
        engine.dispatch(const TravelTo('clinic')),
        const TownTravelledEvent(
          fromBuildingId: 'market',
          toBuildingId: 'clinic',
          roomId: 'clinic_room',
          routeStreetIds: ['st_2', 'st_3'],
        ),
      );

      // Know 1/2 core items in s1 (50% >= 0.5 threshold) -> s2 & plaza unlock!
      engine.recordWordMet('s1_a');
      progress.answer('s1_a', Skill.ear, ok: true, intro: true);
      engine.syncClock();

      expect(engine.unlockedSituations, {'s1', 's2'});
      expect(engine.isItemUnlocked('s2_a'), isTrue);
      expect(engine.isBuildingUnlocked('plaza'), isTrue);
    });

    test('SpeakingTier.receptiveFirst vs SpeakingTier.active gating', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack(
        extraItems: {
          'active_word': TownItem(
            id: 'active_word',
            lemma: 'active_word',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            speakingTier: SpeakingTier.active,
            area: NeedArea.hungry,
            isCore: true,
          ),
          'receptive_word': TownItem(
            id: 'receptive_word',
            lemma: 'receptive_word',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            speakingTier: SpeakingTier.receptiveFirst,
            area: NeedArea.tired,
            isCore: true,
          ),
        },
      );
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(1),
        initialAppearance: _appearance(),
      );

      // Presume both words: openForSpeaking becomes true, ear.etapa = 3, ear.bien = 0.
      progress.presume(
        const ['active_word', 'receptive_word'],
        const [],
        const [],
      );
      engine.syncClock();

      // Active opens immediately when openForSpeaking is true.
      expect(engine.isItemEligibleForSpeaking('active_word'), isTrue);
      expect(engine.eligibleSkillsFor('active_word'), {
        Skill.ear,
        Skill.read,
        Skill.mouth,
      });

      // ReceptiveFirst must stay in ear/read until receptive passes >= 2 (with ear >= 1).
      expect(engine.isItemEligibleForSpeaking('receptive_word'), isFalse);
      expect(engine.eligibleSkillsFor('receptive_word'), {
        Skill.ear,
        Skill.read,
      });

      // Even if mouth is due, receptiveFirst mouth does not trigger a need before threshold.
      progress.answer('receptive_word', Skill.mouth, ok: false, intro: true);
      clock.advanceMs(15 * 60000);
      // Push ear due date forward so only mouth is due right now.
      progress.answer('receptive_word', Skill.ear, ok: true);
      // Ear passed once (1 < 2): still ineligible for speaking, and due mouth
      // does not trigger NeedArea.tired!
      expect(engine.isItemEligibleForSpeaking('receptive_word'), isFalse);
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.none);

      // Second receptive pass (read or ear) -> opens speaking!
      progress.answer('receptive_word', Skill.read, ok: true);
      expect(engine.isItemEligibleForSpeaking('receptive_word'), isTrue);
      expect(engine.eligibleSkillsFor('receptive_word'), {
        Skill.ear,
        Skill.read,
        Skill.mouth,
      });
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.high);
    });

    test(
      'earning, buying, paying bills/rent & placing functional home items',
      () {
        final clock = _MutableClock(baseTime);
        final progress = _TestTownProgressStore(clock);
        final pack = _buildSamplePack(
          extraItems: {
            'hat': TownItem(
              id: 'hat',
              lemma: 'hat',
              kind: ItemKind.word,
              level: CefrLevel.a2,
              tags: const {'gear'},
            ),
          },
        );
        final engine = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(11),
          initialMoney: 10,
          initialAppearance: _appearance(),
          economyConfig: const TownEconomyConfig(
            itemPrices: {'table': 12, 'radio': 10, 'fan': 8, 'bread': 3},
            shopCatalogByBuilding: {
              'market': ['table', 'radio', 'fan', 'bread'],
            },
          ),
        );

        // Earn money from stops/errands.
        engine.completeStop(rewardMoney: 30);
        expect(engine.state.money, 40);

        // Locked gear rejected on UpdateAppearance.
        expect(
          engine.dispatch(UpdateAppearance(_appearance(['hat']))),
          const TownNoOpEvent(reason: 'gear_locked'),
        );

        // Buy table, radio, fan, bread at market.
        engine.dispatch(const TravelTo('market'));
        expect(
          engine.dispatch(const BuyItem('table')),
          const TownInventoryChangedEvent(
            itemId: 'table',
            money: 28,
            placed: false,
          ),
        );
        expect(
          engine.dispatch(const BuyItem('radio')),
          const TownInventoryChangedEvent(
            itemId: 'radio',
            money: 18,
            placed: false,
          ),
        );
        expect(
          engine.dispatch(const BuyItem('fan')),
          const TownInventoryChangedEvent(
            itemId: 'fan',
            money: 10,
            placed: false,
          ),
        );
        expect(
          engine.dispatch(const BuyItem('bread')),
          const TownInventoryChangedEvent(
            itemId: 'bread',
            money: 7,
            placed: false,
          ),
        );

        // Capabilities are NOT active until placed at home!
        expect(engine.activeHomeCapabilities, isEmpty);
        expect(
          engine.dispatch(const PlaceHomeItem('table', spotId: 'corner')),
          const TownNoOpEvent(reason: 'not_at_home'),
        );

        // Go home and place them.
        engine.dispatch(const TravelTo('home'));
        expect(
          engine.dispatch(const PlaceHomeItem('table', spotId: 'corner')),
          const TownInventoryChangedEvent(
            itemId: 'table',
            money: 7,
            placed: true,
            spotId: 'corner',
          ),
        );
        engine.dispatch(const PlaceHomeItem('radio', spotId: 'shelf'));
        engine.dispatch(const PlaceHomeItem('fan', spotId: 'wall'));
        expect(engine.activeHomeCapabilities, {
          'coffee_visits',
          'town_news',
          'room_cooling',
        });

        // Earn and pay bill/rent.
        expect(
          engine.payExpense(
            expenseId: 'rent_1',
            amount: 25,
            clearedNeedArea: NeedArea.bills,
          ),
          const TownNoOpEvent(reason: 'insufficient_funds'),
        );
        engine.completeStop(rewardMoney: 30);
        expect(
          engine.payExpense(
            expenseId: 'rent_1',
            amount: 25,
            clearedNeedArea: NeedArea.bills,
          ),
          const TownInventoryChangedEvent(
            itemId: 'rent_1',
            money: 12,
            placed: false,
          ),
        );
      },
    );
  });

  group('6. TownSave v1 JSON round-trip', () {
    test('preserves the save after mid-session A1 to A2 promotion', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      expect(packSupportsA1KidMode(pack), isFalse);
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(77),
      );

      final initialFlags = engine.exportSave().worldFlags;
      expect(initialFlags.containsKey(kTownLifeStageFlag), isFalse);
      expect(initialFlags.containsKey(kTownMovedOutFlag), isFalse);

      progress.presume(const [], const [], const [], cefr: 'a2');
      final exported = engine.exportSave();
      expect(exported.worldFlags[kTownLifeStageFlag], kTownLifeStageAdult);
      expect(exported.worldFlags[kTownMovedOutFlag], isTrue);

      engine.loadSave(exported);
      expect(engine.exportSave(), exported);
    });

    test(
      'exportSave -> JSON -> fromJson -> loadSave preserves complete state',
      () {
        final clock = _MutableClock(baseTime);
        final progress = _TestTownProgressStore(clock);
        final pack = _buildSamplePack();
        final engine1 = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(77),
          initialMoney: 50,
          initialAppearance: _appearance(),
          economyConfig: const TownEconomyConfig(
            itemPrices: {'table': 10},
            shopCatalogByBuilding: {
              'market': ['table', 'bread'],
            },
          ),
        );

        for (var i = 1; i <= 10; i++) {
          engine1.recordWordMet('word_$i');
        }
        engine1.dispatch(const TravelTo('market'));
        engine1.dispatch(const BuyItem('table'));
        engine1.dispatch(const TravelTo('home'));
        engine1.dispatch(const PlaceHomeItem('table', spotId: 'corner'));
        engine1.completeStop(
          clearedNeedArea: NeedArea.messyHome,
          rewardMoney: 5,
        );
        clock.advanceDays(1);
        engine1.syncClock();

        final rawSave = engine1.exportSave();
        final jsonText = jsonEncode(rawSave.toJson());
        final decodedSave = TownSave.fromJson(
          jsonDecode(jsonText) as Map<String, dynamic>,
        );

        final engine2 = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(9999),
          initialAppearance: _appearance(),
        );
        engine2.loadSave(decodedSave);

        expect(engine2.state, engine1.state);
        expect(engine2.dailyState, engine1.dailyState);
        expect(engine2.slumpLevel, engine1.slumpLevel);
        expect(engine2.activeHomeCapabilities, engine1.activeHomeCapabilities);
        expect(engine2.bingeImmunityActive, engine1.bingeImmunityActive);
        expect(engine2.state.money, engine1.state.money);
        expect(engine2.state.ownedHomeItems, engine1.state.ownedHomeItems);
        expect(engine2.state.activePlans, engine1.state.activePlans);
        expect(engine2.state.appearance, engine1.state.appearance);
        expect(engine2.exportSave(), engine1.exportSave());
      },
    );
  });

  group('7. Hardening guards', () {
    test('completeStop returns passedOut event after multi-day absence without advancing past morning', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(42),
        initialMoney: 20,
        initialAppearance: _appearance(),
      );

      engine.dispatch(const TravelTo('market'));
      engine.recordWordMet('bread');
      progress.answer('bread', Skill.ear, ok: true, intro: true);

      // Advance 7 days (1 day until due + 6 missed days -> slump level 6 pass-out).
      clock.advanceDays(7);

      final event = engine.completeStop(
        clearedNeedArea: NeedArea.hungry,
        rewardMoney: 50,
      );
      expect(
        event,
        const TownDayAdvancedEvent(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
          passedOut: true,
        ),
      );
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(engine.state.currentBuildingId, 'home');
      expect(engine.state.money, 20);
      expect(engine.slumpLevel, kMaxSlumpLevel);
    });

    test('BuyItem rejects duplicate home items, non-1 count for home items, and clamps negative prices', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      const config = TownEconomyConfig(
        itemPrices: {'table': 12, 'bread': -5},
        defaultItemPrice: -3,
        shopCatalogByBuilding: {
          'market': ['table', 'bread'],
        },
      );
      expect(config.priceFor('bread'), 0);
      expect(config.priceFor('unknown_key'), 0);

      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
        initialMoney: 50,
        initialAppearance: _appearance(),
        economyConfig: config,
      );

      engine.dispatch(const TravelTo('market'));

      // Home item with count != 1 -> invalid_count, money unchanged.
      expect(
        engine.dispatch(const BuyItem('table', count: 2)),
        const TownNoOpEvent(reason: 'invalid_count'),
      );
      expect(engine.state.money, 50);

      // First purchase succeeds.
      expect(
        engine.dispatch(const BuyItem('table')),
        const TownInventoryChangedEvent(
          itemId: 'table',
          money: 38,
          placed: false,
        ),
      );

      // Re-buying owned home item -> already_owned, money unchanged.
      expect(
        engine.dispatch(const BuyItem('table')),
        const TownNoOpEvent(reason: 'already_owned'),
      );
      expect(engine.state.money, 38);

      // Consumable with negative configured price charges 0 (not negative).
      expect(
        engine.dispatch(const BuyItem('bread', count: 3)),
        const TownInventoryChangedEvent(
          itemId: 'bread',
          money: 38,
          placed: false,
        ),
      );
    });

    test('loadSave throws FormatException on malformed lastRealDayUtc and clamps townDay < 1', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        initialAppearance: _appearance(),
      );

      final validSave = engine.exportSave();
      final badDateSave = TownSave.fromJson({
        ...validSave.toJson(),
        'lastRealDayUtc': '2026-02-30',
      });
      expect(() => engine.loadSave(badDateSave), throwsFormatException);

      final unformattedSave = TownSave.fromJson({
        ...validSave.toJson(),
        'lastRealDayUtc': 'not-a-date',
      });
      expect(() => engine.loadSave(unformattedSave), throwsFormatException);

      final zeroDaySave = TownSave.fromJson({
        ...validSave.toJson(),
        'townDay': 0,
      });
      engine.loadSave(zeroDaySave);
      expect(engine.state.townDay, 1);
    });

    test(
      'BuyItem rejects purchases at home or when maxDailyShopStock is 0',
      () {
        final clock = _MutableClock(baseTime);
        final progress = _TestTownProgressStore(clock);
        final pack = _buildSamplePack();

        final engineAtHome = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(7),
          initialMoney: 50,
          initialAppearance: _appearance(),
          economyConfig: const TownEconomyConfig(
            itemPrices: {'bread': 5},
            shopCatalogByBuilding: {
              'market': ['bread'],
            },
          ),
        );
        expect(engineAtHome.state.currentBuildingId, 'home');
        expect(
          engineAtHome.dispatch(const BuyItem('bread')),
          const TownNoOpEvent(reason: 'out_of_stock'),
        );
        expect(engineAtHome.state.money, 50);

        final zeroStockEngine = TownWorldEngine(
          pack: pack,
          progress: progress,
          clock: clock,
          rng: Mulberry32(7),
          initialMoney: 50,
          initialAppearance: _appearance(),
          economyConfig: const TownEconomyConfig(
            itemPrices: {'bread': 5},
            maxDailyShopStock: 0,
            shopCatalogByBuilding: {
              'market': ['bread'],
            },
          ),
        );
        zeroStockEngine.dispatch(const TravelTo('market'));
        expect(
          zeroStockEngine.dispatch(const BuyItem('bread')),
          const TownNoOpEvent(reason: 'out_of_stock'),
        );
        expect(zeroStockEngine.state.money, 50);
      },
    );

    test('payExpense rejects amount <= 0 and duplicate expenseId, and completeStop only clears active needs', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(10),
        initialMoney: 100,
        initialAppearance: _appearance(),
      );

      // Set up an active need in hungry and bills, and escalate slump to 2.
      engine.recordWordMet('bread');
      progress.answer('bread', Skill.ear, ok: true, intro: true);
      engine.recordWordMet('invoice');
      progress.answer('invoice', Skill.ear, ok: true, intro: true);
      clock.advanceDays(3);
      engine.syncClock();
      expect(engine.slumpLevel, 2);
      expect(engine.state.areaNeeds[NeedArea.lonely], NeedSeverity.none);
      expect(engine.state.areaNeeds[NeedArea.bills], NeedSeverity.high);

      // payExpense with amount <= 0 -> invalid_amount.
      expect(
        engine.payExpense(
          expenseId: 'zero_bill',
          amount: 0,
          clearedNeedArea: NeedArea.bills,
        ),
        const TownNoOpEvent(reason: 'invalid_amount'),
      );
      expect(
        engine.payExpense(
          expenseId: 'neg_bill',
          amount: -5,
          clearedNeedArea: NeedArea.bills,
        ),
        const TownNoOpEvent(reason: 'invalid_amount'),
      );
      expect(engine.state.money, 100);
      expect(engine.slumpLevel, 2);
      expect(engine.needsClearedToday, 0);

      // First valid payExpense succeeds and steps down slump.
      expect(
        engine.payExpense(
          expenseId: 'bill_1',
          amount: 15,
          clearedNeedArea: NeedArea.bills,
        ),
        const TownInventoryChangedEvent(
          itemId: 'bill_1',
          money: 85,
          placed: false,
        ),
      );
      expect(engine.slumpLevel, 1);
      expect(engine.needsClearedToday, 1);

      // Repeating payExpense with same expenseId -> already_paid, no money/slump change.
      expect(
        engine.payExpense(
          expenseId: 'bill_1',
          amount: 15,
          clearedNeedArea: NeedArea.bills,
        ),
        const TownNoOpEvent(reason: 'already_paid'),
      );
      expect(engine.state.money, 85);
      expect(engine.slumpLevel, 1);
      expect(engine.needsClearedToday, 1);

      // completeStop on an area with NeedSeverity.none advances town clock only.
      final blockBefore = engine.state.timeBlock;
      final stopEvent = engine.completeStop(clearedNeedArea: NeedArea.lonely);
      expect(stopEvent.passedOut, isFalse);
      expect(stopEvent.timeBlock, isNot(blockBefore));
      expect(engine.slumpLevel, 1);
      expect(engine.needsClearedToday, 1);
    });

    test('loadSave sanitizes invalid building/room, clamps negative money, and syncs elapsed real days', () {
      final clock = _MutableClock(baseTime);
      final progress = _TestTownProgressStore(clock);
      final pack = _buildSamplePack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        initialAppearance: _appearance(),
      );

      // Make 'bread' met and due starting Day 2.
      engine.recordWordMet('bread');
      progress.answer('bread', Skill.ear, ok: true, intro: true);
      final day1Save = engine.exportSave();

      // 1. Nonexistent building & mismatched room -> falls back to homeBuildingId + entryRoomId; negative money -> 0.
      final corruptedSave = TownSave.fromJson({
        ...day1Save.toJson(),
        'currentBuildingId': 'ghost_building',
        'currentRoomId': 'market_room',
        'money': -42,
      });
      engine.loadSave(corruptedSave);
      expect(engine.state.currentBuildingId, 'home');
      expect(engine.state.currentRoomId, 'home_room');
      expect(engine.state.money, 0);

      // Valid building with mismatched room falls back to that building's entryRoomId.
      final mismatchedRoomSave = TownSave.fromJson({
        ...day1Save.toJson(),
        'currentBuildingId': 'market',
        'currentRoomId': 'home_room',
      });
      engine.loadSave(mismatchedRoomSave);
      expect(engine.state.currentBuildingId, 'market');
      expect(engine.state.currentRoomId, 'market_room');

      // 2. Loading a save from 3 real days ago (with active due needs) immediately rolls slump forward.
      clock.advanceDays(3);
      engine.loadSave(day1Save);
      expect(engine.slumpLevel, 2);
      expect(engine.state.slumpTier, SlumpTier.mild);

      final initialSaveEngine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        initialAppearance: _appearance(),
        initialSave: day1Save,
      );
      expect(initialSaveEngine.slumpLevel, 2);
      expect(initialSaveEngine.state.slumpTier, SlumpTier.mild);
    });

    test('evaluateNeeds handles ProgressStore without TownProgressStore', () {
      final clock = _MutableClock(baseTime);
      final progress = PalabrasStore(_MemoryKeyValueStore(), clock);
      final pack = _buildSamplePack();
      final report = evaluateNeeds(
        pack: pack,
        progress: progress,
        atMs: baseTime,
        unlockedBuildingIds: const {'home', 'market'},
      );
      for (final area in NeedArea.values) {
        expect(report.areaNeeds[area], NeedSeverity.none);
      }
      expect(report.buildingNeeds, isEmpty);
    });
  });
}
