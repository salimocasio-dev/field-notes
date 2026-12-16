import { useRef, useState } from "react";
import type { TransitionEvent } from "react";
import { a11yLabel } from "../a11y/labels.ts";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import type { NocheIconData, NocheIconName } from "../icons/icons.ts";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { useReducedMotion } from "../motion/useReducedMotion.ts";
import { useNextAction } from "../screen/nextAction.ts";
import { typeClass } from "../tokens/type.ts";
import "../controls/controls.css";
import "./tag.css";

export type NocheTagKind = "rest" | "named" | "next" | "here" | "locked";

/** Where the name opens to. The icon stays at the other edge for `start` and `end`. */
export type NocheTagGrow = "start" | "end" | "center";

export interface NocheTagProps {
  readonly kind: NocheTagKind;
  /** The glyph, 16 px. A `locked` tag always draws the padlock instead. */
  readonly icon?: NocheIconName | NocheIconData | undefined;
  /** The place's name, course text. Absent: an icon-only tag. */
  readonly name?: string | undefined;
  /** The language of the name. */
  readonly course: CourseLanguage;
  readonly grow?: NocheTagGrow;
  /** Absent: the tag is not a button. */
  readonly onPress?: (() => void) | undefined;
  /** What a screen reader says when it is not the name, in English. */
  readonly label?: string | undefined;
}

/** The invisible ear around the 32 px chip, on every side. */
export const nocheTagTouchInset = 8;
/** The widest the chip gets; a longer name ends in an ellipsis. */
export const nocheTagMaxChipWidth = 176;
export const nocheTagIconSize = 16;

/**
 * A room or place name chip: a borderless 32 px chip inside a 48 px touch box. Five kinds.
 * `next` is the orange one and asks the screen for it; when it is not granted it draws as `named`.
 */
export function NocheTag({ kind, icon, name, course, grow = "end", onPress, label }: NocheTagProps) {
  const reduced = useReducedMotion();
  const granted = useNextAction(kind === "next", "NocheTag");
  const shownKind: NocheTagKind = kind === "next" && !granted ? "named" : kind;
  const locked = shownKind === "locked";
  const glyph = locked ? "lock" : icon;
  const open = name !== undefined && shownKind !== "rest";

  // A name that goes away stays drawn until the chip has closed over it.
  const lastName = useRef(name);
  if (name !== undefined) lastName.current = name;
  const [closedFor, setClosedFor] = useState<string | undefined>(undefined);
  if (name !== undefined && closedFor !== undefined) setClosedFor(undefined);
  const closing = name === undefined && !reduced && lastName.current !== closedFor;
  const drawn = name ?? (closing ? lastName.current : undefined);

  function settled(event: TransitionEvent<HTMLElement>): void {
    if (event.propertyName === "grid-template-columns" && !open) setClosedFor(lastName.current);
  }

  const chip = (
    <span className="noche-tag__chip">
      {glyph !== undefined && <NocheIcon icon={glyph} size={nocheTagIconSize} />}
      {glyph !== undefined && <span className="noche-tag__gap" />}
      {drawn !== undefined && (
        <span className="noche-tag__reveal" onTransitionEnd={settled}>
          <span className="noche-tag__clip">
            <span {...courseAttributes(course)} translate="no" aria-hidden="true" className={`${typeClass("buttonStrong")} noche-tag__name`}>
              {drawn}
            </span>
            <span className="noche-tag__inset" />
          </span>
        </span>
      )}
    </span>
  );
  const spoken = (
    <>
      {name !== undefined && (
        <span {...courseAttributes(course)} translate="no" className="noche-visually-hidden">
          {name}
        </span>
      )}
      {label !== undefined && (
        <span lang="en" className="noche-visually-hidden">
          {label}
        </span>
      )}
      {locked && (
        <span lang="en" className="noche-visually-hidden">
          {name !== undefined || label !== undefined ? ", " : ""}
          {a11yLabel("locked")}
        </span>
      )}
    </>
  );
  const shared = {
    className: "noche-tag",
    "data-kind": shownKind,
    "data-grow": grow,
    "data-open": open ? "true" : "false",
    "data-icon": glyph === undefined ? "false" : "true",
    "aria-current": shownKind === "here" ? ("location" as const) : undefined,
  };

  if (onPress === undefined) {
    return (
      <span {...shared}>
        {chip}
        {spoken}
      </span>
    );
  }
  return (
    <button type="button" {...shared} className="noche-pressable noche-tag" onClick={onPress}>
      {chip}
      {spoken}
    </button>
  );
}
