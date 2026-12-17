import { CourseText, NocheIcon } from '@coqui/ui';
import { courseOf } from '../course';
import type { MatchItem } from '../items';
import { Tile, type TileMark } from '../tiles';
import type { GameProps } from './types';
import './match.css';

/**
 * Parejas: four rows, each a speaker tile 88 wide and the word tile beside it. A found pair is green on both
 * sides with its check and its number.
 */
export function MatchGame({ item, language, round, session }: GameProps & { readonly item: MatchItem }) {
  const ready = round.phase === 'answering';
  const course = courseOf(language);
  return (
    <div className="rv-match" dir={language.direction}>
      {item.clips.map((clip, row) => {
        const sound = round.matched.findIndex(({ sound: found }) => found === row) + 1;
        const selected = round.selected === row;
        const soundMark: TileMark | undefined = sound ? 'right' : selected ? (round.flash === null ? 'selected' : 'wrong') : undefined;
        const tile = round.matched.findIndex(({ tile: found }) => found === row) + 1;
        const word = item.order[row];
        const tileMark: TileMark | undefined = tile ? 'right' : round.flash === row ? 'wrong' : undefined;
        return (
          <div className="rv-match-row" key={clip.id}>
            <Tile variant="speaker" playing={selected} label={`Play sound ${String(row + 1)}${sound ? `, match ${String(sound)}` : ''}`}
              mark={soundMark} number={sound || undefined}
              onPress={ready && !sound ? () => { session.speaker(row); } : undefined}>
              <NocheIcon icon="speaker" size={26} />
            </Tile>
            <Tile mark={tileMark} number={tile || undefined}
              onPress={ready && round.selected !== null && !tile ? () => { session.choose(row); } : undefined}>
              <CourseText course={course}>{word === undefined ? '' : item.words[word] ?? ''}</CourseText>
            </Tile>
          </div>
        );
      })}
    </div>
  );
}
