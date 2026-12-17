import { UpstreamError } from './errors.ts';
import type { RandomSource, Store, Tx } from './ports.ts';
import {
  CALLER_RE,
  callerPath,
  globalPath,
  readCallerDoc,
  readCount,
  readSlots,
  reservationPath,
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
  | { readonly kind: 'mismatch' };

export type RenewResult =
  | { readonly kind: 'ok'; readonly expiresAtMs: number }
  | { readonly kind: 'lost' };

export interface Quota {
  countTokenRequest(callerId: string, now: number): Promise<CountResult>;
  reserve(
    callerId: string,
    appId: string,
    request: ReserveRequest,
    ticketHash: string,
    now: number,
  ): Promise<ReserveResult>;
  startCall(ticketHash: string, callerId: string, appId: string, now: number): Promise<StartResult>;
  renewLease(leaseId: string, callerId: string, now: number): Promise<RenewResult>;
  releaseLease(leaseId: string, callerId: string, now: number): Promise<void>;
}

export function createQuota(store: Store, limits: Limits, random: RandomSource): Quota {
  async function run<T>(fn: (tx: Tx) => Promise<T>): Promise<T> {
    try {
      return await store.runTransaction(fn);
    } catch {
      throw new UpstreamError();
    }
  }

  function newLeaseId(): string {
    const bytes = new Uint8Array(16);
    random.fill(bytes);
    return [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
  }

  return {
    countTokenRequest(callerId, now) {
      if (!CALLER_RE.test(callerId)) return Promise.resolve({ kind: 'invalid_caller' });
      const day = utcDay(now);
      const path = callerPath(day, callerId);
      return run(async (tx): Promise<CountResult> => {
        const doc = await readCallerDoc(tx, path);
        const tokenRequests = doc.tokenRequests + 1;
        tx.set(path, { calls: doc.calls, tokenRequests });
        return tokenRequests > limits.tokenRequestsDaily
          ? { kind: 'too_many_requests' }
          : { kind: 'ok' };
      });
    },

    reserve(callerId, appId, request, ticketHash, now) {
      if (!CALLER_RE.test(callerId)) return Promise.resolve({ kind: 'invalid_caller' });
      const day = utcDay(now);
      return run(async (tx): Promise<ReserveResult> => {
        const view = await readSlots(tx, now);
        const caller = await readCallerDoc(tx, callerPath(day, callerId));
        const globalCalls = await readCount(tx, globalPath(day), 'calls');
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

    startCall(ticketHash, callerId, appId, now) {
      return run(async (tx): Promise<StartResult> => {
        const path = reservationPath(ticketHash);
        const reservation = toReservation(await tx.get(path));
        if (reservation === null) return { kind: 'unknown' };
        const view = await readSlots(tx, now);
        if (reservation.expiresAtMs <= now) {
          tx.delete(path);
          writeSlots(tx, { entries: view.entries.filter((e) => e.id !== ticketHash), expired: view.expired });
          return { kind: 'expired' };
        }
        if (reservation.callerId !== callerId || reservation.appId !== appId) {
          return { kind: 'mismatch' };
        }
        const caller = await readCallerDoc(tx, callerPath(reservation.day, callerId));
        const globalCalls = await readCount(tx, globalPath(reservation.day), 'calls');
        const leaseId = newLeaseId();
        const leaseExpiresAtMs = now + limits.leaseTtlMs;
        const lease: SlotEntry = {
          kind: 'lease',
          id: leaseId,
          callerId,
          appId,
          day: reservation.day,
          expiresAtMs: leaseExpiresAtMs,
        };
        const rest = view.entries.filter((e) => !(e.kind === 'reservation' && e.id === ticketHash));
        tx.delete(path);
        writeSlots(tx, { entries: [...rest, lease], expired: view.expired });
        tx.set(callerPath(reservation.day, callerId), { ...caller, calls: caller.calls + 1 });
        tx.set(globalPath(reservation.day), { calls: globalCalls + 1 });
        return { kind: 'ok', leaseId, leaseExpiresAtMs, reservation };
      });
    },

    renewLease(leaseId, callerId, now) {
      return run(async (tx): Promise<RenewResult> => {
        const view = await readSlots(tx, now);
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

    releaseLease(leaseId, callerId, now) {
      return run(async (tx): Promise<void> => {
        const view = await readSlots(tx, now);
        const entries = view.entries.filter(
          (e) => !(e.kind === 'lease' && e.id === leaseId && e.callerId === callerId),
        );
        writeSlots(tx, { entries, expired: view.expired });
      });
    },
  };
}
