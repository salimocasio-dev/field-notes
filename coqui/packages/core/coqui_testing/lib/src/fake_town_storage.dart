import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/src/fake_platform.dart';

/// In-memory [TownSave] JSON store over [FakeKeyValueStore].
///
/// What it does: serializes and deserializes [TownSave] JSON under [key] inside
/// [store] using `TownSave.toJson()` / `TownSave.fromJson()`, optionally seeding
/// [initialSave], and records [saved], [loads], and [clears] for assertions.
/// No separate `TownStorage` contract exists in `coqui_contracts`, as Town
/// saves serialize through `TownSave` JSON over `KeyValueStore`.
///
/// What it does not do: no disk or browser `localStorage` persistence, no
/// schema migration beyond `TownSave.fromJson`, and no async save queuing.
class FakeTownStorage {
  /// Default storage key for Town saves.
  static const String defaultKey = 'town_save';

  FakeTownStorage({
    FakeKeyValueStore? store,
    this.key = defaultKey,
    TownSave? initialSave,
  }) : store = store ?? FakeKeyValueStore() {
    if (initialSave != null) {
      this.store.values[key] = jsonEncode(initialSave.toJson());
    }
  }

  /// Backing in-memory key-value store.
  final FakeKeyValueStore store;

  /// Storage key under which the serialized [TownSave] JSON is kept.
  final String key;

  /// Every [TownSave] passed to [save], in order.
  final List<TownSave> saved = [];

  /// How many times [load] was called.
  int loads = 0;

  /// How many times [clear] was called.
  int clears = 0;

  /// Raw serialized JSON currently stored at [key], or `null` if absent.
  String? get rawJson => store.read(key);

  /// Loads and decodes the stored [TownSave], or returns `null` when empty.
  TownSave? load() {
    loads++;
    final raw = store.read(key);
    if (raw == null || raw.isEmpty) return null;
    return TownSave.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// Encodes [value] as JSON, writes it to [store] under [key], and appends it
  /// to [saved].
  Future<void> save(TownSave value) async {
    saved.add(value);
    await store.write(key, jsonEncode(value.toJson()));
  }

  /// Increments [clears] and deletes [key] from [store].
  Future<void> clear() async {
    clears++;
    await store.delete(key);
  }
}
