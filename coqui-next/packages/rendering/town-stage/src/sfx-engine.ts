const SILENCE = 0.0001;
const MASTER_LEVEL = 0.48;
const NOISE_SECONDS = 2;

interface AudioOutput {
  readonly context: AudioContext;
  readonly master: GainNode;
  readonly noise: AudioBuffer;
}

interface NoiseShape {
  readonly frequency: number;
  readonly endFrequency?: number;
  readonly resonance?: number;
  readonly attack?: number;
}

/**
 * Decoupled procedural Web Audio SFX engine for footsteps and door/tap cues.
 * Opt-in and zero external/paid audio calls.
 */
export class SfxEngine {
  #output: AudioOutput | null = null;
  #muted = false;
  #disposed = false;

  async unlock(): Promise<void> {
    if (this.#disposed || typeof globalThis.AudioContext !== 'function') return;

    try {
      if (!this.#output || this.#output.context.state === 'closed') {
        this.#output = this.#createOutput();
      }
      const { context } = this.#output;
      if (context.state !== 'running') await context.resume();
    } catch {
      // Autoplay policies or headless environments can block Web Audio.
    }
  }

  setMuted(muted: boolean): void {
    this.#muted = muted;
    if (!this.#output) return;

    const { context, master } = this.#output;
    const now = context.currentTime;
    master.gain.cancelScheduledValues(now);
    master.gain.setTargetAtTime(muted ? 0 : MASTER_LEVEL, now, 0.012);
  }

  isMuted(): boolean {
    return this.#muted;
  }

  playFootstep(): void {
    const output = this.#audibleOutput();
    if (!output) return;

    const now = output.context.currentTime;
    const pitch = 0.92 + Math.random() * 0.16;
    this.#tone(output, now, 0.085, 165 * pitch, 83 * pitch, 0.16, 'triangle');
    this.#filteredNoise(output, now, 0.068, 0.13, {
      frequency: 600 * pitch,
      endFrequency: 330 * pitch,
    });
  }

  playDoorCreak(): void {
    const output = this.#audibleOutput();
    if (!output) return;

    const now = output.context.currentTime;
    this.#filteredNoise(output, now, 0.04, 0.19, { frequency: 2600, resonance: 1.6 });
    this.#tone(output, now, 0.055, 1500, 790, 0.045, 'triangle');
    this.#filteredNoise(output, now + 0.055, 0.47, 0.15, {
      frequency: 290,
      endFrequency: 125,
      resonance: 3.2,
      attack: 0.095,
    });
    this.#tone(output, now + 0.085, 0.37, 105, 148, 0.055, 'triangle', 0.07);
  }

  playQuestChime(): void {
    const output = this.#audibleOutput();
    if (!output) return;

    const now = output.context.currentTime;
    const notes = [392, 493.88, 587.33, 783.99];
    notes.forEach((pitch, index) => {
      const start = now + index * 0.054;
      this.#tone(output, start, 0.45, pitch, pitch, 0.12, 'sine', 0.012);
      this.#tone(output, start, 0.12, pitch * 2, pitch * 2, 0.035, 'sine', 0.008);
    });
  }

  dispose(): void {
    this.#disposed = true;
    const output = this.#output;
    this.#output = null;
    if (output && output.context.state !== 'closed') {
      void output.context.close().catch(() => undefined);
    }
  }

  #createOutput(): AudioOutput {
    const context = new AudioContext();
    try {
      const master = context.createGain();
      master.gain.value = this.#muted ? 0 : MASTER_LEVEL;
      master.connect(context.destination);

      const noise = context.createBuffer(1, context.sampleRate * NOISE_SECONDS, context.sampleRate);
      const samples = noise.getChannelData(0);
      for (let index = 0; index < samples.length; index += 1) {
        samples[index] = Math.random() * 2 - 1;
      }

      return { context, master, noise };
    } catch (error: unknown) {
      void context.close().catch(() => undefined);
      throw error;
    }
  }

  #audibleOutput(): AudioOutput | null {
    if (this.#muted || this.#output?.context.state !== 'running') return null;
    return this.#output;
  }

  #tone(
    { context, master }: AudioOutput,
    start: number,
    duration: number,
    from: number,
    to: number,
    level: number,
    type: OscillatorType = 'sine',
    attack = 0.005,
  ): void {
    const oscillator = context.createOscillator();
    const envelope = this.#envelope(context, start, duration, attack, level);
    oscillator.type = type;
    oscillator.frequency.setValueAtTime(from, start);
    oscillator.frequency.exponentialRampToValueAtTime(to, start + duration);
    oscillator.connect(envelope);
    envelope.connect(master);
    oscillator.onended = () => {
      oscillator.disconnect();
      envelope.disconnect();
    };
    oscillator.start(start);
    oscillator.stop(start + duration);
  }

  #filteredNoise(
    { context, master, noise }: AudioOutput,
    start: number,
    duration: number,
    level: number,
    shape: NoiseShape,
  ): void {
    const source = context.createBufferSource();
    const filter = context.createBiquadFilter();
    const envelope = this.#envelope(context, start, duration, shape.attack ?? 0.005, level);
    source.buffer = noise;
    filter.type = 'bandpass';
    filter.Q.value = shape.resonance ?? 0.85;
    filter.frequency.setValueAtTime(shape.frequency, start);
    if (shape.endFrequency !== undefined) {
      filter.frequency.exponentialRampToValueAtTime(shape.endFrequency, start + duration);
    }
    source.connect(filter);
    filter.connect(envelope);
    envelope.connect(master);
    source.onended = () => {
      source.disconnect();
      filter.disconnect();
      envelope.disconnect();
    };
    source.start(start, Math.random() * Math.max(0.01, noise.duration - duration), duration);
  }

  #envelope(
    context: AudioContext,
    start: number,
    duration: number,
    attack: number,
    level: number,
  ): GainNode {
    const envelope = context.createGain();
    envelope.gain.setValueAtTime(SILENCE, start);
    envelope.gain.linearRampToValueAtTime(level, start + attack);
    envelope.gain.exponentialRampToValueAtTime(SILENCE, start + duration);
    return envelope;
  }
}
