// sound_core.dart: juego.js's "sound: effects, and the recorded voice", ported onto an
// AudioGraph: the context made on first use, the master gain, `tone`, the noise buffer,
// `SFX.trueno`, `SFX.lluvia`, `SFX.calla`, `playClip` and `hush`. Times given to and by this
// module are in ms; the graph's own times are in s.
import type { AudioBufferH, AudioGraph, BufferSourceH, GainH } from './audio-graph';
import { deferred, startTimeout, type StartTimer } from './timers';

/** A clip ready to play: its decoded sound and its marks, in s (juego.js: CLIPS[id]). */
export interface GraphClip {
  readonly buf: AudioBufferH;
  readonly t0: number;
  readonly t1: number;
}

export interface SoundCoreOptions {
  random?: () => number;
  startTimer?: StartTimer;
  /** A clip's source has just started. */
  onStart?: (clipId: string) => void;
}

export interface PlayClipOptions {
  readonly limitMs?: number | null;
  readonly rate?: number;
}

/** JavaScript's truth for a number: null, 0 and NaN are false. */
const truthy = (value: number | null | undefined): value is number =>
  value !== null && value !== undefined && value !== 0 && !Number.isNaN(value);

export function assertRate(rate: number): void {
  if (!Number.isFinite(rate) || rate <= 0) {
    throw new RangeError('rate must be finite and positive');
  }
}

export class SoundCore {
  /** The clips ready to play (juego.js: CLIPS). */
  readonly clips = new Map<string, GraphClip>();

  private readonly random: () => number;
  private readonly startTimer: StartTimer;
  private graph: AudioGraph | null = null;
  private masterGain: GainH | null = null;
  private isMuted = false;
  private noiseBuffer: AudioBufferH | null = null;
  private rain: BufferSourceH | null = null;
  private readonly live = new Map<BufferSourceH, (played: boolean) => void>();

  constructor(
    private readonly make: () => AudioGraph,
    private readonly options: SoundCoreOptions = {},
  ) {
    this.random = options.random ?? Math.random;
    this.startTimer = options.startTimer ?? startTimeout;
  }

  /** The context, if it has been made. */
  get context(): AudioGraph | null {
    return this.graph;
  }

  // juego.js: ac
  ac(): AudioGraph {
    return (this.graph ??= this.make());
  }

  /** The master gain, if made (every clip, the thunder and the rain go through it). */
  get master(): GainH | null {
    return this.masterGain;
  }

  get muted(): boolean {
    return this.isMuted;
  }

  // juego.js line 417, the sound button: muted=!muted; if(master) master.gain.value = muted?0:1
  set muted(muted: boolean) {
    this.isMuted = muted;
    this.masterGain?.gain.set(muted ? 0 : 1);
  }

  /** The rain's source while it plays (juego.js: RAIN). */
  get rainSource(): BufferSourceH | null {
    return this.rain;
  }

  /** How many clips are playing (juego.js: speaking). */
  get speaking(): number {
    return this.live.size;
  }

  // juego.js: out
  out(): GainH {
    const a = this.ac();
    let gain = this.masterGain;
    if (gain === null) {
      gain = this.masterGain = a.createGain();
      gain.connect(a.destination);
    }
    gain.gain.set(this.isMuted ? 0 : 1);
    return gain;
  }

  // juego.js: tone(f0, at, dur, type, vol, f1). Straight to the speaker, not through the master gain.
  tone(
    f0: number,
    at: number,
    dur: number,
    type: string | null,
    vol: number | null,
    f1: number | null,
  ): void {
    if (this.isMuted) return;
    try {
      const a = this.ac();
      const t = a.currentTime + at;
      const o = a.createOscillator();
      const g = a.createGain();
      o.setType(type === null || type === '' ? 'square' : type);
      o.frequency.setValueAtTime(f0, t);
      if (truthy(f1)) o.frequency.exponentialRampToValueAtTime(f1, t + dur);
      g.gain.setValueAtTime(truthy(vol) ? vol : 0.05, t);
      g.gain.exponentialRampToValueAtTime(0.0008, t + dur);
      o.connect(g);
      g.connect(a.destination);
      o.start(t);
      o.stop(t + dur + 0.02);
    } catch {
      // juego.js: a made sound that cannot be made is left out
    }
  }

  // juego.js: noise. Two seconds of white noise, made once.
  noise(): AudioBufferH {
    const a = this.ac();
    let buffer = this.noiseBuffer;
    if (buffer === null) {
      buffer = this.noiseBuffer = a.createBuffer(1, Math.trunc(a.sampleRate * 2), a.sampleRate);
      const data = new Float32Array(buffer.length);
      for (let i = 0; i < data.length; i++) data[i] = this.random() * 2 - 1;
      buffer.fill(0, data);
    }
    return buffer;
  }

  // juego.js: SFX.trueno(v)
  trueno(volume: number | null = null): void {
    try {
      const a = this.ac();
      const s = a.createBufferSource();
      const f = a.createBiquadFilter();
      const g = a.createGain();
      const t = a.currentTime;
      s.setBuffer(this.noise());
      f.setType('lowpass');
      f.frequency.setValueAtTime(900, t);
      f.frequency.exponentialRampToValueAtTime(70, t + 1.3);
      g.gain.setValueAtTime((truthy(volume) ? volume : 1) * 0.5, t);
      g.gain.exponentialRampToValueAtTime(0.001, t + 1.5);
      s.connect(f);
      f.connect(g);
      g.connect(this.out());
      s.start(t);
      s.stop(t + 1.6);
    } catch {
      // as above
    }
  }

  // juego.js: SFX.lluvia
  lluvia(): void {
    try {
      if (this.rain !== null) return;
      const a = this.ac();
      const s = a.createBufferSource();
      const f = a.createBiquadFilter();
      const g = a.createGain();
      s.setBuffer(this.noise());
      s.setLoop(true);
      f.setType('highpass');
      f.frequency.set(1800);
      g.gain.set(0.03);
      s.connect(f);
      f.connect(g);
      g.connect(this.out());
      s.start();
      this.rain = s;
    } catch {
      // as above
    }
  }

  // juego.js: SFX.calla
  calla(): void {
    try {
      this.rain?.stop();
    } catch {
      // already stopped
    }
    this.rain = null;
  }

  // juego.js: playClip. `limitMs` is the time limit juego.js gives every clip after a speaking
  // turn (HAB.guard); here the caller says it. At the limit the clip is stopped and gives false.
  playClip(id: string, { limitMs = null, rate = 1 }: PlayClipOptions = {}): Promise<boolean> {
    assertRate(rate);
    const clip = this.clips.get(id);
    if (clip === undefined) return Promise.resolve(false);
    let s: BufferSourceH;
    try {
      s = this.ac().createBufferSource();
    } catch {
      return Promise.resolve(false);
    }
    const result = deferred<boolean>();
    let cancelLimit: (() => void) | null = null;
    let done = false;
    const end = (played: boolean): void => {
      if (done) return;
      done = true;
      cancelLimit?.();
      this.live.delete(s);
      result.resolve(played);
    };

    try {
      s.setBuffer(clip.buf);
      if (rate !== 1) s.playbackRate.set(rate);
      s.connect(this.out());
      this.live.set(s, end);
      s.setOnEnded(() => {
        end(true);
      });
      s.start(0, clip.t0, Math.max(0.05, clip.t1 - clip.t0));
    } catch {
      // a source that cannot start gives false once and leaves only itself: the others play on
      try {
        s.setOnEnded(null);
      } catch {
        // nothing to clear
      }
      try {
        s.stop();
      } catch {
        // never started
      }
      end(false);
      return result.promise;
    }
    if (limitMs !== null) {
      cancelLimit = this.startTimer(limitMs, () => {
        try {
          s.stop();
        } catch {
          // already stopped
        }
        end(false);
      });
    }
    this.options.onStart?.(id);
    return result.promise;
  }

  // juego.js: hush. Every clip playing stops and gives false.
  hush(): void {
    for (const [source, end] of [...this.live]) {
      try {
        source.stop();
      } catch {
        // already stopped
      }
      end(false);
    }
  }
}
