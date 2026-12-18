import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { checkHouseLanguage, houseFlowchart, validateHouse, type HouseCandidate } from './family-house-content.ts';
import { playHouse, verifyHouseRuntime } from './family-house-runtime.ts';
import { compileHouseSpatial } from './family-house-spatial.ts';
import { runHouseVisual } from './family-house-visual.ts';
import { runTypecheck } from './language.ts';
import { type Stage, type Verification } from './report.ts';

type RunStage = <T>(stage: Stage, source: string, work: (metrics: Record<string, unknown>) => T | Promise<T>) => Promise<T>;

export async function verifyHouse(candidate: HouseCandidate, root: string, directory: string,
  run: RunStage, artifacts: Verification['artifacts']) {
  const spatial = await run('0', candidate.source, (metrics) => compileHouseSpatial(candidate, metrics));
  await run('1', candidate.source, async (metrics) => {
    validateHouse(candidate);
    const flowchart = join(directory, 'quest.mmd');
    await writeFile(flowchart, houseFlowchart(candidate.quests));
    artifacts['flowchart'] = flowchart;
    metrics['quests'] = candidate.quests.map(({ questId }) => questId);
    metrics['prerequisitePrefix'] = candidate.prefix.map(({ questId }) => questId);
    metrics['steps'] = candidate.quests.reduce((sum, quest) => sum + quest.steps.length, 0);
  });
  await run('2', candidate.source, async (metrics) => {
    await runTypecheck(root, directory, metrics);
    await checkHouseLanguage(candidate, metrics);
  });
  const proof = await run('3', candidate.source, async (metrics) => {
    const result = verifyHouseRuntime(candidate, spatial, metrics);
    const path = join(directory, 'quest-witness.json');
    await writeFile(path, JSON.stringify(result.witness, null, 2) + '\n');
    artifacts['solverWitness'] = path;
    return result;
  });
  const checkpoints = await run('4', candidate.source, async (metrics) => {
    const { checkpoints: played, traces } = playHouse(candidate, spatial, proof, metrics);
    const path = join(directory, 'quest-checkpoints.json');
    await writeFile(path, JSON.stringify(played, null, 2) + '\n');
    artifacts['checkpoints'] = path;
    const replays = join(directory, 'quest-replays.json');
    await writeFile(replays, JSON.stringify(traces, null, 2) + '\n');
    artifacts['replays'] = replays;
    return played;
  });
  await run('5', candidate.source, (metrics) => runHouseVisual(
    candidate, spatial, proof.runtime, checkpoints, root, directory, artifacts, metrics,
  ));
}
