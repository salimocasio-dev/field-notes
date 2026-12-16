// clip_player_resilience_test.dart (GraphClipPlayer) and sound_test.dart (preload, rate).
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { ClipInfo } from '@coqui/contracts';
import { fetchBytes, GraphClipPlayer, type GraphClipPlayerOptions } from '../src/audio/clip-player';
import { SoundCore } from '../src/audio/sound-core';
import { BASE, clip, drive, FakeGraph } from './audio-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const CLIPS: Record<string, ClipInfo> = {
  a: clip('a', 500, 1500),
  whole: clip('whole', 0, 0),
  bad: clip('bad'),
};

function player(overrides: Partial<GraphClipPlayerOptions> = {}, graph = new FakeGraph()) {
  const fetched: string[] = [];
  const core = new SoundCore(() => graph);
  const made = new GraphClipPlayer({
    core,
    clipInfo: (id) => CLIPS[id] ?? null,
    base: BASE,
    fetchBytes: (url) => {
      fetched.push(url);
      return url.includes('bad')
        ? Promise.reject(new Error('offline'))
        : Promise.resolve(new Uint8Array([1]));
    },
    ...overrides,
  });
  return { player: made, graph, core, fetched };
}

describe('preload', () => {
  it('fetches and decodes each clip once, from base + url', async () => {
    const { player: p, fetched } = player();
    expect(await p.preload(['a', 'a', 'whole'])).toEqual([]);
    expect(await p.preload(['a'])).toEqual([]);
    expect(fetched).toEqual([`${BASE}audio/a.mp3`, `${BASE}audio/whole.mp3`]);
  });

  it('reports unknown and failed clips in order, and a retry tries again', async () => {
    const { player: p, fetched } = player();
    expect(await p.preload(['bad', 'a', 'none', 'bad'])).toEqual(['bad', 'none']);
    await p.preload(['bad']);
    expect(fetched.filter((u) => u.includes('bad'))).toHaveLength(2);
  });

  it('reports a clip that does not decode', async () => {
    const graph = new FakeGraph();
    graph.decode = () => Promise.reject(new Error('not audio'));
    const { player: p } = player({}, graph);
    expect(await p.preload(['a'])).toEqual(['a']);
  });
});

describe('every play finishes', () => {
  it('a whole-file clip (marks 0, 0) plays its decoded duration', async () => {
    const { player: p, graph } = player();
    expect(await drive(p.play('whole'))).toBe(true);
    expect(graph.sources[0]?.starts).toEqual([[0, 0, 2]]);
  });

  it('plays at a rate, and refuses a bad one', async () => {
    const { player: p, graph } = player();
    expect(await drive(p.playAtRate('a', { rate: 0.75 }))).toBe(true);
    expect(graph.sources[0]?.rate).toBe(0.75);
    await expect(p.playAtRate('a', { rate: Number.NaN })).rejects.toThrow(RangeError);
    await expect(p.playAtRate('a', { rate: -1 })).rejects.toThrow(RangeError);
  });

  it('an "ended" that never comes: false at the length at its rate plus the slack', async () => {
    const graph = new FakeGraph();
    graph.state = 'suspended';
    const { player: p } = player({}, graph);
    let played: boolean | null = null;
    void p.playAtRate('a', { rate: 0.5 }).then((v) => (played = v));
    await vi.advanceTimersByTimeAsync(4999);
    expect(played).toBeNull();
    await vi.advanceTimersByTimeAsync(1);
    expect(played).toBe(false);
  });

  it('a shorter limit is kept as it is', async () => {
    const graph = new FakeGraph();
    graph.state = 'suspended';
    const { player: p } = player({}, graph);
    const started = Date.now();
    expect(await drive(p.play('a', 100))).toBe(false);
    expect(Date.now() - started).toBeLessThan(200);
  });

  it('a whole file of unknown length gives up at the 60 s cap', async () => {
    const graph = new FakeGraph();
    graph.state = 'suspended';
    graph.duration = Number.POSITIVE_INFINITY;
    const { player: p } = player({}, graph);
    let played: boolean | null = null;
    void p.play('whole').then((v) => (played = v));
    await vi.advanceTimersByTimeAsync(59_999);
    expect(played).toBeNull();
    await vi.advanceTimersByTimeAsync(1);
    expect(played).toBe(false);
  });

  it('a fetch that never answers: false within the load timeout', async () => {
    const { player: p } = player({ fetchBytes: () => new Promise<never>(() => undefined) });
    const preload = p.preload(['a']);
    await vi.advanceTimersByTimeAsync(15_000);
    expect(await preload).toEqual(['a']);
  });

  it('a late load cannot replace the buffer of a retry', async () => {
    const graph = new FakeGraph();
    const answers: ((bytes: Uint8Array) => void)[] = [];
    let decoded = 0;
    graph.decode = () => Promise.resolve(graph.buffer(++decoded));
    const { player: p, core } = player(
      { fetchBytes: () => new Promise((resolve) => answers.push(resolve)) },
      graph,
    );
    const first = p.load('a');
    await vi.advanceTimersByTimeAsync(15_000);
    expect(await first).toBeNull();
    const retry = p.load('a');
    answers[1]?.(new Uint8Array([2]));
    await drive(retry);
    const kept = core.clips.get('a')?.buf;
    answers[0]?.(new Uint8Array([1]));
    await vi.advanceTimersByTimeAsync(10);
    expect(core.clips.get('a')?.buf).toBe(kept);
  });

  it('stop before the load ends: false, and it never starts', async () => {
    const { player: p, graph } = player();
    const played = p.play('a');
    await p.stop();
    expect(await played).toBe(false);
    expect(graph.sources).toHaveLength(0);
  });

  it('a play started after stop on the same pending load still plays', async () => {
    const { player: p, fetched } = player();
    const first = p.play('a');
    await p.stop();
    const second = p.play('a');
    expect(await first).toBe(false);
    expect(await drive(second)).toBe(true);
    expect(fetched).toHaveLength(1);
  });

  it('an unknown clip and an offline fetch are false at once', async () => {
    const { player: p } = player();
    expect(await p.play('none')).toBe(false);
    expect(await p.play('bad')).toBe(false);
  });
});

describe('the rest of the ClipPlayer', () => {
  it('unlock resumes the context; only rain loops; muting reaches the core', async () => {
    const onUnlock = vi.fn();
    const { player: p, graph, core } = player({ onUnlock });
    await p.unlock();
    expect(onUnlock).toHaveBeenCalledOnce();
    expect(graph.resumes).toBe(1);
    p.loop('wind', true);
    expect(graph.sources).toHaveLength(0);
    p.loop('rain', true);
    expect(graph.sources).toHaveLength(1);
    p.loop('rain', false);
    p.muted = true;
    expect(core.muted).toBe(true);
    expect(p.muted).toBe(true);
    p.muted = false;
    p.tone(200);
    p.noiseBurst();
    expect(graph.log).toContain('osc.type=square');
  });

  it('the default fetch rejects an HTTP error', async () => {
    vi.stubGlobal('fetch', () => Promise.resolve({ ok: false, status: 404 }));
    await expect(fetchBytes(`${BASE}x.mp3`)).rejects.toThrow('HTTP 404');
  });
});
