import { readFileSync } from 'node:fs';

export type JsonObject = Record<string, unknown>;

export function isObject(value: unknown): value is JsonObject {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

const doubleFields = new WeakMap<object, Set<string>>();

export function parseJson(source: string): unknown {
  return JSON.parse(source, function (this: object, key: string, value: unknown, context?: { source?: string }) {
    // Dart distinguishes an int from a double even when both have the same value.
    if (typeof value === 'number' && /[.eE]/.test(context?.source ?? '')) {
      const fields = doubleFields.get(this) ?? new Set<string>();
      fields.add(key);
      doubleFields.set(this, fields);
    }
    return value;
  }) as unknown;
}

export function wasDouble(record: JsonObject, key: string): boolean {
  return doubleFields.get(record)?.has(key) ?? false;
}

export function readJson(path: string | URL): unknown {
  return parseJson(readFileSync(path, 'utf8'));
}

// Dart String.trim also recognizes NEL.
export function trim(value: string): string {
  return value.replace(/^[\s\u0085]+|[\s\u0085]+$/g, '');
}

export function displayValue(value: unknown): string {
  if (value == null) return 'null';
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') return String(value);
  return JSON.stringify(value);
}
