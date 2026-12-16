import { createContext, useContext, useLayoutEffect, useRef, useState, useSyncExternalStore } from "react";

/**
 * Who may be the one orange next action in a scope (a screen or a sheet). Claims are in the
 * order they were made; only the first live claim is granted. When it leaves, the next gets it.
 */
export class NextActionStore {
  private readonly claims: string[] = [];
  private readonly listeners = new Set<() => void>();

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  /** Registers a claim and returns the function that withdraws it. */
  claim(id: string): () => void {
    if (!this.claims.includes(id)) this.claims.push(id);
    this.emit();
    return () => {
      const at = this.claims.indexOf(id);
      if (at >= 0) this.claims.splice(at, 1);
      this.emit();
    };
  }

  /** True for the first claim, and for any asker while there are no claims yet (the first render). */
  isGranted(id: string): boolean {
    return this.claims.length === 0 || this.claims[0] === id;
  }

  /** Whether another claim comes before this one. */
  isBlocked(id: string): boolean {
    const at = this.claims.indexOf(id);
    return at > 0;
  }

  private emit(): void {
    for (const listener of [...this.listeners]) listener();
  }
}

// Used when a piece sits outside any NocheScreen or NocheSheet: one store for the whole page.
const pageStore = new NextActionStore();

export const NextActionContext = createContext<NextActionStore>(pageStore);

// Not useId: two React roots on one page would both start at the same ids and share the page store.
let claimCount = 0;

/**
 * Asks to be the orange next action of this screen. Returns true only when granted: draw the
 * orange form then, and the quiet form otherwise. Pass false for a control that is disabled or not
 * the next step; it then claims nothing. `source` names the piece in the developer warning.
 */
export function useNextAction(wants: boolean, source = "A next action"): boolean {
  const store = useContext(NextActionContext);
  const [id] = useState(() => String(++claimCount));
  const warned = useRef(false);
  const granted = useSyncExternalStore(
    store.subscribe,
    () => wants && store.isGranted(id),
    () => false,
  );

  // Layout effect: the claim is in before the browser paints, so a second orange is never seen.
  useLayoutEffect(() => {
    if (!wants) return undefined;
    const release = store.claim(id);
    if (store.isBlocked(id) && !warned.current && import.meta.env.DEV) {
      warned.current = true;
      console.error(`${source}: this screen already has an orange next action, so this one is drawn quiet.`);
    }
    return release;
  }, [store, id, wants, source]);

  return granted;
}
