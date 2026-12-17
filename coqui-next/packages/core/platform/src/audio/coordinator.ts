// The single owner of audio: recorded clips, speech recognition, the offline voice and microphone
// capture go through here, one at a time. Callers never reach the raw players. audio-slot.ts holds
// the rules of order; this file says how each kind starts, stops and touches the audio session.
import type {
  ClipPlayer,
  ListenOptions,
  PhoneVoice,
  RateOptions,
  SpeechListener,
  SpeechResult,
  SpeechTurn,
  VariableSpeedClipPlayer,
} from '@coqui/contracts';
import { createAppLifecycle, type AppLifecycle, type AppState } from '../lifecycle';
import { isNativeHost } from '../native-host';
import { createWebAudioGraph, type AudioGraph } from './audio-graph';
import {
  AudioSlot,
  type AudioActivityKind,
  type AudioLease,
  type AudioState,
  type EndReason,
} from './audio-slot';
import { GraphClipPlayer, type ClipLookup, type FetchBytes } from './clip-player';
import {
  captureError,
  createMicCaptureSource,
  type CaptureError,
  type MediaDevicesLike,
  type MicCaptureSource,
  type OpenMic,
} from './mic-capture';
import {
  nativeAudioSessionPlugin,
  nativeSpeechPlugin,
  nativeVoicePlugin,
  type AudioSessionMode,
  type NativeAudioSessionPlugin,
  type NativeSpeechPlugin,
  type NativeVoicePlugin,
} from './native-audio-plugins';
import { PhoneSpeech } from './native-recognizer';
import { NativeSynthesizer, SynthesisPhoneVoice } from './phone-voice';
import { assertRate, SoundCore } from './sound-core';
import { classifySpeechError, type ClassifiedSpeechResult } from './speech-errors';
import { deferred, startTimeout, within, type Deferred, type StartTimer } from './timers';
import { createWebPhoneVoice } from './web-phone-voice';
import { createWebSpeechListener, type BrowserRecognitionClass } from './web-recognizer';

export interface AudioCoordinatorOptions {
  clipInfo: ClipLookup;
  /** The absolute URL `ClipInfo.url` is resolved against. */
  base: string;
  /** Default: whether this is the Android or iOS app. */
  native?: boolean;
  lifecycle?: AppLifecycle;
  sessionPlugin?: NativeAudioSessionPlugin;
  speechPlugin?: NativeSpeechPlugin;
  voicePlugin?: NativeVoicePlugin;
  makeGraph?: () => AudioGraph;
  mediaDevices?: MediaDevicesLike;
  fetchBytes?: FetchBytes;
  /** The browser's recogniser class; null for none. */
  recognizerClass?: BrowserRecognitionClass | null;
  /** The browser's voice; null for none. */
  webVoice?: PhoneVoice | null;
  nowMs?: () => number;
  startTimer?: StartTimer;
  /** The longest a stop and a session restore may hold the next activity. Default 500. */
  stopTimeoutMs?: number;
}

export interface AudioStats {
  /** Late callbacks of ended activities that were dropped. */
  readonly staleDropped: number;
  /** Times the system was asked for a permission it had not given. */
  readonly permissionRequests: number;
  readonly liveMicTracks: number;
}

export type CaptureResult =
  | { readonly ok: true; readonly stream: MediaStream; stop(): Promise<void> }
  | { readonly ok: false; readonly error: CaptureError };

export interface MicCapture {
  /** Never rejects. */
  start(): Promise<CaptureResult>;
}

export type CallAudioResult =
  | {
      readonly ok: true;
      readonly stream: MediaStream;
      /** Resolves only when the coordinator ends the call's audio itself; never after `stop()`. */
      readonly ended: Promise<EndReason>;
      stop(): Promise<void>;
    }
  | { readonly ok: false; readonly error: CaptureError };

export interface CallAudio {
  /**
   * Never rejects. When `signal` aborts before the result is in, the activity is cancelled at
   * once (no permission prompt starts if it had not) and the result is `{ ok: false, error:
   * 'aborted' }`; a microphone that opens after that is stopped and its lease released.
   */
  start(signal?: AbortSignal): Promise<CallAudioResult>;
}

type MicOutcome =
  | { readonly ok: true; readonly mic: OpenMic; readonly lease: AudioLease }
  | { readonly ok: false; readonly error: CaptureError };

export interface AudioCoordinator {
  readonly state: AudioState;
  readonly generation: number;
  readonly stats: AudioStats;
  readonly clips: ClipPlayer & VariableSpeedClipPlayer;
  readonly speech: SpeechListener;
  readonly voice: PhoneVoice;
  readonly mic: MicCapture;
  /** The microphone and the playback session for a call (duplex), until stopped or taken over. */
  readonly call: CallAudio;
  /** Takes the audio for something of the caller's own; release it when done. */
  acquire(kind: AudioActivityKind): Promise<AudioLease>;
  onStateChange(listener: (state: AudioState) => void): () => void;
  onClipStart(listener: (clipId: string) => void): () => void;
  /** An audio interruption: ends the activity. */
  interrupt(): void;
  /** The interruption is over. Nothing restarts by itself. */
  resume(): void;
  /** Ends the activity and removes the listeners. The coordinator is not used after this. */
  dispose(): void;
}

const ignore = (): void => undefined;

const silentVoice: PhoneVoice = {
  canSpeak: () => false,
  speak: () => Promise.resolve(false),
  stop: () => Promise.resolve(),
};

const classified = (result: SpeechResult): ClassifiedSpeechResult =>
  'kind' in result
    ? (result as ClassifiedSpeechResult)
    : { ...result, kind: classifySpeechError(result.error) };

export function createAudioCoordinator(options: AudioCoordinatorOptions): AudioCoordinator {
  return new Coordinator(options);
}

class Coordinator implements AudioCoordinator {
  readonly clips: ClipPlayer & VariableSpeedClipPlayer;
  readonly speech: SpeechListener;
  readonly voice: PhoneVoice;
  readonly mic: MicCapture;
  readonly call: CallAudio;

  private readonly native: boolean;
  private readonly slot: AudioSlot;
  private readonly core: SoundCore;
  private readonly player: GraphClipPlayer;
  private readonly listener: SpeechListener;
  private readonly rawVoice: PhoneVoice;
  private readonly capture: MicCaptureSource;
  private readonly session: NativeAudioSessionPlugin;
  private readonly speechPlugin: NativeSpeechPlugin;
  private readonly stopTimeoutMs: number;
  private readonly startTimer: StartTimer;
  private readonly clipStartListeners = new Set<(clipId: string) => void>();
  private readonly removers: (() => void)[] = [];
  /** The session mode last asked for; null when it may have changed. */
  private mode: AudioSessionMode | null = null;
  private micKnownGranted = false;
  private permissionRequests = 0;
  /** The newest speech turn's lease: a permission the recogniser asks for is that turn's. */
  private listeningLease: AudioLease | null = null;

  constructor(private readonly options: AudioCoordinatorOptions) {
    this.native = options.native ?? isNativeHost();
    this.startTimer = options.startTimer ?? startTimeout;
    this.stopTimeoutMs = options.stopTimeoutMs ?? 500;
    this.session = options.sessionPlugin ?? nativeAudioSessionPlugin;
    this.speechPlugin = options.speechPlugin ?? nativeSpeechPlugin;
    this.slot = new AudioSlot({
      restore: () => this.restore(),
      stopTimeoutMs: this.stopTimeoutMs,
      startTimer: this.startTimer,
    });
    this.core = new SoundCore(options.makeGraph ?? (() => createWebAudioGraph()), {
      startTimer: this.startTimer,
      onStart: (clipId) => {
        for (const listener of [...this.clipStartListeners]) {
          try {
            listener(clipId);
          } catch {
            // a listener's failure is not the clip's
          }
        }
      },
    });
    this.player = new GraphClipPlayer({
      core: this.core,
      clipInfo: options.clipInfo,
      base: options.base,
      startTimer: this.startTimer,
      ...(options.fetchBytes === undefined ? {} : { fetchBytes: options.fetchBytes }),
    });
    this.capture = createMicCaptureSource(options.mediaDevices);
    this.listener = this.makeListener();
    this.rawVoice = this.makeVoice();
    this.clips = this.makeClips();
    this.speech = {
      available: () => this.listener.available(),
      listen: (listenOptions) => this.listen(listenOptions),
    };
    this.voice = {
      canSpeak: (locale) => this.rawVoice.canSpeak(locale),
      speak: (text, locale) => this.speak(text, locale),
      stop: () => {
        this.slot.cancelKind('speaking');
        return Promise.resolve();
      },
    };
    this.mic = { start: () => this.startCapture() };
    this.call = { start: (signal) => this.startCall(signal) };
    this.listenToSystem();
  }

  get state(): AudioState {
    return this.slot.state;
  }

  get generation(): number {
    return this.slot.generation;
  }

  get stats(): AudioStats {
    return {
      staleDropped: this.slot.staleDropped,
      permissionRequests: this.permissionRequests,
      liveMicTracks: this.capture.liveMicTracks(),
    };
  }

  onStateChange(listener: (state: AudioState) => void): () => void {
    return this.slot.onStateChange(listener);
  }

  onClipStart(listener: (clipId: string) => void): () => void {
    this.clipStartListeners.add(listener);
    return () => {
      this.clipStartListeners.delete(listener);
    };
  }

  acquire(kind: AudioActivityKind): Promise<AudioLease> {
    const got = deferred<AudioLease>();
    this.slot.request(
      kind,
      (lease) => {
        got.resolve(lease);
        return ignore;
      },
      () => {
        got.resolve({
          generation: this.slot.generation,
          kind,
          current: () => false,
          release: () => Promise.resolve(),
        });
      },
    );
    return got.promise;
  }

  interrupt(): void {
    this.mode = null;
    this.slot.interrupt(false);
  }

  resume(): void {
    this.slot.resume(false);
  }

  dispose(): void {
    for (const remove of this.removers.splice(0)) remove();
    this.slot.interrupt(true);
    this.core.calla();
  }

  private listenToSystem(): void {
    const lifecycle = this.options.lifecycle ?? createAppLifecycle();
    const changed = (state: AppState): void => {
      if (state === 'active') {
        this.slot.resume(true);
        return;
      }
      this.mode = null;
      this.slot.background();
    };
    this.removers.push(lifecycle.onStateChange(changed));
    // only changes are reported, so an app that is hidden already is asked for. A lifecycle
    // without `current` counts as in front.
    if (typeof lifecycle.current === 'function' && lifecycle.current() === 'background') {
      changed('background');
    }
    if (!this.native) return;
    const added = this.session.addListener('interruption', (event) => {
      if (event.phase === 'began') this.interrupt();
      else this.resume();
    });
    added.catch(ignore);
    this.removers.push(() => {
      void added.then((handle) => handle.remove()).catch(ignore);
    });
  }

  // Android pauses the activity for its own permission dialog, which arrives here as
  // "background". So the activity that is asking outlives it, and only that one (AudioSlot.hold);
  // when the request is answered, an app that is still in the background is treated as one.
  private async askingPermission<T>(
    lease: AudioLease | null,
    request: () => Promise<T>,
  ): Promise<T> {
    const release = lease === null ? ignore : this.slot.hold(lease);
    try {
      return await request();
    } finally {
      release();
    }
  }

  private makeListener(): SpeechListener {
    const clock = {
      startTimer: this.startTimer,
      ...(this.options.nowMs === undefined ? {} : { nowMs: this.options.nowMs }),
    };
    if (!this.native) {
      return createWebSpeechListener({
        ...clock,
        // recognition.dart: the iPhone guard, the audio context is resumed
        afterRecognition: () => void this.core.ac().resume().catch(ignore),
        ...(this.options.recognizerClass === undefined
          ? {}
          : { recognizerClass: this.options.recognizerClass }),
      });
    }
    const phone = new PhoneSpeech({
      ...clock,
      plugin: this.speechPlugin,
      onStale: () => {
        this.slot.dropStale();
      },
      onPermissionRequest: () => {
        this.permissionRequests++;
      },
      onPermissionGranted: () => {
        this.micKnownGranted = true;
      },
      duringPermissionRequest: (request) => this.askingPermission(this.listeningLease, request),
    });
    this.removers.push(() => {
      phone.dispose();
    });
    return phone.listener();
  }

  private makeVoice(): PhoneVoice {
    if (!this.native) {
      const web =
        this.options.webVoice === undefined
          ? createWebPhoneVoice({ startTimer: this.startTimer })
          : this.options.webVoice;
      return web ?? silentVoice;
    }
    const synthesizer = new NativeSynthesizer(this.options.voicePlugin ?? nativeVoicePlugin, () => {
      this.slot.dropStale();
    });
    this.removers.push(() => {
      synthesizer.dispose();
    });
    return new SynthesisPhoneVoice(synthesizer, { startTimer: this.startTimer });
  }

  private async setMode(mode: AudioSessionMode): Promise<void> {
    if (!this.native) return;
    this.mode = mode;
    const set = await within(
      this.session.setMode({ mode }).then(() => true),
      this.stopTimeoutMs,
      false,
      this.startTimer,
    );
    if (!set && this.mode === mode) this.mode = null;
  }

  // After a mic use or speech: the playback session again, and a running audio context.
  private async restore(): Promise<void> {
    const set = this.setMode('playback');
    const context = this.core.context;
    const resumed = context === null ? undefined : context.resume();
    await Promise.allSettled([set, resumed]);
  }

  // Delivers a callback's value and ends the activity, unless the activity is over: then it is
  // stale and dropped.
  private settle(lease: AudioLease, deliver: () => void): void {
    if (!lease.current()) {
      this.slot.dropStale();
      return;
    }
    deliver();
    void lease.release();
  }

  private makeClips(): ClipPlayer & VariableSpeedClipPlayer {
    const player = this.player;
    const core = this.core;
    return {
      unlock: () => player.unlock(),
      preload: (clipIds) => player.preload(clipIds),
      play: (clipId, limitMs = null) => this.playClip(clipId, { rate: 1, limitMs }),
      playAtRate: (clipId, options = {}) => this.playClip(clipId, options),
      tone: (hz, options) => {
        player.tone(hz, options);
      },
      noiseBurst: (volume) => {
        player.noiseBurst(volume);
      },
      loop: (name, on) => {
        player.loop(name, on);
      },
      get muted() {
        return core.muted;
      },
      set muted(muted: boolean) {
        core.muted = muted;
      },
      stop: () => {
        this.slot.cancelKind('clip');
        return Promise.resolve();
      },
    };
  }

  private async playClip(clipId: string, options: RateOptions): Promise<boolean> {
    const rate = options.rate ?? 1;
    assertRate(rate);
    // an unknown clip does not end what is playing
    if (this.options.clipInfo(clipId) === null) return false;
    const done = deferred<boolean>();
    this.slot.request(
      'clip',
      (lease) => {
        if (this.native && this.mode !== 'playback') void this.setMode('playback');
        const context = this.core.context;
        if (context !== null && context.state !== 'running') void context.resume().catch(ignore);
        void this.player
          .playAtRate(clipId, { rate, limitMs: options.limitMs ?? null })
          .catch(() => false)
          .then((played) => {
            this.settle(lease, () => {
              done.resolve(played);
            });
          });
        return () => this.player.stop();
      },
      () => {
        done.resolve(false);
      },
    );
    return done.promise;
  }

  private listen(options: ListenOptions): SpeechTurn {
    const result = deferred<ClassifiedSpeechResult>();
    const speechEnd = deferred<undefined>();
    const deliver = (value: ClassifiedSpeechResult): void => {
      result.resolve(value);
      speechEnd.resolve(undefined);
    };
    const activity = this.slot.request(
      'listening',
      (lease) => {
        this.listeningLease = lease;
        void this.setMode('record');
        if (!this.native && !this.micKnownGranted) this.permissionRequests++;
        const turn = this.listener.listen(options);
        void turn.speechEnd.then(() => {
          if (lease.current()) speechEnd.resolve(undefined);
        });
        void turn.result.then((value) => {
          this.settle(lease, () => {
            if (value.error === null || value.error === 'no-speech') this.micKnownGranted = true;
            deliver(classified(value));
          });
        });
        return () => {
          turn.cancel();
        };
      },
      (why) => {
        deliver({
          alternatives: [],
          error: 'aborted',
          msToSound: null,
          confidence: null,
          kind: why,
        });
      },
    );
    return {
      result: result.promise,
      speechEnd: speechEnd.promise,
      cancel: () => {
        this.slot.cancel(activity);
      },
    };
  }

  private speak(text: string, locale: string): Promise<boolean> {
    // nothing to say ends an earlier text, and nothing else
    if (text.trim() === '' || !this.rawVoice.canSpeak(locale)) {
      this.slot.cancelKind('speaking');
      return Promise.resolve(false);
    }
    const done = deferred<boolean>();
    this.slot.request(
      'speaking',
      (lease) => {
        void this.setMode('spoken');
        void this.rawVoice.speak(text, locale).then((said) => {
          this.settle(lease, () => {
            done.resolve(said);
          });
        });
        return () => this.rawVoice.stop();
      },
      () => {
        done.resolve(false);
      },
    );
    return done.promise;
  }

  private startCapture(): Promise<CaptureResult> {
    return this.requestMic('capture', () => undefined, undefined).then(
      (outcome): CaptureResult =>
        outcome.ok
          ? {
              ok: true,
              stream: outcome.mic.stream,
              stop: () => {
                outcome.mic.stop();
                return outcome.lease.release();
              },
            }
          : outcome,
    );
  }

  private startCall(signal: AbortSignal | undefined): Promise<CallAudioResult> {
    const ended = deferred<EndReason>();
    return this.requestMic(
      'call',
      (why) => {
        ended.resolve(why);
      },
      signal,
    ).then(
      (outcome): CallAudioResult =>
        outcome.ok
          ? {
              ok: true,
              stream: outcome.mic.stream,
              ended: ended.promise,
              stop: () => {
                outcome.mic.stop();
                return outcome.lease.release();
              },
            }
          : outcome,
    );
  }

  // One duplex microphone activity. `onEnded` hears of the slot ending it after it started.
  private requestMic(
    kind: 'capture' | 'call',
    onEnded: (why: EndReason) => void,
    signal: AbortSignal | undefined,
  ): Promise<MicOutcome> {
    const done = deferred<MicOutcome>();
    if (signal?.aborted === true) return Promise.resolve({ ok: false, error: 'aborted' });
    const activity = this.slot.request(
      kind,
      (lease) => {
        const holder: { mic: OpenMic | null } = { mic: null };
        void this.openMic(lease, holder, done);
        return () => {
          holder.mic?.stop();
        };
      },
      (why) => {
        done.resolve({ ok: false, error: 'aborted' });
        onEnded(why);
      },
    );
    if (signal !== undefined) {
      // an abort ends the activity now: its pending mic request is dropped when it answers
      const abort = (): void => {
        this.slot.cancel(activity);
        done.resolve({ ok: false, error: 'aborted' });
      };
      signal.addEventListener('abort', abort, { once: true });
      void done.promise.then(() => {
        signal.removeEventListener('abort', abort);
      });
    }
    return done.promise;
  }

  private async openMic(
    lease: AudioLease,
    holder: { mic: OpenMic | null },
    done: Deferred<MicOutcome>,
  ): Promise<void> {
    await this.setMode('duplex');
    if (!lease.current()) return;
    const mayAsk = await this.countCapturePermission();
    if (!lease.current()) return;
    let mic: OpenMic;
    try {
      const open = () => this.capture.open();
      mic = await (mayAsk ? this.askingPermission(lease, open) : open());
    } catch (error) {
      this.settle(lease, () => {
        done.resolve({ ok: false, error: captureError(error) });
      });
      return;
    }
    if (!lease.current()) {
      mic.stop();
      this.slot.dropStale();
      return;
    }
    holder.mic = mic;
    this.micKnownGranted = true;
    done.resolve({ ok: true, mic, lease });
  }

  // Whether opening the mic may ask the learner; such a request is counted.
  private async countCapturePermission(): Promise<boolean> {
    if (this.micKnownGranted) return false;
    if (this.native) {
      try {
        if ((await this.speechPlugin.hasPermission()).granted) return false;
      } catch {
        // cannot tell: count it
      }
    }
    this.permissionRequests++;
    return true;
  }
}
