import type { AppNavigator } from '@coqui/contracts';
import type { CheckSkill, StageExamResult } from '@coqui/progress';
import { useState } from 'react';
import { CheckHeader, CheckPage, PinnedFooter, PinnedLinkFooter, PinnedPrimaryFooter, QuietLink, ScrollFooterLayout } from './chrome.tsx';
import { Card, Chevron, FocusHeading, Icon, Outline, Primary, SectionLabel, tx } from './components.tsx';
import { examPassLine, examPassed } from './exam-scoring.ts';
import { examPaper, tickExamPaper, type ExamSession } from './exam-session.ts';
import { skillIcon } from './icons.ts';
import { skills, type CheckPaper, type StageExamTest } from './models.ts';
import { paperQuestionCount } from './objective.ts';
import { copy, examCopy, nextStageCode, skillNames } from './wording.ts';

const paperOrder: readonly CheckSkill[] = ['reading', 'listening', 'writing', 'speaking'];

function code(stage: string): string {
  return stage.toUpperCase();
}

/** A rounded label of the stage: filled with the accent when it is the one that opens. */
export function ExamChip({ text, open = false }: { readonly text: string; readonly open?: boolean }) {
  return <span className={tx('bodySmall', 'check-chip')} data-open={open}>{text}</span>;
}

function paperState(paper: CheckPaper, session: ExamSession | null, nowMs: number): string | undefined {
  if (session === null) return undefined;
  // The live clock over the saved anchor and high-water mark: the same figure the paper shows when it opens.
  const state = tickExamPaper(paper, examPaper(session, paper.skill), nowMs);
  if (state.finishedAtMs !== undefined) return state.timedOut === true ? examCopy.timeIsUpShort : examCopy.finished;
  if (state.startedAtMs !== undefined) {
    return examCopy.minutesLeft(Math.max(0, Math.ceil((paper.timeLimitSeconds * 1000 - state.elapsedMs) / 60000)));
  }
  return undefined;
}

function PaperRow({ paper, session, nowMs }: { readonly paper: CheckPaper; readonly session: ExamSession | null; readonly nowMs: number }) {
  const state = paperState(paper, session, nowMs);
  const minutes = Math.max(1, Math.round(paper.timeLimitSeconds / 60));
  const prep = Math.round(paper.prepSeconds / 60);
  return (
    <div className="check-paper-row" data-skill={paper.skill}>
      <span className="check-disc"><Icon icon={skillIcon(paper.skill)} size={22} /></span>
      <span className="check-paper-row__text">
        <span className={tx('rowTitle')}>{skillNames[paper.skill]}</span>
        <span className={tx('bodySmall', 'check-label-text')}>
          {paper.skill === 'speaking' || paper.skill === 'writing'
            ? examCopy.tasksOnly(paper.tasks.length) : examCopy.tasksAndQuestions(paper.tasks.length, paperQuestionCount(paper))}
        </span>
      </span>
      <span className="check-paper-row__time">
        <span className={tx('bodySmall', state === undefined ? 'check-label-text' : 'check-next-text')}>
          {state ?? examCopy.minutes(minutes)}
        </span>
        {state === undefined && prep > 0 ? <span className={tx('bodySmall', 'check-label-text')}>{examCopy.plusToPrepare(prep)}</span> : null}
      </span>
    </div>
  );
}

export function ExamEntrance({ test, session, latest, days, resumed, next, storageError, nowMs, onBack, onStart, onSeeResult }: {
  readonly test: StageExamTest; readonly session: ExamSession | null; readonly latest: StageExamResult | null;
  readonly days: number; readonly resumed: boolean; readonly next: CheckSkill | undefined; readonly storageError: boolean; readonly nowMs: number;
  readonly onBack: () => void; readonly onStart: () => void; readonly onSeeResult: () => void;
}) {
  const stage = test.stage;
  const label = code(stage);
  const after = nextStageCode(stage);
  const passed = latest !== null && examPassed(latest);
  const life = examCopy.lifeLine(stage);
  const nextLife = examCopy.lifeLine(stage, true);
  const groups: readonly (readonly [CheckSkill, CheckSkill])[] = [['reading', 'writing'], ['listening', 'speaking']];
  const papers = skills.map((skill) => test.papers.find((paper) => paper.skill === skill)).flatMap((paper) => paper ?? []);
  const line = latest?.groupPassThreshold ?? examPassLine;
  const groupMax = (pair: readonly CheckSkill[]) => pair.reduce((sum, skill) => sum + (papers.find((paper) => paper.skill === skill)?.maxPoints ?? 0), 0);
  const primaryLabel = days > 0 || passed ? examCopy.notOpenYet
    : next === undefined ? examCopy.notOpenYet
    : (resumed ? examCopy.continuePaper : examCopy.startPaper)(skillNames[next]);
  const open = !(days > 0 || passed || next === undefined);
  return (
    <CheckPage>
      <CheckHeader title={examCopy.title(label)} back={onBack} />
      <ScrollFooterLayout padding={[8, 16, 16]}
        footer={(
          <PinnedFooter>
            <Primary label={primaryLabel} onPress={open ? onStart : undefined} />
            {latest === null ? null : <div className="check-footer__link"><QuietLink label={examCopy.seeLastResult} onPress={onSeeResult} /></div>}
            <p className={tx('bodySmall', 'check-label-text check-order')}>{examCopy.orderLine(papers.map((paper) => skillNames[paper.skill]))}</p>
          </PinnedFooter>
        )}>
        {storageError ? <p role="alert" className={tx('bodySmall', 'check-error')}>{copy.storageError}</p> : null}
        <Card className="check-exam-hero">
          <div className="check-hero-row">
            <ExamChip text={examCopy.nowChip(label)} />
            {after === null ? null : <span className="check-next-text check-hero-row__arrow"><Chevron size={18} /></span>}
            {after === null ? null : <ExamChip text={examCopy.opensChip(after)} open />}
          </div>
          {life === null ? null : (
            <div className="check-hero-row">
              <span className={tx('body', 'check-label-text')}>{life}</span>
              {nextLife === null ? null : <span className={tx('primarySmall', 'check-hero-row__end')}>{nextLife}</span>}
            </div>
          )}
        </Card>
        <h2 className={tx('cardTitle')}>{examCopy.headline(stage)}</h2>
        <SectionLabel>{examCopy.papersLabel(papers.length, papers[0]?.maxPoints ?? 25)}</SectionLabel>
        {groups.map((pair, index) => (
          <Card key={pair.join('-')} className="check-exam-group" >
            <p className={tx('bodySmall', 'check-group-title')} data-group={index + 1}>{examCopy.groupTitle(index + 1, groupMax(pair))}</p>
            {pair.map((skill) => {
              const paper = papers.find((entry) => entry.skill === skill);
              return paper === undefined ? null : <PaperRow key={skill} paper={paper} session={session} nowMs={nowMs} />;
            })}
          </Card>
        ))}
        <p className={tx('bodyLarge')}>{examCopy.passRule(line, groupMax(groups[0] ?? []))}</p>
        <p className={tx('bodyLarge', 'check-label-text')}>{examCopy.restLine}</p>
        {days > 0 && !passed ? <p className={tx('bodyLarge')} role="status">{examCopy.retakeIn(days)}</p> : null}
      </ScrollFooterLayout>
    </CheckPage>
  );
}

/** What shows when a paper ends. It says nothing about right or wrong. */
export function ExamPaperEnd({ skill, timedOut, minutes, answered, total, next, onNext, onLeave }: {
  readonly skill: CheckSkill; readonly timedOut: boolean; readonly minutes: number; readonly answered: number;
  readonly total: number; readonly next: CheckSkill | undefined; readonly onNext: () => void; readonly onLeave: () => void;
}) {
  const name = skillNames[skill];
  return (
    <ScrollFooterLayout padding={[56, 16, 16]} start
      footer={next === undefined
        ? <PinnedPrimaryFooter label={copy.seeYourResults} onPress={onNext} />
        : <PinnedLinkFooter primaryLabel={examCopy.nextPaper(skillNames[next])} onPrimary={onNext}
          quietLabel={examCopy.restAndGoOn} onQuiet={onLeave} />}>
      <FocusHeading className={tx('placeTitle')}>{timedOut ? examCopy.timeIsUp : examCopy.paperFinished(name)}</FocusHeading>
      <p className={tx('lessonPrompt', 'check-gap-14')}>
        {timedOut ? examCopy.timeIsUpBody(minutes, name) : examCopy.answeredQuestions(answered, total)}
      </p>
      <p className={tx('bodyLarge', 'check-label-text check-gap-12')}>{examCopy.nothingShowsYet}</p>
    </ScrollFooterLayout>
  );
}

function sumPoints(result: StageExamResult, pair: readonly [CheckSkill, CheckSkill]) {
  const [a, b] = pair;
  return { points: result[a].points + result[b].points, max: result[a].maxPoints + result[b].maxPoints, a: result[a], b: result[b] };
}

function GroupCard({ result, pair, number }: {
  readonly result: StageExamResult; readonly pair: readonly [CheckSkill, CheckSkill]; readonly number: number;
}) {
  const group = sumPoints(result, pair);
  const line = result.groupPassThreshold;
  const passed = group.points >= line;
  const over = group.points - line;
  return (
    <Card className="check-group-card" highlight={false}>
      <div className="check-group-card__head">
        <p className={tx('rowTitle')}>{examCopy.groupLabel(number, examCopy.groupSkills(skillNames[pair[0]], skillNames[pair[1]]))}</p>
        <p className={tx('label', passed ? 'check-next-text' : 'check-label-text')}>
          {passed ? (over === 0 ? examCopy.passedOnTheLine : examCopy.passedOver(String(over))) : examCopy.pointsUnder(line - group.points)}
        </p>
      </div>
      <p className={tx('pageTitle')}>{examCopy.sumOf(String(group.points), group.max)}</p>
      <p className={tx('bodySmall', 'check-label-text')}>{examCopy.theLineIs(line)}</p>
      {[group.a, group.b].map((paper) => (
        <div key={paper.skill} className="check-group-card__row">
          <span className={tx('body')}>{skillNames[paper.skill]}</span>
          <span className={tx('body', 'check-label-text')}>{`${String(paper.points)} ${examCopy.ofMax(paper.maxPoints)}`}</span>
        </div>
      ))}
    </Card>
  );
}

export function ExamResultScreen({ result, navigator, onBackToExam, retakeAtMs, nowMs }: {
  readonly result: StageExamResult; readonly navigator: AppNavigator; readonly onBackToExam: () => void;
  readonly retakeAtMs: number | null; readonly nowMs: number;
}) {
  const [points, setPoints] = useState(false);
  const passed = examPassed(result);
  const stage = code(result.stage);
  const after = nextStageCode(result.stage);
  const groups: readonly (readonly [CheckSkill, CheckSkill])[] = [['reading', 'writing'], ['listening', 'speaking']];
  const startNext = () => { navigator.go({ type: 'tabRoute', tab: 'town' }); };

  if (!passed) {
    const short = groups.flatMap((pair, index) => sumPoints(result, [pair[0], pair[1]]).points < result.groupPassThreshold ? [{ pair, index }] : []);
    const practise = short.flatMap(({ pair }) => pair.map((skill) => result[skill]))
      .filter((paper) => paper.points < result.groupPassThreshold / 2).sort((x, y) => x.points - y.points || paperOrder.indexOf(x.skill) - paperOrder.indexOf(y.skill));
    const route = (skill: CheckSkill) => skill === 'reading' || skill === 'listening' ? { type: 'tabRoute', tab: 'library' } as const
      : skill === 'speaking' ? { type: 'tabRoute', tab: 'speak' } as const : { type: 'reviewRoute', practice: false } as const;
    const passedGroup = groups.map((pair, index) => ({ pair, index })).find(({ pair }) => !short.some((entry) => entry.index === groups.indexOf(pair)));
    return (
      <CheckPage>
        <ScrollFooterLayout padding={[16, 16, 16]}
          footer={<PinnedPrimaryFooter label={examCopy.backToExamPage} onPress={onBackToExam} />}>
          <FocusHeading as="h1" className={tx('pageTitle')}>{examCopy.notYet}</FocusHeading>
          {short.map(({ pair }) => {
            const group = sumPoints(result, [pair[0], pair[1]]);
            return (
              <p key={pair.join('-')} className={tx('lessonPrompt')}>
                {examCopy.shortLead(examCopy.groupSkills(skillNames[pair[0]], skillNames[pair[1]]), group.points, group.max,
                  result.groupPassThreshold, result.groupPassThreshold - group.points)}
              </p>
            );
          })}
          {short.length === 1 && passedGroup !== undefined ? (
            <p className={tx('lessonPrompt', 'check-label-text')}>
              {examCopy.otherPassed(examCopy.groupSkills(skillNames[passedGroup.pair[0]], skillNames[passedGroup.pair[1]]))}
            </p>
          ) : null}
          {groups.map((pair, index) => <GroupCard key={pair.join('-')} result={result} pair={pair} number={index + 1} />)}
          <h2 className={tx('cardTitle', 'check-gap-12')}>{examCopy.practiseTitle}</h2>
          {practise.map((paper) => (
            <button key={paper.skill} type="button" className="check-practise" onClick={() => { navigator.go(route(paper.skill)); }}
              aria-label={examCopy.practiseLabel(skillNames[paper.skill], paper.points, paper.maxPoints)}>
              <Icon icon={skillIcon(paper.skill)} size={22} />
              <span className="check-paper-row__text">
                <span className={tx('rowTitle')}>{examCopy.practiseLabel(skillNames[paper.skill], paper.points, paper.maxPoints)}</span>
                <span className={tx('bodySmall', 'check-label-text')}>{examCopy.practiseLine(paper.skill)}</span>
              </span>
              <Chevron size={18} />
            </button>
          ))}
          <p className={tx('bodyLarge', 'check-label-text')} role="status">{examCopy.retakeLine(retakeAtMs, nowMs)}</p>
        </ScrollFooterLayout>
      </CheckPage>
    );
  }
  if (points) {
    return (
      <CheckPage>
        <ScrollFooterLayout padding={[16, 16, 16]}
          footer={after === null ? <PinnedPrimaryFooter label={copy.back} onPress={() => { setPoints(false); }} />
            : <PinnedLinkFooter primaryLabel={examCopy.startStage(after)} onPrimary={startNext}
              quietLabel={copy.back} onQuiet={() => { setPoints(false); }} />}>
          <FocusHeading as="h1" className={tx('pageTitle')}>{examCopy.yourPoints}</FocusHeading>
          {groups.map((pair, index) => <GroupCard key={pair.join('-')} result={result} pair={pair} number={index + 1} />)}
          <p className={tx('bodyLarge', 'check-label-text')}>{examCopy.bothPassed(result.groupPassThreshold)}</p>
        </ScrollFooterLayout>
      </CheckPage>
    );
  }
  return (
    <CheckPage>
      <div className="check-passed-top">
        <p className={tx('label', 'check-label-text')}>{examCopy.passedLabel(stage).toUpperCase()}</p>
        <ExamChip text={stage} />
        {after === null ? null : <><Chevron size={18} /><ExamChip text={after} open /></>}
      </div>
      <ScrollFooterLayout padding={[16, 16, 16]}
        footer={(
          <PinnedFooter>
            {after === null ? null : <Primary label={examCopy.startStage(after)} onPress={startNext} />}
            <Outline label={examCopy.seeYourPoints} onPress={() => { setPoints(true); }} />
          </PinnedFooter>
        )}>
        <div className="check-passed-gap" />
        <FocusHeading as="h1" className={tx('pageTitle')}>{examCopy.youPassed(stage)}</FocusHeading>
        <p className={tx('lessonPrompt', 'check-label-text')}>{examCopy.openedLine(result.stage)}</p>
      </ScrollFooterLayout>
    </CheckPage>
  );
}
