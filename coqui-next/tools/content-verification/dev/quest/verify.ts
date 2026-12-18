import { mkdtemp, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { findRepoRoot } from '../../src/repo-root.ts';
import { runPedagogy, runStatic } from './language.ts';
import { readPack, validatePack } from './pack.ts';
import { fail, GateFailure, node, type Stage, type Verification } from './report.ts';
import { checkInk, compileSpatial, playHeadless, verifySimulation } from './simulation.ts';
import { runVisual } from './visual.ts';
import { houseSource, readHouse, selectHouse } from './family-house-content.ts';
import { verifyHouse } from './family-house.ts';

const packageRoot = resolve(import.meta.dirname, '../..');

export async function verifyQuest(args: readonly string[], packRoot = packageRoot): Promise<Verification> {
  const report: Verification = { questId: args[0] ?? null, ok: false, stages: {}, diagnostics: [], artifacts: {} };
  let stage: Stage = 'input';
  let file = 'dev/verify-quest.mjs';
  async function run<T>(name: Stage, source: string, work: (metrics: Record<string, unknown>) => T | Promise<T>) {
    stage = name;
    file = source;
    const result = { ok: false, metrics: {} };
    report.stages[name] = result;
    const value = await work(result.metrics);
    result.ok = true;
    return value;
  }

  try {
    const selection = selectHouse(args);
    if (selection !== null) {
      const repo = findRepoRoot(packageRoot);
      const candidate = await run('input', houseSource, () => readHouse(repo, selection));
      const directory = await mkdtemp(join(tmpdir(), `coqui-quest-${args[0] ?? ''}-`));
      report.artifacts['directory'] = directory;
      await verifyHouse(candidate, packageRoot, directory, run, report.artifacts);
      report.ok = true;
      return report;
    }
    const pack = await run('input', file, () => readPack(packRoot, args));
    const directory = await mkdtemp(join(tmpdir(), `coqui-quest-${pack.id}-`));
    report.artifacts['directory'] = directory;

    const spatial = await run('0', pack.qaDoc.file, async (metrics) => {
      const compiled = await compileSpatial(pack, findRepoRoot(packageRoot));
      metrics['rooms'] = compiled.rooms.map(({ roomId }) => roomId);
      metrics['navmeshes'] = compiled.navmeshes.size;
      metrics['anchors'] = compiled.anchorCount;
      return compiled;
    });
    const validated = await run('1', pack.questDoc.file, async (metrics) => {
      const value = validatePack(pack);
      metrics['wire'] = value.wire.stats;
      metrics['steps'] = value.quest.steps.length;
      const mermaid = node([join(packageRoot, '../guardrails/quest-flowchart.mjs'), '--source', pack.questDoc.file], packageRoot);
      if (mermaid.exitCode !== 0 || !mermaid.stdout.startsWith('flowchart ')) {
        return fail(pack.questDoc.file, 'quest.flowchart', `QF03 Mermaid export failed. ${mermaid.stderr}`);
      }
      const flowchart = join(directory, 'quest.mmd');
      await writeFile(flowchart, mermaid.stdout);
      report.artifacts['flowchart'] = flowchart;
      return value;
    });
    await run('2', pack.questDoc.file, async (metrics) => {
      await runStatic(validated, packageRoot, directory, metrics);
      await runPedagogy(validated, packageRoot, directory, metrics);
    });
    const harness = await run('3', pack.questDoc.file, async (metrics) => {
      metrics['ink'] = await checkInk(validated);
      return verifySimulation(validated, spatial, metrics);
    });
    const checkpointFile = join(directory, 'quest-checkpoints.json');
    const played = await run('4', pack.questDoc.file, async (metrics) => {
      const result = await playHeadless(validated, harness, checkpointFile);
      Object.assign(metrics, result.metrics);
      report.artifacts['checkpoints'] = checkpointFile;
      return result;
    });
    await run('5', pack.questDoc.file, async (metrics) => {
      Object.assign(metrics, await runVisual(validated, packageRoot, checkpointFile, played.checkpoints, directory, report.artifacts));
    });
    report.ok = true;
  } catch (error) {
    const findings = error instanceof GateFailure ? error.findings : [{
      file, path: [], rule: 'quest.stage', message: error instanceof Error ? error.message : String(error),
    }];
    report.diagnostics.push(...findings.map((finding) => ({ stage, ...finding })));
  }

  return report;
}
