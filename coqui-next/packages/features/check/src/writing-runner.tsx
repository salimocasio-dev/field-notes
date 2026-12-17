import { useId, useRef } from 'react';
import { CardChoices, Choice, CourseText, Outline, PassageView, Primary } from './components.tsx';
import { examShownPassage, isExamFormField } from './exam-scoring.ts';
import { mapStrings, scoredItems, string, type Answers, type CheckItem, type CheckTask } from './models.ts';
import { writingChoicesKey } from './objective.ts';
import { asksForCard, countCheckWords, selectedCard, writingAnswerId } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { withAnswer } from './store.ts';
import { accents, copy } from './wording.ts';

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
    'aria-describedby': short ? undefined : `${id}-range`,
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => { write(event.currentTarget.value); },
    ref: (element: HTMLInputElement | HTMLTextAreaElement | null) => { editor.current = element; },
  };
  return (
    <div className="check-editor">
      <label htmlFor={id}><CourseText course={ctx.language}>{item.prompt}</CourseText></label>
      {short ? <input {...props} /> : <textarea {...props} placeholder={copy.writeHere} />}
      {short ? null : (
        <>
          <p id={`${id}-range`} className="check-muted">
            {copy.words(words)}{min === undefined || max === undefined ? '' : ` · ${copy.range(min, max)}`}
          </p>
          {min === undefined || max === undefined ? null : <progress max={1} value={writingFraction(words, min, max)} aria-label={copy.range(min, max)} />}
        </>
      )}
      {keys.length === 0 ? null : (
        <div className="check-nav" role="group" aria-label={copy.accents}>
          {keys.map((character) => <button className="check-choice" key={character} type="button"
            aria-label={copy.type(character)} onMouseDown={(event) => { event.preventDefault(); }} onClick={() => { insert(character); }}>{character}</button>)}
        </div>
      )}
    </div>
  );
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
  const finish = () => { ctx.confirm({
    title: copy.finishPaperQuestion, body: copy.confirmFinish,
    label: exam ? copy.finishPaper : copy.finishWriting, confirm: ctx.finish,
  }); };
  return (
    <>
      <div className="check-nav" role="group" aria-label={copy.tasks}>
        {run.paper.tasks.map((entry, index) => (
          <Choice key={entry.id} selected={index === saved.taskIndex} onPress={() => {
            ctx.change({ taskIndex: index, pageIndex: 0 });
          }}>{copy.taskLabel(entry.number)}</Choice>
        ))}
      </div>
      <CourseText as="h2" course={language}>{task.title}</CourseText>
      <CourseText as="p" course={language}>{task.instructions}</CourseText>
      {choosing ? <CardChoices cards={task.passages} selection={choices[task.id]} choose={choose} language={language} resolve={picture} /> : (
        <div className="check-columns">
          {card === undefined ? null : (
            <section className="check-stack">
              <PassageView passage={card} language={language} resolve={picture} />
              {asksForCard(task) ? <Outline label={copy.chooseOther} onPress={() => { choose(''); }} /> : null}
            </section>
          )}
          <section className="check-card">
            <h3>{copy.answerIn(language.englishName)}</h3>
            {items.map((item) => <Editor key={item.id} item={item} task={task} ctx={ctx} />)}
          </section>
        </div>
      )}
      <div className="check-actions">
        {saved.taskIndex < run.paper.tasks.length - 1
          ? <Outline label={copy.nextTask} onPress={() => { ctx.change({ taskIndex: saved.taskIndex + 1 }); }} /> : null}
        <Primary label={exam ? copy.finishPaper : copy.finishWriting} onPress={finish} />
      </div>
    </>
  );
}
