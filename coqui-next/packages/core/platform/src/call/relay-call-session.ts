// A call with Danny through our call server (page 25), as the `CallSession` the speaking feature
// takes. The order of a start: the microphone, the audio engine, the call ticket, the auth frame
// (within the relay's 5 seconds), `ready`. The phone never speaks to the ElevenLabs agent. Every
// error text here is fixed: nothing the server or the user's credentials said is put in one.
import {
  CallStartError,
  type CallBrief,
  type CallEvent,
  type CallSession,
  type CallToken,
  type Subscribable,
} from '@coqui/contracts';
import type { CallAudio } from '../audio/coordinator';
import { deferred, startTimeout, within, type Deferred, type StartTimer } from '../audio/timers';
import type { CallAudioEngine } from './call-audio-engine';
import {
  browserCallSocket,
  type AppCheckTokenProvider,
  type CallCredentialProvider,
  type CallSocketLike,
  type OpenCallSocket,
} from './call-ports';
import {
  CANNOT_CONNECT,
  fixedStartError,
  HARD_STOP_EXTRA_SECONDS,
  KNOWN_ENDS,
  newRun,
  settleSafely,
  STOPPED,
  wordList,
  type Run,
} from './call-run';
import type { CancellableCallTokenSource } from './call-token-client';
import { createOutageWatch, micIsReady, waitForMic } from './call-health';
import { checkedTokenUrl, checkSignedUrl } from './call-url';
import { encodeAudio, encodeAuth, encodeEnd, encodeUserText, parseServerMessage } from './call-wire';

export interface RelayCallSessionOptions {
  tokenSource: CancellableCallTokenSource;
  /** The same address as the token source's (`COQUI_CALL_TOKEN_URL`): the socket must be on it. */
  tokenUrl: string;
  credentials: CallCredentialProvider;
  appCheck: AppCheckTokenProvider;
  audio: CallAudio;
  engine: CallAudioEngine;
  openSocket?: OpenCallSocket;
  startTimer?: StartTimer;
  /** How long the socket may take to say `ready`. Default 8000. */
  readyTimeoutMs?: number;
  /** The longest `end()` and a failed start wait for the audio to be freed. Default 1000. */
  teardownMs?: number;
  /** How long the start waits for a microphone that is not muted. Default 3000. */
  micReadyTimeoutMs?: number;
  nowMs?: () => number;
}

/** A microphone that stays muted, or an audio context that stays stopped, this long (from the
 * start of the outage, after the auth frame) ends a call. */
const STALL_MS = 3000;
/** The longest the fresh credential and App Check token may take after the ticket. */
const AUTH_WAIT_MS = 10_000;

export function createRelayCallSession(options: RelayCallSessionOptions): CallSession {
  return new RelayCallSession(options);
}

class RelayCallSession implements CallSession {
  readonly available = true;
  private readonly listeners = new Set<(event: CallEvent) => void>();
  readonly events: Subscribable<CallEvent> = {
    subscribe: (listener) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };
  private current: Run | null = null;
  private readonly startTimer: StartTimer;
  private readonly openSocket: OpenCallSocket;
  private readonly readyTimeoutMs: number;
  private readonly teardownMs: number;
  private readonly micReadyTimeoutMs: number;
  private readonly nowMs: () => number;

  constructor(private readonly options: RelayCallSessionOptions) {
    // a token address that is not ours is a build mistake: nothing is ever sent to it
    checkedTokenUrl(options.tokenUrl);
    this.startTimer = options.startTimer ?? startTimeout;
    this.openSocket = options.openSocket ?? browserCallSocket;
    this.readyTimeoutMs = options.readyTimeoutMs ?? 8000;
    this.teardownMs = options.teardownMs ?? 1000;
    this.micReadyTimeoutMs = options.micReadyTimeoutMs ?? 3000;
    this.nowMs = options.nowMs ?? Date.now;
  }

  async start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void> {
    // The new run is the session's before anything is announced or waited for: a listener of the
    // old call's `ended`, or a hang-up during its stop, ends the new run.
    const previous = this.current;
    const run = newRun();
    this.current = run;
    let previousDone: Promise<void> | null = null;
    if (previous !== null) {
      previous.userEnded = true;
      previousDone = this.finish(previous, 'user', true);
    }
    try {
      if (previousDone !== null) await this.step(run, previousDone);
      this.guard(run);
      await this.connect(run, brief, variables);
    } catch (error) {
      await this.finish(run, 'error', false);
      if (run.userEnded) return;
      if (run.failure !== null) throw run.failure;
      if (error === STOPPED) return;
      throw error instanceof CallStartError
        ? error
        : new CallStartError('failed', 'The call could not start.');
    }
  }

  send(text: string): void {
    const run = this.current;
    if (run === null || !run.live || run.over) return;
    const frame = encodeUserText(text);
    if (frame !== null) this.trySend(run, frame);
  }

  setVolume(volume: number): void {
    try {
      this.current?.engineRun?.setVolume(volume);
    } catch {
      // a level is not worth a failure
    }
  }

  inputVolume(): number {
    try {
      return this.current?.engineRun?.inputLevel() ?? 0;
    } catch {
      return 0;
    }
  }

  outputVolume(): number {
    try {
      return this.current?.engineRun?.outputLevel() ?? 0;
    } catch {
      return 0;
    }
  }

  async end(): Promise<void> {
    const run = this.current;
    if (run === null) return;
    run.userEnded = true;
    await this.finish(run, 'user', true);
  }

  // `final` is the run's last event: it is delivered to every listener, once, even though the run
  // is over by then. Anything else stops as soon as the run ends, also in the middle of a dispatch.
  private emit(run: Run, event: CallEvent, final = false): void {
    const ended = (): boolean => run.over || run.silenced || this.current !== run;
    // a run's own last event is delivered even when a replacement is current already
    if (run.silenced || (!final && this.current !== run)) return;
    for (const listener of [...this.listeners]) {
      if (!final && ended()) return;
      try {
        listener(event);
      } catch {
        // a listener's failure is not the call's
      }
    }
  }

  private trySend(run: Run, frame: string): boolean {
    try {
      run.socket?.send(frame);
      return true;
    } catch {
      return false;
    }
  }

  // Waits for `work`, but ends the wait when the run is over or has failed.
  private async step<T>(run: Run, work: Promise<T>): Promise<T> {
    this.guard(run);
    const value = await Promise.race([work, run.stopped.promise]);
    this.guard(run);
    return value as T;
  }

  // Starts one operation only while the run is this call's, and observes its promise so that a
  // rejection after a hang-up is never unhandled.
  private operate<T>(run: Run, start: () => Promise<T>): Promise<T> {
    this.guard(run);
    let work: Promise<T>;
    try {
      work = start();
    } catch (error) {
      work = Promise.reject(error instanceof Error ? error : new Error('failed'));
    }
    work.catch(() => undefined);
    return this.step(run, work);
  }

  private guard(run: Run): void {
    if (run.failure !== null) throw run.failure;
    if (run.over) throw STOPPED;
  }

  private fail(run: Run, failure: CallStartError): void {
    run.failure ??= failure;
    run.stopped.resolve(undefined);
  }

  private async connect(
    run: Run,
    brief: CallBrief,
    variables: Readonly<Record<string, string>>,
  ): Promise<void> {
    const { signal } = run.abort;
    // 1. the microphone
    const mic = await this.operate(run, () =>
      this.options.audio.start(signal).then((result) => {
        if (result.ok) {
          run.mic = result;
          if (run.over) void this.stopResources(run);
        }
        return result;
      }),
    );
    if (!mic.ok) {
      throw mic.error === 'not-allowed'
        ? new CallStartError('microphone', 'The microphone was refused.', 'NotAllowedError')
        : new CallStartError('failed', 'The microphone could not open.');
    }
    void mic.ended.then(() => {
      this.audioEnded(run);
    });
    // 2. the audio engine: it resolves only when the capture can take audio
    try {
      await this.operate(run, () =>
        this.options.engine
          .start(
            mic.stream,
            (pcm) => {
              if (run.live && !run.over) this.trySend(run, encodeAudio(pcm));
            },
            {
              signal,
              onFatal: () => {
                this.captureFailed(run);
              },
              onStateLost: () => {
                this.audioStateLost(run);
              },
              onStateChange: () => {
                run.watch?.evaluate();
              },
            },
          )
          .then((engineRun) => {
            run.engineRun = engineRun;
            if (run.over) void this.stopResources(run);
            return engineRun;
          }),
      );
    } catch (error) {
      if (error === STOPPED || error === run.failure) throw error;
      throw new CallStartError('library', 'The call audio did not load.');
    }
    // the learner's voice must be there: a lost track or a muted one means a silent call, and
    // the ticket would reserve a call for nothing
    const micReady =
      mic.stream.getAudioTracks().some((track) => track.readyState === 'live') &&
      (await this.operate(run, () =>
        waitForMic(mic.stream, this.micReadyTimeoutMs, this.startTimer, signal),
      ));
    if (!micReady) throw new CallStartError('failed', 'The microphone could not open.');
    // 3. the ticket
    let token: CallToken;
    try {
      token = await this.operate(run, () =>
        this.options.tokenSource.fetchToken(brief, {
          wordsOpen: wordList(variables['words_open']),
          wordsHeard: wordList(variables['words_heard']),
          signal,
        }),
      );
    } catch (error) {
      if (error === STOPPED || error === run.failure) throw error;
      this.guard(run);
      throw error instanceof CallStartError
        ? fixedStartError(error)
        : new CallStartError('failed', 'The call could not start.');
    }
    // only our own call server, whatever the token source said
    const signedUrl = checkSignedUrl(token.signedUrl, this.options.tokenUrl);
    if (signedUrl === null) throw new CallStartError('failed', CANNOT_CONNECT);
    // 4. who is calling and from which app, before the socket opens
    const budget = Math.max(
      0,
      Math.min(AUTH_WAIT_MS, (token.expiresAtMs ?? Infinity) - this.nowMs()),
    );
    const expired = deferred<'expired'>();
    const cancelBudget = this.startTimer(budget, () => {
      expired.resolve('expired');
    });
    let credential: string;
    let appCheck: string;
    try {
      const first = await this.operate(run, () =>
        Promise.race([this.credential(), expired.promise]),
      );
      if (first === 'expired') throw new CallStartError('failed', CANNOT_CONNECT);
      credential = first;
      const second = await this.operate(run, () =>
        Promise.race([this.appCheckToken(), expired.promise]),
      );
      if (second === 'expired') throw new CallStartError('failed', CANNOT_CONNECT);
      appCheck = second;
    } finally {
      cancelBudget();
    }
    // 5. the socket, only if the run is still this call's
    this.guard(run);
    const ready = deferred<undefined>();
    this.attach(run, signedUrl, encodeAuth(credential, appCheck), ready);
    // 6. ready
    await this.step(run, ready.promise);
  }

  private async credential(): Promise<string> {
    let credential: string | null;
    try {
      credential = await this.options.credentials.credential();
    } catch {
      credential = null;
    }
    if (typeof credential !== 'string' || credential === '') {
      throw new CallStartError('authRequired', 'Sign-in is needed for calls.');
    }
    return credential;
  }

  private async appCheckToken(): Promise<string> {
    let token: string | null;
    try {
      token = await this.options.appCheck.limitedUseToken();
    } catch {
      token = null;
    }
    if (typeof token !== 'string' || token === '') {
      throw new CallStartError('failed', 'The app check did not pass.');
    }
    return token;
  }

  private attach(run: Run, url: string, auth: string, ready: Deferred<undefined>): void {
    let socket: CallSocketLike;
    try {
      socket = this.openSocket(url);
    } catch {
      throw new CallStartError('failed', CANNOT_CONNECT);
    }
    run.socket = socket;
    if (run.over) {
      // ended while the socket was being made: nothing of it stays open
      run.socketClosed = true;
      try {
        socket.close(1000, 'done');
      } catch {
        // already closed
      }
      throw STOPPED;
    }
    const cannotConnect = (): void => {
      this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
    };
    run.cancelReady = this.startTimer(this.readyTimeoutMs, () => {
      if (!run.live && !run.over) cannotConnect();
    });
    socket.onOpen(() => {
      if (run.over || run.live) return;
      // nothing is authenticated for a call that has no voice or no audio context to carry it
      const stream = run.mic?.stream;
      if (stream === undefined || !micIsReady(stream) || run.engineRun?.isRunning() !== true) {
        cannotConnect();
        return;
      }
      // the very first frame
      if (!this.trySend(run, auth)) {
        cannotConnect();
        return;
      }
      run.authSent = true;
      this.watchHealth(run);
    });
    socket.onError(() => {
      if (!run.over && !run.live) cannotConnect();
    });
    socket.onClose((code) => {
      run.socketClosed = true;
      if (run.over) return;
      if (!run.live) {
        cannotConnect();
        return;
      }
      void this.finish(run, run.reason ?? (code === 1000 ? 'agent' : 'error'), false);
    });
    socket.onMessage((text) => {
      if (run.over) return;
      const message = parseServerMessage(text);
      if (message === null) return;
      if (!run.live) {
        if (message.type === 'ready') this.becomeLive(run, message.maxDurationSeconds, ready);
        else if (message.type === 'ended' || message.type === 'error') cannotConnect();
        return;
      }
      switch (message.type) {
        case 'agent_line':
          this.emit(run, { type: 'agentLine', text: message.text });
          break;
        case 'heard':
          this.emit(run, { type: 'heard', text: message.text });
          break;
        case 'mode':
          this.emit(run, { type: 'mode', mode: message.mode });
          break;
        case 'show_picture':
          this.emit(run, {
            type: 'tool',
            name: 'show_picture',
            args: { picture: message.picture },
          });
          break;
        case 'audio':
          try {
            run.engineRun?.play(message.pcm);
          } catch {
            // a chunk that cannot play is lost, the call goes on
          }
          break;
        case 'error':
          this.emit(run, { type: 'callError', message: 'The call had a problem.' });
          break;
        case 'ended': {
          // terminal: the call is over now, whenever the socket closes
          const reason = KNOWN_ENDS.includes(message.reason) ? message.reason : 'agent';
          run.reason = reason;
          void this.finish(run, reason, false);
          break;
        }
        default:
          break;
      }
    });
  }

  private becomeLive(run: Run, maxSeconds: number, ready: Deferred<undefined>): void {
    run.cancelReady();
    run.live = true;
    run.connected = true;
    // the timer and `ready` are set before anyone is told: a listener may hang up
    run.cancelHardStop = this.startTimer((maxSeconds + HARD_STOP_EXTRA_SECONDS) * 1000, () => {
      void this.finish(run, 'time_limit', true);
    });
    ready.resolve(undefined);
    this.emit(run, { type: 'connected' });
  }

  // Before the auth frame nothing is charged, so a lost audio context fails the start at once.
  // From the auth frame on the outage watch decides.
  private audioStateLost(run: Run): void {
    if (run.over || run.authSent) return;
    this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
  }

  // One watch from the auth frame on: a microphone that is muted, or an audio context that is
  // not running, for the whole deadline ends the start (before `ready`) or the call (after).
  private watchHealth(run: Run): void {
    const stream = run.mic?.stream;
    const engineRun = run.engineRun;
    if (stream === undefined || engineRun === null) return;
    run.watch = createOutageWatch({
      stream,
      contextRunning: () => engineRun.isRunning(),
      resume: () => {
        void settleSafely(() => engineRun.resume());
      },
      startTimer: this.startTimer,
      deadlineMs: STALL_MS,
      onExpired: () => {
        if (run.over) return;
        if (run.live) {
          void this.finish(run, 'interrupted', true);
          return;
        }
        this.trySend(run, encodeEnd());
        try {
          run.socket?.close(1000, 'done');
          run.socketClosed = true;
        } catch {
          // already closed
        }
        this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
      },
    });
  }

  // The coordinator ended the call's audio (taken over, an interruption, the background).
  private audioEnded(run: Run): void {
    if (run.over) return;
    if (run.live) void this.finish(run, 'interrupted', true);
    else this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
  }

  // The capture failed: without the learner's voice the call cannot go on.
  private captureFailed(run: Run): void {
    if (run.over) return;
    if (run.live) void this.finish(run, 'error', true);
    else this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
  }

  // Ends the run once: the end frame, the socket, the event, then the audio. Resolves within
  // `teardownMs` even when a stop hangs. The promise is published before anything is emitted.
  private finish(run: Run, reason: string, sendEnd: boolean): Promise<void> {
    if (run.finishing !== null) return run.finishing;
    const done = deferred<undefined>();
    run.finishing = done.promise.then(() => undefined);
    void this.close(run, reason, sendEnd).then(
      () => {
        done.resolve(undefined);
      },
      () => {
        done.resolve(undefined);
      },
    );
    return run.finishing;
  }

  private async close(run: Run, reason: string, sendEnd: boolean): Promise<void> {
    const wasLive = run.live;
    run.over = true;
    run.live = false;
    // pending resources are cancelled first: the mic request, the context, the ticket request
    run.abort.abort();
    run.cancelReady();
    run.cancelHardStop();
    run.watch?.cancel();
    run.stopped.resolve(undefined);
    const socket = run.socket;
    if (socket !== null && !run.socketClosed) {
      if (sendEnd && wasLive) this.trySend(run, encodeEnd());
      try {
        socket.close(1000, reason === 'user' ? 'user' : 'done');
      } catch {
        // already closed
      }
    }
    if (run.connected) this.emit(run, { type: 'ended', reason }, true);
    run.silenced = true;
    await this.stopResources(run);
    if (this.current === run) this.current = null;
  }

  private stopResources(run: Run): Promise<void> {
    run.engineStop ??= run.engineRun === null ? null : settleSafely(() => run.engineRun?.stop());
    run.micStop ??= run.mic === null ? null : settleSafely(() => run.mic?.stop());
    const parts = [run.engineStop, run.micStop].filter(
      (part): part is Promise<void> => part !== null,
    );
    return within(Promise.all(parts).then(() => undefined), this.teardownMs, undefined, this.startTimer);
  }
}
