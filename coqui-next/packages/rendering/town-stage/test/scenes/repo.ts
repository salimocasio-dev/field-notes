import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export const repoRoot = pathToFileURL(resolve(import.meta.dirname, '../../../../../..') + '/');

export async function readRepoText(relativePath: string): Promise<string> {
  return readFile(new URL(relativePath, repoRoot), 'utf8');
}

export async function readRepoJson<T>(relativePath: string): Promise<T> {
  return JSON.parse(await readRepoText(relativePath)) as T;
}
