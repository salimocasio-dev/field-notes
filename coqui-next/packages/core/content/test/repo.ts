import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import type { ReadText } from '../src/index';

export const root = pathToFileURL(resolve(import.meta.dirname, '../../../../..') + '/');
export const readRepo: ReadText = (path) => readFile(new URL(path, root), 'utf8');

export async function repoJson<T>(path: string): Promise<T> {
  return JSON.parse(await readRepo(path)) as T;
}

export function memoryReader(files: Readonly<Record<string, unknown>>, requested: string[] = []): ReadText {
  return (path) => {
    requested.push(path);
    return Object.hasOwn(files, path)
      ? Promise.resolve(JSON.stringify(files[path]))
      : Promise.reject(new Error(`Missing fixture: ${path}`));
  };
}
