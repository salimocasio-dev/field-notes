// S4: the flows must hold together. Pointer and accessibility give the same state, cancelling mid-drink
// adds no progress, reduced motion reaches the same step, a doorway tap changes rooms, and a restart
// with the network refused keeps the state and does not count an input twice. Real taps and the real
// HUD are used throughout; the harness reads the engine's own progress and never edits it.
import assert from 'node:assert/strict';
import type { Browser, Page } from 'playwright';
import type { Viewport } from './browser.ts';
import { FLOW_STATES, type AssetMode } from './proof-cases.ts';
import { eventsFor, tapTarget, until, UntilTimeout, type ScenarioResult } from './proof-flows.ts';
import { command, openProof, read, type Proof } from './proof-page.ts';
import { tapRow } from './proof-ui.ts';

const PHONE: Viewport = { width: 390, height: 844 };
const GLASS = { kind: 'item', id: 'ta_fh_front_drinking_glass' } as const;
const LIVING_ID = 'family_house_living';

type Params = Parameters<typeof openProof>[3];
const glassState = (extra: Partial<Params> = {}): Params => ({ room: FLOW_STATES.glass.room, profile: 'a', assets: 'procedural', camera: 'follow',
  idle: 'pin', step: FLOW_STATES.glass.step, script: FLOW_STATES.glass.script, ...extra });
const drinkState = (extra: Partial<Params> = {}): Params => ({ room: FLOW_STATES.drink.room, profile: 'a', assets: 'procedural', camera: 'follow',
  idle: 'pin', step: FLOW_STATES.drink.step, held: FLOW_STATES.drink.held, script: FLOW_STATES.drink.script, drinkable: true, ...extra });

const progressOf = (state: Proof) => JSON.stringify(state.progress);
const drinkRequests = (state: Proof) => state.requests.filter((request) => request.action === 'drink');
const hasDrinkEnded = (state: Proof) => state.actions.some(({ event }) => event.type === 'ended' &&
  drinkRequests(state).some((request) => request.actionId === event.actionId));

const GLASS_ROW = /vaso|glass/i;
const giveState = (extra: Partial<Params> = {}): Params => ({ room: 'front', profile: 'a', assets: 'procedural', camera: 'follow', idle: 'pin',
  step: 'q3GiveAbuela1', held: 'item_water', script: { porchDoor: 'closed', porchShutters: 'closed', abuelaAt: 'porch' }, ...extra });
const ABUELA = { kind: 'actor', id: 'abuela' } as const;

/** The drink, started from the real held pill, and waited for until its single ended event. */
async function drinkOnce(page: Page, label: string) {
  await page.getByTestId('town-held-pill').getByRole('button').click();
  const state = await until(page, `${label}: drink ended`, (value) => hasDrinkEnded(value), 90_000);
  return state;
}

export async function runIntegrity(browser: Browser, base: string, mode: AssetMode, options: { ci: boolean }): Promise<ScenarioResult> {
  const findings: ScenarioResult['findings'] = [];
  const failures: string[] = [];
  const evidence: Record<string, unknown> = {};
  const check = async (id: string, body: () => Promise<void>) => {
    try { await body(); } catch (error) {
      failures.push(`${id}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
      evidence[`${id}.failed`] = true;
    }
  };
  const open = async (id: string, params: Params, viewport = PHONE, motion: 'reduce' | 'no-preference' = 'no-preference') =>
    openProof(browser, base, `S4-${mode}-${id}`, { ...params, assets: mode }, viewport, { reducedMotion: motion, scale: 1 });

  // (a, b) The same accepted input by pointer and by the accessibility path: a thing (the glass) and a person (Abuela).
  for (const kind of [
    { id: 'glass', params: () => glassState(), target: GLASS as { kind: 'actor' | 'item'; id: string }, row: GLASS_ROW, step: 'q7PutGlass' },
    { id: 'abuela', params: () => giveState(), target: ABUELA as { kind: 'actor' | 'item'; id: string }, row: /abuela/i, step: 'q3PickWater2' },
  ]) {
    await check(`pointer-vs-accessibility-${kind.id}`, async () => {
      const pointer = await open(`pointer-${kind.id}`, kind.params());
      let byPointer: Proof;
      try {
        await tapTarget(pointer.page, kind.target);
        byPointer = await until(pointer.page, `${kind.id} by pointer`, (state) => state.step === kind.step, 60_000);
        if (pointer.errors.length) failures.push(...pointer.errors);
      } finally { await pointer.page.close(); }
      const access = await open(`access-${kind.id}`, kind.params());
      try {
        evidence[`accessibilityRow.${kind.id}`] = await tapRow(access.page, kind.row);
        const byAccess = await until(access.page, `${kind.id} by accessibility`, (state) => state.step === kind.step, 60_000);
        evidence[`pointerProgress.${kind.id}`] = byPointer.progress;
        evidence[`accessProgress.${kind.id}`] = byAccess.progress;
        assert.equal(progressOf(byAccess), progressOf(byPointer), `the accessibility path left a different engine state than the pointer (${kind.id})`);
        const owner = (state: Proof) => Object.values(state.heldBy).find((value) => value !== null) ?? null;
        assert.equal(owner(byAccess), owner(byPointer), 'the stage shows the held thing differently');
        if (access.errors.length) failures.push(...access.errors);
      } finally { await access.page.close(); }
    });
  }

  // (c) Changing room during the drink cancels it and adds no progress after the accept.
  await check('cancel-by-room-change', async () => {
    const { page, errors } = await open('cancel', drinkState());
    try {
      const before = await read(page);
      assert.equal(before.heldCanDrink, true, 'the water is not drinkable in the restored state');
      const accepted = await page.evaluate(async () => {
        const wait = <T,>(test: () => T | null | false) => new Promise<T>((resolve, reject) => {
          const started = performance.now();
          const tick = () => {
            const value = test();
            if (value) resolve(value);
            else if (performance.now() - started > 8_000) reject(new Error('timed out waiting in the page'));
            else requestAnimationFrame(tick);
          };
          tick();
        });
        const qa = () => window.__HOUSE_PROOF__;
        document.querySelector<HTMLElement>('[data-testid="town-held-pill"] button')?.click();
        await wait(() => qa()?.requests.some((request) => request.action === 'drink'));
        const progress = JSON.stringify(qa()?.progress);
        document.querySelector<HTMLElement>('.town-room-plate')?.click();
        const tile = await wait(() => [...document.querySelectorAll<HTMLElement>('.town-room-switcher__tile')]
          .find((node) => node.dataset['current'] === 'false' && /living/.test(node.dataset['room'] ?? '')));
        tile?.click();
        return progress;
      });
      const after = await until(page, 'drink ended after the room pick', (state) => hasDrinkEnded(state), 60_000);
      // The walk to the picked room may still be going; its end is recorded, not required.
      evidence['sceneAfterCancel'] = (await page.waitForFunction(() => window.__HOUSE_PROOF__?.scene === 'family_house_living', undefined,
        { timeout: 20_000, polling: 200 }).then(() => 'family_house_living', () => 'still ' + String(after.scene)));
      const request = drinkRequests(after).at(-1);
      assert(request, 'no drink request');
      const events = eventsFor(after, request.actionId);
      const ended = events.filter((event) => event.type === 'ended');
      evidence['cancelEvents'] = events.map((event) => event.type === 'ended' ? `ended:${event.outcome}:${String(event.reason)}` : event.type === 'contact' ? `contact:${event.contactId}` : event.type);
      assert.equal(ended.length, 1, 'the cancelled drink must end exactly once');
      const end = ended[0];
      assert(end?.type === 'ended' && (end.outcome === 'cancelled' || end.outcome === 'interrupted'), `the drink ended as ${JSON.stringify(end)}`);
      assert.equal(events.some((event) => event.type === 'contact' && event.contactId === 'sip' &&
        events.indexOf(event) > events.findIndex((other) => other.type === 'ended')), false, 'a sip landed after the cancel');
      await page.waitForTimeout(1_500);
      const settled = await read(page);
      evidence['progressAtAccept'] = JSON.parse(accepted) as unknown;
      evidence['progressAfterCancel'] = settled.progress;
      assert.equal(progressOf(settled), accepted, 'progress moved after the cancel');
      assert.equal(drinkRequests(settled).length, 1, 'more than one drink request was started');
      evidence['mapOpensInScriptedMode'] = 'the map button exists only in free mode, so the map path is not reachable here';
      if (errors.length) failures.push(...errors);
    } finally { await page.close(); }
  });

  // (d) Reduced motion settles with the same step and progress as the animated drink.
  if (!options.ci) {
    await check('reduced-motion', async () => {
      const run = async (motion: 'reduce' | 'no-preference') => {
        const { page, errors } = await open(`motion-${motion}`, drinkState(), PHONE, motion);
        try {
          const ended = await drinkOnce(page, motion);
          const request = drinkRequests(ended).at(-1);
          assert(request, 'no drink request');
          const accepted = eventsFor(ended, request.actionId).find((event) => event.type === 'accepted');
          const after = await until(page, `${motion}: next step`, (state) => state.step === 'q6JuiceOffer' && state.choices.length > 0, 90_000);
          if (errors.length) failures.push(...errors);
          return { progress: after.progress, steps: after.steps, presentation: accepted?.type === 'accepted' ? `${accepted.presentation}:${accepted.degraded.join(',')}` : 'none' };
        } finally { await page.close(); }
      };
      const normal = await run('no-preference');
      const reduced = await run('reduce');
      evidence['motion'] = { normal: normal.presentation, reduced: reduced.presentation };
      assert.equal(JSON.stringify(reduced.progress), JSON.stringify(normal.progress), 'reduced motion ended with different progress');
      assert.deepEqual(reduced.steps, normal.steps, 'reduced motion walked different steps');
    });
  }

  // (e) A doorway tap changes room once and leaves the progress alone.
  await check('doorway-room-change', async () => {
    // `q9EnterKitchen` is the story's own step for this door, so the tap is the one the story asks for.
    const { page, errors } = await open('doorway', { room: 'living', profile: 'a', assets: mode, camera: 'follow', idle: 'pin', step: 'q9EnterKitchen',
      script: { porchDoor: 'closed', abuelaAt: 'kitchen' } });
    try {
      const before = await read(page);
      await tapTarget(page, { kind: 'doorway', id: 'door_to_kitchen' });
      const inKitchen = await until(page, 'kitchen', (state) => state.scene === 'family_house_kitchen' && state.ready, 60_000);
      evidence['doorwayProgress'] = { before: before.progress, after: inKitchen.progress };
      const done = inKitchen.progress?.completedQuests ?? [];
      assert.equal(new Set(done).size, done.length, 'a quest was completed twice');
      assert.equal(inKitchen.steps.filter((name) => name === 'q9EnterKitchen').length, 1, 'the entering step ran more than once');
      await page.waitForTimeout(1_000);
      // The way back is recorded, not gated: the story may keep its own door shut at this step. Only a
      // refused return (the room does not change after the tap, a timeout) becomes the finding; a failed tap,
      // a stage error, a page error or a duplicate quest progress is a failure.
      await tapTarget(page, { kind: 'doorway', id: 'door_to_living' });
      let back: Proof | null = null;
      try {
        back = await until(page, 'back in the living room', (state) => state.scene === LIVING_ID && state.ready, 25_000);
      } catch (error) {
        if (!(error instanceof UntilTimeout)) throw error;
        const state = await read(page);
        findings.push({ code: 'E_DOORWAY_BACK_NO_CHANGE', message: `tapping door_to_living in the kitchen at ${String(state.step)} did not return to the living room: ${error.message.split('\n')[0] ?? ''}` });
      }
      if (back) {
        evidence['doorwayBack'] = back.progress;
        const again = back.progress?.completedQuests ?? [];
        assert.equal(new Set(again).size, again.length, 'a quest was completed twice on the way back');
      }
      const final = await read(page);
      assert.deepEqual(final.errors, [], 'stage errors after the doorway taps');
    } finally {
      failures.push(...errors);
      await page.close();
    }
  });

  // (f) Restart with every outside request refused: same state, the same word progress, and the same input
  // sent again is not counted twice. Two inputs: the glass (no words) and giving Abuela the water (graded words).
  for (const kind of [
    { id: 'glass', params: () => glassState({ persist: true }), target: GLASS as { kind: 'actor' | 'item'; id: string }, row: GLASS_ROW, step: 'q7PutGlass' },
    { id: 'abuela', params: () => giveState({ persist: true }), target: ABUELA as { kind: 'actor' | 'item'; id: string }, row: /abuela/i, step: 'q3PickWater2' },
  ]) {
    await check(`offline-restart-${kind.id}`, async () => {
      const { page, errors } = await open(`offline-${kind.id}`, kind.params());
      try {
        await tapTarget(page, kind.target);
        const before = await until(page, `${kind.id} accepted`, (state) => state.step === kind.step, 60_000);
        await page.waitForTimeout(800);
        await command(page, { kind: 'save' });
        const kvBefore = JSON.stringify(await command(page, { kind: 'kv' }));
        evidence[`wordStoreKeys.${kind.id}`] = Object.keys(JSON.parse(kvBefore) as object);
        const blockedBefore = errors.filter((error) => error.startsWith('blocked remote request')).length;
        await page.reload({ waitUntil: 'load' });
        await page.waitForFunction(() => window.__HOUSE_PROOF__?.ready === true && window.__HOUSE_PROOF__.frames > 2, undefined, { timeout: 90_000, polling: 150 });
        const restored = await read(page);
        const blocked = errors.filter((error) => error.startsWith('blocked remote request')).length;
        evidence[`offlineBlockedRequests.${kind.id}`] = blocked;
        assert.equal(blocked - blockedBefore, 0, 'the restart tried to reach the network');
        assert.equal(blocked, 0, 'the page tried to reach the network');
        assert.equal(progressOf(restored), progressOf(before), 'the restart changed the engine state');
        const kvRestored = JSON.stringify(await command(page, { kind: 'kv' }));
        assert.equal(kvRestored, kvBefore, 'the restart changed the stored word progress');
        // The same accepted input again, by the accessibility path (a click at the old spot could land on another target).
        await tapRow(page, kind.row);
        await page.waitForTimeout(1_500);
        const again = await read(page);
        assert.equal(progressOf(again), progressOf(restored), 'sending the same input again moved the progress');
        assert.equal(JSON.stringify(await command(page, { kind: 'kv' })), kvBefore, 'sending the same input again changed the stored word progress');
        evidence[`restartProgress.${kind.id}`] = { before: before.progress, after: restored.progress, wordEntries: Object.keys(JSON.parse(kvBefore) as object).length };
        const realErrors = errors.filter((error) => !error.startsWith('blocked remote request'));
        if (realErrors.length) failures.push(...realErrors);
      } finally { await page.close(); }
    });
  }

  return { scenario: 'S4', findings, failures, evidence };
}
