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
  type CallTokenSource,
  type Subscribable,
} from '@coqui/contracts';
import { deferred, startTimeout, within, type Deferred, type StartTimer } from '../audio/timers';
import type { CallAudio, CallAudioResult } from '../audio/coordinator';
import type { CallAudioEngine, CallAudioRun } from './call-audio-engine';
import {
  browserCallSocket,
  type AppCheckTokenProvider,
  type CallCredentialProvider,
  type CallSocketLike,
  type OpenCallSocket,
} from './call-ports';
import { encodeAudio, encodeAuth, encodeEnd, encodeUserText, parseServerMessage } from './call-wire';

export interface RelayCallSessionOptions {
  tokenSource: CallTokenSource;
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
}

type MicResult = Extract<CallAudioResult, { ok: true }>;

const KNOWN_ENDS = ['completed', 'learner_left', 'time_limit', 'turn_limit', 'day_changed'];
/** The relay's own deadline after `ready` is the call's length plus its lease slack. */
const HARD_STOP_EXTRA_SECONDS = 15 + 5;

const CANNOT_CONNECT = 'The call could not connect.';
const STOPPED = new Error('stopped');

interface Run {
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
  userEnded: boolean;
  silenced: boolean;
  failure: CallStartError | null;
  reason: string | null;
  cancelReady: () => void;
  cancelHardStop: () => void;
  finishing: Promise<void> | null;
}

const settleSafely = (work: () => unknown): Promise<void> => {
  try {
    return Promise.resolve(work()).then(
      () => undefined,
      () => undefined,
    );
  } catch {
    return Promise.resolve();
  }
};

const ignore = (): void => undefined;

function wordList(raw: string | undefined): string[] {
  return (raw ?? '')
    .split(',')
    .map((word) => word.trim())
    .filter((word) => word !== '');
}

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

  constructor(private readonly options: RelayCallSessionOptions) {
    this.startTimer = options.startTimer ?? startTimeout;
    this.openSocket = options.openSocket ?? browserCallSocket;
    this.readyTimeoutMs = options.readyTimeoutMs ?? 8000;
    this.teardownMs = options.teardownMs ?? 1000;
  }

  async start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void> {
    if (this.current !== null) await this.end();
    const run = this.newRun();
    this.current = run;
    try {
      await this.connect(run, brief, variables);
    } catch (error) {
      const failure = run.failure ?? (error instanceof CallStartError ? error : null);
      await this.finish(run, 'error', false);
      if (run.userEnded || failure === null) return;
      throw failure;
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

  private newRun(): Run {
    return {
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
      finishing: null,
    };
  }

  private emit(run: Run, event: CallEvent): void {
    if (run.silenced || this.current !== run) return;
    for (const listener of [...this.listeners]) {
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
    // 1. the microphone
    const micStart = this.options.audio.start().then((result) => {
      if (result.ok) {
        run.mic = result;
        if (run.over) void this.stopResources(run);
      }
      return result;
    });
    const mic = await this.step(run, micStart);
    if (!mic.ok) {
      throw mic.error === 'not-allowed'
        ? new CallStartError('microphone', 'The microphone was refused.', 'NotAllowedError')
        : new CallStartError('failed', 'The microphone could not open.');
    }
    void mic.ended.then(() => {
      this.audioEnded(run);
    });
    // 2. the audio engine
    const engineStart = this.options.engine
      .start(mic.stream, (pcm) => {
        if (run.live && !run.over) this.trySend(run, encodeAudio(pcm));
      })
      .then((engineRun) => {
        run.engineRun = engineRun;
        if (run.over) void this.stopResources(run);
        return engineRun;
      });
    try {
      await this.step(run, engineStart);
    } catch (error) {
      if (error === STOPPED || error === run.failure) throw error;
      throw new CallStartError('library', 'The call audio did not load.');
    }
    // 3. the ticket
    let token: CallToken;
    try {
      token = await this.step(
        run,
        this.options.tokenSource.fetchToken(brief, {
          wordsOpen: wordList(variables['words_open']),
          wordsHeard: wordList(variables['words_heard']),
        }),
      );
    } catch (error) {
      if (error === STOPPED || error === run.failure || error instanceof CallStartError) throw error;
      throw new CallStartError('failed', 'The call could not start.');
    }
    // 4. who is calling and from which app, before the socket opens
    const credential = await this.step(run, this.credential());
    const appCheck = await this.step(run, this.appCheckToken());
    const signedUrl = token.signedUrl;
    if (signedUrl === null) throw new CallStartError('failed', CANNOT_CONNECT);
    // 5. the socket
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
    const cannotConnect = (): void => {
      this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
    };
    run.cancelReady = this.startTimer(this.readyTimeoutMs, () => {
      if (!run.live && !run.over) cannotConnect();
    });
    socket.onOpen(() => {
      if (run.over || run.live) return;
      // the very first frame
      if (!this.trySend(run, auth)) cannotConnect();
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
        case 'ended':
          run.reason = KNOWN_ENDS.includes(message.reason) ? message.reason : 'agent';
          break;
        default:
          break;
      }
    });
  }

  private becomeLive(run: Run, maxSeconds: number, ready: Deferred<undefined>): void {
    run.cancelReady();
    run.live = true;
    run.connected = true;
    this.emit(run, { type: 'connected' });
    run.cancelHardStop = this.startTimer((maxSeconds + HARD_STOP_EXTRA_SECONDS) * 1000, () => {
      void this.finish(run, 'time_limit', true);
    });
    ready.resolve(undefined);
  }

  // The coordinator ended the call's audio (taken over, an interruption, the background).
  private audioEnded(run: Run): void {
    if (run.over) return;
    if (run.live) void this.finish(run, 'interrupted', true);
    else this.fail(run, new CallStartError('failed', CANNOT_CONNECT));
  }

  // Ends the run once: the end frame, the socket, the event, then the audio. Resolves within
  // `teardownMs` even when a stop hangs.
  private finish(run: Run, reason: string, sendEnd: boolean): Promise<void> {
    run.finishing ??= this.close(run, reason, sendEnd);
    return run.finishing;
  }

  private async close(run: Run, reason: string, sendEnd: boolean): Promise<void> {
    const wasLive = run.live;
    run.over = true;
    run.live = false;
    run.cancelReady();
    run.cancelHardStop();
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
    if (run.connected) this.emit(run, { type: 'ended', reason });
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
