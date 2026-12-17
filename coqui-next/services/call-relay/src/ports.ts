import type { StartedCall } from './call-types.ts';

export interface Clock {
  now(): number;
}

export type TimerHandle = number | object;

export interface Scheduler {
  setTimer(ms: number, fn: () => void): TimerHandle;
  clearTimer(handle: TimerHandle): void;
}

export interface RandomSource {
  fill(bytes: Uint8Array): void;
}

export type IdTokenResult = { readonly kind: 'ok'; readonly uid: string } | { readonly kind: 'invalid' };

export interface IdTokenVerifier {
  verifyIdToken(token: string, checkRevoked: true): Promise<IdTokenResult>;
}

export type AppCheckResult =
  | { readonly kind: 'ok'; readonly appId: string; readonly alreadyConsumed: boolean }
  | { readonly kind: 'invalid' };

export interface AppCheckVerifier {
  verifyToken(token: string, options: { readonly consume: true }): Promise<AppCheckResult>;
}

export interface TesterCodeRecord {
  readonly id: string;
  readonly active: boolean;
  readonly expiresAtMs: number;
}

export interface TesterCodeStore {
  lookup(codeHash: string): Promise<TesterCodeRecord | null>;
}

export interface Tx {
  get(path: string): Promise<unknown>;
  set(path: string, value: unknown): void;
  delete(path: string): void;
}

export interface Store {
  runTransaction<T>(fn: (tx: Tx) => Promise<T>): Promise<T>;
}

export interface LogEvent {
  readonly event: string;
  readonly path?: string;
  readonly code?: string;
  readonly callerId?: string;
  readonly status?: number;
  readonly closeReason?: string;
}

export interface Logger {
  event(e: LogEvent): void;
}

export interface CallSocket {
  send(text: string): void;
  close(code: number, reason: string): void;
  onMessage(fn: (text: string) => void): void;
  onClose(fn: () => void): void;
}

export interface CallControl {
  recordTurn(): void;
  end(reason: string): void;
  // Aborted on every teardown, before stop() is called. The pipeline must pass it to
  // every upstream request and stop all work when it aborts.
  readonly signal: AbortSignal;
  // Resolves true once the call is durably counted, false if the call ends first. It never
  // rejects. The pipeline must not do any upstream (speech-to-text or text-to-speech) work and
  // must not count turns until it resolves true; recordTurn() before then is ignored.
  readonly confirmed: Promise<boolean>;
}

export interface PipelineHandle {
  // May return a promise. The relay frees the call's slot early only after stop returns
  // normally (or its promise resolves within limits.stopConfirmMs); otherwise the lease
  // simply runs out.
  stop(reason: string): void | Promise<void>;
}

export interface CallPipeline {
  start(call: StartedCall, control: CallControl): PipelineHandle;
}

export interface RelayDeps {
  readonly clock: Clock;
  readonly scheduler: Scheduler;
  readonly random: RandomSource;
  readonly idTokens: IdTokenVerifier;
  readonly appCheck: AppCheckVerifier;
  readonly testerCodes: TesterCodeStore;
  readonly store: Store;
  readonly logger: Logger;
  readonly pipeline: CallPipeline;
}
