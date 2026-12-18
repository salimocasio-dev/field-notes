import { NocheIcon } from '@coqui/ui';
import { Fragment, useEffect, useRef, useState, type ReactNode } from 'react';
import { ContextCard, DockPill, PillPair, ScrollFooterLayout } from './chrome.tsx';
import {
  AudioBars, Card, CourseText, LetterBadge, Outline, Picture, ProgressBar, Segmented, letterFor, tx,
} from './components.tsx';
import { assessmentTiming, playSequence, unlockAudio, type AudioPhase } from './media.ts';
import { scoredItems, strings, type CheckItem, type CheckOption, type CheckPassage, type CheckTask } from './models.ts';
import { LetterGrid, MatchCards } from './match-layout.tsx';
import { countTaskAnswered, itemQuestionCount, optionsFor, orderedOptionsForTask, paperQuestionCount, scoreTask } from './objective.ts';
import type { PaperContext } from './paper-context.ts';
import { withAnswer } from './store.ts';
import { useMedia } from './use-media.ts';
import { copy, examCopy } from './wording.ts';

type AudioStatus = AudioPhase | 'unlock';
const phaseProgress: Readonly<Record<AudioStatus, number>> = { unlock: 0, preRead: 0, playing: 0.35, between: 0.5, finished: 1, failed: 0 };

/** The recording card of a listening task: what is playing, how many plays are used. */
function AudioCard({ ctx, ids, playKey, task }: {
  readonly ctx: PaperContext; readonly ids: readonly string[]; readonly playKey: string; readonly task: CheckTask;
}) {
  const media = useMedia(ctx.media);
  const max = task.maxPlays || 2;
  const preReadMs = task.preReadSeconds === undefined ? assessmentTiming.preRead : task.preReadSeconds * 1000;
  const [status, setStatus] = useState<AudioStatus>('unlock');
  const [retry, setRetry] = useState<Promise<boolean> | undefined>(undefined);
  const isExam = ctx.run.mode === 'exam';
  const { run, live, change } = ctx;
  const plays = run.state.plays[playKey] ?? 0;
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

  // The level counts a play when it ends, the exam when it starts.
  const playing = status === 'playing' ? (isExam ? plays : plays + 1) : plays;
  const title = status === 'failed' ? copy.audioFailedTitle
    : status === 'finished' ? copy.endOfRecording
    : status === 'between' ? copy.playingSecondTimeSoon
    : status === 'playing' ? (playing >= 2 ? copy.secondPlay : copy.firstPlay)
    : copy.recordingStartsSoon;
  const sub = status === 'failed' ? copy.audioFailedSub : status === 'finished' ? copy.playedTwiceFinishAnswers : copy.playsTwiceNoReplay;
  const progress = status === 'playing' ? (playing >= 2 ? 0.85 : 0.35) : phaseProgress[status];
  return (
    <Card className="check-audio-card">
      <div className="check-status-card__row">
        <AudioBars active={status === 'playing'} />
        <div className="check-status-card__text">
          <p className={tx('primarySmall')} role="status">{title}</p>
          <p className={tx('bodySmall', 'check-label-text')}>{sub}</p>
        </div>
        <span className="check-plays" aria-hidden="true">
          {Array.from({ length: max }, (_unused, index) => (
            <span key={index} className={tx('bodySmall', 'check-play')} data-lit={playing > index}>{index + 1}</span>
          ))}
        </span>
      </div>
      <ProgressBar value={progress} />
      {status === 'failed' || status === 'unlock' ? (
        <Outline label={copy.audioTryAgain} expand={false} onPress={() => {
          setStatus('preRead');
          setRetry(unlockAudio(ctx.media.clipPlayer));
        }} />
      ) : null}
    </Card>
  );
}

function optionContent(option: CheckOption, ctx: PaperContext, tile = false) {
  const text = option.text ?? (option.picture === undefined ? option.label : undefined);
  return (
    <>
      {option.picture === undefined ? null : <Picture path={option.picture} resolve={ctx.picture}
        description={option.text ?? option.label} size={tile ? 96 : 64} />}
      {text === undefined ? null : <CourseText as="span" course={ctx.language} type="bodyLarge">{text}</CourseText>}
    </>
  );
}

function GapPassage({ passage, task, items, page, goTo, ctx }: {
  readonly passage: CheckPassage; readonly task: CheckTask; readonly items: readonly CheckItem[];
  readonly page: number; readonly goTo: (page: number) => void; readonly ctx: PaperContext;
}) {
  const ordered = ctx.run.mode === 'level' ? orderedOptionsForTask(task, ctx.run.seed) : undefined;
  const pieces = (passage.text ?? '').split(/(\{\d+\})/u);
  return (
    <CourseText as="p" course={ctx.language} type="transcript">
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
          ? answer : letterFor(selected, true);
        return (
          <button key={i} className={tx('bodySmall', 'check-gap')} type="button" aria-pressed={page === gap} data-filled={suffix !== ''}
            aria-label={copy.gapOf(gap + 1, items.length)} onClick={() => { goTo(gap); }}>
            {suffix === '' ? number : `${number} · ${suffix}`}
          </button>
        );
      })}
    </CourseText>
  );
}

/** The example of a task: the question and its answer, already given. */
function ExampleCallout({ item, task, ctx }: { readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext }) {
  const { correctOptionId, correctOptionIds } = item.answerKey;
  const options = optionsFor(task, item);
  const matches = options.map((option, index) => ({ option, index }))
    .filter(({ option }) => option.id === correctOptionId || correctOptionIds.includes(option.id));
  const upper = task.kind !== 'threeOptions' || ctx.run.paper.skill === 'reading';
  return (
    <div className="check-example" role="group" aria-label={copy.exampleLabel}>
      <p className={tx('label', 'check-label-text')}>{copy.exampleLabel.toUpperCase()}</p>
      {item.prompt === '' ? null : <CourseText as="p" course={ctx.language} type="body">{item.prompt}</CourseText>}
      {matches.map(({ option, index }) => (
        <div key={option.id} className="check-example__answer">
          <LetterBadge letter={option.label ?? letterFor(index, upper)} selected small />
          {optionContent(option, ctx)}
        </div>
      ))}
    </div>
  );
}

function OptionCard({ option, letter, selected, disabled, onPress, ctx, tile = false }: {
  readonly option: CheckOption; readonly letter: string; readonly selected: boolean; readonly disabled: boolean;
  readonly onPress: () => void; readonly ctx: PaperContext; readonly tile?: boolean;
}) {
  const name = [letter, option.text ?? option.label].filter((part) => part !== undefined && part !== '').join(' ');
  return (
    <button type="button" className="check-option" data-selected={selected} data-tile={tile} disabled={disabled}
      aria-pressed={selected} aria-label={name} onClick={onPress}>
      <LetterBadge letter={letter} selected={selected} />
      <span className="check-option__content">{optionContent(option, ctx, tile)}</span>
      {selected ? <span className="check-option__tick"><NocheIcon icon="check" size={18} /></span> : null}
    </button>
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
  const dock = useRef<HTMLDivElement>(null);
  const question = useRef<HTMLDivElement>(null);
  const shown = useRef<string | undefined>(undefined);
  const itemKey = item === undefined ? undefined : `${String(saved.taskIndex)}:${item.id}`;
  // A tap on a gap of a fill-gap passage must leave the passage where it is.
  const gapTapped = useRef(false);
  const fillGap = task.kind === 'fillGap' && run.mode === 'level';
  useEffect(() => {
    // A new question (Next, Back or a gap): the dock starts at the top and the keyboard starts at the new prompt.
    if (shown.current !== undefined && itemKey !== undefined && shown.current !== itemKey) {
      if (dock.current !== null) dock.current.scrollTop = 0;
      const area = dock.current?.closest('.check-runner-body')?.querySelector('.check-scroll');
      if (area instanceof HTMLElement) {
        if (!fillGap) area.scrollTop = 0;
        else if (!gapTapped.current) {
          // Next / Back in a fill-gap task: scroll the passage only as far as the active gap needs (no animation).
          const gap = area.querySelector('.check-gap[aria-pressed="true"]');
          if (gap instanceof HTMLElement) {
            const box = area.getBoundingClientRect();
            const at = gap.getBoundingClientRect();
            if (at.top < box.top) area.scrollTop -= box.top - at.top;
            else if (at.bottom > box.bottom) area.scrollTop += at.bottom - box.bottom;
          }
        }
      }
      question.current?.focus({ preventScroll: true });
    }
    gapTapped.current = false;
    shown.current = itemKey;
  }, [itemKey, fillGap]);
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
  function askFinish() {
    if (run.mode === 'level') {
      ctx.confirm({
        title: copy.confirmFinishTitle,
        body: answered >= total ? copy.confirmAllAnswered(total) : copy.confirmSomeAnswered(answered, total),
        label: copy.finishTask, confirm: ctx.nextTask, keep: copy.keepWorkingOnIt,
      });
    } else {
      const all = run.paper.tasks.reduce((count, entry) => count + countTaskAnswered(entry, saved.answers), 0);
      ctx.confirm({
        title: examCopy.finishTitle(skillName(run.paper.skill)), body: examCopy.finishBody(all, paperQuestionCount(run.paper)),
        label: examCopy.finishPaper, confirm: ctx.finish, keep: copy.keepGoing,
      });
    }
  }
  function advance() {
    if (page < items.length - 1) { goTo(saved.taskIndex, page + 1); return; }
    if (!nextTaskAllowed) { askFinish(); return; }
    const next = () => { goTo(saved.taskIndex + 1, 0); };
    if (run.paper.allowsTaskNavigation || answered >= total) next();
    else ctx.confirm({ title: examCopy.nextTaskTitle, body: examCopy.cantReturnToTask(answered, total),
      label: examCopy.nextTask, confirm: next, keep: copy.keepGoing });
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
  const back = page > 0 ? () => { goTo(saved.taskIndex, page - 1); }
    : canBackTask ? () => { goTo(saved.taskIndex - 1, previousTask.items.length - 1); } : undefined;
  const unit = exam ? copy.questionOf(questionIndex, questionTotal) : task.kind === 'match' ? copy.statementOf(questionIndex, questionTotal)
    : task.kind === 'fillGap' ? copy.gapOf(questionIndex, questionTotal) : copy.questionOf(questionIndex, questionTotal);
  const upper = exam || !listening || (task.kind !== 'threeOptions' && task.kind !== 'pictureOptions' && opts.length > 3);
  const picturesIn = opts.some(({ picture }) => picture !== undefined);
  const grid = !exam && (opts.length >= 10 || picturesIn);
  // Exam match tasks follow Flutter: the shared options as cards in the body, compact letter keys in the dock.
  const matches = exam && (task.kind === 'match' || task.kind === 'optionBank');
  const chosenId = item.isExample ? item.answerKey.correctOptionId : typeof raw === 'string' ? raw : undefined;

  const dockFooter = exam ? (
    <PillPair backLabel={copy.back} onBack={back} nextLabel={page < items.length - 1 ? copy.next
      : nextTaskAllowed ? examCopy.nextTask : examCopy.finishPaper} onNext={advance} />
  ) : (
    <div className="check-dock__footer">
      <button type="button" className="check-pill check-pill--icon" aria-label={copy.backOne} disabled={back === undefined} onClick={back}>
        <NocheIcon icon="back" size={20} />
      </button>
      <p className={tx('bodySmall', 'check-label-text check-dock__count')}>
        {oneMulti ? copy.chosenOf(selected.length, itemQuestionCount(item)) : copy.answeredOf(answered, total)}
      </p>
      {page < items.length - 1
        ? <DockPill label={copy.next} onPress={advance} trailing />
        : <DockPill label={copy.finishTask} onPress={askFinish} accent />}
    </div>
  );

  const context: ReactNode = matches ? null : passage === undefined ? null : (
    <>
      {task.passages.length < 2 ? null : (
        <Segmented label={copy.taskLabel(task.number)} selected={passage.id}
          options={task.passages.map((entry, index) => ({ value: entry.id, label: entry.title ?? String(index + 1) }))}
          onChange={setPassage} />
      )}
      <ContextCard passage={passage} resolve={ctx.picture} language={ctx.language} titleAsLabel
        {...(!exam && task.kind === 'fillGap' ? { bodyNode: <GapPassage passage={passage} task={task} items={items} page={page}
          goTo={(index) => { gapTapped.current = index !== page; goTo(saved.taskIndex, index); }} ctx={ctx} /> } : {})} />
    </>
  );

  return (
    <>
      <ScrollFooterLayout padding={[8, 16, 16]} footer={null}>
        <CourseText as="p" course={ctx.language} type="bodyLarge" className="check-label-text">{task.instructions}</CourseText>
        {listening && (!exam || ids.length > 0) ? <AudioCard key={playKey} ctx={ctx} ids={ids} playKey={playKey} task={task} /> : null}
        {context}
        {matches ? <MatchCards task={task} item={item} chosen={chosenId} language={ctx.language} resolve={ctx.picture} onChoose={choose} /> : null}
        {!exam ? task.items.filter((entry) => entry.isExample).map((entry) => <ExampleCallout key={entry.id} item={entry} task={task} ctx={ctx} />) : null}
      </ScrollFooterLayout>
      <div className="check-dock check-dock--split">
        <div className="check-dock__scroll" ref={dock}>
          {matches ? (
            <>
              <div className="check-question" ref={question} tabIndex={-1}>
                <p className={tx('label', 'check-label-text')} aria-live="polite">{item.isExample ? examCopy.exampleLabel : unit}</p>
                {item.prompt === '' ? null : <CourseText as="p" course={ctx.language} type="lessonPrompt">{item.prompt}</CourseText>}
              </div>
              <LetterGrid task={task} item={item} options={opts} chosen={chosenId} onChoose={choose} />
            </>
          ) : item.isExample ? (
            <div className="check-question" ref={question} tabIndex={-1}>
              <ExampleCallout item={item} task={task} ctx={ctx} />
              {exam ? <p className={tx('bodySmall', 'check-label-text')}>{examCopy.exampleLabel}</p> : null}
            </div>
          ) : (
            <>
              <div className="check-question" ref={question} tabIndex={-1}>
                <p className={tx('label', 'check-label-text')} aria-live="polite">{unit}</p>
                {item.prompt === '' ? null : <CourseText as="p" course={ctx.language} type="lessonPrompt">{item.prompt}</CourseText>}
                {item.picture === undefined ? null : <Picture path={item.picture} resolve={ctx.picture} size={96} />}
              </div>
              {multi ? <p className={tx('bodySmall', 'check-label-text')}>{copy.chooseCountOf(item.selectCount, opts.length)}</p> : null}
              <div className="check-options" data-grid={grid} role="group" aria-label={multi ? copy.chooseCountOf(item.selectCount, opts.length) : copy.answerChoicesLabel}>
                {opts.map((option, position) => (
                  <OptionCard key={option.id} option={option} tile={picturesIn}
                    letter={exam ? option.label ?? letterFor(position, true) : letterFor(position, upper)}
                    selected={selected.includes(option.id)} ctx={ctx}
                    disabled={multi && selected.length >= item.selectCount && !selected.includes(option.id)}
                    onPress={() => { choose(option); }} />
                ))}
              </div>
            </>
          )}
        </div>
        <div className="check-dock__bar">{dockFooter}</div>
      </div>
    </>
  );
}

function skillName(skill: PaperContext['run']['paper']['skill']): string {
  return skill.charAt(0).toUpperCase() + skill.slice(1);
}
