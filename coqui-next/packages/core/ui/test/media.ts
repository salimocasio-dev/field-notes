import { vi } from "vitest";

export interface FakeMedia {
  /** Changes the system setting and tells every listener. */
  set: (reduce: boolean) => void;
}

/** Installs a `matchMedia` that answers the reduced-motion query and can change live. */
export function mockReducedMotion(initial: boolean): FakeMedia {
  let reduce = initial;
  const listeners = new Set<() => void>();
  vi.stubGlobal(
    "matchMedia",
    (query: string): MediaQueryList => {
      const list = {
        media: query,
        get matches() {
          return query.includes("reduce") ? reduce : false;
        },
        addEventListener: (_type: string, listener: () => void) => {
          listeners.add(listener);
        },
        removeEventListener: (_type: string, listener: () => void) => {
          listeners.delete(listener);
        },
      };
      return list as unknown as MediaQueryList;
    },
  );
  return {
    set(next) {
      reduce = next;
      for (const listener of [...listeners]) listener();
    },
  };
}
