import { useSyncExternalStore } from "react";
import { nocheMotion } from "./motion.ts";
import type { NocheMotionData } from "./motion.ts";

const query = "(prefers-reduced-motion: reduce)";

function media(): MediaQueryList | undefined {
  return typeof window !== "undefined" && typeof window.matchMedia === "function" ? window.matchMedia(query) : undefined;
}

/** True when the system asks for reduced motion. Without `matchMedia` the answer is yes: nothing moves. */
export function prefersReducedMotion(): boolean {
  return media()?.matches ?? true;
}

function subscribe(onChange: () => void): () => void {
  const list = media();
  if (!list) return () => undefined;
  list.addEventListener("change", onChange);
  return () => {
    list.removeEventListener("change", onChange);
  };
}

/** Follows the system setting live. */
export function useReducedMotion(): boolean {
  return useSyncExternalStore(subscribe, prefersReducedMotion, () => true);
}

/** The motion tokens that apply now. */
export function useNocheMotion(): NocheMotionData {
  return useReducedMotion() ? nocheMotion.reduced : nocheMotion.normal;
}
