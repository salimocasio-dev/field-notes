import {
  characterAppearanceToJson,
  parseTownSave,
  townSaveToJson,
  type CharacterAppearance,
  type Clock,
  type KeyValueStore,
  type ProgressStore,
  type Rng,
  type Subscribable,
  type TownActivePrompt,
  type TownCommand,
  type TownEngine,
  type TownEvent,
  type TownNpc,
  type TownPack,
  type TownSave,
  type TownSnapshot,
} from '@coqui/contracts';
import {
  TownCalendar,
  TownWorldEngine,
  type A1StageExamHandoff,
  type FamilyHouseInput,
  type FamilyHouseView,
  type TownDailyState,
  type TownMoveOut,
} from '@coqui/world';

import { familyHouseOptionsOf } from './family-house-options.ts';
import { jsonEqual } from './json-equal.ts';
import {
  changeOf,
  isEngineOwnedFlag,
  isMove,
  withChange,
  type ExternalChange,
} from './town-external-change.ts';

// town_runtime.dart: AppTownEngine.

export const TOWN_SAVE_KEY = 'town_save';
/** Where a save that cannot be read is copied, untouched. */
export const TOWN_UNREADABLE_SAVE_KEY = 'town_save_unreadable';
/** The world flag the character creator sets once the character is made. */
const CHARACTER_CREATED = 'characterCreated';
/** The furthest back a saved day is handed to the world engine. */
const MAX_DAYS_BACK = 400;
/** What an action answers once the engine is closed. */
const CLOSED: TownEvent = { type: 'townNoOpEvent', reason: 'closed' };

const houseGender = (save: TownSave | undefined): 'boy' | 'girl' =>
  save?.appearance.sex === 'female' ? 'girl' : 'boy';

export interface AppTownEngineOptions {
  readonly pack: TownPack;
  readonly progress: ProgressStore & { readonly a1Done: boolean };
  readonly clock: Clock;
  readonly rng: Rng;
  readonly townStore: KeyValueStore;
  /**
   * The Family House's first day: a child's first day is the house, played step by step through
   * `dispatchFamilyHouse`. Off, the world engine takes every command as it always did.
   */
  readonly familyHouse?: boolean;
}

/**
 * The family house for a child who has not moved out, the home building for everyone else, or the
 * pack's first building.
 */
export function resolveHomeBuildingId(
  pack: TownPack,
  progress: { readonly a1Done: boolean },
  saved: TownSave | null,
): string {
  const movedOut =
    saved?.worldFlags['movedOut'] === true ||
    saved?.worldFlags['lifeStage'] === 'a2_adult' ||
    progress.a1Done;
  const { buildings } = pack.layout;
  const building = (id: string) => buildings.find((candidate) => candidate.id === id);
  if (!movedOut && building('family_house')?.lockedUntilLevel === 'a1') return 'family_house';
  if (building('home') !== undefined) return 'home';
  return buildings[0]?.id ?? 'home';
}

function decodeSave(raw: string): TownSave | null {
  try {
    return parseTownSave(JSON.parse(raw));
  } catch {
    return null;
  }
}

/** A stored Town save the app can open; null for any other text. */
export function openableTownSave(raw: string): TownSave | null {
  const save = decodeSave(raw);
  if (save === null) return null;
  try {
    // The parser takes any text for the day, and the world engine refuses to load most.
    TownCalendar.parseDayKey(save.lastRealDayUtc);
  } catch {
    return null;
  }
  return save;
}

function featureFlagsOf(save: TownSave, familyHouse: boolean): Record<string, unknown> {
  return Object.fromEntries(
    Object.entries(save.worldFlags).filter(([key]) => !isEngineOwnedFlag(key, familyHouse)),
  );
}

function engineFlagsOf(save: TownSave, familyHouse: boolean): Record<string, unknown> {
  return Object.fromEntries(
    Object.entries(save.worldFlags).filter(([key]) => isEngineOwnedFlag(key, familyHouse)),
  );
}

/** A save as the engine writes it. */
export const encode = (save: TownSave): string => JSON.stringify(townSaveToJson(save));

/** A value and its listeners. */
class Emitter<T> implements Subscribable<T> {
  private readonly listeners = new Set<(value: T) => void>();

  subscribe = (listener: (value: T) => void): (() => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  emit(value: T): void {
    for (const listener of [...this.listeners]) listener(value);
  }

  clear(): void {
    this.listeners.clear();
  }
}

export interface SaveFailedState {
  readonly get: () => boolean;
  readonly subscribe: (listener: (failed: boolean) => void) => () => void;
}

/**
 * The one record of the Town save; the store only keeps it. Every world flag has one owner: the
 * world engine owns its own state and `world.*`, `lifeStage`, `movedOut`, `a1Stage`; the feature
 * (through `writeExternalSave`) owns every other flag. Nothing is merged back from the store after
 * start.
 */
export class AppTownEngine implements TownEngine {
  private readonly emitter = new Emitter<TownSnapshot>();
  private readonly failures = new Emitter<boolean>();
  private failed = false;
  private inner: TownWorldEngine;
  // The Family House's lines are the child's gender: the engine is made again when that changes.
  private innerGender: 'boy' | 'girl';
  private stopInner: () => void;
  private disposed = false;
  private featureFlags: Readonly<Record<string, unknown>> = {};
  private lastRawSave: string | null = null;
  private lastRawReadable = false;
  private retryPending = false;
  private pendingWrites = 0;
  private writeQueue: Promise<void> = Promise.resolve();

  readonly changes: Subscribable<TownSnapshot> = this.emitter;
  /** Whether the most recent save failed: it threw, or did not stick when read back. */
  readonly saveFailed: SaveFailedState = {
    get: () => this.failed,
    subscribe: (listener) => this.failures.subscribe(listener),
  };

  constructor(private readonly options: AppTownEngineOptions) {
    const saved = this.readSaved();
    if (saved !== null) this.featureFlags = featureFlagsOf(saved, this.playsHouse);
    this.innerGender = houseGender(saved ?? undefined);
    this.inner = this.world(
      resolveHomeBuildingId(options.pack, options.progress, saved),
      this.innerGender,
      saved === null ? undefined : this.withinReach(saved),
    );
    this.stopInner = this.follow(this.inner);
  }

  get state(): TownSnapshot {
    return this.inner.state;
  }

  /** Whether the world engine plays the Family House, and so keeps its place in the save. */
  private get playsHouse(): boolean {
    return this.options.familyHouse === true;
  }

  get homeBuildingId(): string {
    return this.inner.homeBuildingId;
  }

  get characterCreated(): boolean {
    return this.featureFlags[CHARACTER_CREATED] === true;
  }

  // What the Town screen reads of the world engine, as the engine now holds it.
  get familyHouse(): FamilyHouseView | null {
    return this.inner.familyHouse;
  }

  get a1ExamHandoff(): A1StageExamHandoff | null {
    return this.inner.a1ExamHandoff;
  }

  get canMoveOut(): boolean {
    return this.inner.canMoveOut;
  }

  get dailyState(): TownDailyState {
    return this.inner.dailyState;
  }

  get companionNpc(): TownNpc | null {
    return this.inner.companionNpc;
  }

  get pendingA1ExtraIntroIds(): readonly string[] {
    return this.inner.pendingA1ExtraIntroIds;
  }

  get isA1KidMode(): boolean {
    return this.inner.isA1KidMode;
  }

  get activeHomeBuildingId(): string {
    return this.inner.activeHomeBuildingId;
  }

  priceOf(itemId: string): number {
    return this.inner.priceOf(itemId);
  }

  isItemUnlocked(itemId: string): boolean {
    return this.inner.isItemUnlocked(itemId);
  }

  /** The world engine's own state and flags, plus the feature-owned flags. */
  exportSave(): TownSave {
    const save = this.inner.exportSave();
    return { ...save, worldFlags: { ...engineFlagsOf(save, this.playsHouse), ...this.featureFlags } };
  }

  loadSave(save: TownSave): void {
    this.featureFlags = featureFlagsOf(save, this.playsHouse);
    this.adopt(save);
  }

  /** Waits until no save is queued or running, those queued while it waits included. */
  async flushWrites(): Promise<void> {
    let seen: Promise<void>;
    do {
      seen = this.writeQueue;
      await seen;
    } while (seen !== this.writeQueue || this.pendingWrites > 0);
  }

  /**
   * Writes the record again when the last save was refused or did not stick. Nothing else asks
   * for it until the learner changes something, and a device that has room again should not wait
   * for that. Resolves when the write has finished; does nothing when the last save held.
   */
  async saveAgain(): Promise<void> {
    if (this.disposed || !this.characterCreated || !(this.failed || this.retryPending)) return;
    await this.persist(false);
  }

  /**
   * Takes an outside `town_save` value (the character creator, a room's world flags) into the one
   * record, then writes the record. It is taken as the change it makes to the record it was built
   * from. A move between life stages is applied only once its own save is written. A value that is
   * not a readable save is written as it is. Rejects when the store does.
   */
  writeExternalSave(value: string): Promise<void> {
    if (this.disposed) return Promise.reject(new Error('This Town engine is closed.'));
    const parsed = decodeSave(value);
    if (parsed === null) return this.enqueue(() => this.writeRaw(() => value, true));
    const change = changeOf(parsed, this.exportSave(), this.characterCreated, this.playsHouse);
    if (isMove(change)) {
      // Memory takes the move only after its own write; until then it lives in the write.
      let written = '';
      return this.enqueue(() =>
        this.writeRaw(
          () => {
            written = encode(withChange(this.exportSave(), change));
            return written;
          },
          true,
          () => {
            this.applyChange(change);
            if (encode(this.exportSave()) !== written) void this.persist(false);
          },
        ),
      );
    }
    this.applyChange(change);
    return this.persist(true);
  }

  dispatch(command: TownCommand): TownEvent {
    const event = this.inner.dispatch(command);
    this.changed(command.type !== 'updateAppearance');
    return event;
  }

  // The world engine's actions: what changes is taken in and saved as `dispatch` does. Once the
  // engine is closed they change nothing, write nothing and answer with nothing.

  /** Whether the step was taken. */
  dispatchFamilyHouse(cue: object, input: FamilyHouseInput): boolean {
    if (this.disposed) return false;
    const taken = this.inner.dispatchFamilyHouse(cue, input);
    if (taken) this.changed(true);
    return taken;
  }

  /** What the learner can do by voice is not part of the save. */
  setFamilyHouseSpeechAvailable(available: boolean): void {
    if (!this.disposed) this.inner.setFamilyHouseSpeechAvailable(available);
  }

  commitFamilyHouseSleep(cue: object): TownEvent | null {
    if (this.disposed) return null;
    const event = this.inner.commitFamilyHouseSleep(cue);
    if (event !== null) this.changed(true);
    return event;
  }

  completeMoveOut(appearance?: CharacterAppearance): TownMoveOut | null {
    if (this.disposed) return null;
    const moved = this.inner.completeMoveOut(appearance);
    if (moved !== null) this.changed(true);
    return moved;
  }

  startA1DuePrompt(speakerId?: string, includeSessionRecheck?: boolean): TownActivePrompt | null {
    if (this.disposed) return null;
    const prompt = this.inner.startA1DuePrompt(speakerId, includeSessionRecheck);
    if (prompt !== null) this.changed(true);
    return prompt;
  }

  startA1ExtraIntroPrompt(speakerId?: string, maxBatchSize?: number): TownActivePrompt | null {
    if (this.disposed) return null;
    const prompt = this.inner.startA1ExtraIntroPrompt(speakerId, maxBatchSize);
    if (prompt !== null) this.changed(true);
    return prompt;
  }

  confirmWrongSpokenItem(): TownEvent {
    return this.answered(() => this.inner.confirmWrongSpokenItem());
  }

  retrySpeakingPrompt(): TownEvent {
    return this.answered(() => this.inner.retrySpeakingPrompt());
  }

  /** Finishes the queued saves and closes. Nothing is written by this engine afterwards. */
  async dispose(): Promise<void> {
    if (this.disposed) return;
    this.disposed = true;
    this.stopInner();
    await this.flushWrites();
    this.emitter.clear();
    this.failures.clear();
    this.inner.dispose();
  }

  /** An answer that the world engine always gives, an event: a no-op changes nothing. */
  private answered(act: () => TownEvent): TownEvent {
    if (this.disposed) return CLOSED;
    const event = act();
    if (event.type !== 'townNoOpEvent') this.changed(true);
    return event;
  }

  /** After the world engine changed something: take in its home, and save when that is wanted. */
  private changed(save: boolean): void {
    this.adoptHome(this.exportSave());
    if (save && !this.disposed && (this.characterCreated || this.retryPending)) {
      void this.persist(false);
    }
  }

  private world(
    homeBuildingId: string,
    gender: 'boy' | 'girl',
    initialSave: TownSave | undefined,
  ): TownWorldEngine {
    const { pack, progress, clock, rng } = this.options;
    const familyHouse =
      this.options.familyHouse === true ? familyHouseOptionsOf(pack, gender) : null;
    return new TownWorldEngine({
      pack,
      progress,
      clock,
      rng,
      homeBuildingId,
      ...(familyHouse === null ? {} : { familyHouse }),
      ...(initialSave === undefined ? {} : { initialSave }),
    });
  }

  private follow(world: TownWorldEngine): () => void {
    return world.changes.subscribe((snapshot) => {
      if (!this.disposed) this.emitter.emit(snapshot);
    });
  }

  /** Replaces the world engine when `record` needs another home building, or another child. */
  private adoptHome(record: TownSave): boolean {
    const home = resolveHomeBuildingId(this.options.pack, this.options.progress, record);
    const gender = houseGender(record);
    if (home === this.inner.homeBuildingId && gender === this.innerGender) return false;
    const old = this.inner;
    const stopOld = this.stopInner;
    this.innerGender = gender;
    this.inner = this.world(home, gender, record);
    this.stopInner = this.follow(this.inner);
    stopOld();
    old.dispose();
    if (!this.disposed) this.emitter.emit(this.inner.state);
    return true;
  }

  private adopt(record: TownSave): void {
    if (!this.adoptHome(record)) this.inner.loadSave(record);
  }

  // A change of feature flags alone never reloads the world engine.
  private applyChange(change: ExternalChange): void {
    const current = this.exportSave();
    const next = withChange(current, change);
    this.featureFlags = featureFlagsOf(next, this.playsHouse);
    const worldChanged =
      !jsonEqual(
        characterAppearanceToJson(next.appearance),
        characterAppearanceToJson(current.appearance),
      ) ||
      next.currentBuildingId !== current.currentBuildingId ||
      next.currentRoomId !== current.currentRoomId ||
      !jsonEqual(engineFlagsOf(next, this.playsHouse), engineFlagsOf(current, this.playsHouse));
    if (worldChanged) this.adopt(next);
  }

  /**
   * The world engine walks every day since the saved one, so a day centuries back never finishes.
   * A word that is due stays due, so a day more than `MAX_DAYS_BACK` back ends in the same state.
   */
  private withinReach(saved: TownSave): TownSave {
    const calendar = new TownCalendar();
    const today = calendar.dayKey(this.options.clock.nowMs());
    if (TownCalendar.daysBetween(saved.lastRealDayUtc, today) <= MAX_DAYS_BACK) return saved;
    return { ...saved, lastRealDayUtc: TownCalendar.addDays(today, -MAX_DAYS_BACK) };
  }

  private readSaved(): TownSave | null {
    const raw = this.read(TOWN_SAVE_KEY);
    this.lastRawSave = raw;
    this.lastRawReadable = false;
    if (raw === null || raw === '') return null;
    const parsed = openableTownSave(raw);
    this.lastRawReadable = parsed !== null;
    if (parsed === null) {
      void this.enqueue(async () => {
        await this.keepUnreadable(raw);
      });
    }
    return parsed;
  }

  /** Queues a write of the record as it is when the write runs. */
  private persist(rethrow: boolean): Promise<void> {
    return this.enqueue(() => this.writeRaw(() => encode(this.exportSave()), rethrow));
  }

  // `onWritten` runs once the store took the write without throwing.
  private async writeRaw(
    valueOf: () => string,
    rethrow: boolean,
    onWritten?: () => void,
  ): Promise<void> {
    const encoded = valueOf();
    const unreadable = this.unreadableSaveToKeep();
    // A save that cannot be read is not written over before its copy is stored.
    if (unreadable !== null && !(await this.keepUnreadable(unreadable))) {
      this.setFailed(true);
      if (rethrow) throw new Error('the unreadable Town save could not be kept');
      return;
    }
    try {
      await this.options.townStore.write(TOWN_SAVE_KEY, encoded);
    } catch (error) {
      this.retryPending = true;
      this.setFailed(true);
      if (rethrow) throw error;
      return;
    }
    onWritten?.();
    const stuck = this.read(TOWN_SAVE_KEY) === encoded;
    if (stuck) {
      this.lastRawSave = encoded;
      this.lastRawReadable = openableTownSave(encoded) !== null;
    }
    this.retryPending = !stuck;
    this.setFailed(!stuck);
  }

  private enqueue(task: () => Promise<void>): Promise<void> {
    const next = this.pendingWrites === 0 ? task() : this.writeQueue.then(task);
    this.pendingWrites += 1;
    const done = next.finally(() => {
      this.pendingWrites -= 1;
    });
    this.writeQueue = done.catch(() => undefined);
    return done;
  }

  private read(key: string): string | null {
    try {
      return this.options.townStore.read(key);
    } catch {
      return null;
    }
  }

  private unreadableSaveToKeep(): string | null {
    const current = this.read(TOWN_SAVE_KEY);
    if (current === null || current === '') return null;
    if (current === this.lastRawSave && this.lastRawReadable) return null;
    if (openableTownSave(current) !== null) return null;
    const kept = this.read(TOWN_UNREADABLE_SAVE_KEY);
    return kept === null || kept === '' ? current : null;
  }

  /** False when there was a copy to make and the store does not hold it. */
  private async keepUnreadable(raw: string): Promise<boolean> {
    const kept = this.read(TOWN_UNREADABLE_SAVE_KEY);
    if (raw === '' || (kept !== null && kept !== '')) return true;
    try {
      await this.options.townStore.write(TOWN_UNREADABLE_SAVE_KEY, raw);
    } catch {
      return false;
    }
    // A full browser storage drops a write without failing it.
    return this.read(TOWN_UNREADABLE_SAVE_KEY) === raw;
  }

  private setFailed(failed: boolean): void {
    if (this.disposed || this.failed === failed) return;
    this.failed = failed;
    this.failures.emit(failed);
  }
}
