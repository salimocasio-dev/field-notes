import type {
  TownEngine,
  TownPoint,
  TownStageCommand,
  TownStageEvent,
  TownStageRejectReason,
} from '@coqui/contracts';
import type { FakeTownStage } from '@coqui/testing';
import {
  AVATAR_RADIUS,
  getTownScene,
  layoutPointToWorld,
  pointBlocked,
  worldPointToLayout,
} from '@coqui/town-scenes';
import { FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import {
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  familyHouseStandPoint,
  FRONT_PORCH_STAND_SPOT_KEYS,
  mamaFrontPorchSpot,
} from '../src/family-house-targets.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import { FIRST_QUEST_TIP_MAX_WORDS, tipTextForStep } from '../src/quest-sheet.tsx';
import { PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

const FRONT = FAMILY_HOUSE_ROOMS.front;

function houseSave(step: FamilyHouseStep, questNumber: number, heldItemId: string | null = null) {
  return makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FAMILY_HOUSE_GRAPH[step].room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber,
        ...(heldItemId !== null ? { heldItemId } : {}),
        scriptState: {
          scriptVersion: 4,
          step,
          headlessPhase: 'task',
          headlessBeats: [],
          ...(heldItemId !== null ? { heldItemId } : {}),
        },
      },
    },
  });
}

function stepOf(engine: TownEngine): unknown {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return null;
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return null;
  return (script as Readonly<Record<string, unknown>>)['step'];
}

interface Mounted {
  readonly stage: FakeTownStage;
  readonly engine: WrappedAppTownEngine;
  readonly env: ReturnType<typeof createTownTestEnv>;
  step(): unknown;
  player(): { readonly position: TownPoint; readonly heading: number };
  playerWalks(): readonly Extract<TownStageCommand, { type: 'walkTo' }>[];
}

async function mountHouse(
  step: FamilyHouseStep,
  questNumber: number,
  options: {
    readonly heldItemId?: string;
    readonly houseSpeechAvailable?: boolean;
    readonly canListen?: boolean;
  } = {},
): Promise<Mounted> {
  const pack = await loadActiveSpanishTownPack();
  const save = houseSave(step, questNumber, options.heldItemId ?? null);
  const env = createTownTestEnv({
    pack,
    initialSave: save,
    withFamilyHouse: true,
    houseSpeechAvailable: options.houseSpeechAvailable ?? true,
  });
  if (options.canListen !== undefined) env.host.speechListener.isAvailable = options.canListen;
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await act(async () => {
    await Promise.resolve();
  });
  const stage = env.host.townStageFactory.creations[0]?.stage;
  if (stage === undefined) throw new Error('the room mounted no stage');
  return {
    stage,
    engine,
    env,
    step: () => stepOf(engine),
    player: () => {
      const actor = stage.snapshot.actors.find((entry) => entry.id === PLAYER_ACTOR_ID);
      if (actor === undefined) throw new Error('no player on the stage');
      return { position: actor.position, heading: actor.heading };
    },
    playerWalks: () =>
      stage.commands.filter(
        (cmd): cmd is Extract<TownStageCommand, { type: 'walkTo' }> =>
          cmd.type === 'walkTo' && cmd.actorId === PLAYER_ACTOR_ID,
      ),
  };
}

/**
 * Makes the fake stage keep every player walk open until the test answers it, the way the real
 * stage answers a walk only when the walk ends.
 */
function holdPlayerWalks(stage: FakeTownStage) {
  const answer = stage.send.bind(stage);
  const emit = (event: TownStageEvent): void => {
    (stage as unknown as { emit(event: TownStageEvent): void }).emit(event);
  };
  stage.send = (command: TownStageCommand): void => {
    if (command.type === 'walkTo' && command.actorId === PLAYER_ACTOR_ID) {
      stage.commands.push(command);
      return;
    }
    answer(command);
  };
  return {
    complete(requestId: string): void {
      act(() => {
        emit({ type: 'completed', requestId });
      });
    },
    reject(requestId: string, reason: TownStageRejectReason): void {
      act(() => {
        emit({ type: 'rejected', requestId, reason });
      });
    },
  };
}

function bigPlanterStageId(): string {
  const scene = getTownScene(FRONT);
  const binding = FAMILY_HOUSE_FRONT_PORCH_BINDINGS.find((entry) => entry.id === 'plant_big_planter');
  const anchor = scene?.props.find((prop) => prop.id === binding?.sceneAnchorPropId);
  if (anchor === undefined) throw new Error('the big planter has no scene prop');
  return anchor.touchAreaId ?? anchor.id;
}

function distanceMetres(roomId: string, a: TownPoint, b: TownPoint): number {
  const scene = getTownScene(roomId);
  if (scene === null) throw new Error('no scene');
  const wa = layoutPointToWorld(scene.floorSpace, a);
  const wb = layoutPointToWorld(scene.floorSpace, b);
  return Math.hypot(wa.x - wb.x, wa.z - wb.z);
}

describe('Walking to what was tapped', () => {
  it('walks to the thing first and acts only once the walk has ended', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const planter = bigPlanterStageId();
    const start = m.player().position;

    act(() => {
      m.stage.emitTap({ kind: 'item', id: planter }, { x: 0.5, y: 0.5 });
    });

    // One walk is out, toward the planter, and nothing else has happened yet.
    const sent = m.playerWalks();
    expect(sent).toHaveLength(1);
    const walk = sent[0];
    if (walk === undefined) throw new Error('no walk');
    expect(distanceMetres(FRONT, walk.to, start)).toBeGreaterThan(0.3);
    expect(m.stage.commands.some((cmd) => cmd.type === 'turnTo' || cmd.type === 'pulse')).toBe(false);
    expect(m.step()).toBe('q5WaterBig');

    walks.complete(walk.requestId);

    // Arrived: the player turns to the planter, it answers the tap, and the quest moves on.
    const after = m.stage.commands.slice(m.stage.commands.indexOf(walk) + 1).map((cmd) => cmd.type);
    expect(after.slice(0, 2)).toEqual(['turnTo', 'pulse']);
    await waitFor(() => {
      expect(m.step()).toBe('q5TapSmall');
    });
    // The player stays where the walk ended.
    expect(distanceMetres(FRONT, m.player().position, walk.to)).toBeLessThan(0.01);
  });

  it('walks to a person before talking to them', async () => {
    const m = await mountHouse('q0SayMami', 0);
    const walks = holdPlayerWalks(m.stage);
    const mama = m.stage.snapshot.actors.find((actor) => actor.id === 'mama');
    if (mama === undefined) throw new Error('Mamá is not on the porch');

    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    const walk = m.playerWalks()[0];
    if (walk === undefined) throw new Error('no walk');
    expect(m.playerWalks()).toHaveLength(1);
    // The player stops next to her, not on top of her and not across the porch.
    const gap = distanceMetres(FRONT, walk.to, mama.position);
    expect(gap).toBeGreaterThan(0.4);
    expect(gap).toBeLessThan(1.6);
    expect(screen.queryByTestId('town-caption-card')).toBeNull();

    walks.complete(walk.requestId);
    await waitFor(() => {
      expect(screen.getByTestId('town-caption-card')).toBeInTheDocument();
    });
  });

  it('still acts when the stage cannot walk there, so the learner is never locked out', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    m.stage.canWalkTo = () => false;
    const before = m.player().position;

    act(() => {
      m.stage.emitTap({ kind: 'item', id: bigPlanterStageId() }, { x: 0.5, y: 0.5 });
    });

    expect(m.playerWalks()).toHaveLength(1);
    await waitFor(() => {
      expect(m.step()).toBe('q5TapSmall');
    });
    // The walk never happened, so the player is where they were.
    expect(distanceMetres(FRONT, m.player().position, before)).toBeLessThan(0.01);
  });

  it('drops the first tap when the learner taps somewhere else before arriving', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');

    act(() => {
      m.stage.emitTap({ kind: 'item', id: bigPlanterStageId() }, { x: 0.5, y: 0.5 });
    });
    const away = worldPointToLayout(scene.floorSpace, { x: 0, z: 2.2 });
    act(() => {
      m.stage.emitTap({ kind: 'point', point: away }, away);
    });
    const [first, second] = m.playerWalks();
    if (first === undefined || second === undefined) throw new Error('expected two walks');

    // The real stage ends the replaced walk as rejected.
    walks.reject(first.requestId, 'unreachable');
    walks.complete(second.requestId);

    expect(m.step()).toBe('q5WaterBig');
    expect(m.stage.commands.some((cmd) => cmd.type === 'turnTo')).toBe(false);
  });

  it('drops the first tap when the stage refuses the new walk and lets the first one finish', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');

    act(() => {
      m.stage.emitTap({ kind: 'item', id: bigPlanterStageId() }, { x: 0.5, y: 0.5 });
    });
    // A floor point the stage finds no way to.
    const away = worldPointToLayout(scene.floorSpace, { x: 0, z: 2.2 });
    act(() => {
      m.stage.emitTap({ kind: 'point', point: away }, away);
    });
    const [first, second] = m.playerWalks();
    if (first === undefined || second === undefined) throw new Error('expected two walks');

    // The real stage checks the new path BEFORE it stops the walk under way: an unreachable
    // point is refused and the walk to the planter carries on to its end.
    walks.reject(second.requestId, 'unreachable');
    walks.complete(first.requestId);

    // The learner had changed their mind: the planter is not watered and nobody turns to it.
    expect(m.step()).toBe('q5WaterBig');
    expect(m.stage.commands.some((cmd) => cmd.type === 'turnTo' || cmd.type === 'pulse')).toBe(false);
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    expect(m.step()).toBe('q5WaterBig');

    // The player is where that first walk really ended: tapping the planter again needs no
    // walk, and it is watered from there.
    act(() => {
      m.stage.emitTap({ kind: 'item', id: bigPlanterStageId() }, { x: 0.5, y: 0.5 });
    });
    expect(m.playerWalks()).toHaveLength(2);
    await waitFor(() => {
      expect(m.step()).toBe('q5TapSmall');
    });
    expect(distanceMetres(FRONT, m.player().position, first.to)).toBeLessThan(0.01);
  });

  it('drops the first tap when the next tap acts at once, with no walk of its own', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const planter = bigPlanterStageId();

    act(() => {
      m.stage.emitTap({ kind: 'item', id: planter }, { x: 0.5, y: 0.5 });
    });
    const first = m.playerWalks()[0];
    if (first === undefined) throw new Error('no walk');

    // A tap on the player themself acts at once: no walk, so the stage keeps the first one going.
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: PLAYER_ACTOR_ID }, { x: 0.5, y: 0.5 });
    });
    expect(m.playerWalks()).toHaveLength(1);
    walks.complete(first.requestId);

    expect(m.step()).toBe('q5WaterBig');
    const toPlanter = (cmd: TownStageCommand): boolean =>
      (cmd.type === 'turnTo' || cmd.type === 'pulse') &&
      cmd.target.kind === 'item' &&
      cmd.target.id === planter;
    expect(m.stage.commands.some(toPlanter)).toBe(false);
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    expect(m.step()).toBe('q5WaterBig');

    // The player is at the planter all the same: the next tap on it needs no walk.
    act(() => {
      m.stage.emitTap({ kind: 'item', id: planter }, { x: 0.5, y: 0.5 });
    });
    expect(m.playerWalks()).toHaveLength(1);
    await waitFor(() => {
      expect(m.step()).toBe('q5TapSmall');
    });
    expect(distanceMetres(FRONT, m.player().position, first.to)).toBeLessThan(0.01);
  });

  it('drops the first tap when the next one is a thing the scene knows no way to', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const planter = bigPlanterStageId();

    act(() => {
      m.stage.emitTap({ kind: 'item', id: planter }, { x: 0.5, y: 0.5 });
    });
    const first = m.playerWalks()[0];
    if (first === undefined) throw new Error('no walk');

    // No way to it in the scene: the tap acts from where the player stands, at once.
    act(() => {
      m.stage.emitTap({ kind: 'item', id: 'not_in_this_scene' }, { x: 0.5, y: 0.5 });
    });
    expect(m.playerWalks()).toHaveLength(1);
    const acted = m.stage.commands.filter((cmd) => cmd.type === 'turnTo' || cmd.type === 'pulse');
    expect(acted.length).toBeGreaterThan(0);
    const before = m.step();
    walks.complete(first.requestId);

    expect(m.step()).toBe(before);
    expect(
      m.stage.commands.some(
        (cmd) =>
          (cmd.type === 'turnTo' || cmd.type === 'pulse') &&
          cmd.target.kind === 'item' &&
          cmd.target.id === planter,
      ),
    ).toBe(false);
  });

  it('drops a door walk the learner replaced, so the door does not open behind them', async () => {
    const m = await mountHouse('q1TapDoor', 1);
    const walks = holdPlayerWalks(m.stage);
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');

    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    const away = worldPointToLayout(scene.floorSpace, { x: 0, z: 2.2 });
    act(() => {
      m.stage.emitTap({ kind: 'point', point: away }, away);
    });
    const [first, second] = m.playerWalks();
    if (first === undefined || second === undefined) throw new Error('expected two walks');
    walks.reject(second.requestId, 'unreachable');
    walks.complete(first.requestId);

    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    expect(m.step()).toBe('q1TapDoor');
  });

  it('drops a tap still on its way when the learner picks from the list of what is in the room', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const walks = holdPlayerWalks(m.stage);
    const planter = bigPlanterStageId();

    act(() => {
      m.stage.emitTap({ kind: 'item', id: planter }, { x: 0.5, y: 0.5 });
    });
    const first = m.playerWalks()[0];
    if (first === undefined) throw new Error('no walk');

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsLabel }));
    const sheet = screen.getByRole('dialog', { name: TOWN_WORDING.roomTargetsLabel });
    const mamaRow = within(sheet).getAllByRole('button', { name: /Mami/ })[0];
    if (mamaRow === undefined) throw new Error('Mamá is not in the list');
    fireEvent.click(mamaRow);
    const before = m.step();
    walks.complete(first.requestId);

    expect(m.step()).toBe(before);
    expect(
      m.stage.commands.some(
        (cmd) =>
          (cmd.type === 'turnTo' || cmd.type === 'pulse') &&
          cmd.target.kind === 'item' &&
          cmd.target.id === planter,
      ),
    ).toBe(false);
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    expect(m.step()).toBe('q5WaterBig');
  });
});

describe('The player stays where they walked', () => {
  it('a door tap that stays in the room leaves the player at the door, facing it', async () => {
    const m = await mountHouse('q1TapDoor', 1);
    const scene = getTownScene(FRONT);
    const door = scene?.doorways.find((entry) => entry.id === 'door_to_living');
    if (scene === null || door === undefined) throw new Error('no porch door');
    const spawn = m.player();
    const atDoor = worldPointToLayout(scene.floorSpace, door.walkTo);

    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).toBe('q1TapWindow');
    });

    // Same room, new step: the player is at the door, not back at the foot of the steps.
    expect(m.engine.state.currentRoomId).toBe(FRONT);
    expect(distanceMetres(FRONT, m.player().position, atDoor)).toBeLessThan(0.01);
    expect(distanceMetres(FRONT, m.player().position, spawn.position)).toBeGreaterThan(1);
    const heading = m.player().heading;
    expect(heading).not.toBeCloseTo(spawn.heading, 3);

    // Opening and closing a sheet redraws the HUD; the player does not move or turn.
    fireEvent.click(screen.getByRole('button', { name: /^Goal:/ }));
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    expect(distanceMetres(FRONT, m.player().position, atDoor)).toBeLessThan(0.01);
    expect(m.player().heading).toBeCloseTo(heading, 6);
  });

  it('a floor walk survives the next step of the quest', async () => {
    const m = await mountHouse('q5WaterBig', 5, { heldItemId: 'item_water' });
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const spot = worldPointToLayout(scene.floorSpace, { x: 0.3, z: 1.4 });
    act(() => {
      m.stage.emitTap({ kind: 'point', point: spot }, spot);
    });
    // A HUD tap that changes the quest step, with no walk of its own.
    m.stage.canWalkTo = () => false;
    act(() => {
      m.stage.emitTap({ kind: 'item', id: bigPlanterStageId() }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).toBe('q5TapSmall');
    });
    expect(distanceMetres(FRONT, m.player().position, spot)).toBeLessThan(0.01);
  });

  it('a real room change puts the player at the new room entrance', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    await act(async () => {
      await Promise.resolve();
    });
    const stage = env.host.townStageFactory.creations[0]?.stage;
    if (stage === undefined) throw new Error('no stage');
    const firstRoom = stage.snapshot.roomId;
    const doorway = stage.snapshot.doorways[0];
    if (firstRoom === null || doorway === undefined) throw new Error('the room has no doorway');
    const playerPoint = (): TownPoint => {
      const actor = stage.snapshot.actors.find((entry) => entry.id === PLAYER_ACTOR_ID);
      if (actor === undefined) throw new Error('no player');
      return actor.position;
    };

    act(() => {
      stage.emitTap({ kind: 'doorway', id: doorway.id }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(env.townEngine.state.currentRoomId).not.toBe(firstRoom);
    });
    const nextRoom = env.townEngine.state.currentRoomId;
    await waitFor(() => {
      expect(stage.snapshot.roomId).toBe(nextRoom);
    });
    // The player is placed by the new room, not carried over from the door they walked to.
    const walkedTo = [...stage.commands].reverse().find((cmd) => cmd.type === 'walkTo');
    if (walkedTo?.type !== 'walkTo') throw new Error('no walk to the door');
    const at = playerPoint();
    expect(Math.hypot(at.x - walkedTo.to.x, at.y - walkedTo.to.y)).toBeGreaterThan(1);
  });
});

describe('Mamá leads on the porch', () => {
  it('stands next to what each step is about, on a spot that exists', async () => {
    const pack = await loadActiveSpanishTownPack();
    const packSpots = pack.rooms[FRONT]?.spots ?? {};
    const steps = Object.keys(FAMILY_HOUSE_GRAPH) as FamilyHouseStep[];
    expect(steps.length).toBeGreaterThan(40);
    for (const step of steps) {
      const key = mamaFrontPorchSpot(step);
      const known = key in packSpots || FRONT_PORCH_STAND_SPOT_KEYS.includes(key);
      expect(known, `${step} -> ${key}`).toBe(true);
    }
    expect(mamaFrontPorchSpot('q0SayMami')).toBe('mama_spot');
    expect(mamaFrontPorchSpot('q1TapDoor')).toBe('mama_door_m1');
    expect(mamaFrontPorchSpot('q1TapWindow')).toBe('mama_window_mw');
    expect(mamaFrontPorchSpot('q3PickWater1')).toBe('mama_table_m2');
  });

  it('every standing place is on the walkable floor and off the learner’s way', () => {
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const sentTo: { readonly x: number; readonly z: number }[] = [
      ...scene.doorways.map((door) => door.walkTo),
      ...scene.props.flatMap((prop) => (prop.walkTo !== null ? [prop.walkTo] : [])),
    ];
    expect(sentTo.length).toBeGreaterThan(3);
    for (const key of FRONT_PORCH_STAND_SPOT_KEYS) {
      const layout = familyHouseStandPoint(FRONT, key);
      if (layout === null) throw new Error(`${key} has no standing place`);
      const world = layoutPointToWorld(scene.floorSpace, layout);
      expect(
        pointBlocked(world.x, world.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS),
        `${key} is blocked`,
      ).toBe(false);
      expect(world.x).toBeGreaterThanOrEqual(scene.walkBounds.minX);
      expect(world.x).toBeLessThanOrEqual(scene.walkBounds.maxX);
      expect(world.z).toBeGreaterThanOrEqual(scene.walkBounds.minZ);
      expect(world.z).toBeLessThanOrEqual(scene.walkBounds.maxZ);
      for (const point of sentTo) {
        const gap = Math.hypot(point.x - world.x, point.z - world.z);
        expect(gap, `${key} is ${gap.toFixed(2)} m from a place the learner walks to`).toBeGreaterThanOrEqual(0.6);
      }
    }
    // No standing place for a key the porch does not stage, and none in other rooms.
    expect(familyHouseStandPoint(FRONT, 'mama_spot')).toBeNull();
    expect(familyHouseStandPoint(FAMILY_HOUSE_ROOMS.living, 'mama_door_m1')).toBeNull();
  });

  it('lights the asked-for door and walks Mamá to the next place', async () => {
    const m = await mountHouse('q1TapDoor', 1);
    const door = m.stage.snapshot.doorways.find((entry) => entry.id === 'door_to_living');
    expect(door?.highlighted).toBe(true);
    const mamaAtDoor = familyHouseStandPoint(FRONT, 'mama_door_m1');
    const mamaAtWindow = familyHouseStandPoint(FRONT, 'mama_window_mw');
    if (mamaAtDoor === null || mamaAtWindow === null) throw new Error('no standing places');
    const mama = () => m.stage.snapshot.actors.find((actor) => actor.id === 'mama')?.position;
    const first = mama();
    if (first === undefined) throw new Error('Mamá is not on the porch');
    expect(Math.hypot(first.x - mamaAtDoor.x, first.y - mamaAtDoor.y)).toBeLessThan(0.5);

    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(m.step()).toBe('q1TapWindow');
    });

    // The door is done, so it no longer glows; she is walked (not jumped) to the window.
    expect(
      m.stage.snapshot.doorways.find((entry) => entry.id === 'door_to_living')?.highlighted,
    ).toBe(false);
    const npcWalk = m.stage.commands.find((cmd) => cmd.type === 'walkTo' && cmd.actorId === 'mama');
    if (npcWalk?.type !== 'walkTo') throw new Error('Mamá was not walked');
    expect(Math.hypot(npcWalk.to.x - mamaAtWindow.x, npcWalk.to.y - mamaAtWindow.y)).toBeLessThan(0.5);
    await waitFor(() => {
      const now = mama();
      if (now === undefined) throw new Error('Mamá left the porch');
      expect(Math.hypot(now.x - mamaAtWindow.x, now.y - mamaAtWindow.y)).toBeLessThan(0.5);
    });
  });
});

describe('The microphone follows the device', () => {
  it('offers the microphone at the first quest when the device can listen', async () => {
    // The app builds the house without saying whether speech works; the room asks the device.
    const m = await mountHouse('q0SayMami', 0, { houseSpeechAvailable: false, canListen: true });
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-caption-card')).toBeInTheDocument();
    });
    await waitFor(
      () => {
        expect(screen.getByTestId('town-mic-wrap')).toBeInTheDocument();
      },
      { timeout: 4000 },
    );
  });

  it('offers no microphone when the device cannot listen', async () => {
    const m = await mountHouse('q0SayMami', 0, { houseSpeechAvailable: false, canListen: false });
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-caption-card')).toBeInTheDocument();
    });
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 200));
    });
    expect(screen.queryByTestId('town-mic-wrap')).toBeNull();
  });
});

describe('First-quest tips', () => {
  it('are one short line each', () => {
    const steps = Object.keys(FAMILY_HOUSE_GRAPH);
    const tips = steps.flatMap((step) => {
      const tip = tipTextForStep(step, 'Mami');
      return tip === null ? [] : [{ step, tip }];
    });
    expect(tips.length).toBeGreaterThanOrEqual(8);
    for (const { step, tip } of tips) {
      const words = tip.trim().split(/\s+/).length;
      expect(words, `${step}: "${tip}"`).toBeLessThanOrEqual(FIRST_QUEST_TIP_MAX_WORDS);
    }
  });
});
