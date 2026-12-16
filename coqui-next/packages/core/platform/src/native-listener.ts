import type { PluginListenerHandle } from '@capacitor/core';

// Removes a native listener, also one that is still being added. On the web there is no
// native side and the registration rejects.
export function remover(registration: Promise<PluginListenerHandle>): () => void {
  let handle: PluginListenerHandle | null = null;
  let removed = false;
  registration.then(
    (added) => {
      if (removed) void added.remove();
      else handle = added;
    },
    () => undefined,
  );
  return () => {
    removed = true;
    void handle?.remove();
    handle = null;
  };
}
