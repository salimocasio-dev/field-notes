import { NocheIcon } from "../icons/NocheIcon.tsx";
import type { NocheIconData, NocheIconName } from "../icons/icons.ts";
import "./controls.css";

export interface NocheIconButtonProps {
  readonly icon: NocheIconName | NocheIconData;
  /** What a screen reader says. An icon alone names nothing. */
  readonly label: string;
  readonly onPress?: (() => void) | undefined;
  /** Icon size in CSS px. */
  readonly iconSize?: number;
}

/** A 48 px round icon button. */
export function NocheIconButton({ icon, label, onPress, iconSize = 24 }: NocheIconButtonProps) {
  return (
    <button
      type="button"
      className="noche-pressable noche-icon-button"
      aria-label={label}
      disabled={onPress === undefined}
      onClick={onPress}
    >
      <NocheIcon icon={icon} size={iconSize} />
    </button>
  );
}
