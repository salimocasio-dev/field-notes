// The visual proof: Flutter (reference) vs the web feature_check, side by side.
//   pnpm --filter @coqui/feature-check test:visual [-- options]
//   --state <name>          one state only            --viewport 393x852|1280x800   one viewport only
//   --recapture-flutter     capture Flutter again (default: reuse complete captures from the scratch dir)
//   --rebuild-flutter       rebuild the Flutter web builds even if they exist
//   --no-flutter            do not touch Flutter at all (use whatever captures exist)
// Steps: build Flutter (only if its builds are missing) -> capture Flutter (only if captures are missing)
//        -> capture Next (Vite dev server) -> compose into ./parity/<viewport>/<state>.png.
// Scratch dir (builds and raw captures, not committed): COQUI_VISUAL_SCRATCH.
import console from 'node:console';
import process from 'node:process';
import { spawn } from 'node:child_process';
import { existsSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { buildFlutter, flutterBuilt } from './flutter-build.mjs';
import { compose } from './compose.mjs';
import { SCRATCH, VIEWPORTS, here, parseArgs } from './lib.mjs';
import { states } from './states.mjs';

const args = parseArgs(process.argv.slice(2).filter((arg) => arg !== '--'));
const flutterCap = join(SCRATCH, 'cap/flutter');
const nextCap = join(SCRATCH, 'cap/next');
const only = typeof args.state === 'string' ? args.state : undefined;
const viewport = typeof args.viewport === 'string' ? args.viewport : undefined;
const timings = [];

function capture(target, out) {
  const argv = [join(here, 'capture.mjs'), '--target', target, '--out', out];
  if (only !== undefined) argv.push('--state', only);
  if (viewport !== undefined) argv.push('--viewport', viewport);
  return new Promise((ok, fail) => {
    const child = spawn(process.execPath, ['--no-warnings', ...argv], { stdio: ['ignore', 'pipe', 'inherit'] });
    let summary = '';
    child.stdout.on('data', (chunk) => { process.stdout.write(chunk); summary += chunk; });
    child.on('close', (code) => { if (code === 0 || summary.includes(' captured, ')) ok(summary); else fail(new Error(`capture --target ${target} exited ${String(code)}`)); });
  });
}

function flutterCaptured() {
  for (const name of Object.keys(VIEWPORTS)) {
    if (viewport !== undefined && viewport !== name) continue;
    for (const state of states) {
      if (only !== undefined && only !== state) continue;
      const dir = join(flutterCap, name);
      if (!existsSync(join(dir, `${state}.png`)) && !(existsSync(dir) && readdirSync(dir).includes(`${state}.error.txt`))) return false;
    }
  }
  return true;
}

async function step(name, work) {
  const t0 = Date.now();
  const value = await work();
  timings.push([name, Math.round((Date.now() - t0) / 100) / 10]);
  return value;
}

async function main() {
  const tally = (text) => ({ ok: (text.match(/^ok {2}/gm) ?? []).length, failed: (text.match(/^FAIL/gm) ?? []).length });
  let flutter = null;
  if (args['no-flutter'] !== true) {
    if (args['rebuild-flutter'] === true || !flutterBuilt()) {
      console.log('Flutter builds: building (slow, minutes)...');
      await step('flutter build', () => buildFlutter({ force: args['rebuild-flutter'] === true }));
    } else console.log('Flutter builds: reusing', SCRATCH);
    if (args['recapture-flutter'] === true || !flutterCaptured()) {
      flutter = tally(await step('capture flutter', () => capture('flutter', flutterCap)));
    } else console.log('Flutter captures: reusing', flutterCap);
  }
  const next = tally(await step('capture next', () => capture('next', nextCap)));
  const files = await step('compose', () => compose({ flutterDir: flutterCap, nextDir: nextCap, outDir: join(here, 'parity'), only, viewport }));
  console.log('\n== visual proof summary ==');
  if (flutter !== null) console.log(`flutter: ${String(flutter.ok)} captured, ${String(flutter.failed)} failed`);
  console.log(`next:    ${String(next.ok)} captured, ${String(next.failed)} failed (each failed state is a labelled placeholder)`);
  console.log(`composites: ${String(files.length)} written to ${join(here, 'parity')}`);
  for (const [name, seconds] of timings) console.log(`  ${name}: ${String(seconds)}s`);
  if (next.failed > 0) throw new Error(`${String(next.failed)} Next state(s) failed (not reached, or the tap-size / overflow audit)`);
}

main().catch((error) => { console.error(`\nvisual proof failed: ${String(error.message ?? error)}`); process.exit(1); });
