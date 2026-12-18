/**
 * The Town action ledger: a pure, deterministic tracker that a stage and a game both use, so that
 * every action has exactly one terminal outcome and late or duplicate events are dropped. See
 * `town-actions.ts` for the rules the events follow.
 *
 * @module
 */
import {
  type TownActionActorRef,
  type TownActionEvent,
  type TownActionInterruptReason,
  type TownActionRequest,
  validateTownActionRequest,
} from './town-actions';

/** Where an action is in its life. */
export type TownActionStatus =
  | 'unknown'
  | 'requested'
  | 'running'
  | 'holding'
  | 'ended'
  | 'rejected';

/** What `open` did with a request. */
export type TownActionOpenResult = 'opened' | 'duplicate' | 'invalid';

/** Why `admit` dropped an event. */
export const TOWN_ACTION_IGNORE_REASONS = [
  'unknownAction', // no open() for this id
  'afterTerminal', // anything after `ended` or `rejected`
  'alreadyAcknowledged', // second accepted/rejected
  'duplicateAttempt', // rejected/duplicateAction: answers a second startAction, never the original
  'notAccepted', // contact/holding/ended before accepted
  'unknownContact', // contactId not in the request
  'contactOutOfOrder', // a later contact before an earlier one
  'duplicateContact', // contact fired twice
  'contactMismatch', // effect/prop/from/to disagree with the request
  'notSustained', // holding on a oneShot
  'duplicateHolding',
  'contactAfterHolding',
  'finishedEarly', // finished before all contacts (and before holding when sustained)
  'reasonMismatch', // interrupted without reason, or a reason on another outcome
] as const;
/** One of `TOWN_ACTION_IGNORE_REASONS`. */
export type TownActionIgnoreReason = (typeof TOWN_ACTION_IGNORE_REASONS)[number];

/** Whether an event may be acted on. */
export type TownActionAdmission =
  | { readonly admitted: true }
  | { readonly admitted: false; readonly reason: TownActionIgnoreReason };

/** The tracker. */
export interface TownActionLedger {
  /**
   * Registers a request before it is sent. `duplicate` if the id was ever opened; `invalid` if
   * `validateTownActionRequest` finds problems. Only `opened` tracks it.
   */
  open(request: TownActionRequest): TownActionOpenResult;
  /**
   * Checks one event against the action's history and records it when admitted. Act only on
   * admitted events. A stage that receives a duplicate `startAction` emits
   * `rejected`/`duplicateAction` for the id. That answers the second attempt, never the original,
   * so the ledger ignores it (`duplicateAttempt`) whatever the action's status and changes nothing.
   */
  admit(event: TownActionEvent): TownActionAdmission;
  status(actionId: string): TownActionStatus;
  /** Contact ids fired so far, in order (`[]` for unknown ids). */
  firedContacts(actionId: string): readonly string[];
  /** Ids of actions requested, running or holding, in open order. */
  active(): readonly string[];
  /** Ids of accepted, unended actions in which `ref` is the actor or partner. */
  activeFor(ref: TownActionActorRef): readonly string[];
  /**
   * Ends every accepted, unended action with `outcome` and returns the `ended` events, in open
   * order, already admitted. Requested actions that are not yet acknowledged get a
   * `rejected`/`disposed` when the outcome is `disposed`, and stay requested when it is
   * `interrupted` (their acknowledgement is still coming). Used on dispose and on scene change.
   * Throws `TypeError` unless `reason` is non-null exactly when `outcome` is `interrupted`.
   */
  endAll(
    outcome: 'interrupted' | 'disposed',
    reason: TownActionInterruptReason | null,
  ): readonly TownActionEvent[];
}

interface Entry {
  readonly request: TownActionRequest;
  status: Exclude<TownActionStatus, 'unknown'>;
  readonly fired: string[];
}

type Ref = { readonly kind: string; readonly id: string };

function sameRef(left: Ref | null, right: Ref | null): boolean {
  if (left === null || right === null) return left === right;
  return left.kind === right.kind && left.id === right.id;
}

const deny = (reason: TownActionIgnoreReason): TownActionAdmission => ({ admitted: false, reason });
const ADMIT: TownActionAdmission = { admitted: true };

function admitContact(
  entry: Entry,
  event: Extract<TownActionEvent, { type: 'contact' }>,
): TownActionAdmission {
  const { request } = entry;
  if (entry.status === 'holding') return deny('contactAfterHolding');
  const index = request.contacts.findIndex((contact) => contact.id === event.contactId);
  if (index < 0) return deny('unknownContact');
  const contact = request.contacts[index];
  if (contact === undefined) return deny('unknownContact');
  if (entry.fired.includes(contact.id)) return deny('duplicateContact');
  if (index !== entry.fired.length) return deny('contactOutOfOrder');
  const to = contact.effect === 'handOff' ? request.partner : null;
  if (
    event.effect !== contact.effect ||
    !sameRef(event.prop, contact.prop) ||
    !sameRef(event.from, request.actor) ||
    !sameRef(event.to, to)
  ) {
    return deny('contactMismatch');
  }
  entry.fired.push(contact.id);
  return ADMIT;
}

function admitEnded(
  entry: Entry,
  event: Extract<TownActionEvent, { type: 'ended' }>,
): TownActionAdmission {
  if ((event.reason !== null) !== (event.outcome === 'interrupted')) return deny('reasonMismatch');
  if (event.outcome === 'finished') {
    const allFired = entry.fired.length === entry.request.contacts.length;
    const posed = entry.request.mode === 'oneShot' || entry.status === 'holding';
    if (!allFired || !posed) return deny('finishedEarly');
  }
  entry.status = 'ended';
  return ADMIT;
}

/** Creates an empty ledger. */
export function createTownActionLedger(): TownActionLedger {
  const entries = new Map<string, Entry>();

  const open = (request: TownActionRequest): TownActionOpenResult => {
    if (entries.has(request.actionId)) return 'duplicate';
    if (validateTownActionRequest(request).length > 0) return 'invalid';
    entries.set(request.actionId, { request, status: 'requested', fired: [] });
    return 'opened';
  };

  const admit = (event: TownActionEvent): TownActionAdmission => {
    const entry = entries.get(event.actionId);
    if (entry === undefined) return deny('unknownAction');
    if (event.type === 'rejected' && event.reason === 'duplicateAction') {
      return deny('duplicateAttempt');
    }
    if (entry.status === 'ended' || entry.status === 'rejected') return deny('afterTerminal');
    if (event.type === 'accepted' || event.type === 'rejected') {
      if (entry.status !== 'requested') return deny('alreadyAcknowledged');
      entry.status = event.type === 'accepted' ? 'running' : 'rejected';
      return ADMIT;
    }
    if (entry.status === 'requested') return deny('notAccepted');
    switch (event.type) {
      case 'contact':
        return admitContact(entry, event);
      case 'holding':
        if (entry.request.mode === 'oneShot') return deny('notSustained');
        if (entry.status === 'holding') return deny('duplicateHolding');
        if (entry.fired.length < entry.request.contacts.length) return deny('finishedEarly');
        entry.status = 'holding';
        return ADMIT;
      case 'ended':
        return admitEnded(entry, event);
    }
  };

  const idsWhere = (keep: (entry: Entry) => boolean): string[] =>
    [...entries.entries()].filter(([, entry]) => keep(entry)).map(([id]) => id);

  return {
    open,
    admit,
    status: (actionId) => entries.get(actionId)?.status ?? 'unknown',
    firedContacts: (actionId) => [...(entries.get(actionId)?.fired ?? [])],
    active: () =>
      idsWhere(
        (entry) =>
          entry.status === 'requested' || entry.status === 'running' || entry.status === 'holding',
      ),
    activeFor: (ref) =>
      idsWhere(
        (entry) =>
          (entry.status === 'running' || entry.status === 'holding') &&
          (sameRef(entry.request.actor, ref) || sameRef(entry.request.partner, ref)),
      ),
    endAll: (outcome, reason) => {
      if ((reason !== null) !== (outcome === 'interrupted')) {
        throw new TypeError(
          outcome === 'interrupted'
            ? 'An interrupted outcome needs a reason.'
            : 'Only an interrupted outcome has a reason.',
        );
      }
      const events: TownActionEvent[] = [];
      for (const [actionId, entry] of entries) {
        if (entry.status === 'running' || entry.status === 'holding') {
          entry.status = 'ended';
          events.push({ type: 'ended', actionId, outcome, reason });
        } else if (entry.status === 'requested' && outcome === 'disposed') {
          entry.status = 'rejected';
          events.push({ type: 'rejected', actionId, reason: 'disposed' });
        }
      }
      return events;
    },
  };
}
