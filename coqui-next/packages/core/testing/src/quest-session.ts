import type { ProgressStore, SpatialRoom } from '@coqui/contracts';
import { compileQuest, type CompileQuestInput, type QuestEvent, type QuestObjective, type QuestPlayerView } from '@coqui/world';
import type { NavMesh } from 'navcat';
import { z } from 'zod';
import { atQuestPoint, isQuestPointWalkable, walkQuestPath, type QuestPoint } from './quest-navigation.ts';

export interface QuestHarnessInput extends Omit<CompileQuestInput, 'rooms' | 'isWalkable'> {
  readonly rooms: readonly SpatialRoom[];
  readonly navmeshes: ReadonlyMap<string, NavMesh>;
  /** Create a fresh injected learner progress adapter for each QA session. */
  readonly createProgress: () => Pick<ProgressStore, 'export' | 'import'>;
  readonly tickMs?: number;
  readonly tickDistance?: number;
  readonly maxMovementTicks?: number;
}

const poseSchema = z.strictObject({
  roomId: z.string(),
  spawnId: z.string(),
  position: z.strictObject({ x: z.number(), y: z.number(), z: z.number() }),
  facingYawRadians: z.number(),
});

const checkpointSchema = z.strictObject({
  version: z.literal(1),
  worldSnapshot: z.string(),
  learnerProgress: z.string(),
  virtualTimeMs: z.int(),
  movementTicks: z.int().nonnegative(),
  pose: poseSchema,
  step: z.strictObject({
    questId: z.string(),
    stepId: z.string(),
    hudPrompt: z.string(),
    targetRoomId: z.string(),
    targetEntityId: z.string(),
  }).nullable(),
});

export type QuestQaPose = Readonly<z.infer<typeof poseSchema>>;
export type QuestQaCheckpoint = Readonly<z.infer<typeof checkpointSchema>>;
type StepObjective = Extract<QuestObjective, { kind: 'step' }>;

export interface QuestQaPortal {
  readonly fromRoomId: string;
  readonly toRoomId: string;
  readonly doorId: string;
  readonly position: QuestPoint;
  readonly arrival: QuestPlayerView['spawn'];
}

function spatialPortals(rooms: readonly SpatialRoom[]): readonly QuestQaPortal[] {
  const authored = rooms.flatMap((room) => room.doors.map((door) => ({ room, door })));
  const byRoom = new Map(rooms.map((room) => [room.roomId, room]));
  const forward: QuestQaPortal[] = [];
  const reverse: QuestQaPortal[] = [];
  for (const { room, door } of authored) {
    const destination = byRoom.get(door.toRoomId);
    const arrival = door.arrivalSpawnId === null
      ? destination?.spawnPoints[0]
      : destination?.spawnPoints.find(({ spawnId }) => spawnId === door.arrivalSpawnId);
    const returnSpawn = room.spawnPoints[0];
    if (arrival === undefined || returnSpawn === undefined) throw new Error('Compiled portal is missing its spawn');
    forward.push({ ...door, fromRoomId: room.roomId, arrival });
    if (door.traversal === 'bidirectional' && !destination?.doors.some(({ doorId }) => doorId === door.doorId)) {
      reverse.push({
        doorId: door.doorId, fromRoomId: door.toRoomId, toRoomId: room.roomId,
        position: arrival.position, arrival: returnSpawn,
      });
    }
  }
  return [...forward, ...reverse];
}

function positiveInteger(value: number): boolean {
  return Number.isSafeInteger(value) && value > 0;
}

function progressJson(serialized: string): string {
  const parsed: unknown = JSON.parse(serialized);
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    throw new TypeError('Expected learner progress JSON object');
  }
  return serialized;
}

export function createQuestHarness(input: QuestHarnessInput) {
  const { rooms, navmeshes, createProgress, tickMs = 50, tickDistance = 0.25, maxMovementTicks = 20_000 } = input;
  if (!positiveInteger(tickMs) || !Number.isFinite(tickDistance) || tickDistance <= 1e-6 ||
      !positiveInteger(maxMovementTicks)) {
    throw new RangeError('Quest QA requires positive movement settings and a finite tick budget');
  }
  const roomMeshes = new Map(rooms.map(({ roomId, navmesh: { path } }) => {
    const mesh = navmeshes.get(path);
    if (mesh === undefined) throw new Error(`Room ${roomId}: missing baked navmesh ${path}`);
    return [roomId, mesh] as const;
  }));
  const world = compileQuest({
    ...input,
    isWalkable: ({ position }, { path }) => {
      const mesh = navmeshes.get(path);
      return mesh !== undefined && isQuestPointWalkable(mesh, position);
    },
  });
  const portals = spatialPortals(rooms);
  const hiddenProps = new Set((input.entityOverrides ?? []).filter(({ spawned, visible, interactable }) =>
    spawned === false || visible === false || interactable === false)
    .map(({ roomId, entityId }) => JSON.stringify([roomId, entityId])));
  const props = new Map(rooms.map(({ roomId, propAnchors }) => [roomId,
    propAnchors.filter(({ propId }) => !hiddenProps.has(JSON.stringify([roomId, propId]))),
  ]));
  const isWalkable = (roomId: string, position: QuestPoint): boolean => {
    const mesh = roomMeshes.get(roomId);
    return mesh !== undefined && isQuestPointWalkable(mesh, position);
  };

  function createSession(serialized?: string) {
    const checkpoint = serialized === undefined ? undefined : checkpointSchema.parse(JSON.parse(serialized));
    const progress = createProgress();
    let snapshot = checkpoint === undefined ? world.initial() : world.restore(checkpoint.worldSnapshot);
    let movementTicks = checkpoint?.movementTicks ?? 0;
    const initial = world.view(snapshot);
    let pose: QuestQaPose = checkpoint?.pose ?? { roomId: initial.roomId, ...initial.spawn };
    let restoredStep = checkpoint?.step ?? null;
    const context = (): string => {
      const view = world.view(snapshot);
      const step = view.objectives[0] ?? view.quests.find(({ status }) => status === 'active');
      return `Room ${view.roomId}, step ${step === undefined ? '(none)' : `${step.questId}/${step.stepId ?? '(none)'}`}`;
    };
    const fail = (reason: string): never => { throw new Error(`${context()}: ${reason}`); };
    const assertPose = (next: QuestQaPose): void => {
      if (!isWalkable(next.roomId, next.position)) fail(`pose outside the baked navmesh in ${next.roomId}/${next.spawnId}`);
    };
    if (pose.roomId !== initial.roomId || pose.spawnId !== initial.spawn.spawnId ||
        (checkpoint !== undefined && checkpoint.virtualTimeMs !== world.clock(snapshot).nowMs()) ||
        movementTicks > maxMovementTicks) {
      fail('QA checkpoint pose, time or tick count does not match the session');
    }
    assertPose(pose);
    if (checkpoint !== undefined) progress.import(progressJson(checkpoint.learnerProgress));

    const enabledActions = () => world.enabledActions(snapshot);

    return {
      get pose(): QuestQaPose { return pose; },
      get movementTicks(): number { return movementTicks; },
      get nowMs(): number { return world.clock(snapshot).nowMs(); },
      view: () => world.view(snapshot),
      snapshot: () => snapshot,
      enabledActions,
      fail,
      walkTo(position: QuestPoint, target: string): void {
        const mesh = roomMeshes.get(pose.roomId) ?? fail('missing baked navmesh');
        walkQuestPath(mesh, pose.position, position, tickDistance, (position, facingYawRadians) => {
          if (movementTicks >= maxMovementTicks) fail(`movement tick budget exhausted on the way to ${target}`);
          const next = world.step(snapshot, { type: 'advanceTime', milliseconds: tickMs });
          if (world.clock(next).nowMs() - world.clock(snapshot).nowMs() !== tickMs) fail('virtual clock overflow');
          snapshot = world.step(next, { type: 'drawRandom' });
          pose = { ...pose, position, facingYawRadians };
          movementTicks += 1;
          restoredStep = null;
        }, (reason) => fail(`${target}: ${reason}`));
      },
      send(event: QuestEvent): void {
        if (event.type === 'useDoor') {
          const portal = portals.find(({ fromRoomId, doorId }) => fromRoomId === pose.roomId && doorId === event.doorId);
          const available = enabledActions().some(({ event: action }) => action.type === 'useDoor' && action.doorId === event.doorId);
          const source = portal ?? fail(`door ${event.doorId} is not placed in this room`);
          if (!available) fail(`door ${event.doorId} is unavailable`);
          if (!atQuestPoint(pose.position, source.position)) {
            fail(`player is outside the source anchor for ${event.doorId}`);
          }
        }
        const next = world.step(snapshot, event);
        const { roomId, spawn } = world.view(next);
        if (roomId !== pose.roomId) {
          const arrival = { roomId, ...spawn };
          assertPose(arrival);
          pose = arrival;
        }
        snapshot = next;
        restoredStep = null;
      },
      checkpoint(objective?: StepObjective): QuestQaCheckpoint {
        const step = objective === undefined ? restoredStep : {
          questId: objective.questId, stepId: objective.stepId, hudPrompt: objective.hudPrompt,
          targetRoomId: objective.targetRoomId, targetEntityId: objective.targetEntityId,
        };
        return {
          version: 1, worldSnapshot: world.serialize(snapshot), learnerProgress: progressJson(progress.export()),
          virtualTimeMs: world.clock(snapshot).nowMs(), movementTicks, pose, step,
        };
      },
    };
  }

  return { world, portals, props, isWalkable, createSession };
}

export type QuestHarness = ReturnType<typeof createQuestHarness>;
export type QuestSession = ReturnType<QuestHarness['createSession']>;
