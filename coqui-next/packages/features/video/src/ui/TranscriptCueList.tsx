import { typeClass, useReducedMotion } from '@coqui/ui';
import { useEffect, useRef } from 'react';
import type { Cue } from '../transcripts/cue-parser.ts';
import { WordKeeper } from '../transcripts/keep-word.ts';
import type { TranscriptOpenCard } from '../transcripts/transcript-controller.ts';
import type { WordLookup } from '../transcripts/word-lookup.ts';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

export interface TranscriptCueListProps {
  readonly cues: readonly Cue[];
  readonly currentIndex: number;
  readonly lookup: WordLookup;
  readonly selectedLineIndex: number | null;
  readonly selectedWordIndex: number | null;
  readonly onSeek: (seconds: number) => void;
  readonly onSelectWord: (card: TranscriptOpenCard) => void;
}

export function formatCueTime(ms: number): string {
  const totalSeconds = Math.max(0, Math.floor(ms / 1000));
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  return `${String(minutes)}:${String(seconds).padStart(2, '0')}`;
}

export function TranscriptCueList({
  cues,
  currentIndex,
  lookup,
  selectedLineIndex,
  selectedWordIndex,
  onSeek,
  onSelectWord,
}: TranscriptCueListProps) {
  const reducedMotion = useReducedMotion();
  const activeLineRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const element = activeLineRef.current;
    if (element === null || typeof element.scrollIntoView !== 'function') return;
    if (reducedMotion) {
      element.scrollIntoView({
        block: 'nearest',
        behavior: 'auto',
      });
    } else {
      element.scrollIntoView({
        block: 'nearest',
        behavior: 'smooth',
      });
    }
  }, [currentIndex, reducedMotion]);

  return (
    <div data-testid="transcript-list" className="coqui-video-cue-list">
      {cues.map((cue, lineIndex) => {
        const isCurrent = lineIndex === currentIndex;
        const time = formatCueTime(cue.startMs);
        const words = cue.text.split(/\s+/).filter((chunk) => chunk !== '');
        return (
          <div
            key={`${String(lineIndex)}-${String(cue.startMs)}`}
            ref={isCurrent ? activeLineRef : undefined}
            data-testid={`transcript-line-${String(lineIndex)}`}
            data-active={isCurrent ? 'true' : 'false'}
            aria-label={VIDEO_WORDING.lineLabel(time, cue.text)}
            aria-current={isCurrent ? 'true' : undefined}
            className="coqui-video-cue-row"
            onClick={() => {
              onSeek(cue.startMs / 1000);
            }}
          >
            <button
              type="button"
              data-testid={`transcript-time-${String(lineIndex)}`}
              className={`noche-pressable coqui-video-cue-time ${typeClass('bodySmall')}`}
              onClick={(event) => {
                event.stopPropagation();
                onSeek(cue.startMs / 1000);
              }}
            >
              {time}
            </button>
            <div className="coqui-video-cue-words">
              {words.map((written, wordIndex) => {
                if (lookup.keyOf(written) === '') {
                  return (
                    <span
                      key={`${String(wordIndex)}-${written}`}
                      className={`${typeClass('body')} coqui-video-label`}
                    >
                      {written}
                    </span>
                  );
                }
                const info = lookup.infoFor(written);
                const selected =
                  selectedLineIndex === lineIndex && selectedWordIndex === wordIndex;
                return (
                  <button
                    key={`${String(wordIndex)}-${written}`}
                    type="button"
                    data-testid={`transcript-word-${String(lineIndex)}-${String(wordIndex)}`}
                    data-selected={selected ? 'true' : 'false'}
                    aria-label={VIDEO_WORDING.wordLabel(info.word)}
                    className={`coqui-video-word-btn ${typeClass('body')}`}
                    onClick={(event) => {
                      event.stopPropagation();
                      onSelectWord({
                        info,
                        line: cue.text,
                        opensSentence: WordKeeper.opensSentence(words, wordIndex),
                        lineIndex,
                        wordIndex,
                      });
                    }}
                  >
                    {written}
                  </button>
                );
              })}
            </div>
          </div>
        );
      })}
    </div>
  );
}
