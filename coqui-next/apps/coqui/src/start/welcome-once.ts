import type { ProgressStore } from '@coqui/contracts';

// welcome_once.dart: the welcome is asked once per app. `bienvenida` is kept per language, so a
// language shown after one whose welcome is finished takes the setting with it.

/** The setting the welcome writes when it is finished. */
export const WELCOME_SETTING_KEY = 'bienvenida';

/** Whether the welcome is finished, as the welcome reads it: a JavaScript truth. */
export function welcomeFinished(store: ProgressStore): boolean {
  const value = store.setting(WELCOME_SETTING_KEY);
  return value !== null && value !== undefined && value !== 0 && value !== false && value !== '';
}

/**
 * Called with the store of every run's language, as the run starts. The page keeps one: when the
 * run before finished its welcome and this one has not, this one is marked finished before the
 * shell renders.
 */
export function createWelcomeOnce(): (next: ProgressStore) => void {
  let active: ProgressStore | null = null;
  return (next) => {
    const before = active;
    active = next;
    if (before === null || before === next) return;
    if (welcomeFinished(before) && !welcomeFinished(next)) next.setSetting(WELCOME_SETTING_KEY, 1);
  };
}
