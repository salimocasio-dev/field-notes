import { NocheIcon, nocheTouchApp, typeClass } from '@coqui/ui';
import { vars } from './vars';
import { inARow, wording } from './wording';
import './pieces.css';

/** "You added this", in an outline (repaso_added.dart AddedBadge). */
export function AddedBadge() {
  return <span className={`rv-added ${typeClass('tabLabelOn')}`} lang="en">{wording.added}</span>;
}

/** The 28 px green check badge with a white ring. */
export function CheckBadge() {
  return (
    <span className="rv-badge" data-kind="right">
      <span className="rv-sr">{wording.correct}</span>
      <NocheIcon icon="check" size={16} strokeWidth={3} />
    </span>
  );
}

/** The 28 px calm wrong badge: panel fill with a white ring, never red. */
export function WrongBadge() {
  return (
    <span className="rv-badge" data-kind="wrong">
      <span className="rv-sr">{wording.incorrect}</span>
      <NocheIcon icon="close" size={16} strokeWidth={2.5} />
    </span>
  );
}

/** The 22 px pair number of Parejas. */
export function NumberBadge({ number }: { readonly number: number }) {
  return <span className={`rv-number ${typeClass('labelStrong')}`} role="img" aria-label={`Match ${String(number)}`}>{number}</span>;
}

/** The 44 px pointing hand on the right option to touch. It bounces 5 px, unless motion is reduced. */
export function TouchSign() {
  return (
    <span className="rv-sign" role="img" aria-label={wording.touchHere}>
      <NocheIcon icon={nocheTouchApp} size={30} />
    </span>
  );
}

/** "N in a row": always takes its 132 px, shown from three up. */
export function StreakChip({ count, from = 3 }: { readonly count: number; readonly from?: number }) {
  return (
    <span className="rv-streak" data-shown={count >= from || undefined}>
      {count >= from && (
        <span className={`rv-streak-chip ${typeClass('button')}`}>
          <NocheIcon icon="check" size={16} strokeWidth={3} />
          <span>{inARow(count)}</span>
        </span>
      )}
    </span>
  );
}

/** A 96 by 8 bar: how far a word has come. It grows from where it was, when the word went up. */
export function StageBar({ stage, max, from, delay = 0 }: {
  readonly stage: number;
  readonly max: number;
  readonly from: number | null;
  /** ms before it starts to grow. */
  readonly delay?: number;
}) {
  const fraction = max <= 0 ? 0 : Math.min(1, Math.max(0, stage / max));
  return (
    <span className="rv-stage" role="img" aria-label={`Stage ${String(stage)} of ${String(max)}`}>
      <span className="rv-stage-fill" data-grows={from !== null || undefined}
        style={vars({ '--to': fraction, '--from': from ?? fraction, '--rv-stage-delay': `${String(delay)}ms` })} />
    </span>
  );
}
