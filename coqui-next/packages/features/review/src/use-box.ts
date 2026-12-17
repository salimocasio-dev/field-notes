import { useCallback, useLayoutEffect, useState } from 'react';
import { WIDE_BREAKPOINT } from './layout';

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

/**
 * True when the review screen itself (not the window) is 900 px wide or more. Give the returned function
 * to an element inside the screen: it measures the nearest `.review-screen`.
 */
export function useWide(): readonly [(element: HTMLElement | null) => void, boolean] {
  const [element, setElement] = useState<HTMLElement | null>(null);
  const [wide, setWide] = useState(false);
  useLayoutEffect(() => {
    const frame = element?.closest('.review-screen');
    if (!frame || typeof ResizeObserver === 'undefined') return undefined;
    const read = () => { setWide(frame.getBoundingClientRect().width >= WIDE_BREAKPOINT); };
    read();
    const watcher = new ResizeObserver(read);
    watcher.observe(frame);
    return () => { watcher.disconnect(); };
  }, [element]);
  return [useCallback((next: HTMLElement | null) => { setElement(next); }, []), wide];
}
