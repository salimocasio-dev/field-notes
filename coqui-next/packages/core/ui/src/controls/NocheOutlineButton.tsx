import type { CourseLanguage } from "../language/course.ts";
import { ControlLabel } from "./ControlLabel.tsx";
import "./controls.css";

export interface NocheOutlineButtonProps {
  readonly label: string;
  /** Absent: the button is disabled. */
  readonly onPress?: (() => void) | undefined;
  /** Full width (default) or as wide as the label. */
  readonly expand?: boolean;
  readonly course?: CourseLanguage | undefined;
  readonly ariaLabel?: string | undefined;
}

/** A 48 high outline button: 1 px text-colour border, transparent fill. */
export function NocheOutlineButton({ label, onPress, expand = true, course, ariaLabel }: NocheOutlineButtonProps) {
  const enabled = onPress !== undefined;
  return (
    <button
      type="button"
      className="noche-pressable noche-outline-button"
      data-expand={expand ? "true" : "false"}
      data-look={enabled ? "on" : "disabled"}
      disabled={!enabled}
      aria-label={ariaLabel}
      onClick={onPress}
    >
      <ControlLabel text={label} type="buttonStrong" course={course} />
    </button>
  );
}
