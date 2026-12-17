export function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function requireRecord(value: unknown, what: string): Readonly<Record<string, unknown>> {
  if (!isRecord(value)) throw new TypeError(`${what} must be a JSON object.`);
  return value;
}

export function requireArray(value: unknown, what: string): readonly unknown[] {
  if (!Array.isArray(value)) throw new TypeError(`${what} must be a JSON list.`);
  return value;
}

export function requireString(value: unknown, what: string): string {
  if (typeof value !== 'string') throw new TypeError(`${what} must be a string.`);
  return value;
}

export function optionalString(value: unknown, what: string): string | null {
  return value === null || value === undefined ? null : requireString(value, what);
}

export function jsonInt(value: unknown, orElse = 0): number {
  if (value === null || value === undefined) return orElse;
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new TypeError('value must be a finite number.');
  }
  return Math.trunc(value) + 0;
}

export function jsonStrings(value: unknown): string[] {
  if (value === null || value === undefined) return [];
  return requireArray(value, 'value').map((item) => requireString(item, 'list item'));
}

export function jsonMap(value: unknown): Readonly<Record<string, unknown>> {
  return value === null || value === undefined ? {} : requireRecord(value, 'value');
}

export function readProperty(target: object, key: string): unknown {
  if (!(key in target)) return undefined;
  return (target as Readonly<Record<string, unknown>>)[key];
}

export function ownProperty(target: object, key: string): unknown {
  if (!Object.hasOwn(target, key)) return undefined;
  return (target as Readonly<Record<string, unknown>>)[key];
}
