import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { NocheIcon } from '@coqui/ui';
import { ChoiceCard, ContextCard, DockPill, PinnedFooter, PinnedLinkFooter, ScrollFooterLayout } from './chrome.tsx';
import { AudioBars, BulletLine, Card, CourseText, Primary, ProgressBar, Outline, SectionLabel, tx } from './components.tsx';
import { examShownPassage } from './exam-scoring.ts';
import { fillTalkChoices } from './exam-session.ts';
import { assessmentTiming, fatalSpeechErrors, unlockAudio } from './media.ts';
import { mapStrings, scoredItems, string, type CheckItem, type CheckPassage, type CheckTask } from './models.ts';
import { speakingChoicesKey } from './objective.ts';
import { asksForCard, selectedCard } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { remainingMs } from './run.ts';
import { withAnswer } from './store.ts';
import { useMedia } from './use-media.ts';
import { copy, examCopy, timeText } from './wording.ts';

type PlacementStep =
  | { readonly kind: 'card' | 'prep' }
  | { readonly kind: 'situation' | 'listen' | 'record'; readonly item: CheckItem };

export function placementSteps(task: CheckTask): readonly PlacementStep[] {
  const steps: PlacementStep[] = [];
  if (asksForCard(task)) steps.push({ kind: 'card' });
  if ((task.prepSeconds ?? 0) > 0) steps.push({ kind: 'prep' });
  for (const item of scoredItems(task)) {
    if (item.options.length > 1 && item.answerKey.correctOptionId === undefined && item.answerKey.correctOptionIds.length === 0) {
      steps.push({ kind: 'situation', item });
    }
    if (item.clipId !== undefined) steps.push({ kind: 'listen', item });
    steps.push({ kind: 'record', item });
  }
  return steps;
}

function PlacementPrep({ task, passage, ctx, next, lead }: {
  readonly task: CheckTask; readonly passage: CheckPassage | undefined; readonly ctx: PaperContext; readonly next: () => void;
  readonly lead: ReactNode;
}) {
  const [end] = useState(() => ctx.run.services.clock.nowMs() + (task.prepSeconds ?? 15) * 1000);
  const left = Math.max(0, end - ctx.run.services.clock.nowMs());
  useEffect(() => {
    if (left === 0 && ctx.live()) next();
  }, [left]);
  return (
    <ScrollFooterLayout padding={[8, 16, 16]}
      footer={<PinnedLinkFooter primaryLabel={copy.continueSpeaking} onPrimary={next} quietLabel={copy.backToLevelCheck} onQuiet={ctx.leave} />}>
      {lead}
      <SectionLabel>{examCopy.prepareTitle([])}</SectionLabel>
      <p className={tx('rowTitle', 'check-label-text')} role="timer">{copy.timeRemainingShort(left / 1000)}</p>
      {passage === undefined ? null : <ContextCard passage={passage} resolve={ctx.picture} language={ctx.language} />}
    </ScrollFooterLayout>
  );
}

function SpeakingPrompt({ item, task, ctx, next, lead }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext; readonly next: () => void; readonly lead: ReactNode;
}) {
  const media = useMedia(ctx.media);
  const [status, setStatus] = useState<'playing' | 'heard' | 'failed' | 'unlock'>('unlock');
  const max = task.maxPlays || 2;
  const key = item.id;
  const played = ctx.run.state.plays[key] ?? 0;

  async function hear(unlocked: Promise<boolean>) {
    const turn = media.begin(ctx.live);
    setStatus('playing');
    if (!await unlocked) {
      if (turn.live()) setStatus('failed');
      return;
    }
    const ok = await turn.play(item.clipId === undefined ? [] : [item.clipId]) === 'played';
    if (!turn.live()) return;
    if (ok) ctx.change({ plays: { ...ctx.run.state.plays, [key]: (ctx.run.state.plays[key] ?? 0) + 1 } });
    setStatus(ok ? 'heard' : 'failed');
  }
  useEffect(() => {
    if (played > 0) setStatus('heard');
    else if (ctx.audioReady !== undefined) void hear(ctx.audioReady);
    return media.stop;
  }, [item.id]);
  const hearAgain = status === 'playing' || played >= max ? undefined : () => { void hear(unlockAudio(ctx.media.clipPlayer)); };
  return (
    <ScrollFooterLayout padding={[8, 16, 16]}
      footer={<PinnedLinkFooter primaryLabel={copy.answerNow} onPrimary={status === 'heard' ? next : undefined}
        quietLabel={copy.backToLevelCheck} onQuiet={ctx.leave} />}>
      {lead}
      <Card className="check-status-card">
        <div className="check-status-card__row">
          <AudioBars active={status === 'playing'} />
          <p className={tx('primarySmall')} role="status">{status === 'failed' ? copy.audioFailedTitle
            : status === 'playing' ? copy.listenToQuestion : status === 'heard' ? copy.endOfQuestion : copy.listenToQuestion}</p>
        </div>
        <p className={tx('bodySmall', 'check-label-text')}>{status === 'failed' ? copy.audioFailedSub
          : status === 'heard' ? (played >= max ? copy.heardTwiceAnswerReady : copy.answerOrHearOnceMore) : copy.spokenNotWrittenHelp}</p>
        {status === 'heard' && played < max ? <Outline label={copy.hearOnceMore} expand={false} onPress={hearAgain} /> : null}
        {status === 'failed' || status === 'unlock' ? <Outline label={copy.audioTryAgain} expand={false}
          onPress={() => { void hear(unlockAudio(ctx.media.clipPlayer)); }} /> : null}
      </Card>
    </ScrollFooterLayout>
  );
}

// The button and the response clock may finish the same answer. Stop
// starting turns immediately, but let the current one deliver its words.
function useAnswerEnd(ctx: PaperContext, stop: () => void, next: () => void) {
  const phase = useRef<'open' | 'ending' | 'cancelled'>('open');
  const [saving, setSaving] = useState(false);
  const cancel = () => { phase.current = 'cancelled'; };
  useLayoutEffect(() => {
    phase.current = 'open';
    return cancel;
  }, []);
  function finish() {
    if (phase.current !== 'open' || !ctx.live()) return;
    phase.current = 'ending';
    const advance = () => {
      if (phase.current !== 'ending' || !ctx.live()) return;
      stop();
      next();
    };
    if (!ctx.speech.pending) { advance(); return; }
    setSaving(true);
    void ctx.speech.finish().then(advance);
  }
  return { saving, finish, cancel, open: () => phase.current === 'open' };
}

function PlacementRecord({ item, task, selected, ctx, next, lead }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly selected: string | undefined;
  readonly ctx: PaperContext; readonly next: () => void; readonly lead: ReactNode;
}) {
  const media = useMedia(ctx.media);
  const end = useAnswerEnd(ctx, media.stop, next);
  const [status, setStatus] = useState<'listening' | 'heard' | 'silent'>('listening');
  const [started, setStarted] = useState(() => ctx.run.services.clock.nowMs());
  const saved = ctx.run.state;
  const transcript = string(saved.answers[item.id]);
  const choice = item.options.find(({ id }) => id === selected);
  const left = Math.min(remainingMs(ctx.run),
    Math.max(0, started + (task.responseSeconds ?? 30) * 1000 - ctx.run.services.clock.nowMs()));

  function record() {
    if (!end.open() || !ctx.live()) return;
    const turn = media.begin(ctx.active);
    setStarted(ctx.run.services.clock.nowMs());
    setStatus('listening');
    const limit = Math.min((task.responseSeconds ?? 30) * 1000, remainingMs(ctx.run));
    void ctx.speech.listen(turn, item.id, limit).then((result) => {
      if (!turn.live() || !ctx.live() || result === null) return;
      if (result.error !== null && fatalSpeechErrors.has(result.error)) { end.cancel(); ctx.micFailed(); return; }
      if ((result.alternatives[0]?.trim() ?? '') === '') { setStatus('silent'); return; }
      setStatus('heard');
    });
  }
  useEffect(() => {
    let active = true;
    queueMicrotask(() => { if (active) record(); });
    return () => { active = false; media.stop(); };
  }, [item.id]);
  useEffect(() => {
    if (left === 0) end.finish();
  }, [left]);

  const saving = left === 0 || end.saving;
  return (
    <ScrollFooterLayout padding={[8, 16, 16]}
      footer={<PinnedLinkFooter primaryLabel={copy.finishAnswer} onPrimary={saving ? undefined : end.finish}
        quietLabel={copy.backToLevelCheck} onQuiet={ctx.leave} />}>
      {lead}
      <Card className="check-status-card">
        <div className="check-status-card__row">
          <AudioBars active={status === 'listening' && !saving} />
          <p className={tx('primarySmall')} role="status">{saving ? copy.recordingYourAnswer : status === 'silent' ? copy.nothingHeardTryAgain
            : copy.recordingYourAnswer}</p>
          <span className={tx('rowTitle', 'check-label-text')} role="timer">{copy.timeRemainingShort(left / 1000)}</span>
        </div>
        {item.clipId === undefined ? <CourseText as="p" course={ctx.language} type="bodyLarge">{item.prompt}</CourseText> : null}
        {choice?.text === undefined ? null : <CourseText as="p" course={ctx.language} type="bodyLarge">{choice.text}</CourseText>}
        {transcript === '' ? null : <CourseText as="p" course={ctx.language} type="body" className="check-label-text">{transcript}</CourseText>}
        {status === 'silent' && !saving ? <Outline label={copy.trySpeakingAgain} expand={false} onPress={record} /> : null}
      </Card>
    </ScrollFooterLayout>
  );
}

export function PlacementSpeaking({ task, ctx }: { readonly task: CheckTask; readonly ctx: PaperContext }) {
  const saved = ctx.run.state;
  const steps = placementSteps(task);
  const index = Math.min(saved.stepIndex, steps.length - 1);
  const step = steps[index];
  const choices = mapStrings(saved.answers[speakingChoicesKey]);
  const advance = () => {
    if (index + 1 < steps.length) ctx.change({ stepIndex: index + 1 });
    else ctx.nextTask();
  };
  function choose(key: string, id: string) {
    if (ctx.change({ answers: withAnswer(saved.answers, speakingChoicesKey, { ...choices, [key]: id }) })) advance();
  }
  const card = selectedCard(task, choices);
  const shown = step !== undefined && 'item' in step ?
    task.passages.find(({ id }) => id === step.item.passageId) ?? card : card;
  const recording = step?.kind === 'listen' || step?.kind === 'record';
  const choiceBody = (
    <>
      {step?.kind === 'card' ? (
        <div className="check-choices">
          {task.passages.map((entry, i) => (
            <ChoiceCard key={entry.id} label={copy.promptChoiceLabel(i + 1)} selected={choices[task.id] === entry.id}
              picture={entry.picture} title={entry.title} text={entry.text} resolve={ctx.picture} language={ctx.language}
              onPress={() => { choose(task.id, entry.id); }} />
          ))}
        </div>
      ) : null}
      {step?.kind === 'situation' ? (
        <div className="check-choices">
          {step.item.options.map((option, i) => (
            <ChoiceCard key={option.id} label={copy.promptChoiceLabel(i + 1)} selected={choices[step.item.id] === option.id}
              text={option.text ?? option.label} picture={option.picture} resolve={ctx.picture} language={ctx.language}
              onPress={() => { choose(step.item.id, option.id); }} />
          ))}
        </div>
      ) : null}
    </>
  );
  const lead = (
    <>
      <CourseText as="p" course={ctx.language} type="bodyLarge" className="check-label-text">{task.instructions}</CourseText>
      {shown !== undefined && recording ? <ContextCard passage={shown} resolve={ctx.picture} language={ctx.language} /> : null}
    </>
  );
  if (step?.kind === 'prep') return <PlacementPrep key={index} task={task} passage={card} ctx={ctx} next={advance} lead={lead} />;
  if (step?.kind === 'listen') return <SpeakingPrompt key={`listen-${String(index)}`} item={step.item} task={task} ctx={ctx} next={advance} lead={lead} />;
  if (step?.kind === 'record') {
    return <PlacementRecord key={`record-${String(index)}`} item={step.item} task={task} selected={choices[step.item.id]} ctx={ctx} next={advance} lead={lead} />;
  }
  return <ScrollFooterLayout padding={[8, 16, 16]} footer={null}>{lead}{choiceBody}</ScrollFooterLayout>;
}

export function ExamPreparation({ ctx }: { readonly ctx: PaperContext }) {
  const { run, language } = ctx;
  const { paper, state } = run;
  const tasks = paper.tasks.filter(({ prepSeconds }) => (prepSeconds ?? 0) > 0);
  const complete = tasks.every((task) => {
    if (!asksForCard(task)) return true;
    const card = task.passages.find(({ id }) => id === state.choices[task.id]);
    return card !== undefined && state.options[task.id]?.length === Math.min(3, card.points.length);
  });
  function start() {
    ctx.change({ ...fillTalkChoices(paper, run.state), startedAtMs: run.services.clock.nowMs() });
  }
  const preparedNumbers = tasks.filter(asksForCard).map(({ number }) => number);
  const prepared = tasks.filter((task) => !asksForCard(task) || preparedNumbers.includes(task.number)).map(({ number }) => number);
  const notPrepared = paper.tasks.filter((task) => !(task.prepSeconds && task.prepSeconds > 0)).map(({ number }) => number);
  const minutes = Math.round(paper.prepSeconds / 60);
  const firstIncomplete = tasks.find((task) => {
    if (!asksForCard(task)) return false;
    const chosen = task.passages.find(({ id }) => id === state.choices[task.id]);
    return chosen === undefined || (state.options[task.id]?.length ?? 0) !== Math.min(3, chosen.points.length);
  });
  return (
    <ScrollFooterLayout padding={[8, 16, 16]}
      footer={(
        <PinnedFooter>
          <Primary label={copy.startSpeaking} onPress={complete ? start : undefined} />
          {firstIncomplete === undefined ? null : (
            <p className={tx('bodySmall', 'check-label-text check-order')}>{examCopy.chooseFirst(3, firstIncomplete.number)}</p>
          )}
        </PinnedFooter>
      )}>
      <p className={tx('bodyLarge', 'check-label-text')}>
        {examCopy.prepIntro(minutes, prepared, notPrepared)}
      </p>
      {tasks.map((task) => {
        const choice = state.choices[task.id];
        const card = task.passages.find(({ id }) => id === choice) ?? (asksForCard(task) ? undefined : task.passages[0]);
        const selected = state.options[task.id] ?? [];
        const max = Math.min(3, card?.points.length ?? 0);
        return (
          <div key={task.id} className="check-lesson-card">
            <p className={tx('label', 'check-label-text')}>{examCopy.taskUpTo(task.number, Math.round((task.responseSeconds ?? 0) / 60)).toUpperCase()}</p>
            <CourseText as="h3" course={language} type="primarySmall">{task.title}</CourseText>
            <CourseText as="p" course={language} type="bodyLarge">{task.instructions}</CourseText>
            {asksForCard(task) ? (
              <div className="check-pills" role="group" aria-label={copy.taskLabel(task.number)}>
                {task.passages.map((entry, i) => (
                  <button key={entry.id} type="button" className={tx('button', 'check-chip-btn')} aria-label={entry.title ?? copy.promptChoiceLabel(i + 1)}
                    aria-pressed={card?.id === entry.id}
                    onClick={() => {
                      if (card?.id === entry.id) return;
                      ctx.change({ choices: { ...state.choices, [task.id]: entry.id }, options: { ...state.options, [task.id]: [] } });
                    }}>
                    <CourseText as="span" course={language} type="button">{entry.title ?? copy.promptChoiceLabel(i + 1)}</CourseText>
                  </button>
                ))}
              </div>
            ) : null}
            {card !== undefined && asksForCard(task) ? (
              <div className="check-stack" role="group" aria-label={copy.chooseCountOf(max, card.points.length)}>
                <p className={tx('bodySmall', 'check-label-text')}>{copy.chosenOf(selected.length, max)}</p>
                {card.points.map((point, index) => {
                  const on = selected.includes(index);
                  return (
                    <button key={index} type="button" className="check-option" data-selected={on} aria-pressed={on}
                      disabled={selected.length >= max && !on} onClick={() => {
                        const points = on ? selected.filter((n) => n !== index) : [...selected, index].sort((x, y) => x - y);
                        ctx.change({ options: { ...state.options, [task.id]: points } });
                      }}>
                      <span className="check-option__content"><CourseText as="span" course={language} type="bodyLarge">{point}</CourseText></span>
                    </button>
                  );
                })}
              </div>
            ) : card === undefined ? null : (
              <div className="check-bullets">
                {card.points.map((point, i) => <BulletLine key={i}><CourseText as="span" course={language} type="body">{point}</CourseText></BulletLine>)}
              </div>
            )}
          </div>
        );
      })}
      <label className="check-editor">
        <span className={tx('rowTitle')}>{examCopy.yourNotes}</span>
        <textarea className={tx('bodyLarge', 'check-field')} rows={4} spellCheck={false} value={state.notes ?? ''}
          onChange={(event) => { ctx.change({ notes: event.currentTarget.value }); }} />
      </label>
    </ScrollFooterLayout>
  );
}

export function ExamSpeaking({ task, ctx }: { readonly task: CheckTask; readonly ctx: PaperContext }) {
  const { run } = ctx;
  const items = scoredItems(task);
  const index = Math.max(0, Math.min(run.state.stepIndex, items.length - 1));
  const item = items[index];
  if (item === undefined) return null;
  const next = () => {
    if (index + 1 < items.length) ctx.change({ stepIndex: index + 1 });
    else ctx.nextTask();
  };
  return <ExamAnswer key={item.id} ctx={ctx} task={task} item={item} index={index} next={next} />;
}

function ExamAnswer({ item, task, index, ctx, next }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly index: number; readonly ctx: PaperContext; readonly next: () => void;
}) {
  const media = useMedia(ctx.media);
  const end = useAnswerEnd(ctx, media.stop, next);
  const { run } = ctx;
  const saved = run.state;
  const items = scoredItems(task);
  const spent = saved.spentMs ?? {};
  const base = spent[item.id] ?? 0;
  const prior = items.slice(0, index).reduce((sum, entry) => sum + (spent[entry.id] ?? 0), 0);
  const limit = Math.round(Math.max(0, (task.responseSeconds ?? 30) * 1000 - prior) / (items.length - index));
  const card = examShownPassage(run.paper, task, item, saved.choices);
  const examiner = (task.prepSeconds ?? 0) <= 0 && index === 0 ? card : undefined;
  const clip = examiner?.clipId;
  const playKey = examiner?.id ?? item.id;
  const plays = saved.plays[playKey] ?? 0;
  const hasText = string(saved.answers[item.id]) !== '';
  const [phase, setPhase] = useState<'playing' | 'listening' | 'failed' | 'ready'>('ready');
  const [captureStart, setCaptureStart] = useState(() => ({ at: run.services.clock.nowMs(), base }));
  const elapsed = phase === 'listening' ? Math.min(limit, Math.max(base, captureStart.base + run.services.clock.nowMs() - captureStart.at)) : base;

  function capture() {
    if (!end.open() || !ctx.live()) return;
    const turn = media.begin(ctx.active);
    const begin = run.services.clock.nowMs();
    const original = run.state.spentMs?.[item.id] ?? 0;
    setCaptureStart({ at: begin, base: original });
    setPhase('listening');
    void (async () => {
      let silentTurns = 0;
      let quiet = 0;
      let otherErrors = 0;
      while (end.open() && turn.live() && ctx.live()) {
        const started = run.services.clock.nowMs();
        const used = Math.max(run.state.spentMs?.[item.id] ?? 0, original + started - begin);
        const room = Math.min(limit - used, remainingMs(run));
        if (room <= 0) return;
        const result = await ctx.speech.listen(turn, item.id, Math.min(room, assessmentTiming.examTurn), room);
        if (!end.open() || !turn.live() || !ctx.live() || result === null) return;
        const now = run.services.clock.nowMs();
        const latest = run.state;
        const heard = result.alternatives[0]?.trim() ?? '';
        const previous = string(latest.answers[item.id]);
        const time = Math.min(limit, Math.max(used, original + now - begin));
        ctx.change({ spentMs: { ...latest.spentMs, [item.id]: time } });
        if (time >= limit) return;
        if (heard === '') {
          silentTurns++;
          quiet += Math.max(0, now - started);
          const error = result.error;
          if (error !== null && error !== 'no-speech' && error !== 'aborted') {
            otherErrors++;
            if (fatalSpeechErrors.has(error) || otherErrors >= assessmentTiming.examErrors) { ctx.micFailed(); return; }
          } else otherErrors = 0;
          if (previous !== '' && (quiet >= assessmentTiming.examQuiet || silentTurns >= assessmentTiming.examSilentTurns)) { next(); return; }
        } else {
          silentTurns = 0;
          quiet = 0;
          otherErrors = 0;
        }
        if (!await turn.wait(assessmentTiming.examPause)) return;
      }
    })();
  }

  function prompt(unlocked: Promise<boolean>) {
    if (clip === undefined) return;
    const turn = media.begin(ctx.live);
    setPhase('playing');
    void (async () => {
      const ready = await unlocked;
      if (!turn.live()) return;
      const priorPlays = run.state.plays[playKey] ?? 0;
      const result = ready ? await turn.play([clip], () => {
        ctx.change({ plays: { ...run.state.plays, [playKey]: priorPlays + 1 } });
      }) : 'unavailable';
      if (!turn.live()) return;
      if (result !== 'played') {
        if (result === 'failed') ctx.change({ plays: { ...run.state.plays, [playKey]: priorPlays } });
        setPhase('failed');
        return;
      }
      setPhase('ready');
      capture();
    })();
  }

  useEffect(() => {
    let active = true;
    queueMicrotask(() => {
      if (!active || !ctx.live()) return;
      if (base >= limit) next();
      else if (clip !== undefined && plays === 0) {
        if (ctx.audioReady !== undefined) prompt(ctx.audioReady);
        else setPhase('failed');
      } else capture();
    });
    return () => { active = false; media.stop(); };
  }, [item.id]);

  useEffect(() => {
    if (phase !== 'listening' || !end.open() || !ctx.live()) return;
    if (elapsed > (run.state.spentMs?.[item.id] ?? 0)) {
      ctx.change({ spentMs: { ...run.state.spentMs, [item.id]: elapsed } });
    }
    if (elapsed >= limit) end.finish();
  }, [elapsed, limit, phase]);

  const expired = end.saving || elapsed >= limit || remainingMs(run) === 0;
  const points = asksForCard(task) ? (saved.options[task.id] ?? []).flatMap((point) => {
    const text = card?.points[point];
    return text === undefined ? [] : [text];
  }) : (task.prepSeconds ?? 0) > 0 || phase === 'failed' ? card?.points ?? [] : [];
  const hearAgain = clip !== undefined && !hasText && plays < 2 && !expired && phase !== 'playing';
  const turnLimit = Math.round(limit / 1000);
  const clockText = (ms: number) => timeText(ms);
  const status = phase === 'playing' ? examCopy.examinerSpeaking
    : phase === 'failed' ? examCopy.recordingDidNotPlay : expired ? copy.recordingYourAnswer
    : phase === 'listening' ? examCopy.listeningToYou : copy.recordingYourAnswer;
  return (
    <>
      <ScrollFooterLayout padding={[8, 16, 16]} footer={null}>
        <CourseText as="p" course={ctx.language} type="bodyLarge">{item.prompt}</CourseText>
        {card === undefined || (examiner !== undefined && phase !== 'failed') ? null : (
          <div className="check-lesson-card">
            <p className={tx('label', 'check-label-text')}>{examCopy.taskUpTo(task.number, Math.round((task.responseSeconds ?? 0) / 60)).toUpperCase()}</p>
            <CourseText as="h3" course={ctx.language} type="primarySmall">{card.title ?? task.title}</CourseText>
            {card.picture === undefined ? null : <ContextCard passage={{ ...card, title: '', text: '', points: [] }} resolve={ctx.picture} language={ctx.language} />}
            <div className="check-bullets">
              {(points.length > 0 ? points : card.points).map((point, i) => (
                <BulletLine key={i}><CourseText as="span" course={ctx.language} type="body">{point}</CourseText></BulletLine>
              ))}
            </div>
          </div>
        )}
        {saved.notes === undefined || saved.notes === '' ? null : (
          <Card><SectionLabel>{examCopy.yourNotes}</SectionLabel><CourseText as="p" course={ctx.language} type="body">{saved.notes}</CourseText></Card>
        )}
        {hasText ? <CourseText as="p" course={ctx.language} type="body" className="check-label-text">{string(saved.answers[item.id])}</CourseText>
          : phase === 'listening' ? <p className={tx('bodySmall', 'check-label-text')}>{examCopy.nothingHeardYet}</p> : null}
      </ScrollFooterLayout>
      <div className="check-dock check-talk">
        <div className="check-talk__row">
          <span className="check-mic-disc" aria-hidden="true"><NocheIcon icon="mic" size={22} /></span>
          <div className="check-status-card__text">
            <p className={tx('primarySmall')} role="status">{status}</p>
            <p className={tx('bodySmall', 'check-label-text')}>{examCopy.elapsedOf(clockText(Math.min(elapsed, limit)), clockText(turnLimit * 1000))}</p>
          </div>
          <AudioBars active={phase === 'listening' || phase === 'playing'} />
        </div>
        <ProgressBar value={limit <= 0 ? 0 : elapsed / limit} tone="other" track="ground" />
        <div className="check-dock__actions">
          {hearAgain ? <DockPill label={phase === 'failed' ? copy.audioTryAgain : copy.hearOnceMore} outline onPress={() => {
            ctx.change({ spentMs: { ...run.state.spentMs, [item.id]: elapsed } });
            prompt(unlockAudio(ctx.media.clipPlayer));
          }} /> : null}
          {phase === 'failed' ? <DockPill label={copy.startRecording} outline onPress={capture} /> : null}
          <DockPill label={copy.finishAnswer} outline disabled={phase === 'playing' || expired} onPress={() => {
            const used = Math.min(limit, Math.max(elapsed, captureStart.base + run.services.clock.nowMs() - captureStart.at));
            ctx.change({ spentMs: { ...run.state.spentMs, [item.id]: phase === 'listening' ? used : base } });
            end.finish();
          }} />
        </div>
      </div>
    </>
  );
}
