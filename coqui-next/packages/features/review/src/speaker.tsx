import { NocheIcon } from '@coqui/ui';
import { useState } from 'react';
import { wording } from './wording';
import './speaker.css';

/** Three small level bars: they show while a sentence plays, and loop unless motion is reduced. */
export function LevelBars({ playing }: { readonly playing: boolean }) {
  return (
    <span className="rv-level" data-playing={playing || undefined} aria-hidden="true">
      <span /><span /><span />
    </span>
  );
}

/**
 * The round speaker: a 64 px disc that plays the sentence again. While the sentence plays it has a
 * blue border, a 10 px pulse ring and level bars beside it; a press on replay turns the arrow once.
 */
export function RoundSpeaker({ playing, onReplay }: { readonly playing: boolean; readonly onReplay: (() => void) | undefined }) {
  const [turns, setTurns] = useState(0);
  return (
    <div className="rv-speaker-row">
      <div className="rv-speaker-box">
        {playing && <span className="rv-pulse" aria-hidden="true" />}
        <button type="button" className="noche-pressable rv-speaker" data-playing={playing || undefined}
          aria-label={playing ? wording.playing : wording.replay} disabled={onReplay === undefined}
          onClick={onReplay ? () => { setTurns((count) => count + 1); onReplay(); } : undefined}>
          <span key={turns} className="rv-replay" data-turned={turns > 0 || undefined}>
            <NocheIcon icon="replay" size={28} />
          </span>
        </button>
      </div>
      <LevelBars playing={playing} />
    </div>
  );
}
