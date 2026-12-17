import type { Clock, Entitlements, KeyValueStore } from '@coqui/contracts';
import type { CallSession } from './call-contracts.ts';

export const MINUTE_MS = 60_000;
export const GOODBYE_MS = 10_000;

function parseStoredMs(raw: string | null): number {
  if (raw === null) return 0;
  const trimmed = raw.trim();
  if (!/^-?\d+$/.test(trimmed)) return 0;
  const parsed = Number.parseInt(trimmed, 10);
  return Number.isFinite(parsed) ? Math.max(0, parsed) : 0;
}

/**
 * Local monthly call-minute meter (`call_minutes.dart`: `CallMinutes`).
 * Only connected milliseconds count; a null plan allowance is genuinely unset.
 */
export class CallMinutesMeter {
  readonly plan: Entitlements;
  readonly clock: Clock;
  readonly storage: KeyValueStore | null;

  readonly #used = new Map<string, number>();
  readonly #listeners = new Set<() => void>();
  #writes: Promise<void> = Promise.resolve();

  constructor(plan: Entitlements, clock: Clock, storage: KeyValueStore | null) {
    this.plan = plan;
    this.clock = clock;
    this.storage = storage;
  }

  static nextMonth(date: Date): Date {
    return new Date(date.getFullYear(), date.getMonth() + 1, 1);
  }

  get now(): Date {
    return new Date(this.clock.nowMs());
  }

  get untilRefillMs(): number {
    return CallMinutesMeter.nextMonth(this.now).getTime() - this.clock.nowMs();
  }

  get canStart(): boolean {
    return (this.remainingMs ?? MINUTE_MS) > GOODBYE_MS;
  }

  get remainingMs(): number | null {
    return this.remainingAt(this.clock.nowMs());
  }

  get displayMinutes(): number | null {
    const ms = this.remainingMs;
    return ms === null ? null : Math.ceil(ms / MINUTE_MS);
  }

  #key(date: Date): string {
    return `usedMs-${String(date.getFullYear())}-${String(date.getMonth() + 1)}`;
  }

  #spent(key: string): number {
    const existing = this.#used.get(key);
    if (existing !== undefined) return existing;
    const loaded = parseStoredMs(this.storage?.read(key) ?? null);
    this.#used.set(key, loaded);
    return loaded;
  }

  remainingAt(timeMs: number): number | null {
    const minutes = this.plan.callMinutes(this.plan.plan);
    if (minutes === null) return null;
    const key = this.#key(new Date(timeMs));
    return Math.max(0, minutes * MINUTE_MS - this.#spent(key));
  }

  /**
   * Charges `[fromMs, toMs)` once, splitting calls that span local midnight on the 1st.
   * Stops at the first exhausted allowance even after a suspended clock.
   */
  spend(fromMs: number, toMs: number): number {
    if (this.plan.callMinutes(this.plan.plan) === null) return toMs;
    let cursor = fromMs;
    while (cursor < toMs) {
      const date = new Date(cursor);
      const key = this.#key(date);
      const balance = this.remainingAt(cursor) ?? 0;
      const end = Math.min(toMs, CallMinutesMeter.nextMonth(date).getTime());
      const charge = Math.min(balance, end - cursor);
      if (charge <= 0) break;
      const used = this.#spent(key) + charge;
      this.#used.set(key, used);
      cursor += charge;
      if (this.storage !== null) {
        const store = this.storage;
        this.#writes = this.#writes
          .then(() => store.write(key, String(used)))
          .catch(() => undefined);
      }
      this.#notify();
      if (charge === balance && cursor < end) break;
    }
    return cursor;
  }

  flushWrites(): Promise<void> {
    return this.#writes;
  }

  subscribe(listener: () => void): () => void {
    this.#listeners.add(listener);
    return () => {
      this.#listeners.delete(listener);
    };
  }

  #notify(): void {
    for (const listener of [...this.#listeners]) {
      listener();
    }
  }
}

const metersBySession = new WeakMap<CallSession, CallMinutesMeter>();

/** Returns the shared `CallMinutesMeter` scoped to `session` (`CallMinutes.of`). */
export function getCallMinutesMeter(
  session: CallSession,
  entitlements: Entitlements,
  clock: Clock,
  storage: KeyValueStore | null,
): CallMinutesMeter {
  const existing = metersBySession.get(session);
  if (
    existing !== undefined &&
    existing.plan === entitlements &&
    existing.clock === clock &&
    existing.storage === storage
  ) {
    return existing;
  }
  const created = new CallMinutesMeter(entitlements, clock, storage);
  metersBySession.set(session, created);
  return created;
}
