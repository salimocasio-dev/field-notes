import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Persistence helper over [KeyValueStore] for Town save state and character
/// appearance.
abstract final class TownSaveStore {
  static const String storageSpace = 'town';
  static const String saveKey = 'town_save';
  static const String characterCreatedFlag = 'characterCreated';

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

  /// Persists [appearance] into [store] under [saveKey], preserving existing
  /// [TownSave] state from [engine] or [store] (or creating a v1 initial save)
  /// and setting `worldFlags['characterCreated'] = true`.
  static Future<TownSave> persistAppearance({
    required KeyValueStore store,
    required CharacterAppearance appearance,
    TownEngine? engine,
    required Clock clock,
  }) async {
    final base = engine?.exportSave() ?? read(store) ?? _defaultSave(clock);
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
      appearance: appearance,
      dialogueCooldowns: base.dialogueCooldowns,
      worldFlags: {...base.worldFlags, characterCreatedFlag: true},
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
      appearance: CharacterAppearance(
        bodyId: 'body_casual_tee',
        skinToneId: 'skin_tan',
        hairId: 'hair_short_messy',
        hairColorId: 'hair_espresso',
        accentColorId: 'accent_navy',
      ),
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '${dt.year}-$mm-$dd',
    );
  }
}
