import type { AppIntent, AppLifecycle } from '@coqui/platform';

/** The things the app was opened with, each one handed over once. One inbox for the whole page. */
export interface IntentInbox {
  /** Gets the waiting intents, then each new one. */
  take(listener: (intent: AppIntent) => void): () => void;
  close(): void;
}

const sameIntent = (a: AppIntent, b: AppIntent): boolean =>
  a.action === b.action && a.data === b.data && a.type === b.type && a.text === b.text;

/**
 * `launchRepeats`: iOS can report the intent the app started with twice, as the launch intent and
 * as a new one.
 */
export function createIntentInbox(
  lifecycle: Pick<AppLifecycle, 'launchIntent' | 'onNewIntent'>,
  { launchRepeats }: { readonly launchRepeats: boolean },
): IntentInbox {
  const waiting: AppIntent[] = [];
  const early: AppIntent[] = [];
  let listener: ((intent: AppIntent) => void) | null = null;
  /** The launch intent whose second report is still to be dropped. */
  let repeat: AppIntent | null = null;
  let launchRead = false;

  const deliver = (intent: AppIntent): void => {
    if (listener === null) waiting.push(intent);
    else listener(intent);
  };
  const stop = lifecycle.onNewIntent((intent) => {
    if (repeat !== null && sameIntent(intent, repeat)) {
      repeat = null;
      return;
    }
    if (!launchRead) early.push(intent);
    deliver(intent);
  });
  const read = (launch: AppIntent | null): void => {
    launchRead = true;
    if (launch !== null && !(launchRepeats && early.some((one) => sameIntent(one, launch)))) {
      if (launchRepeats) repeat = launch;
      deliver(launch);
    }
    early.length = 0;
  };
  lifecycle.launchIntent().then(read, () => {
    read(null);
  });

  return {
    take(next) {
      listener = next;
      for (const intent of waiting.splice(0)) next(intent);
      return () => {
        if (listener === next) listener = null;
      };
    },
    close() {
      stop();
      listener = null;
      waiting.length = 0;
    },
  };
}
