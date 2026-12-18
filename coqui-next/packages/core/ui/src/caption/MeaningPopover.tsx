import { useLayoutEffect, useRef, useState } from "react";
import type { CSSProperties, KeyboardEvent as ReactKeyboardEvent, Ref } from "react";
import { createPortal } from "react-dom";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import { popoverAnchor, popoverPlacementFor } from "./placement.ts";
import type { PopoverPlacement } from "./placement.ts";
import "./popover.css";

export interface MeaningPopoverProps {
  /** The word's button: the popover points at it and follows it. */
  readonly anchor: HTMLElement;
  readonly word: string;
  readonly meaning: string;
  readonly course: CourseLanguage;
  readonly meaningLanguage: CourseLanguage;
  readonly replayLabel: string;
  readonly onReplay?: (() => void) | undefined;
  readonly replayRef?: Ref<HTMLButtonElement>;
  /** Tab and Shift+Tab on the replay button, which is reached only through its word. */
  readonly onReplayKey: (event: ReactKeyboardEvent<HTMLButtonElement>) => void;
}

/** The nearest dialog, else the nearest Noche root, else the page: where the popover is drawn. */
export function popoverHost(anchor: Element): Element {
  return anchor.closest("dialog") ?? anchor.closest("[data-noche-root]") ?? document.body;
}

const tailReach = 5 * Math.SQRT2;

/**
 * The meaning of a tapped word in a dark popover over the word. It is `position: fixed` and placed
 * with physical coordinates set from script, because the word is where it really is on screen, in
 * either direction. It follows scrolling, resizing and the end of an animation.
 */
export function MeaningPopover({ anchor, word, meaning, course, meaningLanguage, replayLabel, onReplay, replayRef, onReplayKey }: MeaningPopoverProps) {
  const box = useRef<HTMLDivElement>(null);
  const [placement, setPlacement] = useState<PopoverPlacement | undefined>(undefined);

  // Measured before the browser paints: the popover is never seen at the wrong place.
  useLayoutEffect(() => {
    const element = box.current;
    if (!element) return undefined;
    const caption = anchor.closest(".noche-caption");
    const place = (): void => {
      const next = popoverPlacementFor({
        anchor: popoverAnchor(anchor.getBoundingClientRect(), caption?.getBoundingClientRect()),
        popover: { width: element.offsetWidth, height: element.offsetHeight },
        area: { width: document.documentElement.clientWidth, height: window.innerHeight },
      });
      setPlacement((previous) =>
        previous && previous.x === next.x && previous.y === next.y && previous.above === next.above && previous.tailX === next.tailX ? previous : next,
      );
    };

    place();
    // Late fonts and caption refits can move the word without a window resize.
    const observer = typeof ResizeObserver === "undefined" ? undefined : new ResizeObserver(place);
    observer?.observe(element);
    observer?.observe(anchor);
    if (caption) observer?.observe(caption);
    window.addEventListener("resize", place);
    document.addEventListener("scroll", place, true);
    // An ancestor that slid in, a sheet, has reached its place.
    document.addEventListener("animationend", place, true);
    document.addEventListener("animationcancel", place, true);
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", place);
      document.removeEventListener("scroll", place, true);
      document.removeEventListener("animationend", place, true);
      document.removeEventListener("animationcancel", place, true);
    };
  }, [anchor, word, meaning]);

  const position: CSSProperties = placement
    ? { left: placement.x, top: placement.y }
    : { left: 0, top: 0, visibility: "hidden" };
  const tail: CSSProperties = placement ? { left: placement.tailX - tailReach } : {};
  const meaningAttributes = courseAttributes(meaningLanguage);

  return createPortal(
    <div ref={box} className="noche-popover" data-noche-popover="" data-above={placement?.above === false ? "false" : "true"} style={position}>
      <span className="noche-popover__tail" style={tail} aria-hidden="true" />
      <div className="noche-popover__text" aria-hidden="true">
        <span {...courseAttributes(course)} translate="no" className={`${typeClass("row")} noche-popover__word`}>
          {word}
        </span>
        <span {...meaningAttributes} translate="no" className={`${typeClass("body")} noche-popover__meaning`}>
          {meaning}
        </span>
      </div>
      {/* Out of the native Tab order: the word sends the focus here, and this button sends it on. */}
      {onReplay && (
        <button ref={replayRef} type="button" tabIndex={-1} className="noche-popover__replay" aria-label={replayLabel} onClick={onReplay} onKeyDown={onReplayKey}>
          <span className="noche-popover__disc">
            <NocheIcon icon="speaker" size={22} />
          </span>
        </button>
      )}
    </div>,
    popoverHost(anchor),
  );
}
