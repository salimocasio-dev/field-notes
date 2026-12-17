import { SpeechFinalizer } from './speech-finalizer.ts';
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { Key } from 'react';
import { CheckFrame, Confirm, Primary, TimerLabel, type Confirmation, type PictureResolver } from './components.tsx';
import { ExamPreparation, ExamSpeaking, PlacementSpeaking } from './speaking-runner.tsx';
import { ObjectiveRunner } from './objective-runner.tsx';
import { WritingRunner } from './writing-runner.tsx';
import { MicGate, SoundGate } from './gates.tsx';
import { assessmentTiming, unlockAudio } from './media.ts';
import { scoreTask } from './objective.ts';
import { scoreSpeakingTask } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { remainingMs, type AssessmentRun } from './run.ts';
import type { SkillOutcome } from './store.ts';
import type { MediaServices } from './use-media.ts';
import { copy, skillNames } from './wording.ts';

export interface PaperEnd {
  readonly timedOut: boolean;
  readonly stoppedEarly: boolean;
  readonly outcome?: SkillOutcome;
}

type Phase = 'sound' | 'mic' | 'run' | 'jump';

export function PaperRunner({ run, media, picture, soundClip, unlock, storageError, exit, finish }: {
  readonly run: AssessmentRun; readonly media: MediaServices; readonly picture: PictureResolver;
  readonly soundClip: string | undefined; readonly unlock: Promise<boolean> | undefined;
  readonly storageError: boolean; readonly exit: () => void; readonly finish: (end: PaperEnd) => void;
}) {
  const speaking = run.paper.skill === 'speaking';
  const writing = run.paper.skill === 'writing';
  const [phase, setPhase] = useState<Phase>(() => {
    if (!run.resumed && run.paper.requiresAudioCheck) return 'sound';
    return speaking && !run.resumed ? 'mic' : 'run';
  });
  const [audioReady, setAudioReady] = useState(unlock);
  const [confirmation, setConfirmation] = useState<Confirmation>();
  const [, refresh] = useState(0);
  const mounted = useRef(false);
  const closed = useRef(false);
  const [speech] = useState(() => new SpeechFinalizer(run));
  const timingOut = useRef(false);

  function active() {
    return mounted.current && !closed.current;
  }
  function endByTime() {
    if (!active() || timingOut.current) return;
    if (!speaking) { finishPaper(true); return; }
    timingOut.current = true;
    render();
    void speech.finish().then(() => { finishPaper(true); });
  }

  const render = () => { refresh((n) => n + 1); };
  function finishPaper(timedOut: boolean, stoppedEarly = false) {
    if (closed.current || !mounted.current) return;
    closed.current = true;
    if (run.mode === 'level') {
      const outcome = run.finish(timedOut);
      finish({ timedOut, stoppedEarly, outcome });
    } else {
      run.finish(timedOut);
      finish({ timedOut, stoppedEarly });
    }
  }
  function live(): boolean {
    if (!active() || timingOut.current) return false;
    run.tick();
    return run.state.startedAtMs === undefined || remainingMs(run) > 0;
  }
  useLayoutEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      // A completed exam must not be resurrected by the runner cleanup.
      if (!closed.current) run.pause();
    };
  }, [run]);

  useLayoutEffect(() => {
    if (phase === 'run') {
      run.start();
      run.tick();
      if (!live()) endByTime();
      else render();
    }
  }, [phase, run]);

  useEffect(() => {
    if (phase !== 'run' && !(run.mode === 'exam' && run.resumed)) return;
    const timer = setInterval(() => {
      if (live()) render();
      else endByTime();
    }, assessmentTiming.tick);
    return () => { clearInterval(timer); };
  }, [phase, run]);

  const state = run.state;
  const taskIndex = Math.min(state.taskIndex, run.paper.tasks.length - 1);
  const task = run.paper.tasks[taskIndex];
  const title = skillNames[run.paper.skill];

  function nextTask() {
    if (task === undefined || !live()) return;
    const early = run.mode === 'level' && (speaking ?
      scoreSpeakingTask(task, run.state.answers, run.services.language).shouldStopEarly :
      scoreTask(task, run.state.answers).shouldStopEarly);
    if (early || taskIndex >= run.paper.tasks.length - 1) {
      finishPaper(false, early);
      return;
    }
    if (run.mode === 'level' && !speaking) {
      run.pause();
      setPhase('jump');
    }
    run.update({ taskIndex: taskIndex + 1, pageIndex: 0, stepIndex: 0 });
    render();
  }
  function leave() {
    if (!mounted.current || closed.current) return;
    run.pause();
    closed.current = true;
    exit();
  }
  function askLeave() {
    if (phase === 'mic' || phase === 'sound') { leave(); return; }
    setConfirmation({ title: copy.leaveQuestion, body: run.mode === 'exam' ? copy.saveExam : copy.saveLevel,
      label: copy.leave, confirm: leave });
  }

  const ctx: PaperContext = {
    run, language: run.services.language, media, picture, audioReady, active, live, speech,
    change: (patch) => {
      if (!live()) return false;
      run.update(patch);
      render();
      return true;
    },
    nextTask,
    finish: () => { if (live()) finishPaper(false); },
    confirm: setConfirmation,
    micFailed: () => {
      if (!live()) return;
      if (run.mode === 'level') run.pause();
      setPhase('mic');
    },
  };
  const preparing = phase === 'run' && run.mode === 'exam' && speaking && state.prepStartedAtMs !== undefined && state.startedAtMs === undefined;
  const key: Key = task?.id ?? run.paper.id;
  return (
    <CheckFrame title={title} back={askLeave} detail={phase === 'run' && state.startedAtMs !== undefined ?
      <TimerLabel label={copy.time} ms={remainingMs(run)} /> : null}>
      {storageError ? <p role="alert">{copy.storageError}</p> : null}
      {phase === 'sound' ? <SoundGate services={media} unlock={unlock} clip={soundClip} speaking={speaking} ready={() => {
        setAudioReady(unlockAudio(media.clipPlayer));
        setPhase(speaking ? 'mic' : 'run');
      }} /> : null}
      {phase === 'mic' ? <MicGate services={media} locale={ctx.language.recognitionLocale} ready={() => {
        setAudioReady(unlockAudio(media.clipPlayer));
        setPhase('run');
      }} /> : null}
      {phase === 'jump' ? (
        <section className="check-card">
          <h2>{copy.taskFinished(taskIndex)}</h2>
          <Primary label={copy.startTask(taskIndex + 1)} onPress={() => { setPhase('run'); }} />
        </section>
      ) : null}
      {phase === 'run' && task !== undefined && (state.startedAtMs !== undefined || preparing) ? (
        <>
          <p className="check-muted">{copy.task(taskIndex + 1, run.paper.tasks.length)}</p>
          {preparing ? <ExamPreparation ctx={ctx} /> : speaking ? (
            run.mode === 'exam' ? <ExamSpeaking key={key} task={task} ctx={ctx} /> : <PlacementSpeaking key={key} task={task} ctx={ctx} />
          ) : writing ? <WritingRunner key={key} task={task} ctx={ctx} /> : <ObjectiveRunner key={key} task={task} ctx={ctx} />}
        </>
      ) : null}
      {confirmation === undefined ? null : <Confirm request={confirmation} close={() => { setConfirmation(undefined); }} />}
    </CheckFrame>
  );
}
