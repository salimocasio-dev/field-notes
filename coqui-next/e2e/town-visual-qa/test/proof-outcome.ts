// Pure judgement of one stage action against what the case requires, written by hand and never read from the
// request under test: the request's contacts, the emitted contacts (in order, once each), `accepted` first,
// and for a one-shot exactly one `ended` that comes last with outcome `finished`, or for a sustained action
// exactly one `holding`. Cancellation is S4's own expectation, never a pass here.
export interface ExpectedAction {
  readonly action: string;
  readonly actor: string;
  readonly partner?: string;
  /** The stage target as `kind:id`, written by hand per case. Left out only where the case does not pin one. */
  readonly target?: string;
  /** The ending rule, written by hand per case: a one-shot must end `finished`, a sustained action must hold. */
  readonly mode: 'oneShot' | 'sustained';
  /** The contacts this action must request and emit, in order. Written by hand per case. */
  readonly contacts: readonly string[];
  /**
   * The held vessel as an item id, written by hand per case (the water glass, never the juice). When set, the request's vessel and
   * the prop of every one of its contacts must be this item, and the actor must own it from acceptance through each contact.
   */
  readonly vessel?: string;
}
export interface RequestFact {
  readonly action: string; readonly actor: string; readonly partner: string | null; readonly target?: string | null; readonly mode: string; readonly contacts: readonly string[];
  readonly vessel?: string | null; readonly contactProps?: readonly (string | null)[];
}
export interface EventFact {
  readonly type: string; readonly contactId?: string; readonly outcome?: string; readonly reason?: string | null;
  /** On a contact: what it did, to which prop, by whom (the stage fills all three, town-action-runner.ts fireContactAtIndex). */
  readonly effect?: string; readonly prop?: { readonly id: string } | null; readonly from?: { readonly id: string } | null;
  /** Position in the host's shared sequence (events, requests and stage commands). */ readonly seq?: number;
}
export interface CommandFact { readonly seq: number; readonly type: string; readonly actorId: string | null }

const same = (a: readonly string[], b: readonly string[]) => a.length === b.length && a.every((value, index) => value === b[index]);

export function judgeAction(expected: ExpectedAction, request: RequestFact, events: readonly EventFact[]): string[] {
  const problems: string[] = [];
  // The ending rule comes from the case, never from the request under test: a feature that turns a one-shot into a sustained action is a mismatch, not a pass.
  const mode = expected.mode;
  if (request.action !== expected.action) problems.push(`action is ${request.action}, expected ${expected.action}`);
  if (request.actor !== expected.actor) problems.push(`actor is ${request.actor}, expected ${expected.actor}`);
  if (expected.target !== undefined && request.target !== expected.target) problems.push(`target is ${String(request.target ?? null)}, expected ${expected.target}`);
  if (expected.partner !== undefined && request.partner !== expected.partner) problems.push(`partner is ${String(request.partner)}, expected ${expected.partner}`);
  if (request.mode !== expected.mode) problems.push(`mode is ${request.mode}, expected ${expected.mode}`);
  if (!same(request.contacts, expected.contacts)) problems.push(`the request's contacts [${request.contacts.join(',')}] are not the required [${expected.contacts.join(',')}]`);
  if (expected.vessel !== undefined) {
    if (request.vessel !== expected.vessel) problems.push(`vessel is ${String(request.vessel ?? null)}, expected ${expected.vessel}`);
    const props = request.contactProps ?? [];
    if (props.length !== request.contacts.length || props.some((prop) => prop !== expected.vessel)) {
      problems.push(`the contacts touch [${props.map(String).join(',')}], expected ${expected.vessel} at every contact`);
    }
  }
  const first = events[0];
  if (first?.type !== 'accepted') {
    problems.push(`first event is ${String(first?.type)}${first?.type === 'rejected' && first.reason ? ` (${first.reason})` : ''}, not accepted`);
  }
  const emitted = events.flatMap((event) => (event.type === 'contact' && event.contactId !== undefined ? [event.contactId] : []));
  if (!same(emitted, expected.contacts)) {
    const missing = expected.contacts.filter((id) => !emitted.includes(id));
    const duplicate = emitted.filter((id, index) => emitted.indexOf(id) !== index);
    problems.push(`emitted contacts [${emitted.join(',')}] are not the required [${expected.contacts.join(',')}] in order and once each${missing.length ? `; missing ${missing.join(',')}` : ''}${duplicate.length ? `; repeated ${duplicate.join(',')}` : ''}`);
  }
  for (const event of events) {
    if (event.type !== 'contact') continue;
    const at = `the emitted ${String(event.contactId)}`;
    // Every contact the stage emits is made by the request's actor.
    if (event.from !== undefined && event.from?.id !== expected.actor) problems.push(`${at} is made by ${String(event.from?.id ?? null)}, expected ${expected.actor}`);
    if (expected.vessel !== undefined) {
      // A vessel action (a sip) touches the hand-written glass in the actor's own hand, in the event itself, not only in the request.
      if (event.prop?.id !== expected.vessel) problems.push(`${at} touches ${String(event.prop?.id ?? null)}, expected ${expected.vessel}`);
      if (event.effect !== 'touch') problems.push(`${at} has effect ${String(event.effect ?? null)}, expected touch`);
      if (event.from?.id !== expected.actor) problems.push(`${at} does not name ${expected.actor} as the one who made it`);
    }
  }
  const ended = events.filter((event) => event.type === 'ended');
  const holding = events.filter((event) => event.type === 'holding');
  if (mode === 'sustained') {
    // At its own checkpoint a sustained action holds, after its last contact, and has not ended whatever the outcome:
    // its end belongs to the later release (judgeRelease).
    if (holding.length !== 1) problems.push(`${String(holding.length)} holding events, expected one`);
    else {
      const heldAt = events.findIndex((event) => event.type === 'holding');
      const lastContact = events.reduce((last, event, index) => (event.type === 'contact' ? index : last), -1);
      if (heldAt < lastContact) problems.push('holding came before the last contact');
    }
    if (ended.length > 0) problems.push(`ended (${ended.map((event) => String(event.outcome)).join(',')}) while it should still hold`);
  } else {
    if (ended.length !== 1) problems.push(`${String(ended.length)} ended events, expected exactly one`);
    else {
      if (events[events.length - 1]?.type !== 'ended') problems.push('events continue after ended');
      if (ended[0]?.outcome !== 'finished') problems.push(`ended with outcome ${String(ended[0]?.outcome)}, not finished`);
    }
  }
  return problems;
}

/**
 * The release of a sustained action: from the events it had when an input began to the events it has after that input,
 * exactly one new event arrives and it is `ended`, and it is either `finished` (the feature's own release) or `interrupted`
 * with reason `superseded` where a walkTo or turnTo for that same actor was sent after the input began and before the end
 * (the stage ends a seated actor's sit that way by design). Anything else fails. `via` says which it was, and the command.
 */
export function judgeRelease(
  eventsBefore: readonly EventFact[], eventsAfter: readonly EventFact[],
  context: { readonly actor: string; readonly inputSeq: number; readonly commands: readonly CommandFact[] },
): { problems: string[]; via: string } {
  const problems: string[] = [];
  if (eventsBefore.some((event) => event.type === 'ended')) problems.push('the action had already ended before the input');
  const fresh = eventsAfter.slice(eventsBefore.length);
  if (fresh.length === 0) problems.push('no new event arrived: the release never ended it');
  else if (fresh.length !== 1) problems.push(`${String(fresh.length)} new events arrived (${fresh.map((event) => event.type).join(',')}), expected exactly one ended`);
  const end = fresh[0];
  let via = 'none';
  if (end) {
    if (end.type !== 'ended') problems.push(`the new event is ${end.type}, not ended`);
    else if (end.outcome === 'finished') via = 'finished';
    else if (end.outcome === 'interrupted' && end.reason === 'superseded') {
      const cause = context.commands.filter((command) => (command.type === 'walkTo' || command.type === 'turnTo') && command.actorId === context.actor
        && command.seq > context.inputSeq && end.seq !== undefined && command.seq < end.seq).at(-1);
      if (cause) via = `interrupted:superseded by ${cause.type} for ${context.actor} (command #${String(cause.seq)}, end #${String(end.seq)})`;
      else problems.push(`ended interrupted:superseded with no walkTo or turnTo for ${context.actor} sent after the input (#${String(context.inputSeq)}) and before the end (#${String(end.seq)}); commands seen: ${context.commands.map((command) => `${command.type}:${String(command.actorId)}#${String(command.seq)}`).join(', ') || 'none'}`);
    } else problems.push(`the new event is ended:${String(end.outcome)}${end.reason ? ` (${end.reason})` : ''}, not finished or interrupted:superseded by a walk`);
  }
  return { problems, via };
}

/** A sustained action holding as an input begins that the input does not release must still hold when the input is judged: no new `ended`. */
export function judgeStillHolding(eventsBefore: readonly EventFact[], eventsAfter: readonly EventFact[]): string[] {
  const problems: string[] = [];
  if (!eventsBefore.some((event) => event.type === 'holding') || eventsBefore.some((event) => event.type === 'ended')) problems.push('it was not holding as the input began');
  const fresh = eventsAfter.slice(eventsBefore.length);
  const ends = fresh.filter((event) => event.type === 'ended');
  if (ends.length > 0) problems.push(`ended (${ends.map((event) => `${String(event.outcome)}${event.reason ? `:${event.reason}` : ''}`).join(',')}) although this input does not release it`);
  if (eventsAfter.length < eventsBefore.length) problems.push('its events went missing');
  return problems;
}

/** After the juice is declined no drink may be requested and nothing may be handed to the player. */
export function judgeAfterDecline(requests: readonly { readonly action: string; readonly actor: string; readonly partner: string | null }[]): string[] {
  return requests.flatMap((request) => (request.action === 'drink' ? [`a drink by ${request.actor} was requested after the decline`]
    : request.action === 'handOff' && request.partner === 'player' ? [`a handOff by ${request.actor} to the player was requested after the decline`] : []));
}

/**
 * The stage owner of a prop group against a hand-written expectation. A prop the host does not watch is absent from the map
 * and is never read as nobody: "nobody owns it" needs every listed prop present and null.
 */
export function judgeOwner(heldBy: Readonly<Record<string, string | null | undefined>>, props: readonly string[], is: string | null): string | null {
  const watched = props.filter((id) => heldBy[id] !== undefined);
  if (watched.length === 0) return `none of ${props.join('/')} is watched, so no owner can be read (not watched)`;
  if (is === null) {
    const held = watched.filter((id) => heldBy[id] !== null);
    return held.length === 0 && watched.length === props.length ? null : `${held.length ? held.map((id) => `${id} is owned by ${String(heldBy[id])}` ).join(', ') : `${props.filter((id) => heldBy[id] === undefined).join(', ')} not watched`}, expected nobody`;
  }
  const owner = watched.map((id) => heldBy[id]).find((value) => value !== null) ?? null;
  return owner === is ? null : `the stage owner of ${props.join('/')} is ${String(owner)}, expected ${is}`;
}

/** Every request logged after an input must match an entry of that input's expectations (or its chosen alternatives). */
export function unlistedRequests(requests: readonly { readonly action: string; readonly actor: string }[], allowed: readonly { readonly action: string; readonly actor: string }[]): string[] {
  return requests.filter((request) => !allowed.some((entry) => entry.action === request.action && entry.actor === request.actor))
    .map((request) => `unlisted request ${request.action} by ${request.actor}`);
}

/**
 * The stage owner of a prop group at the moment one contact of an action arrived (the host snapshots the owners with every event).
 * A hand-over to Abuela is owned by her only until the action ends: a refillable vessel then goes back to the world.
 */
export function judgeOwnerAtContact(
  entries: readonly { readonly event: { readonly type: string; readonly actionId: string; readonly contactId?: string }; readonly heldBy: Readonly<Record<string, string | null | undefined>> }[],
  actionId: string, contactId: string, props: readonly string[], is: string | null,
): string | null {
  const entry = entries.find(({ event }) => event.actionId === actionId && event.type === 'contact' && event.contactId === contactId);
  if (!entry) return `no ${contactId} contact of ${actionId} was logged, so the owner at that moment cannot be read`;
  const problem = judgeOwner(entry.heldBy, props, is);
  return problem === null ? null : `at ${contactId}: ${problem}`;
}

/**
 * Who holds a drink's vessel through the action, from the owners the host snapshots with every event: the actor at
 * `accepted` and at every contact (the sip lands on the glass in the kid's hand), and nobody once it has `ended`.
 */
export function judgeVesselHeld(
  entries: readonly { readonly event: { readonly type: string; readonly actionId: string; readonly contactId?: string }; readonly heldBy: Readonly<Record<string, string | null | undefined>> }[],
  actionId: string, vessel: string, actor: string,
): string[] {
  const mine = entries.filter(({ event }) => event.actionId === actionId);
  if (mine.length === 0) return [`no event of ${actionId} was logged, so the owner of ${vessel} cannot be read`];
  const problems: string[] = [];
  for (const { event, heldBy } of mine) {
    const at = `${event.type}${event.contactId ? `:${event.contactId}` : ''}`;
    const owner = heldBy[vessel];
    if (owner === undefined) { problems.push(`${vessel} is not watched, so its owner at ${at} cannot be read`); break; }
    if (event.type === 'accepted' || event.type === 'contact') {
      if (owner !== actor) problems.push(`at ${at} ${vessel} is owned by ${String(owner)}, expected ${actor}`);
    } else if (event.type === 'ended' && owner !== null) problems.push(`after the end ${vessel} is still owned by ${owner}, expected nobody`);
  }
  if (!mine.some(({ event }) => event.type === 'contact')) problems.push(`no contact of ${actionId} was logged, so the owner at the sip cannot be read`);
  return problems;
}

/**
 * The same drink under both motion preferences, from each `accepted` event: without the preference it is `animated` and does
 * not name `reducedMotion`; with it, it is `settled` and names `reducedMotion`. Any other degradation (a missing prop model in
 * the fallback art) is allowed on both, so only the motion preference decides.
 */
export function judgePresentation(
  normal: { readonly presentation: string; readonly degraded: readonly string[] } | null,
  reduced: { readonly presentation: string; readonly degraded: readonly string[] } | null,
): string[] {
  const problems: string[] = [];
  if (!normal) problems.push('the animated drink was never accepted');
  else {
    if (normal.presentation !== 'animated') problems.push(`without the preference the drink is ${normal.presentation}, expected animated`);
    if (normal.degraded.includes('reducedMotion')) problems.push('without the preference the drink still names reducedMotion');
  }
  if (!reduced) problems.push('the reduced-motion drink was never accepted');
  else {
    if (reduced.presentation !== 'settled') problems.push(`with the preference the drink is ${reduced.presentation}, expected settled`);
    if (!reduced.degraded.includes('reducedMotion')) problems.push(`with the preference the drink does not name reducedMotion (degraded: ${reduced.degraded.join(',') || 'none'})`);
  }
  return problems;
}

/** A drink is requested exactly once, by the player (never by anyone else, never twice). */
export function judgeDrinkRequests(requests: readonly { readonly action: string; readonly actor: string }[], label: string): string[] {
  const drinks = requests.filter((request) => request.action === 'drink');
  if (drinks.length !== 1) return [`${label}: ${String(drinks.length)} drink requests (${drinks.map((request) => request.actor).join(', ') || 'none'}), expected exactly one`];
  return drinks[0]?.actor === 'player' ? [] : [`${label}: the drink was requested by ${String(drinks[0]?.actor)}, expected player`];
}

/** The engine's held item against the hand-written expectation (an item id, or null for empty hands). */
export function judgeHeld(actual: string | null, expected: string | null, label: string): string | null {
  return actual === expected ? null : `${label}: the kid is holding ${String(actual)}, expected ${String(expected)}`;
}

/** A drink cancelled by a room change: accepted first, exactly one `ended` (cancelled or interrupted) that comes last, and no sip after it. */
export function judgeCancel(events: readonly EventFact[]): string[] {
  const problems: string[] = [];
  if (events[0]?.type !== 'accepted') problems.push(`the cancelled drink's first event is ${String(events[0]?.type)}, not accepted`);
  const ends = events.filter((event) => event.type === 'ended');
  if (ends.length !== 1) problems.push(`the cancelled drink must end exactly once (it ended ${String(ends.length)} times)`);
  if (events.at(-1)?.type !== 'ended') problems.push(`events continue after the cancelled drink ended (${events.map((event) => event.type).join(',')})`);
  const end = ends[0];
  if (end && end.outcome !== 'cancelled' && end.outcome !== 'interrupted') problems.push(`the drink ended as ${String(end.outcome)}, not cancelled or interrupted`);
  const endAt = events.findIndex((event) => event.type === 'ended');
  if (endAt >= 0 && events.some((event, index) => index > endAt && event.type === 'contact' && event.contactId === 'sip')) problems.push('a sip landed after the cancel');
  return problems;
}

/** What arrived after a first read of an action: the later read must hold exactly the events of the first (nothing late, nothing lost). */
export function lateEvents(first: readonly EventFact[], later: readonly EventFact[]): string[] {
  const name = (event: EventFact) => `${event.type}${event.contactId ? `:${event.contactId}` : ''}${event.outcome ? `:${event.outcome}` : ''}`;
  const a = first.map(name);
  const b = later.map(name);
  return a.length === b.length && a.every((value, index) => value === b[index]) ? [] : [`the events changed after the first read: [${a.join(',')}] then [${b.join(',')}]`];
}
