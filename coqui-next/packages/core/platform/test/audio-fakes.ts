// Hand-written fakes of Web Audio, the three audio plugins, getUserMedia and the lifecycle. All
// delays use setTimeout, so vitest's fake timers are the clock.
import type { PluginListenerHandle } from '@capacitor/core';
import type { ClipInfo } from '@coqui/contracts';
import { vi } from 'vitest';
import type {
  AppLifecycle,
  AppState,
  AudioGraph,
  AudioSessionMode,
  NativeAudioSessionPlugin,
  NativeSpeechPlugin,
  NativeVoice,
  NativeVoicePlugin,
} from '../src/index';
import type { AudioBufferH, BufferSourceH, ParamH } from '../src/audio/audio-graph';

export const BASE = 'https://app.test/historia/';

export const clip = (id: string, startMs = 0, endMs = 1000): ClipInfo => ({
  id,
  who: 'a',
  text: 't',
  habla: null,
  startMs,
  endMs,
  url: `audio/${id}.mp3`,
});

export const pause = (ms: number): Promise<void> =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

/** Advances the fake clock until `work` settles. */
export async function drive<T>(work: Promise<T>, stepMs = 10, limitMs = 1_000_000): Promise<T> {
  const settled: true[] = [];
  const mark = (): void => {
    settled.push(true);
  };
  work.then(mark, mark);
  for (let passed = 0; settled.length === 0; passed += stepMs) {
    if (passed > limitMs) throw new Error('the promise never settled');
    await vi.advanceTimersByTimeAsync(stepMs);
  }
  return work;
}

export class FakeGraph implements AudioGraph {
  readonly log: string[] = [];
  readonly sources: FakeSource[] = [];
  state = 'running';
  currentTime = 0;
  readonly sampleRate = 100;
  /** Seconds of a decoded file. */
  duration = 2;
  resumes = 0;
  decode: (bytes: Uint8Array) => Promise<AudioBufferH> = () =>
    Promise.resolve(this.buffer(this.duration));
  readonly destination = { connect: (): void => undefined };

  private param(name: string): ParamH {
    return {
      set: (v) => void this.log.push(`${name}=${String(v)}`),
      setValueAtTime: (v, t) => void this.log.push(`${name}.set(${String(v)},${String(t)})`),
      exponentialRampToValueAtTime: (v, t) =>
        void this.log.push(`${name}.ramp(${String(v)},${String(t)})`),
    };
  }

  buffer(duration: number, length = 200): AudioBufferH {
    return { duration, sampleRate: this.sampleRate, length, fill: () => undefined };
  }

  createOscillator() {
    this.log.push('oscillator');
    return {
      frequency: this.param('osc.frequency'),
      connect: () => undefined,
      setType: (type: string) => void this.log.push(`osc.type=${type}`),
      start: (t: number) => void this.log.push(`osc.start(${String(t)})`),
      stop: (t: number) => void this.log.push(`osc.stop(${String(t)})`),
    };
  }

  createGain() {
    this.log.push('gain');
    return { gain: this.param('gain'), connect: () => undefined };
  }

  createBiquadFilter() {
    this.log.push('biquad');
    return {
      frequency: this.param('biquad.frequency'),
      connect: () => undefined,
      setType: (type: string) => void this.log.push(`biquad.type=${type}`),
    };
  }

  createBufferSource(): FakeSource {
    const source = new FakeSource(this, this.param('rate'));
    this.sources.push(source);
    return source;
  }

  createBuffer(_channels: number, length: number): AudioBufferH {
    this.log.push(`buffer(${String(length)})`);
    return this.buffer(length / this.sampleRate, length);
  }

  decodeAudioData(bytes: Uint8Array): Promise<AudioBufferH> {
    return this.decode(bytes);
  }

  resume(): Promise<void> {
    this.resumes++;
    this.state = 'running';
    return Promise.resolve();
  }
}

export class FakeSource implements BufferSourceH {
  readonly starts: (number | undefined)[][] = [];
  stopped = false;
  loop = false;
  ended: (() => void) | null = null;
  rate = 1;
  readonly playbackRate: ParamH;

  constructor(
    private readonly graph: FakeGraph,
    param: ParamH,
  ) {
    this.playbackRate = {
      ...param,
      set: (v) => {
        this.rate = v;
      },
    };
  }

  connect(): void {
    return undefined;
  }

  setBuffer(): void {
    return undefined;
  }

  setLoop(loop: boolean): void {
    this.loop = loop;
  }

  setOnEnded(listener: (() => void) | null): void {
    this.ended = listener;
  }

  start(when?: number, offset?: number, duration?: number): void {
    this.starts.push([when, offset, duration]);
    // a source in a context that is not running never ends
    if (this.graph.state !== 'running' || this.loop || duration === undefined) return;
    setTimeout(
      () => {
        if (!this.stopped) this.ended?.();
      },
      (duration * 1000) / this.rate,
    );
  }

  stop(): void {
    if (this.stopped) return;
    this.stopped = true;
    // Web Audio sends "ended" after stop too, late
    setTimeout(() => this.ended?.(), 0);
  }
}

/** The system's permissions, as iOS has them: speech recognition asks for the microphone too. */
export class FakePermissions {
  granted = false;
  refuse = false;
  prompts = 0;

  ask(): boolean {
    if (this.granted) return true;
    this.prompts++;
    this.granted = !this.refuse;
    return this.granted;
  }
}

type Listener = (event: unknown) => void;

export class Events {
  private readonly listeners = new Map<string, Listener[]>();

  add(name: string, listener: (event: never) => void): Promise<PluginListenerHandle> {
    const added = listener as Listener;
    this.listeners.set(name, [...(this.listeners.get(name) ?? []), added]);
    return Promise.resolve({
      remove: () => {
        this.listeners.set(
          name,
          (this.listeners.get(name) ?? []).filter((l) => l !== added),
        );
        return Promise.resolve();
      },
    });
  }

  emit(name: string, event?: unknown): void {
    for (const listener of this.listeners.get(name) ?? []) listener(event);
  }

  count(name: string): number {
    return this.listeners.get(name)?.length ?? 0;
  }
}

export interface ListenCall {
  sessionId: number;
  localeId: string;
  onDevice: boolean;
}

export class FakeSpeechPlugin implements NativeSpeechPlugin {
  readonly events = new Events();
  readonly calls: string[] = [];
  readonly listens: ListenCall[] = [];
  /** Whether it answers by itself: `listening` after 10 ms, an outcome after stop. */
  auto = true;
  listenError: (call: ListenCall) => Error | null = () => null;

  constructor(readonly permissions = new FakePermissions()) {}

  addListener(name: string, listener: (event: never) => void): Promise<PluginListenerHandle> {
    return this.events.add(name, listener);
  }

  hasPermission(): Promise<{ granted: boolean }> {
    return Promise.resolve({ granted: this.permissions.granted });
  }

  initialize(): Promise<{ available: boolean }> {
    this.calls.push('initialize');
    return Promise.resolve({ available: this.permissions.ask() });
  }

  listen(call: ListenCall): Promise<void> {
    this.calls.push('listen');
    this.listens.push(call);
    const error = this.listenError(call);
    if (error !== null) return Promise.reject(error);
    if (this.auto) {
      setTimeout(() => {
        this.status(call.sessionId, 'listening');
      }, 10);
    }
    return Promise.resolve();
  }

  stop(options?: { sessionId?: number }): Promise<void> {
    this.calls.push('stop');
    const id = options?.sessionId ?? this.listens.at(-1)?.sessionId;
    if (this.auto && id !== undefined) {
      setTimeout(() => {
        this.status(id, 'notListening');
        this.outcome(id, 'error_no_match');
      }, 5);
    }
    return Promise.resolve();
  }

  cancel(): Promise<void> {
    this.calls.push('cancel');
    return Promise.resolve();
  }

  status(sessionId: number, status: string): void {
    this.events.emit('status', { sessionId, status });
  }

  result(sessionId: number, alternates: string[], confidence = 0.9): void {
    this.events.emit('result', {
      sessionId,
      alternates,
      confidence,
      hasConfidenceRating: true,
      final: true,
    });
  }

  outcome(sessionId: number, error: string | null = null): void {
    this.events.emit('outcome', { sessionId, error });
  }
}

export const VOICES: readonly NativeVoice[] = [{ id: 'mx', lang: 'es-MX', local: true }];

export class FakeVoicePlugin implements NativeVoicePlugin {
  readonly events = new Events();
  readonly calls: string[] = [];
  readonly spoken: { id: number; text: string; voice: string }[] = [];
  auto = true;
  speakMs = 200;
  list: readonly NativeVoice[] = VOICES;

  addListener(name: string, listener: (event: never) => void): Promise<PluginListenerHandle> {
    return this.events.add(name, listener);
  }

  voices(): Promise<{ voices: readonly NativeVoice[] }> {
    this.calls.push('voices');
    return Promise.resolve({ voices: this.list });
  }

  speak(options: { id: number; text: string; voice: string }): Promise<{ started: boolean }> {
    this.calls.push('speak');
    this.spoken.push(options);
    if (this.auto) {
      setTimeout(() => {
        this.done(options.id, true);
      }, this.speakMs);
    }
    return Promise.resolve({ started: true });
  }

  stop(): Promise<void> {
    this.calls.push('stop');
    return Promise.resolve();
  }

  done(id: number, ok: boolean): void {
    this.events.emit('done', { id, ok });
  }
}

export class FakeSessionPlugin implements NativeAudioSessionPlugin {
  readonly events = new Events();
  readonly modes: AudioSessionMode[] = [];
  delayMs = 20;
  hang = false;

  addListener(name: string, listener: (event: never) => void): Promise<PluginListenerHandle> {
    return this.events.add(name, listener);
  }

  setMode({ mode }: { mode: AudioSessionMode }): Promise<void> {
    this.modes.push(mode);
    if (this.hang) return new Promise<never>(() => undefined);
    return pause(this.delayMs);
  }

  interruption(phase: 'began' | 'ended'): void {
    this.events.emit('interruption', { phase, shouldResume: phase === 'ended' });
  }
}

export class FakeTrack {
  readyState: 'live' | 'ended' = 'live';
  enabled = true;
  muted = false;
  private readonly listeners = new Map<string, Set<() => void>>();

  stop(): void {
    this.readyState = 'ended';
  }

  addEventListener(type: string, listener: () => void): void {
    const set = this.listeners.get(type) ?? new Set<() => void>();
    set.add(listener);
    this.listeners.set(type, set);
  }

  removeEventListener(type: string, listener: () => void): void {
    this.listeners.get(type)?.delete(listener);
  }

  private fire(type: string): void {
    for (const listener of [...(this.listeners.get(type) ?? [])]) listener();
  }

  /** The system ends the track by itself (not through `stop`). */
  endBySystem(): void {
    this.readyState = 'ended';
    this.fire('ended');
  }

  /** The source mutes or unmutes the track. */
  setMuted(muted: boolean): void {
    this.muted = muted;
    this.fire(muted ? 'mute' : 'unmute');
  }

  get listenerCount(): number {
    return this.listeners.get('ended')?.size ?? 0;
  }

  get allListeners(): number {
    return [...this.listeners.values()].reduce((sum, set) => sum + set.size, 0);
  }
}

export class FakeMediaDevices {
  readonly tracks: FakeTrack[] = [];
  readonly constraints: MediaStreamConstraints[] = [];
  delayMs = 5;
  error: Error | null = null;
  /** The next streams come with their track ended already. */
  openEnded = false;
  /** The next streams come with their track muted. */
  openMuted = false;

  constructor(readonly permissions = new FakePermissions()) {}

  async getUserMedia(constraints: MediaStreamConstraints): Promise<MediaStream> {
    this.constraints.push(constraints);
    await pause(this.delayMs);
    if (this.error !== null) throw this.error;
    if (!this.permissions.ask()) {
      throw Object.assign(new Error('denied'), { name: 'NotAllowedError' });
    }
    const track = new FakeTrack();
    if (this.openEnded) track.readyState = 'ended';
    if (this.openMuted) track.muted = true;
    this.tracks.push(track);
    return { getTracks: () => [track], getAudioTracks: () => [track] } as unknown as MediaStream;
  }
}

export class FakeLifecycle implements AppLifecycle {
  private readonly listeners = new Set<(state: AppState) => void>();

  current(): AppState {
    return 'active';
  }

  onStateChange(listener: (state: AppState) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  onNewIntent(): () => void {
    return () => undefined;
  }

  launchIntent(): Promise<null> {
    return Promise.resolve(null);
  }

  emit(state: AppState): void {
    for (const listener of [...this.listeners]) listener(state);
  }

  get size(): number {
    return this.listeners.size;
  }
}
