// @vitest-environment jsdom
import type {
  TownEngine,
  TownStage,
  TownStageFactory,
  TownStageOptions,
  TownStageSnapshot,
} from '@coqui/contracts';
import {
  createTownStageFactory,
  FRONT_WINDOW_APERTURE_ID,
  getTownScene,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, waitFor } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it, vi } from 'vitest';
import {
  familyHouseStandPoint,
  FRONT_WINDOW_SPOT_KEY,
  porchShuttersOpen,
  scriptedFamilyHouseNpcs,
} from '../src/family-house-targets.ts';
import { TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1890: Abuela is inside the house, in the window alcove, and is seen through the porch
 * window only while its shutters are open. The room tells the stage whether they are, as the
 * porch window's aperture in each snapshot: closed until the story opens them, open while it has
 * them open or someone stands in the window, closed again when it shuts them. With the shutters
 * closed nobody stands on the porch in her place.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;

// Each test plays the house up to its step first: seconds of work when the whole suite runs at once.
vi.setConfig({ testTimeout: 60_000 });

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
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

/** What a snapshot says of the porch window: open, shut, or nothing (no shutters in the room). */
function windowOpen(snapshot: TownStageSnapshot): boolean | undefined {
  return snapshot.apertures?.find((aperture) => aperture.id === FRONT_WINDOW_APERTURE_ID)?.open;
}

/**
 * Wraps a stage factory and writes down what each snapshot the stage is given says of the porch
 * window's shutters. `told` keeps each change once; `seen` keeps every snapshot's word.
 */
class ShutterWatch implements TownStageFactory<HTMLElement> {
  readonly told: boolean[] = [];
  readonly seen: (boolean | undefined)[] = [];
  readonly stages: TownStage[] = [];

  constructor(private readonly inner: TownStageFactory<HTMLElement>) {}

  private note(snapshot: TownStageSnapshot): void {
    const open = windowOpen(snapshot);
    this.seen.push(open);
    if (open !== undefined && open !== this.told.at(-1)) this.told.push(open);
  }

  async create(mount: HTMLElement, options: TownStageOptions): Promise<TownStage> {
    this.note(options.initial);
    const stage = await this.inner.create(mount, options);
    const apply = stage.apply.bind(stage);
    stage.apply = (snapshot) => {
      this.note(snapshot);
      apply(snapshot);
    };
    this.stages.push(stage);
    return stage;
  }
}

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

async function mountHouse(
  step: FamilyHouseStep,
  fields: Readonly<Record<string, unknown>> = {},
  kind: 'plain' | 'real' = 'plain',
) {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  const watch = new ShutterWatch(
    kind === 'real'
      ? createTownStageFactory({ createRenderer: renderNothing, sceneResolver: (id) => getTownScene(id) })
      : env.host.townStageFactory,
  );
  const view = renderWithCoqui(
    { ...env.services, townEngine: engine, townStageFactory: watch },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await flush();
  await waitFor(() => {
    expect(watch.stages.length).toBeGreaterThan(0);
  });
  await flush();
  const plain = () => {
    const stage = env.host.townStageFactory.creations.at(-1)?.stage;
    if (stage === undefined) throw new Error('the room mounted no stage');
    return stage;
  };
  return {
    pack,
    env,
    engine,
    watch,
    view,
    plain,
    step: () => String(scriptOf(engine)['step']),
    script: () => scriptOf(engine),
    people: () => plain().snapshot.actors.filter((actor) => actor.kind === 'npc').map((actor) => actor.id),
  };
}

describe('The porch window shutters follow the story', () => {
  it('are closed before the story opens them, and Abuela is not on the porch', async () => {
    const m = await mountHouse('q1TapDoor');
    expect(m.script()['porchShutters']).not.toBe('open');
    expect(m.watch.told.at(-1)).toBe(false);
    expect(m.watch.told).not.toContain(true);
    expect(m.people()).toEqual(['mama']);
  });

  it('open when the window is opened on Abuela, who is in the alcove behind it', async () => {
    const m = await mountHouse('q1TapWindow');
    expect(m.watch.told.at(-1)).toBe(false);
    expect(m.people()).not.toContain('abuela');
    act(() => {
      m.plain().emitTap({ kind: 'item', id: 'ta_fh_front_window' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(async () => {
      await flush();
      expect(m.step()).toBe('q1MeetAbuela');
    });
    await waitFor(async () => {
      await flush();
      expect(m.watch.told.at(-1)).toBe(true);
    });
    expect(m.script()['porchShutters']).toBe('open');
    const abuela = m.plain().snapshot.actors.find((actor) => actor.id === 'abuela');
    const alcove = familyHouseStandPoint(FRONT, FRONT_WINDOW_SPOT_KEY);
    if (abuela === undefined || alcove === null) throw new Error('Abuela is not at the window');
    expect(Math.hypot(abuela.position.x - alcove.x, abuela.position.y - alcove.y)).toBeLessThan(0.5);
    // Each change is told once, not on every redraw of the room.
    expect(m.watch.told.filter((open) => open)).toHaveLength(1);
  }, 60_000);

  it('are closed again once she has come out: she is on the porch, not in the window', async () => {
    const m = await mountHouse('q3PickWater1', { abuelaAt: 'porch', porchShutters: 'closed' });
    expect(m.watch.told.at(-1)).toBe(false);
    const abuela = m.plain().snapshot.actors.find((actor) => actor.id === 'abuela');
    const out = familyHouseStandPoint(FRONT, 'abuela_door_a2');
    if (abuela === undefined || out === null) throw new Error('Abuela is not on the porch');
    expect(Math.hypot(abuela.position.x - out.x, abuela.position.y - out.y)).toBeLessThan(0.5);
  });

  it('are closed with nobody on the porch in her place once she has gone in', async () => {
    const m = await mountHouse('q7CheckVentana', { abuelaAt: 'inside', porchShutters: 'closed' });
    expect(m.watch.told.at(-1)).toBe(false);
    expect(m.people()).toEqual(['mama']);
  });

  it('coming out of the house she is put on the porch, not walked through the wall', async () => {
    const m = await mountHouse('q2OpenDoor', { abuelaAt: 'at_window', porchShutters: 'open' });
    const alcove = familyHouseStandPoint(FRONT, FRONT_WINDOW_SPOT_KEY);
    const out = familyHouseStandPoint(FRONT, 'abuela_door_a2');
    if (alcove === null || out === null) throw new Error('no standing places');
    const abuela = () => m.plain().snapshot.actors.find((actor) => actor.id === 'abuela')?.position;
    const first = abuela();
    if (first === undefined) throw new Error('Abuela is not at the window');
    expect(Math.hypot(first.x - alcove.x, first.y - alcove.y)).toBeLessThan(0.5);

    act(() => {
      m.plain().emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(async () => {
      await flush();
      expect(m.script()['abuelaAt']).toBe('porch');
    });
    await waitFor(async () => {
      await flush();
      const now = abuela();
      if (now === undefined) throw new Error('Abuela is gone');
      expect(Math.hypot(now.x - out.x, now.y - out.y)).toBeLessThan(0.5);
    });
    // The alcove is not floor: there is no walk from it. Mamá, on the porch, still walks.
    const walked = m
      .plain()
      .commands.flatMap((command) => (command.type === 'walkTo' ? [command.actorId] : []));
    expect(walked).not.toContain('abuela');
  }, 60_000);

  it('stay in every snapshot, so a stage that draws its scene again still has them', async () => {
    const m = await mountHouse('q1MeetAbuela', { abuelaAt: 'at_window', porchShutters: 'open' });
    expect(m.watch.told).toEqual([true]);
    act(() => {
      m.plain().emitReady();
    });
    await flush();
    act(() => {
      m.plain().emitContextRestored();
    });
    await flush();
    expect(windowOpen(m.plain().snapshot)).toBe(true);
    expect(m.watch.seen.every((open) => open === true)).toBe(true);
  });

  it('a room with no shutters says nothing of them', async () => {
    const m = await mountHouse('q11SitKidChair');
    expect(m.plain().snapshot.roomId).not.toBe(FRONT);
    expect(m.plain().snapshot.apertures?.length ?? 0).toBeGreaterThan(0);
    expect(windowOpen(m.plain().snapshot)).toBeUndefined();
  });

  it('the 3D stage is given the shutters its porch scene names', async () => {
    expect(getTownScene(FRONT)?.shutterApertureIds).toEqual([FRONT_WINDOW_APERTURE_ID]);
    const closed = await mountHouse('q1TapDoor', {}, 'real');
    expect(closed.watch.told.at(-1)).toBe(false);
    closed.view.unmount();
    const open = await mountHouse('q1MeetAbuela', { abuelaAt: 'at_window', porchShutters: 'open' }, 'real');
    expect(open.watch.told.at(-1)).toBe(true);
  }, 60_000);
});

describe('Who the story puts at the window, and when the shutters are open', () => {
  const view = (step: FamilyHouseStep) => ({ step }) as Parameters<typeof porchShuttersOpen>[1];
  const flags = (script: Readonly<Record<string, unknown>>) => ({
    'quest.family_house': { scriptState: script },
  });
  const cast = (step: FamilyHouseStep, script: Readonly<Record<string, unknown>>) =>
    scriptedFamilyHouseNpcs(FRONT, view(step), flags(script)).map(
      ({ npcId, spotKey }) => `${npcId}@${spotKey}`,
    );

  it('follows what the story says of the shutters and of who is at the window', () => {
    const at = (step: FamilyHouseStep, script: Readonly<Record<string, unknown>>) =>
      porchShuttersOpen(FRONT, view(step), flags(script));
    expect(at('q1TapDoor', {})).toBe(false);
    expect(at('q1TapDoor', { porchShutters: 'closed', abuelaAt: 'inside' })).toBe(false);
    expect(at('q1MeetAbuela', { porchShutters: 'open', abuelaAt: 'at_window' })).toBe(true);
    expect(at('q3PickWater1', { porchShutters: 'closed', abuelaAt: 'porch' })).toBe(false);
    // Someone in the window is never hidden behind it, whatever the save says of the shutters.
    expect(at('q1MeetAbuela', { porchShutters: 'closed', abuelaAt: 'at_window' })).toBe(true);
    expect(at('q8GreetPapi', { porchShutters: 'closed', papaAt: 'at_window' })).toBe(true);
    // Off the porch, and with no house story, the stage is left to itself.
    expect(porchShuttersOpen(FAMILY_HOUSE_ROOMS.living, view('q1TapDoor'), flags({}))).toBeNull();
    expect(porchShuttersOpen(FRONT, null, flags({ porchShutters: 'open' }))).toBeNull();
  });

  it('puts Abuela in the window, out on the porch, or nowhere on it', () => {
    expect(cast('q1MeetAbuela', { abuelaAt: 'at_window' })).toEqual([
      'mama@mama_window_mw',
      `abuela@${FRONT_WINDOW_SPOT_KEY}`,
    ]);
    expect(cast('q3PickWater1', { abuelaAt: 'porch' })).toEqual(['mama@mama_table_m2', 'abuela@abuela_door_a2']);
    // Inside: not on the porch, and not at the window either.
    expect(cast('q1TapWindowAgain', { abuelaAt: 'inside', porchShutters: 'closed' })).toEqual([
      'mama@mama_window_mw',
    ]);
    expect(cast('q7CheckVentana', { abuelaAt: 'inside' })).toEqual(['mama@mama_window_mw']);
    expect(cast('q1TapDoor', {})).toEqual(['mama@mama_door_m1']);
    // Papi comes to the same window.
    expect(cast('q8GreetPapi', { papaAt: 'at_window', abuelaAt: 'inside' })).toEqual([
      'mama@mama_door_m1',
      `papa@${FRONT_WINDOW_SPOT_KEY}`,
    ]);
    expect(cast('q8OpenDoorPapi', { papaAt: 'inside', abuelaAt: 'inside' })).toEqual(['mama@mama_door_m1']);
  });
});
