// call.dart: the call with Danny. `DateTime` is epoch milliseconds, `Stream` is `Subscribable`.
// Dart's `ArgumentError` is a `TypeError` here.
import { hasMethods } from './capability';
import type { CallBrief } from './course';
import type { Subscribable } from './subscribable';

// call.dart: CallEvent (Connected, AgentLine, Heard, Mode, Tool, CallError, Ended)
/**
 * What happens in a call with Danny (llamada.js: the session's handlers). Not in Dart: the
 * turn fields are set by Coquí's own call relay (`turnId` 0 is the opening line; `revision`
 * counts replacements of one turn's reply; `final` marks final recognition, the only speech
 * that may earn credit) and are absent on the legacy agent path.
 */
export type CallEvent =
  /** onConnect. */
  | { readonly type: 'connected' }
  /** onMessage from the agent: one of Danny's lines. */
  | { readonly type: 'agentLine'; readonly text: string; readonly turnId?: number; readonly revision?: number }
  /** onMessage from the user: what was heard of the learner. */
  | { readonly type: 'heard'; readonly text: string; readonly turnId?: number; readonly final?: boolean }
  /** onModeChange; the mode stays the string the session gives ('speaking' or 'listening'). */
  | { readonly type: 'mode'; readonly mode: string }
  /** A client tool the agent called, with its arguments (show_picture, {picture}). */
  | {
      readonly type: 'tool';
      readonly name: string;
      readonly args: Readonly<Record<string, unknown>>;
      readonly turnId?: number;
      readonly revision?: number;
    }
  /** onError. */
  | { readonly type: 'callError'; readonly message: string }
  /** onDisconnect, with its reason ('user', 'agent', ...). */
  | { readonly type: 'ended'; readonly reason: string };

// call.dart: CallStartFailure
export const CALL_START_FAILURES = [
  /** The microphone was refused. */
  'microphone',
  /** The voice library did not load. */
  'library',
  /** startSession failed in any other way. */
  'failed',
  /** No calls here: a phone build, or a build with calls off. */
  'unavailable',
  /** The call-token server refused: the caller's daily call cap is reached (429). */
  'dailyLimit',
  /** The call-token server refused the caller's credential (401). */
  'authRequired',
  /** The call-token server's global daily circuit breaker is reached (503). */
  'serviceBusy',
] as const;
/** Why a call could not start. */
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

// call.dart: CallStartError
/**
 * What `CallSession.start` throws when the call cannot start. Its text is
 * `<name>: <message>`: `name` is the client's own error name where there is one, else
 * one for the kind.
 */
export class CallStartError extends Error {
  readonly kind: CallStartFailure;
  override name: string;

  constructor(kind: CallStartFailure, message: string, name?: string) {
    super(message);
    this.kind = kind;
    this.name = name ?? DEFAULT_ERROR_NAMES[kind];
  }

  override toString(): string {
    return `${this.name}: ${this.message}`;
  }
}

// call.dart: CallToken
/**
 * A short-lived call credential minted by the call-token server. Holds either
 * `signedUrl` (WebSocket) or `conversationToken` (WebRTC by default), never both and
 * never neither; the makers below throw `TypeError` otherwise.
 */
export interface CallToken {
  /** Short-lived signed WebSocket URL (`wss://...`). */
  readonly signedUrl: string | null;
  /** Short-lived conversation token (WebRTC). */
  readonly conversationToken: string | null;
  /** The transport passed to `startSession`: `'websocket'` or `'webrtc'`. */
  readonly connectionType: string;
  /** When the minted token expires (epoch milliseconds), if the server supplied it. */
  readonly expiresAtMs: number | null;
  /** Server-enforced hard duration cap for this call, in seconds. */
  readonly maxDurationSeconds: number | null;
  /** The caller's daily call cap, if reported by the server. */
  readonly dailyLimit: number | null;
  /** Remaining calls for the caller today, if reported by the server. */
  readonly remainingToday: number | null;
}

export interface CallTokenOptions {
  readonly connectionType?: string | undefined;
  readonly expiresAtMs?: number | null | undefined;
  readonly maxDurationSeconds?: number | null | undefined;
  readonly dailyLimit?: number | null | undefined;
  readonly remainingToday?: number | null | undefined;
}

function nonEmpty(value: string, label: string): void {
  if (value.trim() === '') throw new TypeError(`${label}: Must not be empty.`);
}

function makeToken(
  signedUrl: string | null,
  conversationToken: string | null,
  connectionType: string,
  options: CallTokenOptions | undefined,
): CallToken {
  return Object.freeze({
    signedUrl,
    conversationToken,
    connectionType,
    expiresAtMs: options?.expiresAtMs ?? null,
    maxDurationSeconds: options?.maxDurationSeconds ?? null,
    dailyLimit: options?.dailyLimit ?? null,
    remainingToday: options?.remainingToday ?? null,
  });
}

// call.dart: CallToken.signedUrl
/** A token backed by a signed WebSocket URL. Throws `TypeError` on an empty value or a connection type other than "websocket". */
export function makeSignedUrlCallToken(signedUrl: string, options?: CallTokenOptions): CallToken {
  nonEmpty(signedUrl, 'signedUrl');
  const connectionType = options?.connectionType ?? 'websocket';
  nonEmpty(connectionType, 'connectionType');
  if (connectionType !== 'websocket') {
    throw new TypeError('connectionType: signedUrl requires connectionType "websocket".');
  }
  return makeToken(signedUrl, null, connectionType, options);
}

// call.dart: CallToken.conversationToken
/** A token backed by a WebRTC conversation token. Throws `TypeError` on an empty value. */
export function makeConversationCallToken(
  conversationToken: string,
  options?: CallTokenOptions,
): CallToken {
  nonEmpty(conversationToken, 'conversationToken');
  const connectionType = options?.connectionType ?? 'webrtc';
  nonEmpty(connectionType, 'connectionType');
  return makeToken(null, conversationToken, connectionType, options);
}

/** The named arguments of `CallTokenSource.fetchToken`; both default to empty. */
export interface CallTokenRequestOptions {
  readonly wordsOpen?: readonly string[] | undefined;
  readonly wordsHeard?: readonly string[] | undefined;
}

// call.dart: CallTokenSource
/**
 * Fetches a short-lived `CallToken` for a call from the token server. A refusal rejects
 * with a `CallStartError` (`dailyLimit`, `authRequired` or `serviceBusy` for the
 * server's own refusals); it never resolves with a token it did not get.
 */
export interface CallTokenSource {
  fetchToken(brief: CallBrief, options?: CallTokenRequestOptions): Promise<CallToken>;
}

// Not in Dart: the picture tools a call relay sends as `tool` events.
export const CALL_SHOW_PICTURE_TOOL = 'show_picture';
export const CALL_CLEAR_PICTURE_TOOL = 'clear_picture';

// Not in Dart: typed learner controls; typed text never earns speaking credit.
export const CALL_CONTROLS = ['help', 'finish'] as const;
export type CallControl = (typeof CALL_CONTROLS)[number];

// call.dart: CallSession
/** The call with Danny (llamada.js: startSession and the conversation it returns). */
export interface CallSession {
  /** False in a phone build until there is a token server. */
  readonly available: boolean;
  /**
   * Starts the session. Rejects with `CallStartError`, and nothing else, when the call
   * cannot start.
   */
  start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void>;
  readonly events: Subscribable<CallEvent>;
  send(text: string): void;
  setVolume(volume: number): void;
  /** The learner's level now, 0 to 1. */
  inputVolume(): number;
  /** Danny's level now, 0 to 1. */
  outputVolume(): number;
  end(): Promise<void>;
}

/** A session that takes typed controls (Help, finish the call) instead of free text. */
export interface CallControlSession {
  sendControl(control: CallControl): void;
}

export function supportsCallControls(session: CallSession): session is CallSession & CallControlSession {
  return hasMethods(session, 'sendControl');
}

/** Not in Dart: a session for a build with calls off, so a caller needs no null check. */
export const UNAVAILABLE_CALL_SESSION: CallSession & CallControlSession = Object.freeze({
  available: false,
  start: () => Promise.reject(new CallStartError('unavailable', 'Calls are off on this build.')),
  events: Object.freeze({ subscribe: () => () => undefined }),
  send: () => undefined,
  sendControl: () => undefined,
  setVolume: () => undefined,
  inputVolume: () => 0,
  outputVolume: () => 0,
  end: () => Promise.resolve(),
});
