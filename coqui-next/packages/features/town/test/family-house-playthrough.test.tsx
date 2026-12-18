import type * as TownScenes from '@coqui/town-scenes';
import {
  Mulberry32,
  parseTownSave,
  townSaveToJson,
  type Rng,
  type TownEngine,
  type WordDictionary,
} from '@coqui/contracts';
import { OfflineDictionary, type LoadedTownPack } from '@coqui/content';
import type { FakeTownStage } from '@coqui/testing';
import { getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import {
  FAMILY_HOUSE_GRAPH,
  FAMILY_HOUSE_ROOMS,
  FAMILY_HOUSE_STEPS,
  familyHouseBeat,
  HOUSE_DRAWS,
  initialFamilyHouseState,
  reduceFamilyHouse,
  type FamilyHouseContext,
  type FamilyHouseState,
  type FamilyHouseStep,
  type HouseDraw,
} from '@coqui/world';
import { act, fireEvent, screen, within, type RenderResult } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  extraFamilyHouseRoomTargets,
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  guideActorNpcId,
  resolveFamilyHouseTargetInput,
} from '../src/family-house-targets.ts';
import {
  resolveBeatLine,
  resolveNpcName,
  resolveNpcShortName,
} from '../src/labels.ts';
import { resolveRoomTargetRows } from '../src/room-target-rows.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createFamilyHouseOptions,
  readRepoText,
  createTownTestEnv,
  loadActiveSpanishTownPack,
  openRoomTargets,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { porchMode, type PorchMode } from './porch-scene-modes.ts';

vi.mock('@coqui/town-scenes', async (importOriginal) => {
  const original = await importOriginal<typeof TownScenes>();
  const modes = await import('./porch-scene-modes.ts');
  return {
    ...original,
    getTownScene: (roomId: string) => modes.applyPorchMode(original.getTownScene(roomId)),
  };
});

afterEach(() => {
  porchMode.value = 'floor';
});

/**
 * Plays the real Day-1 beginning quests (Q0 to Q15) the way a learner does: every input goes through
 * the rendered UI (fake stage taps, doorway walks, sheet rows, choice chips, mic, timers), never
 * through the engine. The driver only READS the saved house state to decide what a learner would do
 * next from the quest graph.
 */

type HouseEdge = (typeof FAMILY_HOUSE_GRAPH)[FamilyHouseStep]['edges'][number];
type HouseTrigger = HouseEdge['on'];
type Env = ReturnType<typeof createTownTestEnv>;
type ChoiceMode = 'chip' | 'target';

interface RunPlan {
  readonly name: string;
  readonly seed: number;
  /** How Q0 is answered: said into the mic, Quiet mode (no speaking), or (no mic offered) the turn times out. */
  readonly q0: 'mic' | 'quiet' | 'timeout';
  readonly q6: { readonly yes: boolean; readonly mode: ChoiceMode };
  readonly q9Hungry: { readonly yes: boolean; readonly mode: ChoiceMode };
  readonly q9Another: { readonly yes: boolean; readonly mode: ChoiceMode };
  readonly q12Play: { readonly yes: boolean; readonly mode: ChoiceMode };
  /** Draw the ball game must land on; the seed is searched so the rng gives it. */
  readonly draw: HouseDraw;
  /** `wrapped` = the app-like wrapper (LocalFamilyHouseRunner); `native` = the engine with Family House built in. */
  readonly engine: 'wrapped' | 'native';
  /** How the front porch is authored in town-scenes for this run. */
  readonly porch: PorchMode;
  /** Native engine only: `app-default` leaves `speechAvailable` out of the house options, as the app does. */
  readonly speech?: 'on' | 'app-default';
  /** Checkpoints: unmount and resume at the first sight of each step. `fresh` also rebuilds the engine from the saved JSON. */
  readonly checkpoints: Readonly<Partial<Record<FamilyHouseStep, 'same' | 'fresh'>>>;
}

interface HouseNow {
  readonly step: FamilyHouseStep;
  readonly phase: string;
  readonly beats: readonly string[];
  readonly held: string | null;
  readonly fields: Readonly<Record<string, unknown>>;
  readonly room: string | null;
}

interface RunResult {
  readonly visited: ReadonlySet<FamilyHouseStep>;
  readonly inputs: number;
}

let cachedDictionary: OfflineDictionary | null = null;

/** The shipped offline Spanish dictionary, so a word tap is checked against the real meanings. */
async function realDictionary(): Promise<OfflineDictionary> {
  if (cachedDictionary === null) {
    cachedDictionary = OfflineDictionary.load(readRepoText);
    await cachedDictionary.warm();
  }
  return cachedDictionary;
}

const STEP_CAP = 12;
const BEAT_CAP = 40;
const TOTAL_CAP = 700;
const STAGE_POINT = { x: 0.5, y: 0.5 } as const;

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function seedForDraw(draw: HouseDraw): number {
  const wanted = HOUSE_DRAWS.indexOf(draw);
  for (let seed = 1; seed < 500; seed += 1) {
    const value = new Mulberry32(seed).next();
    if (Math.floor(Math.max(0, Math.min(0.999999, value)) * HOUSE_DRAWS.length) === wanted) {
      return seed;
    }
  }
  throw new Error(`no rng seed gives the ${draw} draw`);
}

/** An rng that always answers so the house ball draw is `draw` (and the balls are not swapped). */
function constantRng(draw: HouseDraw): Rng {
  const value = (HOUSE_DRAWS.indexOf(draw) + 0.75) / HOUSE_DRAWS.length;
  return { next: () => value };
}

function normalizeCaption(text: string): string {
  return text.replace(/[^\p{L}\p{N}]+/gu, ' ').trim().toLowerCase();
}

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

/** Polls (UI flush plus a real macrotask) until `done()`, at most `UNTIL_TRIES` times. */
const UNTIL_TRIES = 400;
async function until(done: () => boolean): Promise<void> {
  for (let i = 0; i < UNTIL_TRIES && !done(); i += 1) {
    await flush();
    await new Promise<void>((resolve) => {
      setImmediate(resolve);
    });
  }
}

async function advance(ms: number): Promise<void> {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms);
  });
  await flush();
}

class Session {
  readonly seenCaptions = new Set<string>();
  view: RenderResult | null = null;
  env: Env;
  wrapped: TownEngine;
  playCursor = 0;
  inputs = 0;
  lastInput = 'none';
  readonly stageMisses: string[] = [];
  readonly offstage = new Set<string>();
  resumes = 0;
  floorTaps = 0;
  boundTaps = 0;
  quietTaps = 0;
  glowChecks = 0;
  /** People seen marked with a guide, over the whole run. */
  personGuides = 0;
  boundItemTaps = 0;
  /** Steps where a person or door was used although a prop was also correct (nothing glows then but props). */
  readonly mixedSteps = new Set<string>();
  micTurns = 0;

  constructor(
    readonly pack: LoadedTownPack,
    readonly plan: RunPlan,
    readonly dictionary: WordDictionary,
    seenCaptions: Set<string>,
  ) {
    this.seenCaptions = seenCaptions;
    ({ env: this.env, wrapped: this.wrapped } = this.build(null));
  }

  build(save: ReturnType<typeof parseTownSave> | null): { env: Env; wrapped: TownEngine } {
    const native = this.plan.engine === 'native';
    const env = createTownTestEnv({
      pack: this.pack,
      dictionary: this.dictionary,
      ...(save !== null ? { initialSave: save } : {}),
      // Native: Family House is built into the world engine and its ball draw comes from the
      // engine's own rng, which the run pins.
      ...(native
        ? {
            withFamilyHouse: true,
            worldRng: constantRng(this.plan.draw),
            houseSpeechAvailable: this.plan.speech !== 'app-default',
          }
        : {}),
    });
    // The room asks the device whether it can listen. The `app-default` run is a device that
    // cannot, so the house keeps its no-microphone path (no mic offered, Q0 passes by waiting).
    if (this.plan.speech === 'app-default') env.host.speechListener.isAvailable = false;
    // Audio never finishes by itself: the driver ends each line, so every caption is observable.
    env.host.clipPlayer.outcomes.shift = () => 'pending';
    const wrapped: TownEngine = native
      ? env.townEngine
      : new WrappedAppTownEngine(env.townEngine, save ?? undefined);
    return { env, wrapped };
  }

  mount(): void {
    this.view = renderWithCoqui(
      { ...this.env.services, rng: new Mulberry32(this.plan.seed), townEngine: this.wrapped },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    this.playCursor = 0;
  }

  unmount(): void {
    this.view?.unmount();
    this.view = null;
  }

  /** Unmounts, optionally rebuilds the whole engine from the saved JSON, and mounts again. */
  async resume(mode: 'same' | 'fresh'): Promise<void> {
    this.unmount();
    this.resumes += 1;
    if (mode === 'fresh') {
      const save = parseTownSave(JSON.parse(JSON.stringify(townSaveToJson(this.wrapped.exportSave()))));
      ({ env: this.env, wrapped: this.wrapped } = this.build(save));
    }
    this.mount();
    await flush();
  }

  readHouse(): HouseNow {
    const flag = this.wrapped.exportSave().worldFlags['quest.family_house'];
    const script = isRecord(flag) && isRecord(flag['scriptState']) ? flag['scriptState'] : {};
    const rawStep = script['step'];
    const step = FAMILY_HOUSE_STEPS.find((candidate) => candidate === rawStep) ?? 'q0SayMami';
    const rawBeats = script['headlessBeats'];
    return {
      step,
      phase: typeof script['headlessPhase'] === 'string' ? script['headlessPhase'] : 'task',
      beats: Array.isArray(rawBeats)
        ? rawBeats.filter((beat): beat is string => typeof beat === 'string')
        : [],
      held: typeof script['heldItemId'] === 'string' ? script['heldItemId'] : null,
      fields: script,
      room: this.wrapped.state.currentRoomId,
    };
  }

  stage(): FakeTownStage {
    const created = [...this.env.host.townStageFactory.creations]
      .reverse()
      .find((entry) => !entry.stage.disposed);
    if (created === undefined) throw new Error('no live stage');
    return created.stage;
  }

  context(): FamilyHouseContext {
    const options = createFamilyHouseOptions(this.pack);
    if (options === undefined || this.pack.houseTurns === null) throw new Error('no house turns');
    return {
      pack: this.pack,
      houseTurns: options.houseTurns,
      availableRecordings: options.availableRecordings,
      scriptedPropIds: options.scriptedPropIds,
      gender: this.wrapped.state.appearance.sex === 'female' ? 'girl' : 'boy',
      speechEnabled: true,
      canSpeak: () => false,
      mouthAttempts: () => 0,
    };
  }

  describeState(h: HouseNow): string {
    return `step=${h.step} phase=${h.phase} room=${h.room ?? 'null'} beats=[${h.beats.join(',')}] held=${h.held ?? 'none'} lastInput=${this.lastInput}`;
  }
}

function edgeAllowed(h: HouseNow, edge: HouseEdge): boolean {
  if (h.phase !== (edge.from ?? 'task')) return false;
  if (edge.requireHeld !== undefined && edge.requireHeld !== h.held) return false;
  if (edge.draws !== undefined && !edge.draws.some((draw) => draw === h.fields['q12Draw'])) {
    return false;
  }
  return Object.entries(edge.when ?? {}).every(([key, value]) => h.fields[key] === value);
}

function progresses(edge: HouseEdge): boolean {
  return edge.next !== undefined || edge.phase !== undefined || edge.held !== undefined;
}

/** Finds the stage item id (as the snapshot really holds it) that taps to this house prop. */
function stageItemForProp(
  s: Session,
  room: string,
  propId: string,
): { readonly id: string; readonly position: boolean } | null {
  const stage = s.stage();
  const areas = s.pack.rooms[room]?.touchAreas ?? [];
  for (const item of stage.snapshot.items) {
    if (item.state === 'hidden') continue;
    const area = areas.find((candidate) => candidate.id === item.id);
    const input = resolveFamilyHouseTargetInput(room, item.id, area?.itemId ?? null);
    if (input.kind === 'prop' && input.id === propId) {
      return { id: item.id, position: item.position !== null };
    }
  }
  return null;
}

function tapSheetRow(name: string): boolean {
  const dialog = openRoomTargets();
  const rows = within(dialog).queryAllByRole('button', { name });
  const row = rows[0];
  if (row === undefined) {
    fireEvent.click(within(dialog).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    return false;
  }
  fireEvent.click(row);
  return true;
}

function sheetNamesForProp(s: Session, room: string, propId: string): string[] {
  const flags = s.wrapped.exportSave().worldFlags;
  // The rows as the list names them: no two alike, and a thing known by a describing word is
  // named with what it is ("mata grande").
  const rows = resolveRoomTargetRows(
    s.pack,
    s.pack.rooms[room],
    extraFamilyHouseRoomTargets(room, { step: s.readHouse().step } as never, flags),
  );
  const names: string[] = [];
  for (const row of rows) {
    const input = resolveFamilyHouseTargetInput(room, row.id, row.itemId);
    if (input.kind !== 'prop' || input.id !== propId) continue;
    names.push(TOWN_WORDING.tapObjectSemantic(row.label));
  }
  return names;
}

const ALL_HOUSE_PROP_IDS: readonly string[] = [
  ...new Set(
    Object.values(FAMILY_HOUSE_GRAPH).flatMap((node) =>
      [...node.edges.map((edge) => edge.on), ...(node.wrong ?? []).map((entry) => entry.on)].flatMap(
        (trigger) => (trigger.kind === 'prop' ? trigger.ids : []),
      ),
    ),
  ),
];

/**
 * The props the house would really ACCEPT right now (an independent oracle: the reducer itself):
 * a prop input that moves the quest on (the step, phase or held item changes, or something is
 * learned). A wrong prop only gets a hint beat, so it is not in this set.
 */
function correctPropIds(s: Session, h: HouseNow): ReadonlySet<string> {
  const room = Object.values(FAMILY_HOUSE_ROOMS).find((candidate) => candidate === h.room);
  const phase = (['task', 'intro', 'turn', 'resolve', 'settle', 'sleep'] as const).find(
    (candidate) => candidate === h.phase,
  );
  if (room === undefined || phase === undefined) return new Set();
  const base = initialFamilyHouseState(room);
  const state: FamilyHouseState = {
    ...base,
    step: h.step,
    room,
    phase,
    beats: [],
    heldItemId: h.held,
    fields: { ...base.fields, ...h.fields },
  };
  const draw = HOUSE_DRAWS.find((candidate) => candidate === h.fields['q12Draw']) ?? 'GP';
  const context = s.context();
  const correct = new Set<string>();
  for (const id of ALL_HOUSE_PROP_IDS) {
    const result = reduceFamilyHouse(context, state, { kind: 'prop', id }, { draw, ballsSwapped: false });
    if (result === null) continue;
    const moved =
      result.state.step !== state.step ||
      result.state.phase !== state.phase ||
      result.state.heldItemId !== state.heldItemId ||
      result.met.length > 0 ||
      result.check !== null;
    if (moved) correct.add(id);
  }
  return correct;
}

const ALL_HOUSE_NPC_IDS: readonly string[] = [
  ...new Set(
    Object.values(FAMILY_HOUSE_GRAPH).flatMap((node) =>
      [...node.edges.map((edge) => edge.on), ...(node.wrong ?? []).map((entry) => entry.on)].flatMap(
        (trigger) => (trigger.kind === 'npc' ? trigger.ids : []),
      ),
    ),
  ),
];

/** The people the house would really ACCEPT a tap on right now: the same oracle, for people. */
function correctNpcIds(s: Session, h: HouseNow): ReadonlySet<string> {
  const room = Object.values(FAMILY_HOUSE_ROOMS).find((candidate) => candidate === h.room);
  const phase = (['task', 'intro', 'turn', 'resolve', 'settle', 'sleep'] as const).find(
    (candidate) => candidate === h.phase,
  );
  if (room === undefined || phase === undefined) return new Set();
  const base = initialFamilyHouseState(room);
  const state: FamilyHouseState = {
    ...base,
    step: h.step,
    room,
    phase,
    beats: [],
    heldItemId: h.held,
    fields: { ...base.fields, ...h.fields },
  };
  const draw = HOUSE_DRAWS.find((candidate) => candidate === h.fields['q12Draw']) ?? 'GP';
  const context = s.context();
  const correct = new Set<string>();
  for (const id of ALL_HOUSE_NPC_IDS) {
    const result = reduceFamilyHouse(context, state, { kind: 'npc', id }, { draw, ballsSwapped: false });
    if (result === null) continue;
    const moved =
      result.state.step !== state.step ||
      result.state.phase !== state.phase ||
      result.state.heldItemId !== state.heldItemId ||
      result.met.length > 0 ||
      result.check !== null;
    if (moved) correct.add(id);
  }
  return correct;
}

/**
 * The people marked with a guide (`guide:actor:<npcId>`, issue #1854): exactly the people on stage
 * whom the house would accept a tap on right now. Each guide has no position (the stage makes no
 * box for it), comes after every thing of the room (the one guide the stage draws lands on the
 * person), and is never a row of the list of what is in the room. Returns the people marked.
 */
function checkPersonGuides(s: Session, h: HouseNow): readonly string[] {
  const stage = s.stage();
  const correct = correctNpcIds(s, h);
  const onStage = new Set(
    stage.snapshot.actors.filter((actor) => actor.kind === 'npc').map((actor) => actor.id),
  );
  const guides = stage.snapshot.items.filter((item) => guideActorNpcId(item.id) !== null);
  const marked = guides.map((item) => guideActorNpcId(item.id) ?? '');
  const expected = [...correct].filter((id) => onStage.has(id));
  expect([...marked].sort(), `${h.step}: people marked with a guide`).toEqual([...expected].sort());
  for (const guide of guides) {
    expect(guide.position, `${h.step}: ${guide.id} has no place of its own`).toBeNull();
    expect(guide.state, `${h.step}: ${guide.id}`).toBe('highlighted');
  }
  const firstGuideAt = stage.snapshot.items.findIndex((item) => guideActorNpcId(item.id) !== null);
  if (firstGuideAt >= 0) {
    expect(
      stage.snapshot.items.slice(firstGuideAt).every((item) => guideActorNpcId(item.id) !== null),
      `${h.step}: guides come after every thing of the room`,
    ).toBe(true);
  }
  s.personGuides += marked.length;
  return marked;
}

/**
 * The stage draws ONE guide beacon, at the LAST highlighted item (`reconcileItemsState`), so every
 * highlighted thing must be a correct target right now. When the right input is a door or
 * Drink/Eat there is no correct prop, so no thing may be highlighted. A person who is the right
 * input is marked by a guide item of their own, checked by `checkPersonGuides`.
 */
function checkGlow(s: Session, h: HouseNow, chosen: HouseTrigger | null): void {
  const room = h.room;
  if (room === null) return;
  const stage = s.stage();
  const correct = correctPropIds(s, h);
  checkPersonGuides(s, h);
  const glowing = stage.snapshot.items.filter(
    (item) => item.state === 'highlighted' && guideActorNpcId(item.id) === null,
  );
  for (const item of glowing) {
    const area = (s.pack.rooms[room]?.touchAreas ?? []).find((candidate) => candidate.id === item.id);
    const input = resolveFamilyHouseTargetInput(room, item.id, area?.itemId ?? null);
    expect(
      input.kind === 'prop' && correct.has(input.id),
      `${h.step}: ${item.id} glows but is not a correct target (correct: ${[...correct].join(', ') || 'none'})`,
    ).toBe(true);
  }
  const beacon = glowing.at(-1);
  if (correct.size === 0) {
    expect(glowing.map((item) => item.id), `${h.step}: nothing may glow without a correct prop`).toEqual([]);
  } else {
    expect(beacon, `${h.step}: a correct prop must glow (${[...correct].join(', ')})`).toBeDefined();
  }
  if (chosen?.kind === 'prop') {
    const target = chosen.ids
      .map((propId) => stageItemForProp(s, room, propId))
      .find((candidate) => candidate !== null);
    if (target !== undefined) {
      expect(glowing.map((item) => item.id), `${h.step}: ${target.id} must glow`).toContain(target.id);
      s.glowChecks += 1;
    }
  } else if (chosen !== null && correct.size > 0) {
    s.mixedSteps.add(`${h.step}:${chosen.kind}`);
  }
}

async function deliver(s: Session, h: HouseNow, trigger: HouseTrigger): Promise<void> {
  s.inputs += 1;
  const useSheet = s.inputs % 5 === 0;
  const room = h.room;
  if (room === null) throw new Error('no room');
  const stage = s.stage();
  switch (trigger.kind) {
    case 'door': {
      const doorId = trigger.ids.find((id) => stage.snapshot.doorways.some((d) => d.id === id));
      if (doorId === undefined) throw new Error(`no doorway ${trigger.ids.join('|')} in ${room}`);
      s.lastInput = `door ${doorId}`;
      stage.emitTap({ kind: 'doorway', id: doorId }, STAGE_POINT);
      return;
    }
    case 'npc': {
      const npcId = trigger.ids.find((id) => stage.snapshot.actors.some((a) => a.id === id));
      if (npcId === undefined) throw new Error(`npc ${trigger.ids.join('|')} not in ${room} actors`);
      s.lastInput = `npc ${npcId}`;
      if (useSheet) {
        const name = TOWN_WORDING.tapNpcSemantic(resolveNpcName(s.pack, npcId) ?? npcId);
        if (tapSheetRow(name)) return;
      }
      stage.emitTap({ kind: 'actor', id: npcId }, STAGE_POINT);
      return;
    }
    case 'prop': {
      for (const propId of trigger.ids) {
        const names = sheetNamesForProp(s, room, propId);
        if (useSheet && names[0] !== undefined) {
          s.lastInput = `sheet ${names[0]} (${propId})`;
          if (tapSheetRow(names[0])) return;
        }
        const found = stageItemForProp(s, room, propId);
        if (found === null) continue;
        const scene = getTownScene(room);
        const anchor = scene?.props.find((prop) => (prop.touchAreaId ?? prop.id) === found.id);
        if (scene !== null && anchor !== undefined && !anchor.interactive && s.boundTaps % 2 === 0) {
          // The anchor prop is not interactive yet, so the stage reports a floor tap on its footprint.
          const point = worldPointToLayout(scene.floorSpace, anchor.position);
          s.lastInput = `floor ${found.id} (${propId})`;
          s.floorTaps += 1;
          s.boundTaps += 1;
          const before = JSON.stringify(s.readHouse());
          stage.emitTap({ kind: 'point', point }, point);
          await flush();
          expect(JSON.stringify(s.readHouse()), `floor tap on ${found.id} acts, not walks`).not.toBe(before);
          return;
        }
        if (anchor !== undefined && !anchor.interactive) s.boundTaps += 1;
        if (
          anchor?.interactive === true &&
          FAMILY_HOUSE_FRONT_PORCH_BINDINGS.some((binding) => binding.sceneAnchorPropId === anchor.id)
        ) {
          s.boundItemTaps += 1;
        }
        s.lastInput = `item ${found.id} (${propId})`;
        stage.emitTap({ kind: 'item', id: found.id }, STAGE_POINT);
        return;
      }
      // The stage has no item for it: a learner would use the accessible target list.
      for (const propId of trigger.ids) {
        for (const name of sheetNamesForProp(s, room, propId)) {
          s.stageMisses.push(`${h.step}:${propId}`);
          s.lastInput = `sheet-fallback ${name} (${propId})`;
          if (tapSheetRow(name)) return;
        }
      }
      throw new Error(`no stage item or accessible target for prop ${trigger.ids.join('|')}`);
    }
    default:
      throw new Error(`cannot deliver ${trigger.kind}`);
  }
}

async function tapWordMeaning(caption: HTMLElement): Promise<boolean> {
  const words = Array.from(caption.querySelectorAll<HTMLButtonElement>('button[data-word]'));
  const word =
    words.find((candidate) => candidate.textContent.replace(/[^\p{L}]/gu, '').length >= 4) ??
    words[0];
  if (word === undefined) return false;
  fireEvent.click(word);
  await flush();
  const status = caption.querySelector('[role="status"]');
  const parts = status === null ? [] : Array.from(status.querySelectorAll('span'));
  const meaning = parts.at(1)?.textContent.trim() ?? '';
  expect(meaning, `meaning popover for "${word.textContent}"`).not.toBe('');
  expect(document.querySelector('[data-noche-popover]')).not.toBeNull();
  fireEvent.click(word);
  await flush();
  return true;
}

async function playBeat(s: Session, h: HouseNow, beat: string, failures: string[]): Promise<void> {
  const playback = familyHouseBeat(s.context(), beat);
  if (playback === null) {
    failures.push(`${h.step}: beat ${beat} has no recorded clip, the beat cannot play`);
    throw new Error(`missing recording for beat ${beat} at ${s.describeState(h)}`);
  }
  const calls = s.env.host.clipPlayer.calls;
  const findPlay = () =>
    calls
      .slice(s.playCursor)
      .find((call) => 'clipId' in call && call.clipId === playback.clipId && 'finish' in call);
  const expectedLine = resolveBeatLine(s.pack, playback.lineKey, s.wrapped.state.appearance.sex);
  expect(expectedLine, `Spanish text for beat ${beat}`).not.toBeNull();
  const shownNow = (): string =>
    screen.queryByTestId('town-caption-card')?.querySelector('.town-caption-card__words')?.textContent ?? '';
  // The saved house state moves on the instant a tap lands, but the audio request and the caption
  // follow on the next renders. Wait for them (never a fixed number of ticks) so a slow machine
  // cannot read the previous beat's caption.
  await until(
    () => findPlay() !== undefined && normalizeCaption(shownNow()) === normalizeCaption(expectedLine ?? ''),
  );
  const play = findPlay();
  expect(play, `audio requested for ${playback.clipId} (${beat}) at ${s.describeState(h)}`).toBeDefined();
  s.playCursor = calls.length;

  const caption = screen.getByTestId('town-caption-card');
  const shown = shownNow();
  expect(shown.trim(), `caption shown for ${beat}`).not.toBe('');
  expect(normalizeCaption(shown), `caption for ${beat} at ${s.describeState(h)}`).toBe(
    normalizeCaption(expectedLine ?? ''),
  );

  const speakerName = resolveNpcShortName(s.pack, playback.speakerId);
  expect(caption.querySelector('.town-caption-speaker')?.textContent).toBe(speakerName ?? '__none__');
  const stage = s.stage();
  if (!stage.snapshot.actors.some((actor) => actor.id === playback.speakerId)) {
    s.offstage.add(`${h.step} ${beat} ${playback.speakerId} in ${h.room ?? 'null'}`);
  }

  if (!s.seenCaptions.has(normalizeCaption(shown))) {
    s.seenCaptions.add(normalizeCaption(shown));
    expect(await tapWordMeaning(caption), `a tappable word in "${shown}"`).toBe(true);
  }

  await act(async () => {
    if (play !== undefined && 'finish' in play) play.finish(true);
    for (let i = 0; i < 10; i += 1) await Promise.resolve();
  });
}

async function answerTurn(s: Session, h: HouseNow): Promise<void> {
  const node = FAMILY_HOUSE_GRAPH[h.step];
  const kind = node.turn?.kind;
  if (kind === 'elige' || kind === 'choice') {
    const plan = s.plan;
    const choice =
      h.step === 'q6JuiceOffer'
        ? plan.q6
        : h.step === 'q9HungryChoice'
          ? plan.q9Hungry
          : h.step === 'q9AnotherGuineo'
            ? plan.q9Another
            : plan.q12Play;
    if (choice.mode === 'target') {
      const edge = node.edges.find(
        (candidate) => candidate.from === 'turn' && candidate.on.kind !== 'choice' && edgeAllowed(h, candidate),
      );
      if (edge !== undefined && choice.yes) {
        checkGlow(s, h, edge.on);
        await deliver(s, h, edge.on);
        return;
      }
    }
    const label = choice.yes ? TOWN_WORDING.choiceNodSemantic : TOWN_WORDING.choiceDeclineSemantic;
    s.lastInput = `choice ${label}`;
    s.inputs += 1;
    const chips = screen.getByTestId('town-house-choices');
    fireEvent.click(within(chips).getByRole('button', { name: label }));
    return;
  }
  if (h.step === 'q0SayMami' && s.plan.q0 === 'mic') {
    s.lastInput = 'mic mami';
    s.inputs += 1;
    s.micTurns += 1;
    s.env.host.speechListener.outcomes.push({
      alternatives: ['mami'],
      error: null,
      msToSound: 120,
      confidence: 0.98,
    });
    const wrap = screen.getByTestId('town-mic-wrap');
    fireEvent.click(within(wrap).getByRole('button', { name: /Microphone/i }));
    return;
  }
  if (h.step === 'q0SayMami' && s.plan.q0 === 'timeout') {
    expect(screen.queryByTestId('town-mic-wrap'), 'no mic is offered on a device that cannot listen').toBeNull();
  }
  if (h.step === 'q0SayMami' && s.plan.q0 === 'quiet' && screen.queryByTestId('town-mic-wrap') !== null) {
    s.lastInput = 'quiet mode';
    s.inputs += 1;
    s.quietTaps += 1;
    const wrap = screen.getByTestId('town-mic-wrap');
    fireEvent.click(within(wrap).getByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }));
    return;
  }
  s.lastInput = 'wait (turn timeout)';
  await advance(12_500);
}

async function doTask(s: Session, h: HouseNow): Promise<void> {
  const node = FAMILY_HOUSE_GRAPH[h.step];
  const stage = s.stage();
  if (h.room !== node.room) {
    const doorway = stage.snapshot.doorways.find((door) => door.highlighted);
    expect(doorway, `highlighted doorway toward ${node.room} from ${h.room ?? 'null'}`).toBeDefined();
    checkGlow(s, h, { kind: 'door', ids: [doorway?.id ?? ''] });
    await deliver(s, h, { kind: 'door', ids: [doorway?.id ?? ''] });
    return;
  }
  const usable = node.edges.filter(
    (edge) =>
      edgeAllowed(h, edge) &&
      (edge.on.kind === 'prop' ||
        edge.on.kind === 'npc' ||
        edge.on.kind === 'door' ||
        edge.on.kind === 'useHeld'),
  );
  const edge =
    usable.find((candidate) => candidate.on.kind === 'prop' && progresses(candidate)) ??
    usable.find(progresses) ??
    usable[0];
  checkGlow(s, h, edge === undefined || edge.on.kind === 'useHeld' ? null : edge.on);
  if (edge === undefined) {
    if (node.help !== undefined) {
      s.lastInput = 'wait (help timeout)';
      await advance(12_500);
      return;
    }
    throw new Error(`no learner input available at ${s.describeState(h)}`);
  }
  if (edge.on.kind === 'useHeld') {
    const label =
      h.fields['heldLiquidId'] != null ? TOWN_WORDING.drinkActionSemantic : TOWN_WORDING.eatActionSemantic;
    s.lastInput = `use held (${label})`;
    s.inputs += 1;
    fireEvent.click(screen.getByRole('button', { name: label }));
    return;
  }
  await deliver(s, h, edge.on);
}

async function playRun(
  s: Session,
  failures: string[],
  firstSight: (h: HouseNow, s: Session) => void,
): Promise<RunResult> {
  const visited = new Set<FamilyHouseStep>();
  const perStep = new Map<string, number>();
  const checkpointDone = new Set<string>();
  s.mount();
  await flush();
  let total = 0;
  for (;;) {
    await flush();
    const h = s.readHouse();
    if (!visited.has(h.step)) {
      visited.add(h.step);
      firstSight(h, s);
    }
    const cp = s.plan.checkpoints[h.step];
    if (cp !== undefined && !checkpointDone.has(h.step) && h.beats.length === 0) {
      checkpointDone.add(h.step);
      const before = s.readHouse();
      await s.resume(cp);
      const after = s.readHouse();
      expect(after.step, `resume (${cp}) keeps the step`).toBe(before.step);
      expect(after.room, `resume (${cp}) keeps the room`).toBe(before.room);
      expect(after.phase, `resume (${cp}) keeps the phase`).toBe(before.phase);
      expect(after.held, `resume (${cp}) keeps the held item`).toBe(before.held);
      expect(s.stage().snapshot.roomId).toBe(before.room);
      continue;
    }
    if (h.step === 'q15Done') break;

    total += 1;
    const key = `${h.step}:${h.beats.length > 0 ? 'beat' : 'input'}`;
    const count = (perStep.get(key) ?? 0) + 1;
    perStep.set(key, count);
    const cap = h.beats.length > 0 ? BEAT_CAP : STEP_CAP;
    if (count > cap || total > TOTAL_CAP) {
      throw new Error(`DEADLOCK after ${String(count)} tries (total ${String(total)}): ${s.describeState(h)}`);
    }

    if (h.beats[0] !== undefined) {
      await playBeat(s, h, h.beats[0], failures);
      continue;
    }
    switch (h.phase) {
      case 'sleep': {
        s.lastInput = 'sleep button';
        s.inputs += 1;
        fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sleepButton }));
        break;
      }
      case 'turn':
        await answerTurn(s, h);
        break;
      case 'settle':
      case 'intro':
      case 'resolve':
        s.lastInput = `wait (${h.phase})`;
        await advance(1_500);
        break;
      default:
        await doTask(s, h);
    }
  }
  return { visited, inputs: s.inputs };
}

function firstSightChecks(h: HouseNow, s: Session): void {
  const node = FAMILY_HOUSE_GRAPH[h.step];
  const stage = s.stage();
  expect(stage.snapshot.roomId, `stage shows ${h.room ?? 'null'} at ${h.step}`).toBe(h.room);
  expect(stage.snapshot.actors.some((actor) => actor.id === 'player')).toBe(true);
  if (h.step === 'q15Done') {
    expect(h.room).toBe(FAMILY_HOUSE_ROOMS.bedroom);
    return;
  }
  if (h.room !== node.room) {
    // A doorway step: the learner is led to the door that goes toward the step's room.
    expect(
      stage.snapshot.doorways.some((door) => door.highlighted),
      `${h.step}: highlighted doorway toward ${node.room}`,
    ).toBe(true);
  }
}

/**
 * Lines spoken by a family member who is inside the house while the learner is still outside on the
 * porch (script state `abuelaAt` / `papaAt` is `inside`): heard, not seen, by design.
 */
const INSIDE_VOICES: readonly string[] = [
  'q1TapWindowAgain q01_4_u1 abuela in family_house_front',
  'q7CheckVentana q07_4_u1 abuela in family_house_front',
  'q8OpenDoorPapi q08_4_u1 papa in family_house_front',
  'q8EnterLiving q08_4_u2 papa in family_house_front',
  'q8EnterLiving q08_4_u4 papa in family_house_front',
  'q15CheckAbre q15_1_u1 papa in family_house_front',
  'q15CheckAbre q15_1_u2 papa in family_house_front',
];

const COVERAGE_PLANS: readonly RunPlan[] = [
  {
    name: 'says yes to everything, answers Q0 with the mic, ball draw GG',
    seed: seedForDraw('GG'),
    q0: 'mic',
    q6: { yes: true, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: true, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    draw: 'GG',
    engine: 'wrapped',
    porch: 'floor',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'same' },
  },
  {
    name: 'declines the juice, uses Quiet mode, ends the second banana early, plays the ball game (draw GP)',
    seed: seedForDraw('GP'),
    q0: 'quiet',
    q6: { yes: false, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: false, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    draw: 'GP',
    engine: 'wrapped',
    porch: 'floor',
    checkpoints: { q5PickWater1: 'fresh', q10PickGuineo: 'same', q14GoFront: 'fresh' },
  },
  {
    name: 'answers by tapping the person or thing, ball draw PP, skips the first banana',
    seed: seedForDraw('PP'),
    q0: 'mic',
    q6: { yes: true, mode: 'target' },
    q9Hungry: { yes: false, mode: 'chip' },
    q9Another: { yes: true, mode: 'target' },
    q12Play: { yes: true, mode: 'target' },
    draw: 'PP',
    engine: 'wrapped',
    porch: 'floor',
    checkpoints: { q9HungryChoice: 'same', q12MeetSofia: 'same', q15GoBedroom: 'fresh' },
  },
  {
    name: 'porch props authored interactive (town-scenes flip): declines the ball game, Quiet mode',
    seed: seedForDraw('GP'),
    q0: 'quiet',
    q6: { yes: false, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: false, mode: 'chip' },
    q12Play: { yes: false, mode: 'chip' },
    draw: 'GP',
    engine: 'wrapped',
    porch: 'interactive',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'same' },
  },
  {
    name: 'native engine with Family House built in (as the app), pinned ball draw PG, mic at Q0',
    seed: seedForDraw('PG'),
    q0: 'mic',
    q6: { yes: true, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: true, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    draw: 'PG',
    engine: 'native',
    porch: 'floor',
    checkpoints: { q5PickWater1: 'fresh', q10PickGuineo: 'same', q14GoFront: 'same' },
  },
  {
    name: 'native engine with the app default house options on a device that cannot listen, pinned draw GG',
    seed: seedForDraw('GG'),
    q0: 'timeout',
    q6: { yes: true, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: true, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    draw: 'GG',
    engine: 'native',
    porch: 'floor',
    speech: 'app-default',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'fresh' },
  },
];

describe('Family House Q0 to Q15 playthrough (fresh learner, real UI)', () => {
  const visitedAcrossRuns = new Set<FamilyHouseStep>();
  const seenCaptions = new Set<string>();
  const failures: string[] = [];

  for (const plan of COVERAGE_PLANS) {
    it(
      `plays every quest to q15Done: ${plan.name}`,
      async () => {
        porchMode.value = plan.porch;
        vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] });
        try {
          const pack = await loadActiveSpanishTownPack();
          const s = new Session(pack, plan, await realDictionary(), seenCaptions);
          s.mount();
          await flush();

          // Fresh learner: no save, so the first Character Creator shows.
          expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
          fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyKidOveralls }));
          fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));
          await flush();
          expect(s.wrapped.exportSave().worldFlags['characterCreated']).toBe(true);
          expect(s.wrapped.state.currentRoomId).toBe(FAMILY_HOUSE_ROOMS.front);
          expect(s.readHouse().step).toBe('q0SayMami');
          s.unmount();

          const result = await playRun(s, failures, firstSightChecks);
          for (const step of result.visited) visitedAcrossRuns.add(step);

          const end = s.readHouse();
          expect(end.step).toBe('q15Done');
          expect(end.room).toBe(FAMILY_HOUSE_ROOMS.bedroom);
          expect(s.wrapped.exportSave().worldFlags['quest.family_house']).toBeDefined();
          if (result.visited.has('q12Ball1')) expect(end.fields['q12Draw']).toBe(plan.draw);
          expect(s.resumes, 'save and resume checkpoints').toBe(Object.keys(plan.checkpoints).length);
          expect(s.resumes).toBeGreaterThanOrEqual(3);
          expect(s.stageMisses, 'targets only reachable through the accessible list').toEqual([]);
          if (plan.porch === 'floor') {
            expect(s.floorTaps, 'taps on the porch props that are not interactive yet').toBeGreaterThan(0);
          } else {
            expect(s.floorTaps, 'interactive porch props never need the floor-tap path').toBe(0);
            expect(s.boundItemTaps, 'item taps on the interactive porch props').toBeGreaterThan(0);
          }
          expect(s.mixedSteps.size, 'steps where a person or door was used while a prop was also correct').toBe(0);
          expect(s.glowChecks, 'prop targets checked for glow').toBeGreaterThan(20);
          expect(s.personGuides, 'people marked with a guide when they are the one to tap').toBeGreaterThan(10);
          expect(s.micTurns).toBe(plan.q0 === 'mic' ? 1 : 0);
          expect(s.quietTaps).toBe(plan.q0 === 'quiet' ? 1 : 0);
          expect([...s.offstage].sort(), 'speakers heard but not on stage').toEqual([
            ...INSIDE_VOICES,
          ].sort());
        } finally {
          vi.useRealTimers();
        }
      },
      90_000,
    );
  }

  it('visits every Family House step across the runs', () => {
    const missing = FAMILY_HOUSE_STEPS.filter((step) => !visitedAcrossRuns.has(step));
    expect(missing).toEqual([]);
    expect(visitedAcrossRuns.size).toBe(FAMILY_HOUSE_STEPS.length);
  });
});
