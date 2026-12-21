// Pure judgement of one stage action against what the case requires, written by hand and never read from the
// request under test: the request's contacts, the emitted contacts (in order, once each), `accepted` first,
// and for a one-shot exactly one `ended` that comes last with outcome `finished`, or for a sustained action
// exactly one `holding`. Cancellation is S4's own expectation, never a pass here.
export interface ExpectedAction {
  readonly action: string;
  readonly actor: string;
  readonly partner?: string;
  /** The ending rule, written by hand per case: a one-shot must end `finished`, a sustained action must hold. */
  readonly mode: 'oneShot' | 'sustained';
  /** The contacts this action must request and emit, in order. Written by hand per case. */
  readonly contacts: readonly string[];
}
export interface RequestFact { readonly action: string; readonly actor: string; readonly partner: string | null; readonly mode: string; readonly contacts: readonly string[] }
export interface EventFact { readonly type: string; readonly contactId?: string; readonly outcome?: string; readonly reason?: string | null; /** Position in the host's shared sequence (events, requests and stage commands). */ readonly seq?: number }
export interface CommandFact { readonly seq: number; readonly type: string; readonly actorId: string | null }

const same = (a: readonly string[], b: readonly string[]) => a.length === b.length && a.every((value, index) => value === b[index]);

export function judgeAction(expected: ExpectedAction, request: RequestFact, events: readonly EventFact[]): string[] {
  const problems: string[] = [];
  // The ending rule comes from the case, never from the request under test: a feature that turns a one-shot into a sustained action is a mismatch, not a pass.
  const mode = expected.mode;
  if (expected.partner !== undefined && request.partner !== expected.partner) problems.push(`partner is ${String(request.partner)}, expected ${expected.partner}`);
  if (request.mode !== expected.mode) problems.push(`mode is ${request.mode}, expected ${expected.mode}`);
  if (!same(request.contacts, expected.contacts)) problems.push(`the request's contacts [${request.contacts.join(',')}] are not the required [${expected.contacts.join(',')}]`);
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
