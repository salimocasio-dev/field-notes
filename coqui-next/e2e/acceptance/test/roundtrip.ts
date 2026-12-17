import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import { repo, withScratch } from './host.ts';

await withScratch((directory) => {
  execFileSync('flutter', [
    'test', '--no-pub', '--reporter', 'expanded', join(import.meta.dirname, 'roundtrip_test.dart'),
  ], {
    cwd: join(repo, 'coqui/app'),
    env: { ...process.env, TZ: 'UTC', COQUI_ACCEPTANCE_TRANSFER: directory, COQUI_ACCEPTANCE_NODE: process.execPath },
    stdio: 'inherit',
  });
  return Promise.resolve();
});
