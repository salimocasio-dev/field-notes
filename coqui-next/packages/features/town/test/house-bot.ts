import type { TownSave } from '@coqui/contracts';
import type { LoadedFamilyHouseQuests, LoadedTownPack } from '@coqui/content';
import type { DeclarativeFamilyHouseView, FamilyHouseInput } from '@coqui/world';
import {
  FamilyHouseQuestRunner,
  type FamilyHouseRunnerDeps,
} from '../src/family-house-runner.ts';
import { createTownTestEnv, loadTestFamilyHouseQuests, makeKidTownSave } from './fixtures.ts';

/** How a headless learner answers the choices of the story. */
export interface HouseChoices {
  readonly q6Yes: boolean;
  readonly q9Hungry: boolean;
  readonly q9Another: boolean;
  readonly q12Play: boolean;
}

export const YES_TO_ALL: HouseChoices = {
  q6Yes: true,
  q9Hungry: true,
  q9Another: true,
  q12Play: true,
};

/** The input a learner gives next, read from the story's own objective. Null means: wait. */
export function nextHouseInput(
  runner: FamilyHouseQuestRunner,
  deps: FamilyHouseRunnerDeps,
  view: DeclarativeFamilyHouseView,
  choices: HouseChoices,
): FamilyHouseInput | { readonly kind: 'sleep' } | { readonly kind: 'wait' } {
  if (view.playback !== null) {
    return { kind: 'played', lineKey: view.playback.lineKey, clipId: view.playback.clipId };
  }
  if (view.needsSleep) return { kind: 'sleep' };
  const objective = runner.objective(deps);
  if (objective === null) return { kind: 'wait' };
  const world = deps.quests?.world;
  if (world === undefined) throw new Error('no quests');
  if (view.choices.length > 0) {
    const yes =
      objective.stepId.startsWith('q6')
        ? choices.q6Yes
        : objective.stepId.startsWith('q9HungryChoice')
          ? choices.q9Hungry
          : objective.stepId.startsWith('q9AnotherGuineo')
            ? choices.q9Another
            : choices.q12Play;
    return { kind: 'choice', option: yes ? 'yes' : 'no' };
  }
  const entity = (id: string): FamilyHouseInput =>
    world.npcs.includes(id)
      ? { kind: 'npc', id }
      : world.doors.includes(id)
        ? { kind: 'door', id }
        : { kind: 'prop', id };
  if (objective.targetRoomId !== view.room) {
    if (view.doorTarget === null) return { kind: 'wait' };
    return { kind: 'door', id: view.doorTarget };
  }
  const { trigger } = objective;
  switch (trigger.kind) {
    case 'tap':
    case 'sleep':
      return entity(trigger.entityId);
    case 'tapAny': {
      const first = trigger.entityIds[0];
      return first === undefined ? { kind: 'wait' } : entity(first);
    }
    case 'talkTo':
    case 'giveProp':
      return { kind: 'npc', id: trigger.npcId };
    case 'useDoor':
      return { kind: 'door', id: trigger.doorId };
    case 'choice': {
      const option = trigger.options.find((entry) => entry.entityIds.length > 0);
      const id = option?.entityIds[0];
      return id === undefined ? { kind: 'wait' } : entity(id);
    }
    case 'useHeld':
      return { kind: 'useHeld' };
    case 'enterRoom':
      return view.doorTarget === null ? { kind: 'wait' } : { kind: 'door', id: view.doorTarget };
    default:
      return { kind: 'wait' };
  }
}

export interface SeedOptions {
  readonly pack: LoadedTownPack;
  /** Stop once the story stands at this step with no line playing. */
  readonly step: string;
  readonly choices?: HouseChoices;
  readonly seed?: number;
  /** Whether the device can listen while the story is played to the step (default: no). */
  readonly speech?: boolean;
  /** Fields of the story to set after it got there (a state the learner could have left it in). */
  readonly fields?: Readonly<Record<string, string | number | boolean>>;
}

const seeded = new Map<string, TownSave>();

/** Sets story fields inside the saved quest, so a resume finds them as the story left them. */
function withFields(save: TownSave, given: NonNullable<SeedOptions['fields']>): TownSave {
  // What is in the hand is the story's own business (the step already holds what it holds).
  const fields = Object.fromEntries(
    Object.entries(given).filter(([key]) => !/^held(ItemId|PropId|LiquidId|CanDrink)$/.test(key)),
  );
  const raw = save.worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return save;
  const flag = raw as Readonly<Record<string, unknown>>;
  const wrapper = JSON.parse(String(flag['questFactory'])) as { snapshot: string };
  const snapshot = JSON.parse(wrapper.snapshot) as { context: { fields: Record<string, unknown> } };
  snapshot.context.fields = { ...snapshot.context.fields, ...fields };
  wrapper.snapshot = JSON.stringify(snapshot);
  const script = flag['scriptState'] as Readonly<Record<string, unknown>>;
  return {
    ...save,
    worldFlags: {
      ...save.worldFlags,
      'quest.family_house': {
        ...flag,
        questFactory: JSON.stringify(wrapper),
        scriptState: { ...script, ...fields },
      },
    },
  };
}

/**
 * A kid's save with the Family House played headlessly to a step, written by the unified runner
 * exactly as the app would write it. Tests resume the story from here.
 */
export async function seedHouseSave(options: SeedOptions): Promise<TownSave> {
  const key = JSON.stringify([options.step, options.choices ?? null, options.seed ?? 1, options.speech ?? false]);
  let base = seeded.get(key);
  if (base === undefined) {
    base = await playHouseTo(options);
    seeded.set(key, base);
  }
  return options.fields === undefined ? base : withFields(base, options.fields);
}

async function playHouseTo(options: SeedOptions): Promise<TownSave> {
  const { pack } = options;
  const quests: LoadedFamilyHouseQuests = await loadTestFamilyHouseQuests(pack);
  const start = makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: 'family_house_front',
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
    },
  });
  const env = createTownTestEnv({ pack, initialSave: start });
  const runner = new FamilyHouseQuestRunner();
  const value = options.seed ?? 1;
  const deps: FamilyHouseRunnerDeps = {
    engine: env.townEngine,
    pack,
    progress: env.progressStore,
    store: env.townSpaceStore,
    clock: env.host.clock,
    rng: { next: () => value / 2 ** 31 },
    quests,
  };
  runner.setSpeechAvailable(deps, options.speech ?? false);
  const trail: string[] = [];
  for (let i = 0; i < 1500; i += 1) {
    const view = runner.view(deps);
    if (view === null) throw new Error('the house is not on');
    if (view.step === options.step && view.playback === null) {
      await flushPersist();
      return env.townEngine.exportSave();
    }
    const input = nextHouseInput(runner, deps, view, options.choices ?? YES_TO_ALL);
    trail.push(`${view.step}/${view.room} ${JSON.stringify(input)} choices=${view.choices.join()} canSpeak=${String(view.canSpeak)}`);
    if (input.kind === 'sleep') runner.sleep(deps, view.cue);
    else if (input.kind === 'wait') runner.apply(deps, view.cue, { kind: 'timeout' });
    else runner.apply(deps, view.cue, input);
  }
  throw new Error(`the house never reached ${options.step}:\n${trail.slice(-8).join('\n')}`);
}

async function flushPersist(): Promise<void> {
  for (let i = 0; i < 10; i += 1) await Promise.resolve();
}

/** The story fields among loose values (a field is text, a number or true/false). */
export function toFields(
  values: Readonly<Record<string, unknown>>,
): Readonly<Record<string, string | number | boolean>> {
  return Object.fromEntries(
    Object.entries(values).filter(
      (entry): entry is [string, string | number | boolean] =>
        typeof entry[1] === 'string' || typeof entry[1] === 'number' || typeof entry[1] === 'boolean',
    ),
  );
}
