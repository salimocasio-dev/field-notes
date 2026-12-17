import type { ReviewDash } from './session';
import { wording } from './wording';

export interface DashesProps {
  /** One mark for each planned word, in order. */
  readonly marks: readonly ReviewDash[];
  /** The planned word on screen, if any. */
  readonly current: number | null;
}

const DENSE_FROM = 24;

/** The review's progress: one dash for each word. Right fills green, wrong is outlined in white, skipped is grey. */
export function Dashes({ marks, current }: DashesProps) {
  const dense = marks.length > DENSE_FROM;
  return (
    <ol className="rv-dashes" data-dense={dense || undefined} aria-label={wording.progress}>
      {marks.map((mark, index) => (
        <li key={index} className="rv-dash" data-mark={mark} data-current={index === current || undefined}
          aria-label={`Word ${String(index + 1)}, ${mark}`}>
          {mark === 'right' && <span className="rv-dash-fill" />}
        </li>
      ))}
    </ol>
  );
}
