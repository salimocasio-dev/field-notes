import type { Language } from '@coqui/contracts';
import { CourseText, NocheIcon, NocheNextButton, nocheMotion, typeClass } from '@coqui/ui';
import { courseOf } from './course';
import { LessonFrame } from './frame';
import { AddedBadge, StageBar } from './pieces';
import type { ReviewSummaryRow } from './session';
import type { FrameBase } from './start-view';
import { vars } from './vars';
import { backToWords, missedSubtitle, whenBack, wording, wordsRight } from './wording';
import './end-view.css';

const START = 160;
const STAGE_BAR_AFTER = 300;

/** When each part arrives, in ms: Done, the summary, then each group's title and its words one after another (Flutter's ReviewEndSchedule). */
export function endSchedule(sizes: readonly number[]) {
  const { stagger, nextDelay } = nocheMotion.normal;
  const done = START;
  const summary = done + stagger;
  let last = summary;
  const groups = sizes.map((size) => {
    const header = last + stagger;
    const rows = Array.from({ length: size }, (_, index) => header + stagger * (1 + Math.min(index, 4)));
    last = rows.at(-1) ?? header;
    return { header, rows };
  });
  return { done, summary, groups, next: last + nextDelay };
}

function delayed(ms: number) {
  return vars({ '--rv-delay': `${String(ms)}ms` });
}

interface RowProps {
  readonly row: ReviewSummaryRow;
  readonly language: Language;
  readonly stageMax: number;
  readonly delay: number;
  readonly replay: (row: ReviewSummaryRow) => void;
}

/** A word: it, the sentence it was asked in (when that is not just the word), when it comes back, its speaker and its stage. */
export function EndRow({ row, language, stageMax, delay, replay }: RowProps) {
  const course = courseOf(language);
  const { target } = row;
  const sentence = row.text !== '' && row.text !== target.word;
  // A word of his own with no sentence says what he typed it means.
  const meaning = !sentence && target.own ? target.meaning : null;
  const back = row.days === null ? null : `back ${whenBack(row.days)}`;
  const from = row.ok && row.stage > row.previousStage && stageMax > 0 ? Math.min(1, Math.max(0, row.previousStage / stageMax)) : null;
  return (
    <li className="rv-end-row rv-rise" style={delayed(delay)}>
      <button type="button" className="noche-pressable rv-end-press" onClick={() => { replay(row); }}>
        <span className="rv-end-text">
          <CourseText course={course} type="row">{target.word}</CourseText>
          {sentence && <CourseText course={course} type="bodyLarge" className="rv-end-sub">{row.text}</CourseText>}
          {meaning && <span lang="en" className={`rv-end-sub ${typeClass('bodyLarge')}`}>{meaning}</span>}
          {(back || target.added) && (
            <span className="rv-end-meta">
              {back && <span className={`rv-end-sub ${typeClass('body')}`}>{back}</span>}
              {target.added && <AddedBadge />}
            </span>
          )}
        </span>
        <span className="rv-end-speaker"><NocheIcon icon="speaker" size={22} /></span>
      </button>
      <StageBar stage={row.stage} max={stageMax} from={from} delay={delay + STAGE_BAR_AFTER} />
    </li>
  );
}

export interface EndViewProps {
  readonly summary: readonly ReviewSummaryRow[];
  readonly practice: boolean;
  readonly language: Language;
  readonly stageMax: number;
  readonly base: FrameBase;
  readonly replay: (row: ReviewSummaryRow) => void;
  readonly done: () => void;
}

/** Done, how many words were right the first time, and every word in one of two lists. The list scrolls above the pinned button. */
export function EndView({ summary, practice, language, stageMax, base, replay, done }: EndViewProps) {
  const missed = summary.filter((row) => !row.ok);
  const right = summary.filter((row) => row.ok);
  const groups = [
    { heading: practice ? wording.missed : wording.comingBack, rows: missed, subtitle: missedSubtitle(missed.map(({ days }) => days), practice) },
    { heading: practice ? wording.right : wording.gotItFirst, rows: right, subtitle: practice ? '' : wording.movingUpSub },
  ].filter(({ rows }) => rows.length > 0);
  const schedule = endSchedule(groups.map(({ rows }) => rows.length));
  return (
    <LessonFrame {...base} showClose={false} showSound={false} bodyClass="rv-end-body" foot={(
      <div data-testid="review-end-action" className="rv-rise" style={delayed(schedule.next)}>
        <NocheNextButton label={backToWords(language.tabNames.words)} onPress={done} />
      </div>
    )}>
      <div className="rv-col rv-end">
        <h1 className={`rv-rise ${typeClass('pageTitle')}`} style={delayed(schedule.done)}>{wording.done}</h1>
        <p className={`rv-rise rv-end-summary ${typeClass('bodyLarge')}`} style={delayed(schedule.summary)}>{wordsRight(right.length, summary.length)}</p>
        {groups.map(({ heading, rows, subtitle }, group) => (
          <section key={heading}>
            <div className="rv-rise" style={delayed(schedule.groups[group]?.header ?? 0)}>
              <h2 className={typeClass('row')}>{heading}</h2>
              {subtitle && <p className={typeClass('body')}>{subtitle}</p>}
            </div>
            <ul>
              {rows.map((row, index) => (
                <EndRow key={row.target.word} row={row} language={language} stageMax={stageMax}
                  delay={schedule.groups[group]?.rows[index] ?? 0} replay={replay} />
              ))}
            </ul>
          </section>
        ))}
      </div>
    </LessonFrame>
  );
}
