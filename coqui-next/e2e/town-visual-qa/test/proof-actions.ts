// S6: the remaining house interactions. Each case restores a save at the story's step and drives the
// real UI (a canvas tap at the target's projected centre, the held pill, or the choice buttons), then
// reads what the feature asked the stage to do and what the stage answered. Event order, one `ended`
// and the step advancing once are gated. Everything visual (who stands where, what hides whom) is recorded.
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Browser } from 'playwright';
import type { Viewport } from './browser.ts';
import type { AssetMode } from './proof-cases.ts';
import { eventsFor, type ScenarioResult } from './proof-flows.ts';
import { command, openProof, read, type Proof } from './proof-page.ts';
import type { PoseCheck } from './proof-probes.ts';
import { judgeAction, judgeDrinkRequests, judgeHeld, judgeOwner, judgeOwnerAtContact, judgeRelease, judgeStillHolding, judgeVesselHeld, unlistedRequests, type ExpectedAction } from './proof-outcome.ts';
import { floatingFindings, missingGrounding, saveBeats, tapAtCentre, tapRow, worstVisibility, type BeatShot, type GroundRow, type StageTargetRef } from './proof-ui.ts';
import { WATER_FLOW, WATER_TRANSFERS } from './proof-cases.ts';

/** Debug only (marks the run narrowed): COQUI_PROOF_MOTION_CONTROL=prefix re-adds the cast prefix to every joint track, the negative control of E_MOTION_NOT_BOUND. */
const forced = process.env['COQUI_PROOF_MOTION_CONTROL'];
export const FORCED_CONTROL: 'prefix' | 'rebase-hips' | undefined = forced === 'prefix' || forced === 'rebase-hips' ? forced : undefined;

const PHONE: Viewport = { width: 390, height: 844 };
const PORCH = { porchDoor: 'closed', porchShutters: 'closed', abuelaAt: 'porch' } as const;
const LIVING = { porchDoor: 'closed', abuelaAt: 'kitchen' } as const;

type Expected = ExpectedAction;

interface Input {
  readonly via: 'tap' | 'pill' | 'choice';
  readonly target?: { kind: 'actor' | 'item' | 'doorway'; id: string };
  /** The Room targets row (the accessibility path), used when the tap would not reach the target. */
  readonly row?: RegExp;
  readonly choice?: string;
  /** The action the feature plans for this input, or null when it plans none (recorded as a fact). */
  readonly expect: readonly Expected[] | null;
  /** The transfer is accepted either way: exactly one of these actions is requested (the feature may pick up or hand over). */
  readonly oneOf?: readonly Expected[];
  /** After the input (once its actions ended), the stage owner of these props must be this actor, or nobody (`null`: every prop watched and free). */
  readonly owner?: { readonly props: readonly string[]; readonly is: string | null };
  /** The owner of these props read from the owners logged with this contact of the (single) planned action: a hand-over to Abuela is hers only until the action ends. */
  readonly ownerAtContact?: { readonly props: readonly string[]; readonly contact: string; readonly is: string | null };
  readonly nextStep: string;
  /** The item the engine says the kid holds once the input is done (an item id, or null for empty hands), written by hand per input. */
  readonly held: string | null;
  /** The sustained actions (hand-written action and actor), still holding before this input, that it lets go of: each gets exactly one new `ended` (finished, or superseded by a walkTo/turnTo for that actor). Any other action holding must still hold. */
  readonly releases?: readonly { readonly action: string; readonly actor: string }[];
  readonly script?: { key: string; value: string };
  /** After the input: the head and hips of these actors against this furniture's footprint (sustained sit and bed). */
  readonly pose?: readonly { actor: string; prop: string }[];
}

export interface ActionCase {
  readonly id: string;
  readonly room: string;
  readonly step: string;
  readonly held?: string;
  readonly drinkable?: boolean;
  /** A diagnostic control run (enhanced only): the same case with a kid clip's hips lowered to the kid's own rest height. */
  readonly control?: 'rebase-hips';
  readonly script: Readonly<Record<string, string | boolean | number | null>>;
  readonly inputs: readonly Input[];
}

const pick = (id: string, row: RegExp, expect: Input['expect'], nextStep: string, held: string | null, rest: Partial<Input> = {}): Input =>
  ({ via: 'tap', target: { kind: 'item', id }, row, expect, nextStep, held, ...rest });

/** The glass the kid lifts and sets down: the stage owner of these (watched by the host) is the kid after the pick-up and nobody after the put-down. */
const GLASS_PROPS = ['ta_fh_front_drinking_glass', 'porch_chair_empty_glass'] as const;

const BASE_CASES: readonly ActionCase[] = [
  { id: 'pick-water', room: 'front', step: 'q3PickWater1', script: PORCH,
    inputs: [pick('ta_fh_front_water', /agua|water/i, [{ action: 'pickUp', actor: 'player', mode: 'oneShot', contacts: ['grab'] }], 'q3GiveAbuela1', 'item_water')] },
  { id: 'give-abuela', room: 'front', step: 'q3GiveAbuela1', held: 'item_water', script: PORCH,
    inputs: [{ via: 'tap', target: { kind: 'actor', id: 'abuela' }, row: /abuela/i, expect: [{ action: 'handOff', actor: 'player', partner: 'abuela', mode: 'oneShot', contacts: ['transfer'] }], ownerAtContact: { props: WATER_FLOW.waterProps, contact: 'transfer', is: 'abuela' },
      // The vessel goes back to the world when the hand-over ends (town-action-runner.ts:1090-1114): nobody owns it afterwards.
      owner: { props: WATER_FLOW.waterProps, is: null }, held: null, nextStep: 'q3PickWater2' }] },
  { id: 'water-plant', room: 'front', step: 'q5WaterBig', held: 'item_water', script: PORCH,
    inputs: [pick('decor_porch_plant', /planta|plant/i, [{ action: 'water', actor: 'player', target: 'item:ta_fh_front_plant_big', mode: 'oneShot', contacts: ['pour'] }], 'q5TapSmall', null)] },
  { id: 'juice-yes-and-drink', room: WATER_FLOW.start.room, step: WATER_FLOW.start.step, script: WATER_FLOW.start.script,
    inputs: [
      // The real flow from q6NeedThirst, so the kid has walked to Abuela by the time of the juice.
      { via: 'tap', target: { kind: 'actor', id: 'abuela' }, row: /abuela/i, expect: [], nextStep: 'q6DrinkWater', held: 'item_water',
        // Today the feature plans a pick-up by the kid; the request asks it to plan Abuela's handOff. Either transfer passes, once, and the kid ends up owning the water.
        oneOf: WATER_TRANSFERS, owner: { props: WATER_FLOW.waterProps, is: 'player' } },
      { via: 'pill', expect: [{ action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'], vessel: WATER_FLOW.waterVessel }], nextStep: 'q6JuiceOffer', held: null },
      // The juice is the player's at the hand-over and afterwards, and in the kid's hand before the drink.
      { via: 'choice', choice: 'yes', expect: [{ action: 'handOff', actor: 'abuela', partner: 'player', mode: 'oneShot', contacts: ['transfer'] }], nextStep: 'q6DrinkJuice', held: 'item_juice',
        ownerAtContact: { props: WATER_FLOW.juiceProps, contact: 'transfer', is: 'player' }, owner: { props: WATER_FLOW.juiceProps, is: 'player' } },
      { via: 'pill', expect: [{ action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'], vessel: WATER_FLOW.juiceVessel }], nextStep: 'q7PickGlass', held: null },
    ] },
  { id: 'glass-up-and-down', room: 'front', step: 'q7PickGlass', script: { ...PORCH, porchChairEmptyGlass: 'on_chair' },
    inputs: [
      pick('ta_fh_front_drinking_glass', /vaso|glass/i, [{ action: 'pickUp', actor: 'player', mode: 'oneShot', contacts: ['grab'] }], 'q7PutGlass', 'item_drinking_glass', { owner: { props: GLASS_PROPS, is: 'player' } }),
      pick('ta_fh_front_table', /mesa|table/i, [{ action: 'place', actor: 'player', target: 'item:ta_fh_front_table', mode: 'oneShot', contacts: ['setDown'] }], 'q7Goodbye', null, { owner: { props: GLASS_PROPS, is: null } }),
    ] },
  { id: 'window', room: 'front', step: 'q7CloseWindow', script: { ...PORCH, porchShutters: 'open', abuelaAt: 'at_window' },
    inputs: [
      pick('ta_fh_front_window', /ventana|window|persiana/i, null, 'q7OpenWindow', null, { script: { key: 'porchShutters', value: 'closed' } }),
      pick('ta_fh_front_window', /ventana|window|persiana/i, null, 'q7CloseWindowFinal', null, { script: { key: 'porchShutters', value: 'open' } }),
    ] },
  { id: 'eat-banana', room: 'kitchen', step: 'q9EatGuineo', held: 'item_banana', drinkable: true, script: { ...LIVING, kitchenGuineo: 'held' },
    inputs: [{ via: 'pill', expect: [{ action: 'eat', actor: 'player', mode: 'oneShot', contacts: ['bite'] }], nextStep: 'q9AnotherGuineo', held: null }] },
  { id: 'sit-chair', room: 'living', step: 'q11SitKidChair', script: LIVING,
    inputs: [
      pick('ta_fh_living_chair', /silla|chair/i, [{ action: 'sit', actor: 'player', target: 'spot:living_chair_seat', mode: 'sustained', contacts: ['seat'] }], 'q11MamaChair', null, { pose: [{ actor: 'player', prop: 'ta_fh_living_chair' }] }),
      pick('ta_fh_living_chair', /silla|chair/i, [{ action: 'sit', actor: 'mama', target: 'spot:living_chair_seat', mode: 'sustained', contacts: ['seat'] }], 'q11KidSofa', null, { releases: [{ action: 'sit', actor: 'player' }], pose: [{ actor: 'mama', prop: 'ta_fh_living_chair' }] }),
    ] },
  { id: 'sit-sofa', room: 'living', step: 'q11KidSofa', script: LIVING,
    inputs: [pick('ta_fh_living_sofa', /sof[aá]|couch/i, [{ action: 'sit', actor: 'player', target: 'spot:living_sofa', mode: 'sustained', contacts: ['seat'] }, { action: 'sit', actor: 'papa', target: 'spot:living_papa_sofa_seat', mode: 'sustained', contacts: ['seat'] }], 'q12GoFrontWater', null, { pose: [{ actor: 'player', prop: 'ta_fh_living_sofa' }, { actor: 'papa', prop: 'ta_fh_living_sofa' }] })] },
  { id: 'balls', room: 'patio', step: 'q12Ball1', script: { porchDoor: 'closed', q12Draw: 'GG' },
    inputs: [
      pick('ta_fh_patio_ball', /pelota|ball/i, [{ action: 'playBall', actor: 'player', target: 'item:ta_fh_patio_ball', mode: 'oneShot', contacts: ['kick'] }], 'q12Ball2', null),
      pick('ta_fh_patio_ball', /pelota|ball/i, [{ action: 'playBall', actor: 'player', target: 'item:ta_fh_patio_ball', mode: 'oneShot', contacts: ['kick'] }], 'q12Ball3', null),
      pick('patio_ball_small', /pelota|ball/i, [{ action: 'playBall', actor: 'player', target: 'item:patio_ball_small', mode: 'oneShot', contacts: ['kick'] }], 'q12Goodbye', null),
    ] },
  { id: 'wash-hands', room: 'bathroom', step: 'q13WashHands', script: { porchDoor: 'closed' },
    inputs: [pick('ta_fh_bathroom_soap', /lavabo|sink|fregadero/i, [{ action: 'washHands', actor: 'player', target: 'spot:bathroom_sink', mode: 'oneShot', contacts: ['wash'] }], 'q13NeedHungry', null)] },
  { id: 'bed', room: 'bedroom', step: 'q15SleepBed', script: { porchDoor: 'closed' },
    inputs: [pick('ta_fh_bedroom_bed', /cama|bed/i, [{ action: 'bedtime', actor: 'player', target: 'spot:bedroom_bed', mode: 'sustained', contacts: ['tuckIn'] }], 'q15SleepBed', null, { script: { key: 'bedroomBed', value: 'tucked_in' }, pose: [{ actor: 'player', prop: 'ta_fh_bedroom_bed' }] })] },
];

export const ACTION_CASES: readonly ActionCase[] = [
  ...BASE_CASES,
  ...BASE_CASES.filter((item) => item.id === 'glass-up-and-down' || item.id === 'juice-yes-and-drink' || item.id === 'sit-chair').map((item) => ({ ...item, id: `${item.id}-control`, control: 'rebase-hips' as const })),
];

const factsFor = (state: Proof, actionId: string) => state.actions.filter(({ event }) => event.actionId === actionId).map(({ event, seq }) => ({ ...event, seq }));

const compact = (state: Proof, actionId: string) => eventsFor(state, actionId).map((event) =>
  event.type === 'contact' ? `contact:${event.contactId}` : event.type === 'ended' ? `ended:${event.outcome}${event.reason ? `:${event.reason}` : ''}` : event.type === 'rejected' ? `rejected:${String((event as { reason?: unknown }).reason)}` : event.type);

interface StepRow {
  case: string; input: number; step: string; via: string; target: string | null; tap: string; action: string;
  events: Record<string, string[]>; motion: string[]; nextStep: string | null; expectedNext: string; held: { before: unknown; after: unknown };
  visibility: { label: string; actionId: string; player: number; partner: number | null; hiders: Record<string, number>; grounding: GroundRow[] }[]; result: string;
  pose: unknown[]; motionCues: string[];
  /** Per chosen motion: body and morph tracks the stage's own binder bound on this actor's real rig, and whether the stage reports playing a bound clip. */
  binding: string[];
  /** Per chosen motion: requested contact id to the authored second the stage plays it at. */
  contactSeconds: string[];
  noActionFact: boolean;
}

export interface ActionsResult extends ScenarioResult { readonly rows: StepRow[] }

/** S6 in one asset mode: profile a, 390x844, follow camera. `only` narrows the cases (the CI subset runs the glass). */
export async function runActions(browser: Browser, base: string, mode: AssetMode, out: string, only?: readonly string[]): Promise<ActionsResult> {
  const findings: ScenarioResult['findings'] = [];
  const failures: string[] = [];
  const rows: StepRow[] = [];
  const entryGrounding: Record<string, GroundRow[]> = {};
  const morphMeshes: Record<string, string[]> = {};
  for (const entry of ACTION_CASES.filter((item) => (!only || only.includes(item.id)) && (!item.control || mode === 'enhanced'))) {
    const scope = `S6-${mode}-${entry.id}`;
    const { page } = await openProof(browser, base, scope, {
      room: entry.room, profile: 'a', assets: mode, camera: 'follow', idle: 'pin', step: entry.step, script: entry.script,
      ...entry.held ? { held: entry.held } : {}, ...entry.drinkable ? { drinkable: true } : {}, ...(() => { const control = entry.control ?? FORCED_CONTROL; return control ? { motionControl: control } : {}; })(),
    }, PHONE, { scale: 2 });
    try {
      const entryShot = await command<BeatShot[]>(page, { kind: 'captureNow', label: 'entry', actors: ['player'] });
      const entryVisible = entryShot[0]?.visibility.find((item) => item.actor === 'player');
      if (entryShot[0]) await writeFile(join(out, 'shots', `${scope}-0-entry.jpg`), Buffer.from(entryShot[0].full.split(',')[1] ?? '', 'base64'));
      if (!entryShot[0] || !entryVisible) failures.push(`${scope}: the entry capture measured no player visibility`);
      if (entryShot[0] && !entryShot[0].grounding.some((row) => row.actor === 'player')) failures.push(`${scope}: the entry capture measured no grounding for the player`);
      if (entryShot[0]) entryGrounding[scope] = entryShot[0].grounding;
      morphMeshes[scope] = await command<string[]>(page, { kind: 'rigMorphs', id: 'player' });
      if (entryShot[0]) findings.push(...floatingFindings(`${scope} at entry`, [{ label: 'entry', actionId: 'capture', grounding: entryShot[0].grounding }], () => undefined));
      if (entryVisible && entryVisible.fraction < 0.5) {
        findings.push({ code: 'E_PLAYER_HIDDEN', message: `${scope} at entry: the kid is ${String(Math.round(entryVisible.fraction * 100))}% visible, hidden by ${JSON.stringify(entryVisible.hiders)}` });
      }
      const open: Record<string, string> = {};
      let inputNumber = 0;
      for (const input of entry.inputs) {
        inputNumber += 1;
        const before = await read(page);
        if (before.step === null) throw new Error('no engine step');
        const row: StepRow = {
          case: entry.id, input: inputNumber, step: before.step, via: input.via, target: input.target ? `${input.target.kind}:${input.target.id}` : null,
          tap: 'n/a', action: input.expect ? input.expect.map((item) => item.action).join('+') : 'none planned', events: {}, motion: [],
          nextStep: null, expectedNext: input.nextStep, held: { before: { item: before.heldItemId, owners: before.heldBy }, after: null }, visibility: [], pose: [], motionCues: [], binding: [], contactSeconds: [],
          result: 'ok', noActionFact: input.expect === null,
        };
        rows.push(row);
        const failed = (message: string) => { failures.push(`${scope}#${String(inputNumber)}: ${message}`); row.result = `FAILED: ${message}`; };
        // The sustained actions still holding as the input begins: the ones this input lets go of are judged on their new events alone.
        const stillHolding = before.requests.filter((request) => request.mode === 'sustained' && eventsFor(before, request.actionId).some((event) => event.type === 'holding')
          && !eventsFor(before, request.actionId).some((event) => event.type === 'ended'));
        const releasing = stillHolding.filter((request) => (input.releases ?? []).some((entry) => entry.action === request.action && entry.actor === request.actor))
          .map((request) => ({ id: request.actionId, action: request.action, actor: request.actor, events: factsFor(before, request.actionId) }));
        const staying = stillHolding.filter((request) => !releasing.some((item) => item.id === request.actionId)).map((request) => ({ id: request.actionId, action: request.action, actor: request.actor, events: factsFor(before, request.actionId) }));
        for (const entry of input.releases ?? []) if (!releasing.some((item) => item.action === entry.action && item.actor === entry.actor)) failed(`this input releases ${entry.action} by ${entry.actor}, but none was holding before it`);
        await command(page, { kind: 'takeBeats' });
        const motionBefore = before.motion.length;
        // The input, by the real UI.
        if (input.via === 'pill') {
          await page.getByTestId('town-held-pill').getByRole('button').click();
          row.tap = 'held pill';
        } else if (input.via === 'choice') {
          let seen = before;
          for (let wait = 0; wait < 240 && !seen.choices.map(String).includes(input.choice ?? ''); wait += 1) { await page.waitForTimeout(250); seen = await read(page); }
          const index = seen.choices.map(String).indexOf(input.choice ?? '');
          if (index < 0) { failed(`no choice "${String(input.choice)}" among ${seen.choices.join(',')}`); break; }
          await page.getByTestId('town-house-choices').getByRole('button').nth(index).click();
          row.tap = 'choice button';
        } else if (input.target) {
          const located = await command<{ target: StageTargetRef | null; error: string | null }[]>(page, { kind: 'locate', requests: [input.target] });
          const target = located[0]?.target;
          if (!target && input.row) {
            // A target the feature adds on its own (no authored touch area): only the Room targets list reaches it.
            row.target = `${input.target.kind}:${input.target.id}`;
            findings.push({ code: 'I_NO_CANVAS_TARGET', message: `${scope}#${String(inputNumber)}: ${input.target.id} has no authored touch area (${String(located[0]?.error)}); used the Room targets list` });
            row.tap = 'Room targets list (no canvas target)';
            await tapRow(page, input.row);
          } else if (!target) { failed(`target ${input.target.id} is not in the room: ${String(located[0]?.error)}`); break; }
          else {
          row.target = `${target.kind}:${target.id}`;
          const tapped = await tapAtCentre(page, target);
          if (tapped.clicked) row.tap = 'canvas tap at centre';
          else {
            findings.push({ code: 'E_TAP_MISDIRECTED', message: `${scope}#${String(inputNumber)}: ${row.target} ${String(tapped.why)}; used the Room targets list` });
            row.tap = `Room targets list (tap ${String(tapped.why)})`;
            if (!input.row) { failed('no Room targets row pattern for this input'); break; }
            await tapRow(page, input.row);
          }
          }
        }
        // What came of it.
        const deadline = Date.now() + 90_000;
        let state: Proof = before;
        const flags = { rejected: false };
        const newRequests = () => state.requests.slice(before.requests.length);
        const plannedNow = (): readonly Expected[] => (input.oneOf
          ? input.oneOf.filter((alt) => newRequests().some((candidate) => candidate.action === alt.action && candidate.actor === alt.actor))
          : input.expect ?? []);
        for (;;) {
          await page.waitForTimeout(250);
          state = await read(page);
          if (state.errors.length) { failed(`stage errors ${state.errors.join('; ')}`); break; }
          const planned = plannedNow();
          const released = releasing.every((item) => eventsFor(state, item.id).some((event) => event.type === 'ended'));
          const settled = released && !(input.oneOf && planned.length === 0) && planned.every((item) => {
            const request = newRequests().find((candidate) => candidate.action === item.action && candidate.actor === item.actor);
            if (!request) return false;
            const types = eventsFor(state, request.actionId).map((event) => event.type);
            if (types.includes('rejected')) { flags.rejected = true; return true; }
            return item.mode === 'sustained' ? types.includes('holding') || types.includes('ended') : types.includes('ended');
          });
          if (settled && state.step === input.nextStep && !state.playback) break;
          if (input.expect === null && state.step === input.nextStep && Date.now() > deadline - 85_000) break;
          if (Date.now() > deadline) {
            const script = await command<unknown>(page, { kind: 'script' });
            failed(`timed out at step ${String(state.step)} (wanted ${input.nextStep}); requests ${JSON.stringify(newRequests().map((item) => item.action))}; row.target ${String(row.target)}; house inputs ${JSON.stringify(state.houseInputs.slice(-4))}; held ${String(state.heldItemId)}; playback ${JSON.stringify(state.playback)}; script ${JSON.stringify(script)}`); break;
          }
        }
        await page.waitForTimeout(600);
        state = await read(page);
        const planned = plannedNow();
        if (input.oneOf) {
          row.action = planned.map((item) => `${item.action}:${item.actor}`).join('+') || 'none of the allowed transfers';
          if (planned.length !== 1) failed(`${String(planned.length)} transfers of the water (${planned.map((item) => `${item.action}:${item.actor}`).join(', ') || 'none'}); exactly one of ${input.oneOf.map((item) => `${item.action}:${item.actor}`).join(' or ')} is expected`);
          if (!planned.some((item) => item.action === 'handOff')) findings.push({ code: 'E_NO_HANDOFF_ACTION', message: `${scope}#${String(inputNumber)}: the water changed hands without a stage handOff from Abuela (${planned.map((item) => item.action).join(', ') || 'no transfer'})` });
        }
        if (input.owner) {
          const problem = judgeOwner(state.heldBy, input.owner.props, input.owner.is);
          if (problem) failed(problem);
        }
        const heldProblem = judgeHeld(state.heldItemId, input.held, 'after the input');
        if (heldProblem) failed(heldProblem);
        if ((input.oneOf ?? input.expect ?? []).some((item) => item.action === 'drink')) for (const problem of judgeDrinkRequests(newRequests(), 'this input')) failed(problem);
        if (input.ownerAtContact) {
          const first = planned[0];
          const request = first ? newRequests().find((candidate) => candidate.action === first.action && candidate.actor === first.actor) : undefined;
          const problem = request ? judgeOwnerAtContact(state.actions, request.actionId, input.ownerAtContact.contact, input.ownerAtContact.props, input.ownerAtContact.is) : 'no request to read the owner at its contact from';
          if (problem) failed(problem);
        }
        // Every request this input caused must be one its expectations list (the chosen alternatives when it has some).
        if (input.expect !== null) for (const problem of unlistedRequests(newRequests(), input.oneOf ?? input.expect)) failed(problem);
        // The release of earlier sustained actions: exactly one new event for each, ended:finished.
        for (const item of releasing) {
          const verdict = judgeRelease(item.events, factsFor(state, item.id), { actor: item.actor, inputSeq: before.seq, commands: state.commands });
          for (const problem of verdict.problems) failed(`${item.action} by ${item.actor} ${item.id}: ${problem}`);
          row.events[`release:${item.action}:${item.id}`] = [...compact(state, item.id), `via ${verdict.via}`];
          row.events[`commands since input #${String(before.seq)}`] = state.commands.filter((command) => command.seq > before.seq).map((command) => `#${String(command.seq)} ${command.type} ${String(command.actorId)}`);
        }
        // A sustained action this input does not release must still be holding.
        for (const item of staying) for (const problem of judgeStillHolding(item.events, factsFor(state, item.id))) failed(`${item.action} by ${item.actor} ${item.id}: ${problem}`);
        row.nextStep = state.step;
        row.held.after = { item: state.heldItemId, owners: state.heldBy };
        row.motion = state.motion.slice(motionBefore).map((item) => `${item.action}:${item.motion ?? 'none'}`);
        if (mode === 'enhanced') {
          // The chosen motion belongs to the step whose input caused the action (or there is none).
          row.motionCues = await command<string[]>(page, { kind: 'cues', step: before.step });
          for (const chosen of state.motion.slice(motionBefore)) {
            if (chosen.motion !== null && !row.motionCues.includes(chosen.motion)) {
              failed(`${chosen.action} by ${chosen.actorId} played ${chosen.motion}, which is not a cue of ${before.step} (${row.motionCues.join(', ') || 'none'}); the engine step then was ${chosen.step}`);
            }
            if (chosen.motion === null) continue;
            // Every body track of a selected motion must bind on the real rig, and the stage must say it plays a bound clip.
            const used = state.requests.find((request) => request.actor === chosen.actorId && request.action === chosen.action && !before.requests.some((old) => old.actionId === request.actionId))?.usedClip ?? null;
            row.binding.push(`${chosen.motion} (${chosen.actorId}): body ${String(chosen.bodyBound)}/${String(chosen.bodyTotal)}, morph ${String(chosen.morphBound)}/${String(chosen.morphConverted)} bound${chosen.morphSkipped.length ? `, ${String(chosen.morphSkipped.length)} morph sources skipped [${chosen.morphSkipped.join(' | ')}]` : ''}, stage plays a bound clip: ${String(used)}`);
            if (!chosen.rig || chosen.bodyBound !== chosen.bodyTotal || used !== true) {
              failed(`E_MOTION_NOT_BOUND: ${chosen.motion} for ${chosen.actorId}: ${String(chosen.bodyBound)} of ${String(chosen.bodyTotal)} body tracks bound${chosen.rig ? '' : ' (no rig found)'}, stage plays a bound clip: ${String(used)}`);
              findings.push({ code: 'E_MOTION_NOT_BOUND', message: `${scope}#${String(inputNumber)}: ${chosen.motion} for ${chosen.actorId}: ${String(chosen.bodyBound)}/${String(chosen.bodyTotal)} body tracks bound, stage plays a bound clip: ${String(used)}` });
            }
            // Each requested contact must land on its own authored landmark; one that has none is reported, never given another's time.
            row.contactSeconds.push(`${chosen.motion} (${chosen.actorId}): ${chosen.requested.map((id) => `${id}=${String(chosen.contactSeconds[id] ?? 'none')}`).join(', ') || 'no contacts requested'}`);
            if (!chosen.requestFound) failed(`E_CONTACT_UNMAPPED: ${chosen.motion} for ${chosen.actorId}: the host logged no request for ${chosen.action} to read the requested contacts from`);
            for (const gap of chosen.unmapped) {
              failed(`E_CONTACT_UNMAPPED: ${chosen.motion}, contact ${gap.contact}, authored events [${gap.authored.join(', ')}]`);
              findings.push({ code: 'E_CONTACT_UNMAPPED', message: `${scope}#${String(inputNumber)}: ${chosen.motion}, contact ${gap.contact} (wants ${gap.wanted.join(' or ')}), authored events [${gap.authored.join(', ')}]` });
            }
          }
        }
        for (const check of input.pose ?? []) {
          // The pose is read once the actor's own sustained action holds (every sustained actor is one of the case's expectations).
          const mine = () => state.requests.slice(before.requests.length).filter((request) => request.actor === check.actor && request.mode === 'sustained');
          const holds = () => mine().length > 0 && mine().every((request) => eventsFor(state, request.actionId).some((event) => event.type === 'holding' || event.type === 'ended'));
          const poseDeadline = Date.now() + 60_000;
          while (!holds() && Date.now() < poseDeadline) { await page.waitForTimeout(250); state = await read(page); }
          if (mine().length === 0) { failed(`${check.actor} never requested a sustained action to pose-check`); continue; }
          if (!holds()) { failed(`${check.actor}'s sustained action never reached holding`); continue; }
          const pose = await command<PoseCheck | null>(page, { kind: 'pose', actor: check.actor, prop: check.prop });
          row.pose.push(pose ?? { actor: check.actor, furniture: check.prop, error: 'no actor or furniture found' });
          // A missing measurement is a failure, never a zero offset.
          if (!pose || pose.head === null || pose.hips === null || pose.headOutside === null || pose.hipsOutside === null || pose.bodyUpright === null || pose.hipsAboveTop === null) {
            failed(`pose of ${check.actor} on ${check.prop} could not be measured: ${JSON.stringify(pose)}`);
            continue;
          }
          const lying = pose.bodyUpright > 60;
          const misaligned = lying && (pose.axisMisalignment === null || pose.axisMisalignment > 30);
          const hipsHigh = !lying && pose.hipsAboveTop > 0;
          if (pose.headOutside > 0.05 || pose.hipsOutside > 0.05 || misaligned || hipsHigh) {
            findings.push({ code: 'E_SUSTAINED_POSE_OFF', message: `${scope}#${String(inputNumber)}: ${check.actor} on ${check.prop}: ${JSON.stringify(pose)}` });
          }
        }
        if (state.step !== input.nextStep) failed(`step is ${String(state.step)}, expected ${input.nextStep}`);
        if ((state.progress?.quest ?? 0) - (before.progress?.quest ?? 0) > 1) failed('the step advanced more than once');
        if (input.expect === null) {
          const extra = newRequests();
          if (extra.length) failed(`no action is planned for this step but ${extra.map((item) => item.action).join(', ')} was requested`);
          findings.push({ code: 'I_NO_ACTION_PLANNED', message: `${scope}#${String(inputNumber)}: the feature plans no stage action for ${before.step} (fact, not a failure)` });
        }
        for (const item of planned) {
          const requests = newRequests().filter((candidate) => candidate.action === item.action && candidate.actor === item.actor);
          if (requests.length !== 1) { failed(`${item.action} by ${item.actor} requested ${String(requests.length)} times, expected once`); continue; }
          const request = requests[0];
          if (!request) continue;
          open[`${request.action}:${request.actor}`] = request.actionId;
          // In enhanced the stage must have asked the clip resolver about every accepted action; silence would let a stage-own clip pass as the motion under test.
          const asked = state.motion.slice(motionBefore).some((choice) => choice.action === item.action && choice.actorId === item.actor);
          if (mode === 'enhanced' && !asked && eventsFor(state, request.actionId)[0]?.type === 'accepted') failed(`the stage never asked the clip resolver for ${item.action} by ${item.actor}`);
          const events = eventsFor(state, request.actionId);
          row.events[`${item.action}:${item.actor}`] = compact(state, request.actionId);
          row.events[`target:${item.action}:${item.actor}`] = [String(request.target ?? null)];
          for (const problem of judgeAction(item, request, events)) failed(`${item.action}: ${problem}`);
          if (item.vessel !== undefined) for (const problem of judgeVesselHeld(state.actions, request.actionId, item.vessel, item.actor)) failed(`${item.action}: ${problem}`);
          if (events[0]?.type === 'rejected') {
            const raw = (events[0] as { reason?: unknown }).reason;
            if (raw === 'unsupportedAction') findings.push({ code: 'E_ACTION_UNSUPPORTED', message: `${scope}#${String(inputNumber)}: the feature requests ${item.action} but the stage's action catalog does not list it, so the stage rejects it (the story still advances)` });
          }
        }
        if (input.script) {
          const script = await command<Record<string, unknown> | null>(page, { kind: 'script' });
          if (script?.[input.script.key] !== input.script.value) failed(`${input.script.key} is ${JSON.stringify(script?.[input.script.key])}, expected ${input.script.value}`);
          row.events['script'] = [`${input.script.key}=${String(script?.[input.script.key])}`];
        }
        const nodes = await command<{ actor: string; root: string; position: number[]; meshes: number }[]>(page, { kind: 'actorNodes', id: '*' });
        const playerNodes = nodes.filter((node) => node.actor === 'player');
        row.events['actorNodes'] = nodes.map((node) => `${node.actor}@${node.position.join(',')}x${String(node.meshes)}`);
        if (playerNodes.length > 1) findings.push({ code: 'E_PLAYER_DUPLICATED', message: `${scope}#${String(inputNumber)}: ${String(playerNodes.length)} player roots in the scene: ${JSON.stringify(playerNodes)}` });
        row.visibility = await saveBeats(out, `${scope}-${String(inputNumber)}`, await command<BeatShot[]>(page, { kind: 'takeBeats' }));
        const kinds = new Map(state.requests.map((request) => [request.actionId, request.action]));
        findings.push(...floatingFindings(`${scope}#${String(inputNumber)}`, row.visibility, (id) => kinds.get(id)));
        for (const gap of missingGrounding(`${scope}#${String(inputNumber)}`, row.visibility)) failed(gap);
        const worst = worstVisibility(row.visibility);
        if (worst && worst.player < 0.5) {
          findings.push({ code: 'E_PLAYER_HIDDEN', message: `${scope}#${String(inputNumber)} at ${worst.label}: the kid is ${String(Math.round(worst.player * 100))}% visible, hidden by ${JSON.stringify(worst.hiders)}` });
        }
        await page.screenshot({ path: join(out, 'shots', `${scope}-${String(inputNumber)}-after.png`), scale: 'css' });
        // A rejected action still lets the story move on, so the next input (the other ball throws) is driven.
        if (row.result !== 'ok' && !(flags.rejected && state.step === input.nextStep)) break;
      }
    } catch (error) {
      failures.push(`${scope}: ${error instanceof Error ? (error.stack ?? error.message) : String(error)}`);
    } finally {
      await page.close();
    }
  }
  return { scenario: 'S6', findings, failures, evidence: { cases: rows.length, entryGrounding, morphMeshes }, rows };
}
