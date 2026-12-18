// @vitest-environment jsdom
import type {
  TownActionRequest,
  TownEngine,
  TownStage,
  TownStageEvent,
  TownStageFactory,
  TownStageOptions,
  TownStageSnapshot,
} from '@coqui/contracts';
import { getTownScene } from '@coqui/town-scenes';
import {
  createTownStageFactory,
  type ThreeTownStage,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, waitFor } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  houseRestingBeat,
  recallHouseLine,
  resolveBeatCaption,
  resolveNpcShortName,
  type BeatCaption,
} from '../src/labels.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

/**
 * Review of pull request #1872 (issue #1870): two things a trip to the town map and back broke
 * while the learner was carrying a drink.
 *
 * 1. At a step that says nothing itself (handing the glass over), the caption went back to the
 *    quest's opening line: Mamá's "Ahora quiero agua" became Abuela's "Ahora quiero jugo", and
 *    Replay said Abuela's recording.
 * 2. The glass was gone from the hand and from the table: the new stage had nothing in its hands,
 *    and the room still told it the table glass was hidden.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const WAY_OUT = { kind: 'doorway', id: 'exit_to_town_map' } as const;
const WAY_OUT_AT = { x: 0.5, y: 0.95 } as const;
const MAMA_WATER_BEAT = 'q04_5_u1';
const MAMA_WATER_CLIP = 'a1_house_v4_q04_que_rico_ahora_quiero_agua';
const ABUELA_JUICE_CLIP = 'a1_house_v3_q04_abuela_ahora_quiero_jugo';

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

function houseSave(
  step: FamilyHouseStep,
  questNumber: number,
  fields: Readonly<Record<string, unknown>> = {},
) {
  return makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FRONT,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber,
        scriptState: {
          scriptVersion: 4,
          step,
          headlessPhase: 'task',
          headlessBeats: [],
          abuelaAt: 'porch',
          ...fields,
        },
      },
    },
  });
}

const HOLDING = {
  water: {
    heldItemId: 'item_water',
    heldPropId: 'porch_water_glass_full',
    heldLiquidId: 'water',
    heldCanDrink: false,
  },
  juice: {
    heldItemId: 'item_juice',
    heldPropId: 'porch_juice_glass_full',
    heldLiquidId: 'juice',
    heldCanDrink: false,
  },
} as const;

async function mountHouse(
  step: FamilyHouseStep,
  questNumber: number,
  fields: Readonly<Record<string, unknown>> = {},
  townStageFactory?: TownStageFactory<HTMLElement>,
) {
  const pack = await loadActiveSpanishTownPack();
  const save = houseSave(step, questNumber, fields);
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  const view = renderWithCoqui(
    {
      ...env.services,
      townEngine: engine,
      ...(townStageFactory === undefined ? {} : { townStageFactory }),
    },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await flush();
  const said = (): string[] =>
    env.host.clipPlayer.calls.flatMap((call) =>
      call.kind === 'play' || call.kind === 'playAtRate' ? [call.clipId] : [],
    );
  const sounds = (): number =>
    env.host.clipPlayer.calls.filter(
      (call) => call.kind === 'tone' || call.kind === 'noiseBurst',
    ).length;
  return {
    pack,
    env,
    engine,
    view,
    said,
    sounds,
    step: () => String(scriptOf(engine)['step']),
    held: () => scriptOf(engine)['heldPropId'] ?? null,
  };
}

function plainStage(m: Awaited<ReturnType<typeof mountHouse>>, index = 0) {
  const stage = m.env.host.townStageFactory.creations[index]?.stage;
  if (stage === undefined) throw new Error(`the room mounted no stage number ${String(index)}`);
  return stage;
}

function captionText(): string {
  return (screen.queryByTestId('town-caption-card')?.textContent ?? '').replace(/\s+/g, '');
}

function captionSpeaker(): string {
  return (
    screen.queryByTestId('town-caption-card')?.querySelector('.town-caption-speaker')
      ?.textContent ?? ''
  ).trim();
}

function squeezed(text: string): string {
  return text.replace(/\s+/g, '');
}

function mamaWaterLine(pack: Awaited<ReturnType<typeof loadActiveSpanishTownPack>>): BeatCaption {
  const line = resolveBeatCaption(pack, MAMA_WATER_BEAT, 'male');
  if (line === null) throw new Error(`the pack has no line for ${MAMA_WATER_BEAT}`);
  return line;
}

/** Out by the street (`tapTheWayOut` is a tap that lands on the way out), and back by the map. */
async function toTheTownMapAndBack(tapTheWayOut: () => void): Promise<void> {
  act(tapTheWayOut);
  await flush();
  expect(screen.getByRole('heading', { name: TOWN_WORDING.townMapButton })).toBeInTheDocument();
  expect(screen.queryByTestId('town-caption-card')).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.backToRoomButton }));
  await flush();
}

// --- 1. The line on the caption is the one that was there --------------------------------------

describe('Back from the town map, a step that says nothing keeps the last line asked', () => {
  it('Mamá’s water request stays hers: its words, her name and her recording', async () => {
    // Mamá has the juice in mind, and the learner is carrying it to her.
    const m = await mountHouse('q4GiveMamaJuice', 4, HOLDING.juice);
    const line = mamaWaterLine(m.pack);
    const mama = resolveNpcShortName(m.pack, 'mama');
    expect(line.speakerId).toBe('mama');
    expect(line.clipId).toBe(MAMA_WATER_CLIP);
    expect(mama).not.toBeNull();
    expect(mama).not.toBe(resolveNpcShortName(m.pack, 'abuela'));

    // Give Mamá the juice; she drinks, and asks for water.
    const stage = plainStage(m);
    act(() => {
      stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(async () => {
      await flush();
      expect(m.step()).toBe('q4PickWaterMama');
      expect(m.said()).toContain(MAMA_WATER_CLIP);
    });
    // Pick up the water she asked for. This step has no line of its own.
    await waitFor(async () => {
      act(() => {
        stage.emitTap({ kind: 'item', id: 'ta_fh_front_water' }, { x: 0.5, y: 0.5 });
      });
      await flush();
      expect(m.step()).toBe('q4GiveMamaWater');
    });
    expect(FAMILY_HOUSE_GRAPH.q4GiveMamaWater.prompt).toBeUndefined();
    expect(m.held()).toBe('porch_water_glass_full');
    expect(captionText()).toContain(squeezed(line.text));
    expect(captionSpeaker()).toBe(mama);

    const saidBefore = m.said().length;
    await toTheTownMapAndBack(() => {
      stage.emitTap(WAY_OUT, WAY_OUT_AT);
    });

    // The same step, and the same line: Mamá's, not the line Abuela opened the quest with.
    expect(m.step()).toBe('q4GiveMamaWater');
    expect(captionText()).toContain(squeezed(line.text));
    expect(captionSpeaker()).toBe(mama);
    // A line to read again: nothing is said by itself on the way back.
    expect(m.said()).toHaveLength(saidBefore);

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.replayLineSemantic }));
    await flush();
    expect(m.said().slice(saidBefore)).toEqual([MAMA_WATER_CLIP]);
    expect(m.said().slice(saidBefore)).not.toContain(ABUELA_JUICE_CLIP);
    expect(m.step()).toBe('q4GiveMamaWater');
  });

  it('the app opened again at that step (nothing remembered) still shows Mamá’s request', async () => {
    const m = await mountHouse('q4GiveMamaWater', 4, HOLDING.water);
    const line = mamaWaterLine(m.pack);
    expect(captionText()).toContain(squeezed(line.text));
    expect(captionSpeaker()).toBe(resolveNpcShortName(m.pack, 'mama'));
    expect(m.said()).toEqual([]);

    await toTheTownMapAndBack(() => {
      plainStage(m).emitTap(WAY_OUT, WAY_OUT_AT);
    });
    expect(captionText()).toContain(squeezed(line.text));
    expect(captionSpeaker()).toBe(resolveNpcShortName(m.pack, 'mama'));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.replayLineSemantic }));
    await flush();
    expect(m.said()).toEqual([MAMA_WATER_CLIP]);
  });

  it('a step with no line of its own rests on the last line said on the way to it', async () => {
    const pack = await loadActiveSpanishTownPack();
    const cases: readonly (readonly [FamilyHouseStep, string | null])[] = [
      ['q3GiveAbuela1', 'q03_1_u2'],
      ['q3GiveAbuela2', 'q03_3_u1'],
      ['q4GiveAbuela', 'q04_1_u2'],
      ['q4GiveMamaJuice', 'q04_2_u3'],
      ['q4GiveMamaWater', MAMA_WATER_BEAT],
      ['q6DrinkWater', 'q06_2_u3'],
      // Reached with nothing said that still stands: better no line than a stale one.
      ['q6NeedThirst', null],
    ];
    for (const [step, beat] of cases) {
      expect(FAMILY_HOUSE_GRAPH[step].prompt, `${step} has no prompt`).toBeUndefined();
      expect(houseRestingBeat(step, 'task'), step).toBe(beat);
      // Every one of them is a line the pack has, with someone to say it.
      if (beat !== null) expect(resolveBeatCaption(pack, beat, 'male'), beat).not.toBeNull();
    }
    // Never the quest's opening line: at this step that was Abuela asking for juice.
    const resting = resolveBeatCaption(pack, houseRestingBeat('q4GiveMamaWater', 'task') ?? '', 'male');
    expect(resting).toMatchObject({ speakerId: 'mama', clipId: MAMA_WATER_CLIP });
    // A step that has a line keeps resting on its own.
    expect(houseRestingBeat('q4PickWaterMama', 'task')).toBe(MAMA_WATER_BEAT);
    expect(houseRestingBeat('q3PickWater1', 'task')).toBe('q03_1_u2');
  });

  it('a remembered line is only for the room and step it was left at', () => {
    const line: BeatCaption = { text: 'Ahora quiero agua.', speakerId: 'mama', clipId: 'clip' };
    const memory = { roomId: FRONT, step: 'q4GiveMamaWater', line } as const;
    expect(recallHouseLine(memory, FRONT, 'q4GiveMamaWater')).toBe(line);
    expect(recallHouseLine(memory, FRONT, 'q5PickWater1')).toBeNull();
    expect(recallHouseLine(memory, FAMILY_HOUSE_ROOMS.living, 'q4GiveMamaWater')).toBeNull();
    expect(recallHouseLine(memory, FRONT, null)).toBeNull();
    expect(recallHouseLine(null, FRONT, 'q4GiveMamaWater')).toBeNull();
    expect(recallHouseLine(undefined, FRONT, 'q4GiveMamaWater')).toBeNull();
  });
});

// --- 2. The carried glass is in the hand or on the table, never neither ------------------------

const renderNothing: ThreeTownStageRendererFactory = (canvas) => ({
  domElement: canvas,
  shadowMap: { enabled: false },
  toneMapping: THREE.NoToneMapping,
  toneMappingExposure: 1,
  info: { render: { calls: 0, triangles: 0 }, memory: { geometries: 0, textures: 0 } },
  setPixelRatio() {},
  getPixelRatio: () => 1,
  setSize() {},
  getContext: () => ({ isContextLost: () => false }),
  render() {},
  dispose() {},
});

/** Where one glass could be seen at one moment on one stage. */
interface Sighting {
  readonly stage: number;
  readonly when: string;
  readonly inHand: boolean;
  readonly onTable: boolean;
}

/**
 * Makes the real stage (its scene, its hands, its action runner), drawing nothing, and writes down
 * after everything the room does to it where each porch glass can be seen: in the learner's hand
 * (the stage holds it) or on the table (the room does not hide it and nobody holds it).
 */
class WatchedStageFactory implements TownStageFactory<HTMLElement> {
  readonly stages: ThreeTownStage[] = [];
  readonly requests: TownActionRequest[] = [];
  readonly sightings: Record<string, Sighting[]> = {};
  private readonly listeners: Set<(event: TownStageEvent) => void>[] = [];
  private readonly real = createTownStageFactory({
    createRenderer: renderNothing,
    sceneResolver: (id) => getTownScene(id),
  });

  constructor(private readonly glassIds: readonly string[]) {
    for (const id of glassIds) this.sightings[id] = [];
  }

  async create(mount: HTMLElement, options: TownStageOptions): Promise<TownStage> {
    const stage = await this.real.create(mount, options);
    const index = this.stages.length;
    this.stages.push(stage);
    let shown: TownStageSnapshot = options.initial;
    const note = (when: string): void => {
      for (const id of this.glassIds) {
        const inHand = stage.getHeldPropOwner(id)?.id === 'player';
        const state = shown.items.find((item) => item.id === id)?.state;
        const onTable = !inHand && state !== undefined && state !== 'hidden';
        this.sightings[id]?.push({ stage: index, when, inHand, onTable });
      }
    };
    const apply = stage.apply.bind(stage);
    stage.apply = (snapshot) => {
      apply(snapshot);
      shown = snapshot;
      note('snapshot');
    };
    // What the room hears from the stage, so a tap can be given to it; and a walk is over at once
    // (the real one takes seconds of frames), as on the stage the other tests use.
    const heard = new Set<(event: TownStageEvent) => void>();
    this.listeners.push(heard);
    const subscribe = stage.subscribe.bind(stage);
    stage.subscribe = (listener) => {
      heard.add(listener);
      const stop = subscribe(listener);
      return () => {
        heard.delete(listener);
        stop();
      };
    };
    const send = stage.send.bind(stage);
    stage.send = (command) => {
      if (command.type !== 'walkTo') {
        send(command);
        return;
      }
      for (const listener of [...heard]) listener({ type: 'completed', requestId: command.requestId });
    };
    const startAction = stage.startAction.bind(stage);
    stage.startAction = (request) => {
      this.requests.push(request);
      startAction(request);
      note(`action ${request.action}`);
    };
    note('made');
    return stage;
  }

  /** A tap on the way out to the street, on the stage that is up. */
  tapTheWayOut(): void {
    for (const listener of [...(this.listeners.at(-1) ?? [])]) {
      listener({ type: 'tap', target: WAY_OUT, point: WAY_OUT_AT });
    }
  }

  last(glassId: string): Sighting {
    const sighting = this.sightings[glassId]?.at(-1);
    if (sighting === undefined) throw new Error(`nothing was seen of ${glassId}`);
    return sighting;
  }

  /** The moments the glass could be seen nowhere at all. */
  goneFromBoth(glassId: string): Sighting[] {
    return (this.sightings[glassId] ?? []).filter((s) => !s.inHand && !s.onTable);
  }
}

const GLASSES = {
  water: { id: 'ta_fh_front_water', other: 'ta_fh_front_juice' },
  juice: { id: 'ta_fh_front_juice', other: 'ta_fh_front_water' },
} as const;

describe('A carried drink is in the hand or on the table, never gone from both', () => {
  for (const liquid of ['water', 'juice'] as const) {
    const glass = GLASSES[liquid];
    const step: FamilyHouseStep = liquid === 'water' ? 'q4GiveMamaWater' : 'q4GiveMamaJuice';

    it(`the ${liquid}: back from the town map it is in the hand again, and was never missing`, async () => {
      const factory = new WatchedStageFactory([glass.id, glass.other]);
      const m = await mountHouse(step, 4, HOLDING[liquid], factory);
      const inHandAgain = async (stages: number): Promise<void> => {
        await waitFor(async () => {
          await flush();
          expect(factory.stages).toHaveLength(stages);
          expect(factory.last(glass.id)).toMatchObject({
            stage: stages - 1,
            inHand: true,
            onTable: false,
          });
        });
      };

      // The app opened with the drink already carried: the first stage starts with empty hands.
      await inHandAgain(1);
      expect(factory.sightings[glass.id]?.[0]).toMatchObject({ inHand: false, onTable: true });

      await toTheTownMapAndBack(() => {
        factory.tapTheWayOut();
      });
      await inHandAgain(2);

      // The new stage too started with the glass on the table, and took it from there.
      const second = (factory.sightings[glass.id] ?? []).filter((s) => s.stage === 1);
      expect(second[0]).toMatchObject({ when: 'made', inHand: false, onTable: true });
      expect(factory.goneFromBoth(glass.id)).toEqual([]);
      // The other glass never left the table.
      expect((factory.sightings[glass.other] ?? []).every((s) => s.onTable && !s.inHand)).toBe(true);
      // The room ends up telling the stage what it told it before: the table copy is hidden.
      expect(factory.stages[1]?.getHeldPropOwner(glass.id)).toEqual({ kind: 'actor', id: 'player' });

      // One quiet request for each stage: the glass as the vessel, nothing to reach for, no contact
      // (so no pick-up sound and nothing for the quest to hear), and the story did not move.
      expect(factory.requests).toHaveLength(2);
      for (const request of factory.requests) {
        expect(request).toMatchObject({
          action: 'pickUp',
          mode: 'oneShot',
          actor: { kind: 'actor', id: 'player' },
          vessel: { kind: 'item', id: glass.id },
          target: null,
          partner: null,
          contacts: [],
        });
      }
      expect(m.step()).toBe(step);
      expect(m.held()).toBe(HOLDING[liquid].heldPropId);
      expect(m.said()).toEqual([]);
      expect(m.sounds()).toBe(0);
    });
  }

  it('a stage that can put nothing in a hand has the glass taken off the table, as before', async () => {
    const m = await mountHouse('q4GiveMamaWater', 4, HOLDING.water);
    const state = (index: number, id: string) =>
      plainStage(m, index).snapshot.items.find((item) => item.id === id)?.state;
    expect(state(0, 'ta_fh_front_water')).toBe('hidden');
    expect(state(0, 'ta_fh_front_juice')).not.toBe('hidden');

    await toTheTownMapAndBack(() => {
      plainStage(m).emitTap(WAY_OUT, WAY_OUT_AT);
    });
    expect(state(1, 'ta_fh_front_water')).toBe('hidden');
    expect(state(1, 'ta_fh_front_juice')).not.toBe('hidden');
    expect(m.step()).toBe('q4GiveMamaWater');
  });
});
