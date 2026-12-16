import type { CourseLanguage } from "../language/course.ts";
import { ControlLabel } from "./ControlLabel.tsx";
import "./controls.css";

export interface NocheTextButtonProps {
  readonly label: string;
  /** Absent: the button is disabled. */
  readonly onPress?: (() => void) | undefined;
  /** The 18 px style instead of 17 px. */
  readonly large?: boolean;
  readonly course?: CourseLanguage | undefined;
  readonly ariaLabel?: string | undefined;
}

/** A full-width button with the text colour as its fill and the ground colour as its label. Never orange. */
export function NocheTextButton({ label, onPress, large = false, course, ariaLabel }: NocheTextButtonProps) {
  const enabled = onPress !== undefined;
  return (
    <button
      type="button"
      className="noche-pressable noche-button"
      data-look={enabled ? "text" : "disabled"}
      disabled={!enabled}
      aria-label={ariaLabel}
      onClick={onPress}
    >
      <ControlLabel text={label} type={large ? "primary" : "primarySmall"} course={course} />
    </button>
  );
}
