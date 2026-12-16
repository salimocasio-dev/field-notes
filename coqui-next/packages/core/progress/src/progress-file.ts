import { isList, isObject, parseJson, type StoredObject } from './stored-json';

export function decodeProgressFile(
  text: string,
  objects: readonly string[],
  arrays: readonly string[],
): StoredObject {
  let decoded: unknown;
  try {
    decoded = parseJson(text);
  } catch {
    throw new SyntaxError('Progress file contains invalid JSON.');
  }
  if (!isObject(decoded)) throw new SyntaxError('Progress file must be a JSON object.');
  for (const key of ['dias', ...objects]) {
    if (Object.hasOwn(decoded, key) && !isObject(decoded[key])) {
      throw new SyntaxError(`${key} must be an object.`);
    }
  }
  for (const key of arrays) {
    if (Object.hasOwn(decoded, key) && !isList(decoded[key])) {
      throw new SyntaxError(`${key} must be an array.`);
    }
  }
  for (const key of ['minutos', 'v']) {
    if (Object.hasOwn(decoded, key) && !Number.isFinite(decoded[key])) {
      throw new SyntaxError(`${key} must be a finite number.`);
    }
  }
  return decoded;
}

export function decodeLanguageProgressFile(text: string): StoredObject {
  const decoded = decodeProgressFile(
    text,
    ['palabras', 'cuentos', 'ajustes', 'nivel', 'checks', 'llamadas', 'leidos', 'oidos'],
    ['addedWords', 'extra'],
  );
  const words = decoded['palabras'];
  if (
    isObject(words) &&
    Object.values(words).some((word) => !isObject(word) || typeof word['w'] !== 'string')
  ) {
    throw new SyntaxError('Each palabras entry must be an object with a string w.');
  }
  return decoded;
}

export function checkProgressFile(validate: () => void): string | null {
  try {
    validate();
    return null;
  } catch (error) {
    if (error instanceof SyntaxError) return error.message;
    throw error;
  }
}
