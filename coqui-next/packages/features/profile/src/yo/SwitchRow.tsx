import { typeClass } from "@coqui/ui";
import { useId } from "react";

export interface SwitchRowProps {
  readonly label: string;
  readonly subtitle: string;
  readonly checked: boolean;
  readonly disabled: boolean;
  readonly onToggle: () => void;
  readonly testId?: string;
}

/**
 * A label and a subtitle with a 52 by 32 switch at the end (Flutter `NocheSwitchRow`). The
 * whole row is the control: one switch whose name is the label and whose description is the
 * subtitle, and the track is only its picture.
 */
export function SwitchRow({ label, subtitle, checked, disabled, onToggle, testId }: SwitchRowProps) {
  const subtitleId = useId();
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      aria-describedby={subtitleId}
      disabled={disabled}
      data-testid={testId}
      className="profile-switch-row"
      onClick={onToggle}
    >
      <span className="profile-switch-row__text">
        <span className={`${typeClass("rowTitle")} profile-switch-row__title`}>{label}</span>
        <span id={subtitleId} className={`${typeClass("bodySmall")} profile-muted`}>
          {subtitle}
        </span>
      </span>
      <span className="profile-switch-track" aria-hidden="true">
        <span className="profile-switch-knob" />
      </span>
    </button>
  );
}
