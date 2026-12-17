import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { compileAndCheckInk, TownPackLoader } from '@coqui/content';
import { createSpatialRoomSchema, createWorldIdSchemas } from '@coqui/contracts';
import { createQuestHarness, fuzzQuest, playQuest, QuestFuzzFailure, type QuestHarness } from '@coqui/testing';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import { buildActiveTownScenes } from '@coqui/town-scenes';
import { buildNavMeshFromDescriptor } from '@coqui/town-stage';
import { solveQuest, type QuestEvent } from '@coqui/world';
import type { Pack, ValidatedPack } from './pack.ts';
import { fail, GateFailure } from './report.ts';

const maxMovementTicks = 128;
const maxSolverStates = 50_000;
const maxActions = 512;

export async function compileSpatial(pack: Pack, repo: string) {
  const active = prepareActiveTownPack(await new TownPackLoader((file) => readFile(resolve(repo, file), 'utf8')).load('es'));
  const scenes = buildActiveTownScenes(Object.values(active.rooms));
  const scene = scenes[pack.qa.roomId];
  if (!scene) return fail(pack.qaDoc.file, 'quest.spatial.room', 'Select an active Town room.', ['roomId']);
  const { minX, minZ, maxX, maxZ } = scene.walkBounds;
  const path = `rooms/${scene.id}.navmesh.json`;
  const propAnchors = Object.entries(pack.qa.approachOffsetsX).map(([propId, offset]) => {
    const approach = scene.props.find(({ id, interactive }) => id === propId && interactive)?.walkTo;
    if (!approach) return fail(pack.qaDoc.file, 'quest.spatial.approach',
      `Interactive prop ${propId} needs an authored walkTo in ${scene.id}.`, ['approachOffsetsX', propId]);
    // Keep the target visible by standing to the side of the authored approach.
    return { propId, position: { ...approach, x: approach.x + offset } };
  });
  const spatialSchema = createSpatialRoomSchema(createWorldIdSchemas({
    rooms: [scene.id], props: propAnchors.map(({ propId }) => propId), npcs: [], doors: [], audioClips: [], vocab: [],
  }));
  const spatial = spatialSchema.parse({
    roomId: scene.id, doors: [], npcAnchors: [],
    zones: [{ zoneId: 'floor', kind: 'walkableFloor', polygon: [
      { x: minX, z: minZ }, { x: minX, z: maxZ }, { x: maxX, z: maxZ }, { x: maxX, z: minZ },
    ] }],
    propAnchors,
    spawnPoints: [{ spawnId: 'default', position: scene.spawn, facingYawRadians: 0 }],
    navmesh: { format: 'navcat', path },
  });
  const mesh = buildNavMeshFromDescriptor(scene.walkBounds, scene.obstacles);
  return { rooms: [spatial], navmeshes: new Map([[path, mesh]]), anchorCount: propAnchors.length };
}

export async function checkInk(pack: ValidatedPack) {
  if (pack.ink === undefined) return { status: 'not-applicable', reason: 'Short declarative dialogue uses quest.json.' };
  const result = await compileAndCheckInk({ source: pack.ink, filename: pack.inkFile, manifest: pack.manifest });
  if (!result.ok) {
    throw new GateFailure(result.diagnostics.map(({ file, line, code, symbol, message, choices }) => ({
      file, line, rule: `quest.ink.${code}`, path: symbol ? [symbol] : [], message, trace: choices,
    })));
  }
  return { status: 'passed', ...result.coverage };
}

export function verifySimulation(pack: ValidatedPack, spatial: Awaited<ReturnType<typeof compileSpatial>>,
  metrics: Record<string, unknown>) {
  const harness = createQuestHarness({
    ...spatial, quests: [pack.quest], manifest: pack.manifest,
    seed: pack.qa.seed, startTimeMs: pack.qa.startTimeMs, maxMovementTicks,
    createProgress() {
      let json = JSON.stringify(pack.qa.initialProgress);
      return { export: () => json, import: (value) => { json = value; } };
    },
  });
  const solver = solveQuest(harness.world, { maxStates: maxSolverStates });
  metrics['solver'] = solver;
  if (!solver.ok || !solver.exhaustive) {
    throw new GateFailure(solver.errors.map((error) => ({
      ...pack.questDoc.finding([], `quest.solver.${error.code}`,
        `Solver rejected the quest (${error.code}). Inspect the reachable state and repair its objective, guard, or exit.`),
      trace: 'trace' in error ? error.trace : undefined,
      replay: error,
    })));
  }
  try {
    const fuzz = fuzzQuest(harness, { seed: pack.qa.seed, numRuns: 48, maxCommands: 16, maxSolverStates });
    metrics['fuzz'] = { seed: fuzz.seed, runs: fuzz.runs, coverage: Object.fromEntries(fuzz.coverage) };
  } catch (error) {
    if (!(error instanceof QuestFuzzFailure)) throw error;
    throw new GateFailure([{
      ...pack.questDoc.finding([], 'quest.fuzz', error.message),
      trace: error.trace,
      replay: { seed: error.seed, path: error.path, commandPath: error.commandPath, numShrinks: error.numShrinks },
    }]);
  }
  return harness;
}

export async function playHeadless(pack: ValidatedPack, harness: QuestHarness, file: string) {
  const session = harness.createSession();
  const trace: QuestEvent[] = [];
  const send = session.send.bind(session);
  session.send = (event) => { trace.push(event); send(event); };
  let played;
  try {
    played = playQuest(harness, { session, maxActions });
  } catch (error) {
    throw new GateFailure([{
      ...pack.questDoc.finding(['steps'], 'quest.bot.stall', error instanceof Error ? error.message : String(error)),
      trace, replay: session.checkpoint(),
    }]);
  }
  const expected = pack.quest.steps.map(({ stepId }) => stepId);
  const steps = played.checkpoints.map(({ step }) => step?.questId === pack.id ? step.stepId : null);
  if (played.session.view().outcome !== 'completed' || JSON.stringify(steps) !== JSON.stringify(expected)) {
    return fail(pack.questDoc.file, 'quest.bot.coverage', `Expected ordered checkpoints for ${expected.join(', ')}.`, ['steps']);
  }
  await writeFile(file, JSON.stringify(played.checkpoints, null, 2) + '\n');
  return {
    checkpoints: played.checkpoints,
    metrics: { steps, actions: played.events.length, movementTicks: played.session.movementTicks, maxMovementTicks, maxActions },
  };
}
