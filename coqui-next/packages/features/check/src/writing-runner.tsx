import { useId, useState, type ChangeEvent, type FocusEvent, type ReactNode, type RefObject } from 'react';
import { ChoiceCard, ContextCard, DockPill, PillPair, ScrollFooterLayout } from './chrome.tsx';
import { BulletLine, CourseText, Outline, Segmented, tx } from './components.tsx';
import { examShownPassage, isExamFormField } from './exam-scoring.ts';
import { mapStrings, scoredItems, string, type Answers, type CheckItem, type CheckTask } from './models.ts';
import { writingChoicesKey } from './objective.ts';
import { asksForCard, countCheckWords, selectedCard, writingAnswerId } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { withAnswer } from './store.ts';
import { accents, copy, examCopy, skillNames } from './wording.ts';

function writingFraction(words: number, min: number, max: number): number {
  if (words <= 0) return 0;
  if (words <= min) return 0.5 * words / min;
  if (words <= max) return 0.5 + 0.25 * (words - min) / (max - min);
  return max <= 0 ? 1 : Math.min(1, 0.75 + 0.5 * (words - max) / max);
}

type Field = HTMLInputElement | HTMLTextAreaElement;

function limits(item: CheckItem, task: CheckTask, exam: boolean) {
  const min = item.answerKey.minWords ?? (exam ? undefined : task.number === 1 ? 100 : 250);
  const max = item.answerKey.maxWords ?? (exam ? undefined : task.number === 1 ? 150 : 300);
  return min === undefined || max === undefined ? undefined : { min, max };
}

/** The answer box of one item. The count, range and accent keys sit in the dock. */
function Editor({ item, task, ctx, short, fields }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext; readonly short: boolean;
  readonly fields: { readonly map: Map<string, Field>; focus: string };
}) {
  const id = useId();
  const text = string(ctx.run.state.answers[item.id]);
  const props = {
    id, value: text, lang: ctx.language.code, dir: ctx.language.direction,
    translate: 'no' as const, spellCheck: false, autoComplete: 'off', autoCorrect: 'off',
    className: tx('bodyLarge', 'check-field'), 'aria-label': item.prompt,
    onFocus: (event: FocusEvent<Field>) => {
      fields.focus = item.id;
      if (short) return;
      const editor = event.currentTarget;
      const body = editor.closest('.check-scroll');
      if (body === null) return;
      const fieldBox = editor.getBoundingClientRect();
      const bodyBox = body.getBoundingClientRect();
      const top = fieldBox.top - bodyBox.top - 8;
      const bottom = fieldBox.bottom - bodyBox.bottom + 8;
      if (top < 0 || bottom > 0) body.scrollTop += Math.min(top, bottom);
    },
    onChange: (event: ChangeEvent<Field>) => {
      ctx.change({ answers: withAnswer(ctx.run.state.answers, item.id, event.currentTarget.value) });
    },
    ref: (element: Field | null) => { if (element === null) fields.map.delete(item.id); else fields.map.set(item.id, element); },
  };
  if (ctx.run.mode === 'exam') {
    const range = limits(item, task, true);
    const words = countCheckWords(text);
    return (
      <div className="check-editor" data-short={short}>
        <span className={tx('primarySmall')}>{item.prompt}</span>
        {short ? <input {...props} aria-label={item.prompt} /> : <textarea {...props} rows={5} />}
        {short ? null : (
          <div className="check-field-meta">
            <span className={tx('bodySmall')}>{examCopy.wordCount(words)}</span>
            {range === undefined ? null : <span className={tx('bodySmall', 'check-label-text')}>{examCopy.wordRange(range.min, range.max)}</span>}
          </div>
        )}
      </div>
    );
  }
  return <textarea {...props} placeholder={copy.writeHereHint} rows={8} />;
}

function Dock({ main, task, ctx, fields, children }: {
  readonly main: CheckItem | undefined; readonly task: CheckTask; readonly ctx: PaperContext;
  readonly fields: { readonly map: Map<string, Field>; focus: string }; readonly children: ReactNode;
}) {
  const exam = ctx.run.mode === 'exam';
  const range = main === undefined ? undefined : limits(main, task, exam);
  const words = main === undefined ? 0 : countCheckWords(string(ctx.run.state.answers[main.id]));
  const keys = accents(ctx.language.code);
  function insert(character: string) {
    const id = fields.map.has(fields.focus) ? fields.focus : main?.id;
    const element = id === undefined ? undefined : fields.map.get(id);
    if (id === undefined || element === undefined) return;
    const text = string(ctx.run.state.answers[id]);
    const start = element.selectionStart ?? text.length;
    const end = element.selectionEnd ?? start;
    ctx.change({ answers: withAnswer(ctx.run.state.answers, id, text.slice(0, start) + character + text.slice(end)) });
    const caret = start + character.length;
    element.focus();
    queueMicrotask(() => { if (element.isConnected) element.setSelectionRange(caret, caret); });
  }
  const line = exam
    ? `${examCopy.wordCount(words)}${range === undefined ? '' : ` · ${examCopy.wordRange(range.min, range.max)}`}`
    : range === undefined ? examCopy.wordCount(words) : `${String(words)} ${copy.wordCountRecommended(words, range.min, range.max)}`;
  return (
    <div className="check-dock check-dock--split check-dock--writing">
      <div className="check-dock__scroll">
        {main === undefined || exam ? null : <p className={tx('bodySmall', 'check-label-text')} aria-live="off">{line}</p>}
        {range === undefined || exam ? null : (
          <div className="check-range" aria-hidden="true">
            <div className="check-range__bar"><span style={{ inlineSize: `${String(Math.round(writingFraction(words, range.min, range.max) * 100))}%` }} /></div>
            <span className={tx('bodySmall', 'check-label-text')} style={{ insetInlineStart: '50%' }}>{range.min}</span>
            <span className={tx('bodySmall', 'check-label-text')} style={{ insetInlineStart: '75%' }}>{range.max}</span>
          </div>
        )}
        {keys.length === 0 || main === undefined ? null : (
          <div className="check-accents" role="group" aria-label={copy.accentsGroupLabel}>
            {keys.map((character) => <button className={tx('button', 'check-accent')} key={character} type="button"
              aria-label={copy.typeCharacter(character)} onMouseDown={(event) => { event.preventDefault(); }}
              onClick={() => { insert(character); }}>{character}</button>)}
          </div>
        )}
      </div>
      <div className="check-dock__bar">{children}</div>
    </div>
  );
}

function answeredTasks(ctx: PaperContext): number {
  return ctx.run.paper.tasks.filter((entry) => scoredItems(entry).some((item) => string(ctx.run.state.answers[item.id]).trim() !== '')).length;
}

export function WritingRunner({ task, ctx, pendingTaskTabFocus }: {
  readonly task: CheckTask; readonly ctx: PaperContext; readonly pendingTaskTabFocus: RefObject<boolean>;
}) {
  const { run, language, picture } = ctx;
  const saved = run.state;
  const exam = run.mode === 'exam';
  const items = scoredItems(task);
  const first = items[0];
  const choices = exam ? saved.choices : mapStrings(saved.answers[writingChoicesKey]);
  const card = exam && first !== undefined ? examShownPassage(run.paper, task, first, choices) :
    selectedCard(task, choices) ?? task.passages.find(({ id }) => id === first?.passageId);
  const choosing = asksForCard(task) && card === undefined;
  const last = saved.taskIndex >= run.paper.tasks.length - 1;
  function choose(id: string) {
    const next = { ...choices };
    if (id === '') Reflect.deleteProperty(next, task.id);
    else next[task.id] = id;
    if (exam) ctx.change({ choices: next });
    else {
      const answers: Record<string, Answers[string]> = { ...saved.answers, [writingChoicesKey]: next };
      if (id === '') Reflect.deleteProperty(answers, writingAnswerId(task));
      ctx.change({ answers });
    }
  }
  const finish = () => {
    if (exam) {
      ctx.confirm({ title: examCopy.finishTitle(skillNames.writing), body: examCopy.finishBody(answeredTasks(ctx), run.paper.tasks.length),
        label: examCopy.finishPaper, confirm: ctx.finish, keep: copy.keepWriting });
      return;
    }
    const lines = run.paper.tasks.map((entry) => {
      const words = scoredItems(entry).reduce((sum, item) => sum + countCheckWords(string(saved.answers[item.id])), 0);
      return copy.writingTaskWordSummary(entry.number, words);
    });
    ctx.confirm({ title: copy.confirmFinishWritingTitle, body: `${lines.join(' ')} ${copy.cantChangeTextsAfter}`,
      label: copy.finishWriting, confirm: ctx.finish, keep: copy.keepWriting });
  };
  const goTask = (index: number) => ctx.change({ taskIndex: index, pageIndex: 0 });
  function selectTaskTab(index: number) {
    if (index === saved.taskIndex) return;
    pendingTaskTabFocus.current = true;
    if (!goTask(index)) pendingTaskTabFocus.current = false;
  }
  const [fields] = useState(() => ({ map: new Map<string, Field>(), focus: '' }));
  const main = items.find((item) => !(exam && isExamFormField(item)));
  const actions = exam ? (
    <PillPair backLabel={copy.back} onBack={saved.taskIndex > 0 ? () => { goTask(saved.taskIndex - 1); } : undefined}
      nextLabel={last ? examCopy.finishPaper : examCopy.nextTask} onNext={last ? finish : () => { goTask(saved.taskIndex + 1); }} />
  ) : (
    <div className="check-dock__actions">
      {last ? null : <DockPill label={copy.goToTask(task.number + 1)} onPress={() => { goTask(saved.taskIndex + 1); }} accent trailing />}
      <DockPill label={copy.finishWriting} onPress={finish} accent={last} outline={!last} />
    </div>
  );
  return (
    <>
      <ScrollFooterLayout padding={[8, 16, 16]} footer={null}>
        {exam ? null : (
          <Segmented label={copy.taskSwitcherLabel} selected={saved.taskIndex}
            options={run.paper.tasks.map((entry, index) => ({ value: index, label: copy.taskLabel(entry.number) }))}
            onChange={selectTaskTab} pendingFocus={pendingTaskTabFocus} />
        )}
        <CourseText as="p" course={language} type="bodyLarge" className="check-label-text">{task.instructions}</CourseText>
        {choosing ? (
          <div className="check-choices">
            {task.passages.map((entry, index) => (
              <ChoiceCard key={entry.id} label={copy.promptChoiceLabel(index + 1)} selected={choices[task.id] === entry.id}
                picture={entry.picture} title={entry.title} text={entry.text} resolve={picture} language={language}
                onPress={() => { choose(entry.id); }} />
            ))}
          </div>
        ) : (
          <>
            {exam && card !== undefined ? (
              <div className="check-lesson-card check-form-card">
                <CourseText as="p" course={language} type="primarySmall">{card.title ?? task.title}</CourseText>
                <CourseText as="p" course={language} type="bodyLarge">{card.text ?? ''}</CourseText>
                {card.points.length === 0 ? null : (
                  <div className="check-bullets">
                    {card.points.map((point, index) => <BulletLine key={index}><CourseText as="span" course={language} type="body">{point}</CourseText></BulletLine>)}
                  </div>
                )}
                <div className="check-form-grid">
                  {items.map((item) => <Editor key={item.id} item={item} task={task} ctx={ctx} fields={fields} short={isExamFormField(item)} />)}
                </div>
              </div>
            ) : null}
            {exam || card === undefined ? null : (
              <ContextCard passage={card} resolve={picture} language={language} header={asksForCard(task) ? (
                <div className="check-lesson-card__bar">
                  <span className={tx('label', 'check-label-text')}>{copy.selectedPromptChoice(task.passages.findIndex(({ id }) => id === card.id) + 1)}</span>
                  <Outline label={copy.chooseTheOtherOne} expand={false} onPress={() => { choose(''); }} />
                </div>
              ) : undefined} />
            )}
            {exam ? null : <p className={tx('bodySmall', 'check-label-text')}>{copy.yourAnswerIn(language.englishName)}</p>}
            {exam ? null : items.map((item) => <Editor key={item.id} item={item} task={task} ctx={ctx} fields={fields} short={false} />)}
          </>
        )}
      </ScrollFooterLayout>
      <Dock main={choosing ? undefined : main} task={task} ctx={ctx} fields={fields}>{actions}</Dock>
    </>
  );
}
