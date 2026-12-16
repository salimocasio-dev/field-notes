import { NocheIcon } from "../icons/NocheIcon.tsx";
import "./controls.css";

export interface NocheMapDiscProps {
  /** What a screen reader says. */
  readonly label: string;
  readonly onPress?: (() => void) | undefined;
  /** The Map is the page now. */
  readonly current?: boolean;
}

/**
 * The Map disc: a 56 px orange disc in a 4 px ground ring, raised above the tab bar on every screen.
 * It is the one documented exception to the single-next-action rule: it is always orange and makes
 * no claim on the screen's next action, so it can sit beside the real one.
 */
export function NocheMapDisc({ label, onPress, current = false }: NocheMapDiscProps) {
  return (
    <button
      type="button"
      className="noche-pressable noche-map-disc"
      aria-label={label}
      aria-current={current ? "page" : undefined}
      disabled={onPress === undefined}
      onClick={onPress}
    >
      <NocheIcon icon="map" size={26} strokeWidth={2.2} />
    </button>
  );
}
