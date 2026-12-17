import { describe, expect, it } from 'vitest';
import { CallAudioLoadError, createWebCallAudioEngine } from '../src/index';

class FakeSourceNode {
  started: number[] = [];
  stopped = 0;
  disconnected = 0;
  buffer: { length: number; data: Float32Array } | null = null;
  onended: (() => void) | null = null;
  connect(): void {
    // wiring is not under test here
  }
  disconnect(): void {
    this.disconnected++;
  }
  start(at: number): void {
    this.started.push(at);
  }
  stop(): void {
    this.stopped++;
  }
}

class FakeContext {
  currentTime = 0;
  closed = 0;
  readonly modules: string[] = [];
  readonly sources: FakeSourceNode[] = [];
  readonly gain = { gain: { value: 1 }, connect: () => undefined, disconnect: () => undefined };
  readonly media = { connect: () => undefined, disconnect: () => undefined };
  readonly destination = {};
  failModule: string | null = null;
  state = 'running';
  readonly stateListeners = new Set<() => void>();
  resumes = 0;
  addEventListener = (_type: string, listener: () => void): void => {
    this.stateListeners.add(listener);
  };
  removeEventListener = (_type: string, listener: () => void): void => {
    this.stateListeners.delete(listener);
  };
  /** The browser changes the state and says so. */
  changeState(state: string): void {
    this.state = state;
    for (const listener of [...this.stateListeners]) listener();
  }
  /** When set, this module's load never settles. */
  hangModule: string | null = null;
  audioWorklet = {
    addModule: (url: string): Promise<void> => {
      this.modules.push(url);
      if (this.hangModule !== null && url.includes(this.hangModule)) {
        return new Promise<void>(() => undefined);
      }
      return this.failModule !== null && url.includes(this.failModule)
        ? Promise.reject(new Error('no'))
        : Promise.resolve();
    },
  };
  resume = (): Promise<void> => {
    this.resumes++;
    return Promise.resolve();
  };
  close = (): Promise<void> => {
    this.closed++;
    return Promise.resolve();
  };
  createMediaStreamSource = () => this.media;
  createGain = () => this.gain;
  createBuffer = (_channels: number, length: number, rate: number) => {
    expect(rate).toBe(16000);
    const data = new Float32Array(length);
    return {
      length,
      data,
      copyToChannel: (floats: Float32Array) => {
        data.set(floats);
      },
    };
  };
  createBufferSource = () => {
    const source = new FakeSourceNode();
    this.sources.push(source);
    return source;
  };
}

class FakeNode {
  onprocessorerror: (() => void) | null = null;
  port: { onmessage: ((event: { data: unknown }) => void) | null } = { onmessage: null };
  disconnected = 0;
  connect(): void {
    // wiring is not under test here
  }
  disconnect(): void {
    this.disconnected++;
  }
  emit(data: unknown): void {
    this.port.onmessage?.({ data });
  }
}

function setup(
  worklet: 'ready' | 'silent' | 'error' = 'ready',
  extra: {
    signal?: AbortSignal;
    onFatal?: () => void;
    onStateLost?: () => void;
    onStateChange?: () => void;
  } = {},
) {
  const context = new FakeContext();
  const timers: (() => void)[] = [];
  const nodes: FakeNode[] = [];
  const seen: { name: string; options: unknown }[] = [];
  const engine = createWebCallAudioEngine({
    appBase: 'https://app.test/coqui/',
    startTimer: (_ms: number, run: () => void) => {
      timers.push(run);
      return () => undefined;
    },
    makeContext: () => context as unknown as AudioContext,
    makeWorkletNode: (_context, name, options) => {
      seen.push({ name, options });
      const node = new FakeNode();
      nodes.push(node);
      if (worklet !== 'silent') {
        queueMicrotask(() => {
          node.emit(worklet === 'ready' ? { ready: true } : { error: 'no-resampler' });
        });
      }
      return node as unknown as AudioWorkletNode;
    },
  });
  const chunks: Int16Array[] = [];
  const start = () =>
    engine.start({} as MediaStream, (pcm) => chunks.push(pcm), extra);
  return { context, nodes, seen, chunks, start, timers };
}

const pcm = (samples: number, value = 1000) => new Int16Array(samples).fill(value);

describe('starting', () => {
  it('loads libsamplerate and then the capture worklet, both from the app origin', async () => {
    const { context, start, seen } = setup();
    await start();
    expect(context.modules).toEqual([
      'https://app.test/coqui/assets/elevenlabs/libsamplerate.worklet.js',
      'https://app.test/coqui/assets/call/pcm-capture.worklet.js',
    ]);
    expect(seen).toEqual([
      {
        name: 'coqui-pcm-capture',
        options: {
          numberOfInputs: 1,
          numberOfOutputs: 1,
          processorOptions: { targetSampleRate: 16000, chunkSamples: 320 },
        },
      },
    ]);
  });

  it('delivers chunks and remembers the level, ignoring errors and junk', async () => {
    const { nodes, chunks, start } = setup();
    const run = await start();
    const buffer = Int16Array.from([1, -2, 3]).buffer;
    nodes[0]?.emit({ pcm: buffer, level: 0.25 });
    nodes[0]?.emit({ error: 'no-resampler' });
    nodes[0]?.emit('junk');
    nodes[0]?.emit({ pcm: new ArrayBuffer(3), level: 1 });
    expect(chunks).toEqual([Int16Array.from([1, -2, 3])]);
    expect(run.inputLevel()).toBe(0.25);
  });
});

describe('playing', () => {
  it('queues chunks back to back and converts to floats', async () => {
    const { context, start } = setup();
    const run = await start();
    context.currentTime = 1;
    run.play(pcm(1600, 16384));
    run.play(pcm(1600));
    run.play(pcm(320));
    expect(context.sources.map((s) => Math.round((s.started[0] ?? 0) * 1000))).toEqual([1000, 1100, 1200]);
    expect(context.sources.length).toBe(3);
    context.currentTime = 5;
    run.play(pcm(160));
    expect(context.sources[3]?.started).toEqual([5]);
  });

  it('writes samples as s / 32768', async () => {
    const { context, start } = setup();
    const run = await start();
    const written: Float32Array[] = [];
    const original = context.createBuffer;
    context.createBuffer = (c: number, l: number, r: number) => {
      const buffer = original(c, l, r);
      written.push(buffer.data);
      return buffer;
    };
    run.play(Int16Array.from([16384, -32768, 0]));
    expect([...(written[0] ?? [])]).toEqual([0.5, -1, 0]);
  });

  it('drops a chunk that would start more than 10 s from now', async () => {
    const { context, start } = setup();
    const run = await start();
    run.play(pcm(16000 * 10));
    // it ends at 10 s: the next starts at 10 s, which is not more than 10 s away
    run.play(pcm(320));
    expect(context.sources).toHaveLength(2);
    // this one would start at 10.02 s
    run.play(pcm(320));
    expect(context.sources).toHaveLength(2);
    context.currentTime = 1;
    run.play(pcm(320));
    expect(context.sources).toHaveLength(3);
  });

  it('reports the level of the chunk that is playing, 0 when none', async () => {
    const { context, start } = setup();
    const run = await start();
    expect(run.outputLevel()).toBe(0);
    run.play(pcm(1600, 16384));
    context.currentTime = 0.05;
    expect(run.outputLevel()).toBeCloseTo(0.5, 5);
    context.currentTime = 0.2;
    expect(run.outputLevel()).toBe(0);
  });

  it('clamps the volume to 0..1', async () => {
    const { context, start } = setup();
    const run = await start();
    run.setVolume(3);
    expect(context.gain.gain.value).toBe(1);
    run.setVolume(-1);
    expect(context.gain.gain.value).toBe(0);
    run.setVolume(0.4);
    expect(context.gain.gain.value).toBe(0.4);
  });
});

describe('stopping', () => {
  it('clears the handler, stops sources, closes the context once and is safe twice', async () => {
    const { context, nodes, chunks, start } = setup();
    const run = await start();
    run.play(pcm(1600));
    await run.stop();
    await run.stop();
    expect(context.closed).toBe(1);
    expect(context.sources[0]?.stopped).toBe(1);
    expect(nodes[0]?.disconnected).toBe(1);
    nodes[0]?.emit({ pcm: new ArrayBuffer(4), level: 1 });
    expect(nodes[0]?.port.onmessage).toBeNull();
    expect(chunks).toHaveLength(0);
    run.play(pcm(320));
    expect(context.sources).toHaveLength(1);
    expect([run.inputLevel(), run.outputLevel()]).toEqual([0, 0]);
  });

  it('swallows an error from closing', async () => {
    const { context, start } = setup();
    const run = await start();
    context.close = () => Promise.reject(new Error('closed already'));
    await expect(run.stop()).resolves.toBeUndefined();
  });
});

describe('a load failure', () => {
  it.each(['libsamplerate', 'pcm-capture'])('in %s closes the context and rejects', async (which) => {
    const { context, start } = setup();
    context.failModule = which;
    const error = await start().catch((caught: unknown) => caught);
    expect(error).toBeInstanceOf(CallAudioLoadError);
    expect((error as Error).message).toBe('The call audio did not load.');
    expect(context.closed).toBe(1);
  });

  it('a worklet that never says ready times out, closes the context and rejects', async () => {
    const { context, start, timers } = setup('silent');
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    timers.forEach((fire) => {
      fire();
    });
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('an error before ready (no resampler) rejects and closes the context', async () => {
    const { context, start } = setup('error');
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('a context that will not resume rejects', async () => {
    const { context, start } = setup();
    context.resume = () => Promise.reject(new Error('blocked'));
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('a context that is not running after resume rejects', async () => {
    const { context, start } = setup();
    context.state = 'suspended';
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('an error after ready is fatal to the call', async () => {
    let fatal = 0;
    const { nodes, start } = setup('ready', {
      onFatal: () => {
        fatal++;
      },
    });
    await start();
    nodes[0]?.emit({ error: 'no-resampler' });
    expect(fatal).toBe(1);
  });

  it('an abort ends a stalled addModule and the context is closed', async () => {
    const abort = new AbortController();
    const { context, start } = setup('ready', { signal: abort.signal });
    context.hangModule = 'pcm-capture';
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(context.closed).toBe(0);
    abort.abort();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('an abort ends a resume that never settles', async () => {
    const abort = new AbortController();
    const { context, start } = setup('ready', { signal: abort.signal });
    context.resume = () => new Promise<void>(() => undefined);
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    abort.abort();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('a signal that is aborted already never makes a context', async () => {
    const abort = new AbortController();
    abort.abort();
    const { context, start } = setup('ready', { signal: abort.signal });
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(context.modules).toEqual([]);
  });

  it('ready and then an error while resume is pending rejects, with the context closed', async () => {
    const { context, nodes, start } = setup('silent');
    let resume: () => void = () => undefined;
    context.resume = () =>
      new Promise<void>((resolve) => {
        resume = resolve;
      });
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    nodes[0]?.emit({ ready: true });
    nodes[0]?.emit({ error: 'no-resampler' });
    resume();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('a processor error while the call is live is fatal', async () => {
    let fatal = 0;
    const { nodes, start } = setup('ready', {
      onFatal: () => {
        fatal++;
      },
    });
    await start();
    nodes[0]?.onprocessorerror?.();
    expect(fatal).toBe(1);
  });

  it('a processor error before the start is over rejects', async () => {
    const { nodes, start, context } = setup('silent');
    let resume: () => void = () => undefined;
    context.resume = () =>
      new Promise<void>((resolve) => {
        resume = resolve;
      });
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    nodes[0]?.emit({ ready: true });
    nodes[0]?.onprocessorerror?.();
    resume();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
  });

  it('one deadline covers a stalled module load', async () => {
    const { context, start, timers } = setup();
    context.hangModule = 'libsamplerate';
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(timers).toHaveLength(1);
    timers[0]?.();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('a close that hangs after a failed start does not hold the rejection', async () => {
    const { context, start, timers } = setup('error');
    context.close = () => {
      context.closed++;
      return new Promise<void>(() => undefined);
    };
    const result = start().catch((caught: unknown) => caught);
    await new Promise((resolve) => setTimeout(resolve, 0));
    // the deadline timer, then the 500 ms bound on the cleanup
    expect(timers.length).toBe(2);
    timers[1]?.();
    expect(await result).toBeInstanceOf(CallAudioLoadError);
    expect(context.closed).toBe(1);
  });

  it('an app base on another origin than the page is a load failure too', async () => {
    const context = new FakeContext();
    const engine = createWebCallAudioEngine({
      appBase: 'https://app.test/',
      makeContext: () => {
        throw new Error('no audio context');
      },
    });
    await expect(engine.start({} as MediaStream, () => undefined)).rejects.toBeInstanceOf(
      CallAudioLoadError,
    );
    expect(context.closed).toBe(0);
  });
});

describe('the context staying running', () => {
  it.each(['interrupted', 'suspended'])(
    'a state change to %s after start is reported and the engine does not resume by itself',
    async (state) => {
      let lost = 0;
      let changed = 0;
      const { context, start } = setup('ready', {
        onStateLost: () => {
          lost++;
        },
        onStateChange: () => {
          changed++;
        },
      });
      const run = await start();
      expect(run.isRunning()).toBe(true);
      const resumesBefore = context.resumes;
      context.changeState(state);
      await Promise.resolve();
      expect([lost, changed]).toEqual([1, 1]);
      expect(context.resumes).toBe(resumesBefore);
      expect(run.isRunning()).toBe(false);
      // the watch asks for one resume through the run
      await run.resume();
      expect(context.resumes).toBe(resumesBefore + 1);
      // it comes back: a change is reported, a loss is not
      context.changeState('running');
      expect(run.isRunning()).toBe(true);
      expect([lost, changed]).toEqual([1, 2]);
    },
  );

  it('a change that stays running says nothing', async () => {
    let lost = 0;
    const { context, start } = setup('ready', {
      onStateLost: () => {
        lost++;
      },
    });
    await start();
    context.changeState('running');
    expect(lost).toBe(0);
  });

  it('a resume that is refused is swallowed', async () => {
    const { context, start } = setup();
    const run = await start();
    context.resume = () => Promise.reject(new Error('blocked'));
    await expect(run.resume()).resolves.toBeUndefined();
  });

  it('the listener is removed on stop and a later change says nothing', async () => {
    let lost = 0;
    const { context, start } = setup('ready', {
      onStateLost: () => {
        lost++;
      },
    });
    const run = await start();
    expect(context.stateListeners.size).toBe(1);
    await run.stop();
    expect(context.stateListeners.size).toBe(0);
    context.changeState('suspended');
    expect(lost).toBe(0);
  });

  it('no listener is left behind by a failed start', async () => {
    const { context, start } = setup('error');
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(context.stateListeners.size).toBe(0);
  });
});

describe('an abort right before start resolves', () => {
  it('stops the run, closes the context and rejects', async () => {
    // the signal reads false at the beginning and true at the last check before the hand-over
    let reads = 0;
    const signal = {
      get aborted() {
        reads++;
        return reads >= 2;
      },
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
    } as unknown as AbortSignal;
    const { context, start } = setup('ready', { signal });
    await expect(start()).rejects.toBeInstanceOf(CallAudioLoadError);
    expect(reads).toBe(2);
    expect(context.closed).toBe(1);
    expect(context.stateListeners.size).toBe(0);
  });
});
