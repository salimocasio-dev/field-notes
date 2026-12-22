// Shared input helpers for the proof flows: a real canvas tap, and the accessibility path (the Room
// targets list, reached with the keyboard only).
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Page } from 'playwright';
import { command } from './proof-page.ts';

export interface StageTargetRef { kind: 'actor' | 'item' | 'doorway'; id: string }

/** The row of the Room targets list whose label matches, opened and pressed with the keyboard. */
export async function tapRow(page: Page, pattern: RegExp): Promise<string> {
  await page.evaluate(() => {
    const chip = [...document.querySelectorAll<HTMLElement>('button')].find((button) => button.getAttribute('aria-label') === 'Room targets');
    if (!chip) throw new Error('the Room targets button is missing');
    chip.focus();
  });
  await page.keyboard.press('Enter');
  await page.waitForSelector('.town-targets-list button.town-target-row', { timeout: 15_000 });
  const rows = await page.$$eval('.town-targets-list button.town-target-row', (nodes) => nodes.map((node) => node.getAttribute('aria-label') ?? ''));
  const index = rows.findIndex((label) => pattern.test(label));
  assert(index >= 0, `no row matching ${String(pattern)} among the room targets: ${rows.join(' | ')}`);
  await page.locator('.town-targets-list button.town-target-row').nth(index).focus();
  await page.keyboard.press('Enter');
  return rows[index] ?? '';
}

interface Pointed { point: { x: number; y: number; visible: boolean } | null; pick: { kind: string; id: string } | null }

/**
 * A real pointer tap at the target's projected centre. When that tap would not reach the target (off
 * screen, another target answers, or HUD covers it) it returns what answered instead of clicking.
 */
export async function tapAtCentre(page: Page, target: StageTargetRef, accept?: readonly string[]): Promise<{ clicked: boolean; why: string | null }> {
  const [found] = await command<Pointed[]>(page, { kind: 'project', targets: [target] });
  if (!found?.point?.visible) return { clicked: false, why: 'not on screen' };
  const label = found.pick ? `${found.pick.kind}:${found.pick.id}` : 'nothing';
  if (!(accept ?? [`${target.kind}:${target.id}`]).includes(label)) return { clicked: false, why: `centre picks ${label}` };
  const covered = await page.evaluate(([px, py]) => {
    const top = document.elementFromPoint(px ?? 0, py ?? 0);
    return top?.tagName === 'CANVAS' ? null : `${top?.tagName ?? 'none'}.${top?.className ?? ''}`;
  }, [found.point.x, found.point.y]);
  if (covered) return { clicked: false, why: `covered by ${covered}` };
  await page.mouse.click(found.point.x, found.point.y);
  return { clicked: true, why: null };
}

export interface GroundRow { actor: string; rootY: number; shadowY: number | null; lowest: number; gap: number; floorY: number | null; shadowOffset: number; hipsAbove: number | null }

export interface BeatShot {
  label: string;
  actionId: string;
  grounding: GroundRow[];
  visibility: { actor: string; fraction: number; samples: number; hiders: Record<string, number> }[];
  full: string;
  crop: string | null;
}

/** Writes the full frame and the enlarged crop of each beat the page captured; returns what was visible at each. */
export async function saveBeats(out: string, stem: string, beats: readonly BeatShot[]) {
  const seen: { label: string; actionId: string; player: number; partner: number | null; hiders: Record<string, number>; grounding: GroundRow[] }[] = [];
  let index = 0;
  for (const beat of beats) {
    index += 1;
    const name = beat.label.replace(/[^a-z0-9]+/gi, '-');
    await writeFile(join(out, 'shots', `${stem}-beat${String(index)}-${name}.jpg`), Buffer.from(beat.full.split(',')[1] ?? '', 'base64'));
    if (beat.crop) await writeFile(join(out, 'shots', `${stem}-beat${String(index)}-${name}-crop.jpg`), Buffer.from(beat.crop.split(',')[1] ?? '', 'base64'));
    const player = beat.visibility.find((entry) => entry.actor === 'player');
    const partner = beat.visibility.find((entry) => entry.actor !== 'player');
    // A beat with no player measurement would vanish from the evidence; it is a failure instead.
    if (!player) throw new Error(`beat ${beat.label} (${beat.actionId}) captured no player visibility`);
    seen.push({ label: beat.label, actionId: beat.actionId, player: player.fraction, partner: partner?.fraction ?? null, hiders: player.hiders, grounding: beat.grounding });
  }
  return seen;
}

/** The lowest player visibility among beats, with what hid the kid. */
export function worstVisibility(seen: readonly { label: string; player: number; hiders: Record<string, number> }[]) {
  return seen.reduce<{ label: string; player: number; hiders: Record<string, number> } | null>((worst, item) => (!worst || item.player < worst.player ? item : worst), null);
}

/** Beats that carry no grounding row for the player: the probe measured nothing, which must fail rather than read as "not floating". */
export function missingGrounding(scope: string, seen: readonly { label: string; grounding: GroundRow[] }[]): string[] {
  return seen.filter((beat) => !beat.grounding.some((row) => row.actor === 'player')).map((beat) => `${scope}: no grounding measured for the player at ${beat.label}`);
}

const SUSTAINED_KINDS = new Set(['sit', 'sitDown', 'bedtime', 'sleep', 'goToBed', 'lieDown']);

/** E_ACTOR_FLOATING: a standing actor whose lowest posed vertex is more than 4 cm above the floor the stage stands it on. */
export function floatingFindings(scope: string, seen: readonly { label: string; actionId: string; grounding: GroundRow[] }[],
  kindOf: (actionId: string) => string | undefined) {
  const worst = new Map<string, { gap: number; label: string; row: GroundRow }>();
  for (const beat of seen) {
    if (SUSTAINED_KINDS.has(kindOf(beat.actionId) ?? '')) continue;
    for (const row of beat.grounding) {
      const known = worst.get(row.actor);
      if (!known || row.gap > known.gap) worst.set(row.actor, { gap: row.gap, label: beat.label, row });
    }
  }
  return [...worst.entries()].filter(([, item]) => item.gap > 0.04).map(([actor, item]) => ({
    code: 'E_ACTOR_FLOATING',
    message: `${scope}: ${actor} is ${String(Math.round(item.gap * 100))} cm above the floor at ${item.label} (lowest posed vertex ${String(item.row.lowest)} m, root ${String(item.row.rootY)} m, shadow ${String(item.row.shadowY)} m, hips ${String(item.row.hipsAbove)} m above root, floor ray ${String(item.row.floorY)})`,
  }));
}
