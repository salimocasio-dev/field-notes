import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';

const seed = 1577;
const dayMs = 86400000;
const minuteMs = 60000;
final baseMs = DateTime.utc(2026, 11, 20, 12).millisecondsSinceEpoch;

typedef Json = Map<String, Object?>;

Json step(String operation, Json input, Object? expected) => {
  'operation': operation,
  'input': input,
  'expected': expected,
};

Json scenario(String id, Json setup, List<Json> steps) => {
  'id': id,
  'setup': setup,
  'steps': steps,
};

class MemoryKeys
    implements KeyValueStore, ListableKeyValueStore, DeletableKeyValueStore {
  MemoryKeys([Map<String, String> initial = const {}]) : values = {...initial};

  final Map<String, String> values;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Iterable<String> keys() => values.keys.toList();
}

MemoryKeys wordStorage(Json words) => MemoryKeys({
  PalabrasStore.storageKey: jsonEncode({'palabras': words}),
});

Json wordsOf(PalabrasStore store) =>
    (jsonDecode(store.export()) as Map<String, dynamic>)['palabras']
        as Map<String, dynamic>;
