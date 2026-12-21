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
export interface EventFact { readonly type: string; readonly contactId?: string; readonly outcome?: string; readonly reason?: string | null }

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
    if (holding.length !== 1) problems.push(`${String(holding.length)} holding events, expected one`);
    else {
      const heldAt = events.findIndex((event) => event.type === 'holding');
      const lastContact = events.reduce((last, event, index) => (event.type === 'contact' ? index : last), -1);
      if (heldAt < lastContact) problems.push('holding came before the last contact');
    }
    if (ended.length > 1) problems.push(`${String(ended.length)} ended events`);
  } else {
    if (ended.length !== 1) problems.push(`${String(ended.length)} ended events, expected exactly one`);
    else {
      if (events[events.length - 1]?.type !== 'ended') problems.push('events continue after ended');
      if (ended[0]?.outcome !== 'finished') problems.push(`ended with outcome ${String(ended[0]?.outcome)}, not finished`);
    }
  }
  return problems;
}
