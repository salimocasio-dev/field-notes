import type {
  AppCheckResult,
  AppCheckVerifier,
  CallControl,
  CallPipeline,
  CallSocket,
  Clock,
  IdTokenResult,
  IdTokenVerifier,
  LogEvent,
  Logger,
  PipelineHandle,
  RandomSource,
  Scheduler,
  Store,
  TesterCodeRecord,
  TesterCodeStore,
  Tx,
} from '../src/ports.ts';
import type { StartedCall } from '../src/call-types.ts';

export const START_MS = Date.UTC(2026, 11, 17, 12, 0, 0);
export const SALT = 'tester-salt-for-tests-0001';
export const APP_IDS = { ios: 'app-ios', android: 'app-android', web: 'app-web' } as const;
export const WEB_ORIGIN = 'https://app.example.test';
export const IOS_ORIGIN = 'capacitor://localhost';
export const ANDROID_ORIGIN = 'https://localhost';

export function must<T>(value: T | null | undefined): T {
  if (value === null || value === undefined) throw new Error('expected a value');
  return value;
}

function tick(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// Only for the moment right before asserting that something did NOT happen.
export function settle(): Promise<void> {
  return tick(25);
}

export async function waitFor(
  predicate: () => boolean,
  label: string,
  timeoutMs = 2000,
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (!predicate()) {
    if (Date.now() >= deadline) throw new Error('waitFor timed out: ' + label);
    await tick(1);
  }
}

export class FakeClock implements Clock {
  t: number = START_MS;
  throwNext = false;
  now(): number {
    if (this.throwNext) {
      this.throwNext = false;
      throw new Error('clock failure');
    }
    return this.t;
  }
}

interface TimerEntry {
  readonly id: number;
  readonly at: number;
  readonly fn: () => void;
}

export class FakeScheduler implements Scheduler {
  timers: TimerEntry[] = [];
  stores: MemoryStore[] = [];
  nextId = 1;
  readonly clock: FakeClock;
  constructor(clock: FakeClock) {
    this.clock = clock;
  }
  throwOnSet = false;
  setTimer(ms: number, fn: () => void): number {
    if (this.throwOnSet) throw new Error('timer failure');
    const id = this.nextId++;
    this.timers.push({ id, at: this.clock.t + ms, fn });
    return id;
  }
  clearTimer(handle: unknown): void {
    this.timers = this.timers.filter((t) => t.id !== handle);
  }
  async advance(ms: number): Promise<void> {
    const target = this.clock.t + ms;
    for (;;) {
      const due = [...this.timers]
        .filter((t) => t.at <= target)
        .sort((a, b) => a.at - b.at || a.id - b.id)[0];
      if (due === undefined) break;
      this.timers = this.timers.filter((t) => t.id !== due.id);
      this.clock.t = Math.max(this.clock.t, due.at);
      due.fn();
      await this.quiesce();
    }
    this.clock.t = target;
    await this.quiesce();
  }
  watch(store: MemoryStore): void {
    this.stores.push(store);
  }
  async quiesce(): Promise<void> {
    const deadline = Date.now() + 2000;
    let quiet = 0;
    while (quiet < 3 && Date.now() < deadline) {
      await tick(1);
      const busy = this.stores.some((s) => s.core.inFlight > 0 && s.gate === undefined);
      const due = this.timers.some((t) => t.at <= this.clock.t);
      quiet = busy || due ? 0 : quiet + 1;
    }
  }
}

interface StoreCore {
  data: Map<string, unknown>;
  chain: Promise<unknown>;
  inFlight: number;
  onRead: (() => void) | undefined;
  onCommit: ((paths: string[]) => void) | undefined;
}

export class MemoryStore implements Store {
  offline = false;
  gate: Promise<void> | undefined;
  transactions = 0;
  readonly core: StoreCore;
  constructor(core?: StoreCore) {
    this.core = core ?? { data: new Map(), chain: Promise.resolve(), inFlight: 0, onRead: undefined, onCommit: undefined };
  }
  isOffline(): boolean {
    return this.offline;
  }
  fork(): MemoryStore {
    return new MemoryStore(this.core);
  }
  peek(path: string): unknown {
    const value = this.core.data.get(path);
    return value === undefined ? undefined : structuredClone(value);
  }
  runTransaction<T>(fn: (tx: Tx) => Promise<T>): Promise<T> {
    const run = async (): Promise<T> => {
      if (this.offline) throw new Error('store offline');
      this.transactions += 1;
      const writes = new Map<string, { readonly value?: unknown }>();
      const tx: Tx = {
        get: (path) => {
          this.core.onRead?.();
          const value = this.core.data.get(path);
          return Promise.resolve(value === undefined ? undefined : structuredClone(value));
        },
        set: (path, value) => {
          writes.set(path, { value: structuredClone(value) });
        },
        delete: (path) => {
          writes.set(path, {});
        },
      };
      const result = await fn(tx);
      this.core.onCommit?.([...writes.keys()]);
      if (this.isOffline()) throw new Error('store offline');
      for (const [path, write] of writes) {
        if ('value' in write) this.core.data.set(path, write.value);
        else this.core.data.delete(path);
      }
      return result;
    };
    this.core.inFlight += 1;
    // The gate holds only this handle's transaction; other handles keep using the store.
    const enter = async (): Promise<T> => {
      if (this.gate !== undefined) await this.gate;
      const queued = this.core.chain.then(run, run);
      this.core.chain = queued.catch(() => undefined);
      return queued;
    };
    const next = enter();
    const done = (): void => {
      this.core.inFlight -= 1;
    };
    next.then(done, done);
    return next;
  }
}

export class FakeIdTokens implements IdTokenVerifier {
  tokens = new Map<string, string>();
  revoked = new Set<string>();
  throwing = false;
  verifyIdToken(token: string): Promise<IdTokenResult> {
    if (this.throwing) return Promise.reject(new Error('provider down'));
    const uid = this.tokens.get(token);
    if (uid === undefined || this.revoked.has(token)) return Promise.resolve({ kind: 'invalid' });
    return Promise.resolve({ kind: 'ok', uid });
  }
}

export class FakeAppCheck implements AppCheckVerifier {
  tokens = new Map<string, string>();
  consumed = new Set<string>();
  throwing = false;
  counter = 0;
  mint(appId: string): string {
    this.counter += 1;
    const token = `appcheck-${String(this.counter)}`;
    this.tokens.set(token, appId);
    return token;
  }
  verifyToken(token: string): Promise<AppCheckResult> {
    if (this.throwing) return Promise.reject(new Error('provider down'));
    const appId = this.tokens.get(token);
    if (appId === undefined) return Promise.resolve({ kind: 'invalid' });
    const alreadyConsumed = this.consumed.has(token);
    this.consumed.add(token);
    return Promise.resolve({ kind: 'ok', appId, alreadyConsumed });
  }
}

export class FakeTesterStore implements TesterCodeStore {
  records = new Map<string, TesterCodeRecord>();
  throwing = false;
  lookup(codeHash: string): Promise<TesterCodeRecord | null> {
    if (this.throwing) return Promise.reject(new Error('provider down'));
    return Promise.resolve(this.records.get(codeHash) ?? null);
  }
}

export class MarkedRandom implements RandomSource {
  counter = 0;
  readonly prefix: Uint8Array;
  readonly seed: number;
  constructor(markerBase64Url = '', seed = 0) {
    this.seed = seed;
    this.prefix = new Uint8Array(Buffer.from(markerBase64Url, 'base64url'));
  }
  fill(bytes: Uint8Array): void {
    this.counter += 1;
    for (let i = 0; i < bytes.length; i += 1) {
      const pseudo = i === 0 ? this.seed : i === 1 ? this.counter : (this.counter * 31 + i * 7) % 256;
      bytes[i] = this.prefix[i] ?? pseudo;
    }
  }
}

export class CapturingLogger implements Logger {
  lines: string[] = [];
  throwOn: string | null = null;
  event(e: LogEvent): void {
    if (this.throwOn !== null && e.event === this.throwOn) throw new Error('logger failure');
    this.lines.push(JSON.stringify(e));
  }
}

export class FakeSocket implements CallSocket {
  sent: string[] = [];
  closeInfo: { code: number; reason: string } | null = null;
  throwOnClose = false;
  throwOnSend = false;
  messageHandler: ((text: string) => void) | null = null;
  closeHandler: (() => void) | null = null;
  readonly events: string[];
  constructor(events: string[] = []) {
    this.events = events;
  }
  send(text: string): void {
    if (this.throwOnSend) throw new Error('send failed');
    this.sent.push(text);
  }
  close(code: number, reason: string): void {
    this.events.push('socket-close');
    this.closeInfo = { code, reason };
    if (this.throwOnClose) throw new Error('close failed');
  }
  onMessage(fn: (text: string) => void): void {
    this.messageHandler = fn;
  }
  onClose(fn: () => void): void {
    this.closeHandler = fn;
  }
  closeReason(): string | null {
    return this.closeInfo === null ? null : this.closeInfo.reason;
  }
  deliver(text: string): void {
    this.messageHandler?.(text);
  }
  clientClose(): void {
    this.closeHandler?.();
  }
}

export class FakePipeline implements CallPipeline {
  started: StartedCall[] = [];
  throwOnStart = false;
  throwOnStop = false;
  endDuringStart: string | null = null;
  onStart: (() => void) | undefined;
  stopResult: (() => Promise<void>) | undefined;
  stops: string[] = [];
  abortedAtStop: boolean[] = [];
  controls: CallControl[] = [];
  events: string[] = [];
  start(call: StartedCall, control: CallControl): PipelineHandle {
    this.started.push(call);
    this.controls.push(control);
    this.onStart?.();
    if (this.throwOnStart) throw new Error('pipeline failed to start');
    if (this.endDuringStart !== null) control.end(this.endDuringStart);
    return {
      stop: (reason) => {
        this.events.push('pipeline-stop');
        this.stops.push(reason);
        this.abortedAtStop.push(control.signal.aborted);
        if (this.throwOnStop) throw new Error('stop failed');
        return this.stopResult?.();
      },
    };
  }
}


export function slotCount(store: MemoryStore): number {
  const doc = store.peek('slots') as { entries: unknown[] } | undefined;
  return doc === undefined ? 0 : doc.entries.length;
}

export function socketActive(socket: FakeSocket): boolean {
  return socket.closeInfo !== null || socket.sent.length > 0;
}
