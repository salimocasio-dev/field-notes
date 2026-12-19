import type {
  Clock,
  KeyValueStore,
  ProgressStore,
  Rng,
  TownEngine,
  TownEvent,
  TownPack,
  TownSave,
  TownSnapshot,
} from '@coqui/contracts';
import type { LoadedFamilyHouseQuests } from '@coqui/content';
import type { FamilyHouseInput, FamilyHouseView } from '@coqui/world';
import { useCallback, useEffect, useMemo, useRef, useSyncExternalStore } from 'react';
import { supportsNativeFamilyHouse, wasFamilyHouseSpeechAccepted } from './engine-bridge.ts';
import {
  FamilyHouseQuestRunner,
  type FamilyHouseLine,
  type FamilyHouseRunnerDeps,
  type FamilyHouseTargets,
} from './family-house-runner.ts';

export interface UseFamilyHouseInput {
  readonly engine: TownEngine;
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly store: KeyValueStore;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly quests: LoadedFamilyHouseQuests | undefined;
  readonly snapshot: TownSnapshot;
  /** Ticks when the mic check changed what the house may ask for. */
  readonly speechRevision: number;
}

/** The Family House as the room screen uses it, whoever plays it. */
export interface FamilyHouseHost {
  readonly view: FamilyHouseView | null;
  /** Ticks when the house changed without the engine saying so (the save must be read again). */
  readonly revision: number;
  /** The view as it is this moment, for code that runs between renders. */
  readonly readView: () => FamilyHouseView | null;
  readonly dispatch: (cue: object, input: FamilyHouseInput) => boolean;
  readonly setSpeech: (available: boolean) => void;
  readonly sleep: (cue: object) => TownEvent | null;
  /**
   * Walks the learner to a room of the house picked on the house map, door by door, and answers
   * whether they got there. Null when the engine plays the house itself (it guards its own doors).
   */
  readonly walkTo: ((roomId: string) => boolean) | null;
  /**
   * Whether the door that just did not open is the story's own and only waits for a line to end
   * (so nothing is shut, and there is nothing to tell the learner). Always false when the engine
   * plays the house itself.
   */
  readonly doorHeldByStory: () => boolean;
  /** What the unified quests accept now; null when the engine plays the house itself. */
  readonly targets: FamilyHouseTargets | null;
  /** The house's saved fields as they stand now; null when the engine plays the house itself. */
  readonly script: () => Readonly<Record<string, unknown>> | null;
  /** The words of the line that is playing; null when the engine plays the house itself. */
  readonly playingLine: FamilyHouseLine | null;
  readonly waitMilliseconds: number | null;
  /** Whether a spoken answer just handled was taken. */
  readonly speechAccepted: (pack: TownPack, step: FamilyHouseView['step'], before: TownSave, after: TownSave) => boolean;
}

function waitOf(view: FamilyHouseView | null): number | null {
  const wait = (view as { readonly waitMilliseconds?: unknown } | null)?.waitMilliseconds;
  return typeof wait === 'number' ? wait : null;
}

/**
 * Runs the Family House for the room screen. TRANSITIONAL: while the app's engine plays the house
 * itself (`engine.familyHouse` is not null) the engine's own house is used; in every other case
 * `FamilyHouseQuestRunner` plays it on the unified Quest Factory. See
 * `coqui/requests/1863-next-feature-town-needs-next-app-feature-hosted-family-house.md`.
 */
export function useFamilyHouseRunner(input: UseFamilyHouseInput): FamilyHouseHost {
  const { engine, pack, progress, store, clock, rng, quests, snapshot, speechRevision } = input;
  const nativeEngine =
    supportsNativeFamilyHouse(engine) && engine.familyHouse !== null ? engine : null;
  const runner = useMemo(() => new FamilyHouseQuestRunner(), []);
  const revisionRef = useRef(0);
  const revision = useSyncExternalStore(
    useCallback(
      (cb: () => void) =>
        runner.subscribe(() => {
          revisionRef.current += 1;
          cb();
        }),
      [runner],
    ),
    () => revisionRef.current,
  );
  const deps = useMemo<FamilyHouseRunnerDeps>(
    () => ({ engine, pack, progress, store, clock, rng, quests }),
    [engine, pack, progress, store, clock, rng, quests],
  );

  const view = useMemo<FamilyHouseView | null>(() => {
    if (speechRevision < 0 || revision < 0) return null;
    return nativeEngine !== null ? nativeEngine.familyHouse : runner.view(deps);
  }, [nativeEngine, runner, deps, revision, speechRevision, snapshot]);
  const targets = useMemo(
    () => (nativeEngine !== null || view === null ? null : runner.targets(deps)),
    [nativeEngine, runner, deps, view],
  );
  const playingLine = useMemo(
    () => (nativeEngine !== null || view === null ? null : runner.playingLine(deps)),
    [nativeEngine, runner, deps, view],
  );

  // A migrated save is written down and a quiet-mode switch applied after a save was read: neither
  // is something the learner tapped. The learner stays in the room they are in.
  const native = nativeEngine !== null;
  useEffect(() => {
    if (!native) runner.reconcile(deps);
  }, [native, runner, deps, snapshot.currentRoomId, snapshot.currentBuildingId, snapshot.quietMode]);

  const missingBeat = view?.missingBeat ?? null;
  const missingCue = view?.cue ?? null;
  useEffect(() => {
    if (native || missingBeat === null || missingCue === null) return;
    runner.advanceUnrecorded(deps, missingCue, missingBeat);
  }, [native, runner, deps, missingBeat, missingCue]);

  const readView = useCallback(
    (): FamilyHouseView | null =>
      nativeEngine !== null ? nativeEngine.familyHouse : runner.view(deps),
    [nativeEngine, runner, deps],
  );
  const dispatch = useCallback(
    (cue: object, houseInput: FamilyHouseInput): boolean =>
      nativeEngine !== null
        ? nativeEngine.dispatchFamilyHouse(cue, houseInput)
        : runner.apply(deps, cue, houseInput),
    [nativeEngine, runner, deps],
  );
  const setSpeech = useCallback(
    (available: boolean): void => {
      if (nativeEngine !== null) nativeEngine.setFamilyHouseSpeechAvailable(available);
      else runner.setSpeechAvailable(deps, available);
    },
    [nativeEngine, runner, deps],
  );
  const sleep = useCallback(
    (cue: object): TownEvent | null =>
      nativeEngine !== null ? nativeEngine.commitFamilyHouseSleep(cue) : runner.sleep(deps, cue),
    [nativeEngine, runner, deps],
  );
  const script = useCallback(
    () => (nativeEngine !== null ? null : runner.scriptState(deps)),
    [nativeEngine, runner, deps],
  );
  const walkTo = useMemo(
    () => (native ? null : (roomId: string): boolean => runner.walkTo(deps, roomId)),
    [native, runner, deps],
  );
  const doorHeldByStory = useCallback(
    (): boolean => !native && runner.doorHeldByStory,
    [native, runner],
  );
  const speechAccepted = useCallback(
    (p: TownPack, step: FamilyHouseView['step'], before: TownSave, after: TownSave): boolean =>
      nativeEngine !== null
        ? wasFamilyHouseSpeechAccepted(p, step, before, after)
        : runner.lastSpeechAccepted,
    [nativeEngine, runner],
  );

  const wait = waitOf(view);
  return useMemo(
    () => ({
      view,
      revision,
      readView,
      dispatch,
      setSpeech,
      sleep,
      walkTo,
      doorHeldByStory,
      targets,
      script,
      playingLine,
      waitMilliseconds: wait,
      speechAccepted,
    }),
    [
      view,
      revision,
      readView,
      dispatch,
      setSpeech,
      sleep,
      walkTo,
      doorHeldByStory,
      targets,
      script,
      playingLine,
      wait,
      speechAccepted,
    ],
  );
}
