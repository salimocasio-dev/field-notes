import { join } from 'node:path';
import process from 'node:process';
import { findRepoRoot } from '../repo-root.ts';
import { buildPlan } from './plan.ts';
import { describePlan } from './report.ts';

const usage = `Usage: node dist/audio-plan.mjs --slice day1 [options]
  --slice <name>     the slice to plan (required; only "day1" exists)
  --dry-run          print the plan and cost (the default)
  --pack <dir>       the Town pack (defaults to the repository's content/town/es)
  --voices <file>    flat JSON: slot ID -> Gemini voice (per-slot override)
                     (defaults to cast_voices.json when present)
  -h, --help         show this help message
`;

function usageError(message: string): number {
  process.stderr.write(`Error: ${message}\n${usage}`);
  return 2;
}

function main(args: readonly string[]): number {
  let pack: string | undefined;
  let slice: string | undefined;
  let voices: string | undefined;
  let help = false;
  const allowed = ['-h', '--help', '--dry-run', '--slice', '--pack', '--voices'];
  // Reject record and other unsupported flags before even considering help or reading a pack.
  const unknown = args.find((arg) => arg.startsWith('-') && !allowed.includes(arg));
  if (unknown !== undefined) return usageError(`unknown argument ${unknown}`);
  const flags = args.values();
  for (const flag of flags) {
    switch (flag) {
      case '-h':
      case '--help': help = true; break;
      case '--dry-run': break;
      case '--slice':
      case '--pack':
      case '--voices': {
        const next = flags.next();
        if (next.done === true || next.value.startsWith('-')) return usageError(`${flag} needs a value`);
        if (flag === '--slice') slice = next.value;
        else if (flag === '--pack') pack = next.value;
        else voices = next.value;
        break;
      }
      default: return usageError(`unknown argument ${flag}`);
    }
  }
  if (help) {
    process.stdout.write(usage);
    return 0;
  }
  if (slice === undefined) return usageError('--slice is required');
  if (slice !== 'day1') return usageError(`unknown slice "${slice}" (only day1 exists)`);
  try {
    const packPath = pack ?? join(findRepoRoot(import.meta.dirname), 'content', 'town', 'es');
    process.stdout.write(describePlan(buildPlan(packPath, voices), packPath));
    process.stdout.write('\nDry run: nothing was recorded and no call was made.\n');
    return 0;
  } catch (error) {
    process.stderr.write(`Error: ${error instanceof Error ? error.message : String(error)}\n`);
    return 1;
  }
}

process.exitCode = main(process.argv.slice(2));
