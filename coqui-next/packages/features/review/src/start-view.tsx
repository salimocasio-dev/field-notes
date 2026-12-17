import type { Language } from '@coqui/contracts';
import { CourseText, NocheNextButton, typeClass } from '@coqui/ui';
import { courseOf } from './course';
import { LessonFrame, PlayDisc, type LessonFrameProps } from './frame';
import { AddedBadge } from './pieces';
import type { ReviewSnapshot } from './session';
import { andMore, backToWords, moreDue, sessionMeta, wording } from './wording';
import './start-view.css';

/** What the frame needs from the session, whatever the screen. */
export type FrameBase = Pick<LessonFrameProps, 'onClose' | 'muted' | 'onSound' | 'dashes'>;

/** The card lists at most this many words. */
const CARD_ROWS = 3;

export interface StartViewProps {
  readonly snapshot: ReviewSnapshot;
  readonly language: Language;
  /** How many words one review takes at most. */
  readonly cap: number;
  readonly base: FrameBase;
  readonly start: () => void;
  readonly addWord: (() => void) | undefined;
  readonly done: () => void;
}

function Lines({ lines }: { readonly lines: readonly string[] }) {
  return lines.map((line) => <p key={line} className={typeClass('bodyLarge')}>{line}</p>);
}

/** "IN THIS REVIEW": the first words with what they mean, and how many more. */
function StartCard({ snapshot, language }: { readonly snapshot: ReviewSnapshot; readonly language: Language }) {
  const { entries } = snapshot.plan;
  const shown = entries.slice(0, CARD_ROWS);
  const more = entries.length - shown.length;
  return (
    <div className="rv-card rv-start-card" data-testid="review-start-card">
      <h2 className={typeClass('labelStrong')}>{wording.inThisReview}</h2>
      <ul>
        {shown.map(({ target }) => {
          const meaning = target.meaning?.trim();
          return (
            <li key={target.word}>
              <div>
                <CourseText course={courseOf(language)} as="p" type="rowTitle">{target.word}</CourseText>
                {meaning && <p lang="en" className={typeClass('bodySmall')}>{meaning}</p>}
              </div>
              {target.added && <AddedBadge />}
            </li>
          );
        })}
      </ul>
      {more > 0 && <p className={`rv-more ${typeClass('bodySmall')}`}>{andMore(more)}</p>}
    </div>
  );
}

/** Nothing to review: add a word where words can be added, else go back to the words tab. */
function EmptyView({ base, language, addWord, done }: Pick<StartViewProps, 'base' | 'language' | 'addWord' | 'done'>) {
  const lines = addWord ? [wording.nothingYet, wording.nothingYetSub] : [wording.nothingToReview, wording.nothingToReviewSub];
  return (
    <LessonFrame {...base} foot={(
      <>
        <div data-testid="review-empty-back-button">
          <NocheNextButton label={addWord ? wording.addWord : backToWords(language.tabNames.words)} onPress={addWord ?? done} />
        </div>
        {addWord && <p className={`rv-note ${typeClass('body')}`}>{wording.addWordNote}</p>}
      </>
    )}>
      <div className="rv-col rv-text">
        <h1 className={typeClass('pageTitle')}>{wording.title}</h1>
        <Lines lines={lines} />
      </div>
    </LessonFrame>
  );
}

export function StartView(props: StartViewProps) {
  const { snapshot, language, cap, base, start } = props;
  const { plan, allHaveAlternates } = snapshot;
  const count = plan.entries.length;
  if (count === 0) return <EmptyView {...props} />;
  const minutes = Math.max(1, Math.round(plan.queue.length * 17 / 60));
  const hint = allHaveAlternates ? wording.alternateHint : wording.hint;
  const meta = sessionMeta(count, minutes, plan.practice);
  const lines = plan.practice ? [wording.practice, hint, meta] : [hint, meta, ...(plan.due > count ? [moreDue(plan.due, cap)] : [])];
  const card = plan.entries.some(({ target }) => target.added);
  return (
    <LessonFrame {...base} foot={<PlayDisc label={wording.start} onPress={start} />}>
      <div className="rv-col rv-text" data-card={card || undefined}>
        <h1 className={typeClass('pageTitle')}>{wording.title}</h1>
        <Lines lines={lines} />
        {card && <StartCard snapshot={snapshot} language={language} />}
      </div>
    </LessonFrame>
  );
}
