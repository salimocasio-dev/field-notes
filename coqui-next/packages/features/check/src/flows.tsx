import type { AppNavigator } from '@coqui/contracts';
import type { CheckSkill, StageExamResult } from '@coqui/progress';
import { useLayoutEffect, useState } from 'react';
import { CheckFrame, Outline, Primary, type PictureResolver } from './components.tsx';
import { examPassed } from './exam-scoring.ts';
import { currentPaper, examPaper, freshExam, type ExamSession } from './exam-session.ts';
import { unlockAudio } from './media.ts';
import { paperFor, skills, type LevelCheckTest, type StageExamTest } from './models.ts';
import { PaperRunner, type PaperEnd } from './paper-runner.tsx';
import { ExamRun, LevelRun, recoverExam, type RunServices } from './run.ts';
import { placementStage } from './store.ts';
import type { MediaServices } from './use-media.ts';
import { copy, levelName, skillNames } from './wording.ts';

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

function StorageStatus({ failed }: { readonly failed: boolean }) {
  return failed ? <p role="alert">{copy.storageError}</p> : null;
}

export function LevelFlow({ test, services, audio, navigator, picture, soundClip, storageError }: FlowProps & { readonly test: LevelCheckTest }) {
  const [view, setView] = useState<PlacementView>({ screen: 'start' });
  const startScreen = () => { setView({ screen: 'start' }); };
  const resultsScreen = () => { setView({ screen: 'results' }); };
  const { store } = services;
  const results = store.results();
  const stage = placementStage(results);
  function open(skill: CheckSkill) {
    setView({ screen: 'paper', run: new LevelRun(test, paperFor(test, skill), services), unlock: openAudio(skill, audio) });
  }
  if (view.screen === 'paper') {
    return <PaperRunner run={view.run} media={audio} picture={picture} soundClip={soundClip} unlock={view.unlock} storageError={storageError}
      exit={startScreen} finish={(end) => { setView({ screen: 'end', skill: view.run.paper.skill, end }); }} />;
  }
  if (view.screen === 'end') {
    const { end, skill } = view;
    const next = skills.find((entry) => !results.has(entry));
    return (
      <CheckFrame title={copy.paperComplete(skillNames[skill])} back={startScreen}>
        <StorageStatus failed={storageError} />
        {end.timedOut ? <p>{copy.timedOut}</p> : end.stoppedEarly ? <p>{copy.stoppedEarly}</p> : null}
        {end.outcome === undefined ? null : (
          <div className="check-card">
            <p>{levelName(end.outcome.kept.level)} · {end.outcome.kept.points}/250</p>
            {end.outcome.kept !== end.outcome.attempt ? <p>{copy.kept}</p> : null}
          </div>
        )}
        <Primary label={next === undefined ? copy.seeLevel : copy.startPaper(skillNames[next])}
          onPress={next === undefined ? resultsScreen : () => { open(next); }} />
        <Outline label={copy.back} onPress={startScreen} />
      </CheckFrame>
    );
  }
  if (view.screen === 'results') {
    return (
      <CheckFrame title={copy.seeResults} back={startScreen}>
        <StorageStatus failed={storageError} />
        <div className="check-grid">
          {skills.map((skill) => {
            const result = results.get(skill);
            return (
              <section className="check-card" key={skill}>
                <h2>{skillNames[skill]}</h2>
                <p>{result === undefined ? copy.notStarted : copy.skillResult(levelName(result.level), result.points)}</p>
                {result === undefined ? null : <meter min={0} max={250} value={result.points} aria-label={skillNames[skill]} />}
                <Outline label={result === undefined ? copy.start : copy.retake} onPress={() => { open(skill); }} />
              </section>
            );
          })}
        </div>
        {stage === null ? null : <h2>{copy.stage(levelName(stage))}</h2>}
        <Primary label={copy.startLearning} onPress={() => { navigator.go({ type: 'tabRoute', tab: 'map' }); }} />
      </CheckFrame>
    );
  }
  return (
    <CheckFrame title={copy.level} back={() => { navigator.back(); }}>
      <StorageStatus failed={storageError} />
      <p>{copy.levelIntro(services.language.englishName)}</p>
      <div className="check-grid">
        {skills.map((skill) => {
          const paper = paperFor(test, skill);
          const result = results.get(skill);
          const saved = store.inProgress(skill);
          const resumed = saved?.testId === test.id && saved.taskIndex < paper.tasks.length;
          return (
            <section className="check-card" key={skill}>
              <h2>{skillNames[skill]}</h2>
              <p className="check-muted">{copy.paperMeta(paper.tasks.length, Math.ceil(paper.timeLimitSeconds / 60))}</p>
              {result === undefined ? null : <p>{levelName(result.level)} · {result.points}/250</p>}
              {resumed ? <p>{copy.task(saved.taskIndex + 1, paper.tasks.length)}</p> : null}
              <Outline label={resumed ? copy.resumePaper(skillNames[skill]) : result === undefined ?
                copy.startPaper(skillNames[skill]) : copy.retakeSkill(skillNames[skill])}
                onPress={() => { open(skill); }} />
            </section>
          );
        })}
      </div>
      {results.size > 0 ? <Primary label={copy.seeLevel} onPress={resultsScreen} /> : null}
    </CheckFrame>
  );
}

type ExamView =
  | { readonly screen: 'start' | 'result' }
  | { readonly screen: 'paper'; readonly run: ExamRun; readonly unlock: Promise<boolean> | undefined }
  | { readonly screen: 'end'; readonly skill: CheckSkill; readonly timedOut: boolean };

function ExamResult({ result, back, navigator, retake }: {
  readonly result: StageExamResult; readonly back: () => void; readonly navigator: AppNavigator; readonly retake: string | null;
}) {
  const passed = examPassed(result);
  return (
    <CheckFrame title={passed ? copy.pass : copy.fail} back={back}>
      <p>{copy.passingRule}</p>
      <div className="check-grid">
        {([
          [copy.readingWriting, result.reading, result.writing],
          [copy.listeningSpeaking, result.listening, result.speaking],
        ] as const).map(([group, first, second]) => (
          <section className="check-card" key={group}>
            <h2>{group}</h2>
            <p>{first.points + second.points}/50</p>
            <dl>
              <dt>{skillNames[first.skill]}</dt><dd>{first.points}/25</dd>
              <dt>{skillNames[second.skill]}</dt><dd>{second.points}/25</dd>
            </dl>
          </section>
        ))}
      </div>
      {passed ? <p>{copy.openedA2}</p> : retake === null ? null : <p>{retake}</p>}
      {passed ? <Primary label={copy.startLearning} onPress={() => { navigator.go({ type: 'tabRoute', tab: 'map' }); }} /> :
        <Primary label={copy.back} onPress={back} />}
    </CheckFrame>
  );
}

export function StageFlow({ test, services, audio, navigator, picture, soundClip, storageError }: FlowProps & { readonly test: StageExamTest }) {
  const [session, setSession] = useState<ExamSession | null>(null);
  const [view, setView] = useState<ExamView>({ screen: 'start' });
  const [outcome, setOutcome] = useState<StageExamResult>();
  const { store } = services;
  useLayoutEffect(() => { setSession(recoverExam(test, services)); }, [test, store]);
  const startScreen = () => {
    if (session !== null && currentPaper(session) === undefined) setSession(freshExam(test, services.clock.nowMs()));
    setView({ screen: 'start' });
  };
  const resultScreen = () => { setView({ screen: 'result' }); };
  const latest = store.latestExam(test.stage);
  const next = session === null ? undefined : currentPaper(session);
  const retakeAt = store.retakeAt(test.stage);
  const days = retakeAt === null ? 0 : Math.max(0, Math.ceil((retakeAt - services.clock.nowMs()) / 86400000));
  const retake = days === 0 ? null : copy.retakeAfter(days);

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
        setView({ screen: 'end', skill: run.paper.skill, timedOut });
      }} />;
  }
  const result = latest !== null && examPassed(latest) ? latest : outcome ?? latest;
  if (view.screen === 'result' && result !== null) return <ExamResult result={result} back={startScreen} navigator={navigator} retake={retake} />;
  if (view.screen === 'end') {
    return (
      <CheckFrame title={copy.paperComplete(skillNames[view.skill])} back={startScreen}>
        <StorageStatus failed={storageError} />
        {view.timedOut ? <p>{copy.timedOut}</p> : null}
        <Primary label={next === undefined ? copy.seeResults : copy.startPaper(skillNames[next])}
          onPress={next === undefined ? resultScreen : open} />
        {next === undefined ? null : <Outline label={copy.leave} onPress={startScreen} />}
      </CheckFrame>
    );
  }
  const openSkill = next === undefined ? null : skillNames[next];
  const previous = session === null || next === undefined ? null : examPaper(session, next);
  const resumed = previous?.startedAtMs !== undefined || previous?.prepStartedAtMs !== undefined;
  return (
    <CheckFrame title={copy.exam} back={() => { navigator.back(); }}>
      <StorageStatus failed={storageError} />
      <p>{copy.examIntro}</p>
      <p className="check-muted">{copy.passingRule}</p>
      <div className="check-grid">
        {skills.map((skill) => {
          const paper = paperFor(test, skill);
          return (
            <section key={skill} className="check-card">
              <h2>{skillNames[skill]}</h2>
              <p>{copy.paperMeta(paper.tasks.length, Math.ceil(paper.timeLimitSeconds / 60))}</p>
            </section>
          );
        })}
      </div>
      {retake === null ? null : <p>{retake}</p>}
      {openSkill === null || days > 0 || (latest !== null && examPassed(latest)) ? null : (
        <Primary label={resumed ? copy.resumePaper(openSkill) : copy.startPaper(openSkill)} onPress={open} />
      )}
      {latest === null ? null : <Outline label={copy.seeResults} onPress={resultScreen} />}
    </CheckFrame>
  );
}
