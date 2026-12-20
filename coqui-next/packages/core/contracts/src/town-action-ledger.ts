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
  parseTownActionRequest,
  townActionRequestToJson,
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

/** A ledger that can also be saved as plain data. */
export interface CheckpointableTownActionLedger extends TownActionLedger {
  /** A deep copy of every tracked action, in open order. */
  checkpoint(): TownActionLedgerCheckpoint;
}

/** The version of `TownActionLedgerCheckpoint`. */
export const TOWN_ACTION_LEDGER_CHECKPOINT_VERSION = 1 as const;

/** One tracked action as saved: its request, status and the contacts fired so far. */
export interface TownActionLedgerCheckpointEntry {
  /** The request as opened. */
  readonly request: TownActionRequest;
  /** Where the action is in its life. */
  readonly status: Exclude<TownActionStatus, 'unknown'>;
  /** Contact ids fired so far, in order. */
  readonly fired: readonly string[];
}

/** The whole ledger, in open order. Plain data: JSON-safe through the two functions below. */
export interface TownActionLedgerCheckpoint {
  /** Always `TOWN_ACTION_LEDGER_CHECKPOINT_VERSION`. */
  readonly version: typeof TOWN_ACTION_LEDGER_CHECKPOINT_VERSION;
  /** Every tracked action, in open order. */
  readonly entries: readonly TownActionLedgerCheckpointEntry[];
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
export function createTownActionLedger(): CheckpointableTownActionLedger {
  return buildLedger([]);
}

function buildLedger(initial: readonly Entry[]): CheckpointableTownActionLedger {
  const entries = new Map<string, Entry>(initial.map((entry) => [entry.request.actionId, entry]));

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
    checkpoint: () => ({
      version: TOWN_ACTION_LEDGER_CHECKPOINT_VERSION,
      entries: [...entries.values()].map((entry) => ({
        request: cloneRequest(entry.request),
        status: entry.status,
        fired: [...entry.fired],
      })),
    }),
  };
}

function cloneRequest(request: TownActionRequest): TownActionRequest {
  return parseTownActionRequest(townActionRequestToJson(request));
}

const CHECKPOINT_STATUSES: readonly string[] = [
  'requested',
  'running',
  'holding',
  'ended',
  'rejected',
];

function checkpointEntryProblems(entry: TownActionLedgerCheckpointEntry): string[] {
  const { request, status, fired } = entry;
  const what = `action "${request.actionId}"`;
  const problems = validateTownActionRequest(request).map((problem) => `${what}: ${problem}`);
  if (!CHECKPOINT_STATUSES.includes(status)) {
    problems.push(`${what} has unknown status "${status}"`);
  }
  const inOrder =
    fired.length <= request.contacts.length &&
    fired.every((id, index) => request.contacts[index]?.id === id);
  if (!inOrder) problems.push(`${what} fired contacts that are not the first contacts in order`);
  if ((status === 'requested' || status === 'rejected') && fired.length > 0) {
    problems.push(`${what} is ${status} but has fired contacts`);
  }
  if (status === 'holding') {
    if (request.mode === 'oneShot') problems.push(`${what} is holding but is oneShot`);
    if (fired.length !== request.contacts.length) {
      problems.push(`${what} is holding before all contacts fired`);
    }
  }
  return problems;
}

/** Every problem with a checkpoint; empty when it can be restored. */
export function validateTownActionLedgerCheckpoint(
  checkpoint: TownActionLedgerCheckpoint,
): readonly string[] {
  const problems: string[] = [];
  const version: number = checkpoint.version;
  if (version !== TOWN_ACTION_LEDGER_CHECKPOINT_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  const ids = new Set<string>();
  for (const entry of checkpoint.entries) {
    const { actionId } = entry.request;
    if (ids.has(actionId)) problems.push(`duplicate actionId "${actionId}"`);
    ids.add(actionId);
    problems.push(...checkpointEntryProblems(entry));
  }
  return problems;
}

/**
 * A ledger that behaves exactly like the checkpointed one from that point. Throws `TypeError`
 * listing problems when the checkpoint is invalid.
 */
export function restoreTownActionLedger(
  checkpoint: TownActionLedgerCheckpoint,
): CheckpointableTownActionLedger {
  const problems = validateTownActionLedgerCheckpoint(checkpoint);
  if (problems.length > 0) {
    throw new TypeError(`Invalid ledger checkpoint: ${problems.join('; ')}`);
  }
  return buildLedger(
    checkpoint.entries.map((entry) => ({
      request: cloneRequest(entry.request),
      status: entry.status,
      fired: [...entry.fired],
    })),
  );
}

/** The JSON of a checkpoint. */
export function townActionLedgerCheckpointToJson(
  checkpoint: TownActionLedgerCheckpoint,
): Record<string, unknown> {
  return {
    version: checkpoint.version,
    entries: checkpoint.entries.map((entry) => ({
      request: townActionRequestToJson(entry.request),
      status: entry.status,
      fired: [...entry.fired],
    })),
  };
}

/** Reads a checkpoint. Throws `TypeError` on a bad shape or any validation problem. */
export function parseTownActionLedgerCheckpoint(json: unknown): TownActionLedgerCheckpoint {
  if (typeof json !== 'object' || json === null || Array.isArray(json)) {
    throw new TypeError('Ledger checkpoint must be a JSON object.');
  }
  const record = json as Readonly<Record<string, unknown>>;
  const rawEntries = record['entries'];
  if (!Array.isArray(rawEntries)) throw new TypeError('Ledger checkpoint entries must be a list.');
  const entries = (rawEntries as readonly unknown[]).map((raw): TownActionLedgerCheckpointEntry => {
    if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
      throw new TypeError('Ledger checkpoint entry must be a JSON object.');
    }
    const entry = raw as Readonly<Record<string, unknown>>;
    const { status, fired } = entry;
    if (typeof status !== 'string' || !CHECKPOINT_STATUSES.includes(status)) {
      throw new TypeError(`Ledger checkpoint has unknown status "${String(status)}".`);
    }
    if (!Array.isArray(fired) || !(fired as unknown[]).every((id) => typeof id === 'string')) {
      throw new TypeError('Ledger checkpoint fired must be a list of strings.');
    }
    return {
      request: parseTownActionRequest(entry['request']),
      status: status as TownActionLedgerCheckpointEntry['status'],
      fired: [...(fired as readonly string[])],
    };
  });
  const checkpoint = {
    version: record['version'] as typeof TOWN_ACTION_LEDGER_CHECKPOINT_VERSION,
    entries,
  };
  const problems = validateTownActionLedgerCheckpoint(checkpoint);
  if (problems.length > 0) {
    throw new TypeError(`Invalid ledger checkpoint: ${problems.join('; ')}`);
  }
  return checkpoint;
}
