import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { TownPackLoader, type LoadedTownPack, type ReadText } from '@coqui/content';
import {
  Mulberry32,
  SPANISH,
  parseTownSave,
  townItemProgressKey,
  townSaveToJson,
  type KeyValueStore,
  type TownSave,
} from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';

import { AppTownEngine, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';

export const repoRoot = resolve(process.cwd(), '../../..');

const repoTexts = new Map<string, string>();

/** The repository's own files, as the app reads them. They do not change during a test run. */
export const readRepo: ReadText = (path) =>
  new Promise((done) => {
    const text = repoTexts.get(path) ?? readFileSync(resolve(repoRoot, path), 'utf8');
    repoTexts.set(path, text);
    done(text);
  });

export const loadPack = (code: string): Promise<LoadedTownPack> =>
  new TownPackLoader(readRepo).load(code);

/** 2026-11-20 12:00 UTC. */
export const SEED_NOW = Date.UTC(2026, 10, 20, 12);

/** A store whose writes can be held, dropped or refused. */
export class ToggleStore implements KeyValueStore {
  readonly values: Map<string, string>;
  /** Every payload written to the save key, in order. */
  readonly payloads: string[] = [];
  dropWrites = false;
  throwOnWrite = false;
  /** The call number (from 1) that throws. */
  throwOnCall: number | null = null;
  calls = 0;
  private gate: Promise<void> | null = null;

  constructor(initial: Readonly<Record<string, string>> = {}) {
    this.values = new Map(Object.entries(initial));
  }

  /** Holds every write until the returned function is called. */
  hold(): () => void {
    let release = (): void => undefined;
    this.gate = new Promise<void>((done) => {
      release = done;
    });
    return release;
  }

  read(key: string): string | null {
    return this.values.get(key) ?? null;
  }

  async write(key: string, value: string): Promise<void> {
    if (this.gate !== null) await this.gate;
    this.calls += 1;
    if (this.throwOnWrite || this.calls === this.throwOnCall) {
      throw new Error('simulated storage write failure');
    }
    if (this.dropWrites) return;
    if (key === TOWN_SAVE_KEY) this.payloads.push(value);
    this.values.set(key, value);
  }
}

/** The Family House's first day, finished: the world engine takes its commands as any other day. */
export const HOUSE_DONE: Readonly<Record<string, unknown>> = {
  'quest.family_house': { scriptState: { step: 'q15Done' } },
};

export interface SaveChanges {
  readonly building?: string;
  readonly room?: string;
  readonly money?: number;
  readonly day?: number;
  /** A null value removes the flag. */
  readonly flags?: Readonly<Record<string, unknown>>;
}

export function makeSave(changes: SaveChanges = {}): TownSave {
  const building = changes.building ?? 'family_house';
  return changed(
    {
      schemaVersion: 1,
      townDay: 1,
      timeBlock: 'morning',
      currentBuildingId: building,
      currentRoomId: building === 'family_house' ? 'family_living' : 'grocery_aisles',
      money: 20,
      slumpLevel: 0,
      ownedHomeItems: [],
      activePlans: [],
      appearance: parseTownSave({
        townDay: 1,
        timeBlock: 'morning',
        currentBuildingId: building,
        money: 0,
        slumpLevel: 0,
        appearance: {
          bodyId: 'kid_default',
          skinToneId: 'tone_2',
          hairId: 'hair_1',
          hairColorId: 'black',
          accentColorId: 'coral',
        },
        worldFlags: {},
        normalDailyNeedTarget: 3,
        lastRealDayUtc: '2026-11-19',
      }).appearance,
      dialogueCooldowns: {},
      worldFlags: { characterCreated: true, lifeStage: 'a1_kid', movedOut: false },
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '2026-11-19',
    },
    changes,
  );
}

/** `save` with flags set or removed and other fields replaced. */
export function changed(save: TownSave, changes: SaveChanges): TownSave {
  const flags: Record<string, unknown> = { ...save.worldFlags, ...changes.flags };
  for (const [key, value] of Object.entries(changes.flags ?? {})) {
    if (value === null) Reflect.deleteProperty(flags, key);
  }
  return {
    ...save,
    townDay: changes.day ?? save.townDay,
    money: changes.money ?? save.money,
    currentBuildingId: changes.building ?? save.currentBuildingId,
    currentRoomId: changes.room ?? save.currentRoomId,
    worldFlags: flags,
  };
}

export const encodeSave = (save: TownSave): string => JSON.stringify(townSaveToJson(save));

export function storedSave(store: KeyValueStore): TownSave {
  const raw = store.read(TOWN_SAVE_KEY);
  if (raw === null) throw new Error('no save was written');
  return parseTownSave(JSON.parse(raw));
}

export function makeEngine(
  pack: LoadedTownPack,
  store: KeyValueStore,
  { a1Done = false, metA1 = false } = {},
) {
  const clock = new FakeClock(SEED_NOW);
  const progress = new ProgressStores(new FakeKeyValueStore(), clock).forLanguage(SPANISH);
  if (a1Done) progress.markA1Done();
  if (metA1) {
    for (const item of Object.values(pack.items)) {
      if (item.level === 'a1') progress.markMet(townItemProgressKey(item));
    }
  }
  const engine = new AppTownEngine({
    pack,
    progress,
    clock,
    rng: new Mulberry32(1),
    townStore: store,
  });
  return { engine, progress };
}
