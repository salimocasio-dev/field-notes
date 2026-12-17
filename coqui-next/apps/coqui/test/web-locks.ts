// The browser's Web Locks as the standard has them: shared and exclusive modes, first come first
// served per name (a shared request waits behind an exclusive one that is queued), and a request
// that can be cancelled by its signal only while it is still waiting.
import { vi } from 'vitest';

type Mode = 'shared' | 'exclusive';

interface Waiting {
  readonly name: string;
  readonly mode: Mode;
  readonly grant: () => void;
  readonly signal: AbortSignal | undefined;
}

interface Options {
  readonly mode?: Mode;
  readonly signal?: AbortSignal;
}

export function fakeWebLocks() {
  const held: { readonly name: string; readonly mode: Mode }[] = [];
  let queue: Waiting[] = [];

  const grantable = (item: Waiting, index: number): boolean => {
    // Nobody ahead of it for the same name, and nothing held that it cannot share.
    if (queue.slice(0, index).some((other) => other.name === item.name)) return false;
    const same = held.filter((lock) => lock.name === item.name);
    return item.mode === 'shared' ? same.every((lock) => lock.mode === 'shared') : same.length === 0;
  };
  const pump = (): void => {
    for (let index = 0; index < queue.length; ) {
      const item = queue[index];
      if (item !== undefined && grantable(item, index)) {
        queue = queue.filter((other) => other !== item);
        held.push({ name: item.name, mode: item.mode });
        item.grant();
      } else index += 1;
    }
  };

  const request = <T>(
    name: string,
    options: Options | (() => Promise<T> | T),
    callback?: () => Promise<T> | T,
  ): Promise<T> => {
    const work = typeof options === 'function' ? options : callback;
    const { mode = 'exclusive', signal } = typeof options === 'function' ? ({} as Options) : options;
    if (work === undefined) throw new TypeError('no callback');
    return new Promise<T>((resolve, reject) => {
      if (signal?.aborted === true) {
        reject(new DOMException('aborted', 'AbortError'));
        return;
      }
      const item: Waiting = {
        name,
        mode,
        signal,
        grant: () => {
          signal?.removeEventListener('abort', onAbort);
          // The callback runs in a task of its own, not inside the request that granted it.
          void Promise.resolve()
            .then(work)
            .then(resolve, reject)
            .finally(() => {
              const at = held.findIndex((lock) => lock.name === name && lock.mode === mode);
              held.splice(at, 1);
              pump();
            });
        },
      };
      function onAbort(): void {
        if (!queue.includes(item)) return;
        queue = queue.filter((other) => other !== item);
        reject(new DOMException('aborted', 'AbortError'));
        pump();
      }
      signal?.addEventListener('abort', onAbort);
      queue.push(item);
      pump();
    });
  };

  return {
    request,
    query: () =>
      Promise.resolve({
        held: held.map((lock) => ({ ...lock })),
        pending: queue.map(({ name, mode }) => ({ name, mode })),
      }),
    /** How many hold `name` now, shared or not. */
    holders: (name: string): number => held.filter((lock) => lock.name === name).length,
    /** How many wait for `name`. */
    waiting: (name: string): number => queue.filter((item) => item.name === name).length,
  };
}

export type FakeWebLocks = ReturnType<typeof fakeWebLocks>;

/** Gives the page `navigator.locks`, and returns it. Undo with `vi.unstubAllGlobals()`. */
export function stubWebLocks(): FakeWebLocks {
  const locks = fakeWebLocks();
  vi.stubGlobal('navigator', { locks });
  return locks;
}
