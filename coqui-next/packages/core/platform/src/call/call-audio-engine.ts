// Call audio in the WebView: the learner's microphone to 20 ms Int16 chunks (through the
// self-hosted capture worklet), and Danny's 16 kHz chunks to the speaker, queued back to back.
// Nothing here talks to the network; the session decides what is sent.
import { libsampleratePath } from '../audio/elevenlabs-assets';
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

export interface CallAudioEngine {
  start(stream: MediaStream, onChunk: (pcm: Int16Array) => void): Promise<CallAudioRun>;
}

export interface WebCallAudioEngineOptions {
  appBase: string;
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

  constructor(
    private readonly context: AudioContext,
    private readonly source: MediaStreamAudioSourceNode,
    private readonly node: AudioWorkletNode,
    private readonly gain: GainNode,
    onChunk: (pcm: Int16Array) => void,
  ) {
    node.port.onmessage = (event: MessageEvent<unknown>) => {
      const data = event.data;
      if (typeof data !== 'object' || data === null) return;
      const { pcm, level } = data as { pcm?: unknown; level?: unknown };
      if (!(pcm instanceof ArrayBuffer) || pcm.byteLength % 2 !== 0) return;
      if (typeof level === 'number' && Number.isFinite(level)) this.inLevel = clamp01(level);
      try {
        onChunk(new Int16Array(pcm));
      } catch {
        // the session's failure is not the audio's
      }
    };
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
  return {
    async start(stream, onChunk) {
      let context: AudioContext | null = null;
      try {
        context = options.makeContext === undefined ? new AudioContext() : options.makeContext();
        const made = context;
        const libUrl = libsampleratePath(options.appBase);
        const captureUrl = pcmCaptureWorkletPath(options.appBase);
        // libsamplerate sets the resampler the capture worklet uses, so it loads first
        await context.audioWorklet.addModule(libUrl);
        await context.audioWorklet.addModule(captureUrl);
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
        const run = new WebCallAudioRun(made, source, node, gain, onChunk);
        source.connect(node);
        node.connect(made.destination);
        gain.connect(made.destination);
        void made.resume().catch(() => undefined);
        return run;
      } catch {
        try {
          await context?.close();
        } catch {
          // nothing to close
        }
        throw new CallAudioLoadError();
      }
    },
  };
}
