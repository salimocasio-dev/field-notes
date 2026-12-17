import { UpstreamError } from './errors.ts';
import type { Clock, RandomSource, Store, Tx } from './ports.ts';
import {
  CALLER_RE,
  callerPath,
  globalPath,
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
  | { readonly kind: 'ok'; readonly remainingToday: number }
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
      readonly reservation: ReservationDoc;
    }
  | { readonly kind: 'unknown' }
  | { readonly kind: 'expired' }
  | { readonly kind: 'mismatch' }
  | { readonly kind: 'day_limit' };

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
        const todayReservations = view.entries.filter((e) => e.kind === 'reservation' && e.day === day);
        const myReservations = todayReservations.filter((e) => e.callerId === callerId).length;
        const refuse = (result: ReserveResult): ReserveResult => {
          writeSlots(tx, view);
          return result;
        };
        if (mine.length >= limits.perCallerConcurrent) return refuse({ kind: 'concurrent_call_active' });
        if (caller.calls + myReservations >= limits.perCallerDaily) {
          return refuse({ kind: 'daily_limit_reached' });
        }
        if (globalCalls + todayReservations.length >= limits.globalDaily) {
          return refuse({ kind: 'service_busy_daily' });
        }
        if (view.entries.length >= limits.globalConcurrent) {
          return refuse({ kind: 'service_busy_concurrent' });
        }
        const expiresAtMs = now + limits.ticketTtlMs;
        const entry: SlotEntry = { kind: 'reservation', id: ticketHash, callerId, appId, day, expiresAtMs };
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
        const remainingToday = limits.perCallerDaily - (caller.calls + myReservations + 1);
        return { kind: 'ok', remainingToday };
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
          const others = withoutTicket.filter((e) => e.kind === 'reservation' && e.day === startDay);
          const mine = others.filter((e) => e.callerId === callerId).length;
          if (
            caller.calls + mine >= limits.perCallerDaily ||
            globalCalls + others.length >= limits.globalDaily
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
        };
        tx.delete(path);
        writeSlots(tx, { entries: [...withoutTicket, lease], expired: view.expired });
        tx.set(callerPath(startDay, callerId), { ...caller, calls: caller.calls + 1 });
        tx.set(globalPath(startDay), { calls: globalCalls + 1 });
        return { kind: 'ok', leaseId, leaseExpiresAtMs, reservation };
      });
    },

    abortStart(leaseId, callerId) {
      return run(async (tx): Promise<undefined | typeof RETRY> => {
        const all = await readSlots(tx);
        const lease = all.find((e) => e.kind === 'lease' && e.id === leaseId && e.callerId === callerId);
        if (lease === undefined) return undefined;
        const caller = await readCallerDoc(tx, callerPath(lease.day, callerId));
        const globalCalls = await readCount(tx, globalPath(lease.day), 'calls');
        const view = splitSlots(
          all.filter((e) => e !== lease),
          clock.now(),
        );
        writeSlots(tx, view);
        tx.set(callerPath(lease.day, callerId), { ...caller, calls: Math.max(0, caller.calls - 1) });
        tx.set(globalPath(lease.day), { calls: Math.max(0, globalCalls - 1) });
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
