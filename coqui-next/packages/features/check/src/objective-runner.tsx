import { Fragment, useEffect, useState } from 'react';
import {
  Choice, CourseText, Outline, PassageView, Picture, Primary,
} from './components.tsx';
import { assessmentTiming, playSequence, unlockAudio, type AudioPhase } from './media.ts';
import { scoredItems, strings, type CheckItem, type CheckOption, type CheckPassage, type CheckTask } from './models.ts';
import { countTaskAnswered, itemQuestionCount, optionsFor, orderedOptionsForTask, paperQuestionCount, scoreTask } from './objective.ts';
import type { PaperContext } from './paper-context.ts';
import { withAnswer } from './store.ts';
import { useMedia } from './use-media.ts';
import { audioText, copy } from './wording.ts';

function AudioSequence({ ctx, ids, playKey, task }: {
  readonly ctx: PaperContext; readonly ids: readonly string[]; readonly playKey: string; readonly task: CheckTask;
}) {
  const media = useMedia(ctx.media);
  const max = task.maxPlays || 2;
  const preReadMs = task.preReadSeconds === undefined ? assessmentTiming.preRead : task.preReadSeconds * 1000;
  const [status, setStatus] = useState<AudioPhase | 'unlock'>('unlock');
  const [retry, setRetry] = useState<Promise<boolean> | undefined>(undefined);
  const isExam = ctx.run.mode === 'exam';
  const { run, live, change } = ctx;
  const initial = run.state.plays[playKey] ?? 0;
  const unlocked = retry ?? ctx.audioReady;
  const idsKey = ids.join('\n');
  useEffect(() => {
    const turn = media.begin(live);
    if ((run.state.plays[playKey] ?? 0) >= max) {
      setStatus('finished');
    } else if (unlocked !== undefined) {
      void unlocked.then(async (ready) => {
        if (!turn.live()) return;
        if (!ready) { setStatus('failed'); return; }
        await playSequence(turn, idsKey === '' ? [] : idsKey.split('\n'), {
          initial: run.state.plays[playKey] ?? 0, max, preReadMs, countOnStart: isExam,
          updateCount: (count) => { change({ plays: { ...run.state.plays, [playKey]: count } }); },
          status: setStatus,
        });
      });
    }
    return media.stop;
    // Identity is the clip key plus the caller's explicit unlock or retry gesture.
  }, [run, playKey, max, preReadMs, isExam, idsKey, unlocked]);

  return (
    <section className="check-card">
      <p role="status">{status === 'unlock' ? copy.audioReady : audioText[status]}</p>
      <progress max={max} value={Math.min(max, initial)} aria-label={copy.chosen(initial, max)} />
      {status === 'failed' || status === 'unlock' ? (
        <Outline label={status === 'failed' ? copy.audioRetry : copy.audioUnlock}
          onPress={() => {
            setStatus('preRead');
            setRetry(unlockAudio(ctx.media.clipPlayer));
          }} />
      ) : null}
    </section>
  );
}

function optionContent(option: CheckOption, marker: string, ctx: PaperContext) {
  const text = option.text ?? (option.picture === undefined ? option.label : undefined);
  return (
    <>
      {marker === '' ? null : <span>{marker}</span>}
      {option.picture === undefined ? null : <Picture path={option.picture} resolve={ctx.picture}
        description={option.text ?? option.label ?? marker} />}
      {text === undefined || text === marker ? null : <CourseText course={ctx.language}>{marker === '' ? '' : ' '}{text}</CourseText>}
    </>
  );
}

function GapPassage({ passage, task, items, page, goTo, ctx }: {
  readonly passage: CheckPassage; readonly task: CheckTask; readonly items: readonly CheckItem[];
  readonly page: number; readonly goTo: (page: number) => void; readonly ctx: PaperContext;
}) {
  const ordered = ctx.run.mode === 'level' ? orderedOptionsForTask(task, ctx.run.seed) : undefined;
  const pieces = (passage.text ?? '').split(/(\{\d+\})/u);
  const body = (
    <CourseText as="p" course={ctx.language}>
      {pieces.map((piece, i) => {
        const match = /^\{(\d+)\}$/u.exec(piece);
        const gap = Number(match?.[1]) - 1;
        const item = items[gap];
        if (item === undefined) return <Fragment key={i}>{piece}</Fragment>;
        const options = ordered?.get(item.id) ?? optionsFor(task, item);
        const selected = options.findIndex(({ id }) => id === ctx.run.state.answers[item.id]);
        const option = options[selected];
        const answer = option?.text ?? option?.label ?? '';
        const number = String(gap + 1);
        const suffix = selected < 0 ? '' : answer.length > 0 && answer.length <= 16 && options.length <= 4
          ? answer : String.fromCharCode(65 + selected);
        return (
          <button key={i} className="check-gap check-choice" type="button" aria-pressed={page === gap}
            aria-label={copy.gap(gap + 1, items.length)} onClick={() => { goTo(gap); }}>
            {suffix === '' ? number : `${number} · ${suffix}`}
          </button>
        );
      })}
    </CourseText>
  );
  return <PassageView passage={passage} language={ctx.language} resolve={ctx.picture} body={body} />;
}

function Example({ item, task, ctx }: { readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext }) {
  const { correctOptionId, correctOptionIds } = item.answerKey;
  const matches = optionsFor(task, item).filter(({ id }) => id === correctOptionId || correctOptionIds.includes(id));
  return (
    <section className="check-card" aria-label={copy.example}>
      <h3>{copy.example}</h3>
      <CourseText as="p" course={ctx.language}>{item.prompt}</CourseText>
      <div aria-label={copy.exampleAnswer}>{matches.map((option, i) => <div key={option.id}>{optionContent(option, option.label ?? String.fromCharCode(65 + i), ctx)}</div>)}</div>
    </section>
  );
}

export function ObjectiveRunner({ task, ctx }: { readonly task: CheckTask; readonly ctx: PaperContext }) {
  const { run } = ctx;
  const saved = run.state;
  const exam = run.mode === 'exam';
  const listening = run.paper.skill === 'listening';
  const items = exam ? task.items : scoredItems(task);
  const page = Math.max(0, Math.min(saved.pageIndex, items.length - 1));
  const item = items[page];
  const [passageOverride, setPassage] = useState<string>();
  if (item === undefined) return null;
  const nextTaskAllowed = saved.taskIndex < run.paper.tasks.length - 1;
  const opts = run.mode === 'level' ? orderedOptionsForTask(task, run.seed).get(item.id) ?? [] : optionsFor(task, item);
  const multi = item.answerKey.correctOptionIds.length > 0;
  const raw = saved.answers[item.id];
  const selected = multi ? strings(raw) : typeof raw === 'string' ? [raw] : [];
  const answered = countTaskAnswered(task, saved.answers);
  const total = scoreTask(task, saved.answers).total;
  const oneMulti = items.length === 1 && multi;
  const playKey = !exam || task.clipId !== undefined ? task.id : item.id;
  const taskClipIds = task.clipId === undefined ? [
    ...task.passages.flatMap(({ clipId }) => clipId === undefined ? [] : [clipId]),
    ...task.items.flatMap(({ clipId }) => clipId === undefined ? [] : [clipId]),
  ] : [task.clipId];
  const ids = exam && task.clipId === undefined ? (item.clipId === undefined ? [] : [item.clipId]) : taskClipIds;
  const passage = task.passages.find(({ id }) => id === (passageOverride ?? item.passageId)) ?? task.passages[0];

  function goTo(index: number, nextPage: number) {
    setPassage(undefined);
    ctx.change({ taskIndex: index, pageIndex: nextPage });
  }
  function advance() {
    if (page < items.length - 1) {
      goTo(saved.taskIndex, page + 1);
      return;
    }
    if (!nextTaskAllowed) {
      askFinish();
      return;
    }
    const next = () => { goTo(saved.taskIndex + 1, 0); };
    if (run.paper.allowsTaskNavigation || answered >= total) next();
    else ctx.confirm({ title: copy.continueQuestion, body: `${copy.answered(answered, total)}. ${copy.noReturn}`, label: copy.nextTask, confirm: next });
  }
  function askFinish() {
    if (run.mode === 'level') {
      ctx.confirm({ title: copy.finishQuestion, body: `${copy.answered(answered, total)}. ${copy.confirmFinish}`,
        label: copy.finishTask, confirm: ctx.nextTask });
    } else {
      const all = run.paper.tasks.reduce((count, entry) => count + countTaskAnswered(entry, saved.answers), 0);
      ctx.confirm({ title: copy.finishPaperQuestion, body: `${copy.answered(all, paperQuestionCount(run.paper))}. ${copy.confirmFinish}`,
        label: copy.finishPaper, confirm: ctx.finish });
    }
  }
  function choose(option: CheckOption) {
    if (item === undefined || item.isExample) return;
    const answer = multi
      ? selected.includes(option.id) ? selected.filter((id) => id !== option.id) : [...selected, option.id].slice(0, item.selectCount)
      : option.id;
    ctx.change({ answers: withAnswer(saved.answers, item.id, answer) });
  }
  const questionTotal = items.filter((entry) => !entry.isExample).length;
  const questionIndex = items.slice(0, page + 1).filter((entry) => !entry.isExample).length;
  const previousTask = run.paper.tasks[saved.taskIndex - 1];
  const canBackTask = exam && run.paper.allowsTaskNavigation && previousTask !== undefined;
  return (
    <>
      <CourseText as="h2" course={ctx.language}>{task.title}</CourseText>
      <CourseText as="p" course={ctx.language}>{task.instructions}</CourseText>
      {exam && run.paper.allowsTaskNavigation ? (
        <div className="check-nav" role="group" aria-label={copy.tasks}>
          {run.paper.tasks.map((entry, index) => (
            <Choice key={entry.id} selected={index === saved.taskIndex} onPress={() => { goTo(index, 0); }}>{copy.taskLabel(entry.number)}</Choice>
          ))}
        </div>
      ) : null}
      {listening && (!exam || ids.length > 0) ? <AudioSequence key={playKey} ctx={ctx} ids={ids} playKey={playKey} task={task} /> : null}
      <div className="check-columns">
        {passage === undefined ? null : (
          <div className="check-stack">
            {task.passages.length < 2 ? null : (
              <div className="check-nav" role="group" aria-label={copy.passages}>
                {task.passages.map((entry, index) => <Choice key={entry.id} selected={entry.id === passage.id}
                  onPress={() => { setPassage(entry.id); }}>{entry.title ?? copy.option(index + 1)}</Choice>)}
              </div>
            )}
            {!exam && task.kind === 'fillGap'
              ? <GapPassage passage={passage} task={task} items={items} page={page}
                goTo={(index) => { goTo(saved.taskIndex, index); }} ctx={ctx} />
              : <PassageView passage={passage} language={ctx.language} resolve={ctx.picture} />}
            {!exam ? task.items.filter((entry) => entry.isExample).map((entry) => <Example key={entry.id} item={entry} task={task} ctx={ctx} />) : null}
          </div>
        )}
        <section className="check-card">
          {item.isExample ? <Example item={item} task={task} ctx={ctx} /> : (
            <>
              <h3>{copy.question(questionIndex, questionTotal)}</h3>
              <CourseText as="p" course={ctx.language}>{item.prompt}</CourseText>
              {item.picture === undefined ? null : <Picture path={item.picture} resolve={ctx.picture} />}
              {multi ? <p>{copy.chooseCount(item.selectCount)}</p> : null}
              <div className={opts.some(({ picture }) => picture !== undefined) ? 'check-options check-picture-options' : 'check-stack'}>
                {opts.map((option, position) => (
                  <Choice key={option.id} selected={selected.includes(option.id)}
                    disabled={multi && selected.length >= item.selectCount && !selected.includes(option.id)}
                    onPress={() => { choose(option); }}>
                    {optionContent(option, oneMulti ? '' : exam ? option.label ?? String.fromCharCode(65 + position) :
                      String.fromCharCode((listening ? 97 : 65) + position), ctx)}
                  </Choice>
                ))}
              </div>
              <p className="check-muted">{oneMulti ? copy.chosen(selected.length, itemQuestionCount(item)) : copy.answered(answered, total)}</p>
            </>
          )}
          {!listening && !exam ? (
            <div className="check-nav" role="group" aria-label={copy.questions}>
              {items.map((entry, i) => <Choice key={entry.id} selected={i === page} onPress={() => { goTo(saved.taskIndex, i); }}>{copy.goToQuestion(i + 1)}</Choice>)}
            </div>
          ) : null}
          <div className="check-actions">
            <Outline label={copy.backOne} onPress={page > 0 ? () => { goTo(saved.taskIndex, page - 1); } :
              canBackTask ? () => { goTo(saved.taskIndex - 1, previousTask.items.length - 1); } : undefined} />
            {exam ? (
              <Primary label={page < items.length - 1 ? copy.next : nextTaskAllowed ? copy.nextTask : copy.finishPaper} onPress={advance} />
            ) : (
              <>
                {page < items.length - 1 ? <Primary label={copy.next} onPress={() => { goTo(saved.taskIndex, page + 1); }} /> : null}
                {page < items.length - 1 ? <Outline label={copy.finishTask} onPress={askFinish} /> : <Primary label={copy.finishTask} onPress={askFinish} />}
              </>
            )}
          </div>
        </section>
      </div>
    </>
  );
}
