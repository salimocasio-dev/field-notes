import type {
  TownActionEvent,
  TownActionRequest,
  TownEngine,
  TownPoint,
  TownStage,
  TownStageEvent,
  TownStageFactory,
  TownStageOptions,
  TownStageSnapshot,
  TownStageTarget,
} from '@coqui/contracts';
import { getTownScene } from '@coqui/town-scenes';
import {
  createTownStageFactory,
  type ThreeTownStage,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act } from '@testing-library/react';
import * as THREE from 'three';
import { TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

/**
 * The Family House porch on the real stage, watched: where each porch glass can be seen (in the
 * learner's hand or on the table) after everything the room and the stage do. Shared by the tests
 * of a carried drink.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
export const WAY_OUT = { kind: 'doorway', id: 'exit_to_town_map' } as const;
export const WAY_OUT_AT = { x: 0.5, y: 0.95 } as const;

export async function flush(): Promise<void> {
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

export const HOLDING = {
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

export const GLASSES = {
  water: { id: 'ta_fh_front_water', other: 'ta_fh_front_juice' },
  juice: { id: 'ta_fh_front_juice', other: 'ta_fh_front_water' },
} as const;

export async function mountHouse(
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
export interface Sighting {
  readonly stage: number;
  readonly when: string;
  readonly inHand: boolean;
  readonly onTable: boolean;
}

const FRAME_MS = 1000 / 60;

/**
 * Makes the real stage (its scene, its hands, its action runner), drawing nothing, and writes down
 * after everything the room does to it, and everything it says of an action, where each porch
 * glass can be seen: in the learner's hand (the stage holds it for them) or on the table (the room
 * does not hide it and nobody holds it).
 *
 * A walk is over at once, as on the stage the other tests use (the real one takes seconds of
 * frames), unless `realWalks` is set: then the stage itself is told to walk, which is what cuts an
 * action of the walker's short, and the walk goes on as `frames` are played.
 */
export class WatchedStageFactory implements TownStageFactory<HTMLElement> {
  readonly stages: ThreeTownStage[] = [];
  readonly requests: TownActionRequest[] = [];
  readonly actionEvents: TownActionEvent[] = [];
  readonly sightings: Record<string, Sighting[]> = {};
  realWalks = false;
  private readonly listeners: Set<(event: TownStageEvent) => void>[] = [];
  private readonly notes: ((when: string) => void)[] = [];
  private nowMs = 1000;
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
    this.notes.push(note);
    const apply = stage.apply.bind(stage);
    stage.apply = (snapshot) => {
      apply(snapshot);
      shown = snapshot;
      note('snapshot');
    };
    // What the room hears from the stage, so a tap can be given to it.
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
      if (command.type !== 'walkTo' || this.realWalks) {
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
    // Heard before the room hears it: what the stage itself has done by then.
    stage.subscribeActions((event) => {
      this.actionEvents.push(event);
      note(`${event.type} ${event.actionId}`);
    });
    note('made');
    return stage;
  }

  /** A tap the stage picked, on the stage that is up. */
  tap(target: TownStageTarget, point: TownPoint = { x: 0.5, y: 0.5 }): void {
    for (const listener of [...(this.listeners.at(-1) ?? [])]) {
      listener({ type: 'tap', target, point });
    }
  }

  /** A tap on the way out to the street, on the stage that is up. */
  tapTheWayOut(): void {
    this.tap(WAY_OUT, WAY_OUT_AT);
  }

  /** Plays frames on the stage that is up: actions and real walks move on. */
  frames(count: number): void {
    const stage = this.stages.at(-1);
    const note = this.notes.at(-1);
    if (stage === undefined || note === undefined) throw new Error('no stage is up');
    for (let i = 0; i < count; i += 1) {
      this.nowMs += FRAME_MS;
      stage.stepFrameForTest(this.nowMs);
      note('frame');
    }
  }

  /** The action last asked for by this name that `match` holds for, if any. */
  request(
    action: string,
    match: (request: TownActionRequest) => boolean = () => true,
  ): TownActionRequest | undefined {
    return this.requests.findLast((request) => request.action === action && match(request));
  }

  /** What the stage has said of an action so far, in order. */
  eventsOf(request: TownActionRequest | undefined): TownActionEvent[] {
    if (request === undefined) return [];
    return this.actionEvents.filter((event) => event.actionId === request.actionId);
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
