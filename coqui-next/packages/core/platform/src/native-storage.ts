// io_platform.dart `_Prefs` (SharedPreferencesWithCache): the same DataStore / UserDefaults
// entries the Flutter app wrote, loaded once so reads are synchronous.
import { BACKUP_KEY_PREFIX } from '@coqui/contracts';
import { nativeStoragePlugin, type NativeStoragePlugin } from './plugins';
import { serialQueue } from './serial';
import { CoquiStorage, type StringBackend } from './storage';

function checkKey(key: string): void {
  if (!key.startsWith(BACKUP_KEY_PREFIX)) {
    throw new TypeError(`key "${key}": only ${BACKUP_KEY_PREFIX} keys are stored`);
  }
}

class PreferencesBackend implements StringBackend {
  private cache = new Map<string, string>();
  // Keeps native writes, and so the cache, in call order.
  private readonly queue = serialQueue();

  constructor(private readonly plugin: NativeStoragePlugin) {}

  read(key: string): string | null {
    checkKey(key);
    return this.cache.get(key) ?? null;
  }

  async write(key: string, value: string): Promise<void> {
    checkKey(key);
    await this.queue(async () => {
      await this.plugin.prefsSet({ key, value });
      this.cache.set(key, value);
    });
  }

  async delete(key: string): Promise<void> {
    checkKey(key);
    await this.queue(async () => {
      await this.plugin.prefsRemove({ key });
      this.cache.delete(key);
    });
  }

  keys(): string[] {
    return [...this.cache.keys()];
  }

  // In the queue, so it follows the writes made before it.
  flush(): Promise<void> {
    return this.queue(() => this.plugin.prefsFlush());
  }

  rawKeys(): Promise<string[]> {
    return this.queue(async () => [...(await this.plugin.prefsKeys()).keys]);
  }

  reload(): Promise<void> {
    return this.queue(async () => {
      const { entries } = await this.plugin.prefsGetAll();
      this.cache = new Map(
        Object.entries(entries).filter(([key]) => key.startsWith(BACKUP_KEY_PREFIX)),
      );
    });
  }
}

/** The phone's preferences. The cache changes only after the native side succeeded. */
export async function openNativeStorage(
  plugin: NativeStoragePlugin = nativeStoragePlugin,
): Promise<CoquiStorage> {
  const backend = new PreferencesBackend(plugin);
  await backend.reload();
  return new CoquiStorage(backend);
}
