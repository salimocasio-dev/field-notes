import { NocheIcon, typeClass } from '@coqui/ui';
import type { ReactNode } from 'react';
import { CheckBadge, NumberBadge, TouchSign, WrongBadge } from './pieces';
import './tiles.css';

/** How a tile or picture looks: calm, never red, nothing shakes. */
export type TileMark = 'wrong' | 'right' | 'placed' | 'point' | 'selected' | 'dim' | 'empty';

export interface TileProps {
  readonly children?: ReactNode;
  readonly label?: string | undefined;
  readonly mark?: TileMark | undefined;
  readonly onPress?: (() => void) | undefined;
  /** The pair number a found Parejas tile wears. */
  readonly number?: number | undefined;
  /** A word tile, a picture, or the speaker tile of Parejas. */
  readonly variant?: 'word' | 'picture' | 'speaker';
  /** Keeps the room at the end of the tile for a speaker or the pointing hand, so a word never re-wraps. */
  readonly endRoom?: boolean;
  readonly shape?: 'square' | 'where';
  /** The speaker tile whose sound is playing. */
  readonly playing?: boolean;
}

/**
 * One touchable tile. Wrong: a 3 px white outline and the wrong badge. Right: a green outline and the check
 * badge. Point: the pointing hand. Dim: 0.4. Selected: a 3 px white outline. Placed: a green ring and no badge.
 */
export function Tile({ children, label, mark, onPress, number, variant = 'word', endRoom = false, shape = 'square', playing = false }: TileProps) {
  const picture = variant === 'picture';
  return (
    <button type="button" className="noche-pressable rv-tile" data-variant={variant}
      data-mark={mark} data-playing={playing || undefined} aria-hidden={mark === 'empty' ? true : undefined} data-room={endRoom || undefined} data-shape={picture ? shape : undefined}
      aria-label={label} aria-pressed={mark === 'selected' ? true : undefined} disabled={!onPress || mark === 'empty'} onClick={onPress}>
      {picture ? children : <span className={`rv-tile-label ${typeClass('row')}`}>{children}</span>}
      {mark === 'right' && <span className="rv-tile-badge"><CheckBadge /></span>}
      {mark === 'wrong' && <span className="rv-tile-badge"><WrongBadge /></span>}
      {number !== undefined && <span className="rv-tile-number" data-with-badge={mark === 'right' || mark === 'wrong' || undefined}><NumberBadge number={number} /></span>}
      {mark === 'point' && <span className="rv-tile-sign"><TouchSign /></span>}
    </button>
  );
}

/** A word tile with its own speaker at the end: two sibling buttons in one box, never one inside the other. */
export function SpeakerTile({ tile, speaker }: {
  readonly tile: ReactNode;
  readonly speaker: { readonly label: string; readonly onPress: (() => void) | undefined } | null;
}) {
  return (
    <div className="rv-tilebox">
      {tile}
      {speaker && (
        <button type="button" className="noche-pressable rv-tile-speaker" aria-label={speaker.label}
          disabled={!speaker.onPress} onClick={speaker.onPress}>
          <span><NocheIcon icon="speaker" size={22} /></span>
        </button>
      )}
    </div>
  );
}
