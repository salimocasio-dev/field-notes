// town/town_codec.dart: internal JSON helpers for the Town contracts. Not exported.
import { isRecord, jsonMap, jsonNum, mapValues, requireArray } from '../json';
import type { TownPoint } from './enums';

export function townPointToJson(point: TownPoint): Record<string, unknown> {
  return { x: point.x, y: point.y };
}

export function townPointFromJson(json: unknown): TownPoint {
  const record = jsonMap(json);
  return { x: jsonNum(record['x']), y: jsonNum(record['y']) };
}

/** Dart `(v as List?) ?? const []`. */
export function optionalList(json: unknown, what: string): readonly unknown[] {
  return json === null || json === undefined ? [] : requireArray(json, what);
}

export function townPointListFromJson(json: unknown): readonly TownPoint[] {
  return optionalList(json, 'points').map(townPointFromJson);
}

// town_codec.dart: townEnumByName
/** The named value; `orElse` covers a missing value only, never an unknown name. */
export function enumByName<T extends string>(
  values: readonly T[],
  raw: unknown,
  orElse?: T,
): T {
  if ((raw === null || raw === undefined) && orElse !== undefined) return orElse;
  const value = values.find((name) => name === raw);
  // Dart: TypeError or ArgumentError
  if (value === undefined) throw new TypeError(`Unknown enum name: ${String(raw)}`);
  return value;
}

// town_codec.dart: townFreezeValue
/** A deeply frozen copy of JSON-like data, including sets. */
export function freezeValue(value: unknown): unknown {
  if (Array.isArray(value)) return Object.freeze(value.map(freezeValue));
  if (value instanceof Set) return new Set(Array.from(value, freezeValue));
  if (isRecord(value)) return freezeRecord(value);
  return value;
}

export function freezeRecord(
  record: Readonly<Record<string, unknown>>,
): Readonly<Record<string, unknown>> {
  return Object.freeze(mapValues(record, freezeValue));
}
