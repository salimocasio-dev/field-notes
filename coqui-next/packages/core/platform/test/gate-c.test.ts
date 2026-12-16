// Gate C (the audio and mic torture test) and Gate D0 (nothing leaves the app but the clips), on
// fakes. No test here reaches any network.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fetchBytes } from '../src/audio/clip-player';
import { runGateCTorture, type GateCReport } from '../src/index';
import { BASE, drive, pause } from './audio-fakes';
import { harness } from './audio-harness';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const run = (h: ReturnType<typeof harness>, cycles = 20): Promise<GateCReport> =>
  drive(
    runGateCTorture(h.coordinator, {
      clipId: 'c1',
      locale: 'es-US',
      now: () => Date.now(),
      wait: pause,
      cycles,
    }),
  );

describe('Gate C', () => {
  it('passes 20 cycles with late callbacks injected, and Gate D0 holds', async () => {
    const requests: string[] = [];
    let sockets = 0;
    vi.stubGlobal('fetch', (url: string) => {
      requests.push(url);
      return Promise.resolve({
        ok: true,
        status: 200,
        arrayBuffer: () => Promise.resolve(new ArrayBuffer(4)),
      });
    });
    vi.stubGlobal(
      'WebSocket',
      class {
        readonly opened = ++sockets;
      },
    );
    // the default fetch, so the one stubbed above is what is measured
    const h = harness({ fetchBytes });

    // late native callbacks of sessions and texts that are over, in every cycle
    const listen = h.speech.listen.bind(h.speech);
    h.speech.listen = (call) => {
      const previous = h.speech.listens.at(-1)?.sessionId;
      if (previous !== undefined) {
        setTimeout(() => {
          h.speech.status(previous, 'listening');
          h.speech.result(previous, ['stale']);
          h.speech.outcome(previous, 'error_network');
        }, 15);
      }
      return listen(call);
    };
    const speak = h.voice.speak.bind(h.voice);
    h.voice.speak = (call) => {
      setTimeout(() => {
        h.voice.done(call.id - 1, false);
      }, 20);
      return speak(call);
    };

    const report = await run(h);
    // the numbers of this run, for the pull request
    process.stdout.write(`gate-c ${JSON.stringify(report)} prompts=${String(h.permissions.prompts)}\n`);

    expect(report.failures).toEqual([]);
    expect(report.cycles).toBe(20);
    expect(report.leakedMicTracks).toBe(0);
    expect(report.permissionPrompts).toBeLessThanOrEqual(1);
    expect(h.permissions.prompts).toBeLessThanOrEqual(1);
    expect(report.maxRecoveryMs).toBeLessThanOrEqual(1000);
    expect(report.staleDropped).toBeGreaterThan(0);
    expect(h.media.tracks).toHaveLength(20);
    expect(h.media.tracks.every((t) => t.readyState === 'ended')).toBe(true);
    expect(h.speech.listens).toHaveLength(20);
    expect(h.voice.spoken).toHaveLength(20);

    // Gate D0: the only request of all 20 cycles is the clip under the base
    expect(requests).toEqual([`${BASE}audio/c1.mp3`]);
    expect(requests.every((url) => url.startsWith(BASE))).toBe(true);
    expect(sockets).toBe(0);
  });

  it('keeps recovery within a second when the session plugin never answers', async () => {
    const h = harness();
    h.session.hang = true;
    const report = await run(h, 3);
    expect(report.failures).toEqual([]);
    expect(report.maxRecoveryMs).toBeLessThanOrEqual(1000);
  });

  it('reports a refused permission as failures', async () => {
    const h = harness();
    h.permissions.refuse = true;
    const report = await run(h, 1);
    expect(report.failures.join('\n')).toContain('listening ended with permissionDenied');
    expect(report.failures.join('\n')).toContain('capture failed with not-allowed');
    expect(report.leakedMicTracks).toBe(0);
  });
});
