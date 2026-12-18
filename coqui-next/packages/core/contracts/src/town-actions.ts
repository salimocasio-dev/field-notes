/**
 * Town actions: an optional TownStage capability for timed actions on people and animals
 * (drink, sit, hand over, wash hands, go to bed). Renderer-neutral: no DOM and no renderer types.
 *
 * - A stage that supports actions also implements `TownStageActions`; detect it with
 *   `supportsTownStageActions(stage)`. `TownStage`, its commands, events and snapshot are unchanged,
 *   and every `TownStageCommand` still gets exactly one `completed` or `rejected` event.
 * - The game owns language, grading, inventory and progress. The stage only reports what the bodies
 *   did: acknowledgement, contacts at the authored beats, a reached pose and one terminal outcome.
 * - `startAction` gets exactly one acknowledgement: `accepted` or `rejected`. Every accepted action
 *   gets exactly one `ended` event, whose outcome is `finished`, `cancelled`, `interrupted` or
 *   `disposed`. Nothing about an action is emitted after its `ended` or `rejected`.
 * - A `oneShot` action is a transition: it plays, fires its contacts and ends `finished` by itself.
 *   A `sustained` action is an ongoing pose: it plays its way in, fires its contacts, emits `holding`
 *   once, and holds until `releaseAction` (ends `finished`) or `cancelAction` (ends `cancelled`).
 *   A release that arrives before `holding` is kept, and the action finishes right after `holding`.
 * - Contacts fire in request order, each at most once, at the clip's authored contact beats (the
 *   n-th beat fires the n-th contact). Contacts the clip has no beat for fire at the end of the
 *   clip. All contacts fire before `holding` and before an `ended` with outcome `finished`. A
 *   contact that has not fired when an action is cancelled, interrupted or disposed never fires.
 * - A `handOff` contact moves its prop from the actor to the partner exactly once, at that contact.
 * - Reduced motion, or a clip that is unavailable at run time, settles the action: it is accepted
 *   with presentation `settled`, every contact fires at once in order, then a `oneShot` ends
 *   `finished` and a `sustained` action emits `holding`. If reduced motion turns on mid-action the
 *   running action settles the same way. The game outcome is the same as when animated.
 * - A missing prop or gear model never rejects: the action is accepted, drawn without it, and the
 *   `accepted` event lists the degradation.
 * - Interruptions: another action or a `TownStageCommand` (walkTo, turnTo, playAnimation) for a
 *   participant ends the running action `interrupted`/`superseded` before the command runs (the
 *   command's own acknowledgement is unchanged); a snapshot with another scene or room ends it
 *   `sceneChanged`; a snapshot without one of its participants or its vessel/target item ends it
 *   `participantRemoved`; a lost drawing surface ends it `contextLost`. `setActive(false)` only
 *   pauses. `dispose()` ends every running action `disposed` before it returns; later
 *   `startAction` calls are rejected with `disposed`.
 * - While an action runs, the stage keeps its participants where the action puts them; the latest
 *   snapshot's position, heading and animation apply once it ends.
 * - `cancelAction` and `releaseAction` for an unknown or ended id do nothing and emit nothing.
 *   `releaseAction` on a `oneShot` action does nothing.
 *
 * @module
 */
import { isRecord, own, requireArray, requireNumber, requireRecord, requireString } from './json';
import type { TownPoint } from './town/enums';
import type { TownStage, TownStageSnapshot } from './town-stage';

/** The version of this contract carried by every action request. */
export const TOWN_ACTION_CONTRACT_VERSION = 1 as const;

/** How an action ends: by itself (`oneShot`) or when released (`sustained`). */
export const TOWN_ACTION_MODES = ['oneShot', 'sustained'] as const;
/** One of `TOWN_ACTION_MODES`. */
export type TownActionMode = (typeof TOWN_ACTION_MODES)[number];

/** Someone who acts: a snapshot actor (person) or a scene-authored animal. */
export type TownActionActorRef =
  | { readonly kind: 'actor'; readonly id: string }
  | { readonly kind: 'animal'; readonly id: string };

/** A room prop the stage draws: a snapshot item id. */
export interface TownActionPropRef {
  readonly kind: 'item';
  readonly id: string;
}

/** Something worn or carried for the action only (an apron, a towel): a model id. */
export interface TownActionGearRef {
  readonly kind: 'gear';
  readonly id: string;
}

/**
 * What the action is done to or at, inside the request's room. `spot` is an authored
 * interaction point id (chair seat, sink, bed).
 */
export type TownActionTarget =
  | TownActionActorRef
  | TownActionPropRef
  | { readonly kind: 'spot'; readonly id: string }
  | { readonly kind: 'point'; readonly point: TownPoint };

/** What a contact does to its prop. */
export const TOWN_ACTION_CONTACT_EFFECTS = ['touch', 'grab', 'release', 'handOff'] as const;
/** One of `TOWN_ACTION_CONTACT_EFFECTS`. */
export type TownActionContactEffect = (typeof TOWN_ACTION_CONTACT_EFFECTS)[number];

/**
 * One authored beat. `touch` moves nothing; `grab` puts the prop in the actor's hand; `release`
 * puts it down at the target; `handOff` moves it from the actor to the partner. The actor holds
 * the vessel from the start; grab puts a prop in hand; release and handOff need it in hand and
 * take it out.
 */
export interface TownActionContact {
  /** Unique within the request. */
  readonly id: string;
  readonly effect: TownActionContactEffect;
  /** Required for grab, release and handOff; for touch, null means the target. */
  readonly prop: TownActionPropRef | null;
}

/** One timed action. Serialized as JSON with `townActionRequestToJson`. */
export interface TownActionRequest {
  readonly version: typeof TOWN_ACTION_CONTRACT_VERSION;
  /** The caller's unique id for this action instance; never reused on one stage. */
  readonly actionId: string;
  /** The named action, e.g. `drink`, `sit`, `handOff`: lowerCamelCase, matching /^[a-z][A-Za-z0-9]*$/. */
  readonly action: string;
  readonly mode: TownActionMode;
  /** The room the action is in; must be the snapshot's `roomId`. */
  readonly roomId: string;
  readonly actor: TownActionActorRef;
  readonly target: TownActionTarget | null;
  /** The held vessel (a glass) bound to the actor for the whole action, through the last sip. */
  readonly vessel: TownActionPropRef | null;
  readonly gear: readonly TownActionGearRef[];
  /** The second actor of a handoff. */
  readonly partner: TownActionActorRef | null;
  readonly contacts: readonly TownActionContact[];
}

/** What a stage can play. */
export interface TownActionSupport {
  readonly version: typeof TOWN_ACTION_CONTRACT_VERSION;
  /** The named actions this stage knows; others are rejected `unsupportedAction`. */
  readonly actions: readonly string[];
  readonly sustained: boolean;
  readonly handOff: boolean;
}

/** Why an action was not started. */
export const TOWN_ACTION_REJECT_REASONS = [
  'unsupportedVersion',
  'invalidRequest',
  'unsupportedAction',
  'duplicateAction',
  'wrongRoom',
  'unknownActor',
  'unknownTarget',
  'actorBusy',
  'propBusy',
  'disposed',
] as const;
/** One of `TOWN_ACTION_REJECT_REASONS`. */
export type TownActionRejectReason = (typeof TOWN_ACTION_REJECT_REASONS)[number];

/** What an accepted action is drawn without or in place of. */
export const TOWN_ACTION_DEGRADATIONS = [
  'reducedMotion',
  'clipMissing',
  'propAssetMissing',
  'gearAssetMissing',
] as const;
/** One of `TOWN_ACTION_DEGRADATIONS`. */
export type TownActionDegradation = (typeof TOWN_ACTION_DEGRADATIONS)[number];

/** How an accepted action ended. */
export const TOWN_ACTION_OUTCOMES = ['finished', 'cancelled', 'interrupted', 'disposed'] as const;
/** One of `TOWN_ACTION_OUTCOMES`. */
export type TownActionOutcome = (typeof TOWN_ACTION_OUTCOMES)[number];

/** Why an action was interrupted. */
export const TOWN_ACTION_INTERRUPT_REASONS = [
  'superseded',
  'sceneChanged',
  'participantRemoved',
  'contextLost',
] as const;
/** One of `TOWN_ACTION_INTERRUPT_REASONS`. */
export type TownActionInterruptReason = (typeof TOWN_ACTION_INTERRUPT_REASONS)[number];

/**
 * What the stage reports about an action. `contact.from` is always the request's actor;
 * `contact.to` is the partner for `handOff`, otherwise null. `ended.reason` is non-null exactly
 * when the outcome is `interrupted`.
 */
export type TownActionEvent =
  | {
      readonly type: 'accepted';
      readonly actionId: string;
      readonly presentation: 'animated' | 'settled';
      readonly degraded: readonly TownActionDegradation[];
    }
  | {
      readonly type: 'rejected';
      readonly actionId: string;
      readonly reason: TownActionRejectReason;
    }
  | {
      readonly type: 'contact';
      readonly actionId: string;
      readonly contactId: string;
      readonly effect: TownActionContactEffect;
      readonly prop: TownActionPropRef | null;
      readonly from: TownActionActorRef;
      readonly to: TownActionActorRef | null;
    }
  | { readonly type: 'holding'; readonly actionId: string }
  | {
      readonly type: 'ended';
      readonly actionId: string;
      readonly outcome: TownActionOutcome;
      readonly reason: TownActionInterruptReason | null;
    };

/** The optional capability of a `TownStage`. */
export interface TownStageActions {
  readonly townActionSupport: TownActionSupport;
  /** Exactly one `accepted` or `rejected` follows. */
  startAction(request: TownActionRequest): void;
  /** Ends a sustained action `finished` (after `holding`). */
  releaseAction(actionId: string): void;
  /** Ends a running action `cancelled`. */
  cancelAction(actionId: string): void;
  /** Listens for action events; returns the function that stops listening. */
  subscribeActions(listener: (event: TownActionEvent) => void): () => void;
}

/**
 * Whether `stage` has a compatible actions capability: the four methods are functions and
 * `townActionSupport` is a record of version `TOWN_ACTION_CONTRACT_VERSION` with a list of actions.
 * Never throws.
 */
export function supportsTownStageActions(stage: TownStage): stage is TownStage & TownStageActions {
  const candidate: unknown = stage;
  if (typeof candidate !== 'object' && typeof candidate !== 'function') return false;
  if (candidate === null) return false;
  const record = candidate as Readonly<Record<string, unknown>>;
  try {
    const support = record['townActionSupport'];
    return (
      typeof record['startAction'] === 'function' &&
      typeof record['releaseAction'] === 'function' &&
      typeof record['cancelAction'] === 'function' &&
      typeof record['subscribeActions'] === 'function' &&
      isRecord(support) &&
      support['version'] === TOWN_ACTION_CONTRACT_VERSION &&
      Array.isArray(support['actions'])
    );
  } catch {
    return false;
  }
}

const ACTION_NAME = /^[a-z][A-Za-z0-9]*$/;
const PERSON_KINDS = ['actor', 'animal'];
const TARGET_KINDS = ['actor', 'animal', 'item', 'spot', 'point'];

function sameRef(left: { kind: string; id: string }, right: { kind: string; id: string }): boolean {
  return left.kind === right.kind && left.id === right.id;
}

function finitePoint(point: TownPoint): boolean {
  return Number.isFinite(point.x) && Number.isFinite(point.y);
}

function checkRef(
  what: string,
  ref: { readonly kind: string; readonly id?: string; readonly point?: TownPoint },
  allowed: readonly string[],
  problems: string[],
): void {
  const kind: string = ref.kind;
  if (!allowed.includes(kind)) {
    problems.push(`${what} has unknown kind "${kind}"`);
    return;
  }
  if (kind === 'point') {
    if (ref.point === undefined || !finitePoint(ref.point)) {
      problems.push(`${what} point is not finite`);
    }
    return;
  }
  if (ref.id === undefined || ref.id === '') problems.push(`${what} has an empty id`);
}

/**
 * Every problem with a request's own content; empty when valid. The problems:
 *
 * - an unsupported version, an empty `actionId` or `roomId`, an `action` that is not lowerCamelCase,
 *   or a `mode` that is not known;
 * - a ref (actor, partner, target, vessel, gear, contact prop) with an unknown kind or an empty id,
 *   or a point target that is not finite;
 * - a partner that is the actor, duplicate gear ids, or a vessel that is the item target;
 * - a contact with an empty or duplicate id or an unknown effect; a grab, release or handOff
 *   without a prop; a handOff without a partner; two handOffs of one prop; a release or handOff
 *   of a prop the actor does not hold. The actor holds the vessel from the start; grab puts a prop
 *   in hand; release and handOff need it in hand and take it out.
 */
export function validateTownActionRequest(request: TownActionRequest): readonly string[] {
  const problems: string[] = [];
  const version: number = request.version;
  if (version !== TOWN_ACTION_CONTRACT_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (request.actionId === '') problems.push('empty actionId');
  if (!ACTION_NAME.test(request.action)) {
    problems.push(`action "${request.action}" is not lowerCamelCase`);
  }
  const mode: string = request.mode;
  if (!(TOWN_ACTION_MODES as readonly string[]).includes(mode)) {
    problems.push(`unknown mode "${mode}"`);
  }
  if (request.roomId === '') problems.push('empty roomId');
  checkRef('actor', request.actor, PERSON_KINDS, problems);
  if (request.partner !== null) {
    checkRef('partner', request.partner, PERSON_KINDS, problems);
    if (sameRef(request.partner, request.actor)) {
      problems.push(`partner "${request.partner.id}" is the actor`);
    }
  }
  if (request.target !== null) checkRef('target', request.target, TARGET_KINDS, problems);
  if (request.vessel !== null) {
    checkRef('vessel', request.vessel, ['item'], problems);
    if (request.target?.kind === 'item' && request.target.id === request.vessel.id) {
      problems.push(`vessel "${request.vessel.id}" is the target`);
    }
  }
  const gearIds = new Set<string>();
  for (const gear of request.gear) {
    checkRef('gear', gear, ['gear'], problems);
    if (gearIds.has(gear.id)) problems.push(`duplicate gear id "${gear.id}"`);
    gearIds.add(gear.id);
  }
  const contactIds = new Set<string>();
  const handedOff = new Set<string>();
  const held = new Set<string>(request.vessel === null ? [] : [request.vessel.id]);
  for (const contact of request.contacts) {
    if (contact.id === '') problems.push('contact has an empty id');
    else if (contactIds.has(contact.id)) problems.push(`duplicate contact id "${contact.id}"`);
    contactIds.add(contact.id);
    const effect: string = contact.effect;
    if (!(TOWN_ACTION_CONTACT_EFFECTS as readonly string[]).includes(effect)) {
      problems.push(`contact "${contact.id}" has unknown effect "${effect}"`);
    }
    if (contact.prop !== null) checkRef(`contact "${contact.id}" prop`, contact.prop, ['item'], problems);
    if (
      (effect === 'grab' || effect === 'release' || effect === 'handOff') &&
      contact.prop === null
    ) {
      problems.push(`contact "${contact.id}" (${effect}) has no prop`);
    }
    if (contact.prop !== null) {
      const propId = contact.prop.id;
      if (effect === 'grab') held.add(propId);
      if (effect === 'release' || effect === 'handOff') {
        if (!held.has(propId)) {
          problems.push(
            `contact "${contact.id}" (${effect}) uses prop "${propId}" the actor does not hold`,
          );
        }
        held.delete(propId);
      }
    }
    if (effect === 'handOff') {
      if (request.partner === null) problems.push(`contact "${contact.id}" (handOff) has no partner`);
      if (contact.prop !== null) {
        if (handedOff.has(contact.prop.id)) {
          problems.push(`prop "${contact.prop.id}" is handed off more than once`);
        }
        handedOff.add(contact.prop.id);
      }
    }
  }
  return problems;
}

function parseActorRef(value: unknown, what: string): TownActionActorRef {
  const record = requireRecord(value, what);
  const kind = requireString(own(record, 'kind'), `${what}.kind`);
  const id = requireString(own(record, 'id'), `${what}.id`);
  if (kind !== 'actor' && kind !== 'animal') throw new TypeError(`${what}.kind "${kind}" is unknown.`);
  return { kind, id };
}

function parseKindRef<K extends 'item' | 'gear'>(
  value: unknown,
  want: K,
  what: string,
): { readonly kind: K; readonly id: string } {
  const record = requireRecord(value, what);
  const kind = requireString(own(record, 'kind'), `${what}.kind`);
  const id = requireString(own(record, 'id'), `${what}.id`);
  if (kind !== want) throw new TypeError(`${what}.kind must be "${want}".`);
  return { kind: want, id };
}

function parseTarget(value: unknown): TownActionTarget {
  const record = requireRecord(value, 'target');
  const kind = requireString(own(record, 'kind'), 'target.kind');
  switch (kind) {
    case 'actor':
    case 'animal':
      return parseActorRef(record, 'target');
    case 'item':
      return parseKindRef(record, 'item', 'target');
    case 'spot':
      return { kind, id: requireString(own(record, 'id'), 'target.id') };
    case 'point': {
      const point = requireRecord(own(record, 'point'), 'target.point');
      return {
        kind,
        point: {
          x: requireNumber(own(point, 'x'), 'target.point.x'),
          y: requireNumber(own(point, 'y'), 'target.point.y'),
        },
      };
    }
    default:
      throw new TypeError(`target.kind "${kind}" is unknown.`);
  }
}

function present(value: unknown): boolean {
  return value !== null && value !== undefined;
}

function parseContact(value: unknown, index: number): TownActionContact {
  const what = `contacts[${String(index)}]`;
  const record = requireRecord(value, what);
  const effect = requireString(own(record, 'effect'), `${what}.effect`);
  if (!(TOWN_ACTION_CONTACT_EFFECTS as readonly string[]).includes(effect)) {
    throw new TypeError(`${what}.effect "${effect}" is unknown.`);
  }
  const prop = own(record, 'prop');
  return {
    id: requireString(own(record, 'id'), `${what}.id`),
    effect: effect as TownActionContactEffect,
    prop: present(prop) ? parseKindRef(prop, 'item', `${what}.prop`) : null,
  };
}

/**
 * JSON to request. Throws `TypeError` when the shape is wrong (not an object, wrong field types,
 * unknown enum value). Missing optional fields default: target, vessel and partner to null, gear
 * and contacts to `[]`. Unknown keys are ignored. The version must be present and a number; its
 * value is checked by `validateTownActionRequest`, not here.
 */
export function parseTownActionRequest(json: unknown): TownActionRequest {
  const record = requireRecord(json, 'town action request');
  const mode = requireString(own(record, 'mode'), 'mode');
  if (!(TOWN_ACTION_MODES as readonly string[]).includes(mode)) {
    throw new TypeError(`mode "${mode}" is unknown.`);
  }
  const target = own(record, 'target');
  const vessel = own(record, 'vessel');
  const partner = own(record, 'partner');
  const gear = own(record, 'gear');
  const contacts = own(record, 'contacts');
  return {
    version: requireNumber(own(record, 'version'), 'version') as typeof TOWN_ACTION_CONTRACT_VERSION,
    actionId: requireString(own(record, 'actionId'), 'actionId'),
    action: requireString(own(record, 'action'), 'action'),
    mode: mode as TownActionMode,
    roomId: requireString(own(record, 'roomId'), 'roomId'),
    actor: parseActorRef(own(record, 'actor'), 'actor'),
    target: present(target) ? parseTarget(target) : null,
    vessel: present(vessel) ? parseKindRef(vessel, 'item', 'vessel') : null,
    gear: present(gear)
      ? requireArray(gear, 'gear').map((item, i) =>
          parseKindRef(item, 'gear', `gear[${String(i)}]`),
        )
      : [],
    partner: present(partner) ? parseActorRef(partner, 'partner') : null,
    contacts: present(contacts)
      ? requireArray(contacts, 'contacts').map((item, i) => parseContact(item, i))
      : [],
  };
}

function refToJson(ref: { readonly kind: string; readonly id: string }): Record<string, unknown> {
  return { kind: ref.kind, id: ref.id };
}

function targetToJson(target: TownActionTarget): Record<string, unknown> {
  if (target.kind === 'point') {
    return { kind: 'point', point: { x: target.point.x, y: target.point.y } };
  }
  return refToJson(target);
}

/** Request to plain JSON: every field is written, `null` and `[]` included. */
export function townActionRequestToJson(request: TownActionRequest): Record<string, unknown> {
  return {
    version: request.version,
    actionId: request.actionId,
    action: request.action,
    mode: request.mode,
    roomId: request.roomId,
    actor: refToJson(request.actor),
    target: request.target === null ? null : targetToJson(request.target),
    vessel: request.vessel === null ? null : refToJson(request.vessel),
    gear: request.gear.map(refToJson),
    partner: request.partner === null ? null : refToJson(request.partner),
    contacts: request.contacts.map((contact) => ({
      id: contact.id,
      effect: contact.effect,
      prop: contact.prop === null ? null : refToJson(contact.prop),
    })),
  };
}

/**
 * The reject reason a stage gives a request from what it can know without its running actions,
 * or null to accept. In this order:
 *
 * 1. `unsupportedVersion`;
 * 2. `invalidRequest` (`validateTownActionRequest` finds problems);
 * 3. `unsupportedAction` (the action is not in `support.actions`, or it is sustained and the stage
 *    cannot, or it has a handOff contact and the stage cannot);
 * 4. `wrongRoom` (the snapshot's `roomId` is not the request's);
 * 5. `unknownActor` (an `actor`-kind actor or partner is not in the snapshot's actors);
 * 6. `unknownTarget` (an item target, vessel or contact prop is not in the snapshot's items, an
 *    actor-kind target is not in its actors, or a hidden item is the vessel or a contact prop).
 *
 * Animal refs, spot targets and gear are resolved by the stage, not here. `duplicateAction`,
 * `actorBusy`, `propBusy` and `disposed` are stage state (see `createTownActionLedger`).
 */
export function townActionRejection(
  request: TownActionRequest,
  snapshot: TownStageSnapshot,
  support: TownActionSupport,
): TownActionRejectReason | null {
  const version: number = request.version;
  if (version !== TOWN_ACTION_CONTRACT_VERSION) return 'unsupportedVersion';
  if (validateTownActionRequest(request).length > 0) return 'invalidRequest';
  if (
    !support.actions.includes(request.action) ||
    (request.mode === 'sustained' && !support.sustained) ||
    (!support.handOff && request.contacts.some((contact) => contact.effect === 'handOff'))
  ) {
    return 'unsupportedAction';
  }
  if (snapshot.roomId !== request.roomId) return 'wrongRoom';
  const actorIds = new Set(snapshot.actors.map((actor) => actor.id));
  const people = [request.actor, request.partner].filter((ref) => ref !== null);
  if (people.some((ref) => ref.kind === 'actor' && !actorIds.has(ref.id))) return 'unknownActor';
  const items = new Map(snapshot.items.map((item) => [item.id, item]));
  const { target } = request;
  if (target?.kind === 'actor' && !actorIds.has(target.id)) return 'unknownTarget';
  if (target?.kind === 'item' && !items.has(target.id)) return 'unknownTarget';
  const used = [request.vessel, ...request.contacts.map((contact) => contact.prop)];
  for (const prop of used) {
    if (prop === null) continue;
    const item = items.get(prop.id);
    if (item === undefined || item.state === 'hidden') return 'unknownTarget';
  }
  return null;
}
