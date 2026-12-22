// S5 and D7 drivers: taps on real room props, the usable tap area, the cropped doors, and the framing
// when the living room is entered from each neighbour. Misses and misdirections are recorded as
// findings for the stage owner; only a harness failure (page error, probe crash) fails the run.
import { errors as playwrightErrors, type Browser, type Page } from 'playwright';
import type { Viewport } from './browser.ts';
import { FLOW_STATES, PROOF_VIEWPORTS, TAP_SETS, type AssetMode, type ProofCamera, type ProofProfile,
  type TapSet } from './proof-cases.ts';
import { command, openProof, read, settleCamera } from './proof-page.ts';
import type { Finding, TapMeasure } from './proof-probes.ts';

export type Glass = 'none' | 'story' | 'save' | 'action';

export interface TapRow {
  readonly set: string;
  readonly viewport: string;
  readonly camera: ProofCamera;
  /** `entry`: the pose the stage gives on entering, the player not moved. `approach`: the player at the stage's approach for the target. */
  readonly placement: 'entry' | 'approach';
  /** How the glass is in the kid's hand: not at all, by the story's own step, by the save, or by the stage's restore action. */
  readonly glass: Glass;
  readonly target: string;
  readonly error: string | null;
  readonly approach: { spotId: string | null; point: { x: number; y: number } } | null;
  readonly measure: TapMeasure | null;
  readonly playerSteals: number;
  readonly glassSteals: number;
  readonly player: { x: number; y: number; visible: boolean } | null;
  readonly cameraState: unknown;
  /** Who owned each glass prop on the stage when this row was measured (null for a prop nobody holds; null for the whole field when no glass is in play). */
  readonly glassOwner: Record<string, string | null> | null;
}

export interface TapResult {
  readonly rows: TapRow[];
  readonly framing: unknown[];
  readonly findings: (Finding & { scope: string })[];
  readonly failures: string[];
}

interface Raw {
  request: { kind: string; id: string };
  error?: string;
  approach?: { point: { x: number; y: number }; spotId: string | null } | null;
  measure?: TapMeasure;
  camera?: unknown;
  player?: { x: number; y: number; visible: boolean } | null;
}

const key = (viewport: Viewport) => `${String(viewport.width)}x${String(viewport.height)}`;
const hits = (edges: NonNullable<TapMeasure['edges']>) => (['left', 'right', 'top', 'bottom'] as const).filter((side) => edges[side]);
const GLASS_IDS = ['ta_fh_front_drinking_glass', 'front_drinking_glass', 'porch_chair_empty_glass', 'item_drinking_glass', 'living_empty_glass'];

function judge(row: TapRow, findings: TapResult['findings']) {
  const scope = `${row.set}/${row.viewport}/${row.camera}/${row.placement}/glass-${row.glass}/${row.target}`;
  const add = (code: string, message: string) => findings.push({ code, message, scope });
  if (row.error) {
    add(/is not in|no prop|not interactive/.test(row.error) ? 'E_TARGET_MISSING' : 'E_NO_APPROACH', row.error);
    return;
  }
  const { measure } = row;
  if (!measure) return;
  if (!measure.onScreen) { add('E_TAP_OFFSCREEN', `${measure.target} is not on screen (${row.placement})`); return; }
  if (!measure.centre?.hit) {
    add('E_TAP_CENTRE_MISS', `centre picks ${String(measure.centre?.pick)} (accepted ${measure.expected}); usable ${String(measure.usableArea)} px2; stealers ${JSON.stringify(measure.stealers)}`);
  }
  if (measure.usableArea === 0) add('E_TAP_NO_AREA', `${measure.target} has no tappable pixel inside its bounds (+12 px)`);
  if (measure.covered > 0) add('E_TAP_COVERED', `${String(measure.covered)} px2 of ${measure.target} sit under the HUD`);
}

function rowsFrom(raw: Raw[], set: TapSet, viewport: Viewport, camera: ProofCamera, placement: 'entry' | 'approach', glass: Glass, glassOwner: Record<string, string | null> | null): TapRow[] {
  return raw.map((item) => {
    const stealers = item.measure?.stealers ?? {};
    return {
      set: set.id, viewport: key(viewport), camera, placement, glass, target: `${item.request.kind}:${item.request.id}`,
      error: item.error ?? null, approach: item.approach ?? null, measure: item.measure ?? null,
      playerSteals: stealers['actor:player'] ?? 0,
      glassSteals: Object.entries(stealers).filter(([name]) => /glass|vaso/i.test(name)).reduce((sum, [, count]) => sum + count, 0),
      player: item.player ?? null, cameraState: item.camera ?? null, glassOwner,
    };
  });
}

/** Attaches the glass the way a restored save does and proves the stage shows it in the kid's hand. */
async function attachGlass(page: Page, scope: string, failures: string[]): Promise<Glass | null> {
  const owner = () => command<Record<string, string | null>>(page, { kind: 'heldOwner', ids: GLASS_IDS });
  const held = async () => Object.values(await owner()).includes('player');
  const wait = async () => {
    for (let attempt = 0; attempt < 40; attempt += 1) {
      if (await held()) return true;
      await page.waitForTimeout(250);
    }
    return false;
  };
  if (await wait()) return 'save';
  // The save alone did not put the glass in the stage's hand: ask the stage the way its own restore does.
  await command(page, { kind: 'attachGlass' });
  if (await wait()) return 'action';
  const state = await read(page);
  const attach = state.actions.filter(({ event }) => state.requests.some((request) => request.actionId === event.actionId && request.actionId.startsWith('proof-attach')))
    .map(({ event }) => event.type === 'rejected' ? `rejected:${event.reason}` : event.type);
  failures.push(`${scope}: the glass is not attached to the player (stage owners ${JSON.stringify(await owner())}; attach action events ${JSON.stringify(attach)}; requests ${JSON.stringify(state.requests.map((request) => request.actionId))})`);
  return null;
}

/** The story's glass: waited for until the kid's hand holds it (engine and stage agree), and a failure if it never does. */
async function waitStoryGlass(page: Page, scope: string, failures: string[]): Promise<boolean> {
  const owners = () => command<Record<string, string | null>>(page, { kind: 'heldOwner', ids: GLASS_IDS });
  for (let attempt = 0; attempt < 40; attempt += 1) {
    if (Object.values(await owners()).includes('player') && (await read(page)).heldItemId === 'item_drinking_glass') return true;
    await page.waitForTimeout(250);
  }
  const state = await read(page);
  failures.push(`${scope}: the story's glass never reached the player's hand before the taps (engine holds ${String(state.heldItemId)}; stage owners ${JSON.stringify(await owners())})`);
  return false;
}

/** S5/D7 for one asset mode and profile. `cameras`, `viewports` and `glass` narrow it (the CI subset runs entry and approach without the glass). */
export async function runTaps(browser: Browser, base: string, mode: AssetMode, profile: ProofProfile, options: {
  viewports?: readonly Viewport[]; cameras?: readonly ProofCamera[]; sets?: readonly TapSet[]; framing?: boolean; glass?: boolean;
} = {}): Promise<TapResult> {
  const rows: TapRow[] = [];
  const findings: TapResult['findings'] = [];
  const failures: string[] = [];
  const framing: unknown[] = [];
  for (const viewport of options.viewports ?? PROOF_VIEWPORTS) {
    for (const camera of options.cameras ?? ['overview', 'follow'] as const) {
      for (const set of options.sets ?? TAP_SETS) {
        const base_ = `S5-${mode}-${profile}-${key(viewport)}-${camera}-${set.id}`;
        // The story's own glass state is the glass condition of the porch; the entry page is the room as entered.
        const conditions: { glass: Glass; withGlass: boolean; placements: ('entry' | 'approach')[] }[] = [];
        if (set.glass) conditions.push({ glass: 'story', withGlass: false, placements: ['approach'] });
        else {
          conditions.push({ glass: 'none', withGlass: false, placements: ['entry', 'approach'] });
          if (options.glass !== false) conditions.push({ glass: 'save', withGlass: true, placements: ['approach'] });
        }
        for (const condition of conditions) {
          const scope = `${base_}-glass-${condition.glass}`;
          try {
            const { page } = await openProof(browser, base, scope, {
              room: set.room, profile, assets: mode, camera, idle: 'pin', step: set.step, script: set.script,
              ...set.held ? { held: set.held } : {}, ...condition.withGlass ? { held: 'item_drinking_glass' } : {},
            }, viewport, { reducedMotion: 'reduce', scale: 1 });
            try {
              let glass: Glass | null = condition.glass;
              if (condition.withGlass) glass = await attachGlass(page, scope, failures);
              // The story's own glass is attached by the stage's restore: wait until the kid's hand really holds it BEFORE any tap is measured.
              if (set.glass) glass = await waitStoryGlass(page, scope, failures) ? glass : null;
              if (glass !== null) {
                for (const placement of condition.placements) {
                  const raw = await command<Raw[]>(page, { kind: 'tapProbe', targets: [...set.targets], placement });
                  const owners = glass === 'none' ? null : await command<Record<string, string | null>>(page, { kind: 'heldOwner', ids: GLASS_IDS });
                  // One row per named target: a probe that answers for fewer is a harness failure, never a clean pass.
                  if (raw.length !== set.targets.length) failures.push(`${scope}: the tap probe answered for ${String(raw.length)} of ${String(set.targets.length)} targets (${placement})`);
                  for (const row of rowsFrom(raw, set, viewport, camera, placement, glass, owners)) { rows.push(row); judge(row, findings); }
                }
              }
            } finally {
              await page.close();
            }
          } catch (error) {
            failures.push(`${scope}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
          }
        }
      }
      if (options.framing !== false) {
        for (const neighbour of FLOW_STATES.neighbours) {
          const scope = `S5-framing-${mode}-${key(viewport)}-${camera}-from-${neighbour.from}`;
          try {
            framing.push(await enterLiving(browser, base, mode, profile, viewport, camera, neighbour, scope, findings));
          } catch (error) {
            failures.push(`${scope}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
          }
        }
      }
    }
  }
  return { rows, framing, findings, failures };
}

type Neighbour = (typeof FLOW_STATES.neighbours)[number];

/** Enters the living room by tapping the neighbour's doorway for real, then records the camera and the exits. Page and stage errors fail on every path (the page-close check). */
async function enterLiving(browser: Browser, base: string, mode: AssetMode, profile: ProofProfile, viewport: Viewport,
  camera: ProofCamera, from: Neighbour, scope: string, findings: TapResult['findings']) {
  const { page } = await openProof(browser, base, scope, {
    room: from.from, profile, assets: mode, camera, idle: 'pin', step: from.step, script: from.script,
  }, viewport, { scale: 1 });
  try {
    const target = { kind: 'doorway' as const, id: from.door };
    const [found] = await command<{ point: { x: number; y: number; visible: boolean } | null; pick: { id: string } | null }[]>(
      page, { kind: 'project', targets: [target] });
    if (!found?.point?.visible || found.pick?.id !== from.door) {
      findings.push({ code: 'E_FRAMING_ENTRY_FAILED', scope, message: `${from.from}: the ${from.door} doorway centre is ${found?.point?.visible ? `picked as ${JSON.stringify(found.pick)}` : 'not on screen'}, so the room was not entered by a tap` });
      return { from: from.from, entered: false };
    }
    await page.mouse.click(found.point.x, found.point.y);
    try {
      await page.waitForFunction(() => {
        const qa = window.__HOUSE_PROOF__;
        if (qa?.errors.length) throw new Error(qa.errors.join('\n'));
        return qa?.scene === 'family_house_living' && qa.ready;
      }, undefined, { timeout: 90_000, polling: 150 });
    } catch (error) {
      // Only a Playwright TimeoutError is the recorded entry finding; a stage error or anything else is rethrown.
      if (!(error instanceof playwrightErrors.TimeoutError)) throw error;
      const state = await read(page);
      if (state.errors.length) throw error;
      findings.push({ code: 'E_FRAMING_ENTRY_FAILED', scope, message: `${from.from}: tapping ${from.door} left the stage in ${String(state.scene)} at step ${String(state.step)}` });
      return { from: from.from, entered: false, scene: state.scene };
    }
    // Let the follow camera finish its move, in virtual time, then wait until it has stopped and read it.
    await command(page, { kind: 'advance', seconds: 4, stepMs: 100, sample: false });
    await settleCamera(page, scope);
    // The stage resets the zoom when a room loads (camera.ts: a new room unpins it to the follow step), so the arrival is
    // kept as its own reading with the zoom it really had, and the requested camera is then set and verified before the
    // framing is compared. Each reading is grouped by the zoom step it measured, never by the camera that was asked for.
    const arrival = await command<FrameReading>(page, { kind: 'frame' });
    const step = camera === 'overview' ? 1 : 2;
    await command(page, { kind: 'zoom', step });
    await settleCamera(page, scope, step);
    const frame = await command<FrameReading>(page, { kind: 'frame' });
    const measured = zoomMode(frame.camera.zoomStep);
    if (measured !== camera) findings.push({ code: 'E_FRAMING_ZOOM', scope, message: `${from.from}: asked for the ${camera} camera after entering, but the stage reports zoom step ${String(frame.camera.zoomStep)}` });
    return {
      from: from.from, viewportKey: key(viewport), requestedCamera: camera, entered: true,
      arrival: { ...arrival, cameraMode: zoomMode(arrival.camera.zoomStep) },
      cameraMode: measured, ...frame,
    };
  } finally {
    await page.close();
  }
}

interface FrameReading { readonly camera: { readonly zoomStep?: number } & Record<string, unknown>; readonly exits: readonly unknown[] }
/** The camera a zoom step draws: step 1 is the whole-room overview, step 2 the follow camera. */
export const zoomMode = (step: number | undefined) => (step === 1 ? 'overview' : step === 2 ? 'follow' : `zoom ${String(step)}`);

/** The text table of S5/D7: one line per target, viewport, camera, placement and glass condition. */
export function tapTable(rows: readonly TapRow[]) {
  return rows.map((row) => {
    const m = row.measure;
    const box = m?.usableBox ? `${String(m.usableBox.x1 - m.usableBox.x0 + 1)}x${String(m.usableBox.y1 - m.usableBox.y0 + 1)}` : 'none';
    return [row.set, row.viewport, row.camera, row.placement, `glass:${row.glass}`, row.target,
      row.error ? `ERROR ${row.error}` : !m?.onScreen ? 'off screen'
        : `centre ${m.centre?.hit ? `hit(${String(m.centre.answeredBy)})` : `MISS(${String(m.centre?.pick)})`} area ${String(m.usableArea)}px2 box ${box} edges ${m.edges ? hits(m.edges).join('+') || 'none' : '-'}${m.cropped ? ' CROPPED' : ''} player ${String(row.playerSteals)} glass ${String(row.glassSteals)} stealers ${JSON.stringify(m.stealers)}`,
    ].join(' | ');
  });
}

function flatten(value: unknown, prefix = '', into: Record<string, number> = {}) {
  if (typeof value === 'number') into[prefix] = value;
  else if (value && typeof value === 'object') for (const [name, inner] of Object.entries(value)) flatten(inner, prefix ? `${prefix}.${name}` : name, into);
  return into;
}

/**
 * How the living room is framed when entered from each neighbour: per viewport and measured camera (the zoom step the stage
 * reported, both for the arrival and for the requested camera), the spread (max minus min across the origins) of every numeric
 * camera value and of each exit's screen position. A group with fewer than two origins has no spread to compare: it says so
 * (`comparable: false`) instead of reading as zero difference.
 */
export function framingDifferences(framing: readonly unknown[]) {
  const groups = new Map<string, Record<string, unknown>[]>();
  const add = (id: string, item: Record<string, unknown>) => groups.set(id, [...groups.get(id) ?? [], item]);
  for (const item of framing as Record<string, unknown>[]) {
    if (item['entered'] !== true) continue;
    const arrival = item['arrival'] as Record<string, unknown> | undefined;
    if (arrival) add(`${String(item['viewportKey'])}/arrival/${String(arrival['cameraMode'])}`, { ...arrival, from: item['from'] });
    add(`${String(item['viewportKey'])}/${String(item['cameraMode'])}`, item);
  }
  return [...groups].map(([group, items]) => {
    const values: Record<string, number[]> = {};
    for (const item of items) {
      const numbers = flatten(item['camera'], 'camera');
      for (const exit of (item['exits'] as { id: string; point: { x: number; y: number } | null }[])) {
        if (exit.point) { numbers[`exit.${exit.id}.x`] = exit.point.x; numbers[`exit.${exit.id}.y`] = exit.point.y; }
      }
      for (const [name, number] of Object.entries(numbers)) (values[name] ??= []).push(number);
    }
    const spread: Record<string, number> = {};
    for (const [name, list] of Object.entries(values)) {
      const range = Math.round((Math.max(...list) - Math.min(...list)) * 100) / 100;
      if (range > 0) spread[name] = range;
    }
    // Comparable only across distinct neighbours: the same neighbour sampled twice (one arrival per requested camera) is not a second origin.
    const origins = items.map((item) => item['from']);
    return { group, origins, comparable: new Set(origins).size >= 2, spread };
  });
}
