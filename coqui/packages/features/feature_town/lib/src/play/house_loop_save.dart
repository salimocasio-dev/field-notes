/// Canonical need flags proven across the 15-quest family-house loop.
enum HouseNeedFlag {
  talk('talk'),
  thirstWater('thirst_water'),
  thirstJuice('thirst_juice'),
  messyThing('messy_thing'),
  messySelf('messy_self'),
  hungry('hungry'),
  tired('tired');

  const HouseNeedFlag(this.key);

  final String key;

  static HouseNeedFlag? fromKey(String raw) {
    for (final value in values) {
      if (value.key == raw) return value;
    }
    return null;
  }
}

/// When a word's helped step was last stamped for SRS same-session checks.
final class TaughtWordEntry {
  const TaughtWordEntry({required this.quest, required this.atMs});

  final int quest;
  final int atMs;

  Map<String, Object?> toJson() => {'quest': quest, 'atMs': atMs};

  static TaughtWordEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawQuest = raw['quest'];
    final rawAt = raw['atMs'] ?? raw['at'];
    if (rawQuest is! num || rawAt is! num) return null;
    return TaughtWordEntry(quest: rawQuest.toInt(), atMs: rawAt.toInt());
  }

  @override
  bool operator ==(Object other) =>
      other is TaughtWordEntry && other.quest == quest && other.atMs == atMs;

  @override
  int get hashCode => Object.hash(quest, atMs);
}

/// House-wide loop progress persisted under `worldFlags['quest.family_house']`.
final class HouseLoopSave {
  HouseLoopSave({
    int questNumber = 0,
    Map<String, TaughtWordEntry>? taughtLedger,
    Set<String>? provenNeeds,
    this.heldItemId,
    this.heldPropId,
    this.heldLiquidId,
    this.heldCanDrink = false,
    Map<String, Object?>? scriptState,
  }) : questNumber = questNumber.clamp(minQuest, maxQuest),
       taughtLedger = taughtLedger != null
           ? Map<String, TaughtWordEntry>.of(taughtLedger)
           : <String, TaughtWordEntry>{},
       provenNeeds = provenNeeds != null
           ? Set<String>.of(provenNeeds)
           : <String>{},
       scriptState = scriptState != null
           ? Map<String, Object?>.of(scriptState)
           : <String, Object?>{};

  factory HouseLoopSave.fromJson(Map<String, Object?> data) {
    final rawQuest = data['questNumber'];
    final quest = rawQuest is num ? rawQuest.toInt() : minQuest;
    final ledger = <String, TaughtWordEntry>{};
    final rawLedger = data['taughtLedger'];
    if (rawLedger is Map) {
      for (final entry in rawLedger.entries) {
        final key = entry.key;
        if (key is! String || key.isEmpty) continue;
        final parsed = TaughtWordEntry.fromJson(entry.value);
        if (parsed != null) ledger[key] = parsed;
      }
    }
    final needs = <String>{};
    final rawNeeds = data['provenNeeds'];
    if (rawNeeds is List) {
      for (final item in rawNeeds) {
        if (item is! String) continue;
        final flag = HouseNeedFlag.fromKey(item);
        if (flag != null) needs.add(flag.key);
      }
    }
    final rawHeld = data['heldItemId'];
    final held = rawHeld is String && rawHeld.isNotEmpty ? rawHeld : null;
    final rawPropId = data['heldPropId'];
    final heldPropId = rawPropId is String && rawPropId.isNotEmpty
        ? rawPropId
        : null;
    final String? heldLiquidId;
    if (data.containsKey('heldLiquidId')) {
      final rawLiquid = data['heldLiquidId'];
      heldLiquidId = rawLiquid is String && rawLiquid.isNotEmpty
          ? rawLiquid
          : null;
    } else if (held == 'item_water') {
      heldLiquidId = 'water';
    } else if (held == 'item_juice') {
      heldLiquidId = 'juice';
    } else {
      heldLiquidId = null;
    }
    final bool heldCanDrink;
    if (data['heldCanDrink'] is bool) {
      heldCanDrink = data['heldCanDrink'] == true;
    } else {
      // Legacy JSON only stored `heldItemId` without `heldCanDrink`.
      heldCanDrink = held == 'item_water' || held == 'item_juice';
    }
    final rawScriptState = data['scriptState'];
    final scriptState = rawScriptState is Map
        ? Map<String, Object?>.from(rawScriptState)
        : null;
    return HouseLoopSave(
      questNumber: quest,
      taughtLedger: ledger,
      provenNeeds: needs,
      heldItemId: held,
      heldPropId: heldPropId,
      heldLiquidId: heldLiquidId,
      heldCanDrink: heldCanDrink,
      scriptState: scriptState,
    );
  }

  static const String worldFlagKey = 'quest.family_house';
  static const int minQuest = 0;
  static const int maxQuest = 15;

  /// Whether `worldFlags[worldFlagKey]` represents an active (non-yielding)
  /// family house loop. Returns `false` when absent, malformed, or at
  /// `q15Done` with `lapRunning != true`.
  static bool isLoopActiveInFlags(Map<String, Object?> worldFlags) {
    final raw = worldFlags[worldFlagKey];
    if (raw is! Map) return false;
    final save = HouseLoopSave.fromJson(Map<String, Object?>.from(raw));
    if (save.scriptState['step'] == 'q15Done' &&
        save.scriptState['lapRunning'] != true) {
      return false;
    }
    return true;
  }

  /// Replaces every field on this instance in place from decoded JSON [data].
  void restoreFromJson(Map<String, Object?> data) {
    final parsed = HouseLoopSave.fromJson(data);
    questNumber = parsed.questNumber;
    taughtLedger
      ..clear()
      ..addAll(parsed.taughtLedger);
    provenNeeds
      ..clear()
      ..addAll(parsed.provenNeeds);
    heldItemId = parsed.heldItemId;
    heldPropId = parsed.heldPropId;
    heldLiquidId = parsed.heldLiquidId;
    heldCanDrink = parsed.heldCanDrink;
    scriptState
      ..clear()
      ..addAll(parsed.scriptState);
  }

  int questNumber;
  final Map<String, TaughtWordEntry> taughtLedger;
  final Set<String> provenNeeds;
  String? heldItemId;
  String? heldPropId;
  String? heldLiquidId;
  bool heldCanDrink;
  final Map<String, Object?> scriptState;

  bool get isEmpty =>
      questNumber == 0 &&
      taughtLedger.isEmpty &&
      provenNeeds.isEmpty &&
      heldItemId == null &&
      heldPropId == null &&
      heldLiquidId == null &&
      !heldCanDrink &&
      scriptState.isEmpty;

  /// Records the carried item and its liquid/drinkable metadata.
  void setHeld({
    required String itemId,
    String? propId,
    String? liquidId,
    bool canDrink = false,
  }) {
    heldItemId = itemId;
    heldPropId = propId;
    heldLiquidId = liquidId;
    heldCanDrink = canDrink;
  }

  /// Clears the carried item and all associated held metadata.
  void clearHeld() {
    heldItemId = null;
    heldPropId = null;
    heldLiquidId = null;
    heldCanDrink = false;
  }

  bool isNeedProven(HouseNeedFlag flag) => provenNeeds.contains(flag.key);

  void markNeedProven(HouseNeedFlag flag) => provenNeeds.add(flag.key);

  void setQuestNumber(int value) =>
      questNumber = value.clamp(minQuest, maxQuest);

  void stampTaught(
    String progressKey, {
    required int quest,
    required int atMs,
  }) {
    taughtLedger[progressKey] = TaughtWordEntry(
      quest: quest.clamp(minQuest, maxQuest),
      atMs: atMs,
    );
  }

  Map<String, Object?> toJson() {
    final sortedLedgerKeys = taughtLedger.keys.toList()..sort();
    final sortedNeeds = provenNeeds.toList()..sort();
    return {
      'v': 1,
      'questNumber': questNumber,
      'taughtLedger': {
        for (final key in sortedLedgerKeys) key: taughtLedger[key]!.toJson(),
      },
      'provenNeeds': sortedNeeds,
      'heldItemId': heldItemId,
      'heldPropId': heldPropId,
      'heldLiquidId': heldLiquidId,
      'heldCanDrink': heldCanDrink,
      if (scriptState.isNotEmpty) 'scriptState': cloneJsonMap(scriptState),
    };
  }

  /// Deep-clones a JSON-like map so snapshot/rollback buffers remain isolated
  /// from subsequent in-place mutations.
  static Map<String, Object?> cloneJsonMap(Map<String, Object?> source) => {
    for (final entry in source.entries) entry.key: _cloneJsonValue(entry.value),
  };

  static Object? _cloneJsonValue(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          if (entry.key is String)
            entry.key as String: _cloneJsonValue(entry.value),
      };
    }
    if (value is List) {
      return [for (final item in value) _cloneJsonValue(item)];
    }
    return value;
  }
}
