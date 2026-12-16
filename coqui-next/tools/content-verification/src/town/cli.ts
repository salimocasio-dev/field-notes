import { stat } from 'node:fs/promises';
import { resolve } from 'node:path';
import process from 'node:process';
import { findRepoRoot } from '../repo-root.ts';
import { verifyTownCast } from './cast.ts';
import { verifyProofDay } from './proof.ts';
import { verifySpanish } from './spanish.ts';
import { diskReader, loadPack } from './verify.ts';

const usage = 'Usage: node dist/verify-town.mjs [es|fr|ar|all] [--root <repo-directory>]\n';
const codes = ['es', 'fr', 'ar'] as const;

async function main(args: readonly string[]): Promise<number> {
  let root: string | undefined;
  let selection: typeof codes[number] | 'all' | undefined;
  const flags = args.values();
  const invalid = (message: string): number => {
    process.stderr.write(`Error: ${message}\n${usage}`);
    return 2;
  };
  for (const flag of flags) {
    if (flag === '--help' || flag === '-h') {
      process.stdout.write(usage);
      return 0;
    }
    if (flag === '--root') {
      const next = flags.next();
      if (next.done === true || next.value.startsWith('-')) return invalid('--root needs a value');
      root = resolve(next.value);
    } else if (selection === undefined && (flag === 'es' || flag === 'fr' || flag === 'ar' || flag === 'all')) {
      selection = flag;
    } else {
      return invalid(`unexpected argument ${flag}`);
    }
  }

  const chosen = selection === undefined || selection === 'all' ? codes : [selection];
  const hasAsset = async (base: string, path: string): Promise<boolean> => {
    try {
      const info = await stat(resolve(base, path));
      return info.isFile() && info.size > 0;
    } catch (error) {
      if (error instanceof Error && 'code' in error && error.code === 'ENOENT') return false;
      throw error;
    }
  };
  try {
    const base = root ?? findRepoRoot(import.meta.dirname);
    const read = diskReader(base);
    const packs = new Map(await Promise.all(chosen.map(async (code) => [code, await loadPack(code, read)] as const)));
    // The Spanish verifier also checks the French and Arabic cast registries.
    if (packs.has('es')) {
      for (const code of ['fr', 'ar'] as const) {
        if (!packs.has(code)) packs.set(code, await loadPack(code, read));
      }
    }
    for (const pack of packs.values()) await verifyTownCast(pack, read);
    for (const code of chosen) {
      const pack = packs.get(code);
      if (pack === undefined) throw new Error(`Missing loaded pack ${code}`);
      const summary = code === 'es' ? await verifySpanish(pack, read, (path) => hasAsset(base, path)) : verifyProofDay(code, pack);
      process.stdout.write(`${summary}\n`);
    }
    return 0;
  } catch (error) {
    process.stderr.write(`Town verification failed: ${error instanceof Error ? error.message : String(error)}\n`);
    return 1;
  }
}

process.exitCode = await main(process.argv.slice(2));
