// Scenario drivers for the Family House proof: S1 (Abuela's water, the drink and a declined juice)
// and S2 (the living-room cat). Both use real input: pointer clicks on the canvas and on the
// production HUD buttons, never engine calls.
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Browser, Page } from 'playwright';
import { settle, type Viewport } from './browser.ts';
import { CAT_FLOW, WATER_FLOW, WATER_TRANSFERS, type AssetMode } from './proof-cases.ts';
import { command, openProof, read, waitProof, type Proof } from './proof-page.ts';
import { compress, containsInOrder, judgeCatCycle, sampleGaps } from './proof-cat.ts';
import { judgeAction, judgeAfterDecline, judgeDrinkRequests, judgeOwner, judgeVesselHeld, unlistedRequests } from './proof-outcome.ts';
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
  for (;;) {
    // A stage error fails the wait even when the predicate is already true.
    if (state.errors.length) throw new Error(`${label}: stage errors ${state.errors.join('; ')}`);
    if (test(state)) return state;
    if (Date.now() > deadline) {
      throw new UntilTimeout(`${label}: timed out at step ${String(state.step)} held ${String(state.heldItemId)} caption "${String(state.caption)}" actions ${String(state.actions.length)}`);
    }
    await page.waitForTimeout(150);
    state = await read(page);
  }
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
  const { page } = await openProof(browser, base, name, {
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

    const requestsBefore = state.requests.length;
    await tapTarget(page, WATER_FLOW.abuela);
    state = await until(page, 'ask water', (value) => value.step !== 'q6NeedThirst');
    evidence['afterTapAbuela'] = state.step;
    await shot(page, out, `${name}-2-ask-water`);

    // Wait for exactly one allowed transfer of the water to have been requested AND to have ended, judge it, and read the owner,
    // all before the drink: the engine's step and the first request can arrive well before the water is in the kid's hand.
    const transferRequests = (value: Proof) => value.requests.slice(requestsBefore).filter((request) => WATER_TRANSFERS.some((alt) => alt.action === request.action && alt.actor === request.actor));
    const endedOrRejected = (value: Proof, actionId: string) => eventsFor(value, actionId).some((event) => event.type === 'ended' || event.type === 'rejected');
    try {
      state = await until(page, 'water transfer', (value) => {
        const found = transferRequests(value);
        return found.length > 0 && found.every((request) => endedOrRejected(value, request.actionId));
      }, 90_000);
    } catch (error) {
      if (!(error instanceof UntilTimeout)) throw error;
      const last = await read(page);
      const found = transferRequests(last);
      throw new Error(`${error.message}; ${found.length === 0 ? 'no allowed transfer (pickUp by player or handOff by Abuela) was ever requested' : `the transfer ${found.map((request) => `${request.action}:${request.actor}`).join(',')} was requested but never ended (events ${found.map((request) => eventsFor(last, request.actionId).map((event) => event.type).join('>')).join(' | ')})`}`, { cause: error });
    }
    const transfers = transferRequests(state);
    evidence['transfers'] = transfers.map((request) => `${request.action}:${request.actor}`);
    evidence['handOffRequests'] = transfers.filter((request) => request.action === 'handOff').length;
    if (transfers.length !== 1) failures.push(`the water changed hands ${String(transfers.length)} times (${transfers.map((request) => `${request.action}:${request.actor}`).join(', ') || 'none'}), expected exactly one of ${WATER_TRANSFERS.map((alt) => `${alt.action}:${alt.actor}`).join(' or ')}`);
    for (const request of transfers) {
      const alt = WATER_TRANSFERS.find((item) => item.action === request.action && item.actor === request.actor);
      if (alt) for (const problem of judgeAction(alt, request, eventsFor(state, request.actionId))) failures.push(`water transfer ${request.action}: ${problem}`);
    }
    for (const problem of unlistedRequests(state.requests.slice(requestsBefore), WATER_TRANSFERS)) failures.push(`water transfer: ${problem}`);
    const ownerProblem = judgeOwner(state.heldBy, WATER_FLOW.waterProps, 'player');
    evidence['waterOwner'] = WATER_FLOW.waterProps.map((id) => state.heldBy[id]).find((value) => value !== null && value !== undefined) ?? null;
    if (ownerProblem) failures.push(ownerProblem);
    if (!transfers.some((request) => request.action === 'handOff')) {
      findings.push({ code: 'E_NO_HANDOFF_ACTION', message: `no stage handOff action fired from Abuela while the water changed hands (requests: ${state.requests.map((r) => `${r.action}:${r.actor}`).join(', ') || 'none'})` });
    }
    // The pictures of the transfer (accept, each contact, end), kept with the other beats instead of being discarded.
    const transferBeats = await saveBeats(out, `${name}-3-transfer`, await command<BeatShot[]>(page, { kind: 'takeBeats' }));
    evidence['transferVisibility'] = transferBeats;
    findings.push(...floatingFindings('S1 water transfer', transferBeats, () => 'transfer'));
    const transferWorst = worstVisibility(transferBeats);
    if (transferWorst && transferWorst.player < 0.5) {
      findings.push({ code: 'E_PLAYER_HIDDEN', message: `S1 water transfer at ${transferWorst.label}: the kid is ${String(Math.round(transferWorst.player * 100))}% visible, hidden by ${JSON.stringify(transferWorst.hiders)}` });
    }

    state = await until(page, 'water in hand', (value) => value.step === 'q6DrinkWater', 90_000);
    assert.equal(state.heldItemId, WATER_FLOW.waterItem, 'the kid is not holding the water from Abuela');
    await shot(page, out, `${name}-3-holding-water`);

    const before = state.requests.filter((request) => request.action === 'drink').length;
    await page.getByTestId('town-held-pill').getByRole('button').click();
    state = await until(page, 'drink action ended', (value) => value.requests.filter((r) => r.action === 'drink').length > before &&
      value.actions.some(({ event }) => event.type === 'ended' && value.requests.some((r) => r.action === 'drink' && r.actionId === event.actionId)), 60_000);
    const drink = state.requests.filter((request) => request.action === 'drink').at(-1);
    assert(drink, 'no drink request');
    const drinkEvents = eventsFor(state, drink.actionId);
    evidence['drinkEvents'] = drinkEvents.map((event) => event.type === 'contact' ? `contact:${event.contactId}` : event.type);
    evidence['drinkHeldBy'] = state.actions.filter(({ event }) => event.actionId === drink.actionId).map(({ heldBy }) => heldBy);
    for (const problem of judgeAction({ action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'], vessel: WATER_FLOW.waterVessel }, drink, drinkEvents)) failures.push(`drink: ${problem}`);
    // The kid holds the water glass from acceptance through the sip, and it goes back to the world when the drink ends.
    for (const problem of judgeVesselHeld(state.actions, drink.actionId, WATER_FLOW.waterVessel, 'player')) failures.push(`drink: ${problem}`);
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
    const requestsAtDecline = state.requests.length;
    await page.getByTestId('town-house-choices').getByRole('button').nth(index).click();

    state = await until(page, 'declined juice, glass step', (value) => value.step === 'q7PickGlass', 120_000);
    // Anything the stage is asked to do after the decline arrives within moments of the step change.
    await page.waitForTimeout(1_500);
    state = await read(page);
    const afterDecline = state.requests.slice(requestsAtDecline);
    evidence['requestsAfterDecline'] = afterDecline.map((request) => `${request.actionId}: ${request.action} by ${request.actor}${request.partner ? ` to ${request.partner}` : ''} [${request.mode}]`);
    for (const problem of judgeAfterDecline(afterDecline)) failures.push(`after the decline: ${problem}`);
    evidence['drinkRequestsTotal'] = state.requests.filter((request) => request.action === 'drink').length;
    // Exactly one drink was requested in the whole flow, and by the player.
    failures.push(...judgeDrinkRequests(state.requests, 'S1'));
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
    await page.close();
  }
  return { scenario: 'S1', findings, failures, evidence };
}

/**
 * One strip of the cat's phases: the follow camera at device scale 3 (the capture frame is drawn at pixel ratio 3), about
 * 90 x 90 CSS px around the cat scaled up to 540 px, one tile per new clip, stitched left to right.
 */
async function catStrip(browser: Browser, base: string, mode: AssetMode, out: string, evidence: Record<string, unknown>) {
  const name = `S2-${mode}-strip`;
  const { page } = await openProof(browser, base, name, { room: CAT_FLOW.room, profile: 'a', assets: mode, camera: 'follow', idle: 'pin' }, PHONE, { scale: 3 });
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
    await page.close();
  }
}

/**
 * The pictures of the cat's cycle on a fresh page, taken in 1 s chunks and never judged: the real animation-frame loop runs between
 * chunks here, which is why nothing about this pass is a measurement (the judged timeline is runCat's single advance).
 */
async function catShots(browser: Browser, base: string, mode: AssetMode, out: string) {
  const name = `S2-${mode}`;
  const { page, errors } = await openProof(browser, base, `${name}-pictures`, { room: CAT_FLOW.room, profile: 'a', assets: mode, camera: 'overview', idle: 'pin' }, PHONE, { scale: 1 });
  try {
    await command(page, { kind: 'awayFromCat' });
    await page.setViewportSize(TINY);
    await waitProof(page, name, TINY, errors);
    const seenClips: string[] = [];
    let last = '';
    let shots = 0;
    for (let second = 0; second < CAT_FLOW.maxSeconds && shots < 10 && !containsInOrder(seenClips, CAT_FLOW.expectedOrder); second += 1) {
      const chunk = await command<{ timeline: { clip: string }[] }>(page, { kind: 'advance', seconds: 1, stepMs: 100, sample: true });
      for (const sample of chunk.timeline) if (seenClips.at(-1) !== sample.clip) seenClips.push(sample.clip);
      const clip = chunk.timeline.at(-1)?.clip ?? '';
      if (clip && clip !== last) {
        last = clip; shots += 1;
        const label = `${name}-${String(second + 1).padStart(3, '0')}s-${clip}`;
        await page.setViewportSize(PHONE);
        await waitProof(page, name, PHONE, errors);
        await shot(page, out, label);
        await saveBeats(out, `${label}-cat`, await command<BeatShot[]>(page, { kind: 'captureNow', label: 'cat', actors: ['player'], animals: true }));
        await page.setViewportSize(TINY);
        await waitProof(page, name, TINY, errors);
      }
    }
  } finally {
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
    if (cat) await catStrip(browser, base, mode, out, evidence);
    if (!cat) {
      report('E_NO_CAT_CONTROLLER', `${mode}: the living room has no cat animal controller`);
      return { scenario: 'S2', findings, failures, evidence };
    }
    // The judged timeline is ONE uninterrupted `advance`: the page steps the stage in a single synchronous loop and stops itself the
    // moment the expected order has been seen, so the stage's real animation-frame loop cannot move the cat between two samples.
    // Pictures are taken afterwards on a fresh page and never judged (catShots).
    const STEP_MS = 100;
    const run = await command<{ timeline: { t: number; phase: string; clip: string; x: number; z: number }[]; stepSeconds: number; orderSeen: boolean | null; steps: number; drawn: number }>(page,
      { kind: 'advance', seconds: CAT_FLOW.maxSeconds, stepMs: STEP_MS, sample: true, until: CAT_FLOW.expectedOrder });
    const timeline = run.timeline;
    const elapsed = timeline.at(-1)?.t ?? 0;
    const seen = compress(timeline);
    evidence['clipSequence'] = seen;
    evidence['phases'] = [...new Set(timeline.map(({ phase }) => phase))];
    evidence['virtualSeconds'] = elapsed;
    evidence['samples'] = timeline.length;
    const gaps = sampleGaps(timeline, STEP_MS / 1000);
    // A gap or an empty timeline is a fault of the harness, never a verdict on the cat.
    if (timeline.length === 0) failures.push('E_CAT_HARNESS: the advance recorded no cat sample');
    for (const gap of gaps) failures.push(`E_CAT_HARNESS: ${gap}`);
    // Every frame the renderer drew during the command was one of the command's own steps: the real animation-frame loop did not run in between.
    evidence['advanceFrames'] = { steps: run.steps, drawn: run.drawn };
    if (run.drawn !== run.steps) failures.push(`E_CAT_HARNESS: the renderer drew ${String(run.drawn)} frames during ${String(run.steps)} sampled steps`);
    // A harness fault is the whole verdict: no product verdict is given on a timeline that was not measured properly.
    if (failures.some((failure) => failure.startsWith('E_CAT_HARNESS'))) return { scenario: 'S2', findings, failures, evidence };
    // Movement inside each walk leg and stillness inside each contiguous stand (a round trip ends where it began), judged from the start of the
    // matched cycle: a cat that is mid-walk when the page opens is not part of the cycle under test.
    const verdict = judgeCatCycle(timeline, CAT_FLOW.expectedOrder);
    evidence['cycleStart'] = verdict.start === null ? 'no cycle matched: the whole timeline was judged' : { sample: verdict.start, seconds: timeline[verdict.start]?.t, droppedSamples: verdict.dropped };
    evidence['catLegs'] = verdict.legs.map((leg) => `${leg.kind} ${leg.from.toFixed(1)}-${leg.to.toFixed(1)}s n=${String(leg.samples)} path ${(leg.path * 100).toFixed(1)}cm extent ${(leg.extent * 100).toFixed(1)}cm`);
    evidence['moveWhileWalking'] = verdict.moved;
    evidence['stillWhenStopped'] = verdict.stillWhenStopped;
    if (!containsInOrder(seen, CAT_FLOW.expectedOrder)) {
      report('E_CAT_CYCLE', `cat clips ${seen.join(' > ')} never showed ${CAT_FLOW.expectedOrder.join(' > ')} in ${String(elapsed)} virtual seconds`);
    }
    if (!verdict.moved) report('E_CAT_NO_MOVE', `the cat did not move through each walk leg: ${verdict.problems.filter((item) => !item.startsWith('stand')).join('; ')}`);
    if (!verdict.stillWhenStopped) report('E_CAT_SLIDES', `the cat moved while its stand clip was playing: ${verdict.problems.filter((item) => item.startsWith('stand')).join('; ')}`);
    await catShots(browser, base, mode, out);
  } catch (error) {
    failures.push(error instanceof Error ? error.message : String(error));
  } finally {
    await page.close();
  }
  return { scenario: 'S2', findings, failures, evidence };
}
