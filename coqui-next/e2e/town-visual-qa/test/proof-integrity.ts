// S4: the flows must hold together. Pointer and accessibility give the same state, cancelling mid-drink
// adds no progress, reduced motion reaches the same step, a doorway tap changes rooms, and a restart
// with the network refused keeps the state and does not count an input twice. Real taps and the real
// HUD are used throughout; the harness reads the engine's own progress and never edits it.
import assert from 'node:assert/strict';
import type { Browser, Page } from 'playwright';
import type { Viewport } from './browser.ts';
import { FLOW_STATES, WATER_FLOW, type AssetMode } from './proof-cases.ts';
import { eventsFor, tapTarget, until, UntilTimeout, type ScenarioResult } from './proof-flows.ts';
import { judgeAction, judgeCancel, judgeDrinkRequests, judgeOwner, judgeOwnerAtContact, judgePresentation, judgeVesselHeld, lateEvents, unlistedRequests, type ExpectedAction } from './proof-outcome.ts';
import { checkBeforeReload, command, openProof, read, type Proof } from './proof-page.ts';
import { judgeWordAdded, judgeWordsKept, readWords } from './proof-words.ts';
import { tapRow } from './proof-ui.ts';

const PHONE: Viewport = { width: 390, height: 844 };
const GLASS = { kind: 'item', id: 'ta_fh_front_drinking_glass' } as const;
const LIVING_ID = 'family_house_living';

type Params = Parameters<typeof openProof>[3];
const glassState = (extra: Partial<Params> = {}): Params => ({ room: FLOW_STATES.glass.room, profile: 'a', assets: 'procedural', camera: 'follow',
  idle: 'pin', step: FLOW_STATES.glass.step, script: FLOW_STATES.glass.script, ...extra });
const drinkState = (extra: Partial<Params> = {}): Params => ({ room: FLOW_STATES.drink.room, profile: 'a', assets: 'procedural', camera: 'follow',
  idle: 'pin', step: FLOW_STATES.drink.step, held: FLOW_STATES.drink.held, script: FLOW_STATES.drink.script, drinkable: true, ...extra });

/** The kid's drink, written by hand: one sip, a one-shot, ended `finished` (in the animated and the reduced-motion path alike). */
const DRINK: ExpectedAction = { action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'], vessel: WATER_FLOW.waterVessel };
/** The two inputs S4 repeats: lifting the glass, and giving Abuela the water (written by hand). */
const GLASS_PICK: ExpectedAction = { action: 'pickUp', actor: 'player', mode: 'oneShot', contacts: ['grab'] };
const GIVE_WATER: ExpectedAction = { action: 'handOff', actor: 'player', partner: 'abuela', mode: 'oneShot', contacts: ['transfer'] };
const GLASS_PROPS = ['ta_fh_front_drinking_glass', 'porch_chair_empty_glass'] as const;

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
    { id: 'glass', params: () => glassState(), target: GLASS as { kind: 'actor' | 'item'; id: string }, row: GLASS_ROW, step: 'q7PutGlass',
      expected: GLASS_PICK, props: GLASS_PROPS as readonly string[], owner: 'player', ownerAt: 'end' as 'end' | 'transfer', endOwner: undefined as string | null | undefined },
    { id: 'abuela', params: () => giveState(), target: ABUELA as { kind: 'actor' | 'item'; id: string }, row: /abuela/i, step: 'q3PickWater2',
      expected: GIVE_WATER, props: WATER_FLOW.waterProps as readonly string[], owner: 'abuela', ownerAt: 'transfer' as 'end' | 'transfer', endOwner: null as string | null | undefined },
  ]) {
    await check(`pointer-vs-accessibility-${kind.id}`, async () => {
      // Each path is waited on until the action itself has ended (the engine's step can change before the stage has acted), judged
      // against the hand-written expectation, and must leave the real owner; only then are the two paths compared.
      const settled = async (page: Page, label: string, requestsBefore: number) => {
        const state = await until(page, `${kind.id} ${label}`, (value) => value.step === kind.step && value.requests.some((request) => request.action === kind.expected.action && request.actor === kind.expected.actor
          && eventsFor(value, request.actionId).some((event) => event.type === 'ended' || event.type === 'rejected')), 60_000);
        const requests = state.requests.filter((request) => request.action === kind.expected.action && request.actor === kind.expected.actor);
        if (requests.length !== 1) failures.push(`${kind.id} ${label}: ${String(requests.length)} ${kind.expected.action} requests, expected one`);
        const request = requests[0];
        if (request) for (const problem of judgeAction(kind.expected, request, eventsFor(state, request.actionId))) failures.push(`${kind.id} ${label}: ${problem}`);
        // The glass stays in the kid's hand when the pick-up ends. Water handed to Abuela is hers when the transfer lands and goes back to the world
        // when the action ends (a refillable vessel, town-action-runner.ts:1093-1114), so her ownership is read at the transfer contact.
        const ownerProblem = kind.ownerAt === 'transfer' && request
          ? judgeOwnerAtContact(state.actions, request.actionId, 'transfer', kind.props, kind.owner)
          : judgeOwner(state.heldBy, kind.props, kind.owner);
        if (ownerProblem) failures.push(`${kind.id} ${label}: ${ownerProblem}`);
        // Water handed to Abuela goes back to the world when the action ends: nobody owns the vessel afterwards.
        const endProblem = kind.endOwner === undefined ? null : judgeOwner(state.heldBy, kind.props, kind.endOwner);
        if (endProblem) failures.push(`${kind.id} ${label}: after the end: ${endProblem}`);
        // Only the requests this input caused (the restore of a held item at entry is not one).
        for (const problem of unlistedRequests(state.requests.slice(requestsBefore), [kind.expected])) failures.push(`${kind.id} ${label}: ${problem}`);
        evidence[`events.${kind.id}.${label}`] = request ? eventsFor(state, request.actionId).map((event) => event.type === 'contact' ? `contact:${event.contactId}` : event.type === 'ended' ? `ended:${event.outcome}` : event.type) : [];
        return state;
      };
      const pointer = await open(`pointer-${kind.id}`, kind.params());
      let byPointer: Proof;
      try {
        const requestsBefore = (await read(pointer.page)).requests.length;
        await tapTarget(pointer.page, kind.target);
        byPointer = await settled(pointer.page, 'by pointer', requestsBefore);
      } finally { await pointer.page.close(); }
      const access = await open(`access-${kind.id}`, kind.params());
      try {
        const requestsBefore = (await read(access.page)).requests.length;
        evidence[`accessibilityRow.${kind.id}`] = await tapRow(access.page, kind.row);
        const byAccess = await settled(access.page, 'by accessibility', requestsBefore);
        evidence[`pointerProgress.${kind.id}`] = byPointer.progress;
        evidence[`accessProgress.${kind.id}`] = byAccess.progress;
        assert.equal(progressOf(byAccess), progressOf(byPointer), `the accessibility path left a different engine state than the pointer (${kind.id})`);
        const owner = (state: Proof) => kind.props.map((id) => state.heldBy[id]).find((value) => value !== null && value !== undefined) ?? null;
        assert.equal(owner(byAccess), owner(byPointer), 'the stage shows the held thing differently');
      } finally { await access.page.close(); }
    });
  }

  // (c) Changing room during the drink cancels it and adds no progress after the accept.
  await check('cancel-by-room-change', async () => {
    const { page } = await open('cancel', drinkState());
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
      evidence['cancelEvents'] = events.map((event) => event.type === 'ended' ? `ended:${event.outcome}:${String(event.reason)}` : event.type === 'contact' ? `contact:${event.contactId}` : event.type);
      for (const problem of judgeCancel(events)) failures.push(`cancel: ${problem}`);
      await page.waitForTimeout(1_500);
      const settled = await read(page);
      evidence['progressAtAccept'] = JSON.parse(accepted) as unknown;
      evidence['progressAfterCancel'] = settled.progress;
      assert.equal(progressOf(settled), accepted, 'progress moved after the cancel');
      // The settled read judges the same stream again: nothing late arrived, and it is still a proper cancel.
      const settledRequest = drinkRequests(settled).at(-1);
      const settledEvents = settledRequest ? eventsFor(settled, settledRequest.actionId) : [];
      for (const problem of judgeCancel(settledEvents)) failures.push(`cancel (settled read): ${problem}`);
      for (const problem of lateEvents(events, settledEvents)) failures.push(`cancel: ${problem}`);
      for (const problem of judgeDrinkRequests(settled.requests, 'cancel')) failures.push(problem);
      evidence['mapOpensInScriptedMode'] = 'the map button exists only in free mode, so the map path is not reachable here';
    } finally { await page.close(); }
  });

  // (d) Reduced motion settles with the same step and progress as the animated drink.
  if (!options.ci) {
    await check('reduced-motion', async () => {
      const run = async (motion: 'reduce' | 'no-preference') => {
        const { page } = await open(`motion-${motion}`, drinkState(), PHONE, motion);
        try {
          const ended = await drinkOnce(page, motion);
          const request = drinkRequests(ended).at(-1);
          assert(request, 'no drink request');
          const drinkEvents = eventsFor(ended, request.actionId);
          // Both paths must finish the drink with its sip: a reduced-motion ending of any other kind is a failure to report, not to accept.
          for (const problem of judgeAction(DRINK, request, drinkEvents)) failures.push(`${motion}: ${problem}`);
          for (const problem of judgeVesselHeld(ended.actions, request.actionId, WATER_FLOW.waterVessel, 'player')) failures.push(`${motion}: ${problem}`);
          for (const problem of judgeDrinkRequests(ended.requests, motion)) failures.push(problem);
          evidence[`drinkEvents.${motion}`] = drinkEvents.map((event) => event.type === 'contact' ? `contact:${event.contactId}` : event.type === 'ended' ? `ended:${event.outcome}` : event.type);
          const accepted = drinkEvents.find((event) => event.type === 'accepted');
          const after = await until(page, `${motion}: next step`, (state) => state.step === 'q6JuiceOffer' && state.choices.length > 0, 90_000);
          const facts = accepted?.type === 'accepted' ? { presentation: accepted.presentation, degraded: [...accepted.degraded] } : null;
          return { progress: after.progress, steps: after.steps, facts, presentation: facts ? `${facts.presentation}:${facts.degraded.join(',')}` : 'none' };
        } finally { await page.close(); }
      };
      const normal = await run('no-preference');
      const reduced = await run('reduce');
      evidence['motion'] = { normal: normal.presentation, reduced: reduced.presentation };
      // The preference must reach the stage: the animated drink plays, the reduced one settles and says why (the contract's rule).
      for (const problem of judgePresentation(normal.facts, reduced.facts)) failures.push(`reduced motion: ${problem}`);
      assert.equal(JSON.stringify(reduced.progress), JSON.stringify(normal.progress), 'reduced motion ended with different progress');
      assert.deepEqual(reduced.steps, normal.steps, 'reduced motion walked different steps');
    });
  }

  // (e) A doorway tap changes room once and leaves the progress alone.
  await check('doorway-room-change', async () => {
    // `q9EnterKitchen` is the story's own step for this door, so the tap is the one the story asks for.
    const { page } = await open('doorway', { room: 'living', profile: 'a', assets: mode, camera: 'follow', idle: 'pin', step: 'q9EnterKitchen',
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
    } finally {
      await page.close();
    }
  });

  // (f) Restart with every outside request refused: same state, the same word progress, and the same input
  // sent again is not counted twice. Two inputs: the glass (no words) and giving Abuela the water (graded words: it teaches `toma`).
  for (const kind of [
    { id: 'glass', params: () => glassState({ persist: true }), target: GLASS as { kind: 'actor' | 'item'; id: string }, row: GLASS_ROW, step: 'q7PutGlass', expected: GLASS_PICK, teaches: false },
    { id: 'abuela', params: () => giveState({ persist: true }), target: ABUELA as { kind: 'actor' | 'item'; id: string }, row: /abuela/i, step: 'q3PickWater2', expected: GIVE_WATER, teaches: true },
  ]) {
    await check(`offline-restart-${kind.id}`, async () => {
      const { page, errors } = await open(`offline-${kind.id}`, kind.params());
      try {
        // The word store as it is after the first flush and before the input.
        const dumpOf = async () => await command<Record<string, string>>(page, { kind: 'kv' });
        const kvStart = await dumpOf();
        const requestsBefore = (await read(page)).requests.length;
        await tapTarget(page, kind.target);
        // The stage's action has ended before the state is saved and restored (the engine's step can change while it is still acting).
        const before = await until(page, `${kind.id} action ended`, (state) => state.step === kind.step && state.requests.some((request) => request.action === kind.expected.action && eventsFor(state, request.actionId).some((event) => event.type === 'ended' || event.type === 'rejected')), 60_000);
        await page.waitForTimeout(800);
        // The first action is judged like any other: a rejection or a wrong shape fails here.
        const first = before.requests.filter((request) => request.action === kind.expected.action);
        if (first.length !== 1) failures.push(`${kind.id}: ${String(first.length)} ${kind.expected.action} requests, expected one`);
        const firstRequest = first[0];
        if (firstRequest) for (const problem of judgeAction(kind.expected, firstRequest, eventsFor(before, firstRequest.actionId))) failures.push(`${kind.id}: ${problem}`);
        for (const problem of unlistedRequests(before.requests.slice(requestsBefore), [kind.expected])) failures.push(`${kind.id}: ${problem}`);
        await command(page, { kind: 'save' });
        const kvBefore = await dumpOf();
        evidence[`wordStoreKeys.${kind.id}`] = Object.keys(kvBefore);
        // Giving Abuela the water teaches a graded word: the map must really gain or change its entry (an empty or unchanged map fails).
        if (kind.teaches) for (const problem of judgeWordAdded(kvStart, kvBefore)) failures.push(`${kind.id}: ${problem}`);
        // What the input did to the word map is a fact for every input (the glass step teaches words too).
        const wordsStart = readWords(kvStart);
        const wordsEnd = readWords(kvBefore);
        evidence[`wordsChanged.${kind.id}`] = 'map' in wordsStart && 'map' in wordsEnd
          ? Object.keys(wordsEnd.map).filter((word) => JSON.stringify(wordsStart.map[word]) !== JSON.stringify(wordsEnd.map[word])) : 'unreadable';
        const blockedBefore = errors.filter((error) => error.startsWith('blocked remote request')).length;
        // A reload wipes the host's logs: the stream is checked first.
        await checkBeforeReload(page);
        await page.reload({ waitUntil: 'load' });
        await page.waitForFunction(() => window.__HOUSE_PROOF__?.ready === true && window.__HOUSE_PROOF__.frames > 2, undefined, { timeout: 90_000, polling: 150 });
        const restored = await read(page);
        const blocked = errors.filter((error) => error.startsWith('blocked remote request')).length;
        evidence[`offlineBlockedRequests.${kind.id}`] = blocked;
        assert.equal(blocked - blockedBefore, 0, 'the restart tried to reach the network');
        assert.equal(blocked, 0, 'the page tried to reach the network');
        assert.equal(progressOf(restored), progressOf(before), 'the restart changed the engine state');
        const kvRestored = await dumpOf();
        assert.equal(JSON.stringify(kvRestored), JSON.stringify(kvBefore), 'the restart changed the stored word progress');
        for (const problem of judgeWordsKept(kvBefore, kvRestored, `${kind.id}: after the restart`)) failures.push(problem);
        // The same accepted input again, by the accessibility path (a click at the old spot could land on another target).
        const inputsBefore = restored.houseInputs.length;
        await tapRow(page, kind.row);
        // Wait until the engine has logged receiving it (it may decline it: a `handled=false` reply is fine and is recorded).
        const received = await until(page, `${kind.id}: the repeated input reached the engine`, (state) => state.houseInputs.length > inputsBefore, 30_000);
        evidence[`repeatedInput.${kind.id}`] = received.houseInputs.slice(inputsBefore);
        await page.waitForTimeout(1_500);
        const again = await read(page);
        assert.equal(progressOf(again), progressOf(restored), 'sending the same input again moved the progress');
        const kvAgain = await dumpOf();
        assert.equal(JSON.stringify(kvAgain), JSON.stringify(kvBefore), 'sending the same input again changed the stored word progress');
        for (const problem of judgeWordsKept(kvBefore, kvAgain, `${kind.id}: after the repeat`)) failures.push(problem);
        const words = readWords(kvBefore);
        evidence[`restartProgress.${kind.id}`] = { before: before.progress, after: restored.progress, wordEntries: 'map' in words ? Object.keys(words.map) : words.problem };
      } finally { await page.close(); }
    });
  }

  return { scenario: 'S4', findings, failures, evidence };
}
