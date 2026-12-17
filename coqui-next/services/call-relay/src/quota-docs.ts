import type { Tx } from './ports.ts';

export type SlotKind = 'reservation' | 'lease';

export interface SlotEntry {
  readonly kind: SlotKind;
  readonly id: string;
  readonly callerId: string;
  readonly appId: string;
  readonly day: string;
  readonly expiresAtMs: number;
  readonly charged: boolean;
}

export interface ReservationDoc {
  readonly callerId: string;
  readonly appId: string;
  readonly day: string;
  readonly expiresAtMs: number;
  readonly language: string;
  readonly placeId: string;
  readonly callId: string;
  readonly wordsOpen: readonly string[];
  readonly wordsHeard: readonly string[];
}

export const SLOTS_PATH = 'slots';
export const CALLER_RE = /^[A-Za-z0-9:_-]+$/;

export const callerPath = (day: string, callerId: string): string => `days/${day}/callers/${callerId}`;
export const globalPath = (day: string): string => `days/${day}/global`;
export const reservationPath = (hash: string): string => `reservations/${hash}`;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function toEntry(raw: unknown): SlotEntry | null {
  if (!isRecord(raw)) return null;
  const { kind, id, callerId, appId, day, expiresAtMs } = raw;
  if (kind !== 'reservation' && kind !== 'lease') return null;
  if (
    typeof id !== 'string' ||
    typeof callerId !== 'string' ||
    typeof appId !== 'string' ||
    typeof day !== 'string' ||
    typeof expiresAtMs !== 'number'
  ) {
    return null;
  }
  return { kind, id, callerId, appId, day, expiresAtMs, charged: raw['charged'] !== false };
}

export interface SlotsView {
  readonly entries: SlotEntry[];
  readonly expired: SlotEntry[];
}

export async function readSlots(tx: Tx): Promise<SlotEntry[]> {
  const doc = await tx.get(SLOTS_PATH);
  const raw = isRecord(doc) && Array.isArray(doc['entries']) ? (doc['entries'] as unknown[]) : [];
  const entries: SlotEntry[] = [];
  for (const item of raw) {
    const entry = toEntry(item);
    if (entry !== null) entries.push(entry);
  }
  return entries;
}

export function splitSlots(all: readonly SlotEntry[], now: number): SlotsView {
  const entries: SlotEntry[] = [];
  const expired: SlotEntry[] = [];
  for (const entry of all) (entry.expiresAtMs <= now ? expired : entries).push(entry);
  return { entries, expired };
}

export function writeSlots(tx: Tx, view: SlotsView): void {
  tx.set(SLOTS_PATH, { entries: view.entries });
  for (const gone of view.expired) {
    if (gone.kind === 'reservation') tx.delete(reservationPath(gone.id));
  }
}

export async function readCount(tx: Tx, path: string, field: string): Promise<number> {
  const doc = await tx.get(path);
  if (!isRecord(doc)) return 0;
  const value = doc[field];
  return typeof value === 'number' ? value : 0;
}

export async function readCallerDoc(
  tx: Tx,
  path: string,
): Promise<{ calls: number; tokenRequests: number }> {
  const doc = await tx.get(path);
  if (!isRecord(doc)) return { calls: 0, tokenRequests: 0 };
  const calls = doc['calls'];
  const tokenRequests = doc['tokenRequests'];
  return {
    calls: typeof calls === 'number' ? calls : 0,
    tokenRequests: typeof tokenRequests === 'number' ? tokenRequests : 0,
  };
}

function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((v): v is string => typeof v === 'string') : [];
}

export function toReservation(doc: unknown): ReservationDoc | null {
  if (!isRecord(doc)) return null;
  const { callerId, appId, day, expiresAtMs, language, placeId, callId } = doc;
  if (
    typeof callerId !== 'string' ||
    typeof appId !== 'string' ||
    typeof day !== 'string' ||
    typeof expiresAtMs !== 'number' ||
    typeof language !== 'string' ||
    typeof placeId !== 'string' ||
    typeof callId !== 'string'
  ) {
    return null;
  }
  return {
    callerId,
    appId,
    day,
    expiresAtMs,
    language,
    placeId,
    callId,
    wordsOpen: strings(doc['wordsOpen']),
    wordsHeard: strings(doc['wordsHeard']),
  };
}

// Calls a day will still be charged for: reservations and leases not yet confirmed live.
export function pendingFor(entries: readonly SlotEntry[], day: string, callerId?: string): number {
  return entries.filter(
    (e) =>
      e.day === day &&
      (e.kind === 'reservation' || !e.charged) &&
      (callerId === undefined || e.callerId === callerId),
  ).length;
}
