import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import type { PointerEvent as ReactPointerEvent, ReactNode } from "react";
import { a11yLabel } from "../a11y/labels.ts";
import { NocheIconButton } from "../controls/NocheIconButton.tsx";
import { escapeWasHandled } from "../internal/escape.ts";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { NextActionContext, NextActionStore } from "../screen/nextAction.ts";
import { typeClass } from "../tokens/type.ts";
import "./sheet.css";

export interface NocheSheetProps {
  /** False renders nothing. */
  readonly open: boolean;
  /** The title that labels the dialog. English unless `titleCourse` is given. */
  readonly title: string;
  readonly titleCourse?: CourseLanguage;
  /**
   * Every way out calls this: the close button, Escape, the scrim and a drag down. It is never
   * called while `dismissible` is false.
   */
  readonly onClose: () => void;
  /**
   * Default true. False means the person cannot close the sheet: no close button, and Escape, the
   * scrim and a drag do nothing. Only the caller closes it, by setting `open` to false.
   */
  readonly dismissible?: boolean | undefined;
  readonly closeLabel?: string;
  readonly children: ReactNode;
}

/** How far the sheet is dragged down, in CSS px, before letting go closes it. */
export const nocheSheetDragToClose = 72;

/** Shows a natively closed dialog as modal again and puts the focus back where it was in the sheet. */
function showAgain(dialog: HTMLDialogElement, before: HTMLElement | null): void {
  dialog.showModal();
  if (before?.isConnected && dialog.contains(before)) before.focus();
}

/** The title is made focusable only when the focus has to land on it, so it never takes the opening focus. */
function focusTitle(heading: HTMLHeadingElement | null): void {
  if (!heading) return;
  heading.tabIndex = -1;
  heading.focus();
}

function OpenSheet({ title, titleCourse, onClose, dismissible = true, closeLabel, children }: Omit<NocheSheetProps, "open">) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [store] = useState(() => new NextActionStore());
  const [drag, setDrag] = useState(0);
  const [dragging, setDragging] = useState(false);
  const dragFrom = useRef(0);
  const dragged = useRef(0);
  const titleRef = useRef<HTMLHeadingElement>(null);
  // The one way out: a sheet that cannot be dismissed never reports a close.
  const requestClose = (): void => {
    if (dismissible) onClose();
  };
  const closeNow = useRef(requestClose);
  // The control inside the sheet that last had focus. A forced close sends focus to the opener.
  const lastFocus = useRef<HTMLElement | null>(null);
  const wasDismissible = useRef(dismissible);
  const scrimDown = useRef(false);
  // True while this component is being taken down, so its own close() is not reported as a close.
  const leaving = useRef(false);

  // showModal gives the focus trap, the inert page, Escape and the focus return. Closing it by
  // hand on unmount returns the focus too, which removing the node alone does not.
  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return undefined;
    leaving.current = false;
    if (!dialog.open) dialog.showModal();
    return () => {
      leaving.current = true;
      if (dialog.open) dialog.close();
    };
  }, []);

  // A layout effect, so the guard is in force as soon as the prop changes.
  useLayoutEffect(() => {
    closeNow.current = requestClose;
  });

  // The sheet turns busy or free while open. Only on a change, never on mount, so the focus
  // showModal chose on opening stays.
  useLayoutEffect(() => {
    const was = wasDismissible.current;
    wasDismissible.current = dismissible;
    const dialog = dialogRef.current;
    if (was === dismissible || leaving.current || !dialog) return;
    // A close that came in meanwhile is undone before its queued event can report it.
    if (!dialog.open) showAgain(dialog, lastFocus.current);
    // A drag under way stops, and the offset goes.
    if (!dismissible) {
      dragged.current = 0;
      setDragging(false);
      setDrag(0);
    }
    // Focus is lost when the focused control has gone, or is disabled (Chrome lets go of it only at the next frame).
    const active = document.activeElement;
    if (!active || !dialog.contains(active) || active.matches(":disabled")) focusTitle(titleRef.current);
  }, [dismissible]);

  useEffect(() => {
    if (!dragging) return undefined;
    const move = (event: PointerEvent): void => {
      dragged.current = Math.max(0, event.clientY - dragFrom.current);
      setDrag(dragged.current);
    };
    const end = (): void => {
      setDragging(false);
      setDrag(0);
      if (dragged.current > nocheSheetDragToClose) closeNow.current();
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", end);
    window.addEventListener("pointercancel", end);
    return () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", end);
      window.removeEventListener("pointercancel", end);
    };
  }, [dragging]);

  function startDrag(event: ReactPointerEvent<HTMLElement>): void {
    if (!dismissible) return;
    if (event.target instanceof Element && event.target.closest("button")) return;
    dragFrom.current = event.clientY;
    dragged.current = 0;
    setDragging(true);
  }

  const titleAttributes = titleCourse ? { ...courseAttributes(titleCourse), translate: "no" as const } : {};
  return (
    <NextActionContext value={store}>
      <dialog
        ref={dialogRef}
        className="noche-sheet"
        data-screen=""
        aria-labelledby={titleId}
        // The platform's own switch for Chrome's second-Escape close. Absent, as before, by default.
        closedby={dismissible ? undefined : "none"}
        onFocus={(event) => {
          const target = event.target;
          if (target instanceof HTMLElement && event.currentTarget.contains(target)) lastFocus.current = target;
        }}
        onCancel={(event) => {
          event.preventDefault();
          if (!escapeWasHandled()) requestClose();
        }}
        onPointerDown={(event) => {
          scrimDown.current = dismissible && event.target === event.currentTarget;
        }}
        // On click, not on pointerup: the click a touch makes afterwards must not land on the page.
        onClick={(event) => {
          const onScrim = scrimDown.current && event.target === event.currentTarget;
          scrimDown.current = false;
          if (onScrim) requestClose();
        }}
        // Chrome closes a dialog on a second Escape even when the first was cancelled. A sheet that
        // cannot be dismissed is shown again, with the focus back where it was.
        onClose={(event) => {
          const element = event.currentTarget;
          if (leaving.current || element.open) return;
          if (dismissible) {
            closeNow.current();
            return;
          }
          showAgain(element, lastFocus.current);
        }}
      >
        <div className="noche-sheet__stage">
          <div className="noche-sheet__surface" style={drag > 0 ? { transform: `translateY(${String(drag)}px)` } : undefined}>
            <div className={dismissible ? "noche-sheet__grab" : "noche-sheet__grab noche-sheet__grab--fixed"} onPointerDown={startDrag}>
              <span className="noche-sheet__handle" />
              <div className="noche-sheet__header">
                <h2 id={titleId} ref={titleRef} {...titleAttributes} className={`${typeClass("pageTitle")} noche-sheet__title`}>
                  {title}
                </h2>
                {dismissible ? <NocheIconButton icon="close" label={closeLabel ?? a11yLabel("closeSheet")} onPress={onClose} /> : null}
              </div>
            </div>
            <div className="noche-sheet__body">{children}</div>
          </div>
        </div>
      </dialog>
    </NextActionContext>
  );
}

/**
 * A bottom sheet in a native modal dialog: focus stays inside, the page behind is inert, Escape
 * and a press on the scrim close it, and so does a drag of the handle or header down.
 * With `dismissible={false}` none of those work and there is no close button: only the caller
 * closes it, by setting `open` to false.
 * It is its own scope for the one orange next action.
 */
export function NocheSheet({ open, ...rest }: NocheSheetProps) {
  return open ? <OpenSheet {...rest} /> : null;
}
