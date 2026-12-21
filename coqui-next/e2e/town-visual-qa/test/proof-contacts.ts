// Pure mapping from the contacts a request asks for to the landmarks a motion authored. The stage hands
// beat i of the clip to requested contact i, so the resolver must return one time per requested contact in
// the request's order, each taken from the landmark that names that contact. A contact with no landmark is
// never given another landmark's time: it is reported as unmapped.
export interface AuthoredContact { readonly event: string; readonly seconds: number }
export interface UnmappedContact { readonly contact: string; readonly wanted: readonly string[]; readonly authored: readonly string[] }
export interface ContactMap {
  /** One entry per mapped contact, in the request's order. */
  readonly seconds: readonly number[];
  readonly byContact: Readonly<Record<string, number>>;
  readonly events: Readonly<Record<string, string>>;
  readonly unmapped: readonly UnmappedContact[];
}

/** The authored events that satisfy one requested contact, best first. An empty list means the motion set has no such landmark. */
export function wantedEvents(action: string, contact: string, motionId: string, role: string | null, authored: readonly string[]): readonly string[] {
  switch (`${action}:${contact}`) {
    case 'pickUp:grab': return ['lift'];
    case 'place:setDown': case 'place:release': return ['release'];
    case 'handOff:transfer': return motionId === 'house_offer' ? ['offer'] : ['transfer'];
    case 'drink:sip': return ['sip'];
    case 'eat:bite': return ['bite'];
    case 'water:pour': return ['pour'];
    case 'sit:seat': return role !== null && authored.includes(`${role}Seated`) ? [`${role}Seated`] : ['seated'];
    case 'washHands:wash': return ['wet'];
    case 'bedtime:tuckIn': return ['reclined'];
    case 'playBall:kick': return ['release'];
    default: return [];
  }
}

export function mapContacts(action: string, requested: readonly string[], motionId: string, role: string | null, authored: readonly AuthoredContact[]): ContactMap {
  const names = authored.map((item) => item.event);
  const seconds: number[] = [];
  const byContact: Record<string, number> = {};
  const events: Record<string, string> = {};
  const unmapped: UnmappedContact[] = [];
  for (const contact of requested) {
    const wanted = wantedEvents(action, contact, motionId, role, names);
    const hit = wanted.map((event) => authored.find((item) => item.event === event)).find((item) => item !== undefined);
    if (!hit) { unmapped.push({ contact, wanted, authored: names }); continue; }
    seconds.push(hit.seconds);
    byContact[contact] = hit.seconds;
    events[contact] = hit.event;
  }
  return { seconds, byContact, events, unmapped };
}

/**
 * The logged request that a clip-resolver call belongs to: the earliest of that action and actor that no earlier call
 * claimed and that has not already been rejected or ended. Pure: the caller records the claim.
 */
export function pickRequest<T extends { readonly actionId: string; readonly action: string; readonly actor: string }>(
  requests: readonly T[], claimed: ReadonlySet<string>, closed: ReadonlySet<string>, action: string, actorId: string,
): T | null {
  return requests.find((entry) => entry.action === action && entry.actor === actorId && !claimed.has(entry.actionId) && !closed.has(entry.actionId)) ?? null;
}

/** The stage target as a `kind:id` label (a point has no id), or null for an action with no target. */
export function targetLabel(target: { readonly kind: string; readonly id?: string } | null): string | null {
  if (target === null) return null;
  return target.id === undefined ? target.kind : `${target.kind}:${target.id}`;
}

/** Which authored cue plays for which ball: the small ball never plays the large-ball motion. */
export const BALL_CUES: Readonly<Record<string, string>> = {
  'item:ta_fh_patio_ball': 'house_la_bola_grande',
  'item:patio_ball_small': 'house_la_bola_pequena',
};

/**
 * The cues a resolver may play for one request. A `playBall` plays only the cue of the requested ball, and nothing when the
 * ball is unknown or its cue is not among the step's cues; every other action keeps the step's cues.
 */
export function cuesFor(action: string, target: string | null, candidates: readonly string[]): readonly string[] {
  if (action !== 'playBall') return candidates;
  const cue = target === null ? undefined : BALL_CUES[target];
  return cue !== undefined && candidates.includes(cue) ? [cue] : [];
}
