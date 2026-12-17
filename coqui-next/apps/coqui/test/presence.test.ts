// @vitest-environment node
// The place a run keeps among the windows of the app, on its own, against Web Locks as the
// standard has them.
import { afterEach, describe, expect, it, vi } from 'vitest';

import { createPresence, type WindowChannel } from '../src/start/presence.ts';
import { stubWebLocks } from './web-locks.ts';

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

/** A channel that records what this window announces and lets a test announce for another. */
function channel() {
  const listeners = new Set<() => void>();
  const sent = vi.fn();
  const windows: WindowChannel = {
    announce: sent,
    listen: (listener) => {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
  };
  return {
    windows,
    sent,
    hear: () => {
      for (const listener of [...listeners]) listener();
    },
    listening: () => listeners.size,
  };
}

const flush = async (): Promise<void> => {
  for (let i = 0; i < 10; i += 1) await Promise.resolve();
};

describe('presence', () => {
  it('does nothing without Web Locks, on a phone, or without a channel', async () => {
    const order: string[] = [];
    const { windows } = channel();
    for (const presence of [
      createPresence({ windows, onStepAside: vi.fn() }),
      createPresence({ windows: undefined, onStepAside: vi.fn() }),
    ]) {
      await presence.join();
      await presence.alone(() => {
        order.push('work');
        return Promise.resolve();
      });
      presence.leave();
    }
    expect(order).toEqual(['work', 'work']);
  });

  it('holds the lock shared from join to leave, and a second one shares it', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const one = createPresence({ windows, onStepAside: vi.fn() });
    const two = createPresence({ windows, onStepAside: vi.fn() });
    await one.join();
    await two.join();
    expect(locks.holders('coqui.run')).toBe(2);
    one.leave();
    await flush();
    expect(locks.holders('coqui.run')).toBe(1);
    two.leave();
    await flush();
    expect(locks.holders('coqui.run')).toBe(0);
  });

  it('gives a place granted after leave straight back', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const other = createPresence({ windows, onStepAside: vi.fn() });
    const blocker = createPresence({ windows, onStepAside: vi.fn() });
    await blocker.join();
    // Queue an exclusive request ahead, so that the next shared one has to wait.
    let done = (): void => undefined;
    void locks.request(
      'coqui.run',
      { mode: 'exclusive' },
      () =>
        new Promise<void>((resolve) => {
          done = resolve;
        }),
    );
    const joining = other.join();
    await flush();
    other.leave();
    blocker.leave();
    await flush();
    done();
    await joining;
    await flush();
    expect(locks.holders('coqui.run')).toBe(0);
  });

  it('steps aside once per message, only while it holds a place and a request stands', async () => {
    const locks = stubWebLocks();
    const heard = channel();
    const step = vi.fn();
    const presence = createPresence({ windows: heard.windows, onStepAside: step });
    heard.hear();
    await flush();
    expect(step).not.toHaveBeenCalled();
    await presence.join();
    // Nobody waits for the place: the message is about a request that is over.
    heard.hear();
    await flush();
    expect(step).not.toHaveBeenCalled();
    // An exclusive request is queued behind this run's place.
    let done = (): void => undefined;
    void locks.request(
      'coqui.run',
      { mode: 'exclusive' },
      () =>
        new Promise<void>((resolve) => {
          done = resolve;
        }),
    );
    await flush();
    heard.hear();
    await flush();
    expect(step).toHaveBeenCalledTimes(1);
    presence.leave();
    heard.hear();
    await flush();
    expect(step).toHaveBeenCalledTimes(1);
    expect(heard.listening()).toBe(0);
    done();
    await flush();
  });

  it('runs the work alone, then takes the place back before it settles', async () => {
    const locks = stubWebLocks();
    const { windows, sent } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    await presence.join();
    const seen: number[] = [];
    const result = await presence.alone(() => {
      seen.push(locks.holders('coqui.run'));
      return Promise.resolve('done');
    });
    expect(result).toBe('done');
    // Only its own exclusive hold during the work, and its place again after.
    expect(seen).toEqual([1]);
    expect(locks.holders('coqui.run')).toBe(1);
    expect(sent).not.toHaveBeenCalled();
  });

  it('takes the place back when the work fails', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    await presence.join();
    await expect(presence.alone(() => Promise.reject(new Error('no')))).rejects.toThrow('no');
    expect(locks.holders('coqui.run')).toBe(1);
  });

  it('asks the others only once its request is queued, and they let go', async () => {
    const locks = stubWebLocks();
    const mine = channel();
    const presence = createPresence({ windows: mine.windows, onStepAside: vi.fn() });
    const other = createPresence({ windows: channel().windows, onStepAside: vi.fn() });
    await presence.join();
    await other.join();
    let began = false;
    const alone = presence.alone(() => {
      began = true;
      return Promise.resolve();
    });
    await flush();
    expect(locks.waiting('coqui.run')).toBe(1);
    expect(mine.sent).toHaveBeenCalledTimes(1);
    expect(began).toBe(false);
    other.leave();
    await alone;
    expect(began).toBe(true);
  });

  it('calls of one run go one after another', async () => {
    stubWebLocks();
    const { windows } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    await presence.join();
    const events: string[] = [];
    const step = (name: string) => async () => {
      events.push(`${name} begins`);
      await flush();
      events.push(`${name} ends`);
    };
    await Promise.all([presence.alone(step('one')), presence.alone(step('two'))]);
    expect(events).toEqual(['one begins', 'one ends', 'two begins', 'two ends']);
  });

  it('refuses after 10 seconds without running the work, and goes on', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    const other = createPresence({ windows: channel().windows, onStepAside: vi.fn() });
    await presence.join();
    await other.join();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const work = vi.fn(() => Promise.resolve());
    let outcome: unknown = 'waiting';
    const alone = presence.alone(work).then(
      () => 'ran',
      (error: unknown) => {
        outcome = error;
      },
    );
    await vi.advanceTimersByTimeAsync(9_999);
    expect(outcome).toBe('waiting');
    await vi.advanceTimersByTimeAsync(1);
    await alone;
    expect(String(outcome)).toMatch(/earlier progress kept\): another window is still open/);
    expect(work).not.toHaveBeenCalled();
    // Both hold a place, and nothing waits for the lock.
    expect(locks.holders('coqui.run')).toBe(2);
    expect(locks.waiting('coqui.run')).toBe(0);
  });

  it('cannot be cancelled once the work has begun, however long it takes', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    const other = createPresence({ windows: channel().windows, onStepAside: vi.fn() });
    await presence.join();
    await other.join();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    let finish = (): void => undefined;
    let finished = false;
    const alone = presence
      .alone(
        () =>
          new Promise<string>((done) => {
            finish = () => {
              finished = true;
              done('done');
            };
          }),
      )
      .then((value) => value);
    await vi.advanceTimersByTimeAsync(9_000);
    other.leave();
    await vi.advanceTimersByTimeAsync(1_000);
    // It began at 9 seconds, and 10 and 30 seconds pass without cancelling it.
    await vi.advanceTimersByTimeAsync(30_000);
    expect(finished).toBe(false);
    expect(locks.holders('coqui.run')).toBe(1);
    finish();
    await expect(alone).resolves.toBe('done');
  });

  it('does not take the place back after leave', async () => {
    const locks = stubWebLocks();
    const { windows } = channel();
    const presence = createPresence({ windows, onStepAside: vi.fn() });
    await presence.join();
    let finish = (): void => undefined;
    const alone = presence.alone(
      () =>
        new Promise<void>((done) => {
          finish = done;
        }),
    );
    await flush();
    presence.leave();
    finish();
    await alone;
    await flush();
    expect(locks.holders('coqui.run')).toBe(0);
  });
});
