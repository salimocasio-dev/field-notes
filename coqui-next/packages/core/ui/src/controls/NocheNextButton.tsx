import type { CourseLanguage } from "../language/course.ts";
import { useNextAction } from "../screen/nextAction.ts";
import { ControlLabel } from "./ControlLabel.tsx";
import "./controls.css";

export interface NocheNextButtonProps {
  readonly label: string;
  /** Absent: the button is disabled and claims nothing. */
  readonly onPress?: (() => void) | undefined;
  /** The 17 px style instead of 18 px. */
  readonly small?: boolean;
  /** Set when the label is course text. */
  readonly course?: CourseLanguage | undefined;
  /** What a screen reader says, when it is not the label. */
  readonly ariaLabel?: string | undefined;
}

/**
 * The orange next action: full width, 56 high. A screen has one. It asks for the orange; a second
 * one on the same screen is drawn quiet (text fill) and a developer warning says so.
 */
export function NocheNextButton({ label, onPress, small = false, course, ariaLabel }: NocheNextButtonProps) {
  const enabled = onPress !== undefined;
  const granted = useNextAction(enabled, "NocheNextButton");
  const look = !enabled ? "disabled" : granted ? "next" : "text";
  return (
    <button
      type="button"
      className="noche-pressable noche-button"
      data-look={look}
      disabled={!enabled}
      aria-label={ariaLabel}
      onClick={onPress}
    >
      <ControlLabel text={label} type={small ? "primarySmall" : "primary"} course={course} />
    </button>
  );
}
