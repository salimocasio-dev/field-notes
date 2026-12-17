// One call's state, as the relay session keeps it. The session is the only user.
import { CallStartError } from '@coqui/contracts';
import type { CallAudioResult } from '../audio/coordinator';
import { deferred, type Deferred } from '../audio/timers';
import type { CallAudioRun } from './call-audio-engine';
import { CALL_START_MESSAGES } from './call-token-client';
import type { OutageWatch } from './call-health';
import type { CallSocketLike } from './call-ports';

export type MicResult = Extract<CallAudioResult, { ok: true }>;

export const KNOWN_ENDS = ['completed', 'learner_left', 'time_limit', 'turn_limit', 'day_changed'];
/** The relay's own deadline after `ready` is the call's length plus its lease slack. */
export const HARD_STOP_EXTRA_SECONDS = 15 + 5;
export const CANNOT_CONNECT = 'The call could not connect.';
/** Thrown inside a start whose run was ended on purpose; never reaches the caller. */
export const STOPPED = new Error('stopped');

export interface Run {
  /** Aborted first thing when the run ends: it cancels what is still pending. */
  readonly abort: AbortController;
  readonly stopped: Deferred<undefined>;
  mic: MicResult | null;
  engineRun: CallAudioRun | null;
  micStop: Promise<void> | null;
  engineStop: Promise<void> | null;
  socket: CallSocketLike | null;
  socketClosed: boolean;
  live: boolean;
  connected: boolean;
  over: boolean;
  /** Ended by `end()` or by a later `start()`. */
  userEnded: boolean;
  silenced: boolean;
  failure: CallStartError | null;
  reason: string | null;
  cancelReady: () => void;
  cancelHardStop: () => void;
  /** The auth frame was sent: from here on the outage watch decides, not the start's checks. */
  authSent: boolean;
  /** The call-health watch: the listeners and the timer of one outage. */
  watch: OutageWatch | null;
  finishing: Promise<void> | null;
}

const ignore = (): void => undefined;

export function newRun(): Run {
  return {
    abort: new AbortController(),
    stopped: deferred<undefined>(),
    mic: null,
    engineRun: null,
    micStop: null,
    engineStop: null,
    socket: null,
    socketClosed: false,
    live: false,
    connected: false,
    over: false,
    userEnded: false,
    silenced: false,
    failure: null,
    reason: null,
    cancelReady: ignore,
    cancelHardStop: ignore,
    authSent: false,
    watch: null,
    finishing: null,
  };
}

export const settleSafely = (work: () => unknown): Promise<void> => {
  try {
    return Promise.resolve(work()).then(
      () => undefined,
      () => undefined,
    );
  } catch {
    return Promise.resolve();
  }
};

export function wordList(raw: string | undefined): string[] {
  return (raw ?? '')
    .split(',')
    .map((word) => word.trim())
    .filter((word) => word !== '');
}

const FIXED_MESSAGES: Record<CallStartError['kind'], string> = {
  microphone: 'The microphone was refused.',
  library: 'The call audio did not load.',
  failed: CALL_START_MESSAGES.failed,
  unavailable: 'Calls are off on this build.',
  dailyLimit: CALL_START_MESSAGES.dailyLimit,
  authRequired: CALL_START_MESSAGES.authRequired,
  serviceBusy: CALL_START_MESSAGES.serviceBusy,
};

/** The same kind with its fixed text: what a token source said is never passed on. */
export function fixedStartError(error: CallStartError): CallStartError {
  const message = (FIXED_MESSAGES as Partial<Record<string, string>>)[error.kind];
  return new CallStartError(error.kind, message ?? CALL_START_MESSAGES.failed);
}
