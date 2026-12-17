import type { RouterWindow } from '../src/nav/hash-router.ts';

/** A browser's history: a stack of hash addresses, whose way back answers a moment later. */
export class FakeWindow implements RouterWindow {
  readonly stack: string[];
  index = 0;
  backs = 0;
  private readonly listeners = new Map<string, Set<() => void>>();

  constructor(hash = '') {
    this.stack = [hash];
  }

  readonly location: { readonly hash: string } = Object.defineProperty({ hash: '' }, 'hash', {
    get: () => this.stack[this.index] ?? '',
  });

  readonly history = {
    pushState: (_data: unknown, _unused: string, url: string): void => {
      this.stack.length = this.index + 1;
      this.stack.push(url);
      this.index += 1;
    },
    replaceState: (_data: unknown, _unused: string, url: string): void => {
      this.stack[this.index] = url;
    },
    back: (): void => {
      this.backs += 1;
      setTimeout(() => {
        if (this.index === 0) return;
        this.index -= 1;
        this.emit('popstate');
        this.emit('hashchange');
      }, 0);
    },
  };

  /** The addresses up to the one shown. */
  get shown(): string[] {
    return this.stack.slice(0, this.index + 1);
  }

  addEventListener(type: 'popstate' | 'hashchange', listener: () => void): void {
    const set = this.listeners.get(type) ?? new Set();
    set.add(listener);
    this.listeners.set(type, set);
  }

  removeEventListener(type: 'popstate' | 'hashchange', listener: () => void): void {
    this.listeners.get(type)?.delete(listener);
  }

  private emit(type: 'popstate' | 'hashchange'): void {
    for (const listener of this.listeners.get(type) ?? []) listener();
  }
}
