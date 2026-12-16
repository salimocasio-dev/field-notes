import { readFile, stat } from 'node:fs/promises';
import { resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { TownPackLoader } from '@coqui/content';
import { Mulberry32, type Clock, type KeyValueStore, type TownPack } from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { onTestFinished } from 'vitest';
import { TownWorldEngine, type TownWorldEngineOptions } from '../src/index';

const repository = pathToFileURL(resolve(import.meta.dirname, '../../../../..') + sep);
export const readRepo = (path: string): Promise<string> => readFile(new URL(path, repository), 'utf8');

export async function repoFileSize(path: string): Promise<number> {
  const info = await stat(new URL(path, repository)).catch(() => null);
  return info?.isFile() === true ? info.size : 0;
}

export function loadSpanish() {
  return new TownPackLoader(readRepo).load('es');
}

export function requireValue<T>(value: T | null | undefined): T {
  if (value == null) throw new Error('Missing test fixture value');
  return value;
}

export class FakeClock implements Clock {
  constructor(public now = 1795176000000) {}
  nowMs(): number { return this.now; }
}

export class MemoryKeys implements KeyValueStore {
  readonly #values = new Map<string, string>();
  read(key: string): string | null { return this.#values.get(key) ?? null; }
  write(key: string, value: string): Promise<void> {
    this.#values.set(key, value);
    return Promise.resolve();
  }
}

class StreakStore extends PalabrasStore {
  streakCalls = 0;

  override recordStreakDay(): void {
    this.streakCalls += 1;
    super.recordStreakDay();
  }
}

export function testProgress(clock: Clock = new FakeClock(), utcOffset = 0) {
  const progress = new StreakStore(new MemoryKeys(), clock, { utcOffset });
  onTestFinished(() => { progress.dispose(); });
  return progress;
}

export function testWorld(
  pack: TownPack,
  options: Partial<Omit<TownWorldEngineOptions, 'pack'>> = {},
) {
  const clock = options.clock ?? new FakeClock();
  const engine = new TownWorldEngine({
    pack, clock, progress: options.progress ?? testProgress(clock, options.utcOffsetMinutes),
    rng: new Mulberry32(314159), ...options,
  });
  onTestFinished(() => { engine.dispose(); });
  return engine;
}
