// Scenario drivers for the Family House proof: S1 (Abuela's water, the drink and a declined juice)
// and S2 (the living-room cat). Both use real input: pointer clicks on the canvas and on the
// production HUD buttons, never engine calls.
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Browser, Page } from 'playwright';
import { settle, type Viewport } from './browser.ts';
import { CAT_FLOW, WATER_FLOW, type AssetMode } from './proof-cases.ts';
import { command, openProof, read, waitProof, type Proof } from './proof-page.ts';
import { judgeCat } from './proof-cat.ts';
import { judgeAction } from './proof-outcome.ts';
import { floatingFindings, saveBeats, worstVisibility, type BeatShot } from './proof-ui.ts';

export interface ScenarioResult {
  readonly scenario: 'S1' | 'S2' | 'S4' | 'S6';
  readonly findings: { readonly code: string; readonly message: string }[];
  readonly failures: string[];
  readonly evidence: Record<string, unknown>;
}

const PHONE: Viewport = { width: 390, height: 844 };
// The cat's cycle runs hundreds of virtual frames. Simulate in a tiny viewport (software WebGL is
// fill-bound) and resize to a phone only for the screenshots.
const TINY: Viewport = { width: 130, height: 282 };

async function shot(page: Page, out: string, name: string) {
  await settle(page, 2);
  await page.screenshot({ path: join(out, 'shots', `${name}.png`), scale: 'css' });
}

/** A wait that ran out of time (as opposed to a stage error or a failed assertion, which are never a timeout). */
export class UntilTimeout extends Error {}

export async function until(page: Page, label: string, test: (state: Proof) => boolean, timeoutMs = 60_000) {
  const deadline = Date.now() + timeoutMs;
  let state = await read(page);
  while (!test(state)) {
    if (state.errors.length) throw new Error(`${label}: stage errors ${state.errors.join('; ')}`);
    if (Date.now() > deadline) {
      throw new UntilTimeout(`${label}: timed out at step ${String(state.step)} held ${String(state.heldItemId)} caption "${String(state.caption)}" actions ${String(state.actions.length)}`);
    }
    await page.waitForTimeout(150);
    state = await read(page);
  }
  return state;
}

interface Pointed { target: { kind: string; id: string }; point: { x: number; y: number; visible: boolean } | null; pick: { kind: string; id: string } | null }

/** Clicks a stage target with a real pointer where the stage itself says it is. */
export async function tapTarget(page: Page, target: { kind: 'actor' | 'item' | 'doorway'; id: string }) {
  const [found] = await command<Pointed[]>(page, { kind: 'project', targets: [target] });
  assert(found?.point?.visible, `${target.id} is not on screen`);
  const { x, y } = found.point;
  assert(found.pick?.id === target.id, `${target.id} centre picks ${JSON.stringify(found.pick)}`);
  const covered = await page.evaluate(([px, py]) => {
    const top = document.elementFromPoint(px ?? 0, py ?? 0);
    return top?.tagName === 'CANVAS' ? null : `${top?.tagName ?? 'none'}.${top?.className ?? ''}`;
  }, [x, y]);
  assert.equal(covered, null, `${target.id} is covered by ${String(covered)}`);
  await page.mouse.click(x, y);
}

export function eventsFor(state: Proof, actionId: string) {
  return state.actions.filter(({ event }) => event.actionId === actionId).map(({ event }) => event);
}

/** S1: Abuela hands over water, the kid drinks it once, then says no to the juice. */
export async function runWaterFlow(browser: Browser, base: string, mode: AssetMode, out: string): Promise<ScenarioResult> {
  const findings: ScenarioResult['findings'] = [];
  const failures: string[] = [];
  const evidence: Record<string, unknown> = {};
  const name = `S1-${mode}`;
  const { page, errors } = await openProof(browser, base, name, {
    room: WATER_FLOW.start.room, profile: 'a', assets: mode, camera: 'follow', idle: 'live', step: WATER_FLOW.start.step,
    script: WATER_FLOW.start.script,
  }, PHONE);
  try {
    let state = await read(page);
    assert.equal(state.step, 'q6NeedThirst');
    await shot(page, out, `${name}-1-need-thirst`);
    if (mode === 'enhanced') {
      assert(state.assets.decodedModels.includes('house_abuela'), 'house_abuela was not decoded');
      const actors = await command<{ actors: Record<string, { meshes: number; triangles: number }> }>(page, { kind: 'probe', name: 'duplicates' });
      assert((actors.actors['abuela']?.meshes ?? 0) > 0, 'the dressed Abuela is not rendered');
      evidence['abuelaRendered'] = actors.actors['abuela'];
    }

    await tapTarget(page, WATER_FLOW.abuela);
    state = await until(page, 'ask water', (value) => value.step !== 'q6NeedThirst');
    evidence['afterTapAbuela'] = state.step;
    await shot(page, out, `${name}-2-ask-water`);

    state = await until(page, 'water in hand', (value) => value.step === 'q6DrinkWater', 90_000);
    assert.equal(state.heldItemId, WATER_FLOW.waterItem, 'the kid is not holding the water from Abuela');
    const owner = WATER_FLOW.waterProps.map((id) => state.heldBy[id]).find((value) => value !== null && value !== undefined) ?? null;
    evidence['waterOwner'] = owner;
    if (owner !== 'player') failures.push(`stage held-prop owner of the water is ${String(owner)}, not player`);
    // Either transfer is accepted: Abuela's handOff to the kid, or today's pick-up by the kid. Exactly one must happen, and the owner above must be the kid.
    const handOffs = state.requests.filter((request) => request.action === 'handOff' && request.actor === 'abuela' && request.partner === 'player');
    const pickUps = state.requests.filter((request) => request.action === 'pickUp' && request.actor === 'player');
    evidence['handOffRequests'] = handOffs.length;
    evidence['transfers'] = { handOffFromAbuela: handOffs.length, pickUpByPlayer: pickUps.length };
    if (handOffs.length + pickUps.length !== 1) failures.push(`the water changed hands ${String(handOffs.length + pickUps.length)} times (handOff ${String(handOffs.length)}, pickUp ${String(pickUps.length)}), expected once`);
    if (handOffs.length === 0) {
      findings.push({ code: 'E_NO_HANDOFF_ACTION', message: `no stage handOff action fired from Abuela while the water changed hands (requests: ${state.requests.map((r) => `${r.action}:${r.actor}`).join(', ') || 'none'})` });
    }
    await shot(page, out, `${name}-3-holding-water`);

    const before = state.requests.filter((request) => request.action === 'drink').length;
    await command(page, { kind: 'takeBeats' });
    await page.getByTestId('town-held-pill').getByRole('button').click();
    state = await until(page, 'drink action ended', (value) => value.requests.filter((r) => r.action === 'drink').length > before &&
      value.actions.some(({ event }) => event.type === 'ended' && value.requests.some((r) => r.action === 'drink' && r.actionId === event.actionId)), 60_000);
    const drink = state.requests.filter((request) => request.action === 'drink').at(-1);
    assert(drink, 'no drink request');
    const drinkEvents = eventsFor(state, drink.actionId);
    evidence['drinkEvents'] = drinkEvents.map((event) => event.type === 'contact' ? `contact:${event.contactId}` : event.type);
    evidence['drinkHeldBy'] = state.actions.filter(({ event }) => event.actionId === drink.actionId).map(({ heldBy }) => heldBy);
    for (const problem of judgeAction({ action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'] }, drink, drinkEvents)) failures.push(`drink: ${problem}`);
    const beats = await saveBeats(out, `${name}-4-drink`, await command<BeatShot[]>(page, { kind: 'takeBeats' }));
    evidence['drinkVisibility'] = beats;
    findings.push(...floatingFindings('S1 drink', beats, () => 'drink'));
    const worst = worstVisibility(beats);
    if (worst && worst.player < 0.5) {
      findings.push({ code: 'E_PLAYER_HIDDEN', message: `S1 drink at ${worst.label}: the kid is ${String(Math.round(worst.player * 100))}% visible, hidden by ${JSON.stringify(worst.hiders)}` });
    }
    await shot(page, out, `${name}-4-drank`);

    state = await until(page, 'juice offer', (value) => value.step === 'q6JuiceOffer' && value.choices.length > 0, 90_000);
    await shot(page, out, `${name}-5-juice-offer`);
    const index = state.choices.indexOf('no');
    assert(index >= 0, `no decline choice among ${state.choices.join(',')}`);
    await page.getByTestId('town-house-choices').getByRole('button').nth(index).click();

    state = await until(page, 'declined juice, glass step', (value) => value.step === 'q7PickGlass', 120_000);
    const drinks = state.requests.filter((request) => request.action === 'drink').length;
    evidence['drinkRequestsTotal'] = drinks;
    if (drinks !== 1) failures.push(`expected one drink action, saw ${String(drinks)}`);
    if (state.heldItemId !== null) failures.push(`still holding ${state.heldItemId} after declining`);
    const juice = WATER_FLOW.juiceProps.map((id) => state.heldBy[id]).find((value) => value !== null && value !== undefined) ?? null;
    if (juice === 'player') failures.push('the kid holds the juice after declining it');
    await shot(page, out, `${name}-6-declined`);
    evidence['finalStep'] = state.step;
    evidence['motion'] = state.motion;
  } catch (error) {
    await shot(page, out, `${name}-failed`).catch(() => {});
    failures.push(error instanceof Error ? error.message : String(error));
    evidence['state'] = await read(page).then((state) => ({ step: state.step, held: state.heldItemId, caption: state.caption, actions: state.actions.length })).catch(() => null);
  } finally {
    // Page errors are failures on every path, including a throw above.
    failures.push(...errors.filter((error) => !failures.includes(error)));
    await page.close();
  }
  return { scenario: 'S1', findings, failures, evidence };
}

/** The distinct clip names in order, with consecutive repeats removed. */
function compress(timeline: readonly { clip: string }[]) {
  const names: string[] = [];
  for (const { clip } of timeline) if (names[names.length - 1] !== clip) names.push(clip);
  return names;
}

function containsInOrder(seen: readonly string[], wanted: readonly string[]) {
  let at = 0;
  for (const name of seen) {
    const want = wanted[at];
    if (name === want || (want === 'walk' && /^(walk|trot)/.test(name))) at += 1;
  }
  return at === wanted.length;
}

/**
 * One strip of the cat's phases: the follow camera at device scale 3 (the capture frame is drawn at pixel ratio 3), about
 * 90 x 90 CSS px around the cat scaled up to 540 px, one tile per new clip, stitched left to right.
 */
async function catStrip(browser: Browser, base: string, mode: AssetMode, out: string, evidence: Record<string, unknown>, failures: string[]) {
  const name = `S2-${mode}-strip`;
  const { page, errors } = await openProof(browser, base, name, { room: CAT_FLOW.room, profile: 'a', assets: mode, camera: 'follow', idle: 'pin' }, PHONE, { scale: 3 });
  try {
    const away = await command<Record<string, unknown>>(page, { kind: 'awayFromCat' });
    evidence['stripPlacement'] = { spot: away['spot'], cameraKeepsCat: away['cameraKeepsCat'] };
    const tiles: { clip: string; crop: string }[] = [];
    const take = async (clip: string) => {
      const [beat] = await command<BeatShot[]>(page, { kind: 'catCrop', label: clip, ratio: 3 });
      if (beat?.crop) tiles.push({ clip, crop: beat.crop });
    };
    let last = '';
    await take('start');
    for (let second = 0; second < 60 && tiles.length < 10; second += 1) {
      const chunk = await command<{ timeline: { clip: string }[] }>(page, { kind: 'advance', seconds: 1, stepMs: 100, sample: true });
      const clip = chunk.timeline.at(-1)?.clip ?? '';
      if (clip && clip !== last) { last = clip; await take(`${String(second + 1)}s ${clip}`); }
    }
    evidence['stripTiles'] = tiles.map((tile) => tile.clip);
    if (!tiles.length) return;
    const sheet = await page.evaluate(async (items) => {
      const images = await Promise.all(items.map((item) => new Promise<HTMLImageElement>((resolve) => { const image = new Image(); image.onload = () => { resolve(image); }; image.src = item.crop; })));
      const canvas = document.createElement('canvas');
      canvas.width = images.length * 540; canvas.height = 580;
      const context = canvas.getContext('2d');
      if (!context) return '';
      context.fillStyle = '#111'; context.fillRect(0, 0, canvas.width, canvas.height);
      images.forEach((image, index) => { context.drawImage(image, index * 540, 0); context.fillStyle = '#fff'; context.font = '24px sans-serif'; context.fillText(items[index]?.clip ?? '', index * 540 + 8, 570); });
      return canvas.toDataURL('image/png');
    }, tiles);
    if (sheet) await writeFile(join(out, 'shots', `${name}.png`), Buffer.from(sheet.split(',')[1] ?? '', 'base64'));
    let index = 0;
    for (const tile of tiles) { index += 1; await writeFile(join(out, 'shots', `${name}-${String(index).padStart(2, '0')}.jpg`), Buffer.from(tile.crop.split(',')[1] ?? '', 'base64')); }
  } finally {
    // Page errors and the stage's own final errors are failures on every path: the early return and a throw included.
    const stage = await read(page).then((state) => state.errors, (error: unknown) => [`strip: the final stage state could not be read: ${error instanceof Error ? error.message : String(error)}`]);
    for (const error of [...errors, ...stage]) if (!failures.includes(`S2 strip: ${error}`)) failures.push(`S2 strip: ${error}`);
    await page.close();
  }
}

/** S2: the living-room cat goes through its whole cycle; in the procedural pass nothing animates. */
export async function runCat(browser: Browser, base: string, mode: AssetMode, out: string): Promise<ScenarioResult> {
  const findings: ScenarioResult['findings'] = [];
  const failures: string[] = [];
  const evidence: Record<string, unknown> = {};
  const name = `S2-${mode}`;
  const { page, errors } = await openProof(browser, base, name, { room: CAT_FLOW.room, profile: 'a', assets: mode, camera: 'overview', idle: 'pin' },
    PHONE, { scale: 1 });
  try {
    const start = await read(page);
    const phoneShot = async (label: string) => {
      await page.setViewportSize(PHONE);
      await waitProof(page, name, PHONE, errors);
      await shot(page, out, label);
      if (animals.length) await saveBeats(out, `${label}-cat`, await command<BeatShot[]>(page, { kind: 'captureNow', label: 'cat', actors: ['player'], animals: true }));
      await page.setViewportSize(TINY);
      await waitProof(page, name, TINY, errors);
    };
    const animals = start.animals;
    evidence['animalsAtStart'] = animals.map(({ id, kind, phase, clipName, canTravel, supportAnchored }) =>
      ({ id, kind, phase, clipName, canTravel, supportAnchored }));
    if (animals.length) {
      // The kid stands as far from the cat as the room's published stand spots allow, so the cat is in plain view.
      const away = await command<Record<string, unknown>>(page, { kind: 'awayFromCat' });
      evidence['awayFromCat'] = away;
      const covering = [...(away['obstaclesCoveringCat'] as string[] | undefined ?? []), ...(away['propsUnderCat'] as string[] | undefined ?? [])];
      if (covering.length) findings.push({ code: 'I_CAT_BASE_COVERED', message: `obstacle boxes and props under the cat's base: ${covering.join('; ')}` });
    }
    await shot(page, out, `${name}-0-start`);
    await page.setViewportSize(TINY);
    await waitProof(page, name, TINY, errors);
    if (mode === 'procedural') {
      // The explicit fallback: no animal model, so the stage builds no animal controller at all.
      if (animals.length !== 0) failures.push(`procedural pass has ${String(animals.length)} animal controllers`);
      return { scenario: 'S2', findings, failures, evidence };
    }
    // The enhanced pass is the gate; the starter pass records the same facts as findings.
    const report = (code: string, message: string) => {
      if (mode === 'enhanced') failures.push(`${code}: ${message}`);
      else findings.push({ code, message });
    };
    const cat = animals.find((animal) => animal.kind === 'cat');
    if (cat) await catStrip(browser, base, mode, out, evidence, failures);
    if (!cat) {
      report('E_NO_CAT_CONTROLLER', `${mode}: the living room has no cat animal controller`);
      return { scenario: 'S2', findings, failures, evidence };
    }
    const timeline: { t: number; phase: string; clip: string; x: number; z: number }[] = [];
    let elapsed = 0;
    let lastShot = '';
    let shots = 0;
    while (elapsed < CAT_FLOW.maxSeconds && !containsInOrder(compress(timeline), CAT_FLOW.expectedOrder)) {
      const chunk = await command<{ timeline: typeof timeline }>(page, { kind: 'advance', seconds: 1, stepMs: 100, sample: true });
      for (const sample of chunk.timeline) timeline.push({ ...sample, t: elapsed + sample.t });
      elapsed += 1;
      const clip = chunk.timeline.at(-1)?.clip ?? '';
      if (clip && clip !== lastShot) {
        lastShot = clip;
        if (shots < 10) { shots += 1; await phoneShot(`${name}-${String(elapsed).padStart(3, '0')}s-${clip}`); }
      }
    }
    const seen = compress(timeline);
    evidence['clipSequence'] = seen;
    evidence['phases'] = [...new Set(timeline.map(({ phase }) => phase))];
    evidence['virtualSeconds'] = elapsed;
    // Movement inside each walk leg and stillness inside each contiguous stand (a round trip ends where it began).
    const verdict = judgeCat(timeline);
    evidence['catLegs'] = verdict.legs.map((leg) => `${leg.kind} ${leg.from.toFixed(1)}-${leg.to.toFixed(1)}s n=${String(leg.samples)} path ${(leg.path * 100).toFixed(1)}cm extent ${(leg.extent * 100).toFixed(1)}cm`);
    evidence['moveWhileWalking'] = verdict.moved;
    evidence['stillWhenStopped'] = verdict.stillWhenStopped;
    if (!containsInOrder(seen, CAT_FLOW.expectedOrder)) {
      report('E_CAT_CYCLE', `cat clips ${seen.join(' > ')} never showed ${CAT_FLOW.expectedOrder.join(' > ')} in ${String(elapsed)} virtual seconds`);
    }
    if (!verdict.moved) report('E_CAT_NO_MOVE', `the cat did not move through each walk leg: ${verdict.problems.filter((item) => !item.startsWith('stand')).join('; ')}`);
    if (!verdict.stillWhenStopped) report('E_CAT_SLIDES', `the cat moved while its stand clip was playing: ${verdict.problems.filter((item) => item.startsWith('stand')).join('; ')}`);
  } catch (error) {
    failures.push(error instanceof Error ? error.message : String(error));
  } finally {
    failures.push(...errors);
    await page.close();
  }
  return { scenario: 'S2', findings, failures, evidence };
}
