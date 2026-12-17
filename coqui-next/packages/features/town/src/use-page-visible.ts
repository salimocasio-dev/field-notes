import { useSyncExternalStore } from 'react';

function subscribe(onChange: () => void): () => void {
  document.addEventListener('visibilitychange', onChange);
  return () => {
    document.removeEventListener('visibilitychange', onChange);
  };
}

function visibleNow(): boolean {
  return !document.hidden;
}

/** False while the page is in the background. */
export function usePageVisible(): boolean {
  return useSyncExternalStore(subscribe, visibleNow, () => true);
}
