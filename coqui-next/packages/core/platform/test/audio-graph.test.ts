// The browser's Web Audio behind the AudioGraph, on a minimal context.
import { describe, expect, it } from 'vitest';
import { createWebAudioGraph } from '../src/audio/audio-graph';

function context() {
  const calls: unknown[][] = [];
  const log =
    (name: string) =>
    (...args: unknown[]) => {
      calls.push([name, ...args]);
    };
  const param = (name: string) => ({
    value: 0,
    setValueAtTime: log(`${name}.set`),
    exponentialRampToValueAtTime: log(`${name}.ramp`),
  });
  const node = <T extends object>(extra: T) => ({ connect: log('connect'), ...extra });
  const source = node({
    playbackRate: param('rate'),
    buffer: null as object | null,
    loop: false,
    onended: null as (() => void) | null,
    start: log('source.start'),
    stop: log('source.stop'),
  });
  const oscillator = node({ frequency: param('f'), type: '', start: log('osc.start'), stop: log('osc.stop') });
  const gain = node({ gain: param('g') });
  const filter = node({ frequency: param('b'), type: '' });
  const buffer = { duration: 1, sampleRate: 8, length: 8, copyToChannel: log('copy') };
  const ctx = {
    currentTime: 3,
    sampleRate: 8,
    state: 'suspended',
    destination: node({}),
    createOscillator: () => oscillator,
    createGain: () => gain,
    createBiquadFilter: () => filter,
    createBufferSource: () => source,
    createBuffer: () => buffer,
    decodeAudioData: (bytes: ArrayBuffer) => {
      calls.push(['decode', bytes]);
      return Promise.resolve(buffer);
    },
    resume: () => {
      ctx.state = 'running';
      return Promise.resolve();
    },
  };
  return { ctx, calls, source, oscillator, gain, filter, buffer };
}

describe('the Web Audio graph', () => {
  it('passes every call straight through', async () => {
    const c = context();
    const graph = createWebAudioGraph(() => c.ctx as unknown as AudioContext);
    expect([graph.currentTime, graph.sampleRate, graph.state]).toEqual([3, 8, 'suspended']);
    await graph.resume();
    expect(graph.state).toBe('running');

    const o = graph.createOscillator();
    const g = graph.createGain();
    const f = graph.createBiquadFilter();
    o.setType('sine');
    f.setType('lowpass');
    o.frequency.setValueAtTime(1, 2);
    g.gain.exponentialRampToValueAtTime(3, 4);
    g.gain.set(0.5);
    o.connect(g);
    g.connect(graph.destination);
    o.start(1);
    o.stop(2);
    expect([c.oscillator.type, c.filter.type, c.gain.gain.value]).toEqual(['sine', 'lowpass', 0.5]);

    const s = graph.createBufferSource();
    const b = graph.createBuffer(1, 8, 8);
    b.fill(0, new Float32Array(8));
    expect([b.duration, b.sampleRate, b.length]).toEqual([1, 8, 8]);
    s.setBuffer(b);
    s.setLoop(true);
    let ended = 0;
    s.setOnEnded(() => ended++);
    c.source.onended?.();
    s.setOnEnded(null);
    expect([c.source.buffer, c.source.loop, c.source.onended, ended]).toEqual([c.buffer, true, null, 1]);
    c.calls.length = 0;
    s.start();
    s.start(1);
    s.start(1, 2);
    s.start(1, 2, 3);
    s.stop();
    s.stop(5);
    expect(c.calls).toEqual([
      ['source.start'],
      ['source.start', 1],
      ['source.start', 1, 2],
      ['source.start', 1, 2, 3],
      ['source.stop'],
      ['source.stop', 5],
    ]);
  });

  it('decodes a copy of the bytes', async () => {
    const c = context();
    const graph = createWebAudioGraph(() => c.ctx as unknown as AudioContext);
    const bytes = new Uint8Array([9, 8, 7, 6]).subarray(1, 3);
    await graph.decodeAudioData(bytes);
    const passed = c.calls.at(-1)?.[1] as ArrayBuffer;
    expect([...new Uint8Array(passed)]).toEqual([8, 7]);
    expect(passed).not.toBe(bytes.buffer);
  });

  it('fails without an AudioContext', () => {
    expect(() => createWebAudioGraph()).toThrow('no AudioContext');
  });
});
