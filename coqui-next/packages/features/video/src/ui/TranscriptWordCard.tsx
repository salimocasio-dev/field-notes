import { NocheIcon, typeClass, useReducedMotion } from '@coqui/ui';
import { useEffect, useRef } from 'react';
import type { KeepState } from '../transcripts/keep-word.ts';
import { VIDEO_WORDING } from '../wording.ts';
import { VideoField } from './VideoField.tsx';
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
  const cardRef = useRef<HTMLDivElement | null>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    if (askingMeaning || meaningMissing) {
      inputRef.current?.focus();
    }
  }, [askingMeaning, meaningMissing]);

  // The page moves no further than it takes to show the whole card, when a word opens or the
  // meaning is asked for.
  useEffect(() => {
    const card = cardRef.current;
    if (card === null || typeof card.scrollIntoView !== 'function') return;
    if (reducedMotion) {
      card.scrollIntoView({ block: 'nearest', behavior: 'auto' });
    } else {
      card.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    }
  }, [word, askingMeaning, meaningMissing, reducedMotion]);

  const showAsking = askingMeaning && keepState === 'notKept';

  return (
    <div ref={cardRef} data-testid="transcript-card" className="coqui-video-word-card">
      <div className="coqui-video-word-card-top">
        <div className="coqui-video-word-card-text">
          <div data-testid="transcript-card-word" className={`${typeClass('row')} coqui-video-text`}>
            {word}
          </div>
          <div
            data-testid="transcript-card-meaning"
            className={`coqui-video-word-card-meaning ${typeClass('body')} ${meaning === null ? 'coqui-video-label' : 'coqui-video-text'}`}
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
        <div className="coqui-video-card-foot" data-foot="meaning">
          <VideoField
            inputRef={inputRef}
            testId="transcript-card-meaning-field"
            label={VIDEO_WORDING.meaningLabel}
            placeholder={VIDEO_WORDING.meaningHint}
            value={meaningText}
            onChange={onMeaningChange}
            onEnter={onKeep}
          />
        </div>
      )}
      {showAsking && meaningMissing && (
        <div
          role="status"
          aria-live="polite"
          data-testid="transcript-card-need-meaning"
          data-foot="note"
          className={`coqui-video-card-foot coqui-video-card-note ${typeClass('bodySmall')} coqui-video-label`}
        >
          {VIDEO_WORDING.needMeaning}
        </div>
      )}

      {keepState === 'notKept' ? (
        canKeep ? (
          <div className="coqui-video-card-foot" data-foot="repaso">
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
          </div>
        ) : null
      ) : (
        <div className="coqui-video-card-foot" data-foot="repaso">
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
        </div>
      )}
    </div>
  );
}
