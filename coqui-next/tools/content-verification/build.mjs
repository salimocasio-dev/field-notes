import { join } from 'node:path';
import { argv } from 'node:process';
import { build } from 'vite';

const entries = new Map([
  ['score', 'src/speech/cli.ts'],
  ['audio-plan', 'src/audio/cli.ts'],
  ['verify-town', 'src/town/cli.ts'],
]);
const selected = argv.slice(2);
const input = Object.fromEntries((selected.length === 0 ? [...entries.keys()] : selected)
  .map((name) => {
    const entry = entries.get(name);
    if (entry === undefined) throw new Error(`Unknown CLI entry "${name}".`);
    return [name, join(import.meta.dirname, entry)];
  }));

await build({
  root: import.meta.dirname,
  configFile: false,
  logLevel: 'warn',
  ssr: { noExternal: true },
  build: {
    ssr: true,
    target: 'node22',
    emptyOutDir: selected.length === 0,
    rolldownOptions: {
      input,
      output: { entryFileNames: '[name].mjs' },
    },
  },
});
