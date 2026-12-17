import { NocheIcon, svgCircle, typeClass, type NocheIconData } from '@coqui/ui';
import type { ReactNode } from 'react';
import { VIDEO_WORDING } from '../wording.ts';
import './video-styles.css';

/** A circled "i", 24 grid, 2 stroke (Flutter `transcriptInfoIcon`). */
export const TRANSCRIPT_INFO_ICON: NocheIconData = {
  shapes: [
    { d: svgCircle(12, 12, 9), fill: false, stroke: true },
    { d: 'M12 7.5v5.5M12 16.5h.01', fill: false, stroke: true },
  ],
  strokeWidth: 2,
  viewBox: 24,
  matchTextDirection: false,
};

/** A page with a folded corner, 24 grid, 2 stroke (Flutter `transcriptFileIcon`). */
export const TRANSCRIPT_FILE_ICON: NocheIconData = {
  shapes: [
    { d: 'M7 3h7l5 5v12a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z', fill: false, stroke: true },
    { d: 'M14 3v5h5', fill: false, stroke: true },
  ],
  strokeWidth: 2,
  viewBox: 24,
  matchTextDirection: false,
};

export interface OutlinePillProps {
  readonly label: string;
  readonly onPress?: (() => void) | undefined;
  readonly icon?: NocheIconData | 'sentenceAgain' | undefined;
  readonly trailingIcon?: 'externalLink' | undefined;
  /** `panel` fills with the panel colour and a line border, `lesson` is unfilled with the lesson line. */
  readonly tone?: 'panel' | 'lesson';
  readonly expand?: boolean;
  readonly testId?: string | undefined;
  readonly ariaLabel?: string | undefined;
}

/** A 48 px outline pill; without `onPress` it is disabled and its label turns to the label ink. */
export function OutlinePill({
  label,
  onPress,
  icon,
  trailingIcon,
  tone = 'panel',
  expand = false,
  testId,
  ariaLabel,
}: OutlinePillProps) {
  return (
    <button
      type="button"
      data-testid={testId}
      data-tone={tone}
      data-expand={expand ? 'true' : 'false'}
      aria-label={ariaLabel}
      disabled={onPress === undefined}
      className={`noche-pressable coqui-video-outline-pill ${typeClass('button')}`}
      onClick={onPress}
    >
      {icon !== undefined && <NocheIcon icon={icon} size={18} />}
      <span>{label}</span>
      {trailingIcon !== undefined && <NocheIcon icon={trailingIcon} size={16} />}
    </button>
  );
}

/** Three dots that pulse one after another; still when the learner asks for less motion. */
export function TranscriptLoadingDots() {
  return (
    <span aria-hidden="true" className="coqui-video-loading-dots">
      <span className="coqui-video-loading-dot" />
      <span className="coqui-video-loading-dot" />
      <span className="coqui-video-loading-dot" />
    </span>
  );
}

export interface TranscriptStatusRowProps {
  readonly testId: string;
  readonly children: ReactNode;
}

/** A live status line: a circled "i" in the label colour, then the text. */
export function TranscriptStatusRow({ testId, children }: TranscriptStatusRowProps) {
  return (
    <div role="status" aria-live="polite" data-testid={testId} className="coqui-video-status-row">
      <NocheIcon icon={TRANSCRIPT_INFO_ICON} size={22} className="coqui-video-label" />
      <span className={`${typeClass('body')} coqui-video-text`}>{children}</span>
    </div>
  );
}

export interface AddHereRowProps {
  readonly onStartEditing: () => void;
  /** The 44 px sideways form instead of the 48 px one. */
  readonly compact?: boolean;
}

/** "Have your own? Add here", centred. */
export function AddHereRow({ onStartEditing, compact = false }: AddHereRowProps) {
  return (
    <div className="coqui-video-add-here">
      <span className={`${typeClass('bodySmall')} coqui-video-label`}>
        {VIDEO_WORDING.haveYourOwn}
      </span>
      <button
        type="button"
        data-testid="transcript-add"
        aria-label={VIDEO_WORDING.addHere}
        data-compact={compact ? 'true' : 'false'}
        className={`noche-pressable coqui-video-link-btn ${typeClass('bodySmall')}`}
        onClick={onStartEditing}
      >
        {VIDEO_WORDING.addHere}
      </button>
    </div>
  );
}
