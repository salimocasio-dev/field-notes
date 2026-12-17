import { NocheIcon } from '@coqui/ui';
import './video-styles.css';

export interface VideoBackButtonProps {
  readonly label: string;
  readonly onPress: () => void;
  readonly wrapTestId: string;
}

/** The round back button of every video screen: a 48 px disc with a 24 px back chevron, 2.2 stroke. */
export function VideoBackButton({ label, onPress, wrapTestId }: VideoBackButtonProps) {
  return (
    <div data-testid={wrapTestId}>
      <button
        type="button"
        aria-label={label}
        className="noche-pressable noche-icon-button"
        onClick={onPress}
      >
        <NocheIcon icon="back" size={24} strokeWidth={2.2} />
      </button>
    </div>
  );
}
