import type { ReactNode } from "react";
import type { CourseLanguage } from "../language/course.ts";
import { a11yLabel } from "../a11y/labels.ts";
import { courseAttributes } from "../language/course.ts";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import { ControlLabel } from "./ControlLabel.tsx";
import "./controls.css";

export interface NochePillProps {
  readonly label?: string | undefined;
  /** Set when the label is course text. */
  readonly course?: CourseLanguage | undefined;
  readonly onPress?: (() => void) | undefined;
  /** Present: a toggle. True is the filled form. Absent: a plain button. */
  readonly selected?: boolean | undefined;
  /** A dashed 48 px pill with a padlock: not open yet. */
  readonly locked?: boolean;
  readonly leading?: ReactNode;
  readonly trailing?: ReactNode;
  readonly ariaLabel?: string | undefined;
}

/** A 48 high pill: outline, selected (text fill), or locked (dashed, padlock). */
export function NochePill({ label, course, onPress, selected, locked = false, leading, trailing, ariaLabel }: NochePillProps) {
  if (locked) {
    return (
      <button
        type="button"
        className="noche-pressable noche-pill"
        data-look="locked"
        aria-disabled={onPress === undefined ? "true" : undefined}
        aria-label={ariaLabel}
        onClick={onPress}
      >
        <NocheIcon icon="lock" size={20} />
        {ariaLabel === undefined && (
          <>
            {label !== undefined && (
              <span {...(course ? { ...courseAttributes(course), translate: "no" as const } : { lang: "en" })} className="noche-visually-hidden">
                {label}
              </span>
            )}
            <span lang="en" className="noche-visually-hidden">
              {label !== undefined ? ", " : ""}
              {a11yLabel("locked")}
            </span>
          </>
        )}
      </button>
    );
  }
  return (
    <button
      type="button"
      className="noche-pressable noche-pill"
      data-look={selected === true ? "selected" : "outline"}
      aria-pressed={selected}
      aria-disabled={onPress === undefined ? "true" : undefined}
      aria-label={ariaLabel}
      onClick={onPress}
    >
      {leading}
      {label !== undefined && <ControlLabel text={label} type={selected === true ? "buttonStrong" : "button"} course={course} />}
      {trailing}
    </button>
  );
}
