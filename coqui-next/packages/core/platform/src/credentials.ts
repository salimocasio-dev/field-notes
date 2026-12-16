// Secrets live in the Keychain / Android Keystore only: never in localStorage, the
// preferences, or a backup.
import { nativeCredentialsPlugin, type NativeCredentialsPlugin } from './plugins';

export interface CredentialStore {
  get(name: string): Promise<string | null>;
  set(name: string, value: string): Promise<void>;
  delete(name: string): Promise<void>;
}

function checkName(name: string): void {
  if (!/^[a-z0-9_.-]{1,64}$/.test(name)) {
    throw new TypeError(`credential name "${name}": 1 to 64 of a-z 0-9 _ . -`);
  }
}

export function createNativeCredentialStore(
  plugin: NativeCredentialsPlugin = nativeCredentialsPlugin,
): CredentialStore {
  return {
    async get(name) {
      checkName(name);
      return (await plugin.get({ name })).value ?? null;
    },
    async set(name, value) {
      checkName(name);
      await plugin.set({ name, value });
    },
    async delete(name) {
      checkName(name);
      await plugin.delete({ name });
    },
  };
}

/** The web and test store: memory only, gone when the page closes. */
export function createMemoryCredentialStore(): CredentialStore {
  const values = new Map<string, string>();
  return {
    get: (name) =>
      new Promise((resolve) => {
        checkName(name);
        resolve(values.get(name) ?? null);
      }),
    set: (name, value) =>
      new Promise((resolve) => {
        checkName(name);
        values.set(name, value);
        resolve();
      }),
    delete: (name) =>
      new Promise((resolve) => {
        checkName(name);
        values.delete(name);
        resolve();
      }),
  };
}
