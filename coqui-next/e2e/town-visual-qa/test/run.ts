import assert from 'node:assert/strict';
import { execFile, execFileSync } from 'node:child_process';
import { mkdir, writeFile } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import { join, relative } from 'node:path';
import { promisify } from 'node:util';
import type { Browser } from 'playwright';
import { launch, openPage, QUEST_VIEWPORT, send, snapshot, switchRoom, VIEWPORTS, type Viewport } from './browser.ts';
import { BISTRO_TABLE, CORNERS, FRONT, KITCHEN, MAMA_OBSTACLE, MUG_TARGET, type Fault } from './cases.ts';
import {
  checkAngles, checkContext, checkDoorTap, checkPointer, checkResources, checkWalk, inspect,
  type Angles, type Finding,
} from './checks.ts';
import { buildRelease, startHost } from './vite-host.ts';
import { houseViewports, runHouse } from './house-run.ts';
import { PROOF_VIEWPORTS } from './proof-cases.ts';
import { runProofCi, runProofPass } from './proof-run.ts';
import { scrubJson, scrubPaths } from './proof-scrub.ts';
import { capture, reportVisual } from './visual.ts';
import type { runQuest } from './quest-run.ts';

const houseOnly = process.argv.includes('--house-only');
const visual = process.argv.includes('--visual');
const questOnly = process.argv.includes('--quest-only');
const proofOnly = process.argv.includes('--proof-only');
const checkpointInput = process.argv.find((value) => value.startsWith('--checkpoints='))?.slice('--checkpoints='.length);
const faultArg = process.argv.find((value) => value.startsWith('--fault='))?.slice('--fault='.length);
assert(faultArg === undefined || faultArg === 'overlap' || faultArg === 'drift', 'Unknown fault option');
const runId = new Date().toISOString().replaceAll(':', '-') + `-${String(process.pid)}`;
// The Family House proof keeps its evidence (PNGs, report.json) outside the repository.
const directory = proofOnly
  ? process.env['COQUI_HOUSE_PROOF_OUT'] || join(tmpdir(), 'coqui-house-proof', runId)
  : join(import.meta.dirname, '..', 'test-results', runId);
await mkdir(directory, { recursive: true });
type State = Awaited<ReturnType<typeof snapshot>>;
interface RoomResult {
  room: string;
  viewport: Viewport;
  angles: Angles;
  spatial: State['spatial'];
  markers: State['markers'];
  withoutOccupants: Angles;
  boot: { frames: number; stats: State['stats'] };
}

// Tracked changes under coqui-next only (an untracked build folder or a change elsewhere in the repo is not this code).
const dirtyTree = () => execFileSync('git', ['status', '--porcelain', '--untracked-files=no', '--', ':/coqui-next'], { encoding: 'utf-8' }).trim().length > 0;
const report = {
  runId, commit: execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf-8' }).trim(), dirty: dirtyTree(),
  house: null as Awaited<ReturnType<typeof runHouse>> | null,
  proof: null as Awaited<ReturnType<typeof runProofPass>> | null,
  mode: faultArg ?? (proofOnly ? 'proof' : houseOnly ? 'house' : questOnly ? 'quest' : visual ? 'visual' : 'test'),
  viewports: proofOnly ? PROOF_VIEWPORTS : houseOnly ? houseViewports : questOnly ? [QUEST_VIEWPORT] : VIEWPORTS, browser: '', modelCount: 0,
  rooms: [] as RoomResult[], authored: [] as object[], lifecycle: [] as object[], faults: [] as object[],
  findings: [] as Finding[], browserErrors: [] as string[], failures: [] as string[],
  visual: null as Awaited<ReturnType<typeof reportVisual>> | null,
  quest: null as Awaited<ReturnType<typeof runQuest>> | null,
  release: null as Awaited<ReturnType<typeof buildRelease>> | null,
  critic: 'pending independent review',
};
const shots: Awaited<ReturnType<typeof capture>>[] = [];
function finding(failure: Finding, viewport: Viewport) {
  const message = `${String(viewport.width)}x${String(viewport.height)}: ${failure.message}`;
  report.findings.push({ ...failure, message });
  console.error(`${failure.code} ${failure.sceneId}/${failure.targetId ?? '*'} ${message}`);
}

async function runFault(browser: Browser, url: string, viewport: Viewport, kind: Exclude<Fault, 'clean'>, inject: boolean) {
  const sceneId = kind === 'overlap' ? FRONT : KITCHEN;
  const { page, errors } = await openPage(browser, url, viewport, sceneId, inject ? kind : 'clean', kind === 'drift');
  try {
    const initial = await snapshot(page);
    if (kind === 'overlap') {
      const matches = initial.spatial.filter((issue) => issue.code === 'E_SPATIAL_OVERLAP' &&
        issue.targetId === `${MAMA_OBSTACLE}:${BISTRO_TABLE}`);
      return { viewport, kind, inject, sceneId, matches, spatial: initial.spatial };
    }
    const state = await inspect(page, 'se');
    const angles: Angles = [{ corner: 'se', probes: state.probes }];
    const matches = checkAngles(sceneId, angles).filter((issue) =>
      issue.code === 'E_HITBOX_DRIFT' && issue.targetId === `item:${MUG_TARGET}`);
    const target = state.probes.find((probe) => probe.target.id === MUG_TARGET);
    assert(target && target.drift !== null, 'Missing measured kitchen mug');
    if (inject) {
      assert(state.plant, 'No planted proxy move recorded');
      assert(Math.abs(state.plant.after.x - state.plant.before.x - 48) <= 0.01, 'Incorrect planted CSS x drift');
      assert(Math.abs(state.plant.after.y - state.plant.before.y) <= 0.01, 'Planted drift also moved y');
    } else {
      assert.equal(state.plant, null);
    }
    return { viewport, kind, inject, sceneId, matches, target, plant: state.plant };
  } finally {
    const after = await snapshot(page);
    await page.close();
    assert.deepEqual([...errors, ...after.errors], [], `${kind} browser errors`);
  }
}

async function runSweep(browser: Browser, url: string, viewport: Viewport) {
  const { page, errors } = await openPage(browser, url, viewport, FRONT, 'clean', true);
  try {
    const { ids } = await snapshot(page);
    assert(ids.length, 'Missing active room index');
    for (const room of ids) {
      try {
        await switchRoom(page, room);
        const state = await snapshot(page);
        assert(state.sweep, 'QA sweep did not start with its camera mode');
        for (const issue of state.spatial) finding(issue, viewport);
        const angles: Angles = [];
        for (const corner of CORNERS) {
          const { probes } = await inspect(page, corner);
          angles.push({ corner, probes });
          if (visual) shots.push(await capture(page, directory, room, corner, viewport));
        }
        for (const issue of checkAngles(room, angles, state.markers)) finding(issue, viewport);
        const withoutOccupants: Angles = [];
        if (state.markers.length) {
          await send(page, { kind: 'vacateMarkers' });
          for (const corner of CORNERS) {
            const after = await inspect(page, corner);
            assert.deepEqual(new Set(after.absentActors), new Set(state.markers.map(({ occupant }) => occupant)));
            for (const { targetId } of state.markers) {
              assert(after.probes.some(({ target }) => target.kind === 'item' && target.id === targetId),
                `Missing unoccupied marker ${targetId}`);
            }
            withoutOccupants.push({
              corner, probes: after.probes.filter(({ target }) =>
                target.kind === 'item' && state.markers.some(({ targetId }) => targetId === target.id)),
            });
          }
          for (const issue of checkAngles(room, withoutOccupants)) finding(issue, viewport);
        }
        console.log(`[${String(viewport.width)}] ${room} · ${String(angles[0]?.probes.length ?? 0)} targets, ${String(angles.length)} corners`);
        report.rooms.push({
          room, viewport, angles, spatial: state.spatial, markers: state.markers, withoutOccupants,
          boot: { frames: state.frames, stats: state.stats },
        });
      } catch (error) {
        finding({ code: 'E_ROOM_COVERAGE', sceneId: room, message: String(error) }, viewport);
      }
    }
    assert.equal(report.rooms.filter((entry) => entry.viewport === viewport).length, ids.length, 'Incomplete angle sweep');
  } finally {
    const after = await snapshot(page);
    report.lifecycle.push({ viewport, pass: 'angle-sweep', assets: after.assets });
    report.browserErrors.push(...[...errors, ...after.errors].map((error) =>
      `${String(viewport.width)}x${String(viewport.height)} ${after.sweep ? 'angle sweep' : 'authored camera'}: ${error}`));
    await send(page, { kind: 'dispose' });
    await page.close();
  }
}

async function runAuthored(browser: Browser, url: string, viewport: Viewport) {
  const { page, errors } = await openPage(browser, url, viewport, FRONT, 'clean');
  async function check(room: string, name: string, exercise: () => Promise<unknown>, targetId?: string) {
    try {
      report.lifecycle.push({ viewport, room, check: name, result: await exercise() });
    } catch (error) {
      finding({ code: name, sceneId: room, ...(targetId ? { targetId } : {}), message: String(error) }, viewport);
    }
  }
  try {
    const { ids } = await snapshot(page);
    assert(ids.length, 'Missing active room index');
    for (const room of ids) {
      await check(room, 'E_AUTHORED_COVERAGE', async () => {
        await switchRoom(page, room);
        await send(page, { kind: 'inspect' });
        const state = await snapshot(page);
        assert.equal(state.sweep, false, 'Authored camera run used sweep settings');
        if (!state.supportsCornerTurn) assert.equal(state.camera.yawRadians, 0, 'Fixed camera was rotated');
        const angles = report.rooms.find((entry) => entry.viewport === viewport && entry.room === room)?.angles ?? [];
        for (const issue of checkAngles(room, [{ corner: state.camera.corner, probes: state.probes }], state.markers, false)) {
          finding(issue, viewport);
        }
        report.authored.push({
          room, viewport, camera: state.camera, supportsCornerTurn: state.supportsCornerTurn,
          probes: state.probes, canonicalDoors: state.canonicalDoors,
        });
        await check(room, 'E_POINTER', () => checkPointer(page, state));
        for (const door of state.canonicalDoors) {
          await check(room, 'E_DOOR_TAP', () => checkDoorTap(page, room, door, angles), door.id);
        }
        const byDestinationKind = new Map(state.canonicalDoors.map((door) => [door.targetKind, door]));
        for (const door of byDestinationKind.values()) {
          await check(room, 'E_DOOR_WALK', () => checkWalk(page, room, door), door.id);
        }
        console.log(`[${String(viewport.width)} authored] ${room} · ${String(state.canonicalDoors.length)} doorway taps, ${String(byDestinationKind.size)} walks exercised`);
      });
    }
    await check(FRONT, 'E_CONTEXT', () => checkContext(page, FRONT));
    await check('home_living', 'E_RESOURCES', () => checkResources(page));
  } finally {
    const after = await snapshot(page);
    report.lifecycle.push({ viewport, pass: 'authored-camera', assets: after.assets });
    report.browserErrors.push(...[...errors, ...after.errors].map((error) =>
      `${String(viewport.width)}x${String(viewport.height)} ${after.sweep ? 'angle sweep' : 'authored camera'}: ${error}`));
    if (after.disposed === 0) await send(page, { kind: 'dispose' });
    await page.close();
  }
}

let server: Awaited<ReturnType<typeof startHost>> | undefined;
let browser: Browser | undefined;
try {
  server = await startHost();
  report.modelCount = server.modelCount;
  const running = await launch();
  browser = running.browser;
  report.browser = running.browserChannel;
  for (const viewport of questOnly || houseOnly || proofOnly ? [] : VIEWPORTS) {
    if (faultArg) {
      const result = await runFault(browser, server.url, viewport, faultArg, true);
      report.faults.push(result);
      for (const issue of result.matches) finding(issue, viewport);
      if (!result.matches.length) report.failures.push(`Fault ${faultArg} escaped at ${String(viewport.width)}`);
    } else {
      // Run the same production checks in fresh pages on a clean control and
      // each separate planted-copy case, even if full Town coverage finds bugs.
      if (!visual) {
        for (const kind of ['overlap', 'drift'] as const) {
          for (const inject of [false, true]) {
            try {
              const result = await runFault(browser, server.url, viewport, kind, inject);
              report.faults.push(result);
              assert.equal(result.matches.length, inject ? 1 : 0, `${kind} ${inject ? 'fault' : 'control'}`);
            } catch (error) {
              report.failures.push(`${String(viewport.width)} fault proof: ${String(error)}`);
            }
          }
        }
      }
      try {
        await runSweep(browser, server.url, viewport);
      } catch (error) {
        report.failures.push(`${String(viewport.width)} angle sweep: ${String(error)}`);
      }
      try {
        await runAuthored(browser, server.url, viewport);
      } catch (error) {
        report.failures.push(`${String(viewport.width)} authored camera run: ${String(error)}`);
      }
    }
  }
  if (!faultArg && !houseOnly && !proofOnly) {
    try {
      const { runQuest } = await server.loadQuestRun();
      report.quest = await runQuest(browser, server.url, directory, checkpointInput);
    } catch (error) {
      report.failures.push(`Quest run: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    }
  }
  if (!faultArg && !questOnly && !proofOnly) {
    try {
      report.house = await runHouse(browser, server.url, directory);
      report.failures.push(...report.house.failures);
    } catch (error) {
      report.failures.push(`Production HUD: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    }
  }
  if (proofOnly) {
    try {
      report.proof = await runProofPass(browser, server.url, {
        out: directory, starter: server.modelCount > 0, houseBuild: server.houseBuild,
      });
      report.failures.push(...report.proof.failures);
    } catch (error) {
      report.failures.push(`House proof: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    }
  }
  if (!visual && !faultArg && !questOnly && !houseOnly && !proofOnly) {
    // The pure parts of the proof harness (motion track naming, cat legs, camera settling, coverage, selection).
    try {
      const { stdout } = await promisify(execFile)(process.execPath, ['--test', '--test-reporter=tap', 'test/unit/proof-pure.test.ts'], { cwd: join(import.meta.dirname, '..') });
      const passed = Number(/# pass (\d+)/.exec(stdout)?.[1]);
      if (!(passed > 0)) throw new Error(`the unit test run reported no passing tests: ${stdout.slice(-300)}`);
      console.log(`Proof unit tests: ${String(passed)} passed`);
    } catch (error) {
      report.failures.push(`Proof unit tests: ${error instanceof Error ? (error as { stdout?: string }).stdout ?? error.message : String(error)}`);
    }
    // D11: the small proof subset runs with the default test; the full proof is `test:proof`.
    try {
      const ci = await runProofCi(browser, server.url, join(directory, 'proof-ci'));
      report.failures.push(...ci.failures);
    } catch (error) {
      report.failures.push(`House proof subset: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    }
  }
  if (visual && !questOnly && !houseOnly && !proofOnly) {
    report.visual = await reportVisual(browser, directory, shots);
    if (shots.length !== report.rooms.length * CORNERS.length) {
      report.failures.push(`Incomplete visual capture: ${String(shots.length)} PNGs for ${String(report.rooms.length)} rooms`);
    }
  }
  if (!visual && !faultArg && !questOnly && !houseOnly && !proofOnly) {
    report.release = await buildRelease(join(directory, 'release'));
  }
} catch (error) {
  report.failures.push(String(error));
} finally {
  await browser?.close();
  await server?.close();
  // A report carries no path from this machine.
  const here = [process.cwd(), homedir(), tmpdir()];
  await writeFile(join(directory, 'report.json'), scrubJson(report, here) + '\n');
  const failures = [
    ...report.failures, ...report.browserErrors,
    ...report.findings.map(({ code, sceneId, targetId, message }) =>
      `${code} ${sceneId}/${targetId ?? '*'} ${message}`),
  ].map((failure) => scrubPaths(failure, here));
  const houseShots = report.house?.results.filter(({ shot }) => shot).length ?? 0;
  // The proof's own rooms and pictures count too (one boot per mode, profile and room; one picture per measured view).
  const proofRooms = report.proof?.rooms ?? [];
  const proofBoots = new Set(proofRooms.map((run) => `${run.mode}/${run.profile}/${run.room}`)).size;
  const intro = `Town QA ${runId} (${report.mode}): ${String(report.rooms.length + proofBoots)} room boots, ${String(shots.length + houseShots + proofRooms.length)} captures, ${String(report.faults.length)} fault/control runs, ${String(failures.length)} failures`;
  const visualRows = report.visual?.images.map(({ key, file, metrics, flags }) =>
    `| [${key}](${file}) | ${metrics.meanLuma.toFixed(2)} | ${metrics.p5Luma.toFixed(2)}–${metrics.p95Luma.toFixed(2)} | ${flags.join(', ') || '—'} |`) ?? [];
  const markdown = [
    '# Coquí Town QA', '', intro, '', '[Machine report](report.json)', '',
    ...report.house ? [`- [Family House contact sheet](${relative(directory, report.house.sheet)})`] : [],
    ...report.visual?.sheets.map((file) => `- [${file}](${file})`) ?? [],
    ...report.quest?.steps.map(({ stepId, sheet, stateFile }) => `- ${stepId} [Contact sheet](${sheet}) · [Step evidence](${stateFile})`) ?? [],
    '', 'Visual critic sign-off pending independent review.', '',
    '| Frame | Mean luma | P5–P95 luma | Pixel flags |', '|---|---:|---:|---|', ...visualRows,
    '', '## Failures', '', ...failures.map((failure) => `- ${failure}`), '',
  ];
  await writeFile(join(directory, 'report.md'), markdown.join('\n'));
  console.log(intro);
  if (report.proof) {
    console.log(`Proof modes that ran: ${JSON.stringify(report.proof.modes)}${Object.keys(report.proof.notRun).length ? `; not run: ${JSON.stringify(report.proof.notRun)}` : ''}${report.proof.narrowed ? '; NARROWED (debug run, not evidence)' : ''}; ${String(report.proof.findings.length)} recorded findings`);
  }
  console.log(join(directory, 'report.json'));
  if (failures.length) {
    for (const failure of failures) console.error(failure);
    process.exitCode = 1;
  }
}
