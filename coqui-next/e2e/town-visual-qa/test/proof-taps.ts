// S5 and D7 drivers: taps on real room props, the usable tap area, the cropped doors, and the framing
// when the living room is entered from each neighbour. Misses and misdirections are recorded as
// findings for the stage owner; only a harness failure (page error, probe crash) fails the run.
import type { Browser } from 'playwright';
import { settle, type Viewport } from './browser.ts';
import { FLOW_STATES, PROOF_VIEWPORTS, TAP_SETS, type AssetMode, type ProofCamera, type ProofProfile,
  type TapSet } from './proof-cases.ts';
import { command, openProof, read } from './proof-page.ts';
import type { Finding, TapMeasure } from './proof-probes.ts';

export interface TapRow {
  readonly set: string;
  readonly viewport: string;
  readonly camera: ProofCamera;
  readonly target: string;
  readonly error: string | null;
  readonly approach: { spotId: string | null; point: { x: number; y: number } } | null;
  readonly measure: TapMeasure | null;
  readonly player: { x: number; y: number; visible: boolean } | null;
  readonly cameraState: unknown;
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
  approach?: { point: { x: number; y: number }; spotId: string | null };
  measure?: TapMeasure;
  camera?: unknown;
  player?: { x: number; y: number; visible: boolean } | null;
}

const key = (viewport: Viewport) => `${String(viewport.width)}x${String(viewport.height)}`;
const hits = (edges: NonNullable<TapMeasure['edges']>) => (['left', 'right', 'top', 'bottom'] as const).filter((side) => edges[side]);

function judge(row: TapRow, findings: TapResult['findings']) {
  const scope = `${row.set}/${row.viewport}/${row.camera}/${row.target}`;
  const add = (code: string, message: string) => findings.push({ code, message, scope });
  if (row.error) {
    add(/is not in|no prop|not interactive/.test(row.error) ? 'E_TARGET_MISSING' : 'E_NO_APPROACH', row.error);
    return;
  }
  const { measure } = row;
  if (!measure) return;
  if (!measure.onScreen) { add('E_TAP_OFFSCREEN', `${measure.target} is not on screen with the player at its approach`); return; }
  if (!measure.centre?.hit) {
    add('E_TAP_CENTRE_MISS', `centre ${JSON.stringify(measure.centre)} picks ${String(measure.centre?.pick)} (expected ${measure.expected}); usable ${String(measure.usableArea)} px2; stealers ${JSON.stringify(measure.stealers)}`);
  }
  if (measure.usableArea === 0) add('E_TAP_NO_AREA', `${measure.target} has no tappable pixel inside its bounds (+12 px)`);
  if (measure.covered > 0) add('E_TAP_COVERED', `${String(measure.covered)} px2 of ${measure.target} sit under the HUD`);
}

/** S5/D7 for one asset mode, profile and viewport list. `camera` narrows the cameras (the CI subset runs follow only). */
export async function runTaps(browser: Browser, base: string, mode: AssetMode, profile: ProofProfile, options: {
  viewports?: readonly Viewport[]; cameras?: readonly ProofCamera[]; sets?: readonly TapSet[]; framing?: boolean;
} = {}): Promise<TapResult> {
  const rows: TapRow[] = [];
  const findings: TapResult['findings'] = [];
  const failures: string[] = [];
  const framing: unknown[] = [];
  for (const viewport of options.viewports ?? PROOF_VIEWPORTS) {
    for (const camera of options.cameras ?? ['overview', 'follow'] as const) {
      for (const set of options.sets ?? TAP_SETS) {
        const scope = `S5-${mode}-${profile}-${key(viewport)}-${camera}-${set.id}`;
        try {
          // Reduced motion makes the stage settle walks and the camera at once: the tap is measured where it ends.
          const { page, errors } = await openProof(browser, base, scope, {
            room: set.room, profile, assets: mode, camera, idle: 'pin', step: set.step, script: set.script,
            ...set.held ? { held: set.held } : {},
          }, viewport, { reducedMotion: 'reduce', scale: 1 });
          try {
            const raw = await command<Raw[]>(page, { kind: 'tapProbe', targets: [...set.targets] });
            for (const item of raw) {
              const row: TapRow = {
                set: set.id, viewport: key(viewport), camera, target: `${item.request.kind}:${item.request.id}`,
                error: item.error ?? null, approach: item.approach ?? null, measure: item.measure ?? null,
                player: item.player ?? null, cameraState: item.camera ?? null,
              };
              rows.push(row);
              judge(row, findings);
            }
            if (set.glass) {
              const state = await read(page);
              if (state.heldItemId !== 'item_drinking_glass') failures.push(`${scope}: the glass is not held (held ${String(state.heldItemId)})`);
            }
            failures.push(...errors.map((error) => `${scope}: ${error}`));
          } finally {
            await page.close();
          }
        } catch (error) {
          failures.push(`${scope}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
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

/** Enters the living room by tapping the neighbour's doorway for real, then records the camera and the exits. */
async function enterLiving(browser: Browser, base: string, mode: AssetMode, profile: ProofProfile, viewport: Viewport,
  camera: ProofCamera, from: Neighbour, scope: string, findings: TapResult['findings']) {
  const { page, errors } = await openProof(browser, base, scope, {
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
      await page.waitForFunction(() => window.__HOUSE_PROOF__?.scene === 'family_house_living' && window.__HOUSE_PROOF__.ready, undefined,
        { timeout: 90_000, polling: 150 });
    } catch {
      const state = await read(page);
      findings.push({ code: 'E_FRAMING_ENTRY_FAILED', scope, message: `${from.from}: tapping ${from.door} left the stage in ${String(state.scene)} at step ${String(state.step)}` });
      return { from: from.from, entered: false, scene: state.scene };
    }
    // Let the follow camera finish its move, in virtual time, then read it.
    await command(page, { kind: 'advance', seconds: 4, stepMs: 100, sample: false });
    await settle(page, 2);
    const frame = await command<unknown>(page, { kind: 'frame' });
    if (errors.length) findings.push({ code: 'E_PAGE_ERROR', scope, message: errors.join('; ') });
    return { from: from.from, viewportKey: key(viewport), cameraMode: camera, entered: true, ...(frame as object) };
  } finally {
    await page.close();
  }
}

/** The text table of S5/D7: one line per target, viewport and camera. */
export function tapTable(rows: readonly TapRow[]) {
  return rows.map((row) => {
    const m = row.measure;
    return [row.set, row.viewport, row.camera, row.target,
      row.error ? `ERROR ${row.error}` : !m?.onScreen ? 'off screen'
        : `centre ${m.centre?.hit ? 'hit' : `MISS(${String(m.centre?.pick)})`} area ${String(m.usableArea)}px2 box ${m.usableBox ? `${String(m.usableBox.x1 - m.usableBox.x0 + 1)}x${String(m.usableBox.y1 - m.usableBox.y0 + 1)}@${String(Math.round(m.usableBox.x0))},${String(Math.round(m.usableBox.y0))}` : 'none'} edges ${m.edges ? hits(m.edges).join('+') || 'none' : '-'}${m.cropped ? ' CROPPED' : ''} stealers ${JSON.stringify(m.stealers)}`,
    ].join(' | ');
  });
}



function flatten(value: unknown, prefix = '', into: Record<string, number> = {}) {
  if (typeof value === 'number') into[prefix] = value;
  else if (value && typeof value === 'object') for (const [name, inner] of Object.entries(value)) flatten(inner, prefix ? `${prefix}.${name}` : name, into);
  return into;
}

/**
 * How the living room is framed when entered from each neighbour: per viewport and camera, the spread
 * (max minus min across the origins) of every numeric camera value and of each exit's screen position.
 */
export function framingDifferences(framing: readonly unknown[]) {
  const groups = new Map<string, Record<string, unknown>[]>();
  for (const item of framing as Record<string, unknown>[]) {
    if (item['entered'] !== true) continue;
    const id = `${String(item['viewportKey'])}/${String(item['cameraMode'])}`;
    groups.set(id, [...groups.get(id) ?? [], item]);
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
    const spread = Object.fromEntries(Object.entries(values).map(([name, list]) => [name, Math.round((Math.max(...list) - Math.min(...list)) * 100) / 100])
      .filter(([, range]) => (range as number) > 0));
    return { group, origins: items.map((item) => item['from']), spread };
  });
}
