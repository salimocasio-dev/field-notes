import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { CardChoices, Choice, CourseText, Outline, PassageView, Primary, TimerLabel } from './components.tsx';
import { examShownPassage } from './exam-scoring.ts';
import { fillTalkChoices, prepElapsed } from './exam-session.ts';
import { assessmentTiming, fatalSpeechErrors, unlockAudio } from './media.ts';
import { mapStrings, scoredItems, string, type CheckItem, type CheckPassage, type CheckTask } from './models.ts';
import { speakingChoicesKey } from './objective.ts';
import { asksForCard, selectedCard } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { remainingMs } from './run.ts';
import { withAnswer } from './store.ts';
import { useMedia } from './use-media.ts';
import { copy } from './wording.ts';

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

function PlacementPrep({ task, passage, ctx, next }: {
  readonly task: CheckTask; readonly passage: CheckPassage | undefined; readonly ctx: PaperContext; readonly next: () => void;
}) {
  const [end] = useState(() => ctx.run.services.clock.nowMs() + (task.prepSeconds ?? 15) * 1000);
  const left = Math.max(0, end - ctx.run.services.clock.nowMs());
  useEffect(() => {
    if (left === 0 && ctx.live()) next();
  }, [left]);
  return (
    <section className="check-card">
      <h3>{copy.prepare}</h3>
      <TimerLabel label={copy.prepTime} ms={left} />
      {passage === undefined ? null : <PassageView passage={passage} language={ctx.language} resolve={ctx.picture} />}
      <Primary label={copy.continue} onPress={next} />
    </section>
  );
}

function SpeakingPrompt({ item, task, ctx, next }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly ctx: PaperContext; readonly next: () => void;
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
  return (
    <section className="check-card">
      <h3>{copy.promptAudio}</h3>
      <p role="status">{status === 'failed' ? copy.audioFailed : status === 'playing' ? copy.samplePlaying : ''}</p>
      <Outline label={status === 'failed' ? copy.audioRetry : status === 'unlock' ? copy.audioUnlock : copy.playAgain}
        onPress={status === 'playing' || played >= max ? undefined : () => { void hear(unlockAudio(ctx.media.clipPlayer)); }} />
      <Primary label={copy.speakNow} onPress={status === 'heard' ? next : undefined} />
    </section>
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

function PlacementRecord({ item, task, selected, ctx, next }: {
  readonly item: CheckItem; readonly task: CheckTask; readonly selected: string | undefined;
  readonly ctx: PaperContext; readonly next: () => void;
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

  return (
    <section className="check-card">
      <h3>{copy.speakNow}</h3>
      {item.clipId === undefined ? <CourseText as="p" course={ctx.language}>{item.prompt}</CourseText> : null}
      {choice?.text === undefined ? null : <CourseText as="p" course={ctx.language}>{choice.text}</CourseText>}
      <TimerLabel label={copy.speakTime} ms={left} />
      <p role="status">{left === 0 || end.saving ? copy.savingSpeech : status === 'listening' ? copy.micListening : status === 'silent' ? copy.noSpeech : copy.heard}</p>
      {transcript === '' ? null : <CourseText as="p" course={ctx.language}>{transcript}</CourseText>}
      {status === 'silent' && left > 0 && !end.saving ? <Outline label={copy.retryMic} onPress={record} /> : null}
      <Primary label={copy.doneSpeaking} onPress={left === 0 || end.saving ? undefined : end.finish} />
    </section>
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
  return (
    <>
      <CourseText as="h2" course={ctx.language}>{task.title}</CourseText>
      <CourseText as="p" course={ctx.language}>{task.instructions}</CourseText>
      {step?.kind === 'card' ? <CardChoices cards={task.passages} selection={choices[task.id]} choose={(id) => { choose(task.id, id); }}
        language={ctx.language} resolve={ctx.picture} /> : null}
      {step?.kind === 'prep' ? <PlacementPrep key={index} task={task} passage={card} ctx={ctx} next={advance} /> : null}
      {step?.kind === 'situation' ? (
        <section className="check-card">
          <h3>{copy.chooseSituation}</h3>
          {step.item.options.map((option) => <Choice key={option.id} selected={choices[step.item.id] === option.id} onPress={() => { choose(step.item.id, option.id); }}>
            <CourseText course={ctx.language}>{option.text ?? option.label}</CourseText>
          </Choice>)}
        </section>
      ) : null}
      {step?.kind === 'listen' || step?.kind === 'record' ? (
        <div className="check-columns">
          {shown === undefined ? null : <PassageView passage={shown} language={ctx.language} resolve={ctx.picture} />}
          {step.kind === 'listen' ? <SpeakingPrompt key={`listen-${String(index)}`} item={step.item} task={task} ctx={ctx} next={advance} /> :
            <PlacementRecord key={`record-${String(index)}`} item={step.item} task={task} selected={choices[step.item.id]} ctx={ctx} next={advance} />}
        </div>
      ) : null}
    </>
  );
}

export function ExamPreparation({ ctx }: { readonly ctx: PaperContext }) {
  const { run, language, picture } = ctx;
  const { paper, state } = run;
  const left = paper.prepSeconds * 1000 - prepElapsed(paper, state, run.services.clock.nowMs());
  const tasks = paper.tasks.filter(({ prepSeconds }) => (prepSeconds ?? 0) > 0);
  const complete = tasks.every((task) => {
    if (!asksForCard(task)) return true;
    const card = task.passages.find(({ id }) => id === state.choices[task.id]);
    return card !== undefined && state.options[task.id]?.length === Math.min(3, card.points.length);
  });
  function start() {
    ctx.change({ ...fillTalkChoices(paper, run.state), startedAtMs: run.services.clock.nowMs() });
  }
  return (
    <>
      <h2>{copy.prep}</h2>
      <TimerLabel label={copy.prepTime} ms={left} />
      {tasks.map((task) => {
        const choice = state.choices[task.id];
        const card = task.passages.find(({ id }) => id === choice) ?? (asksForCard(task) ? undefined : task.passages[0]);
        const selected = state.options[task.id] ?? [];
        const max = Math.min(3, card?.points.length ?? 0);
        return (
          <section className="check-card" key={task.id}>
            <CourseText as="h3" course={language}>{task.title}</CourseText>
            {asksForCard(task) ? <CardChoices cards={task.passages} selection={choice} language={language} resolve={picture} choose={(id) => {
              ctx.change({ choices: { ...state.choices, [task.id]: id }, options: { ...state.options, [task.id]: [] } });
            }} /> : card === undefined ? null : <PassageView passage={card} language={language} resolve={picture} />}
            {card !== undefined && asksForCard(task) ? (
              <div className="check-stack" role="group" aria-label={copy.chooseCount(max)}>
                <p>{copy.chosen(selected.length, max)}</p>
                {card.points.map((point, index) => <Choice key={index} selected={selected.includes(index)}
                  disabled={selected.length >= max && !selected.includes(index)} onPress={() => {
                    const points = selected.includes(index) ? selected.filter((n) => n !== index) : [...selected, index].sort((a, b) => a - b);
                    ctx.change({ options: { ...state.options, [task.id]: points } });
                  }}><CourseText course={language}>{point}</CourseText></Choice>)}
              </div>
            ) : null}
          </section>
        );
      })}
      <label className="check-editor">{copy.prepNotes}
        <textarea spellCheck={false} value={state.notes ?? ''} onChange={(event) => { ctx.change({ notes: event.currentTarget.value }); }} />
      </label>
      <Primary label={copy.startTalk} onPress={complete ? start : undefined} />
    </>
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
  return (
    <section className="check-card">
      <CourseText as="h2" course={ctx.language}>{task.title}</CourseText>
      <CourseText as="p" course={ctx.language}>{item.prompt}</CourseText>
      {card === undefined || (examiner !== undefined && phase !== 'failed') ? null :
        <PassageView passage={card} language={ctx.language} resolve={ctx.picture} points={points} />}
      {saved.notes === undefined || saved.notes === '' ? null : <div><h3>{copy.prepNotes}</h3><CourseText as="p" course={ctx.language}>{saved.notes}</CourseText></div>}
      <TimerLabel label={copy.speakTime} ms={Math.max(0, limit - elapsed)} />
      <p role="status">{phase === 'playing' ? copy.samplePlaying : phase === 'failed' ? copy.audioFailed :
        expired ? copy.savingSpeech : phase === 'listening' ? copy.micListening : ''}</p>
      {hasText ? <CourseText as="p" course={ctx.language}>{string(saved.answers[item.id])}</CourseText> : null}
      {clip !== undefined && !hasText && plays < 2 && !expired && phase !== 'playing' ? <Outline label={phase === 'failed' ? copy.audioRetry : copy.playAgain}
        onPress={() => {
          ctx.change({ spentMs: { ...run.state.spentMs, [item.id]: elapsed } });
          prompt(unlockAudio(ctx.media.clipPlayer));
        }} /> : null}
      {phase === 'failed' ? <Outline label={copy.record} onPress={capture} /> : null}
      <Primary label={copy.doneSpeaking} onPress={phase === 'playing' || expired ? undefined : () => {
        const used = Math.min(limit, Math.max(elapsed, captureStart.base + run.services.clock.nowMs() - captureStart.at));
        ctx.change({ spentMs: { ...run.state.spentMs, [item.id]: phase === 'listening' ? used : base } });
        end.finish();
      }} />
    </section>
  );
}
