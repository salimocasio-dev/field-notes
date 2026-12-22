import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import type { Browser } from 'playwright';
import type { Viewport } from './browser.ts';
import {
  ASSET_MODES, BUDGET_GATED_MODES, CAMERAS, PROFILES, PROOF_BUDGET, PROOF_VIEWPORTS, ROOM_CASES, TAP_SETS,
  type AssetMode, type ProofCamera, type ProofProfile, type RoomCase,
} from './proof-cases.ts';
import { ACTION_CASES, FORCED_CONTROL, runActions, type ActionsResult } from './proof-actions.ts';
import { judgeCoverage, type Coverage } from './proof-coverage.ts';
import { parseSelection } from './proof-select.ts';
import { runIntegrity } from './proof-integrity.ts';
import { runCat, runWaterFlow, type ScenarioResult } from './proof-flows.ts';
import { framingDifferences, runTaps, tapTable, type TapResult } from './proof-taps.ts';
import { command, drainAudits, drainCloseFailures, openProof, read, sameSettledView, settleCamera, waitProof, type PageAudit, type Proof } from './proof-page.ts';
import type { PeakWindow } from './proof-probes.ts';
import { scrubJson } from './proof-scrub.ts';
import { judgePbr, textureEdgeViolations, type PbrReading } from './proof-textures.ts';
import type { CameraReading } from './proof-settle.ts';

export interface ProofFinding { readonly code: string; readonly scope: string; readonly message: string }
export interface ProofOptions {
  readonly out: string;
  readonly starter: boolean;
  readonly houseBuild: boolean;
}

interface Budget { measured: { triangles: number; draws: number; frameTriangles: number; frameDraws: number; window: PeakWindow | null; maxTextureEdge: number; visibleTextureEdge?: number; peakGlbs: number; stagePeakGlbs: number; loaderPeakGlbs: number; pixelRatio: number;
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
  readonly assetCoverage: Coverage;
  readonly appearance: Proof['appearance'];
  readonly hair: Record<string, string[]>;
  readonly occlusionChecked: string[];
  /** The shipped architectural maps on this view: visible meshes that really use one, and the largest edge among them. */
  readonly pbr: { visibleMeshes: number; maxEdge: number };
}

/** The real-time window of drawn frames read before the budget (longer than the room's idle animation period, about 5.4 s on the porch). */
const PEAK_SECONDS = 6;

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
        const step = camera === 'overview' ? 1 : 2;
        await command(page, { kind: 'zoom', step });
        // Measure and photograph only once the camera has stopped, and show both came from that one settled view.
        await settleCamera(page, label, step);
        // The room's own idle animation adds a few draws on some frames: the gate is the largest frame of a still-camera window.
        const peak = await command<PeakWindow>(page, { kind: 'peak', seconds: PEAK_SECONDS });
        // The camera keeps easing during the window; stop it again so the numbers, the probes and the picture are one view.
        const settled = await settleCamera(page, label, step);
        const budget = await command<Budget>(page, { kind: 'probe', name: 'budgets', peak });
        // A page that drew nothing would pass every ceiling: the window must have seen real draws and triangles (a harness failure in every mode).
        if (budget.measured.draws <= 0 || budget.measured.triangles <= 0) record('E_BUDGET_EMPTY', label, `the settled view measured ${String(budget.measured.draws)} draws and ${String(budget.measured.triangles)} triangles, so no budget was actually checked`, true);
        for (const violation of budget.violations) {
          const code = BUDGET_CODES[Object.keys(BUDGET_CODES).find((key) => violation.startsWith(key)) ?? ''] ?? 'E_BUDGET';
          // The story's budgets are hard gates in the overview camera (whole room on screen) for the
          // shipped-art modes; the procedural fallback records them (see BUDGET_GATED_MODES).
          record(code, label, violation, camera === 'overview' && BUDGET_GATED_MODES.includes(mode));
        }
        // The shipped architectural maps, in every mode: each must have been requested, answered, and decode, and the whole-room view must draw with one.
        const pbr = await command<PbrReading>(page, { kind: 'pbr' });
        for (const problem of judgePbr(pbr, camera === 'overview')) record('E_TEXTURE_MISSING', label, problem, true);
        // The 512 px limit over every decoded shipped map (in every mode) and every decoded model's textures (the shipped-art modes gate them).
        const edges = textureEdgeViolations(pbr.decoded, (await read(page)).assets.textureEdges, PROOF_BUDGET.maxTextureEdge);
        for (const problem of edges.maps) record('E_BUDGET_TEXTURE', label, problem, camera === 'overview');
        for (const problem of edges.models) record('E_BUDGET_TEXTURE', label, problem, camera === 'overview' && BUDGET_GATED_MODES.includes(mode));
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
        const after = await command<CameraReading>(page, { kind: 'camera' });
        const again = await command<Budget>(page, { kind: 'probe', name: 'budgets' });
        if (!sameSettledView(settled, after)) record('E_CAMERA_UNSETTLED', label, `the camera moved between the budget probe and the screenshot: ${JSON.stringify(settled)} then ${JSON.stringify(after)}`, true);
        // The frame in the picture must be one the window measured.
        if (again.measured.frameDraws < peak.minDraws || again.measured.frameDraws > peak.maxDraws || again.measured.frameTriangles < peak.minTriangles || again.measured.frameTriangles > peak.maxTriangles) {
          record('E_CAMERA_UNSETTLED', label, `the frame at the screenshot (${String(again.measured.frameDraws)} draws, ${String(again.measured.frameTriangles)} triangles) is outside the measured window (draws ${String(peak.minDraws)}-${String(peak.maxDraws)}, triangles ${String(peak.minTriangles)}-${String(peak.maxTriangles)})`, true);
        }
        const state = await read(page);
        const lightingStats = Object.fromEntries(Object.entries(lighting).filter(([key]) => key !== 'findings')) as Omit<Lighting, 'findings'>;
        runs.push({
          mode, profile, room: room.room, viewport, camera, shot, lighting: lightingStats,
          // maxTextureEdge is the largest texture the room decoded (maps and models); visibleTextureEdge only what visible materials hold.
          budget: { ...budget.measured, visibleTextureEdge: budget.measured.maxTextureEdge, maxTextureEdge: Math.max(budget.measured.maxTextureEdge, edges.maxEdge) },
          coverage, assets: state.assets, assetCoverage: judgeCoverage(state.assets, mode), appearance: state.appearance, hair: duplicates.hair,
          occlusionChecked: occlusion.checked, pbr: { visibleMeshes: pbr.visibleMeshes, maxEdge: pbr.maxEdge },
        });
      }
    }
  } finally {
    await page.close();
  }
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

type Scenario = 's1' | 's2' | 's3' | 's4' | 's5' | 's6';
const SCENARIOS: readonly Scenario[] = ['s1', 's2', 's3', 's4', 's5', 's6'];

/** The per-room budget table of the settled views: the overview maxima, and the min and max over every view. */
export function budgetTable(rooms: readonly RoomRun[]) {
  const table: Record<string, Record<string, { overview: { triangles: number; draws: number }; all: { minTriangles: number; maxTriangles: number; minDraws: number; maxDraws: number }; views: number }>> = {};
  for (const run of rooms) {
    const row = ((table[run.mode] ??= {})[run.room] ??= { overview: { triangles: 0, draws: 0 }, all: { minTriangles: Infinity, maxTriangles: 0, minDraws: Infinity, maxDraws: 0 }, views: 0 });
    row.views += 1;
    row.all.minTriangles = Math.min(row.all.minTriangles, run.budget.triangles); row.all.maxTriangles = Math.max(row.all.maxTriangles, run.budget.triangles);
    row.all.minDraws = Math.min(row.all.minDraws, run.budget.draws); row.all.maxDraws = Math.max(row.all.maxDraws, run.budget.draws);
    if (run.camera === 'overview') {
      row.overview.triangles = Math.max(row.overview.triangles, run.budget.triangles);
      row.overview.draws = Math.max(row.overview.draws, run.budget.draws);
    }
  }
  return table;
}

export async function runProofPass(browser: Browser, base: string, options: ProofOptions) {
  const chosen = parseSelection(process.env['COQUI_PROOF_ONLY'], process.env['COQUI_PROOF_CASES'], {
    scenarios: SCENARIOS, modes: ASSET_MODES, profiles: PROFILES, rooms: ROOM_CASES.map((entry) => entry.key), cases: ACTION_CASES.map((entry) => entry.id),
  });
  // Either filter, or a forced motion control, makes the run a debugging aid.
  const narrowed = chosen.narrowed || FORCED_CONTROL !== undefined;
  const selectedRooms = ROOM_CASES.filter((entry) => chosen.rooms.includes(entry.key));
  const available: Record<AssetMode, string | null> = {
    procedural: null,
    starter: options.starter ? null : 'not run: COQUI_QA_MODELS has no models',
    enhanced: options.houseBuild ? null : 'not run: COQUI_HOUSE_TEST_BUILD unset',
  };
  const findings: ProofFinding[] = [];
  const failures: string[] = chosen.unknown.map((token) => `COQUI_PROOF_ONLY token "${token}" names no scenario, mode, profile or room`);
  failures.push(...chosen.unknownCases.map((id) => `COQUI_PROOF_CASES id "${id}" names no S6 case (known: ${ACTION_CASES.map((entry) => entry.id).join(', ')})`));
  const rooms: RoomRun[] = [];
  const scenarios: ScenarioResult[] = [];
  const sheets: string[] = [];
  const actions: (ActionsResult & { mode: AssetMode })[] = [];
  const taps: (TapResult & { mode: AssetMode; profile: ProofProfile; framingSpread?: unknown })[] = [];
  // What actually executed (a mode is reported only when a scenario really ran in it).
  const executed: Record<AssetMode, string[]> = { procedural: [], starter: [], enhanced: [] };
  const notRun: Record<string, string> = {};
  const audits: (PageAudit & { scenario: string })[] = [];
  // Whatever every closed page owes (no stage or page error, a sound action stream) joins the failures, once per exact text.
  const collect = (scenario: string) => {
    for (const audit of drainAudits()) audits.push({ ...audit, scenario });
    for (const failure of drainCloseFailures()) if (!failures.includes(failure)) failures.push(failure);
  };
  await mkdir(join(options.out, 'shots'), { recursive: true });
  for (const mode of chosen.modes) {
    const reason = available[mode];
    if (reason !== null) { notRun[mode] = reason; continue; }
    if (chosen.scenarios.includes('s3')) {
      for (const profile of chosen.profiles) {
        for (const room of selectedRooms) {
          try {
            executed[mode].push(`s3/${profile}/${room.key}`);
            await runRoom(browser, base, mode, profile, room, options.out, findings, failures, rooms);
            console.log(`Proof S3: ${mode}/${profile}/${room.key} inspected at ${PROOF_VIEWPORTS.map(({ width }) => String(width)).join(', ')} (overview + follow)`);
          } catch (error) {
            failures.push(`S3 ${mode}/${profile}/${room.key}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
          }
          collect('s3');
        }
      }
      for (const profile of chosen.profiles) {
        const file = await writeSheet(browser, options.out, mode, profile, rooms).catch((error: unknown) => {
          failures.push(`contact sheet ${mode}/${profile}: ${String(error)}`);
          return null;
        });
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
          executed[mode].push(`s5/${profile}`);
          // A narrowed (debug) run taps the CI subset only.
          const result = await runTaps(browser, base, mode, profile, full && !narrowed ? {} : {
            viewports: [PROOF_VIEWPORTS[1]], cameras: ['follow'], framing: full && !narrowed,
            sets: TAP_SETS.filter((set) => selectedRooms.some((room) => room.key === set.room)) });
          taps.push({ mode, profile, ...result, framingSpread: framingDifferences(result.framing) });
          for (const item of result.findings) findings.push({ code: item.code, scope: `S5/${mode}/${profile}/${item.scope}`, message: item.message });
          failures.push(...result.failures.map((failure) => `S5/${mode}/${profile}: ${failure}`));
          console.log(`Proof S5 (${mode}/${profile}): ${String(result.rows.length)} taps, ${String(result.findings.length)} findings, ${result.failures.length ? 'FAILED' : 'ok'}`);
          for (const line of tapTable(result.rows)) console.log(`  ${line}`);
          for (const group of framingDifferences(result.framing)) console.log(`  framing ${group.group} from ${group.origins.join(',')}: ${group.comparable ? JSON.stringify(group.spread) : 'fewer than two origins, nothing to compare'}`);
        } catch (error) {
          failures.push(`S5 ${mode}/${profile}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
        }
        collect('s5');
      }
    }
    if (chosen.scenarios.includes('s6') && mode !== 'starter') {
      try {
        const result = await runActions(browser, base, mode, options.out, chosen.cases ?? undefined);
        // S6 counts as run only when at least one eligible case ran in this mode (control cases are enhanced-only).
        if (result.rows.length > 0) executed[mode].push('s6');
        actions.push({ mode, ...result });
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `S6/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `S6/${mode}: ${failure}`));
        console.log(`Proof S6 (${mode}): ${result.failures.length ? 'FAILED' : 'ok'}`);
        for (const row of result.rows) console.log(`  ${row.case}#${String(row.input)} ${row.step} -> ${String(row.nextStep)} | ${row.action} | tap ${row.tap} | ${JSON.stringify(row.events)} | motion ${row.motion.join(',') || '-'} | ${row.binding.join('; ') || 'no motion bound'} | contacts ${row.contactSeconds.join('; ') || '-'} | ${row.result}`);
      } catch (error) {
        failures.push(`s6 ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
      collect('s6');
    }
    if (chosen.scenarios.includes('s4')) {
      try {
        executed[mode].push('s4');
        const result = await runIntegrity(browser, base, mode, { ci: false });
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `S4/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `S4/${mode}: ${failure}`));
        console.log(`Proof S4 (${mode}): ${result.failures.length ? 'FAILED' : 'ok'} ${JSON.stringify(result.evidence)}`);
      } catch (error) {
        failures.push(`s4 ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
      collect('s4');
    }
    for (const [id, flow] of [['s1', runWaterFlow], ['s2', runCat]] as const) {
      if (!chosen.scenarios.includes(id)) continue;
      try {
        executed[mode].push(id);
        const result = await flow(browser, base, mode, options.out);
        scenarios.push(result);
        for (const item of result.findings) findings.push({ code: item.code, scope: `${result.scenario}/${mode}`, message: item.message });
        failures.push(...result.failures.map((failure) => `${result.scenario}/${mode}: ${failure}`));
        console.log(`Proof ${result.scenario} (${mode}): ${result.failures.length ? 'FAILED' : 'ok'} ${JSON.stringify(result.evidence)}`);
      } catch (error) {
        failures.push(`${id} ${mode}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      }
      collect(id);
    }
  }
  // Coverage of every starter and enhanced page, whichever scenario opened it: a gap anywhere is a failure.
  const folded = new Map<string, { code: string; message: string; scopes: string[] }>();
  const modeGaps: Record<string, number> = {};
  for (const audit of audits) {
    if (audit.unreadable !== null) {
      failures.push(`E_PAGE_AUDIT_UNREADABLE ${audit.scope}: could not read the page's models when it closed: ${audit.unreadable}`);
      modeGaps[audit.mode] = (modeGaps[audit.mode] ?? 0) + 1;
      continue;
    }
    for (const gap of audit.coverage?.gaps ?? []) {
      const entry = folded.get(`${gap.code}|${gap.message}`) ?? { code: gap.code, message: gap.message, scopes: [] };
      entry.scopes.push(audit.scope);
      folded.set(`${gap.code}|${gap.message}`, entry);
      modeGaps[audit.mode] = (modeGaps[audit.mode] ?? 0) + 1;
    }
  }
  for (const entry of folded.values()) failures.push(`${entry.code} ${entry.scopes[0] ?? ''}${entry.scopes.length > 1 ? ` (+${String(entry.scopes.length - 1)} more pages)` : ''}: ${entry.message}`);
  const modes: Record<string, string> = {};
  for (const mode of ASSET_MODES) {
    if (executed[mode].length === 0) { if (chosen.modes.includes(mode)) notRun[mode] ??= 'selected, but no scenario ran in it'; continue; }
    const judged = audits.filter((audit) => audit.mode === mode && audit.coverage !== null);
    const decodedAny = judged.some((audit) => (audit.coverage?.decoded ?? 0) > 0);
    modes[mode] = mode === 'procedural' ? 'run'
      : (modeGaps[mode] ?? 0) > 0 ? `incomplete: ${String(modeGaps[mode])} coverage gaps`
        : !decodedAny ? 'incomplete: no page decoded a requested model' : 'run';
    if (mode === 'starter' && modes[mode] !== 'run') failures.push(`E_STARTER_INCOMPLETE the starter pass is ${modes[mode]}, not run`);
  }
  if (Object.keys(modes).length === 0) failures.push(`The selection ran nothing (selected modes ${chosen.modes.join(',')}; ${Object.entries(notRun).map(([mode, why]) => `${mode} ${why}`).join('; ') || 'every selected scenario skipped'})`);
  const coverage = audits.map((audit) => ({ scope: audit.scope, scenario: audit.scenario, mode: audit.mode, ...audit.coverage ? { state: audit.coverage.state, requested: audit.coverage.requested, decoded: audit.coverage.decoded, missing: audit.coverage.missing, failed: audit.coverage.failed, neverDecoded: audit.coverage.neverDecoded } : { state: 'unreadable' } }));
  const report = { modes, notRun, executed, narrowed, sheets, rooms, budgets: budgetTable(rooms), coverage, scenarios, taps, actions, findings, failures };
  await writeFile(join(options.out, 'proof-report.json'), scrubJson(report, [process.cwd(), homedir(), tmpdir()]) + '\n');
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
    drainAudits();
    for (const failure of drainCloseFailures()) if (!failures.includes(failure)) failures.push(failure);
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
  drainAudits();
  for (const failure of drainCloseFailures()) if (!failures.includes(failure)) failures.push(failure);
  const seconds = Math.round((Date.now() - started) / 1000);
  const report = { subset: 'procedural/a/390x844', seconds, timings, scenarios: results, taps, findings, failures };
  await writeFile(join(out, 'proof-ci-report.json'), scrubJson(report, [process.cwd(), homedir(), tmpdir()]) + '\n');
  console.log(`Proof CI subset: ${String(seconds)} s ${JSON.stringify(timings)}; ${String(findings.length)} recorded findings; ${failures.length ? 'FAILED' : 'ok'}`);
  return report;
}
