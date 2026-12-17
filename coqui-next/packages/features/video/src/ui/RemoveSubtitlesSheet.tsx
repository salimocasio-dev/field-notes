import { NocheNextButton, NocheOutlineButton, typeClass } from '@coqui/ui';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface RemoveSubtitlesSheetProps {
  readonly onConfirm: () => void;
  readonly onCancel: () => void;
}

/** Below-player / inline confirmation sheet for removing user-added subtitles. */
export function RemoveSubtitlesSheet({ onConfirm, onCancel }: RemoveSubtitlesSheetProps) {
  return (
    <section
      aria-label={VIDEO_WORDING.removeSubtitlesTitle}
      data-testid="transcript-remove-sheet"
      className="coqui-video-remove-sheet"
    >
      <h2 className={`${typeClass('sheetTitle')} coqui-video-text`}>
        {VIDEO_WORDING.removeSubtitlesTitle}
      </h2>
      <p className={`${typeClass('body')} coqui-video-label`}>
        {VIDEO_WORDING.removeSubtitlesBody}
      </p>
      <div data-testid="transcript-remove-confirm-wrap">
        <NocheNextButton
          label={VIDEO_WORDING.remove}
          onPress={onConfirm}
          ariaLabel={VIDEO_WORDING.remove}
        />
      </div>
      <div data-testid="transcript-remove-cancel-wrap">
        <NocheOutlineButton
          label={VIDEO_WORDING.cancel}
          onPress={onCancel}
          ariaLabel={VIDEO_WORDING.cancel}
        />
      </div>
    </section>
  );
}
