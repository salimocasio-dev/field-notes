import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { createServer } from 'vite';
import { workspace } from './host.ts';
import type * as BackupModule from './backup.ts';

const [input, output] = process.argv.slice(2);
assert(input && output, 'Expected a Flutter input and a TS output path');
const raw = await readFile(input, 'utf8');
// Use the workspace resolver for the production packages' extensionless imports.
const vite = await createServer({
  configFile: false, root: workspace, appType: 'custom',
  server: { middlewareMode: true, hmr: false, watch: null },
});
try {
  const { backupHarness, recordsOf } = await vite.ssrLoadModule(
    '/e2e/acceptance/test/backup.ts',
  ) as typeof BackupModule;
  const records = recordsOf(raw);
  const { backup, snapshot } = backupHarness({ keys: {}, books: {} }, Date.UTC(2026, 10, 20, 12));
  await backup.restore(raw);
  assert.deepEqual(snapshot(), records);
  const exported = await backup.makeFile();
  assert.deepEqual(recordsOf(exported), records);
  await writeFile(output, exported, { flag: 'wx' });
} finally {
  await vite.close();
}
