import { NocheIcon, typeClass } from '@coqui/ui';
import { useEffect, useRef } from 'react';
import type { KeepState } from '../transcripts/keep-word.ts';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface TranscriptWordCardProps {
  readonly word: string;
  readonly meaning: string | null;
  readonly keepState: KeepState;
  readonly canKeep: boolean;
  readonly askingMeaning: boolean;
  readonly meaningMissing: boolean;
  readonly meaningText: string;
  readonly onClose: () => void;
  readonly onKeep: () => void;
  readonly onMeaningChange: (value: string) => void;
}

/**
 * The tapped-word card sits under the lines, never over the player.
 * Shows the word, its meaning (or `VIDEO_WORDING.noMeaning`), and the
 * `"Learn this word"` action / typed-meaning input / `"In Repaso."` badge.
 * Never shows a Known/Learning/New status label.
 */
export function TranscriptWordCard({
  word,
  meaning,
  keepState,
  canKeep,
  askingMeaning,
  meaningMissing,
  meaningText,
  onClose,
  onKeep,
  onMeaningChange,
}: TranscriptWordCardProps) {
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    if (askingMeaning || meaningMissing) {
      inputRef.current?.focus();
    }
  }, [askingMeaning, meaningMissing]);

  const showAsking = askingMeaning && keepState === 'notKept';

  return (
    <div data-testid="transcript-card" className="coqui-video-word-card">
      <div className="coqui-video-word-card-top">
        <div className="coqui-video-stack-xs">
          <div data-testid="transcript-card-word" className={`${typeClass('row')} coqui-video-text`}>
            {word}
          </div>
          <div
            data-testid="transcript-card-meaning"
            className={`${typeClass('body')} ${meaning === null ? 'coqui-video-label' : 'coqui-video-text'}`}
          >
            {meaning ?? VIDEO_WORDING.noMeaning}
          </div>
        </div>
        <button
          type="button"
          data-testid="transcript-card-close"
          aria-label={VIDEO_WORDING.closeCard}
          className="noche-pressable noche-icon-button"
          onClick={onClose}
        >
          <NocheIcon icon="close" size={20} />
        </button>
      </div>

      {showAsking && (
        <div className="coqui-video-stack-xs">
          <label className="coqui-video-input-label">
            <span className={`${typeClass('label')} coqui-video-label`}>
              {VIDEO_WORDING.meaningLabel}
            </span>
            <input
              ref={inputRef}
              type="text"
              data-testid="transcript-card-meaning-field"
              className={`${typeClass('body')} coqui-video-input`}
              placeholder={VIDEO_WORDING.meaningHint}
              value={meaningText}
              onChange={(event) => {
                onMeaningChange(event.target.value);
              }}
              onKeyDown={(event) => {
                if (event.key === 'Enter') {
                  event.preventDefault();
                  onKeep();
                }
              }}
            />
          </label>
          {meaningMissing && (
            <div
              role="status"
              aria-live="polite"
              data-testid="transcript-card-need-meaning"
              className={`${typeClass('bodySmall')} coqui-video-label`}
            >
              {VIDEO_WORDING.needMeaning}
            </div>
          )}
        </div>
      )}

      {keepState === 'notKept' ? (
        canKeep ? (
          <button
            type="button"
            data-testid="transcript-card-keep"
            aria-label={VIDEO_WORDING.keepWord}
            className={`noche-pressable coqui-video-card-pill coqui-video-card-pill-keep ${typeClass('button')}`}
            onClick={onKeep}
          >
            <NocheIcon icon="plus" size={18} />
            <span>{VIDEO_WORDING.keepWord}</span>
          </button>
        ) : null
      ) : (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-card-kept"
          className={`coqui-video-card-pill coqui-video-card-pill-kept ${typeClass('button')}`}
        >
          <NocheIcon icon="check" size={18} />
          <span>
            {keepState === 'inRepasoToday'
              ? VIDEO_WORDING.inRepasoToday
              : VIDEO_WORDING.inRepaso}
          </span>
        </div>
      )}
    </div>
  );
}
