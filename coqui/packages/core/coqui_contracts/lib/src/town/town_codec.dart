// Internal to the Town contracts: shared JSON and equality helpers.
// Not exported by the town.dart barrel.

import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/town/town_enums.dart';

const townStringListEq = ListEquality<String>();

const townStringSetEq = SetEquality<String>();

const townStringMapEq = MapEquality<String, String>();

const townPointMapEq = MapEquality<String, TownPoint>();

const townDeepEq = DeepCollectionEquality();

const townScheduleEq = MapEquality<TownTimeBlock, String?>();

Map<String, dynamic> townPointToJson(TownPoint p) => {
  'x': jsonNumber(p.x),
  'y': jsonNumber(p.y),
};

TownPoint townPointFromJson(Object? v) {
  final m = jsonMap(v);
  return (x: jsonDouble(m['x']), y: jsonDouble(m['y']));
}

List<TownPoint> townPointListFromJson(Object? v) => [
  for (final p in (v as List?) ?? const []) townPointFromJson(p),
];

T townEnumByName<T extends Enum>(List<T> values, Object? raw, {T? orElse}) {
  if (raw == null && orElse != null) return orElse;
  return values.byName(raw as String);
}

Map<String, Object?> townFreezeMap(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final e in source.entries) e.key: townFreezeValue(e.value),
    });

Object? townFreezeValue(Object? value) => switch (value) {
  Map<String, Object?> m => townFreezeMap(m),
  Map m => Map.unmodifiable({
    for (final e in m.entries) e.key: townFreezeValue(e.value),
  }),
  List l => List.unmodifiable([for (final v in l) townFreezeValue(v)]),
  Set s => Set.unmodifiable({for (final v in s) townFreezeValue(v)}),
  _ => value,
};
