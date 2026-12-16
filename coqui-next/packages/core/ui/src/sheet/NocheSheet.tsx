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
  /** Every way out calls this: the close button, Escape, the scrim and a drag down. */
  readonly onClose: () => void;
  readonly closeLabel?: string;
  readonly children: ReactNode;
}

/** How far the sheet is dragged down, in CSS px, before letting go closes it. */
export const nocheSheetDragToClose = 72;

function OpenSheet({ title, titleCourse, onClose, closeLabel, children }: Omit<NocheSheetProps, "open">) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [store] = useState(() => new NextActionStore());
  const [drag, setDrag] = useState(0);
  const [dragging, setDragging] = useState(false);
  const dragFrom = useRef(0);
  const dragged = useRef(0);
  const closeNow = useRef(onClose);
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

  useEffect(() => {
    closeNow.current = onClose;
  });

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
        onCancel={(event) => {
          event.preventDefault();
          if (!escapeWasHandled()) onClose();
        }}
        onPointerDown={(event) => {
          scrimDown.current = event.target === event.currentTarget;
        }}
        // On click, not on pointerup: the click a touch makes afterwards must not land on the page.
        onClick={(event) => {
          const onScrim = scrimDown.current && event.target === event.currentTarget;
          scrimDown.current = false;
          if (onScrim) onClose();
        }}
        // Chrome closes a dialog on a second Escape even when the first was cancelled.
        onClose={(event) => {
          if (!leaving.current && !event.currentTarget.open) closeNow.current();
        }}
      >
        <div className="noche-sheet__stage">
          <div className="noche-sheet__surface" style={drag > 0 ? { transform: `translateY(${String(drag)}px)` } : undefined}>
            <div className="noche-sheet__grab" onPointerDown={startDrag}>
              <span className="noche-sheet__handle" />
              <div className="noche-sheet__header">
                <h2 id={titleId} {...titleAttributes} className={`${typeClass("pageTitle")} noche-sheet__title`}>
                  {title}
                </h2>
                <NocheIconButton icon="close" label={closeLabel ?? a11yLabel("closeSheet")} onPress={onClose} />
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
 * It is its own scope for the one orange next action.
 */
export function NocheSheet({ open, ...rest }: NocheSheetProps) {
  return open ? <OpenSheet {...rest} /> : null;
}
