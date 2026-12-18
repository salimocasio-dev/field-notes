import { CourseText, LetterBadge, Picture, letterFor, tx, type PictureResolver } from './components.tsx';
import type { CheckItem, CheckOption, CheckTask } from './models.ts';
import { copy, examCopy } from './wording.ts';
import type { Language } from '@coqui/contracts';

/** The text of an option without its own leading label ("A. Place A" becomes "Place A"). */
export function stripOwnLabel(text: string, label: string | undefined): string {
  if (label === undefined || label === '') return text;
  const escaped = label.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
  return text.replace(new RegExp(`^\\s*${escaped}\\s*[.):-]\\s+`, 'u'), '');
}

/** The letter shown for the option at `index`: its own label, else A, B, C. */
export function optionLetter(options: readonly CheckOption[], index: number): string {
  const label = options[index]?.label;
  return label !== undefined && label !== '' ? label : letterFor(index, true);
}

/** Letters of worked examples that no scored item of the task shares. */
export function exampleOnlyIds(task: CheckTask): ReadonlySet<string> {
  const scored = new Set(task.items.filter((item) => !item.isExample).map((item) => item.answerKey.correctOptionId));
  return new Set(task.items.flatMap((item) => {
    const id = item.answerKey.correctOptionId;
    return item.isExample && id !== undefined && !scored.has(id) ? [id] : [];
  }));
}

/** The upper part of a match task: every shared option as a card (the passages when there are as many as options). */
export function MatchCards({ task, item, chosen, language, resolve, onChoose }: {
  readonly task: CheckTask; readonly item: CheckItem; readonly chosen: string | undefined; readonly language: Language;
  readonly resolve: PictureResolver; readonly onChoose: (option: CheckOption) => void;
}) {
  const shared = task.sharedOptions;
  const byPassage = task.passages.length > 0 && task.passages.length === shared.length;
  const exampleIds = exampleOnlyIds(task);
  const pictured = shared.some((option) => option.picture !== undefined);
  const cards = shared.map((option, index) => {
    const letter = optionLetter(shared, index);
    const passage = byPassage ? task.passages[index] : undefined;
    const title = passage?.title === undefined ? undefined : stripOwnLabel(passage.title, letter);
    const text = byPassage ? passage?.text : stripOwnLabel(option.text ?? '', option.label);
    const marked = exampleIds.has(option.id);
    const selected = item.isExample ? option.id === item.answerKey.correctOptionId : chosen === option.id;
    const name = [letter, title, option.picture === undefined ? text : undefined, marked ? copy.exampleLabel : undefined]
      .filter((part) => part !== undefined && part !== '').join(', ');
    return (
      <button key={option.id} type="button" className="check-match-card" data-selected={selected} data-picture={option.picture !== undefined}
        aria-pressed={selected} aria-label={name} disabled={item.isExample || marked} onClick={() => { onChoose(option); }}>
        {option.picture === undefined ? (
          <>
            <LetterBadge letter={letter} selected={selected} />
            <span className="check-match-card__text">
              {title === undefined || title === '' ? null : <CourseText as="span" course={language} type="rowTitle">{title}</CourseText>}
              {text === undefined || text === '' ? null : <CourseText as="span" course={language} type="body">{text}</CourseText>}
              {marked ? <span className={tx('labelStrong', 'check-match-card__example')}>{copy.exampleLabel.toUpperCase()}</span> : null}
            </span>
          </>
        ) : (
          <>
            <Picture path={option.picture} resolve={resolve} description={examCopy.pictureLabel(letter)} size={96} />
            <LetterBadge letter={letter} selected={selected} />
          </>
        )}
      </button>
    );
  });
  return <div className="check-match-cards" data-pictures={pictured}>{cards}</div>;
}

/** The compact letter keys of a match dock: five columns (six when there are more than ten). */
export function LetterGrid({ task, item, options, chosen, onChoose }: {
  readonly task: CheckTask; readonly item: CheckItem; readonly options: readonly CheckOption[]; readonly chosen: string | undefined;
  readonly onChoose: (option: CheckOption) => void;
}) {
  const exampleIds = exampleOnlyIds(task);
  const columns = options.length <= 10 ? 5 : 6;
  return (
    <>
      <div className="check-letter-grid" data-columns={columns} role="group" aria-label={copy.answerChoicesLabel}>
        {options.map((option, index) => {
          const letter = optionLetter(options, index);
          const marked = exampleIds.has(option.id);
          const selected = chosen === option.id;
          return (
            <button key={option.id} type="button" className={tx('buttonStrong', 'check-letter-key')} data-selected={selected} data-marked={marked}
              aria-pressed={selected} aria-label={marked ? `${letter}, ${copy.exampleLabel}` : letter}
              disabled={item.isExample || marked} onClick={() => { onChoose(option); }}>
              {letter}
            </button>
          );
        })}
      </div>
      {options.flatMap((option, index) => exampleIds.has(option.id) ? [
        <p key={option.id} className={tx('bodySmall', 'check-label-text')}>{examCopy.exampleLetter(optionLetter(options, index))}</p>,
      ] : [])}
    </>
  );
}
