import type { CallBrief, Subscribable } from '@coqui/contracts';

/** What happens in a call with the conversation partner (`call.dart`: `CallEvent`). */
export type CallEvent =
  | { readonly type: 'connected' }
  | { readonly type: 'agentLine'; readonly text: string }
  | { readonly type: 'heard'; readonly text: string }
  | { readonly type: 'mode'; readonly mode: string }
  | { readonly type: 'tool'; readonly name: string; readonly args: Readonly<Record<string, unknown>> }
  | { readonly type: 'callError'; readonly message: string }
  | { readonly type: 'ended'; readonly reason: string };

/** Why a call could not start (`call.dart`: `CallStartFailure`). */
export const CALL_START_FAILURES = [
  'microphone',
  'library',
  'failed',
  'unavailable',
  'dailyLimit',
  'authRequired',
  'serviceBusy',
] as const;

export type CallStartFailure = (typeof CALL_START_FAILURES)[number];

const DEFAULT_ERROR_NAMES: Readonly<Record<CallStartFailure, string>> = {
  microphone: 'NotAllowedError',
  library: 'LibraryError',
  failed: 'Error',
  unavailable: 'NotAvailable',
  dailyLimit: 'DailyLimitError',
  authRequired: 'AuthRequiredError',
  serviceBusy: 'ServiceBusyError',
};

/** Thrown by `CallSession.start` when the call cannot start (`call.dart`: `CallStartError`). */
export class CallStartError extends Error {
  readonly kind: CallStartFailure;
  override readonly name: string;

  constructor(kind: CallStartFailure, message: string, name?: string) {
    super(message);
    this.kind = kind;
    this.name = name !== undefined && name.trim() !== '' ? name : DEFAULT_ERROR_NAMES[kind];
  }

  override toString(): string {
    return `${this.name}: ${this.message}`;
  }
}

/** A short-lived call credential minted by the call-token server (`call.dart`: `CallToken`). */
export interface CallToken {
  readonly signedUrl: string | null;
  readonly conversationToken: string | null;
  readonly connectionType: string;
  readonly expiresAtMs: number | null;
  readonly maxDurationSeconds: number | null;
  readonly dailyLimit: number | null;
  readonly remainingToday: number | null;
}

export interface CallTokenMetaOptions {
  readonly connectionType?: string;
  readonly expiresAtMs?: number | null;
  readonly expiresAt?: Date | number | null;
  readonly maxDurationSeconds?: number | null;
  readonly dailyLimit?: number | null;
  readonly remainingToday?: number | null;
}

function resolveExpiresAtMs(options?: CallTokenMetaOptions): number | null {
  if (options?.expiresAtMs !== undefined) return options.expiresAtMs;
  if (options?.expiresAt instanceof Date) return options.expiresAt.getTime();
  if (typeof options?.expiresAt === 'number') return options.expiresAt;
  return null;
}

function validateNonEmpty(value: string, label: string): string {
  if (value.trim() === '') {
    throw new TypeError(`${label}: Must not be empty.`);
  }
  return value;
}

/** Creates a token backed by a signed WebSocket URL (`CallToken.signedUrl`). */
export function makeSignedUrlCallToken(
  signedUrl: string,
  options?: CallTokenMetaOptions,
): CallToken {
  const url = validateNonEmpty(signedUrl, 'signedUrl');
  const connectionType = validateNonEmpty(options?.connectionType ?? 'websocket', 'connectionType');
  if (connectionType !== 'websocket') {
    throw new TypeError('connectionType: signedUrl requires connectionType "websocket".');
  }
  return Object.freeze({
    signedUrl: url,
    conversationToken: null,
    connectionType,
    expiresAtMs: resolveExpiresAtMs(options),
    maxDurationSeconds: options?.maxDurationSeconds ?? null,
    dailyLimit: options?.dailyLimit ?? null,
    remainingToday: options?.remainingToday ?? null,
  });
}

/** Creates a token backed by a WebRTC conversation token (`CallToken.conversationToken`). */
export function makeConversationCallToken(
  conversationToken: string,
  options?: CallTokenMetaOptions,
): CallToken {
  const token = validateNonEmpty(conversationToken, 'conversationToken');
  const connectionType = validateNonEmpty(options?.connectionType ?? 'webrtc', 'connectionType');
  return Object.freeze({
    signedUrl: null,
    conversationToken: token,
    connectionType,
    expiresAtMs: resolveExpiresAtMs(options),
    maxDurationSeconds: options?.maxDurationSeconds ?? null,
    dailyLimit: options?.dailyLimit ?? null,
    remainingToday: options?.remainingToday ?? null,
  });
}

export interface CallTokenRequestOptions {
  readonly wordsOpen?: readonly string[];
  readonly wordsHeard?: readonly string[];
}

/** Fetches a short-lived `CallToken` for a call from the token server (`call.dart`: `CallTokenSource`). */
export interface CallTokenSource {
  fetchToken(brief: CallBrief, options?: CallTokenRequestOptions): Promise<CallToken>;
}

/** Live conversation session (`call.dart`: `CallSession`). */
export interface CallSession {
  readonly available: boolean;
  start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void>;
  readonly events: Subscribable<CallEvent>;
  send(text: string): void;
  setVolume(volume: number): void;
  inputVolume(): number;
  outputVolume(): number;
  end(): Promise<void>;
}

/** Safe no-op session when calls are off on this build (for example, mobile pre-M34). */
export const UNAVAILABLE_CALL_SESSION: CallSession = Object.freeze({
  available: false,
  start: () => Promise.reject(new CallStartError('unavailable', 'Calls are off on this build.')),
  events: Object.freeze({ subscribe: () => () => undefined }),
  send: () => undefined,
  setVolume: () => undefined,
  inputVolume: () => 0,
  outputVolume: () => 0,
  end: () => Promise.resolve(),
});
