import type { AppNavigator } from '@coqui/contracts';
import type { CheckSkill, StageExamResult } from '@coqui/progress';
import { useEffect, useLayoutEffect, useState } from 'react';
import { CheckPage, RunnerScaffold, SkillEndView } from './chrome.tsx';
import { type PictureResolver } from './components.tsx';
import { ExamEntrance, ExamPaperEnd, ExamResultScreen } from './exam-screens.tsx';
import { examPassed } from './exam-scoring.ts';
import { currentPaper, examPaper, freshExam, type ExamSession } from './exam-session.ts';
import { assessmentTiming, unlockAudio } from './media.ts';
import { paperFor, scoredItems, string, type LevelCheckTest, type StageExamTest } from './models.ts';
import { countTaskAnswered, paperQuestionCount } from './objective.ts';
import { PaperRunner, type PaperEnd } from './paper-runner.tsx';
import { ResultScreen } from './result-screen.tsx';
import { ExamRun, LevelRun, recoverExam, type RunServices } from './run.ts';
import { StartScreen } from './start-screen.tsx';
import type { SkillOutcome } from './store.ts';
import type { MediaServices } from './use-media.ts';
import { copy, examCopy, skillNames, timeText } from './wording.ts';

interface FlowProps {
  readonly services: RunServices;
  readonly audio: MediaServices;
  readonly navigator: AppNavigator;
  readonly picture: PictureResolver;
  readonly soundClip: string | undefined;
  readonly storageError: boolean;
}
type PlacementView =
  | { readonly screen: 'start' | 'results' }
  | { readonly screen: 'paper'; readonly run: LevelRun; readonly unlock: Promise<boolean> | undefined }
  | { readonly screen: 'end'; readonly skill: CheckSkill; readonly end: PaperEnd };

function openAudio(skill: CheckSkill, audio: MediaServices) {
  return skill === 'listening' || skill === 'speaking' ? unlockAudio(audio.clipPlayer) : undefined;
}

export function LevelFlow({ test, services, audio, navigator, picture, soundClip, storageError }: FlowProps & { readonly test: LevelCheckTest }) {
  const [view, setView] = useState<PlacementView>({ screen: 'start' });
  // The skills taken in this visit, and whether the start page is in "take a skill again" mode.
  const [outcomes, setOutcomes] = useState<ReadonlyMap<CheckSkill, SkillOutcome>>(new Map());
  const [retakeMode, setRetakeMode] = useState(false);
  const startScreen = () => { setView({ screen: 'start' }); };
  const resultsScreen = () => { setView({ screen: 'results' }); };
  const { store } = services;
  const results = store.results();
  function open(skill: CheckSkill) {
    setView({ screen: 'paper', run: new LevelRun(test, paperFor(test, skill), services), unlock: openAudio(skill, audio) });
  }
  if (view.screen === 'paper') {
    return <PaperRunner run={view.run} media={audio} picture={picture} soundClip={soundClip} unlock={view.unlock} storageError={storageError}
      exit={startScreen} finish={(end) => {
        const { outcome } = end;
        if (outcome !== undefined) setOutcomes((known) => new Map(known).set(view.run.paper.skill, outcome));
        setView({ screen: 'end', skill: view.run.paper.skill, end });
      }} />;
  }
  if (view.screen === 'end') {
    const { skill, end } = view;
    const lower = skillNames[skill].toLowerCase();
    const allDone = results.size === 4;
    const next = (['reading', 'listening', 'writing', 'speaking'] as const).find((entry) => !results.has(entry));
    const early = end.stoppedEarly;
    const extra = skill === 'writing' ? (allDone ? copy.writingSavedAllDoneBody : copy.writingSavedWaitBody)
      : skill === 'speaking' ? (allDone ? copy.speakingSavedAllDoneBody : copy.speakingSavedWaitBody)
      : allDone ? copy.answersInAllDoneBody : copy.answersInWaitBody;
    return (
      <RunnerScaffold skillUpper={skillNames[skill].toUpperCase()} subtitle={copy.taskOf(end.taskNumber, end.totalTasks)}
        clock={timeText(end.remainingMs)} total={end.totalTasks} current={end.taskNumber} onClose={startScreen}>
        {storageError ? <p role="alert" className="noche-type-body-small check-error">{copy.storageError}</p> : null}
        <SkillEndView title={end.timedOut ? examCopy.timeIsUpShort : early ? copy.enoughSkillTitle(lower) : copy.allSkillTitle(lower)}
          body={end.timedOut ? copy.timedOut : early ? copy.stoppedEarlyBody : copy.finishedAllBody} extra={extra}
          primaryLabel={allDone || next === undefined ? copy.seeYourLevel : copy.nextSkill(skillNames[next].toLowerCase())}
          onPrimary={allDone || next === undefined ? resultsScreen : () => { open(next); }} onLeave={startScreen} />
      </RunnerScaffold>
    );
  }
  if (view.screen === 'results') {
    const presumed = [...outcomes.values()].some((outcome) => outcome.placed > 0);
    return <ResultScreen store={store} outcomes={outcomes} presumed={presumed} storageError={storageError}
      onBack={() => { setRetakeMode(false); startScreen(); }}
      onRetake={() => { setRetakeMode(true); startScreen(); }}
      onStartLearning={() => { navigator.go({ type: 'tabRoute', tab: 'map' }); }} />;
  }
  return <StartScreen test={test} languageName={services.language.englishName} store={store} retakeMode={retakeMode}
    storageError={storageError} onBack={() => { navigator.back(); }} onStartSkill={open} onOpenResults={resultsScreen} />;
}

type ExamView =
  | { readonly screen: 'start' | 'result' }
  | { readonly screen: 'paper'; readonly run: ExamRun; readonly unlock: Promise<boolean> | undefined }
  | { readonly screen: 'end'; readonly skill: CheckSkill; readonly timedOut: boolean; readonly answered: number; readonly total: number; readonly minutes: number };

function paperCounts(run: ExamRun): { readonly answered: number; readonly total: number } {
  const { paper } = run;
  const answers = run.state.answers;
  if (paper.skill === 'reading' || paper.skill === 'listening') {
    return { answered: paper.tasks.reduce((sum, task) => sum + countTaskAnswered(task, answers), 0), total: paperQuestionCount(paper) };
  }
  const items = paper.tasks.flatMap((task) => scoredItems(task));
  return { answered: items.filter((item) => string(answers[item.id]).trim() !== '').length, total: items.length };
}

export function StageFlow({ test, services, audio, navigator, picture, soundClip, storageError }: FlowProps & { readonly test: StageExamTest }) {
  const [session, setSession] = useState<ExamSession | null>(null);
  const [view, setView] = useState<ExamView>({ screen: 'start' });
  const [outcome, setOutcome] = useState<StageExamResult>();
  const { store } = services;
  useLayoutEffect(() => { setSession(recoverExam(test, services)); }, [test, store]);
  // While the entrance is on screen, the minutes left of a running paper are re-derived from the live clock on a
  // ticker and when the page comes back to the foreground.
  const [, refresh] = useState(0);
  const onEntrance = view.screen === 'start';
  useEffect(() => {
    if (!onEntrance) return undefined;
    const bump = () => { refresh((n) => n + 1); };
    const timer = setInterval(bump, assessmentTiming.tick);
    const visible = () => { if (globalThis.document.visibilityState === 'visible') bump(); };
    globalThis.document.addEventListener('visibilitychange', visible);
    return () => { clearInterval(timer); globalThis.document.removeEventListener('visibilitychange', visible); };
  }, [onEntrance]);
  const startScreen = () => {
    if (session !== null && currentPaper(session) === undefined) setSession(freshExam(test, services.clock.nowMs()));
    setView({ screen: 'start' });
  };
  const resultScreen = () => { setView({ screen: 'result' }); };
  const latest = store.latestExam(test.stage);
  const next = session === null ? undefined : currentPaper(session);
  const retakeAt = store.retakeAt(test.stage);
  const days = retakeAt === null ? 0 : Math.max(0, Math.ceil((retakeAt - services.clock.nowMs()) / 86400000));

  function open() {
    if (session === null || next === undefined || days > 0 || (latest !== null && examPassed(latest))) return;
    setView({ screen: 'paper', run: new ExamRun(test, paperFor(test, next), services, session), unlock: openAudio(next, audio) });
  }
  if (view.screen === 'paper') {
    const { run } = view;
    return <PaperRunner run={run} media={audio} picture={picture} soundClip={soundClip} unlock={view.unlock} storageError={storageError}
      exit={() => { setSession(run.session); startScreen(); }}
      finish={({ timedOut }) => {
        setSession(run.session);
        if (run.result !== undefined) setOutcome(run.result);
        const { answered, total } = paperCounts(run);
        setView({ screen: 'end', skill: run.paper.skill, timedOut, answered, total, minutes: Math.round(run.paper.timeLimitSeconds / 60) });
      }} />;
  }
  const result = latest !== null && examPassed(latest) ? latest : outcome ?? latest;
  if (view.screen === 'result' && result !== null) {
    return <ExamResultScreen result={result} navigator={navigator} onBackToExam={startScreen}
      retakeAtMs={retakeAt} nowMs={services.clock.nowMs()} />;
  }
  if (view.screen === 'end') {
    return (
      <CheckPage>
        {storageError ? <p role="alert" className="noche-type-body-small check-error">{copy.storageError}</p> : null}
        <ExamPaperEnd skill={view.skill} timedOut={view.timedOut} minutes={view.minutes} answered={view.answered} total={view.total}
          next={next} onNext={next === undefined ? resultScreen : open} onLeave={startScreen} />
      </CheckPage>
    );
  }
  const previous = session === null || next === undefined ? null : examPaper(session, next);
  const resumed = previous?.startedAtMs !== undefined || previous?.prepStartedAtMs !== undefined;
  return <ExamEntrance test={test} session={session} latest={latest} days={days} resumed={resumed} next={next}
    storageError={storageError} nowMs={services.clock.nowMs()} onBack={() => { navigator.back(); }} onStart={open} onSeeResult={resultScreen} />;
}
