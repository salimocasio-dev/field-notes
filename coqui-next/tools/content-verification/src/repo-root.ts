import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';

export function findRepoRoot(start: string): string {
  let directory = start;
  for (;;) {
    if (existsSync(join(directory, 'content', 'town', 'es', 'manifest.json'))) return directory;
    const parent = dirname(directory);
    if (parent === directory) throw new Error(`Could not locate the Town packs from ${start}`);
    directory = parent;
  }
}
