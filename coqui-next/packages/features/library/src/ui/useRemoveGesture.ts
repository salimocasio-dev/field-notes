import {
  type KeyboardEvent,
  type MouseEvent,
  type PointerEvent,
  useCallback,
  useEffect,
  useRef,
} from "react";

/** How long a pointer is held, without moving, before it asks to remove (Flutter `onLongPress`). */
export const LONG_PRESS_MS = 500;
const MOVE_SLOP_PX = 10;

export interface RemoveGestureHandlers {
  readonly onPointerDown: (event: PointerEvent<HTMLElement>) => void;
  readonly onPointerMove: (event: PointerEvent<HTMLElement>) => void;
  readonly onPointerUp: () => void;
  readonly onPointerCancel: () => void;
  readonly onPointerLeave: () => void;
  readonly onContextMenu: (event: MouseEvent<HTMLElement>) => void;
  readonly onKeyDown: (event: KeyboardEvent<HTMLElement>) => void;
  /** True once, right after a long press: the click that follows it must not open the book. */
  readonly consumeLongPress: () => boolean;
}

/**
 * The ways to ask to remove a shelf item without a button on it: a long press (pointer held 500 ms
 * without moving), the context menu, and Delete or Backspace on the focused cover.
 */
export function useRemoveGesture(onRemove: (() => void) | undefined): RemoveGestureHandlers {
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const origin = useRef<{ x: number; y: number } | null>(null);
  const fired = useRef(false);
  const callback = useRef(onRemove);
  callback.current = onRemove;

  const clear = useCallback((): void => {
    if (timer.current !== null) clearTimeout(timer.current);
    timer.current = null;
    origin.current = null;
  }, []);

  useEffect(() => clear, [clear]);

  const onPointerDown = useCallback(
    (event: PointerEvent<HTMLElement>): void => {
      if (callback.current === undefined) return;
      if (event.pointerType === "mouse" && event.button !== 0) return;
      fired.current = false;
      clear();
      origin.current = { x: event.clientX, y: event.clientY };
      timer.current = setTimeout(() => {
        timer.current = null;
        origin.current = null;
        fired.current = true;
        callback.current?.();
      }, LONG_PRESS_MS);
    },
    [clear],
  );

  const onPointerMove = useCallback(
    (event: PointerEvent<HTMLElement>): void => {
      const start = origin.current;
      if (start === null) return;
      if (Math.hypot(event.clientX - start.x, event.clientY - start.y) > MOVE_SLOP_PX) clear();
    },
    [clear],
  );

  const onContextMenu = useCallback(
    (event: MouseEvent<HTMLElement>): void => {
      if (callback.current === undefined) return;
      event.preventDefault();
      clear();
      callback.current();
    },
    [clear],
  );

  const onKeyDown = useCallback((event: KeyboardEvent<HTMLElement>): void => {
    if (callback.current === undefined) return;
    if (event.key !== "Delete" && event.key !== "Backspace") return;
    event.preventDefault();
    callback.current();
  }, []);

  const consumeLongPress = useCallback((): boolean => {
    const was = fired.current;
    fired.current = false;
    return was;
  }, []);

  return {
    onPointerDown,
    onPointerMove,
    onPointerUp: clear,
    onPointerCancel: clear,
    onPointerLeave: clear,
    onContextMenu,
    onKeyDown,
    consumeLongPress,
  };
}
