import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/town_a1_layer.dart';

/// Persistence helper over [KeyValueStore] for Town save state and character
/// appearance.
abstract final class TownSaveStore {
  static const String storageSpace = 'town';
  static const String saveKey = 'town_save';
  static const String tipsKey = 'town_first_quest_tips';
  static const String quietModeKey = 'town_quiet_mode';
  static const String _mapOpenKey = 'town_map_open';
  static const String characterCreatedFlag = TownA1Layer.characterCreatedFlag;
  static const String lifeStageFlag = TownA1Layer.lifeStageFlag;
  static const String lifeStageKid = TownA1Layer.lifeStageKid;
  static const String lifeStageAdult = TownA1Layer.lifeStageAdult;
  static const String movedOutFlag = TownA1Layer.movedOutFlag;
  static const String a1StageFlag = TownA1Layer.a1StageFlag;

  /// Reads the persisted quiet-mode toggle, or `null` if never stored.
  static bool? readQuietMode(KeyValueStore store) {
    final raw = store.read(quietModeKey);
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    return null;
  }

  /// Persists the quiet-mode toggle across reloads.
  static Future<void> persistQuietMode(KeyValueStore store, bool value) =>
      store.write(quietModeKey, value ? 'true' : 'false');

  // The shell scopes the Town store to the active pack. The save already
  // holds the building and room to go back to.
  static bool isMapOpen(KeyValueStore store) =>
      store.read(_mapOpenKey) == 'true';

  static Future<void> persistMapOpen(KeyValueStore store, bool open) async {
    try {
      await store.write(_mapOpenKey, open.toString());
    } on Object {
      // Navigation still works when storage is unavailable.
    }
  }

  /// Reads and decodes [TownSave] from [store], returning `null` if missing,
  /// empty, or invalid JSON.
  static TownSave? read(KeyValueStore store) {
    final raw = store.read(saveKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return TownSave.fromJson(decoded);
    } on Object {
      return null;
    }
  }

  /// Whether [save] records that the player completed character creation.
  static bool hasCreatedCharacter(TownSave? save) =>
      save?.worldFlags[characterCreatedFlag] == true;

  /// Resolves the persisted life stage (`'a1_kid'` or `'a2_adult'`), falling
  /// back to [fallbackLevel].
  static String lifeStageOf(
    TownSave? save, {
    CefrLevel fallbackLevel = CefrLevel.a1,
  }) {
    final explicit = save?.worldFlags[lifeStageFlag];
    if (explicit == lifeStageAdult || save?.worldFlags[movedOutFlag] == true) {
      return lifeStageAdult;
    }
    if (explicit == lifeStageKid) return lifeStageKid;
    return fallbackLevel.index >= CefrLevel.a2.index
        ? lifeStageAdult
        : lifeStageKid;
  }

  /// Whether [save] records that the learner has moved out into adult life.
  static bool hasMovedOut(TownSave? save) =>
      save?.worldFlags[movedOutFlag] == true ||
      save?.worldFlags[lifeStageFlag] == lifeStageAdult;

  /// Persists [appearance] into [store] under [saveKey], preserving existing
  /// [TownSave] state from [engine] or [store] (or creating a v1 initial save)
  /// and updating character-created / life-stage flags.
  static Future<TownSave> persistAppearance({
    required KeyValueStore store,
    required CharacterAppearance appearance,
    TownEngine? engine,
    required Clock clock,
    String? lifeStage,
    bool? movedOut,
    String? a1Stage,
    String? currentBuildingId,
    String? currentRoomId,
  }) async {
    final base = engine?.exportSave() ?? read(store) ?? _defaultSave(clock);
    final resolvedLevel =
        engine?.state.learnerLevel ??
        (CreatorCatalog.isAdultBodyId(appearance.bodyId)
            ? CefrLevel.a2
            : CefrLevel.a1);
    final effectiveLifeStage =
        lifeStage ??
        (base.worldFlags[lifeStageFlag] as String?) ??
        (base.worldFlags[movedOutFlag] == true ||
                resolvedLevel.index >= CefrLevel.a2.index
            ? lifeStageAdult
            : lifeStageKid);
    final effectiveMovedOut =
        movedOut ??
        (base.worldFlags[movedOutFlag] as bool?) ??
        (effectiveLifeStage == lifeStageAdult);
    final mergedFlags = <String, Object?>{
      ...base.worldFlags,
      characterCreatedFlag: true,
      lifeStageFlag: effectiveLifeStage,
      movedOutFlag: effectiveMovedOut,
    };
    if (a1Stage != null) {
      mergedFlags[a1StageFlag] = a1Stage;
    } else if (effectiveLifeStage == lifeStageKid) {
      mergedFlags.putIfAbsent(a1StageFlag, () => 'a1_1');
    }

    final updated = TownSave(
      schemaVersion: base.schemaVersion,
      townDay: base.townDay,
      timeBlock: base.timeBlock,
      currentBuildingId: currentBuildingId ?? base.currentBuildingId,
      currentRoomId: currentRoomId ?? base.currentRoomId,
      money: base.money,
      slumpLevel: base.slumpLevel,
      ownedHomeItems: base.ownedHomeItems,
      activePlans: base.activePlans,
      appearance: CreatorCatalog.normalizePlayerAppearance(appearance),
      dialogueCooldowns: base.dialogueCooldowns,
      worldFlags: mergedFlags,
      normalDailyNeedTarget: base.normalDailyNeedTarget,
      lastRealDayUtc: base.lastRealDayUtc,
    );
    await store.write(saveKey, jsonEncode(updated.toJson()));
    return updated;
  }

  /// Persists updated [worldFlags] into [store] under [saveKey], preserving all
  /// other [TownSave] fields from [engine] or [store].
  static Future<TownSave> persistWorldFlags({
    required KeyValueStore store,
    required Map<String, Object?> worldFlags,
    TownEngine? engine,
    required Clock clock,
  }) async {
    final base = engine?.exportSave() ?? read(store) ?? _defaultSave(clock);
    final mergedFlags = <String, Object?>{...base.worldFlags, ...worldFlags};
    final updated = TownSave(
      schemaVersion: base.schemaVersion,
      townDay: base.townDay,
      timeBlock: base.timeBlock,
      currentBuildingId: base.currentBuildingId,
      currentRoomId: base.currentRoomId,
      money: base.money,
      slumpLevel: base.slumpLevel,
      ownedHomeItems: base.ownedHomeItems,
      activePlans: base.activePlans,
      appearance: base.appearance,
      dialogueCooldowns: base.dialogueCooldowns,
      worldFlags: mergedFlags,
      normalDailyNeedTarget: base.normalDailyNeedTarget,
      lastRealDayUtc: base.lastRealDayUtc,
    );
    await store.write(saveKey, jsonEncode(updated.toJson()));
    return updated;
  }

  static TownSave _defaultSave(Clock clock) {
    final dt = DateTime.fromMillisecondsSinceEpoch(clock.nowMs(), isUtc: true);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return TownSave(
      townDay: 1,
      timeBlock: TownTimeBlock.morning,
      currentBuildingId: 'home',
      currentRoomId: 'home_room',
      money: 20,
      slumpLevel: 0,
      appearance: CreatorCatalog.defaultKidAppearance,
      worldFlags: const {},
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '${dt.year}-$mm-$dd',
    );
  }
}
