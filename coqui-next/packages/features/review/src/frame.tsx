import { NocheIcon, NocheIconButton } from '@coqui/ui';
import type { ReactNode } from 'react';
import { wording } from './wording';
import './frame.css';

export interface LessonFrameProps {
  readonly onClose: () => void;
  /** False: the close button is gone but its place is kept. */
  readonly showClose?: boolean;
  /** False: the sound button is gone but its place is kept. */
  readonly showSound?: boolean;
  readonly muted?: boolean;
  readonly onSound?: () => void;
  readonly dashes?: ReactNode;
  /** The part under the bar that scrolls. */
  readonly children?: ReactNode;
  /** The part pinned to the bottom: start disc, Next, the empty and end buttons. */
  readonly foot?: ReactNode;
  /** The part that scrolls is a column: its content starts at this top room. */
  readonly bodyClass?: string;
}

/** The slash across a muted speaker. */
function Slash() {
  return (
    <svg className="rv-slash" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d="M4 20 20 4" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
    </svg>
  );
}

/**
 * The lesson frame (NocheLessonFrame): a 56 px bar with close, dashes and sound, the content under it, and a
 * bottom area pinned 24 px above the bottom edge. A hidden button keeps its place.
 */
export function LessonFrame({ onClose, showClose = true, showSound = true, muted = false, onSound, dashes, children, foot, bodyClass }: LessonFrameProps) {
  return (
    <>
      <header className="rv-bar">
        <div className="rv-bar-slot" data-testid={showClose ? 'noche-lesson-close' : undefined}>
          {showClose && <NocheIconButton icon="close" label={wording.close} onPress={onClose} />}
        </div>
        <div className="rv-bar-middle">{dashes}</div>
        <div className="rv-bar-slot rv-sound" data-muted={muted || undefined}>
          {showSound && <NocheIconButton icon="speaker" label={muted ? wording.unmute : wording.mute} onPress={onSound} />}
          {showSound && muted && <Slash />}
        </div>
      </header>
      <div className={bodyClass ? `rv-body ${bodyClass}` : 'rv-body'}>{children}</div>
      {foot && <footer className="rv-foot">{foot}</footer>}
    </>
  );
}

export function PlayDisc({ label, onPress }: { readonly label: string; readonly onPress: () => void }) {
  return (
    <button type="button" className="noche-pressable rv-disc" data-testid="review-start-disc" aria-label={label} onClick={onPress}>
      <NocheIcon icon="play" size={28} />
    </button>
  );
}
