import { type KeyValueStore, supportsKeyListing } from '@coqui/contracts';
import { isObject } from './stored-json';
import { unreadableCopyKey } from './unreadable-copy';

interface WriteAttempt {
  readonly done: Promise<boolean>;
  readonly delayed: boolean;
  readonly visibleFrom?: string | null;
}

interface ProgressWrite extends WriteAttempt {
  readonly value: string;
  pending: boolean;
  settledValue?: string | null;
}

interface Writes {
  readonly latest: Map<string, ProgressWrite>;
  readonly pending: Set<Promise<boolean>>;
  readonly unverifiedCopies: Set<string>;
  revision: number;
  replacing: boolean;
}

const writesByStore = new WeakMap<KeyValueStore, Writes>();

function writesFor(kv: KeyValueStore): Writes {
  const found = writesByStore.get(kv);
  if (found !== undefined) return found;
  const created: Writes = {
    latest: new Map(),
    pending: new Set(),
    unverifiedCopies: new Set(),
    revision: 0,
    replacing: false,
  };
  writesByStore.set(kv, created);
  return created;
}

function safeRead(kv: KeyValueStore, key: string): string | null {
  try {
    return kv.read(key);
  } catch {
    return null;
  }
}

/** Keep the newest live value available even after an unconfirmed write has settled. */
export function readProgress(kv: KeyValueStore, key: string): string | null {
  const stored = safeRead(kv, key);
  return latestWrite(kv, key, stored)?.value ?? stored;
}

function latestWrite(kv: KeyValueStore, key: string, stored: string | null): ProgressWrite | undefined {
  const writes = writesByStore.get(kv);
  if (writes === undefined) return undefined;
  const entry = writes.latest.get(key);
  if (entry === undefined) return undefined;
  const previous = entry.pending ? entry.visibleFrom : entry.settledValue;
  // A newer value saved directly to the same KV takes precedence. A failed adapter's own
  // mismatched readback is remembered separately and does not look like a later repair.
  if (previous !== undefined && stored && stored !== previous && stored !== entry.value) {
    writes.latest.delete(key);
    return undefined;
  }
  return entry;
}

function unreadable(raw: string): boolean {
  try {
    // Only the root shape matters here. The original text is what gets archived.
    return !isObject(JSON.parse(raw));
  } catch {
    return true;
  }
}

async function preserveThenWrite(
  kv: KeyValueStore,
  copies: Set<string>,
  key: string,
  raw: string,
  copy: string,
  value: string,
): Promise<boolean> {
  copies.add(copy);
  try {
    await kv.write(copy, raw);
    if (kv.read(copy) !== raw) return false;
    copies.delete(copy);
    if (kv.read(key) !== raw) return false;
    await kv.write(key, value);
    return kv.read(key) === value;
  } catch {
    return false;
  }
}

function attemptWrite(
  kv: KeyValueStore,
  key: string,
  value: string,
  retry: boolean,
  copies: Set<string>,
  superseded: () => boolean,
): WriteAttempt {
  try {
    const raw = kv.read(key);
    if (!retry && raw === value) return { done: Promise.resolve(true), delayed: false };
    if (raw !== null && raw !== '' && raw !== value && unreadable(raw)) {
      const keys = supportsKeyListing(kv) ? kv.keys() : undefined;
      const readCopy = (candidate: string): string | null => {
        const stored = kv.read(candidate);
        return stored === raw && copies.has(candidate) ? null : stored;
      };
      const copy = unreadableCopyKey(key, raw, readCopy, keys);
      if (copy !== null) {
        return { done: preserveThenWrite(kv, copies, key, raw, copy, value), delayed: true };
      }
    }
    const written = kv.write(key, value);
    const visible = raw !== value && safeRead(kv, key) === value;
    return {
      // Only a synchronously visible change proves that later writes can start immediately.
      delayed: !visible,
      ...(visible ? { visibleFrom: raw } : {}),
      done: written.then(
        () => safeRead(kv, key) === value || (visible && superseded()),
        () => false,
      ),
    };
  } catch {
    return { done: Promise.resolve(false), delayed: false };
  }
}

/** Keep saves synchronous where the adapter permits it and report verified results asynchronously. */
export function safeWrite(kv: KeyValueStore, key: string, value: string): Promise<boolean> {
  const writes = writesFor(kv);
  const previous = writes.latest.get(key);
  if (previous?.pending === true && previous.value === value && !writes.replacing) return previous.done;

  const retry = previous !== undefined && !previous.pending;
  const write = () => attemptWrite(
    kv, key, value, retry, writes.unverifiedCopies, () => writes.latest.get(key) !== entry,
  );
  let attempt: WriteAttempt;
  if (writes.replacing) {
    attempt = { done: Promise.resolve(false), delayed: false };
  } else if (previous?.pending === true && previous.delayed) {
    attempt = { done: previous.done.then(() => write().done), delayed: true };
  } else {
    attempt = write();
  }
  const entry: ProgressWrite = { ...attempt, value, pending: true };
  writes.revision += 1;
  writes.latest.set(key, entry);
  writes.pending.add(entry.done);
  void entry.done.then((verified) => {
    entry.pending = false;
    if (!verified) entry.settledValue = safeRead(kv, key);
    writes.pending.delete(entry.done);
    if (verified && writes.latest.get(key) === entry) writes.latest.delete(key);
  });
  return entry.done;
}

/** On reopening, verify an in-flight copy or retry with the newest unconfirmed bytes. */
export function retryProgressWrite(kv: KeyValueStore, key: string): Promise<boolean> | undefined {
  const latest = latestWrite(kv, key, safeRead(kv, key));
  if (latest === undefined) return undefined;
  return latest.pending ? latest.done : safeWrite(kv, key, latest.value);
}

export async function drainProgressWrites(kv: KeyValueStore): Promise<void> {
  const pending = writesByStore.get(kv)?.pending;
  while (pending !== undefined && pending.size > 0) await Promise.all(pending);
}

/** Refuse an export when its capture could miss a progress save from this store. */
export function progressSnapshotRevision(kv: KeyValueStore): number {
  const writes = writesByStore.get(kv);
  if (writes === undefined) return 0;
  const unconfirmed = writes.latest.keys().next().value;
  if (unconfirmed !== undefined) throw new Error(`no file was made: could not confirm ${unconfirmed}`);
  return writes.revision;
}

export function clearProgressWrites(kv: KeyValueStore, remove: (key: string) => boolean): void {
  const writes = writesByStore.get(kv);
  if (writes === undefined) return;
  for (const key of writes.latest.keys()) {
    if (remove(key)) writes.latest.delete(key);
  }
  for (const key of writes.unverifiedCopies) {
    if (remove(key)) writes.unverifiedCopies.delete(key);
  }
  writes.revision += 1;
}

/** Existing writes finish first. Store saves during a replacement cannot overwrite it. */
export async function replaceProgress(
  kv: KeyValueStore,
  action: () => Promise<void>,
): Promise<void> {
  const writes = writesFor(kv);
  writes.replacing = true;
  try {
    if (writes.pending.size > 0) await drainProgressWrites(kv);
    await action();
  } finally {
    writes.replacing = false;
  }
}
