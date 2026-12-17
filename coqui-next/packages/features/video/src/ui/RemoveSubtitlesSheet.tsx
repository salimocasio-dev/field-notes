import { NocheTextButton, typeClass } from '@coqui/ui';
import { useEffect, useId, useRef } from 'react';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface RemoveSubtitlesSheetProps {
  readonly onConfirm: () => void;
  readonly onCancel: () => void;
  /** A card in the page flow (rounded all round) instead of a bottom sheet with a handle. */
  readonly inline?: boolean;
  /** A modal dialog over the page: labelled, focus starts on Cancel, Escape cancels. */
  readonly modal?: boolean;
}

/** Confirmation for removing the learner's own subtitles. */
export function RemoveSubtitlesSheet({
  onConfirm,
  onCancel,
  inline = false,
  modal = false,
}: RemoveSubtitlesSheetProps) {
  const titleId = useId();
  const cancelRef = useRef<HTMLButtonElement | null>(null);
  useEffect(() => {
    if (modal) cancelRef.current?.focus();
  }, [modal]);
  return (
    <section
      {...(modal
        ? { role: 'dialog', 'aria-modal': true, 'aria-labelledby': titleId }
        : { 'aria-label': VIDEO_WORDING.removeSubtitlesTitle })}
      data-testid="transcript-remove-sheet"
      data-inline={inline ? 'true' : 'false'}
      className="coqui-video-remove-sheet"
    >
      {!inline && <div aria-hidden="true" className="coqui-video-sheet-handle" />}
      <h2 id={titleId} className={`coqui-video-remove-title ${typeClass('sheetTitle')} coqui-video-text`}>
        {VIDEO_WORDING.removeSubtitlesTitle}
      </h2>
      <p className={`coqui-video-remove-body ${typeClass('body')} coqui-video-label`}>
        {VIDEO_WORDING.removeSubtitlesBody}
      </p>
      <div data-testid="transcript-remove-confirm-wrap" className="coqui-video-remove-confirm">
        <NocheTextButton
          label={VIDEO_WORDING.remove}
          onPress={onConfirm}
          ariaLabel={VIDEO_WORDING.remove}
        />
      </div>
      <button
        ref={cancelRef}
        type="button"
        data-testid="transcript-remove-cancel"
        aria-label={VIDEO_WORDING.cancel}
        className={`noche-pressable coqui-video-remove-cancel ${typeClass('bodyLarge')}`}
        onClick={onCancel}
      >
        {VIDEO_WORDING.cancel}
      </button>
    </section>
  );
}
