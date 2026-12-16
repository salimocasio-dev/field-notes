import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';
import { afterEach } from 'vitest';
import { findRepoRoot } from '../src/repo-root.ts';

export const repo = findRepoRoot(import.meta.dirname);
const dist = fileURLToPath(new URL('../dist/', import.meta.url));

export function cli(entry: string, ...args: string[]) {
  const run = spawnSync(process.execPath, [join(dist, `${entry}.mjs`), ...args], {
    cwd: repo, encoding: 'utf8',
  });
  if (run.error !== undefined) throw run.error;
  return run;
}

const temporary: string[] = [];
export function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), 'coqui-content-verification-'));
  temporary.push(dir);
  return dir;
}

afterEach(() => {
  for (const dir of temporary.splice(0)) rmSync(dir, { recursive: true, force: true });
});

export function digest(text: string): string {
  return createHash('sha256').update(text).digest('hex');
}
