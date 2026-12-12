import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'sim_30_days_fixture.dart';

final int _kSimStartMs = DateTime.utc(
  2026,
  11,
  1,
  12,
  0,
).millisecondsSinceEpoch;

final class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

final class _SimClock implements Clock {
  _SimClock(this._nowMs);

  int _nowMs;

  @override
  int nowMs() => _nowMs;

  void advanceDays(int days) {
    _nowMs += days * kUtcDayMs;
  }
}

final class SimDayEntry {
  SimDayEntry({
    required this.day,
    required this.utcDay,
    required this.townDay,
    required this.buildingId,
    required this.dueCountsByArea,
    required this.totalDueEar,
    required this.totalDueMouth,
    required this.totalDueRead,
    required this.activeNeeds,
    required this.slumpLevel,
    required this.slumpTier,
    required this.passOuts,
    required this.money,
    required this.wordsMet,
    required this.wordsLearned,
    required this.ownedHomeItems,
    required this.unlockedSituations,
    required this.plansResolved,
    required this.plansRemembered,
    required this.plansGraded,
    required this.stopsCompleted,
    required this.needsCleared,
    required this.weather,
  });

  final int day;
  final String utcDay;
  final int townDay;
  final String buildingId;
  final Map<NeedArea, int> dueCountsByArea;
  final int totalDueEar;
  final int totalDueMouth;
  final int totalDueRead;
  final Map<NeedArea, NeedSeverity> activeNeeds;
  final int slumpLevel;
  final SlumpTier slumpTier;
  final int passOuts;
  final int money;
  final int wordsMet;
  final int wordsLearned;
  final List<String> ownedHomeItems;
  final List<String> unlockedSituations;
  final int plansResolved;
  final int plansRemembered;
  final int plansGraded;
  final int stopsCompleted;
  final int needsCleared;
  final String weather;

  Map<String, dynamic> toJson() {
    final sortedOwned = [...ownedHomeItems]..sort();
    final sortedSituations = [...unlockedSituations]..sort();
    return {
      'day': day,
      'utcDay': utcDay,
      'townDay': townDay,
      'buildingId': buildingId,
      'dueCountsByArea': {
        for (final area in NeedArea.values)
          area.name: dueCountsByArea[area] ?? 0,
      },
      'totalDueEar': totalDueEar,
      'totalDueMouth': totalDueMouth,
      'totalDueRead': totalDueRead,
      'activeNeeds': {
        for (final area in NeedArea.values)
          area.name: (activeNeeds[area] ?? NeedSeverity.none).name,
      },
      'slumpLevel': slumpLevel,
      'slumpTier': slumpTier.name,
      'passOuts': passOuts,
      'money': money,
      'wordsMet': wordsMet,
      'wordsLearned': wordsLearned,
      'ownedHomeItems': sortedOwned,
      'unlockedSituations': sortedSituations,
      'plansResolved': plansResolved,
      'plansRemembered': plansRemembered,
      'plansGraded': plansGraded,
      'stopsCompleted': stopsCompleted,
      'needsCleared': needsCleared,
      'weather': weather,
    };
  }
}

final class SimDiary {
  SimDiary({
    required this.botId,
    required this.seed,
    required this.startMs,
    required this.days,
  });

  final String botId;
  final int seed;
  final int startMs;
  final List<SimDayEntry> days;

  int get totalPassOuts => days.fold(0, (sum, entry) => sum + entry.passOuts);

  Map<String, dynamic> toJson() => {
    'botId': botId,
    'seed': seed,
    'startMs': startMs,
    'days': [for (final entry in days) entry.toJson()],
  };
}

final class _SimHarness {
  _SimHarness({
    required this.fixture,
    required this.seed,
    required this.startMs,
    CefrLevel? initialLearnerLevel = CefrLevel.a2,
    int initialMoney = 0,
    int normalDailyNeedTarget = kDefaultNormalDailyNeedTarget,
  }) : clock = _SimClock(startMs),
       rng = Mulberry32(seed) {
    progress = PalabrasStore(_MemoryKeyValueStore(), clock);
    engine = TownWorldEngine(
      pack: fixture,
      progress: progress,
      clock: clock,
      rng: rng,
      initialLearnerLevel: initialLearnerLevel,
      initialMoney: initialMoney,
      normalDailyNeedTarget: normalDailyNeedTarget,
      economyConfig: fixture.economyConfig,
    );
  }

  final SimFixturePack fixture;
  final int seed;
  final int startMs;
  final _SimClock clock;
  final Mulberry32 rng;
  late final PalabrasStore progress;
  late final TownWorldEngine engine;

  int dayPassOuts = 0;
  int dayPlansResolved = 0;
  int dayPlansRemembered = 0;
  int dayPlansGraded = 0;
  int dayStopsCompleted = 0;
  final Set<String> _countedPlanEvents = <String>{};

  void resetDailyCounters() {
    dayPassOuts = 0;
    dayPlansResolved = 0;
    dayPlansRemembered = 0;
    dayPlansGraded = 0;
    dayStopsCompleted = 0;
    _countedPlanEvents.clear();
  }

  void advanceDayAndSync() {
    clock.advanceDays(1);
    final ev = engine.syncClock();
    if (ev != null && ev.passedOut) {
      dayPassOuts += 1;
    }
    _captureLastResolvedPlans();
  }

  void _captureLastResolvedPlans() {
    for (final p in engine.lastResolvedPlans) {
      final key =
          '${p.plan.id}:${p.plan.townDay}:${p.plan.timeBlock.name}:${p.remembered}:${p.gradedOnRealClock}';
      if (_countedPlanEvents.add(key)) {
        dayPlansResolved += 1;
        if (p.remembered) dayPlansRemembered += 1;
        if (p.gradedOnRealClock) dayPlansGraded += 1;
      }
    }
  }

  void travelTo(String buildingId) {
    if (engine.state.currentBuildingId == buildingId) return;
    final ev = engine.dispatch(TravelTo(buildingId));
    if (ev is TownDayAdvancedEvent && ev.passedOut) {
      dayPassOuts += 1;
    }
    _captureLastResolvedPlans();
  }

  void completeStop({int rewardMoney = 10}) {
    final ev = engine.completeStop(
      rewardMoney: rewardMoney,
      countsAsNeed: false,
    );
    dayStopsCompleted += 1;
    if (ev.passedOut) {
      dayPassOuts += 1;
    }
    _captureLastResolvedPlans();
  }

  void sleepAtHome() {
    travelTo('home');
    final ev = engine.dispatch(const SleepAtHome());
    if (ev is TownDayAdvancedEvent && ev.passedOut) {
      dayPassOuts += 1;
    }
    _captureLastResolvedPlans();
  }

  List<String> sortedUnlockedItemIds({bool coreOnly = false}) {
    final unlockedSits = engine.unlockedSituations;
    final level = engine.state.learnerLevel;
    final source = coreOnly ? fixture.sortedCoreItemIds : fixture.sortedItemIds;
    return [
      for (final id in source)
        if (isItemUnlocked(
          item: fixture.items[id]!,
          learnerLevel: level,
          unlockedSituations: unlockedSits,
        ))
          id,
    ];
  }

  int countDueCoreWords({int? atMs}) {
    final cutoff = atMs ?? clock.nowMs();
    final earDue = progress.due(Skill.ear, at: cutoff).toSet();
    final mouthDue = progress.due(Skill.mouth, at: cutoff).toSet();
    final readDue = progress.due(Skill.read, at: cutoff).toSet();
    var count = 0;
    for (final item in fixture.items.values) {
      final key = cachedItemProgressKey(item);
      if (!item.isCore || !progress.isMet(key)) continue;
      if (earDue.contains(key) ||
          readDue.contains(key) ||
          (mouthDue.contains(key) &&
              engine.isItemEligibleForSpeaking(item.id))) {
        count += 1;
      }
    }
    return count;
  }

  void meetAndRecheckWord(String wordId) {
    final item = fixture.items[wordId]!;
    final targetBuilding = item.area != null
        ? fixture.buildingForArea(item.area!)
        : 'home';
    if (engine.state.unlockedBuildingIds.contains(targetBuilding)) {
      travelTo(targetBuilding);
    }
    engine.recordWordMet(wordId);
    final speakerId = fixture.npcForBuilding(engine.state.currentBuildingId);
    engine.startListeningChallenge(targetWordId: wordId, speakerId: speakerId);
    final outcome = engine.dispatch(
      SubmitListeningPick(wordId),
    ) as TownListeningOutcomeEvent;
    if (!outcome.correct) {
      throw StateError('Expected correct recheck pick for $wordId');
    }
  }

  void reviewDueWord(
    String wordId, {
    required Skill skill,
    bool simulateAsrGarble = false,
  }) {
    final item = fixture.items[wordId]!;
    final targetBuilding = item.area != null
        ? fixture.buildingForArea(item.area!)
        : 'home';
    if (engine.state.unlockedBuildingIds.contains(targetBuilding)) {
      travelTo(targetBuilding);
    }
    final speakerId = fixture.npcForBuilding(engine.state.currentBuildingId);
    if (skill == Skill.read) {
      progress.answer(cachedItemProgressKey(item), Skill.read, ok: true);
      return;
    }
    if (skill == Skill.mouth && engine.isItemEligibleForSpeaking(wordId)) {
      final sceneIds = [
        wordId,
        for (final ta
            in fixture.rooms[engine.state.currentRoomId]?.touchAreas ??
                const <TownTouchArea>[])
          if (ta.itemId != null && ta.itemId != wordId) ta.itemId!,
      ];
      engine.startSpeakingChallenge(
        targetWordId: wordId,
        speakerId: speakerId,
        sceneItemIds: sceneIds,
      );
      if (simulateAsrGarble) {
        final garble = engine.dispatch(
          SubmitSpeech(SpeechResult(alternatives: ['garblexyz'])),
        ) as TownSpeechOutcomeEvent;
        if (garble.kind != TownSpeechOutcomeKind.unrecognized) {
          throw StateError('Expected unrecognized garble for $wordId');
        }
      }
      final okEvent = engine.dispatch(
        SubmitSpeech(
          SpeechResult(alternatives: [item.lemma], confidence: 0.95),
        ),
      ) as TownSpeechOutcomeEvent;
      if (okEvent.kind != TownSpeechOutcomeKind.accepted) {
        throw StateError('Expected accepted speech for $wordId');
      }
      return;
    }

    engine.startListeningChallenge(targetWordId: wordId, speakerId: speakerId);
    final outcome = engine.dispatch(
      SubmitListeningPick(wordId),
    ) as TownListeningOutcomeEvent;
    if (!outcome.correct) {
      throw StateError('Expected correct listening pick for $wordId');
    }
  }

  /// Clears up to [maxReviews] due words (prioritizing core words first).
  int clearDueWords({
    int maxReviews = 6,
    bool coreOnly = false,
    bool includeGarble = false,
    int dayNumber = 1,
  }) {
    final now = clock.nowMs();
    final earDue = progress.due(Skill.ear, at: now).toSet();
    final mouthDue = progress.due(Skill.mouth, at: now).toSet();
    final readDue = progress.due(Skill.read, at: now).toSet();

    final candidates = <({String id, Skill skill, bool isCore})>[];
    for (final item in fixture.items.values) {
      if (coreOnly && !item.isCore) continue;
      final key = cachedItemProgressKey(item);
      final id = item.id;
      if (earDue.contains(key)) {
        candidates.add((id: id, skill: Skill.ear, isCore: item.isCore));
      } else if (mouthDue.contains(key) &&
          engine.isItemEligibleForSpeaking(id)) {
        candidates.add((id: id, skill: Skill.mouth, isCore: item.isCore));
      } else if (readDue.contains(key)) {
        candidates.add((id: id, skill: Skill.read, isCore: item.isCore));
      }
    }
    candidates.sort((a, b) {
      if (a.isCore != b.isCore) return a.isCore ? -1 : 1;
      final areaA = fixture.items[a.id]!.area?.index ?? 99;
      final areaB = fixture.items[b.id]!.area?.index ?? 99;
      if (areaA != areaB) return areaA.compareTo(areaB);
      return a.id.compareTo(b.id);
    });

    var reviewed = 0;
    for (final c in candidates) {
      if (reviewed >= maxReviews) break;
      reviewDueWord(
        c.id,
        skill: c.skill,
        simulateAsrGarble:
            includeGarble &&
            c.skill == Skill.mouth &&
            (dayNumber + reviewed) % 5 == 0,
      );
      reviewed += 1;
    }
    return reviewed;
  }

  SimDayEntry recordDay(int day, {required int needsClearedThisDay}) {
    final now = clock.nowMs();
    final report = engine.inspectNeeds();
    final earDue = progress.due(Skill.ear, at: now);
    final mouthDue = progress.due(Skill.mouth, at: now);
    final readDue = progress.due(Skill.read, at: now);

    var wordsMet = 0;
    var wordsLearned = 0;
    for (final item in fixture.items.values) {
      if (progress.isMet(cachedItemProgressKey(item))) wordsMet += 1;
      if (progress.isFullyLearned(cachedItemProgressKey(item))) {
        wordsLearned += 1;
      }
    }

    final situations = engine.unlockedSituations.toList()..sort();
    return SimDayEntry(
      day: day,
      utcDay: utcDayKey(now),
      townDay: engine.state.townDay,
      buildingId: engine.state.currentBuildingId,
      dueCountsByArea: report.dueCoreCounts,
      totalDueEar: earDue.length,
      totalDueMouth: mouthDue.length,
      totalDueRead: readDue.length,
      activeNeeds: report.areaNeeds,
      slumpLevel: engine.slumpLevel,
      slumpTier: engine.state.slumpTier,
      passOuts: dayPassOuts,
      money: engine.state.money,
      wordsMet: wordsMet,
      wordsLearned: wordsLearned,
      ownedHomeItems: [...engine.state.ownedHomeItems]..sort(),
      unlockedSituations: situations,
      plansResolved: dayPlansResolved,
      plansRemembered: dayPlansRemembered,
      plansGraded: dayPlansGraded,
      stopsCompleted: dayStopsCompleted,
      needsCleared: needsClearedThisDay,
      weather: engine.dailyState.weather,
    );
  }
}

/// Bot 1: Daily player across 30 days (needs, ASR garble, read, TapObject,
/// TownPlans, new words, economy, home items).
SimDiary runDailyPlayerBot(
  SimFixturePack fixture, {
  required int seed,
  int? startMs,
}) {
  final h = _SimHarness(
    fixture: fixture,
    seed: seed,
    startMs: startMs ?? _kSimStartMs,
    initialLearnerLevel: CefrLevel.a2,
  );
  final days = <SimDayEntry>[];

  // Track which words have received an initial Skill.read touch so Skill.read
  // is also exercised deterministically over the 30-day loop.
  final readTouched = <String>{};
  var cachedSitCount = -1;
  var unlockedAll = const <String>[];
  var unlockedCore = const <String>[];

  for (var day = 1; day <= 30; day++) {
    h.resetDailyCounters();
    if (day > 1) {
      h.advanceDayAndSync();
    }

    // 1. Clear due core/side words across buildings (including occasional ASR garble).
    h.clearDueWords(maxReviews: 4, includeGarble: true, dayNumber: day);

    // 2. Free TapObject on current room sign (zero progress side-effects).
    final currentBuilding = h.engine.state.currentBuildingId;
    final tapEv = h.engine.dispatch(TapObject('sign_$currentBuilding'));
    if (tapEv is! TownObjectReactedEvent) {
      throw StateError('Expected TownObjectReactedEvent on free tap');
    }

    final currentSitCount = h.engine.unlockedSituations.length;
    if (currentSitCount != cachedSitCount) {
      cachedSitCount = currentSitCount;
      unlockedAll = h.sortedUnlockedItemIds();
      unlockedCore = [
        for (final id in unlockedAll)
          if (fixture.items[id]!.isCore) id,
      ];
    }

    // 3. Schedule a plan on odd days for laterToday at colmado (when not there).
    if (day % 2 == 1) {
      if (h.engine.state.currentBuildingId == 'colmado') {
        h.travelTo('home');
      }
      final planWord = unlockedCore.first;
      h.engine.schedulePlan(
        wordId: planWord,
        buildingId: 'colmado',
        kind: day == 1 ? TownPlanKind.recurring : TownPlanKind.laterToday,
      );
    }

    // 4. Advance stops (morning -> evening) while meeting 3 new unlocked words/day
    // and practicing speaking on newly eligible words so wordsLearned grows.
    h.completeStop(rewardMoney: 10);

    // Travel to colmado mid-day to trigger laterToday / recurring plans.
    h.travelTo('colmado');
    h.completeStop(rewardMoney: 10);

    final unmetUnlocked =
        <String>[
          for (final id in unlockedCore)
            if (!h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)))
              id,
        ]..sort((a, b) {
          final itemA = fixture.items[a]!;
          final itemB = fixture.items[b]!;
          // Unlock s1..s3 first (days 1-18), then prioritize A1 core words.
          final wantA2First = day <= 18;
          final byLevel = wantA2First
              ? itemB.level.index.compareTo(itemA.level.index)
              : itemA.level.index.compareTo(itemB.level.index);
          if (byLevel != 0) return byLevel;
          return a.compareTo(b);
        });
    final toMeet = unmetUnlocked.take(3).toList()
      ..sort((a, b) {
        final areaA = fixture.items[a]!.area?.index ?? 99;
        final areaB = fixture.items[b]!.area?.index ?? 99;
        return areaA != areaB ? areaA.compareTo(areaB) : a.compareTo(b);
      });
    for (final id in toMeet) {
      h.meetAndRecheckWord(id);
    }

    // Practice speaking on 1 unlocked word every 3 days that is eligible for
    // speaking and isn't yet fully learned, and touch Skill.read every 6 days.
    if (day % 3 == 0) {
      for (final id in unlockedAll) {
        if (h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)) &&
            !h.progress.isFullyLearned(
              cachedItemProgressKey(fixture.items[id]!),
            ) &&
            h.engine.isItemEligibleForSpeaking(id)) {
          h.reviewDueWord(
            id,
            skill: Skill.mouth,
            simulateAsrGarble: day % 6 == 0,
          );
          break;
        }
      }
    }
    if (day % 6 == 0) {
      for (final id in unlockedAll) {
        if (h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)) &&
            !readTouched.contains(id)) {
          h.progress.answer(
            cachedItemProgressKey(fixture.items[id]!),
            Skill.read,
            ok: true,
          );
          readTouched.add(id);
          break;
        }
      }
    }
    h.completeStop(rewardMoney: 10);

    // 5. Buy and place functional home items when shop is unlocked & affordable.
    if (h.engine.state.unlockedBuildingIds.contains('shop')) {
      for (final homeItemId in const ['item_table', 'item_radio', 'item_fan']) {
        if (!h.engine.state.ownedHomeItems.contains(homeItemId) &&
            h.engine.state.money >= h.engine.priceOf(homeItemId) &&
            (h.engine.dailyState.shopStock['shop']?.contains(homeItemId) ??
                false)) {
          h.travelTo('shop');
          final buyEv = h.engine.dispatch(BuyItem(homeItemId));
          if (buyEv is! TownInventoryChangedEvent) {
            throw StateError('Expected BuyItem success for $homeItemId');
          }
          h.travelTo('home');
          final spotId = switch (homeItemId) {
            'item_table' => 'spot_table',
            'item_radio' => 'spot_radio',
            _ => 'spot_fan',
          };
          final placeEv = h.engine.dispatch(
            PlaceHomeItem(homeItemId, spotId: spotId),
          );
          if (placeEv is! TownInventoryChangedEvent) {
            throw StateError('Expected PlaceHomeItem success for $homeItemId');
          }
        }
      }
    }

    final clearedToday = h.engine.needsClearedToday;
    h.sleepAtHome();
    days.add(h.recordDay(day, needsClearedThisDay: clearedToday));
  }

  return SimDiary(
    botId: 'daily_player',
    seed: seed,
    startMs: h.startMs,
    days: days,
  );
}

/// Bot 2: Skip-a-week bot (Days 1-5 play, Days 6-12 skipped -> pass-out,
/// Days 13-30 recovery).
({
  SimDiary diary,
  int preSkipMoney,
  List<String> preSkipMetWordIds,
  List<String> preSkipLearnedWordIds,
  List<String> preSkipOwnedHomeItems,
  Map<String, bool> preSkipHomeItemStates,
  int passOutMoney,
  List<String> passOutMetWordIds,
  List<String> passOutLearnedWordIds,
  List<String> passOutOwnedHomeItems,
  Map<String, bool> passOutHomeItemStates,
})
runSkipAWeekBot(SimFixturePack fixture, {required int seed, int? startMs}) {
  final h = _SimHarness(
    fixture: fixture,
    seed: seed,
    startMs: startMs ?? _kSimStartMs,
    initialLearnerLevel: CefrLevel.a2,
  );
  final days = <SimDayEntry>[];

  late int preSkipMoney;
  late List<String> preSkipMetWordIds;
  late List<String> preSkipLearnedWordIds;
  late List<String> preSkipOwnedHomeItems;
  late Map<String, bool> preSkipHomeItemStates;

  int passOutMoney = -1;
  List<String> passOutMetWordIds = const [];
  List<String> passOutLearnedWordIds = const [];
  List<String> passOutOwnedHomeItems = const [];
  Map<String, bool> passOutHomeItemStates = const {};

  List<String> currentMetIds() => [
    for (final id in fixture.items.keys)
      if (h.progress.isMet(cachedItemProgressKey(fixture.items[id]!))) id,
  ]..sort();

  List<String> currentLearnedIds() => [
    for (final id in fixture.items.keys)
      if (h.progress.isFullyLearned(cachedItemProgressKey(fixture.items[id]!)))
        id,
  ]..sort();

  // Days 1-5: build met/learned words, earn money, buy & place item_table.
  for (var day = 1; day <= 5; day++) {
    h.resetDailyCounters();
    if (day > 1) {
      h.advanceDayAndSync();
    }

    h.clearDueWords(maxReviews: 6, coreOnly: true, dayNumber: day);

    final unmetCore = <String>[
      for (final id in h.sortedUnlockedItemIds(coreOnly: true))
        if (!h.progress.isMet(cachedItemProgressKey(fixture.items[id]!))) id,
    ];
    for (final id in unmetCore.take(4)) {
      h.meetAndRecheckWord(id);
    }

    // Learn via speaking on Day 3+ once eligible.
    for (final id in h.sortedUnlockedItemIds(coreOnly: true)) {
      if (h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)) &&
          !h.progress.isFullyLearned(
            cachedItemProgressKey(fixture.items[id]!),
          ) &&
          h.engine.isItemEligibleForSpeaking(id)) {
        h.reviewDueWord(id, skill: Skill.mouth);
        break;
      }
    }

    h.completeStop(rewardMoney: 10);
    h.completeStop(rewardMoney: 10);

    if (!h.engine.state.ownedHomeItems.contains('item_table') &&
        h.engine.state.money >= h.engine.priceOf('item_table') &&
        h.engine.isBuildingUnlocked('shop')) {
      h.travelTo('shop');
      h.engine.dispatch(const BuyItem('item_table'));
      h.travelTo('home');
      h.engine.dispatch(
        const PlaceHomeItem('item_table', spotId: 'spot_table'),
      );
    }

    final clearedToday = h.engine.needsClearedToday;
    if (day < 5) {
      h.sleepAtHome();
    } else {
      // End Day 5 at colmado (outside home) with active core words becoming due on Day 6.
      h.travelTo('colmado');
    }
    days.add(h.recordDay(day, needsClearedThisDay: clearedToday));
  }

  preSkipMoney = h.engine.state.money;
  preSkipMetWordIds = currentMetIds();
  preSkipLearnedWordIds = currentLearnedIds();
  preSkipOwnedHomeItems = [...h.engine.state.ownedHomeItems]..sort();
  preSkipHomeItemStates = Map<String, bool>.from(h.engine.state.homeItemStates);

  // Days 6-12: complete absence (syncClock only, zero player interactions).
  for (var day = 6; day <= 12; day++) {
    h.resetDailyCounters();
    h.advanceDayAndSync();
    if (h.dayPassOuts > 0 && passOutMoney < 0) {
      passOutMoney = h.engine.state.money;
      passOutMetWordIds = currentMetIds();
      passOutLearnedWordIds = currentLearnedIds();
      passOutOwnedHomeItems = [...h.engine.state.ownedHomeItems]..sort();
      passOutHomeItemStates = Map<String, bool>.from(
        h.engine.state.homeItemStates,
      );
    }
    days.add(h.recordDay(day, needsClearedThisDay: 0));
  }

  // Days 13-30: resume daily play, clearing 4-5 due core words/day to recover.
  for (var day = 13; day <= 30; day++) {
    h.resetDailyCounters();
    h.advanceDayAndSync();
    h.clearDueWords(maxReviews: 5, coreOnly: true, dayNumber: day);
    h.completeStop(rewardMoney: 10);
    h.completeStop(rewardMoney: 10);
    final clearedToday = h.engine.needsClearedToday;
    h.sleepAtHome();
    days.add(h.recordDay(day, needsClearedThisDay: clearedToday));
  }

  return (
    diary: SimDiary(
      botId: 'skip_a_week',
      seed: seed,
      startMs: h.startMs,
      days: days,
    ),
    preSkipMoney: preSkipMoney,
    preSkipMetWordIds: preSkipMetWordIds,
    preSkipLearnedWordIds: preSkipLearnedWordIds,
    preSkipOwnedHomeItems: preSkipOwnedHomeItems,
    preSkipHomeItemStates: preSkipHomeItemStates,
    passOutMoney: passOutMoney,
    passOutMetWordIds: passOutMetWordIds,
    passOutLearnedWordIds: passOutLearnedWordIds,
    passOutOwnedHomeItems: passOutOwnedHomeItems,
    passOutHomeItemStates: passOutHomeItemStates,
  );
}

/// Bot 3: Tested-into-A2 bot using real PalabrasStore.presumeSpread on Day 0.
({SimDiary diary, Map<int, int> presumedDueDayHistogram}) runTestedIntoA2Bot(
  SimFixturePack fixture, {
  required int seed,
  int? startMs,
}) {
  final day0Ms = startMs ?? _kSimStartMs;
  final clock = _SimClock(day0Ms);
  final rng = Mulberry32(seed);
  final progress = PalabrasStore(_MemoryKeyValueStore(), clock);

  final a1ProgressKeys = [
    for (final id in fixture.a1WordIds)
      cachedItemProgressKey(fixture.items[id]!),
  ];
  progress.presumeSpread(
    a1ProgressKeys,
    fixture.a1StoryIds,
    const [],
    rng: rng,
    minDays: 14,
    maxDays: 21,
    cefr: 'A2',
  );

  // Inspect exact initial due-date histogram on Day 0 before advancing to Day 1.
  final histogram = <int, int>{};
  for (final key in a1ProgressKeys) {
    final rec = progress.word(key)!;
    final offsetDays = ((rec.ear.due - day0Ms) / kUtcDayMs).round();
    histogram[offsetDays] = (histogram[offsetDays] ?? 0) + 1;
  }

  // Advance to Day 1 and create engine in bare A2 apartment.
  clock.advanceDays(1);
  final engine = TownWorldEngine(
    pack: fixture,
    progress: progress,
    clock: clock,
    rng: rng,
    economyConfig: fixture.economyConfig,
  );
  final days = <SimDayEntry>[];

  var dayPassOuts = 0;
  var dayPlansResolved = 0;
  var dayPlansRemembered = 0;
  var dayPlansGraded = 0;
  var dayStopsCompleted = 0;
  final countedPlanEvents = <String>{};

  void capturePlans() {
    for (final p in engine.lastResolvedPlans) {
      final key =
          '${p.plan.id}:${p.plan.townDay}:${p.plan.timeBlock.name}:${p.remembered}:${p.gradedOnRealClock}';
      if (countedPlanEvents.add(key)) {
        dayPlansResolved += 1;
        if (p.remembered) dayPlansRemembered += 1;
        if (p.gradedOnRealClock) dayPlansGraded += 1;
      }
    }
  }

  void travelTo(String buildingId) {
    if (engine.state.currentBuildingId == buildingId) return;
    final ev = engine.dispatch(TravelTo(buildingId));
    if (ev is TownDayAdvancedEvent && ev.passedOut) dayPassOuts += 1;
    capturePlans();
  }

  void completeStop({int rewardMoney = 10}) {
    final ev = engine.completeStop(
      rewardMoney: rewardMoney,
      countsAsNeed: false,
    );
    dayStopsCompleted += 1;
    if (ev.passedOut) dayPassOuts += 1;
    capturePlans();
  }

  for (var day = 1; day <= 30; day++) {
    dayPassOuts = 0;
    dayPlansResolved = 0;
    dayPlansRemembered = 0;
    dayPlansGraded = 0;
    dayStopsCompleted = 0;
    countedPlanEvents.clear();

    if (day > 1) {
      clock.advanceDays(1);
      final ev = engine.syncClock();
      if (ev != null && ev.passedOut) dayPassOuts += 1;
      capturePlans();
    }

    // Clear due core words (handles Days 14-21 A1 core trickle cleanly, up to 10/day).
    final now = clock.nowMs();
    final earDue = progress.due(Skill.ear, at: now).toSet();
    final mouthDue = progress.due(Skill.mouth, at: now).toSet();
    final dueQueue =
        <({String id, Skill skill})>[
          for (final item in fixture.items.values)
            if (item.isCore)
              if (earDue.contains(cachedItemProgressKey(item)))
                (id: item.id, skill: Skill.ear)
              else if (mouthDue.contains(cachedItemProgressKey(item)) &&
                  engine.isItemEligibleForSpeaking(item.id))
                (id: item.id, skill: Skill.mouth),
        ]..sort((a, b) {
          final areaA = fixture.items[a.id]!.area?.index ?? 99;
          final areaB = fixture.items[b.id]!.area?.index ?? 99;
          return areaA != areaB ? areaA.compareTo(areaB) : a.id.compareTo(b.id);
        });

    var reviewed = 0;
    for (final c in dueQueue) {
      if (reviewed >= 10) break;
      final item = fixture.items[c.id]!;
      final bId = item.area != null
          ? fixture.buildingForArea(item.area!)
          : 'home';
      if (engine.state.unlockedBuildingIds.contains(bId)) travelTo(bId);
      final speakerId = fixture.npcForBuilding(engine.state.currentBuildingId);
      if (c.skill == Skill.mouth) {
        final sceneIds = [
          c.id,
          for (final ta
              in fixture.rooms[engine.state.currentRoomId]?.touchAreas ??
                  const <TownTouchArea>[])
            if (ta.itemId != null && ta.itemId != c.id) ta.itemId!,
        ];
        engine.startSpeakingChallenge(
          targetWordId: c.id,
          speakerId: speakerId,
          sceneItemIds: sceneIds,
        );
        final res = engine.dispatch(
          SubmitSpeech(
            SpeechResult(alternatives: [item.lemma], confidence: 0.95),
          ),
        ) as TownSpeechOutcomeEvent;
        if (res.kind != TownSpeechOutcomeKind.accepted) {
          throw StateError('Expected accepted speech for ${c.id}');
        }
      } else {
        engine.startListeningChallenge(
          targetWordId: c.id,
          speakerId: speakerId,
        );
        final res = engine.dispatch(
          SubmitListeningPick(c.id),
        ) as TownListeningOutcomeEvent;
        if (!res.correct) {
          throw StateError('Expected correct listening pick for ${c.id}');
        }
      }
      reviewed += 1;
    }

    // Meet 2 new A2 core words on Day 1 and 1/day on Days 2-5.
    final meetLimit = day == 1 ? 2 : (day <= 5 ? 1 : 0);
    if (meetLimit > 0) {
      final unlockedSits = engine.unlockedSituations;
      final learnerLevel = engine.state.learnerLevel;
      final unmetA2Core = <String>[
        for (final id in fixture.a2WordIds)
          if (fixture.items[id]!.isCore &&
              !progress.isMet(cachedItemProgressKey(fixture.items[id]!)) &&
              isItemUnlocked(
                item: fixture.items[id]!,
                learnerLevel: learnerLevel,
                unlockedSituations: unlockedSits,
              ))
            id,
      ]..sort();
      for (final id in unmetA2Core.take(meetLimit)) {
        final item = fixture.items[id]!;
        final bId = item.area != null
            ? fixture.buildingForArea(item.area!)
            : 'home';
        if (engine.state.unlockedBuildingIds.contains(bId)) travelTo(bId);
        engine.recordWordMet(id);
        engine.startListeningChallenge(
          targetWordId: id,
          speakerId: fixture.npcForBuilding(engine.state.currentBuildingId),
        );
        engine.dispatch(SubmitListeningPick(id));
      }
    }

    completeStop(rewardMoney: 10);
    completeStop(rewardMoney: 10);

    final clearedToday = engine.needsClearedToday;
    travelTo('home');
    final sleepEv = engine.dispatch(const SleepAtHome());
    if (sleepEv is TownDayAdvancedEvent && sleepEv.passedOut) {
      dayPassOuts += 1;
    }
    capturePlans();

    final report = engine.inspectNeeds();
    final endNow = clock.nowMs();
    var wordsMet = 0;
    var wordsLearned = 0;
    for (final item in fixture.items.values) {
      if (progress.isMet(cachedItemProgressKey(item))) wordsMet += 1;
      if (progress.isFullyLearned(cachedItemProgressKey(item))) {
        wordsLearned += 1;
      }
    }
    days.add(
      SimDayEntry(
        day: day,
        utcDay: utcDayKey(endNow),
        townDay: engine.state.townDay,
        buildingId: engine.state.currentBuildingId,
        dueCountsByArea: report.dueCoreCounts,
        totalDueEar: progress.due(Skill.ear, at: endNow).length,
        totalDueMouth: progress.due(Skill.mouth, at: endNow).length,
        totalDueRead: progress.due(Skill.read, at: endNow).length,
        activeNeeds: report.areaNeeds,
        slumpLevel: engine.slumpLevel,
        slumpTier: engine.state.slumpTier,
        passOuts: dayPassOuts,
        money: engine.state.money,
        wordsMet: wordsMet,
        wordsLearned: wordsLearned,
        ownedHomeItems: [...engine.state.ownedHomeItems]..sort(),
        unlockedSituations: engine.unlockedSituations.toList()..sort(),
        plansResolved: dayPlansResolved,
        plansRemembered: dayPlansRemembered,
        plansGraded: dayPlansGraded,
        stopsCompleted: dayStopsCompleted,
        needsCleared: clearedToday,
        weather: engine.dailyState.weather,
      ),
    );
  }

  return (
    diary: SimDiary(
      botId: 'tested_into_a2',
      seed: seed,
      startMs: day0Ms + kUtcDayMs,
      days: days,
    ),
    presumedDueDayHistogram: histogram,
  );
}

/// Bot 4: Long-session binge bot (Day 3 meets 30 new core words; Day 4 clears
/// only normalDailyNeedTarget == 4 leaving >= 20 still due).
({
  SimDiary diary,
  int day3NewWordsMet,
  int day4StartDueCoreWords,
  bool day4StartBingeImmunity,
  int day4EndDueCoreWords,
  int day5SlumpLevel,
  SlumpTier day5SlumpTier,
})
runLongSessionBingeBot(
  SimFixturePack fixture, {
  required int seed,
  int? startMs,
}) {
  final h = _SimHarness(
    fixture: fixture,
    seed: seed,
    startMs: startMs ?? _kSimStartMs,
    initialLearnerLevel: CefrLevel.a2,
  );
  final days = <SimDayEntry>[];

  var day3NewWordsMet = 0;
  var day4StartDueCoreWords = 0;
  var day4StartBingeImmunity = false;
  var day4EndDueCoreWords = 0;
  var day5SlumpLevel = -1;
  var day5SlumpTier = SlumpTier.none;

  for (var day = 1; day <= 30; day++) {
    h.resetDailyCounters();
    if (day > 1) {
      h.advanceDayAndSync();
    }

    if (day == 4) {
      day4StartDueCoreWords = h.countDueCoreWords();
      day4StartBingeImmunity = h.engine.bingeImmunityActive;
    } else if (day == 5) {
      day5SlumpLevel = h.engine.slumpLevel;
      day5SlumpTier = h.engine.state.slumpTier;
    }

    if (day <= 2) {
      // Normal play Days 1-2: clear any due words, meet 6 s1 core words/day.
      h.clearDueWords(maxReviews: 6, coreOnly: true, dayNumber: day);
      final unmetS1Core = <String>[
        for (final id in h.sortedUnlockedItemIds(coreOnly: true))
          if (!h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)) &&
              fixture.items[id]!.situationId == 's1')
            id,
      ];
      for (final id in unmetS1Core.take(6)) {
        h.meetAndRecheckWord(id);
      }
    } else if (day == 3) {
      // Day 3 marathon binge: clear existing due words, then meet 30 new unlocked core words.
      h.clearDueWords(maxReviews: 6, coreOnly: true, dayNumber: day);
      final unmetCore =
          <String>[
            for (final id in h.sortedUnlockedItemIds(coreOnly: true))
              if (!h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)))
                id,
          ].take(30).toList()..sort((a, b) {
            final areaA = fixture.items[a]!.area?.index ?? 99;
            final areaB = fixture.items[b]!.area?.index ?? 99;
            return areaA != areaB ? areaA.compareTo(areaB) : a.compareTo(b);
          });
      for (final id in unmetCore) {
        h.meetAndRecheckWord(id);
      }
      day3NewWordsMet = h.engine.newWordsMetToday;
    } else if (day == 4) {
      // Day 4: complete ONLY normalDailyNeedTarget == 4 due core words.
      h.clearDueWords(
        maxReviews: h.engine.normalDailyNeedTarget,
        coreOnly: true,
        dayNumber: day,
      );
    } else {
      // Days 5-30: normal daily play clearing 4 due core words/day.
      h.clearDueWords(maxReviews: 4, coreOnly: true, dayNumber: day);
    }

    h.completeStop(rewardMoney: 10);
    h.completeStop(rewardMoney: 10);

    final clearedToday = h.engine.needsClearedToday;
    h.sleepAtHome();

    if (day == 4) {
      day4EndDueCoreWords = h.countDueCoreWords();
    }
    days.add(h.recordDay(day, needsClearedThisDay: clearedToday));
  }

  return (
    diary: SimDiary(
      botId: 'long_session_binge',
      seed: seed,
      startMs: h.startMs,
      days: days,
    ),
    day3NewWordsMet: day3NewWordsMet,
    day4StartDueCoreWords: day4StartDueCoreWords,
    day4StartBingeImmunity: day4StartBingeImmunity,
    day4EndDueCoreWords: day4EndDueCoreWords,
    day5SlumpLevel: day5SlumpLevel,
    day5SlumpTier: day5SlumpTier,
  );
}

void main() {
  final fixture = SimFixturePack.build();

  group('1. SimFixturePack structure & counts', () {
    test(
      'matches 594 total items (426 A2 + 168 A1) and exact lexicon splits',
      () {
        expect(fixture.items.length, 594);

        final a2Items = fixture.items.values
            .where((item) => item.level == CefrLevel.a2)
            .toList();
        final a1Items = fixture.items.values
            .where((item) => item.level == CefrLevel.a1)
            .toList();
        expect(a2Items.length, 426);
        expect(a1Items.length, 168);

        final a2SyllabusWords = a2Items
            .where(
              (i) => i.tags.contains('a2_syllabus') && i.kind == ItemKind.word,
            )
            .length;
        final a2SyllabusPhrases = a2Items
            .where(
              (i) =>
                  i.tags.contains('a2_syllabus') && i.kind == ItemKind.phrase,
            )
            .length;
        final a2GapWords = a2Items
            .where(
              (i) => i.tags.contains('pcic_a1_gap') && i.kind == ItemKind.word,
            )
            .length;
        final a2VerbForms = a2Items
            .where((i) => i.kind == ItemKind.verbForm)
            .toList();

        expect(a2SyllabusWords, 323);
        expect(a2SyllabusPhrases, 41);
        expect(a2SyllabusWords + a2SyllabusPhrases, 364);
        expect(a2GapWords, 14);
        expect(a2VerbForms.length, 48);
        expect(
          a2VerbForms
              .where((i) => i.speakingTier == SpeakingTier.active)
              .length,
          34,
        );
        expect(
          a2VerbForms
              .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
              .length,
          14,
        );

        expect(
          a2Items.where((i) => i.speakingTier == SpeakingTier.active).length,
          268,
        );
        expect(
          a2Items
              .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
              .length,
          158,
        );
        expect(a2Items.where((i) => i.isFalseFriend).length, 33);

        final expectedSitCounts = <String, int>{
          's1': 44,
          's2': 50,
          's3': 21,
          's4': 38,
          's5': 46,
          's6': 42,
          's7': 42,
          's8': 44,
          's9': 49,
          's10': 50,
        };
        for (final entry in expectedSitCounts.entries) {
          expect(
            a2Items.where((i) => i.situationId == entry.key).length,
            entry.value,
            reason: 'Situation ${entry.key} count',
          );
        }

        for (final item in a2Items.where(
          (i) => i.tags.contains('pcic_a1_gap'),
        )) {
          expect(item.situationId, anyOf('s1', 's2'));
        }

        final a2Core = a2Items.where((i) => i.isCore).toList();
        final a2Side = a2Items.where((i) => !i.isCore).toList();
        expect(a2Core.length, 140);
        expect(a2Side.length, 286);
        expect(a2Core.every((i) => i.area != null), isTrue);
        expect(a2Side.every((i) => i.area == null), isTrue);
        expect(
          a2Core.where((i) => i.situationId == 's1').length,
          greaterThanOrEqualTo(22),
        );
        expect(
          a2Core.where((i) => i.situationId == 's2').length,
          greaterThanOrEqualTo(20),
        );
        for (final area in NeedArea.values) {
          expect(a2Core.where((i) => i.area == area).length, greaterThan(0));
        }

        for (final homeId in const ['item_table', 'item_radio', 'item_fan']) {
          final item = fixture.items[homeId]!;
          expect(item.situationId, 's1');
          expect(item.area, isNull);
          expect(item.isCore, isFalse);
          expect(item.tags.contains('home_item'), isTrue);
        }

        final a1Core = a1Items.where((i) => i.isCore).toList();
        final a1Side = a1Items.where((i) => !i.isCore).toList();
        expect(a1Core.length, 61);
        expect(a1Side.length, 107);
        expect(a1Core.every((i) => i.area != null), isTrue);
        expect(a1Side.every((i) => i.area == null), isTrue);
        for (final area in NeedArea.values) {
          expect(a1Core.where((i) => i.area == area).length, greaterThan(0));
        }

        // Unique normalized lemmas with pure-alphabetic tokens only.
        final seenNorms = <String>{};
        final alphaOnly = RegExp(r'^[a-z ]+$');
        for (final item in fixture.items.values) {
          final norm = fixture.language.normalize(item.lemma).trim();
          expect(norm, isNotEmpty);
          expect(alphaOnly.hasMatch(norm), isTrue, reason: '${item.id}: $norm');
          expect(
            seenNorms.add(norm),
            isTrue,
            reason: 'Duplicate normalized lemma: $norm',
          );
        }
      },
    );
  });

  group('2. Go/No-Go Gate #1 — 4 bots over 30 simulated days', () {
    test('Bot 1 (daily_player): healthy progression, unlocks, home items, plans, zero slump', () {
      final diary = runDailyPlayerBot(fixture, seed: 2026);
      expect(diary.days.length, 30);
      expect(diary.totalPassOuts, 0);

      final last = diary.days.last;
      expect(last.slumpLevel, 0);
      expect(last.slumpTier, SlumpTier.none);
      expect(last.wordsMet, greaterThanOrEqualTo(85));
      expect(last.wordsLearned, greaterThan(0));
      expect(
        last.ownedHomeItems,
        containsAll(const ['item_fan', 'item_radio', 'item_table']),
      );
      expect(last.unlockedSituations.length, greaterThan(2));
      expect(last.money, greaterThan(0));
      expect(
        diary.days.fold(0, (sum, d) => sum + d.plansRemembered),
        greaterThan(0),
      );
      expect(
        diary.days.fold(0, (sum, d) => sum + d.plansResolved),
        greaterThan(0),
      );
    });

    test('Bot 2 (skip_a_week): escalates cleanly to pass-out, loses zero money/words/items, recovers in <= 3 days', () {
      final res = runSkipAWeekBot(fixture, seed: 2026);
      expect(res.diary.days.length, 30);
      expect(res.diary.totalPassOuts, 1);

      // Slump escalates during Days 6..12 and hits kMaxSlumpLevel (passedOut).
      final skipDays = res.diary.days.sublist(5, 12);
      expect(
        skipDays.any(
          (d) =>
              d.slumpLevel == kMaxSlumpLevel &&
              d.slumpTier == SlumpTier.passedOut &&
              d.passOuts == 1 &&
              d.buildingId == 'home',
        ),
        isTrue,
      );

      // Zero money, zero words, zero owned/placed home items lost on pass-out.
      expect(res.passOutMoney, res.preSkipMoney);
      expect(res.passOutMetWordIds, res.preSkipMetWordIds);
      expect(res.passOutLearnedWordIds, res.preSkipLearnedWordIds);
      expect(res.passOutOwnedHomeItems, res.preSkipOwnedHomeItems);
      expect(res.passOutHomeItemStates, res.preSkipHomeItemStates);
      expect(res.passOutOwnedHomeItems, contains('item_table'));
      expect(res.passOutHomeItemStates['item_table'], isTrue);

      // Full recovery within <= 3 days of resuming (by Day 16) and stays 0 through Day 30.
      final day16 = res.diary.days[15];
      expect(day16.day, 16);
      expect(day16.slumpLevel, 0);
      expect(day16.slumpTier, SlumpTier.none);
      for (final d in res.diary.days.sublist(15)) {
        expect(d.slumpLevel, 0);
      }
    });

    test('Bot 2 jump guard: single uninterrupted 7-day jump (Day 5 -> Day 13) caps at pass-out with zero loss', () {
      final h = _SimHarness(
        fixture: fixture,
        seed: 777,
        startMs: _kSimStartMs,
        initialLearnerLevel: CefrLevel.a2,
      );
      for (var day = 1; day <= 5; day++) {
        if (day > 1) h.advanceDayAndSync();
        h.clearDueWords(maxReviews: 6, coreOnly: true, dayNumber: day);
        final unmet = <String>[
          for (final id in h.sortedUnlockedItemIds(coreOnly: true))
            if (!h.progress.isMet(cachedItemProgressKey(fixture.items[id]!)))
              id,
        ];
        for (final id in unmet.take(4)) {
          h.meetAndRecheckWord(id);
        }
        h.completeStop(rewardMoney: 10);
        if (!h.engine.state.ownedHomeItems.contains('item_table') &&
            h.engine.state.money >= h.engine.priceOf('item_table')) {
          h.travelTo('shop');
          h.engine.dispatch(const BuyItem('item_table'));
          h.travelTo('home');
          h.engine.dispatch(
            const PlaceHomeItem('item_table', spotId: 'spot_table'),
          );
        }
        if (day < 5) h.sleepAtHome();
      }
      h.travelTo('colmado');

      final preMoney = h.engine.state.money;
      final preOwned = [...h.engine.state.ownedHomeItems];
      final preStates = Map<String, bool>.from(h.engine.state.homeItemStates);
      final preMetCount = fixture.items.keys.where(h.progress.isMet).length;

      // Single uninterrupted jump Day 5 -> Day 13 (+8 days) with one syncClock().
      h.clock.advanceDays(8);
      final ev = h.engine.syncClock();
      expect(ev, isNotNull);
      expect(ev!.passedOut, isTrue);
      expect(h.engine.slumpLevel, kMaxSlumpLevel);
      expect(h.engine.state.slumpTier, SlumpTier.passedOut);
      expect(h.engine.state.currentBuildingId, 'home');
      expect(h.engine.state.money, preMoney);
      expect(h.engine.state.ownedHomeItems, preOwned);
      expect(h.engine.state.homeItemStates, preStates);
      expect(fixture.items.keys.where(h.progress.isMet).length, preMetCount);
    });

    test('Bot 3 (tested_into_a2): spread across 14..21 days, zero Day-2 starvation, zero pass-outs', () {
      final res = runTestedIntoA2Bot(fixture, seed: 2026);
      expect(res.diary.days.length, 30);
      expect(res.diary.totalPassOuts, 0);

      // 100% of 168 presumed A1 words have initial due offsets in [14, 21]
      // covering all 8 days 14..21.
      final totalSpread = res.presumedDueDayHistogram.values.fold(
        0,
        (sum, c) => sum + c,
      );
      expect(totalSpread, 168);
      for (final offset in res.presumedDueDayHistogram.keys) {
        expect(offset, inInclusiveRange(14, 21));
      }
      for (var d = 14; d <= 21; d++) {
        expect(
          res.presumedDueDayHistogram[d] ?? 0,
          greaterThan(0),
          reason: 'Expected presumed words on offset day $d',
        );
      }

      // Day 1 starts in bare A2 apartment.
      final day1 = res.diary.days.first;
      expect(day1.ownedHomeItems, isEmpty);

      // Day 2: zero starvation (<= 6 total due core words, slump == 0).
      final day2 = res.diary.days[1];
      final day2DueCoreSum = day2.dueCountsByArea.values.fold(
        0,
        (sum, c) => sum + c,
      );
      expect(day2DueCoreSum, lessThanOrEqualTo(6));
      expect(day2.slumpLevel, 0);

      for (final d in res.diary.days) {
        expect(d.passOuts, 0);
      }
      expect(res.diary.days.last.slumpLevel, 0);
    });

    test('Bot 4 (long_session_binge): 30-word Day-3 binge immune on Day 4 & Day 5 after normal target', () {
      final res = runLongSessionBingeBot(fixture, seed: 2026);
      expect(res.diary.days.length, 30);
      expect(res.diary.totalPassOuts, 0);

      expect(res.day3NewWordsMet, greaterThanOrEqualTo(30));
      expect(res.day4StartDueCoreWords, greaterThanOrEqualTo(25));
      expect(res.day4StartBingeImmunity, isTrue);
      expect(res.day4EndDueCoreWords, greaterThanOrEqualTo(20));
      expect(res.diary.days[3].slumpLevel, 0);
      expect(res.day5SlumpLevel, 0);
      expect(res.day5SlumpTier, SlumpTier.none);
      expect(res.diary.days.last.slumpLevel, 0);
    });
  });

  group('3. Real-scheduler side-word regression', () {
    test('side-word (item_table, area == null) reviews and plans never credit needsClearedToday or reduce slump under real PalabrasStore', () {
      final h = _SimHarness(
        fixture: fixture,
        seed: 55,
        startMs: _kSimStartMs,
        initialLearnerLevel: CefrLevel.a2,
      );

      // Make one core hungry word due tomorrow, plus item_table due tomorrow.
      final coreHungry = fixture.items.values.firstWhere(
        (i) => i.isCore && i.area == NeedArea.hungry && i.situationId == 's1',
      );
      h.meetAndRecheckWord(coreHungry.id);
      h.meetAndRecheckWord('item_table');

      // Advance 1 day so coreHungry creates an active hungry need, then skip
      // 2 more days without clearing it so slumpLevel reaches 2.
      h.advanceDayAndSync();
      h.advanceDayAndSync();
      h.advanceDayAndSync();
      expect(h.engine.slumpLevel, 2);
      expect(
        h.engine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      // Review item_table via listening.
      h.travelTo('shop');
      h.engine.startListeningChallenge(
        targetWordId: 'item_table',
        speakerId: 'npc_shop',
      );
      final listenRes = h.engine.dispatch(
        const SubmitListeningPick('item_table'),
      ) as TownListeningOutcomeEvent;
      expect(listenRes.correct, isTrue);
      expect((h.engine.needsClearedToday, h.engine.slumpLevel), (0, 2));

      // Schedule & resolve a real-clock-due TownPlan for item_table next day.
      h.travelTo('home');
      h.engine.schedulePlan(
        wordId: 'item_table',
        buildingId: 'shop',
        kind: TownPlanKind.tomorrow,
      );
      // Wait 3 days so item_table ear is due again under real PalabrasStore.
      // (Avoid changing slump further by keeping normalDailyNeedTarget unhit?
      // Instead verify immediately after 2 days when slump is >= 2.)
      h.clock.advanceDays(3);
      h.engine.syncClock();
      final slumpBeforePlan = h.engine.slumpLevel;
      expect(slumpBeforePlan, greaterThanOrEqualTo(2));
      h.engine.dispatch(const SleepAtHome());
      h.travelTo('shop');
      expect(h.engine.lastResolvedPlans.length, 1);
      expect(
        (
          h.engine.lastResolvedPlans.single.remembered,
          h.engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (true, true),
      );
      expect(
        (h.engine.needsClearedToday, h.engine.slumpLevel),
        (0, slumpBeforePlan),
      );

      // Make item_table eligible for speaking & test speaking review.
      h.clock.advanceDays(3);
      h.engine.syncClock();
      final slumpBeforeSpeak = h.engine.slumpLevel;
      expect(h.engine.isItemEligibleForSpeaking('item_table'), isTrue);
      h.engine.startSpeakingChallenge(
        targetWordId: 'item_table',
        speakerId: 'npc_shop',
        sceneItemIds: const ['item_table', 'item_radio', 'item_fan'],
      );
      final speechRes = h.engine.dispatch(
        SubmitSpeech(
          SpeechResult(alternatives: ['hometable'], confidence: 0.95),
        ),
      ) as TownSpeechOutcomeEvent;
      expect(speechRes.kind, TownSpeechOutcomeKind.accepted);
      expect(
        (h.engine.needsClearedToday, h.engine.slumpLevel),
        (0, slumpBeforeSpeak),
      );
    });
  });

  group('4. Performance & determinism', () {
    // Shared Chrome runners took 2299 ms without an engine change. Allow
    // runner variation while still catching a multi-fold slowdown.
    final withinBudget = lessThan(const Duration(seconds: 6));

    test(
      'runtime budget accepts the observed CI run and rejects a 10s run',
      () {
        expect(const Duration(milliseconds: 2299), withinBudget);
        expect(const Duration(seconds: 10), isNot(withinBudget));
      },
    );

    test('runs all 4 bots across 30 simulated days within budget', () {
      final sw = Stopwatch()..start();
      final d1 = runDailyPlayerBot(fixture, seed: 2026);
      final d2 = runSkipAWeekBot(fixture, seed: 2026);
      final d3 = runTestedIntoA2Bot(fixture, seed: 2026);
      final d4 = runLongSessionBingeBot(fixture, seed: 2026);
      sw.stop();

      // ignore: avoid_print
      print('4-bot 30-day simulation runtime: ${sw.elapsedMilliseconds} ms');
      expect(d1.days.length, 30);
      expect(d2.diary.days.length, 30);
      expect(d3.diary.days.length, 30);
      expect(d4.diary.days.length, 30);
      expect(sw.elapsed, withinBudget);
    });

    test('produces byte-identical canonical JSON for identical (seed, startMs) and differs on different seed', () {
      String daysJson(SimDiary diary) =>
          jsonEncode([for (final d in diary.days) d.toJson()]);

      final d1a = runDailyPlayerBot(fixture, seed: 101);
      final d1b = runDailyPlayerBot(fixture, seed: 101);
      final d1Diff = runDailyPlayerBot(fixture, seed: 102);
      expect(jsonEncode(d1a.toJson()), jsonEncode(d1b.toJson()));
      expect(daysJson(d1a), isNot(daysJson(d1Diff)));

      final d2a = runSkipAWeekBot(fixture, seed: 202).diary;
      final d2b = runSkipAWeekBot(fixture, seed: 202).diary;
      final d2Diff = runSkipAWeekBot(fixture, seed: 203).diary;
      expect(jsonEncode(d2a.toJson()), jsonEncode(d2b.toJson()));
      expect(daysJson(d2a), isNot(daysJson(d2Diff)));

      final d3a = runTestedIntoA2Bot(fixture, seed: 303).diary;
      final d3b = runTestedIntoA2Bot(fixture, seed: 303).diary;
      final d3Diff = runTestedIntoA2Bot(fixture, seed: 304).diary;
      expect(jsonEncode(d3a.toJson()), jsonEncode(d3b.toJson()));
      expect(daysJson(d3a), isNot(daysJson(d3Diff)));

      final d4a = runLongSessionBingeBot(fixture, seed: 404).diary;
      final d4b = runLongSessionBingeBot(fixture, seed: 404).diary;
      final d4Diff = runLongSessionBingeBot(fixture, seed: 405).diary;
      expect(jsonEncode(d4a.toJson()), jsonEncode(d4b.toJson()));
      expect(daysJson(d4a), isNot(daysJson(d4Diff)));
    });
  });
}
