import type { AppNavigator } from '@coqui/contracts';

import type { Host } from './host.ts';
import { createIntentInbox, type IntentInbox } from './intents.ts';
import { createWelcomeOnce } from './welcome-once.ts';
import {
  ProgressNotOpenedError,
  startCoqui,
  type CoquiRun,
  type RestartOptions,
  type StartOptions,
} from './start.ts';

export type RunState =
  | { readonly phase: 'loading' }
  /** `progress`: the learner's saved progress could not be opened. */
  | { readonly phase: 'failed'; readonly reason: 'load' | 'progress' }
  | { readonly phase: 'ready'; readonly run: CoquiRun; readonly number: number };

export interface RunController {
  readonly get: () => RunState;
  readonly subscribe: (listener: () => void) => () => void;
  /** Starts the first run. Calling it again does nothing. */
  readonly start: () => void;
  /** Tries again after a load that failed. */
  readonly retry: () => void;
  /** Ends the run and begins a cold one; one asked for during a start follows it. */
  readonly restart: (options?: RestartOptions) => void;
}

export interface RunControllerOptions {
  readonly navigator: AppNavigator;
  /** Before a cold run: put the address back on the Town. */
  readonly beforeRestart?: () => void;
  readonly run?: (host: Host, options: StartOptions) => Promise<CoquiRun>;
}

/** The one owner of the app's run. It lives outside React, so a double mount starts nothing twice. */
export function createRunController(host: Host, options: RunControllerOptions): RunController {
  const listeners = new Set<() => void>();
  const start = options.run ?? startCoqui;
  let state: RunState = { phase: 'loading' };
  let intents: IntentInbox | null = null;
  let started = false;
  let number = 0;
  // The run being started has already asked for another one.
  let again: RestartOptions | null = null;
  // The welcome is asked once per app: a new language takes the setting of the one before it.
  const welcomeOnce = createWelcomeOnce();
  const askedAgain = (): RestartOptions | null => again;

  const set = (next: RunState): void => {
    state = next;
    for (const listener of [...listeners]) listener();
  };

  const begin = async (): Promise<void> => {
    set({ phase: 'loading' });
    again = null;
    intents ??= createIntentInbox(host.lifecycle, { launchRepeats: host.appInfo.isIos });
    try {
      const run = await start(host, { navigator: options.navigator, intents, restart });
      welcomeOnce(run.services.progressStore);
      number += 1;
      set({ phase: 'ready', run, number });
      const pending = askedAgain();
      if (pending !== null) restart(pending);
    } catch (error) {
      console.error('the app could not start', error);
      const reason = error instanceof ProgressNotOpenedError ? 'progress' : 'load';
      set({ phase: 'failed', reason });
    }
  };

  function restart(restartOptions?: RestartOptions): void {
    if (restartOptions?.resetWelcome === true) welcomeOnce.reset();
    if (state.phase === 'loading') {
      again =
        again?.resetWelcome === true || restartOptions?.resetWelcome === true
          ? { resetWelcome: true }
          : {};
    }
    if (state.phase !== 'ready') return;
    const { run } = state;
    set({ phase: 'loading' });
    options.beforeRestart?.();
    // Dispose first: nothing of the old run may still be writing when the new one reads.
    run.dispose().then(begin, (error: unknown) => {
      console.error('the old run did not close', error);
      set({ phase: 'failed', reason: 'load' });
    });
  }

  return {
    get: () => state,
    subscribe(listener) {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    start() {
      if (started) return;
      started = true;
      void begin();
    },
    retry() {
      if (state.phase === 'failed') void begin();
    },
    restart,
  };
}
