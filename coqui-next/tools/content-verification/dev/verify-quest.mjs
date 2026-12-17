import { resolve } from 'node:path';
import process from 'node:process';
import { createServer } from 'vite';

const args = process.argv.slice(2);
const questId = args[0] ?? null;
const root = resolve(import.meta.dirname, '..');
let result;
try {
  const server = await createServer({
    root, configFile: false, envDir: false, logLevel: 'silent',
    server: { middlewareMode: true, watch: null, hmr: false },
    ssr: { noExternal: /^@coqui\//, resolve: { conditions: ['node', 'development'] } },
  });
  try {
    const { verifyQuest } = await server.ssrLoadModule('/dev/quest/verify.ts');
    result = await verifyQuest(args);
  } finally {
    await server.close();
  }
} catch (error) {
  result = { questId, ok: false, stages: {}, artifacts: {}, diagnostics: [
    { stage: 'input', rule: 'verify.bootstrap', file: 'dev/verify-quest.mjs', path: [],
      message: error instanceof Error ? error.message : String(error) },
  ] };
}
process.stdout.write(JSON.stringify(result, null, 2) + '\n');
if (!result.ok) process.exitCode = 1;
