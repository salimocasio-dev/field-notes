import assert from 'node:assert/strict';
import { dirname, isAbsolute, join } from 'node:path';
import { build } from 'vite';

const [outDir] = process.argv.slice(2);
assert(outDir && isAbsolute(outDir), 'Expected an absolute temporary build destination');
// A separate cache as well as a separate dist keeps this build independent
// of the app's normal Vite commands and other acceptance processes.
await build({
  root: process.cwd(),
  configLoader: 'runner',
  cacheDir: join(dirname(outDir), 'vite-cache'),
  mode: 'production',
  logLevel: 'warn',
  build: { outDir },
});
