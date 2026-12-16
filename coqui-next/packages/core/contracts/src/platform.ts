import { hasMethods, UnsupportedCapabilityError } from './capability';

// platform.dart: KeyValueStore
/** A string store, one per space (the browser's localStorage today). */
export interface KeyValueStore {
  read(key: string): string | null;
  write(key: string, value: string): Promise<void>;
}

// platform.dart: DeletableKeyValueStore
export interface DeletableKeyValueStore {
  /** Removes `key` from this store if present. */
  delete(key: string): Promise<void>;
}

export function supportsDelete(
  store: KeyValueStore,
): store is KeyValueStore & DeletableKeyValueStore {
  return hasMethods(store, 'delete');
}

// platform.dart: KeyValueStoreDelete.delete
export function deleteKey(store: KeyValueStore, key: string): Promise<void> {
  if (supportsDelete(store)) return store.delete(key);
  return Promise.reject(
    new UnsupportedCapabilityError('This store does not implement DeletableKeyValueStore.'),
  );
}

// platform.dart: Clock
/** The time now, in epoch milliseconds. */
export interface Clock {
  nowMs(): number;
}

// platform.dart: Rng
/** The one random source: `0 <= x < 1`. */
export interface Rng {
  next(): number;
}

// platform.dart: Haptics
export interface Haptics {
  tick(): void;
  unlock(): void;
}

// platform.dart: AppInfo
export interface AppInfo {
  readonly build: string;
  readonly isWeb: boolean;
  readonly isIos: boolean;
  readonly isAndroid: boolean;
  /** Web: opened from the home screen. */
  readonly installed: boolean;
  /** A build setting. */
  readonly callsAllowed: boolean;
}

// platform.dart: AppNumberInfo
export interface AppNumberInfo {
  /** The app's numeric build number, or 0 for an unnumbered build. */
  readonly appNumber: number;
}

export function supportsAppNumber(info: AppInfo): info is AppInfo & AppNumberInfo {
  return typeof Reflect.get(info, 'appNumber') === 'number';
}

// platform.dart: AppInfoNumber.appNumber
export function appNumber(info: AppInfo): number {
  if (supportsAppNumber(info)) return info.appNumber > 0 ? info.appNumber : 0;
  const digits = /^\s*(\d+)/.exec(info.build)?.[1];
  if (digits === undefined) return 0;
  const parsed = Number(digits);
  return Number.isSafeInteger(parsed) ? parsed : 0;
}

// platform.dart: AppInfoNumber.supportsMinApp
export function supportsMinApp(info: AppInfo, minApp: number | null): boolean {
  if (minApp === null) return true;
  const number = appNumber(info);
  return number === 0 || number >= minApp;
}
