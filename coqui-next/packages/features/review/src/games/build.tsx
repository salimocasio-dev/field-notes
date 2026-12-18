import { CourseText } from '@coqui/ui';
import { courseOf } from '../course';
import type { BuildItem } from '../items';
import { CheckBadge } from '../pieces';
import { Tile } from '../tiles';
import type { GameProps } from './types';
import './build.css';

/**
 * Arma la frase: an answer line with a baseline, the tiles in their mixed order under it. A tile put on the
 * line goes green at once and leaves an empty outline in the bank. The line is two rows high at least, and
 * higher when the whole sentence with its check would take more at this width: a hidden copy of the
 * sentence holds that height from the start, so nothing under the line moves.
 */
export function BuildGame({ item, language, round, session }: GameProps & { readonly item: BuildItem }) {
  const placed = new Set(round.placed);
  const course = courseOf(language);
  const finished = round.phase === 'reveal';
  return (
    <div className="rv-build" dir={language.direction}>
      <div className="rv-line">
        <div className="rv-tray rv-tray-measure" aria-hidden="true">
          {item.order.map((word, index) => (
            <Tile key={`${String(index)}:${word}`}><CourseText course={course}>{word}</CourseText></Tile>
          ))}
          <span className="rv-check-place" />
        </div>
        <div className="rv-tray rv-tray-answer" aria-label="Your sentence" aria-live="polite">
          {round.placed.map((index) => (
            <Tile mark="placed" key={index}><CourseText course={course}>{item.pool[index]}</CourseText></Tile>
          ))}
          <span className="rv-check-place">{finished && <CheckBadge />}</span>
        </div>
      </div>
      <div className="rv-tray rv-bank">
        {item.pool.map((word, index) => (
          <Tile key={`${String(index)}:${word}`}
            mark={placed.has(index) ? 'empty' : round.flash === index ? 'wrong' : undefined}
            onPress={round.phase === 'answering' && !placed.has(index) ? () => { session.choose(index); } : undefined}>
            <CourseText course={course}>{word}</CourseText>
          </Tile>
        ))}
      </div>
    </div>
  );
}
