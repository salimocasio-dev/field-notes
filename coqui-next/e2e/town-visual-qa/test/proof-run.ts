import assert from 'node:assert/strict';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Browser } from 'playwright';
import { settle, type Viewport } from './browser.ts';
import {
  ASSET_MODES, BUDGET_GATED_MODES, CAMERAS, PROFILES, PROOF_VIEWPORTS, ROOM_CASES, TAP_SETS,
  type AssetMode, type ProofCamera, type ProofProfile, type RoomCase,
} from './proof-cases.ts';
import { runActions, type ActionsResult } from './proof-actions.ts';
import { runIntegrity } from './proof-integrity.ts';
import { runCat, runWaterFlow, type ScenarioResult } from './proof-flows.ts';
import { framingDifferences, runTaps, tapTable, type TapResult } from './proof-taps.ts';
import { command, openProof, read, waitProof, type Proof } from './proof-page.ts';

export interface ProofFinding { readonly code: string; readonly scope: string; readonly message: string }
export interface ProofOptions {
  readonly out: string;
  readonly starter: boolean;
  readonly houseBuild: boolean;
}

interface Budget { measured: { triangles: number; draws: number; maxTextureEdge: number; peakGlbs: number; stagePeakGlbs: number; loaderPeakGlbs: number; pixelRatio: number;
  devicePixelRatio: number; geometries: number; textures: number; fps: number }; violations: string[] }
interface Coded { findings: { code: string; message: string }[] }
interface Lighting extends Coded { mean: number; p5: number; p50: number; p95: number; black: number; white: number }
interface Layout extends Coded { errors: string[] }
interface Occlusion extends Coded { checked: string[] }
interface Duplicates extends Coded { hair: Record<string, string[]>; rendered: Record<string, number> }

export interface RoomRun {
  readonly mode: AssetMode;
  readonly profile: ProofProfile;
  readonly room: string;
  readonly viewport: Viewport;
  readonly camera: ProofCamera;
  readonly shot: string;
  readonly budget: Budget['measured'];
  readonly lighting: Omit<Lighting, 'findings'>;
  readonly coverage: { visible: number; total: number };
  readonly assets: Proof['assets'];
  readonly appearance: Proof['appearance'];
  readonly hair: Record<string, string[]>;
  readonly occlusionChecked: string[];
}

const BUDGET_CODES: Record<string, string> = {
  triangles: 'E_BUDGET_TRIANGLES', 'draw calls': 'E_BUDGET_DRAWS', 'texture edge': 'E_BUDGET_TEXTURE',
  'peak GLB loads': 'E_BUDGET_GLB_LOADS', 'pixel ratio': 'E_BUDGET_PIXEL_RATIO',
};

async function runRoom(browser: Browser, base: string, mode: AssetMode, profile: ProofProfile, room: RoomCase,
  out: string, findings: ProofFinding[], failures: string[], runs: RoomRun[]) {
  const start = PROOF_VIEWPORTS[0];
  const scope = `${mode}/${profile}/${room.key}`;
  const { page, errors } = await openProof(browser, base, scope, { room: room.key, profile, assets: mode, camera: 'follow' }, start);
  const record = (code: string, scopeLabel: string, message: string, hard = false) => {
    if (hard) failures.push(`${code} ${scopeLabel}: ${message}`);
    else findings.push({ code, scope: scopeLabel, message });
  };
  try {
    for (const viewport of PROOF_VIEWPORTS) {
      await page.setViewportSize(viewport);
      await waitProof(page, scope, viewport, errors);
      for (const camera of CAMERAS) {
        const label = `${scope}/${String(viewport.width)}/${camera}`;
        await command(page, { kind: 'zoom', step: camera === 'overview' ? 1 : 2 });
        await settle(page, 3);
        const budget = await command<Budget>(page, { kind: 'probe', name: 'budgets' });
        for (const violation of budget.violations) {
          const code = BUDGET_CODES[Object.keys(BUDGET_CODES).find((key) => violation.startsWith(key)) ?? ''] ?? 'E_BUDGET';
          // The story's budgets are hard gates in the overview camera (whole room on screen) for the
          // shipped-art modes; the procedural fallback records them (see BUDGET_GATED_MODES).
          record(code, label, violation, camera === 'overview' && BUDGET_GATED_MODES.includes(mode));
        }
        const duplicates = await command<Duplicates>(page, { kind: 'probe', name: 'duplicates' });
        if (mode === 'enhanced') {
          // The companion mother where she is not a scene npc resolves to the starter skirt body plus a separate hair piece.
          for (const id of ['mama', 'mami']) {
            const pieces = duplicates.hair[id];
            if (pieces?.length) {
              record('E_COMPANION_NOT_DRESSED', label, `${id} is drawn from the starter body with separate hair (${pieces.join(', ')}) instead of the dressed house_mami`);
            }
          }
        }
        const people = await command<{ actor: string; fraction: number; hiders: Record<string, number> }[]>(page, { kind: 'visibility', actors: ['player'] });
        for (const person of people) {
          if (person.fraction < 0.5) record('E_PLAYER_HIDDEN', label, `the kid is ${String(Math.round(person.fraction * 100))}% visible at entry, hidden by ${JSON.stringify(person.hiders)}`);
        }
        const occlusion = await command<Occlusion>(page, { kind: 'probe', name: 'occlusion' });
        const layout = await command<Layout>(page, { kind: 'probe', name: 'layout' });
        const lighting = await command<Lighting>(page, { kind: 'probe', name: 'lighting' });
        const coverage = await command<{ visible: number; total: number }>(page, { kind: 'coverage' });
        for (const issue of layout.errors) record('E_SPATIAL', label, issue, true);
        for (const group of [duplicates, occlusion, layout, lighting]) {
          for (const found of group.findings) record(found.code, label, found.message);
        }
        const shot = `${mode}-${profile}-${room.key}-${String(viewport.width)}-${camera}.png`;
        await mkdir(join(out, 'shots'), { recursive: true });
        await page.screenshot({ path: join(out, 'shots', shot), scale: 'css' });
        const state = await read(page);
        assert.deepEqual(state.errors, [], `${label} stage errors`);
        const lightingStats = Object.fromEntries(Object.entries(lighting).filter(([key]) => key !== 'findings')) as Omit<Lighting, 'findings'>;
        runs.push({
          mode, profile, room: room.room, viewport, camera, shot, budget: budget.measured, lighting: lightingStats,
          coverage, assets: state.assets, appearance: state.appearance, hair: duplicates.hair,
          occlusionChecked: occlusion.checked,
        });
        if (camera === 'overview' && viewport === PROOF_VIEWPORTS[PROOF_VIEWPORTS.length - 1]) {
          gateDecodes(state.assets, mode, label, record);
        }
      }
    }
    assert.deepEqual(errors, [], `${scope} browser errors`);
  } finally {
    await page.close();
  }
}

function gateDecodes(assets: Proof['assets'], mode: AssetMode, label: string,
  record: (code: string, scope: string, message: string, hard?: boolean) => void) {
  if (mode !== 'enhanced') return;
  // In the enhanced pass a procedural fallback, a failed decode or a model that never decoded is a failure (D4).
  if (assets.missing.length) record('E_ENHANCED_FALLBACK', label, `procedural fallback for ${assets.missing.join(', ')}`, true);
  if (assets.failed.length) record('E_DECODE_FAILED', label, `failed decodes: ${assets.failed.join(', ')}`, true);
  if (assets.notDecodedExpected.length) {
    record('E_EXPECTED_NOT_DECODED', label, `expected models never decoded: ${assets.notDecodedExpected.join(', ')}`, true);
  }
  if (assets.notMeshopt.length) record('E_NOT_MESHOPT', label, `decoded without Meshopt: ${assets.notMeshopt.join(', ')}`, true);
}

/** One contact sheet per mode and profile: every room, 390 px, overview camera. */
async function writeSheet(browser: Browser, out: string, mode: AssetMode, profile: ProofProfile, runs: readonly RoomRun[]) {
  const panels = runs.filter((run) => run.mode === mode && run.profile === profile && run.camera === 'overview' &&
    run.viewport.width === 390);
  if (!panels.length) return null;
  const frames = await Promise.all(panels.map(async ({ room, shot }) => ({
    label: room.replace('family_house_', ''), png: (await readFile(join(out, 'shots', shot))).toString('base64'),
  })));
  const page = await browser.newPage();
  try {
    const png = await page.evaluate(async (items) => {
      const canvas = document.createElement('canvas');
      const ctx = canvas.getContext('2d');
      if (!ctx) throw new Error('Missing canvas compositor');
      const gutter = 16;
      const label = 44;
      const first = new Image();
      first.src = `data:image/png;base64,${items[0]?.png ?? ''}`;
      await first.decode();
      const w = first.naturalWidth;
      const h = first.naturalHeight;
      canvas.width = 3 * (w + gutter) + gutter;
      canvas.height = Math.ceil(items.length / 3) * (h + label + gutter) + gutter;
      ctx.fillStyle = '#0c1824';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      for (const [i, frame] of items.entries()) {
        const image = new Image();
        image.src = `data:image/png;base64,${frame.png}`;
        await image.decode();
        const x = gutter + i % 3 * (w + gutter);
        const y = gutter + Math.floor(i / 3) * (h + label + gutter);
        ctx.font = 'bold 20px system-ui';
        ctx.fillStyle = '#f1f6fb';
        ctx.fillText(frame.label, x, y + 27);
        ctx.drawImage(image, x, y + label);
      }
      return canvas.toDataURL('image/png').split(',')[1] ?? '';
    }, frames);
    const file = `contact-sheet-${mode}-${profile}.png`;
    await writeFile(join(out, file), Buffer.from(png, 'base64'));
    return file;
  } finally {
    await page.close();
  }
}

/**
 * Development filter: COQUI_PROOF_ONLY="s1,enhanced,front,a" narrows a run. Tokens are scenario ids
 * (s1, s2, s3), asset modes, profiles (a, b) and room keys; a category with no token runs in full.
 * A narrowed run is a debugging aid, never the evidence for the story.
 */
function selection() {
  const tokens = new Set((process.env['COQUI_PROOF_ONLY'] ?? '').split(',').map((token) => token.trim()).filter(Boolean));
  const pickFrom = <T extends string>(all: readonly T[]) => {
    const chosen = all.filter((entry) => tokens.has(entry));
    return chosen.length ? chosen : all;
  };
  return {
    narrowed: tokens.size > 0,
    scenarios: pickFrom(['s1', 's2', 's3', 's4', 's5', 's6'] as const),
    modes: pickFrom(ASSET_MODES), profiles: pickFrom(PROFILES),
    rooms: ROOM_CASES.filter((entry) => !tokens.size || ![...tokens].some((token) => ROOM_CASES.some((room) => room.key === token)) || tokens.has(entry.key)),
  };
}

export async function runProofPass(browser: Browser, base: string, options: ProofOptions) {
  const chosen = selection();
  const modes: Record<AssetMode, string> = {
    procedural: 'run',
    starter: options.starter ? 'run' : 'not run: COQUI_QA_MODELS has no starter models',
    enhanced: options.houseBuild ? 'run' : 'not run: COQUI_HOUSE_TEST_BUILD unset',
  };
  const findings: ProofFinding[] = [];
  const failures: string[] = [];
  const rooms: RoomRun[] = [];
  const scenarios: ScenarioResult[] = [];
  const sheets: string[] = [];
  const actions: (ActionsResult & { mode: AssetMode })[] = [];
  const taps: (TapResult & { mode: AssetMode; profile: ProofProfile; framingSpread?: unknown })[] = [];
  await mkdir(join(options.out, 'shots'), { recursive: true });
  for (const mode of chosen.modes) {
    if (modes[mode] !== 'run') continue;
    if (chosen.scenarios.includes('s3')) {
      for (const profile of chosen.profiles) {
        for (const room of chosen.rooms) {
          try {
            await runRoom(browser, base, mode, profile, room, options.out, findings, failures, rooms);
            console.log(`Proof S3: ${mode}/${profile}/${room.key} inspected at ${PROOF_VIEWPORTS.map(({ width }) => String(width)).join(', ')} (overview + follow)`);
          } catch (error) {
            failures.push(`S3 ${mode}/${profile}/${room.key}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
          }
        }
      }
    }
    if (chosen.scenarios.includes('s3')) {
      for (const profile of chosen.profiles) {
        const file = await writeSheet(browser, options.out, mode, profile, rooms).catch(() => null);
        if (file) sheets.push(file);
      }
    }
    if (chosen.scenarios.includes('s5')) {
      // Profile a runs in full. Profile b changes only the kid's own body, so it is tapped once, in the
      // enhanced pass (where the dressed bodies are drawn), on the follow camera at 390x844.
      for (const profile of chosen.profiles) {
        const full = profile === 'a';
        if (!full && mode !== 'enhanced') continue;
        try {
          // A narrowed (debug) run taps the CI subset only.
          const result = await runTaps(browser, base, mode, profile, full && !chosen.narrowed ? {} : {
            viewports: [PROOF_VIEWPORTS[1]], cameras: ['follow'], framing: full && !chosen.narrowed,
            sets: TAP_SETS.filter((set) => chosen.rooms.some((room) => room.key === set.room)) });
          taps.push({ mode, profile, ...result, framingSpread: framingDifferences(result.framing) });
          for (const item of result.findings) findings.push({ code: item.code, scope: `S5/${mode}/${profile}/${item.scope}`, message: item.message });
          failures.push(...result.failures.map((failure) => `S5/${mode}/${profile}: ${failure}`));
          console.log(`Proof S5 (${mode}/${profile}): ${String(result.rows.length)} taps, ${String(result.findings.length)} findings, ${result.failures.length ? 'FAILED' : 'ok'}`);
          for (const line of tapTable(result.rows)) console.log(`  ${line}`);
          for (const group of framingDifferences(result.framing)) console.log(`  framing ${group.group} from ${group.origins.join(',')}: ${JSON.stringify(group.spread)}`);
        } catch (error) {
          failures.push(`S5 ${mode}/${profile}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
        }
      }
    }
    if (chosen.scenarios.includes('s6') && mode !== 'starter') {
      try {
        const cases = process.env['COQUI_PROOF_CASES']?.split(',').filter(Boolean);
        const result = await runActions(browser, base, mode, options.out, cases?.length ? cases : undefined);
        actions.push({ mode, ...result });
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `S6/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `S6/${mode}: ${failure}`));
        console.log(`Proof S6 (${mode}): ${result.failures.length ? 'FAILED' : 'ok'}`);
        for (const row of result.rows) console.log(`  ${row.case}#${String(row.input)} ${row.step} -> ${String(row.nextStep)} | ${row.action} | tap ${row.tap} | ${JSON.stringify(row.events)} | motion ${row.motion.join(',') || '-'} | ${row.result}`);
      } catch (error) {
        failures.push(`s6 ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
    }
    if (chosen.scenarios.includes('s4')) {
      try {
        const result = await runIntegrity(browser, base, mode, { ci: false });
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `S4/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `S4/${mode}: ${failure}`));
        console.log(`Proof S4 (${mode}): ${result.failures.length ? 'FAILED' : 'ok'} ${JSON.stringify(result.evidence)}`);
      } catch (error) {
        failures.push(`s4 ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
    }
    for (const [id, flow] of [['s1', runWaterFlow], ['s2', runCat]] as const) {
      if (!chosen.scenarios.includes(id)) continue;
      try {
        const result = await flow(browser, base, mode, options.out);
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `${result.scenario}/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `${result.scenario}/${mode}: ${failure}`));
        console.log(`Proof ${result.scenario} (${mode}): ${result.failures.length ? 'FAILED' : 'ok'} ${JSON.stringify(result.evidence)}`);
      } catch (error) {
        failures.push(`${id} ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
    }
  }
  const report = { modes, narrowed: chosen.narrowed, sheets, rooms, scenarios, taps, actions, findings, failures };
  await writeFile(join(options.out, 'proof-report.json'), JSON.stringify(report, null, 2) + '\n');
  return report;
}

/**
 * The small subset the default `test` runs (D11): the procedural fallback, profile a, 390x844 only.
 * S1, S4 and the follow-camera taps of every named target. Budgets are recorded by the full proof,
 * not here. Evidence stays in the run directory.
 */
export async function runProofCi(browser: Browser, base: string, out: string) {
  const failures: string[] = [];
  const findings: ProofFinding[] = [];
  const started = Date.now();
  await mkdir(join(out, 'shots'), { recursive: true });
  const timings: Record<string, number> = {};
  const timed = async <T,>(name: string, body: () => Promise<T>) => {
    const at = Date.now();
    try { return await body(); } finally { timings[name] = Math.round((Date.now() - at) / 1000); }
  };
  const results: ScenarioResult[] = [];
  for (const [name, run] of [
    ['S1', () => runWaterFlow(browser, base, 'procedural', out)],
    ['S4', () => runIntegrity(browser, base, 'procedural', { ci: true })],
    ['S6', () => runActions(browser, base, 'procedural', out, ['glass-up-and-down'])],
  ] as const) {
    try {
      const result = await timed(name, run);
      results.push(result);
      failures.push(...result.failures.map((failure) => `${name}: ${failure}`));
      for (const item of result.findings) findings.push({ code: item.code, scope: name, message: item.message });
    } catch (error) {
      failures.push(`${name}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    }
  }
  let taps: TapResult | null = null;
  try {
    taps = await timed('S5', () => runTaps(browser, base, 'procedural', 'a', { viewports: [PROOF_VIEWPORTS[1]], cameras: ['follow'], framing: false, glass: false }));
    failures.push(...taps.failures.map((failure) => `S5: ${failure}`));
    for (const item of taps.findings) findings.push({ code: item.code, scope: `S5/${item.scope}`, message: item.message });
    if (taps.rows.length < TAP_SETS.reduce((total, set) => total + set.targets.length, 0)) {
      failures.push(`S5: only ${String(taps.rows.length)} tap rows were measured`);
    }
  } catch (error) {
    failures.push(`S5: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
  }
  const seconds = Math.round((Date.now() - started) / 1000);
  const report = { subset: 'procedural/a/390x844', seconds, timings, scenarios: results, taps, findings, failures };
  await writeFile(join(out, 'proof-ci-report.json'), JSON.stringify(report, null, 2) + '\n');
  console.log(`Proof CI subset: ${String(seconds)} s ${JSON.stringify(timings)}; ${String(findings.length)} recorded findings; ${failures.length ? 'FAILED' : 'ok'}`);
  return report;
}
