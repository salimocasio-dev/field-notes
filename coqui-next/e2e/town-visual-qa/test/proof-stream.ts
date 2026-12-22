// Pure judgement of the shape of a page's whole action stream, run once on every page when it closes (and before a reload wipes
// the logs). It knows nothing about any scenario: whatever a scenario read, a stream that breaks these invariants is a failure.
export interface StreamRequest { readonly actionId: string; readonly action: string; readonly contacts: readonly string[] }
export interface StreamEvent { readonly type: string; readonly actionId: string; readonly contactId?: string }

/**
 * Per logged request, in the order its events arrived: the first event is `accepted` or `rejected` (and `accepted` is never
 * repeated); nothing follows `rejected`; at most one `ended` and nothing after it; each contact at most once and only
 * a contact the request asked for; `rejected` only as the first event; at most one `holding`. Every event must belong to a
 * logged request, and every logged request must have been answered (the stage accepts or rejects in the same call). A known
 * rejection is a valid stream.
 */
export function judgeStream(requests: readonly StreamRequest[], events: readonly StreamEvent[]): string[] {
  const problems: string[] = [];
  const byId = new Map(requests.map((request) => [request.actionId, request]));
  // An action id is never reused on one stage (town-actions.ts): two requests under one id would hide an unanswered one.
  const ids = requests.map((request) => request.actionId);
  for (const id of new Set(ids.filter((value, index) => ids.indexOf(value) !== index))) problems.push(`${id}: ${String(ids.filter((value) => value === id).length)} requests share this action id`);
  const seen = new Map<string, StreamEvent[]>();
  for (const event of events) {
    if (!byId.has(event.actionId)) { problems.push(`an ${event.type} event arrived for ${event.actionId}, which no logged request started`); continue; }
    const list = seen.get(event.actionId) ?? [];
    list.push(event);
    seen.set(event.actionId, list);
  }
  for (const request of requests) if (!seen.has(request.actionId)) problems.push(`${request.action} ${request.actionId}: the request was never answered (no accepted or rejected)`);
  for (const [actionId, list] of seen) {
    const request = byId.get(actionId);
    const label = `${request?.action ?? 'action'} ${actionId}`;
    const first = list[0];
    if (first?.type !== 'accepted' && first?.type !== 'rejected') problems.push(`${label}: the first event is ${String(first?.type)}, not accepted or rejected`);
    const contacts = new Set<string>();
    let closed: string | null = null;
    let ends = 0;
    let holds = 0;
    list.forEach((event, index) => {
      if (closed !== null) problems.push(`${label}: ${event.type} arrived after ${closed}`);
      if (event.type === 'accepted' && index > 0) problems.push(`${label}: accepted arrived again after other events`);
      if (event.type === 'rejected') { if (index > 0) problems.push(`${label}: rejected arrived after other events`); closed ??= 'rejected'; }
      if (event.type === 'holding') { holds += 1; if (holds > 1) problems.push(`${label}: more than one holding event`); }
      if (event.type === 'ended') { ends += 1; if (ends > 1) problems.push(`${label}: more than one ended event`); closed ??= 'ended'; }
      if (event.type === 'contact') {
        const id = event.contactId ?? '(none)';
        if (contacts.has(id)) problems.push(`${label}: contact ${id} arrived more than once`);
        contacts.add(id);
        if (request && !request.contacts.includes(id)) problems.push(`${label}: contact ${id} was not asked for (the request asked for ${request.contacts.join(',') || 'none'})`);
      }
    });
  }
  return problems;
}
