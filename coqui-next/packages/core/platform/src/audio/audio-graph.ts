// The part of Web Audio that the sound code uses, and nothing more (graph.dart), and the
// browser's own Web Audio behind it (web_audio_graph.dart). Tests pass their own graph.

export interface AudioNodeH {
  connect(to: AudioNodeH): void;
}

export interface ParamH {
  set(value: number): void;
  setValueAtTime(value: number, time: number): void;
  exponentialRampToValueAtTime(value: number, time: number): void;
}

export interface OscillatorH extends AudioNodeH {
  setType(type: string): void;
  readonly frequency: ParamH;
  start(when: number): void;
  stop(when: number): void;
}

export interface GainH extends AudioNodeH {
  readonly gain: ParamH;
}

export interface BiquadH extends AudioNodeH {
  setType(type: string): void;
  readonly frequency: ParamH;
}

export interface AudioBufferH {
  /** Seconds. */
  readonly duration: number;
  readonly sampleRate: number;
  readonly length: number;
  /** Writes `data` into channel `channel`. */
  fill(channel: number, data: Float32Array<ArrayBuffer>): void;
}

export interface BufferSourceH extends AudioNodeH {
  setBuffer(buffer: AudioBufferH): void;
  setLoop(loop: boolean): void;
  readonly playbackRate: ParamH;
  /** The source's "ended" event. */
  setOnEnded(listener: (() => void) | null): void;
  /** Only the arguments given are passed on. */
  start(when?: number, offset?: number, duration?: number): void;
  stop(when?: number): void;
}

export interface AudioGraph {
  /** The context's clock, in s. */
  readonly currentTime: number;
  readonly sampleRate: number;
  /** `suspended`, `running`, `closed` or (Safari) `interrupted`. */
  readonly state: string;
  readonly destination: AudioNodeH;
  createOscillator(): OscillatorH;
  createGain(): GainH;
  createBiquadFilter(): BiquadH;
  createBufferSource(): BufferSourceH;
  createBuffer(channels: number, length: number, rate: number): AudioBufferH;
  /** Decodes a whole file (mp3). The bytes are copied first. */
  decodeAudioData(bytes: Uint8Array): Promise<AudioBufferH>;
  resume(): Promise<void>;
}

// web_audio_graph.dart: WebNode
class WebNode<N extends AudioNode> implements AudioNodeH {
  constructor(readonly node: N) {}

  connect(to: AudioNodeH): void {
    this.node.connect((to as AudioNodeH & { readonly node: AudioNode }).node);
  }
}

// web_audio_graph.dart: _Param
const webParam = (param: AudioParam): ParamH => ({
  set: (value) => {
    param.value = value;
  },
  setValueAtTime: (value, time) => {
    param.setValueAtTime(value, time);
  },
  exponentialRampToValueAtTime: (value, time) => {
    param.exponentialRampToValueAtTime(value, time);
  },
});

// web_audio_graph.dart: _Osc
class WebOscillator extends WebNode<OscillatorNode> implements OscillatorH {
  readonly frequency: ParamH;

  constructor(node: OscillatorNode) {
    super(node);
    this.frequency = webParam(node.frequency);
  }

  setType(type: string): void {
    this.node.type = type as OscillatorType;
  }

  start(when: number): void {
    this.node.start(when);
  }

  stop(when: number): void {
    this.node.stop(when);
  }
}

// web_audio_graph.dart: WebGain
class WebGain extends WebNode<GainNode> implements GainH {
  readonly gain: ParamH;

  constructor(node: GainNode) {
    super(node);
    this.gain = webParam(node.gain);
  }
}

// web_audio_graph.dart: _Biquad
class WebBiquad extends WebNode<BiquadFilterNode> implements BiquadH {
  readonly frequency: ParamH;

  constructor(node: BiquadFilterNode) {
    super(node);
    this.frequency = webParam(node.frequency);
  }

  setType(type: string): void {
    this.node.type = type as BiquadFilterType;
  }
}

// web_audio_graph.dart: WebBuffer
class WebBuffer implements AudioBufferH {
  constructor(readonly buffer: AudioBuffer) {}

  get duration(): number {
    return this.buffer.duration;
  }

  get sampleRate(): number {
    return this.buffer.sampleRate;
  }

  get length(): number {
    return this.buffer.length;
  }

  fill(channel: number, data: Float32Array<ArrayBuffer>): void {
    this.buffer.copyToChannel(data, channel);
  }
}

// web_audio_graph.dart: _Source
class WebSource extends WebNode<AudioBufferSourceNode> implements BufferSourceH {
  readonly playbackRate: ParamH;

  constructor(node: AudioBufferSourceNode) {
    super(node);
    this.playbackRate = webParam(node.playbackRate);
  }

  setBuffer(buffer: AudioBufferH): void {
    this.node.buffer = (buffer as AudioBufferH & { readonly buffer: AudioBuffer }).buffer;
  }

  setLoop(loop: boolean): void {
    this.node.loop = loop;
  }

  setOnEnded(listener: (() => void) | null): void {
    this.node.onended =
      listener === null
        ? null
        : () => {
            listener();
          };
  }

  start(when?: number, offset?: number, duration?: number): void {
    if (when === undefined) this.node.start();
    else if (offset === undefined) this.node.start(when);
    else if (duration === undefined) this.node.start(when, offset);
    else this.node.start(when, offset, duration);
  }

  stop(when?: number): void {
    if (when === undefined) this.node.stop();
    else this.node.stop(when);
  }
}

// juego.js: new (window.AudioContext || window.webkitAudioContext)()
function browserContext(): AudioContext {
  const scope = globalThis as {
    AudioContext?: typeof AudioContext;
    webkitAudioContext?: typeof AudioContext;
  };
  const Make = scope.AudioContext ?? scope.webkitAudioContext;
  if (Make === undefined) throw new Error('no AudioContext');
  return new Make();
}

// web_audio_graph.dart: WebAudioGraph
export function createWebAudioGraph(makeContext: () => AudioContext = browserContext): AudioGraph {
  const context = makeContext();
  const destination = new WebNode(context.destination);
  return {
    get currentTime() {
      return context.currentTime;
    },
    get sampleRate() {
      return context.sampleRate;
    },
    get state() {
      return context.state;
    },
    destination,
    createOscillator: () => new WebOscillator(context.createOscillator()),
    createGain: () => new WebGain(context.createGain()),
    createBiquadFilter: () => new WebBiquad(context.createBiquadFilter()),
    createBufferSource: () => new WebSource(context.createBufferSource()),
    createBuffer: (channels, length, rate) =>
      new WebBuffer(context.createBuffer(channels, length, rate)),
    // decodeAudioData takes the ArrayBuffer away: give it a copy.
    decodeAudioData: async (bytes) =>
      new WebBuffer(await context.decodeAudioData(new Uint8Array(bytes).buffer)),
    resume: () => context.resume(),
  };
}
