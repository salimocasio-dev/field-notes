// js.dart: JavaScript behavior as preserved by the Flutter port.
export type StoredObject = Record<string, unknown>;

export function isObject(value: unknown): value is StoredObject {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function requireObject(value: unknown, name: string): StoredObject {
  if (!isObject(value)) throw new TypeError(`${name} must be an object.`);
  return value;
}

export function isList(value: unknown): value is unknown[] {
  return Array.isArray(value);
}

export function requireList(value: unknown, name: string): unknown[] {
  if (!isList(value)) throw new TypeError(`${name} must be an array.`);
  return value;
}

export function requireString(value: unknown, name: string): string {
  if (typeof value !== 'string') throw new TypeError(`${name} must be a string.`);
  return value;
}

export function objectMap<T = unknown>(): Record<string, T> {
  return Object.create(null) as Record<string, T>;
}

export function parseJson(text: string): unknown {
  return JSON.parse(text, (_key: string, value: unknown) =>
    isObject(value) ? Object.assign(objectMap(), value) : value,
  );
}

export function own(value: unknown, key: string): unknown {
  if (isObject(value)) return Object.hasOwn(value, key) ? value[key] : undefined;
  if ((isList(value) || typeof value === 'string') && /^(?:0|[1-9]\d*)$/.test(key)) {
    return value[Number(key)];
  }
  return undefined;
}

export function jsAssign(target: StoredObject, source: unknown): void {
  if (isObject(source) || isList(source)) Object.assign(target, source);
  else if (typeof source === 'string') {
    for (let i = 0; i < source.length; i++) target[String(i)] = source.charAt(i);
  }
}

export function ensureObject(target: StoredObject, key: string): StoredObject {
  const current = own(target, key);
  if (isObject(current)) return current;
  const created = objectMap();
  target[key] = created;
  return created;
}

export const dartTrim = (value: string): string => value.replace(/^[\s\u0085]+|[\s\u0085]+$/g, '');

const dartDouble = /^[+-]?(?:NaN|Infinity|(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][+-]?\d+)?)$/;

export function jsNumber(value: unknown): number {
  if (typeof value === 'number') return value;
  if (value === null) return 0;
  if (typeof value === 'boolean') return value ? 1 : 0;
  if (typeof value === 'string') {
    const trimmed = dartTrim(value);
    return trimmed === '' || dartDouble.test(trimmed) ? Number(trimmed) : Number.NaN;
  }
  return Number.NaN;
}

export function numberAt(value: StoredObject, key: string): number {
  return jsNumber(own(value, key));
}

export function numberOrZero(value: unknown): number {
  const number = jsNumber(value);
  return Number.isFinite(number) ? number : 0;
}

export function increment(record: StoredObject, key: string): void {
  record[key] = numberOrZero(own(record, key)) + 1;
}
