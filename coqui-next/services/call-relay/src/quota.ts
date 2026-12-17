import { UpstreamError } from './errors.ts';
import type { Clock, RandomSource, Store, Tx } from './ports.ts';
import {
  CALLER_RE,
  callerPath,
  globalPath,
  pendingFor,
  readCallerDoc,
  readCount,
  readSlots,
  reservationPath,
  splitSlots,
  toReservation,
  writeSlots,
  type ReservationDoc,
  type SlotEntry,
} from './quota-docs.ts';
import { utcDay, type Limits } from './wire.ts';

export interface ReserveRequest {
  readonly language: string;
  readonly placeId: string;
  readonly callId: string;
  readonly wordsOpen: readonly string[];
  readonly wordsHeard: readonly string[];
}

export type CountResult =
  | { readonly kind: 'ok' }
  | { readonly kind: 'too_many_requests' }
  | { readonly kind: 'invalid_caller' };

export type ReserveResult =
  | { readonly kind: 'ok'; readonly remainingToday: number; readonly expiresAtMs: number }
  | { readonly kind: 'concurrent_call_active' }
  | { readonly kind: 'daily_limit_reached' }
  | { readonly kind: 'service_busy_daily' }
  | { readonly kind: 'service_busy_concurrent' }
  | { readonly kind: 'invalid_caller' };

export type StartResult =
  | {
      readonly kind: 'ok';
      readonly leaseId: string;
      readonly leaseExpiresAtMs: number;
      readonly day: string;
      readonly reservation: ReservationDoc;
    }
  | { readonly kind: 'unknown' }
  | { readonly kind: 'expired' }
  | { readonly kind: 'mismatch' }
  | { readonly kind: 'day_limit' };

export type ConfirmResult =
  | { readonly kind: 'ok'; readonly day: string }
  | { readonly kind: 'lost' }
  | { readonly kind: 'day_changed' };

export type RenewResult =
  | { readonly kind: 'ok'; readonly expiresAtMs: number }
  | { readonly kind: 'lost' };

export interface Quota {
  countTokenRequest(callerId: string): Promise<CountResult>;
  reserve(
    callerId: string,
    appId: string,
    request: ReserveRequest,
    ticketHash: string,
  ): Promise<ReserveResult>;
  startCall(ticketHash: string, callerId: string, appId: string): Promise<StartResult>;
  confirmStart(leaseId: string, callerId: string): Promise<ConfirmResult>;
  abortStart(leaseId: string, callerId: string): Promise<void>;
  renewLease(leaseId: string, callerId: string): Promise<RenewResult>;
  releaseLease(leaseId: string, callerId: string): Promise<void>;
}

const RETRY: unique symbol = Symbol('retry');
const MAX_ATTEMPTS = 3;

export function createQuota(
  store: Store,
  limits: Limits,
  random: RandomSource,
  clock: Clock,
): Quota {
  async function run<T>(fn: (tx: Tx) => Promise<T | typeof RETRY>): Promise<T> {
    for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt += 1) {
      let result: T | typeof RETRY;
      try {
        result = await store.runTransaction(fn);
      } catch {
        throw new UpstreamError();
      }
      if (result !== RETRY) return result;
    }
    throw new UpstreamError();
  }

  function newLeaseId(): string {
    const bytes = new Uint8Array(16);
    random.fill(bytes);
    return [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
  }

  return {
    countTokenRequest(callerId) {
      if (!CALLER_RE.test(callerId)) return Promise.resolve({ kind: 'invalid_caller' });
      return run(async (tx): Promise<CountResult | typeof RETRY> => {
        const day = utcDay(clock.now());
        const path = callerPath(day, callerId);
        const doc = await readCallerDoc(tx, path);
        if (utcDay(clock.now()) !== day) return RETRY;
        const tokenRequests = doc.tokenRequests + 1;
        tx.set(path, { calls: doc.calls, tokenRequests });
        return tokenRequests > limits.tokenRequestsDaily
          ? { kind: 'too_many_requests' }
          : { kind: 'ok' };
      });
    },

    reserve(callerId, appId, request, ticketHash) {
      if (!CALLER_RE.test(callerId)) return Promise.resolve({ kind: 'invalid_caller' });
      return run(async (tx): Promise<ReserveResult | typeof RETRY> => {
        const day = utcDay(clock.now());
        const all = await readSlots(tx);
        const caller = await readCallerDoc(tx, callerPath(day, callerId));
        const globalCalls = await readCount(tx, globalPath(day), 'calls');
        const now = clock.now();
        if (utcDay(now) !== day) return RETRY;
        const view = splitSlots(all, now);
        const mine = view.entries.filter((e) => e.callerId === callerId);
        const todayPending = pendingFor(view.entries, day);
        const myPending = pendingFor(view.entries, day, callerId);
        const refuse = (result: ReserveResult): ReserveResult => {
          writeSlots(tx, view);
          return result;
        };
        if (mine.length >= limits.perCallerConcurrent) return refuse({ kind: 'concurrent_call_active' });
        if (caller.calls + myPending >= limits.perCallerDaily) {
          return refuse({ kind: 'daily_limit_reached' });
        }
        if (globalCalls + todayPending >= limits.globalDaily) {
          return refuse({ kind: 'service_busy_daily' });
        }
        if (view.entries.length >= limits.globalConcurrent) {
          return refuse({ kind: 'service_busy_concurrent' });
        }
        const expiresAtMs = now + limits.ticketTtlMs;
        const entry: SlotEntry = {
          kind: 'reservation',
          id: ticketHash,
          callerId,
          appId,
          day,
          expiresAtMs,
          charged: false,
        };
        writeSlots(tx, { entries: [...view.entries, entry], expired: view.expired });
        tx.set(reservationPath(ticketHash), {
          callerId,
          appId,
          day,
          expiresAtMs,
          language: request.language,
          placeId: request.placeId,
          callId: request.callId,
          wordsOpen: request.wordsOpen,
          wordsHeard: request.wordsHeard,
        });
        const remainingToday = limits.perCallerDaily - (caller.calls + myPending + 1);
        return { kind: 'ok', remainingToday, expiresAtMs };
      });
    },

    startCall(ticketHash, callerId, appId) {
      return run(async (tx): Promise<StartResult | typeof RETRY> => {
        const path = reservationPath(ticketHash);
        const reservation = toReservation(await tx.get(path));
        if (reservation === null) return { kind: 'unknown' };
        const startDay = utcDay(clock.now());
        const all = await readSlots(tx);
        const caller = await readCallerDoc(tx, callerPath(startDay, callerId));
        const globalCalls = await readCount(tx, globalPath(startDay), 'calls');
        const now = clock.now();
        if (utcDay(now) !== startDay) return RETRY;
        const view = splitSlots(all, now);
        const withoutTicket = view.entries.filter((e) => !(e.kind === 'reservation' && e.id === ticketHash));
        if (reservation.expiresAtMs <= now) {
          tx.delete(path);
          writeSlots(tx, { entries: withoutTicket, expired: view.expired });
          return { kind: 'expired' };
        }
        if (reservation.callerId !== callerId || reservation.appId !== appId) {
          return { kind: 'mismatch' };
        }
        if (startDay !== reservation.day) {
          if (
            caller.calls + pendingFor(withoutTicket, startDay, callerId) >= limits.perCallerDaily ||
            globalCalls + pendingFor(withoutTicket, startDay) >= limits.globalDaily
          ) {
            tx.delete(path);
            writeSlots(tx, { entries: withoutTicket, expired: view.expired });
            return { kind: 'day_limit' };
          }
        }
        const leaseId = newLeaseId();
        const leaseExpiresAtMs = now + limits.leaseTtlMs;
        const lease: SlotEntry = {
          kind: 'lease',
          id: leaseId,
          callerId,
          appId,
          day: startDay,
          expiresAtMs: leaseExpiresAtMs,
          charged: false,
        };
        tx.delete(path);
        writeSlots(tx, { entries: [...withoutTicket, lease], expired: view.expired });
        return { kind: 'ok', leaseId, leaseExpiresAtMs, day: startDay, reservation };
      });
    },

    confirmStart(leaseId, callerId) {
      return run(async (tx): Promise<ConfirmResult> => {
        const all = await readSlots(tx);
        const entry = all.find((e) => e.kind === 'lease' && e.id === leaseId && e.callerId === callerId);
        if (entry === undefined) return { kind: 'lost' };
        const caller = await readCallerDoc(tx, callerPath(entry.day, callerId));
        const globalCalls = await readCount(tx, globalPath(entry.day), 'calls');
        const now = clock.now();
        if (entry.expiresAtMs <= now || entry.charged) return { kind: 'lost' };
        if (utcDay(now) !== entry.day) return { kind: 'day_changed' };
        const view = splitSlots(all, now);
        const entries = view.entries.map((e) => (e === entry ? { ...entry, charged: true } : e));
        writeSlots(tx, { entries, expired: view.expired });
        tx.set(callerPath(entry.day, callerId), { ...caller, calls: caller.calls + 1 });
        tx.set(globalPath(entry.day), { calls: globalCalls + 1 });
        return { kind: 'ok', day: entry.day };
      });
    },

    abortStart(leaseId, callerId) {
      return run(async (tx): Promise<undefined> => {
        const all = await readSlots(tx);
        const view = splitSlots(all, clock.now());
        const entries = view.entries.filter(
          (e) => !(e.kind === 'lease' && !e.charged && e.id === leaseId && e.callerId === callerId),
        );
        writeSlots(tx, { entries, expired: view.expired });
        return undefined;
      });
    },

    renewLease(leaseId, callerId) {
      return run(async (tx): Promise<RenewResult> => {
        const all = await readSlots(tx);
        const now = clock.now();
        const view = splitSlots(all, now);
        const index = view.entries.findIndex(
          (e) => e.kind === 'lease' && e.id === leaseId && e.callerId === callerId,
        );
        const found = view.entries[index];
        if (found === undefined) {
          writeSlots(tx, view);
          return { kind: 'lost' };
        }
        const expiresAtMs = now + limits.leaseTtlMs;
        const entries = view.entries.map((e, i) => (i === index ? { ...found, expiresAtMs } : e));
        writeSlots(tx, { entries, expired: view.expired });
        return { kind: 'ok', expiresAtMs };
      });
    },

    releaseLease(leaseId, callerId) {
      return run(async (tx): Promise<undefined> => {
        const all = await readSlots(tx);
        const view = splitSlots(all, clock.now());
        const entries = view.entries.filter(
          (e) => !(e.kind === 'lease' && e.id === leaseId && e.callerId === callerId),
        );
        writeSlots(tx, { entries, expired: view.expired });
        return undefined;
      });
    },
  };
}
