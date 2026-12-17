import { useCallback, useLayoutEffect, useState, useSyncExternalStore } from 'react';

export interface Box {
  readonly width: number;
  readonly height: number;
}

/** The size of an element, kept current. `null` until it is measured (and always in a DOM with no ResizeObserver). */
export function useBox(): readonly [(element: HTMLElement | null) => void, Box | null] {
  const [element, setElement] = useState<HTMLElement | null>(null);
  const [box, setBox] = useState<Box | null>(null);
  useLayoutEffect(() => {
    if (!element || typeof ResizeObserver === 'undefined') return undefined;
    const read = () => {
      const { width, height } = element.getBoundingClientRect();
      setBox((last) => last && Math.abs(last.width - width) < 0.5 && Math.abs(last.height - height) < 0.5 ? last : { width, height });
    };
    read();
    const watcher = new ResizeObserver(read);
    watcher.observe(element);
    return () => { watcher.disconnect(); };
  }, [element]);
  return [useCallback((next: HTMLElement | null) => { setElement(next); }, []), box];
}

const WIDE_QUERY = '(min-width: 900px)';

function wideMedia(): MediaQueryList | undefined {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function' ? window.matchMedia(WIDE_QUERY) : undefined;
}

/** True when the window is 900 px wide or more: pictures go side by side and the column is 760. */
export function useWide(): boolean {
  return useSyncExternalStore((onChange) => {
    const list = wideMedia();
    list?.addEventListener('change', onChange);
    return () => { list?.removeEventListener('change', onChange); };
  }, () => wideMedia()?.matches ?? false, () => false);
}
