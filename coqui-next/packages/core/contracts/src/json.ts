// json.dart: helpers for reading and writing today's JSON. Where a Dart cast would
// throw, these throw TypeError. Only the two Json types are public.

export type JsonValue = null | boolean | number | string | readonly JsonValue[] | JsonObject;

export interface JsonObject {
  readonly [key: string]: JsonValue;
}

export function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Dart `v as Map`. */
export function requireRecord(value: unknown, what: string): Readonly<Record<string, unknown>> {
  if (!isRecord(value)) throw new TypeError(`${what} must be a JSON object.`);
  return value;
}

/** Dart `v as List`. */
export function requireArray(value: unknown, what: string): readonly unknown[] {
  if (!Array.isArray(value)) throw new TypeError(`${what} must be a JSON list.`);
  return value;
}

/** Dart `v as String`. */
export function requireString(value: unknown, what: string): string {
  if (typeof value !== 'string') throw new TypeError(`${what} must be a string.`);
  return value;
}

/** Dart `v as String?`. */
export function optionalString(value: unknown, what: string): string | null {
  return value === null || value === undefined ? null : requireString(value, what);
}

/** Dart `v as num`. */
export function requireNumber(value: unknown, what: string): number {
  if (typeof value !== 'number') throw new TypeError(`${what} must be a number.`);
  return value;
}

// Dart `num.toInt()`: truncates, and throws on NaN and infinity.
function toInt(value: unknown): number {
  const number = requireNumber(value, 'value');
  if (!Number.isFinite(number)) throw new TypeError('value must be a finite number.');
  // Adding zero turns -0 into 0, as an int has no sign on zero.
  return Math.trunc(number) + 0;
}

export function jsonInt(value: unknown, orElse = 0): number {
  return value === null || value === undefined ? orElse : toInt(value);
}

export function jsonIntOrNull(value: unknown): number | null {
  return value === null || value === undefined ? null : toInt(value);
}

/** Dart `jsonDouble` and `jsonNum`: a number as it is. */
export function jsonNum(value: unknown, orElse = 0): number {
  return value === null || value === undefined ? orElse : requireNumber(value, 'value');
}

export function jsonStrings(value: unknown): string[] {
  if (value === null || value === undefined) return [];
  return requireArray(value, 'value').map((item) => requireString(item, 'list item'));
}

export function jsonMap(value: unknown): Readonly<Record<string, unknown>> {
  return value === null || value === undefined ? {} : requireRecord(value, 'value');
}

/** Reads an own property only, so a key such as `constructor` is never inherited. */
export function own(record: Readonly<Record<string, unknown>>, key: string): unknown {
  return Object.hasOwn(record, key) ? record[key] : undefined;
}

/** A record with every value mapped, keeping keys (including `__proto__`) as data. */
export function mapValues<T, U>(
  record: Readonly<Record<string, T>>,
  map: (value: T, key: string) => U,
): Record<string, U> {
  return Object.fromEntries(Object.entries(record).map(([key, value]) => [key, map(value, key)]));
}

/** Deep equality of decoded JSON values (Dart `DeepCollectionEquality`). */
export function jsonEquals(left: unknown, right: unknown): boolean {
  if (left === right) return true;
  if (Array.isArray(left)) {
    return (
      Array.isArray(right) &&
      left.length === right.length &&
      left.every((item, index) => jsonEquals(item, right[index]))
    );
  }
  if (!isRecord(left) || !isRecord(right)) return false;
  const keys = Object.keys(left);
  return (
    keys.length === Object.keys(right).length &&
    keys.every((key) => Object.hasOwn(right, key) && jsonEquals(left[key], right[key]))
  );
}
