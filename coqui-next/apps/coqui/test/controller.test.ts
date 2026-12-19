import { SPANISH } from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it, vi } from 'vitest';

import { createRunController, type RunState } from '../src/start/controller.ts';
import { createIntentInbox } from '../src/start/intents.ts';
import type { CoquiRun, RestartOptions, StartOptions } from '../src/start/start.ts';
import { fakeHost, fakeLifecycle, fakeNavigator } from './fake-host.ts';

const fakeRun = (dispose = vi.fn(() => Promise.resolve())) =>
  ({
    dispose,
    services: { progressStore: new ProgressStores(new FakeKeyValueStore(), new FakeClock(0)).forLanguage(SPANISH) },
  }) as unknown as CoquiRun;

const settle = () => new Promise((done) => setTimeout(done, 0));
const phase = (state: RunState) => state.phase;

describe('run controller', () => {
  it('asks the welcome once: a later run takes the finished setting before the shell renders', async () => {
    const stores = new ProgressStores(new FakeKeyValueStore(), new FakeClock(0));
    const first = stores.forLanguage(SPANISH);
    const second = stores.forLanguage({ ...SPANISH, code: 'fr' });
    const runOf = (progressStore: typeof first) =>
      ({ dispose: () => Promise.resolve(), services: { progressStore } }) as unknown as CoquiRun;
    const run = vi
      .fn<() => Promise<CoquiRun>>()
      .mockResolvedValueOnce(runOf(first))
      .mockResolvedValueOnce(runOf(second));
    let restart = (): void => undefined;
    const controller = createRunController(fakeHost().host, {
      navigator: fakeNavigator,
      run: (_host, options) => {
        restart = () => {
          options.restart();
        };
        return run();
      },
    });
    controller.start();
    await settle();
    first.setSetting('bienvenida', 1);
    expect(second.setting('bienvenida')).toBeFalsy();
    restart();
    await settle();
    await settle();
    expect(second.setting('bienvenida')).toBeTruthy();
    expect(phase(controller.get())).toBe('ready');
  });

  it('does not carry bienvenida when restarted with resetWelcome', async () => {
    const stores = new ProgressStores(new FakeKeyValueStore(), new FakeClock(0));
    const first = stores.forLanguage(SPANISH);
    const second = new ProgressStores(new FakeKeyValueStore(), new FakeClock(0)).forLanguage(
      SPANISH,
    );
    const runOf = (progressStore: typeof first) =>
      ({ dispose: () => Promise.resolve(), services: { progressStore } }) as unknown as CoquiRun;
    const run = vi
      .fn<() => Promise<CoquiRun>>()
      .mockResolvedValueOnce(runOf(first))
      .mockResolvedValueOnce(runOf(second));
    let restart: (options?: RestartOptions) => void = () => undefined;
    const controller = createRunController(fakeHost().host, {
      navigator: fakeNavigator,
      run: (_host, options) => {
        restart = (restartOptions) => {
          options.restart(restartOptions);
        };
        return run();
      },
    });
    controller.start();
    await settle();
    first.setSetting('bienvenida', 1);
    restart({ resetWelcome: true });
    await settle();
    await settle();
    expect(second.setting('bienvenida')).toBeFalsy();
    expect(phase(controller.get())).toBe('ready');
  });

  it('starts one run, however often it is asked', async () => {
    const run = vi.fn(() => Promise.resolve(fakeRun()));
    const controller = createRunController(fakeHost().host, { navigator: fakeNavigator, run });
    controller.start();
    controller.start();
    controller.retry();
    await settle();
    expect(run).toHaveBeenCalledOnce();
    expect(phase(controller.get())).toBe('ready');
  });

  it('tries again after a load that failed', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => undefined);
    const run = vi
      .fn<() => Promise<CoquiRun>>()
      .mockRejectedValueOnce(new Error('offline'))
      .mockResolvedValue(fakeRun());
    const controller = createRunController(fakeHost().host, { navigator: fakeNavigator, run });
    const seen: string[] = [];
    controller.subscribe(() => seen.push(controller.get().phase));
    controller.start();
    await settle();
    expect(phase(controller.get())).toBe('failed');
    controller.retry();
    await settle();
    expect(seen).toEqual(['loading', 'failed', 'loading', 'ready']);
  });

  it('closes the old run before the cold one begins', async () => {
    const order: string[] = [];
    let restart = (): void => undefined;
    const run = vi.fn((_host: unknown, options: StartOptions) => {
      order.push('start');
      restart = () => {
        options.restart();
      };
      return Promise.resolve(
        fakeRun(
          vi.fn(async () => {
            await settle();
            order.push('closed');
          }),
        ),
      );
    });
    const controller = createRunController(fakeHost().host, {
      navigator: fakeNavigator,
      beforeRestart: () => order.push('home'),
      run,
    });
    controller.start();
    await settle();
    restart();
    restart();
    expect(phase(controller.get())).toBe('loading');
    await settle();
    await settle();
    expect(order).toEqual(['start', 'home', 'closed', 'start']);
    expect(controller.get()).toMatchObject({ phase: 'ready', number: 2 });
  });
});

describe('intent inbox', () => {
  const launch = { action: 'VIEW', data: 'coqui://a', type: null, text: null };

  it('holds the launch intent until it is taken, once', async () => {
    const lifecycle = fakeLifecycle(launch);
    const inbox = createIntentInbox(lifecycle, { launchRepeats: false });
    await settle();
    const got: unknown[] = [];
    inbox.take((intent) => got.push(intent))();
    inbox.take((intent) => got.push(intent));
    lifecycle.send({ ...launch, data: 'coqui://b' });
    expect(got).toEqual([launch, { ...launch, data: 'coqui://b' }]);
  });

  it.each([true, false])('iOS reports the launch intent twice (new one first: %s)', async (first) => {
    const lifecycle = fakeLifecycle(launch);
    const inbox = createIntentInbox(lifecycle, { launchRepeats: true });
    const got: unknown[] = [];
    inbox.take((intent) => got.push(intent));
    if (first) lifecycle.send(launch);
    await settle();
    if (!first) lifecycle.send(launch);
    expect(got).toEqual([launch]);
    // The same thing shared again later is a new one.
    lifecycle.send(launch);
    expect(got).toHaveLength(2);
    inbox.close();
    lifecycle.send(launch);
    expect(got).toHaveLength(2);
  });
});
