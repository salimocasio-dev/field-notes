import type { CheckTest } from '@coqui/feature-check';
import type * as profile from '@coqui/feature-profile';
import { cleanup, render } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { meModule } from '../src/modules/parts/me.tsx';
import type { AppModule, ModuleContext } from '../src/modules/types.ts';
import { createHashRouter } from '../src/nav/hash-router.ts';
import { Shell } from '../src/shell/Shell.tsx';
import { createRunController } from '../src/start/controller.ts';
import type { CoquiRun } from '../src/start/start.ts';
import { fakeHost } from './fake-host.ts';

/** What the profile part was asked for: the real one still does the work. */
const asked = vi.hoisted(() => ({
  profile: [] as { readonly levelCheckAvailable?: boolean | undefined }[],
  gate: [] as { readonly levelCheckAvailable?: boolean | undefined }[],
}));

vi.mock('@coqui/feature-profile', async (importOriginal) => {
  const original = await importOriginal<typeof profile>();
  return {
    ...original,
    createProfileModule: (...args: Parameters<typeof original.createProfileModule>) => {
      asked.profile.push(args[0] ?? {});
      return original.createProfileModule(...args);
    },
    WelcomeGate: (props: Parameters<typeof original.WelcomeGate>[0]) => {
      asked.gate.push(props);
      return original.WelcomeGate(props);
    },
  };
});

/** A level check that is there: nothing reads it, the part only asks whether it exists. */
const LEVEL_CHECK = { papers: [] } as unknown as CheckTest;

const close: (() => void)[] = [];

beforeEach(() => {
  asked.profile.length = 0;
  asked.gate.length = 0;
  window.history.replaceState(null, '', '#/town');
});

afterEach(() => {
  cleanup();
  for (const stop of close.splice(0)) stop();
});

/** A real run of the app, its level check put there or taken out. */
async function runWith(levelCheck: CheckTest | null) {
  const { host } = fakeHost();
  const router = createHashRouter(window, () => true);
  const controller = createRunController(host, { navigator: router.navigator });
  close.push(() => {
    router.dispose();
    const state = controller.get();
    if (state.phase === 'ready') void state.run.dispose();
  });
  controller.start();
  const run = await vi.waitFor(
    () => {
      const state = controller.get();
      if (state.phase !== 'ready') throw new Error('not started');
      return state.run;
    },
    { timeout: 5000 },
  );
  const made: CoquiRun = { ...run, extras: { ...run.extras, check: { ...run.extras.check, levelCheck } } };
  return { host, router, run: made };
}

describe('the level check, as the profile is told of it', { timeout: 30000 }, () => {
  it.each([
    ['is there', LEVEL_CHECK, true],
    ['is not there', null, false],
  ])('tells the profile part when the level check %s', async (_name, levelCheck, expected) => {
    const { host, router, run } = await runWith(levelCheck);
    const context: ModuleContext = { run, host, navigator: router.navigator };
    await meModule.load(context);
    expect(asked.profile.map((options) => options.levelCheckAvailable)).toEqual([expected]);
  });

  it.each([
    ['is there', LEVEL_CHECK, true],
    ['is not there', null, false],
  ])('tells the welcome when the level check %s', async (_name, levelCheck, expected) => {
    const { host, router, run } = await runWith(levelCheck);
    const standIn: AppModule = {
      id: 'town',
      chrome: 'tabBar',
      owns: () => true,
      load: () => Promise.resolve({ Screen: () => <p>the town part</p> }),
    };
    render(<Shell run={run} host={host} router={router} modules={[standIn]} />);
    await vi.waitFor(() => {
      expect(asked.gate.length).toBeGreaterThan(0);
    });
    expect(new Set(asked.gate.map((props) => props.levelCheckAvailable))).toEqual(new Set([expected]));
  });
});
