import { useId, useRef, type ChangeEvent } from 'react';
import { ChoiceCard, ContextCard, DockPill, PillPair, ScrollFooterLayout } from './chrome.tsx';
import { Card, CourseText, Outline, ProgressBar, Segmented, tx } from './components.tsx';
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

function Editor({ item, task, ctx }: { readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext }) {
  const id = useId();
  const editor = useRef<HTMLInputElement | HTMLTextAreaElement | null>(null);
  const text = string(ctx.run.state.answers[item.id]);
  const exam = ctx.run.mode === 'exam';
  const short = exam && isExamFormField(item);
  const min = item.answerKey.minWords ?? (exam ? undefined : task.number === 1 ? 100 : 250);
  const max = item.answerKey.maxWords ?? (exam ? undefined : task.number === 1 ? 150 : 300);
  const keys = accents(ctx.language.code);
  const words = countCheckWords(text);

  function write(value: string) {
    ctx.change({ answers: withAnswer(ctx.run.state.answers, item.id, value) });
  }
  function insert(character: string) {
    const element = editor.current;
    if (element === null) return;
    const start = element.selectionStart ?? text.length;
    const end = element.selectionEnd ?? start;
    write(text.slice(0, start) + character + text.slice(end));
    const caret = start + character.length;
    element.focus();
    queueMicrotask(() => { if (element.isConnected) element.setSelectionRange(caret, caret); });
  }
  const props = {
    id, value: text, lang: ctx.language.code, dir: ctx.language.direction,
    translate: 'no' as const, spellCheck: false, autoComplete: 'off', autoCorrect: 'off',
    className: tx('bodyLarge', 'check-field'),
    'aria-describedby': short ? undefined : `${id}-range`,
    onChange: (event: ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => { write(event.currentTarget.value); },
    ref: (element: HTMLInputElement | HTMLTextAreaElement | null) => { editor.current = element; },
  };
  const range = min === undefined || max === undefined ? undefined : { min, max };
  const rangeLine = exam
    ? `${examCopy.wordCount(words)}${range === undefined ? '' : ` · ${examCopy.wordRange(range.min, range.max)}`}`
    : `${String(words)} ${range === undefined ? (words === 1 ? 'word' : 'words') : copy.wordCountRecommended(words, range.min, range.max)}`;
  return (
    <div className="check-editor">
      <label htmlFor={id} className={tx(short ? 'bodySmall' : 'label', 'check-label-text')}>
        <CourseText as="span" course={ctx.language} type={short ? 'bodySmall' : 'label'}>{item.prompt}</CourseText>
      </label>
      {short ? <input {...props} /> : <textarea {...props} placeholder={copy.writeHereHint} rows={8} />}
      {short ? null : (
        <>
          <p id={`${id}-range`} className={tx('bodySmall', 'check-label-text')}>{rangeLine}</p>
          {range === undefined ? null : <ProgressBar value={writingFraction(words, range.min, range.max)} tone="other" />}
        </>
      )}
      {keys.length === 0 || short ? null : (
        <div className="check-accents" role="group" aria-label={copy.accentsGroupLabel}>
          {keys.map((character) => <button className={tx('button', 'check-accent')} key={character} type="button"
            aria-label={copy.typeCharacter(character)} onMouseDown={(event) => { event.preventDefault(); }}
            onClick={() => { insert(character); }}>{character}</button>)}
        </div>
      )}
    </div>
  );
}

function answeredTasks(ctx: PaperContext): number {
  return ctx.run.paper.tasks.filter((entry) => scoredItems(entry).some((item) => string(ctx.run.state.answers[item.id]).trim() !== '')).length;
}

export function WritingRunner({ task, ctx }: { readonly task: CheckTask; readonly ctx: PaperContext }) {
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
  const goTask = (index: number) => { ctx.change({ taskIndex: index, pageIndex: 0 }); };
  const dock = exam ? (
    <div className="check-dock check-dock--bare">
      <PillPair backLabel={copy.backOne} onBack={saved.taskIndex > 0 ? () => { goTask(saved.taskIndex - 1); } : undefined}
        nextLabel={last ? examCopy.finishPaper : examCopy.nextTask} onNext={last ? finish : () => { goTask(saved.taskIndex + 1); }} />
    </div>
  ) : (
    <div className="check-dock check-dock--bare">
      <div className="check-dock__footer check-dock__footer--end">
        {last ? <DockPill label={copy.finishWriting} onPress={finish} accent />
          : <DockPill label={copy.goToTask(task.number + 1)} onPress={() => { goTask(saved.taskIndex + 1); }} trailing />}
      </div>
    </div>
  );
  return (
    <>
      <ScrollFooterLayout padding={[8, 16, 16]} footer={null}>
        {exam ? null : (
          <Segmented label={copy.taskSwitcherLabel} selected={saved.taskIndex}
            options={run.paper.tasks.map((entry, index) => ({ value: index, label: copy.taskLabel(entry.number) }))}
            onChange={goTask} />
        )}
        <CourseText as="h2" course={language} type="primarySmall">{task.title}</CourseText>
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
            {card === undefined ? null : (
              <ContextCard passage={card} resolve={picture} language={language} header={asksForCard(task) ? (
                <div className="check-lesson-card__bar">
                  <span className={tx('label', 'check-label-text')}>{copy.selectedPromptChoice(task.passages.findIndex(({ id }) => id === card.id) + 1)}</span>
                  <Outline label={copy.chooseTheOtherOne} expand={false} onPress={() => { choose(''); }} />
                </div>
              ) : undefined} />
            )}
            <Card>
              <p className={tx('label', 'check-label-text')}>{copy.yourAnswerIn(language.englishName)}</p>
              {items.map((item) => <Editor key={item.id} item={item} task={task} ctx={ctx} />)}
            </Card>
          </>
        )}
      </ScrollFooterLayout>
      {dock}
    </>
  );
}
