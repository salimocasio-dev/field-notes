import { useLayoutEffect, useRef, useState, type RefObject } from 'react';

export interface ScreenBox {
  readonly width: number;
  readonly height: number;
}

function windowBox(): ScreenBox {
  if (typeof window === 'undefined') return { width: 400, height: 800 };
  return {
    width: window.innerWidth > 0 ? window.innerWidth : 400,
    height: window.innerHeight > 0 ? window.innerHeight : 800,
  };
}

/**
 * What the screen is given: the width and height of the element that hosts it, less the block
 * padding the screen keeps clear for the device's safe areas. Null where nothing is laid out yet.
 * `root` is any element inside the screen.
 */
export function measureScreenBox(root: HTMLElement): ScreenBox | null {
  const screen = root.closest<HTMLElement>('[data-screen]');
  const host = screen?.parentElement;
  if (screen === null || host === null || host === undefined) return null;
  const width = host.clientWidth;
  const height = host.clientHeight;
  if (width <= 0 || height <= 0) return null;
  const style = window.getComputedStyle(screen);
  const insets = (Number.parseFloat(style.paddingTop) || 0) + (Number.parseFloat(style.paddingBottom) || 0);
  return { width, height: Math.max(0, height - insets) };
}

/**
 * The size the screen is given, kept current with a `ResizeObserver` on its host. Without a laid-out
 * host (a test DOM) it follows the window instead. Put `ref` on an element inside the screen.
 */
export function useScreenBox(): { readonly ref: RefObject<HTMLDivElement | null>; readonly box: ScreenBox } {
  const ref = useRef<HTMLDivElement | null>(null);
  const [box, setBox] = useState<ScreenBox>(windowBox);

  useLayoutEffect(() => {
    const root = ref.current;
    const update = (): void => {
      const next = (root === null ? null : measureScreenBox(root)) ?? windowBox();
      setBox((prev) => (prev.width === next.width && prev.height === next.height ? prev : next));
    };
    update();
    window.addEventListener('resize', update);
    const host = root?.closest('[data-screen]')?.parentElement ?? null;
    const observer =
      host !== null && typeof ResizeObserver !== 'undefined' ? new ResizeObserver(update) : null;
    if (host !== null) observer?.observe(host);
    return () => {
      window.removeEventListener('resize', update);
      observer?.disconnect();
    };
  }, []);

  return { ref, box };
}
