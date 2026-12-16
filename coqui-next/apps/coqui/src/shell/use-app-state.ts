import type { AppLifecycle } from '@coqui/platform';
import { useSyncExternalStore } from 'react';

/** Whether the app is on screen. */
export function useForeground(lifecycle: AppLifecycle): boolean {
  return useSyncExternalStore(
    (changed) => lifecycle.onStateChange(changed),
    () => lifecycle.current() === 'active',
  );
}
