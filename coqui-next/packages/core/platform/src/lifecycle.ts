// Foreground/background and incoming intents, from the native plugin and the page's own
// events. Works with a `singleTop` activity: later intents arrive as events.
import type { PluginListenerHandle } from '@capacitor/core';
import { errorCode } from './native-error';
import { nativeLifecyclePlugin, type NativeIntent, type NativeLifecyclePlugin } from './plugins';

export type AppState = 'active' | 'background';

export interface AppIntent {
  readonly action: string | null;
  readonly data: string | null;
  readonly type: string | null;
  readonly text: string | null;
}

export interface AppLifecycle {
  /** Called only when the state changes. Returns the unsubscribe. */
  onStateChange(listener: (state: AppState) => void): () => void;
  onNewIntent(listener: (intent: AppIntent) => void): () => void;
  /** The latest intent the app was opened with, or null. */
  launchIntent(): Promise<AppIntent | null>;
}

export interface AppLifecycleOptions {
  plugin?: NativeLifecyclePlugin;
  doc?: Document;
  win?: Window;
}

const toIntent = (intent: NativeIntent): AppIntent => ({
  action: intent.action ?? null,
  data: intent.data ?? null,
  type: intent.type ?? null,
  text: intent.text ?? null,
});

// Removes a native listener, also one that is still being added. On the web there is no
// native side and the registration rejects.
function remover(registration: Promise<PluginListenerHandle>): () => void {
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

export function createAppLifecycle(options: AppLifecycleOptions = {}): AppLifecycle {
  const plugin = options.plugin ?? nativeLifecyclePlugin;
  const doc = options.doc ?? (typeof document === 'undefined' ? null : document);
  const win = options.win ?? (typeof window === 'undefined' ? null : window);
  const visible = (): AppState => (doc?.visibilityState === 'hidden' ? 'background' : 'active');

  return {
    onStateChange(listener) {
      let last = visible();
      let live = true;
      const emit = (state: AppState): void => {
        if (!live || state === last) return;
        last = state;
        listener(state);
      };
      const onVisible = (): void => {
        emit(visible());
      };
      const onPageHide = (): void => {
        emit('background');
      };
      doc?.addEventListener('visibilitychange', onVisible);
      win?.addEventListener('pagehide', onPageHide);
      win?.addEventListener('pageshow', onVisible);
      const removeNative = remover(
        plugin.addListener('appStateChange', (event) => {
          emit(event.state);
        }),
      );
      return () => {
        live = false;
        doc?.removeEventListener('visibilitychange', onVisible);
        win?.removeEventListener('pagehide', onPageHide);
        win?.removeEventListener('pageshow', onVisible);
        removeNative();
      };
    },

    onNewIntent(listener) {
      let live = true;
      const removeNative = remover(
        plugin.addListener('newIntent', (intent) => {
          if (live) listener(toIntent(intent));
        }),
      );
      return () => {
        live = false;
        removeNative();
      };
    },

    async launchIntent() {
      try {
        const { intent } = await plugin.launchIntent();
        return intent ? toIntent(intent) : null;
      } catch (error) {
        if (errorCode(error) === 'UNIMPLEMENTED') return null;
        throw error;
      }
    },
  };
}
