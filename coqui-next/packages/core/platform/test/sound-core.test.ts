// sound_test.dart: the made sounds' calls, clips, muting.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SoundCore } from '../src/audio/sound-core';
import { drive, FakeGraph } from './audio-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const core = (graph = new FakeGraph(), onStart?: (id: string) => void) => {
  const made = new SoundCore(() => graph, { random: () => 0.5, ...(onStart ? { onStart } : {}) });
  made.clips.set('a', { buf: graph.buffer(2), t0: 0.5, t1: 1.5 });
  made.clips.set('b', { buf: graph.buffer(2), t0: 0, t1: 0.01 });
  return made;
};

describe('made sounds', () => {
  it('tone with juego.js defaults, straight to the speaker', () => {
    const graph = new FakeGraph();
    core(graph).tone(440, 0, 0.1, null, 0, 0);
    expect(graph.log).toEqual([
      'oscillator',
      'gain',
      'osc.type=square',
      'osc.frequency.set(440,0)',
      'gain.set(0.05,0)',
      'gain.ramp(0.0008,0.1)',
      'osc.start(0)',
      'osc.stop(0.12000000000000001)',
    ]);
  });

  it('thunder goes through a falling lowpass and the master gain', () => {
    const graph = new FakeGraph();
    core(graph).trueno(0.6);
    expect(graph.log).toContain('biquad.type=lowpass');
    expect(graph.log).toContain('biquad.frequency.set(900,0)');
    expect(graph.log).toContain('biquad.frequency.ramp(70,1.3)');
    expect(graph.log).toContain('gain.set(0.3,0)');
    expect(graph.sources[0]?.starts).toHaveLength(1);
  });

  it('one noise buffer for the thunder and the rain; the rain starts once', () => {
    const graph = new FakeGraph();
    const c = core(graph);
    c.trueno();
    c.lluvia();
    c.lluvia();
    expect(graph.log.filter((l) => l.startsWith('buffer('))).toEqual(['buffer(200)']);
    expect(graph.sources).toHaveLength(2);
    expect(graph.sources[1]?.loop).toBe(true);
    c.calla();
    expect(graph.sources[1]?.stopped).toBe(true);
    expect(c.rainSource).toBeNull();
    c.calla();
  });

  it('muted: no tones, the master gain at 0', () => {
    const graph = new FakeGraph();
    const c = core(graph);
    c.muted = true;
    c.tone(440, 0, 0.1, 'sine', 0.1, null);
    expect(graph.log).toEqual([]);
    c.trueno();
    expect(graph.log).toContain('gain=0');
    c.muted = false;
    expect(graph.log.at(-1)).toBe('gain=1');
  });
});

describe('clips', () => {
  it('plays from the start mark to the end mark, true at its end', async () => {
    const graph = new FakeGraph();
    const started: string[] = [];
    const c = core(graph, (id) => started.push(id));
    const played = c.playClip('a');
    expect(c.speaking).toBe(1);
    expect(graph.sources[0]?.starts).toEqual([[0, 0.5, 1]]);
    expect(started).toEqual(['a']);
    expect(await drive(played)).toBe(true);
    expect(c.speaking).toBe(0);
  });

  it('a clip shorter than 50 ms plays 50 ms', () => {
    const graph = new FakeGraph();
    void core(graph).playClip('b');
    expect(graph.sources[0]?.starts).toEqual([[0, 0, 0.05]]);
  });

  it('hush stops every clip with false', async () => {
    const c = core();
    const first = c.playClip('a');
    const second = c.playClip('a');
    c.hush();
    expect(await first).toBe(false);
    expect(await second).toBe(false);
  });

  it('at the limit the clip is stopped and gives false', async () => {
    const graph = new FakeGraph();
    const played = core(graph).playClip('a', { limitMs: 100 });
    expect(await drive(played)).toBe(false);
    expect(graph.sources[0]?.stopped).toBe(true);
  });

  it('an unknown clip gives false and makes nothing; a bad rate is refused', async () => {
    const graph = new FakeGraph();
    const c = core(graph);
    expect(await c.playClip('nope')).toBe(false);
    expect(() => c.playClip('a', { rate: 0 })).toThrow(RangeError);
    expect(graph.sources).toHaveLength(0);
  });

  it('a source whose start throws gives false once and leaves the other playing', async () => {
    const graph = new FakeGraph();
    const c = core(graph);
    const first = c.playClip('a');
    const make = graph.createBufferSource.bind(graph);
    graph.createBufferSource = () => {
      const source = make();
      source.start = () => {
        throw new Error('cannot start');
      };
      return source;
    };
    expect(await c.playClip('a')).toBe(false);
    expect(await drive(first)).toBe(true);
  });
});
