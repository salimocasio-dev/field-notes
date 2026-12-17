import type { CheckSkill, SkillCheckInProgress, SkillCheckResult } from '@coqui/progress';
import { NocheIcon } from '@coqui/ui';
import { useState } from 'react';
import { CheckHeader, CheckPage, PinnedFooter, QuietLink } from './chrome.tsx';
import { Chevron, Icon, NoticeSheet, Primary, SectionLabel, tx } from './components.tsx';
import { skillIcon } from './icons.ts';
import { skills, type CheckPaper, type LevelCheckTest } from './models.ts';
import type { CheckStore } from './store.ts';
import { copy, defaultSkillMeta, levelBadge, levelName, skillNames } from './wording.ts';

interface StartProps {
  readonly test: LevelCheckTest;
  readonly languageName: string;
  readonly store: CheckStore;
  readonly retakeMode: boolean;
  readonly storageError: boolean;
  readonly onBack: () => void;
  readonly onStartSkill: (skill: CheckSkill) => void;
  readonly onOpenResults: () => void;
}

function paperOf(test: LevelCheckTest, skill: CheckSkill): CheckPaper | undefined {
  return test.papers.find((paper) => paper.skill === skill);
}
function lower(skill: CheckSkill): string {
  return skillNames[skill].toLowerCase();
}

/** The progress that can resume: the same test, and a task that still exists. */
function resumable(test: LevelCheckTest, store: CheckStore, skill: CheckSkill): SkillCheckInProgress | undefined {
  const paper = paperOf(test, skill);
  const saved = store.inProgress(skill);
  return paper !== undefined && saved?.testId === test.id && saved.taskIndex < paper.tasks.length ? saved : undefined;
}

function bannerText(doneCount: number, allDone: boolean, active: SkillCheckInProgress | undefined): string | null {
  if (active !== undefined) return copy.resumedBanner(lower(active.skill), active.taskIndex + 1);
  if (allDone) return copy.allDoneBanner;
  if (doneCount > 0) return copy.someDoneBanner(doneCount, skills.length - doneCount);
  return null;
}

function TrailingStatus({ done, inProgress, available, retakeMode, result }: {
  readonly done: boolean; readonly inProgress: boolean; readonly available: boolean; readonly retakeMode: boolean;
  readonly result: SkillCheckResult | undefined;
}) {
  if (done && result !== undefined) {
    const below = result.level === 'belowA1';
    return (
      <span className="check-skill-card__status check-skill-card__status--done">
        <span className={tx('rowTitle', 'check-badge')} data-tone={below ? 'quiet' : 'next'}>{levelBadge(result.level)}</span>
        <span className={tx('bodySmall', 'check-label-text check-inline')}>
          {retakeMode ? <>{copy.retake}<Chevron size={16} /></> : <><NocheIcon icon="check" size={14} />{copy.done}</>}
        </span>
      </span>
    );
  }
  if (!available) return <span className={tx('bodySmall', 'check-label-text')}>{copy.comingSoon}</span>;
  return (
    <span className={tx('bodySmall', 'check-label-text check-inline')}>
      {inProgress ? copy.continueLabel : copy.notStarted}<Chevron />
    </span>
  );
}

function SkillCard({ skill, paper, result, saved, retakeMode, onPress }: {
  readonly skill: CheckSkill; readonly paper: CheckPaper | undefined; readonly result: SkillCheckResult | undefined;
  readonly saved: SkillCheckInProgress | undefined; readonly retakeMode: boolean; readonly onPress: () => void;
}) {
  const name = skillNames[skill];
  const meta = paper === undefined ? defaultSkillMeta[skill]
    : copy.skillMeta(paper.tasks.length, Math.max(1, Math.ceil(paper.timeLimitSeconds / 60)));
  const inProgress = saved !== undefined && paper !== undefined;
  const done = result !== undefined && !inProgress;
  const available = paper !== undefined;
  let progressLine: string | undefined;
  if (inProgress) {
    const remaining = Math.min(paper.timeLimitSeconds, Math.max(0, paper.timeLimitSeconds - saved.elapsedSeconds));
    progressLine = copy.inProgressMeta(saved.taskIndex + 1, Math.max(1, paper.tasks.length), Math.max(0, Math.ceil(remaining / 60)));
  }
  const status = done ? `${copy.done}, ${levelName(result.level)}`
    : inProgress ? copy.continueLabel : available ? copy.notStarted : copy.comingSoon;
  return (
    <button type="button" className="check-skill-card" data-highlight={inProgress} aria-label={`${name}, ${meta}, ${status}`}
      onClick={onPress}>
      <span className="check-disc" data-done={done}><Icon icon={skillIcon(skill)} size={22} /></span>
      <span className="check-skill-card__text">
        <span className={tx('primarySmall')}>{name}</span>
        <span className={tx('bodySmall', 'check-label-text')}>{meta}</span>
        {progressLine === undefined ? null : <span className={tx('bodySmall', 'check-next-text')}>{progressLine}</span>}
      </span>
      <TrailingStatus done={done} inProgress={inProgress} available={available} retakeMode={retakeMode} result={result} />
    </button>
  );
}

export function StartScreen({ test, languageName, store, retakeMode, storageError, onBack, onStartSkill, onOpenResults }: StartProps) {
  const [notice, setNotice] = useState<CheckSkill>();
  const results = store.results();
  const progress = new Map<CheckSkill, SkillCheckInProgress>();
  for (const skill of skills) {
    const saved = resumable(test, store, skill);
    if (saved !== undefined) progress.set(skill, saved);
  }
  const doneCount = results.size;
  const allDone = doneCount === skills.length;
  const activeSkill = skills.find((skill) => progress.has(skill));
  const nextSkill = skills.find((skill) => !results.has(skill) && paperOf(test, skill) !== undefined);
  const banner = bannerText(doneCount, allDone, activeSkill === undefined ? undefined : progress.get(activeSkill));

  let primaryLabel: string = copy.back;
  let primary: () => void = onBack;
  if (activeSkill !== undefined) {
    primaryLabel = copy.continueSkill(lower(activeSkill));
    primary = () => { onStartSkill(activeSkill); };
  } else if (allDone) {
    primaryLabel = copy.seeYourLevel;
    primary = onOpenResults;
  } else if (nextSkill !== undefined) {
    primaryLabel = doneCount === 0 && nextSkill === 'reading' ? copy.startWith(lower(nextSkill)) : copy.nextSkill(lower(nextSkill));
    primary = () => { onStartSkill(nextSkill); };
  } else if (doneCount > 0) {
    primaryLabel = copy.seeYourResults;
    primary = onOpenResults;
  }
  const showSkip = doneCount === 0 && progress.size === 0;
  const quiet = showSkip ? copy.skipNewToLanguage(languageName) : allDone ? undefined : copy.notNow;

  function tap(skill: CheckSkill) {
    const paper = paperOf(test, skill);
    if (paper === undefined) { setNotice(skill); return; }
    if (progress.has(skill) || results.get(skill) === undefined || retakeMode) onStartSkill(skill);
    else onOpenResults();
  }

  return (
    <CheckPage>
      <CheckHeader title={copy.levelCheckTitle} back={onBack} />
      <div className="check-scroll check-start">
        {storageError ? <p role="alert" className={tx('bodyLarge')}>{copy.storageError}</p> : null}
        <p className={tx('transcript')}>{copy.startIntro(languageName)}</p>
        {banner === null ? null : (
          <div className="check-banner" role="status">
            <span className="check-banner__icon"><NocheIcon icon="check" size={20} /></span>
            <p className={tx('bodyLarge', 'check-banner__text')}>{banner}</p>
          </div>
        )}
        <div className="check-start__skills">
          <SectionLabel>{copy.theFourSkills}</SectionLabel>
          {skills.map((skill) => (
            <SkillCard key={skill} skill={skill} paper={paperOf(test, skill)} result={results.get(skill)} saved={progress.get(skill)}
              retakeMode={retakeMode} onPress={() => { tap(skill); }} />
          ))}
        </div>
        <p className={tx('body', 'check-label-text')}>{copy.startNote}</p>
      </div>
      <PinnedFooter>
        <Primary label={primaryLabel} onPress={primary} />
        {quiet === undefined ? null : <div className="check-footer__link"><QuietLink label={quiet} onPress={onBack} /></div>}
      </PinnedFooter>
      {notice === undefined ? null : (
        <NoticeSheet title={copy.skillComingSoonTitle(skillNames[notice])} body={copy.skillComingSoonBody(skillNames[notice])}
          close={() => { setNotice(undefined); }} />
      )}
    </CheckPage>
  );
}
