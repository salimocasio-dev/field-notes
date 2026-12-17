// Call audio in the WebView: the learner's microphone to 20 ms Int16 chunks (through the
// self-hosted capture worklet), and Danny's 16 kHz chunks to the speaker, queued back to back.
// Nothing here talks to the network; the session decides what is sent.
import { libsampleratePath } from '../audio/elevenlabs-assets';
import { deferred, startTimeout, type StartTimer } from '../audio/timers';
import { pcmCaptureWorkletPath } from './call-assets';
import { CALL_CHUNK_SAMPLES, CALL_PCM_SAMPLE_RATE } from './call-wire';

export class CallAudioLoadError extends Error {
  override readonly name = 'CallAudioLoadError';

  constructor() {
    super('The call audio did not load.');
  }
}

export interface CallAudioRun {
  /** 16 kHz mono, queued back to back. */
  play(pcm: Int16Array): void;
  /** Clamped to 0..1. */
  setVolume(volume: number): void;
  /** 0..1 */
  inputLevel(): number;
  /** 0..1 */
  outputLevel(): number;
  /** Safe to call twice. */
  stop(): Promise<void>;
}

export interface CallAudioStartOptions {
  /** When it aborts before the start resolves, the context is closed and the start rejects. */
  signal?: AbortSignal | undefined;
  /** The capture failed after the start (the worklet reported an error): the call cannot go on. */
  onFatal?: (() => void) | undefined;
}

export interface CallAudioEngine {
  /**
   * Resolves only when the context runs and the capture worklet can take audio; otherwise
   * rejects with `CallAudioLoadError` and nothing is left open.
   */
  start(
    stream: MediaStream,
    onChunk: (pcm: Int16Array) => void,
    options?: CallAudioStartOptions,
  ): Promise<CallAudioRun>;
}

export interface WebCallAudioEngineOptions {
  appBase: string;
  /** The longest the context may take to run and the worklet to be ready. Default 3000. */
  readyTimeoutMs?: number;
  startTimer?: StartTimer;
  makeContext?: () => AudioContext;
  makeWorkletNode?: (
    context: AudioContext,
    name: string,
    options: AudioWorkletNodeOptions,
  ) => AudioWorkletNode;
}

const PROCESSOR_NAME = 'coqui-pcm-capture';
/** A chunk that would start later than this after now is dropped. */
const MAX_QUEUE_SECONDS = 10;

const clamp01 = (value: number): number => Math.min(1, Math.max(0, value));

interface Scheduled {
  readonly start: number;
  readonly end: number;
  readonly level: number;
  source: AudioBufferSourceNode;
}

function rms(floats: Float32Array): number {
  if (floats.length === 0) return 0;
  let sum = 0;
  for (const sample of floats) sum += sample * sample;
  return Math.sqrt(sum / floats.length);
}

class WebCallAudioRun implements CallAudioRun {
  private inLevel = 0;
  private nextStart = 0;
  private stopped: Promise<void> | null = null;
  private readonly queued = new Set<Scheduled>();

  /** The worklet posted `ready`, or an error before it (`failed`). */
  readonly readiness = deferred<'ready' | 'failed'>();
  private started = false;

  constructor(
    private readonly context: AudioContext,
    private readonly source: MediaStreamAudioSourceNode,
    private readonly node: AudioWorkletNode,
    private readonly gain: GainNode,
    onChunk: (pcm: Int16Array) => void,
    onFatal: () => void,
  ) {
    node.port.onmessage = (event: MessageEvent<unknown>) => {
      const data = event.data;
      if (typeof data !== 'object' || data === null) return;
      const { pcm, level, ready, error } = data as {
        pcm?: unknown;
        level?: unknown;
        ready?: unknown;
        error?: unknown;
      };
      if (ready === true) {
        this.readiness.resolve('ready');
        return;
      }
      if (typeof error === 'string') {
        if (this.started && this.stopped === null) onFatal();
        else this.readiness.resolve('failed');
        return;
      }
      if (!(pcm instanceof ArrayBuffer) || pcm.byteLength % 2 !== 0) return;
      if (typeof level === 'number' && Number.isFinite(level)) this.inLevel = clamp01(level);
      try {
        onChunk(new Int16Array(pcm));
      } catch {
        // the session's failure is not the audio's
      }
    };
  }

  /** The start is over: a later worklet error is fatal to the call. */
  markStarted(): void {
    this.started = true;
  }

  play(pcm: Int16Array): void {
    if (this.stopped !== null || pcm.length === 0) return;
    const now = this.context.currentTime;
    const start = Math.max(now, this.nextStart);
    if (start - now > MAX_QUEUE_SECONDS) return;
    const floats = new Float32Array(pcm.length);
    for (let i = 0; i < pcm.length; i++) floats[i] = (pcm[i] ?? 0) / 32768;
    const buffer = this.context.createBuffer(1, pcm.length, CALL_PCM_SAMPLE_RATE);
    buffer.copyToChannel(floats, 0);
    const source = this.context.createBufferSource();
    source.buffer = buffer;
    source.connect(this.gain);
    const entry: Scheduled = {
      start,
      end: start + pcm.length / CALL_PCM_SAMPLE_RATE,
      level: rms(floats),
      source,
    };
    source.onended = () => {
      this.queued.delete(entry);
    };
    this.queued.add(entry);
    this.nextStart = entry.end;
    source.start(start);
  }

  setVolume(volume: number): void {
    if (Number.isNaN(volume)) return;
    this.gain.gain.value = clamp01(volume);
  }

  inputLevel(): number {
    return this.stopped === null ? this.inLevel : 0;
  }

  outputLevel(): number {
    if (this.stopped !== null) return 0;
    const now = this.context.currentTime;
    for (const entry of this.queued) {
      if (entry.start <= now && now < entry.end) return clamp01(entry.level);
    }
    return 0;
  }

  stop(): Promise<void> {
    this.stopped ??= this.shutDown();
    return this.stopped;
  }

  private async shutDown(): Promise<void> {
    this.node.port.onmessage = null;
    this.inLevel = 0;
    for (const entry of this.queued) {
      entry.source.onended = null;
      try {
        entry.source.stop();
      } catch {
        // already ended
      }
      try {
        entry.source.disconnect();
      } catch {
        // already disconnected
      }
    }
    this.queued.clear();
    for (const part of [this.source, this.node, this.gain]) {
      try {
        part.disconnect();
      } catch {
        // already disconnected
      }
    }
    try {
      await this.context.close();
    } catch {
      // the context was closed already
    }
  }
}

export function createWebCallAudioEngine(options: WebCallAudioEngineOptions): CallAudioEngine {
  const startTimer = options.startTimer ?? startTimeout;
  const readyTimeoutMs = options.readyTimeoutMs ?? 3000;
  return {
    async start(stream, onChunk, startOptions = {}) {
      const { signal, onFatal = () => undefined } = startOptions;
      let context: AudioContext | null = null;
      let run: WebCallAudioRun | null = null;
      const aborted = deferred<'aborted'>();
      const onAbort = (): void => {
        // a hung addModule or resume ends here; the catch below closes the context
        aborted.resolve('aborted');
      };
      // The wait for `work` ends at an abort; the work itself may never settle.
      const until = async <T>(work: Promise<T>): Promise<T> => {
        const first = await Promise.race([work, aborted.promise]);
        if (first === 'aborted') throw new CallAudioLoadError();
        return first;
      };
      try {
        if (signal?.aborted === true) throw new CallAudioLoadError();
        signal?.addEventListener('abort', onAbort, { once: true });
        context = options.makeContext === undefined ? new AudioContext() : options.makeContext();
        const made = context;
        const libUrl = libsampleratePath(options.appBase);
        const captureUrl = pcmCaptureWorkletPath(options.appBase);
        // libsamplerate sets the resampler the capture worklet uses, so it loads first
        await until(made.audioWorklet.addModule(libUrl));
        await until(made.audioWorklet.addModule(captureUrl));
        const nodeOptions: AudioWorkletNodeOptions = {
          numberOfInputs: 1,
          numberOfOutputs: 1,
          processorOptions: {
            targetSampleRate: CALL_PCM_SAMPLE_RATE,
            chunkSamples: CALL_CHUNK_SAMPLES,
          },
        };
        const node =
          options.makeWorkletNode === undefined
            ? new AudioWorkletNode(made, PROCESSOR_NAME, nodeOptions)
            : options.makeWorkletNode(made, PROCESSOR_NAME, nodeOptions);
        const source = made.createMediaStreamSource(stream);
        const gain = made.createGain();
        const current = new WebCallAudioRun(made, source, node, gain, onChunk, onFatal);
        run = current;
        source.connect(node);
        node.connect(made.destination);
        gain.connect(made.destination);
        // the context runs and the worklet can take audio, both within the time allowed
        const timeout = deferred<'timeout'>();
        const cancelTimer = startTimer(readyTimeoutMs, () => {
          timeout.resolve('timeout');
        });
        try {
          const resumed = made.resume().then(() => 'resumed' as const);
          const first = await until(
            Promise.race([Promise.all([resumed, current.readiness.promise]), timeout.promise]),
          );
          if (first === 'timeout') throw new CallAudioLoadError();
          if (first[1] !== 'ready' || made.state !== 'running') throw new CallAudioLoadError();
        } finally {
          cancelTimer();
        }
        current.markStarted();
        signal?.removeEventListener('abort', onAbort);
        return current;
      } catch {
        signal?.removeEventListener('abort', onAbort);
        if (run !== null) await run.stop();
        else {
          try {
            await context?.close();
          } catch {
            // nothing to close
          }
        }
        throw new CallAudioLoadError();
      }
    },
  };
}
