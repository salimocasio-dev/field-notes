import { SpeechFinalizer } from './speech-finalizer.ts';
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { Key } from 'react';
import { NocheIcon } from '@coqui/ui';
import { PinnedLinkFooter, RunnerScaffold, ScrollFooterLayout } from './chrome.tsx';
import { Card, ConfirmSheet, CourseText, tx, type Confirmation, type PictureResolver } from './components.tsx';
import { ExamPreparation, ExamSpeaking, PlacementSpeaking } from './speaking-runner.tsx';
import { ObjectiveRunner } from './objective-runner.tsx';
import { WritingRunner } from './writing-runner.tsx';
import { MicGate, SoundGate } from './gates.tsx';
import { prepElapsed } from './exam-session.ts';
import { assessmentTiming, unlockAudio } from './media.ts';
import { scoreTask } from './objective.ts';
import { scoreSpeakingTask } from './open-scoring.ts';
import type { PaperContext } from './paper-context.ts';
import { remainingMs, type AssessmentRun } from './run.ts';
import type { SkillOutcome } from './store.ts';
import type { MediaServices } from './use-media.ts';
import { copy, examCopy, skillNames, timeText } from './wording.ts';

export interface PaperEnd {
  readonly timedOut: boolean;
  readonly stoppedEarly: boolean;
  readonly outcome?: SkillOutcome;
  /** Where the paper stopped, and the time it had left, for the chrome of the end page. */
  readonly taskNumber: number;
  readonly totalTasks: number;
  readonly remainingMs: number;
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
  const pendingTaskTabFocus = useRef(false);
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
    const where = {
      taskNumber: Math.min(run.state.taskIndex, run.paper.tasks.length - 1) + 1, totalTasks: run.paper.tasks.length,
      remainingMs: remainingMs(run),
    };
    if (run.mode === 'level') {
      const outcome = run.finish(timedOut);
      finish({ timedOut, stoppedEarly, outcome, ...where });
    } else {
      run.finish(timedOut);
      finish({ timedOut, stoppedEarly, ...where });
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
  const name = skillNames[run.paper.skill];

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
    const lower = skillNames[run.paper.skill].toLowerCase();
    setConfirmation(run.mode === 'exam'
      ? { title: examCopy.leaveTitle, body: examCopy.leaveBody, label: examCopy.leave, confirm: leave, keep: copy.keepGoing, keepFirst: true }
      : { title: copy.leaveSkillTitle(lower), body: copy.leaveSkillBody, label: copy.leaveForNow, confirm: leave,
        keep: copy.keepGoing, keepFirst: true });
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
    leave: askLeave,
    micFailed: () => {
      if (!live()) return;
      if (run.mode === 'level') run.pause();
      setPhase('mic');
    },
  };
  const preparing = phase === 'run' && run.mode === 'exam' && speaking && state.prepStartedAtMs !== undefined && state.startedAtMs === undefined;
  const key: Key = task?.id ?? run.paper.id;
  const skillUpper = run.mode === 'exam' ? examCopy.skillUpper(run.test.stage, name) : name.toUpperCase();
  const subtitle = phase === 'sound' ? (speaking ? copy.speakingTestSubtitle : copy.soundTest)
    : phase === 'mic' ? copy.speakingTestSubtitle
    : preparing ? examCopy.prepareTitle(run.paper.tasks.filter(({ prepSeconds }) => (prepSeconds ?? 0) > 0).map(({ number }) => number))
    : copy.taskOf(taskIndex + 1, run.paper.tasks.length);
  // One visible timer: the prep allowance while preparing, else what is left of the paper (the saved remainder after a resume).
  const clock = timeText(preparing ? Math.max(0, run.paper.prepSeconds * 1000 - prepElapsed(run.paper, state, run.services.clock.nowMs())) : remainingMs(run));
  return (
    <RunnerScaffold skillUpper={skillUpper} subtitle={subtitle} clock={clock} total={run.paper.tasks.length}
      current={phase === 'sound' || phase === 'mic' ? 0 : taskIndex + 1} onClose={askLeave} focusKey={phase}>
      {storageError ? <p role="alert" className={tx('bodySmall', 'check-error')}>{copy.storageError}</p> : null}
      {phase === 'sound' ? <SoundGate services={media} unlock={unlock} clip={soundClip} speaking={speaking} leave={leave} ready={() => {
        setAudioReady(unlockAudio(media.clipPlayer));
        setPhase(speaking ? 'mic' : 'run');
      }} /> : null}
      {phase === 'mic' ? <MicGate services={media} exam={run.mode === 'exam'} locale={ctx.language.recognitionLocale} leave={leave} ready={() => {
        setAudioReady(unlockAudio(media.clipPlayer));
        setPhase('run');
      }} /> : null}
      {phase === 'jump' ? (
        <ScrollFooterLayout padding={[28, 16, 16]} start
          footer={<PinnedLinkFooter primaryLabel={copy.startTask(taskIndex + 1)} onPrimary={() => { setPhase('run'); }}
            quietLabel={copy.leaveForNow} onQuiet={askLeave} />}>
          <div className="check-jump-head">
            <span className="check-jump-head__disc"><NocheIcon icon="check" size={20} /></span>
            <p className={tx('rowTitle', 'check-jump-head__text')}>{copy.taskFinished(taskIndex)}</p>
          </div>
          <Card className="check-jump-card">
            <p className={tx('label', 'check-label-text')}>{copy.nextEyebrow.toUpperCase()}</p>
            <h2 className={tx('placeTitle')}>{copy.taskOf(taskIndex + 1, run.paper.tasks.length)}</h2>
            {task === undefined ? null : <CourseText as="p" course={ctx.language} type="lessonPrompt">{task.instructions}</CourseText>}
            {task === undefined || task.title === '' ? null : (
              <CourseText as="p" course={ctx.language} type="bodySmall" className="check-label-text">
                {`${task.title}. ${copy.cantComeBackToTask(taskIndex)}`}
              </CourseText>
            )}
          </Card>
        </ScrollFooterLayout>
      ) : null}
      {phase === 'run' && task !== undefined && (state.startedAtMs !== undefined || preparing) ? (
        preparing ? <ExamPreparation ctx={ctx} /> : speaking ? (
          run.mode === 'exam' ? <ExamSpeaking key={key} task={task} ctx={ctx} /> : <PlacementSpeaking key={key} task={task} ctx={ctx} />
        ) : writing ? <WritingRunner key={key} task={task} ctx={ctx} pendingTaskTabFocus={pendingTaskTabFocus} />
          : <ObjectiveRunner key={key} task={task} ctx={ctx} />
      ) : null}
      <ConfirmSheet request={confirmation} close={() => { setConfirmation(undefined); }} />
    </RunnerScaffold>
  );
}
