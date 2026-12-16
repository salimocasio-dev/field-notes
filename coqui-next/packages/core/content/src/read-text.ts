import { makeLanguage, type Language } from '@coqui/contracts';

/** Reads UTF-8 text at a repository-relative path. Rejects if the path is unavailable. */
export type ReadText = (path: string) => Promise<string>;

type Fields = Readonly<Record<string, unknown>>;
export type { Fields };

export function isObject(value: unknown): value is Fields {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function object(value: unknown, path: string): Fields {
  if (!isObject(value)) throw new TypeError(`${path} must be an object`);
  return value;
}

export function list(value: unknown, path: string): readonly unknown[] {
  if (!Array.isArray(value)) throw new TypeError(`${path} must be an array`);
  return value;
}

export function string(value: unknown, path: string): string {
  if (typeof value !== 'string') throw new TypeError(`${path} must be a string`);
  return value;
}

export function nonempty(value: unknown, path: string): string {
  const text = string(value, path);
  if (text.trim() === '') throw new TypeError(`${path} must be nonempty`);
  return text;
}

export function strings(value: unknown, path: string): readonly string[] {
  return list(value, path).map((entry) => string(entry, path));
}

export function stringMap(value: unknown, path: string): Readonly<Record<string, string>> {
  return Object.freeze(Object.fromEntries(
    Object.entries(object(value, path)).map(([id, entry]) => [id, string(entry, `${path}.${id}`)]),
  ));
}

export function own<T>(entries: Readonly<Record<string, T>>, id: string): T | undefined {
  return Object.hasOwn(entries, id) ? entries[id] : undefined;
}

// The final negative assertion requires actual end of input, including for trailing newlines.
export function isSafeSegment(value: unknown): value is string {
  return typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9._-]*(?![\s\S])/u.test(value);
}

export function segment(value: unknown, path: string): string {
  if (!isSafeSegment(value)) throw new TypeError(`${path} has an unsafe path segment`);
  return value;
}

export function relativePath(value: unknown, path: string): string {
  const name = string(value, path);
  for (const part of name.split('/')) segment(part, path);
  return name;
}

export function decode(text: string, path: string): unknown {
  try {
    return JSON.parse(text) as unknown;
  } catch (error) {
    throw new SyntaxError(`${path} contains invalid JSON`, { cause: error });
  }
}

export async function readJson(read: ReadText, path: string): Promise<unknown> {
  return decode(await read(path), path);
}

export async function readOptionalJson(read: ReadText, path: string): Promise<unknown> {
  let text: string;
  try {
    text = await read(path);
  } catch {
    return undefined;
  }
  return decode(text, path);
}

export function freezeJson<T>(value: T): T {
  if (Array.isArray(value)) {
    for (const entry of value as readonly unknown[]) freezeJson(entry);
    Object.freeze(value);
  } else if (isObject(value)) {
    for (const entry of Object.values(value)) freezeJson(entry);
    Object.freeze(value);
  }
  return value;
}

export function checkKeys(value: Fields, allowed: readonly string[], path: string): void {
  const extra = Object.keys(value).filter((key) => !allowed.includes(key));
  if (extra.length > 0) throw new TypeError(`${path} has unknown keys: ${extra.sort().join(', ')}`);
}

export function parseLanguage(value: unknown, path: string): Language {
  const language = object(value, path);
  const field = (key: string) => nonempty(own(language, key), `${path}.${key}`);
  const direction = field('direction');
  if (direction !== 'ltr' && direction !== 'rtl') throw new TypeError(`${path}.direction is invalid`);
  return makeLanguage({
    code: segment(field('code'), `${path}.code`),
    englishName: field('englishName'),
    nativeName: field('nativeName'),
    recognitionLocale: field('recognitionLocale'),
    direction,
    script: field('script'),
    partnerName: field('partnerName'),
    callAgentId: field('callAgentId'),
    micWords: stringMap(language['micWords'], `${path}.micWords`),
    tabNames: stringMap(language['tabNames'], `${path}.tabNames`),
    a11yWords: stringMap(language['a11yWords'] ?? {}, `${path}.a11yWords`),
  });
}
