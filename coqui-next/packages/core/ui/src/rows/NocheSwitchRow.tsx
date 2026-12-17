import { useId } from "react";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import "../controls/controls.css";
import "./rows.css";

export interface NocheSwitchRowProps {
  readonly label: string;
  readonly subtitle?: string | undefined;
  readonly checked: boolean;
  /** Absent: the row is disabled. */
  readonly onChange?: ((checked: boolean) => void) | undefined;
  /** The 1 px line above the row. */
  readonly showTopBorder?: boolean;
  /** Set when the label and subtitle are course text. */
  readonly course?: CourseLanguage | undefined;
}

/**
 * A full-width toggle row, 52 high. The whole row is the one switch, so a tap anywhere on it
 * flips it. The name is the label and the description is the subtitle.
 */
export function NocheSwitchRow({ label, subtitle, checked, onChange, showTopBorder = true, course }: NocheSwitchRowProps) {
  const id = useId();
  const labelId = `${id}-label`;
  const subtitleId = `${id}-subtitle`;
  const attributes = course ? { ...courseAttributes(course), translate: "no" as const } : {};
  return (
    <button
      type="button"
      role="switch"
      className="noche-pressable noche-switch-row"
      aria-checked={checked}
      aria-labelledby={labelId}
      aria-describedby={subtitle === undefined ? undefined : subtitleId}
      data-checked={checked ? "true" : "false"}
      data-top-border={showTopBorder ? "true" : "false"}
      data-subtitle={subtitle === undefined ? "false" : "true"}
      disabled={onChange === undefined}
      onClick={() => {
        onChange?.(!checked);
      }}
    >
      <span className="noche-switch-row__text">
        <span id={labelId} {...attributes} className={`${typeClass("switchLabel")} noche-switch-row__label`}>
          {label}
        </span>
        {subtitle !== undefined && (
          <span id={subtitleId} {...attributes} className={`${typeClass("switchSubtitle")} noche-switch-row__subtitle`}>
            {subtitle}
          </span>
        )}
      </span>
      <span className="noche-switch-row__track" aria-hidden="true">
        <span className="noche-switch-row__knob" />
      </span>
    </button>
  );
}
