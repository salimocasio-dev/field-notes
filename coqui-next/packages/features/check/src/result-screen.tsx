import type { CheckLevel, CheckSkill, SkillCheckResult } from '@coqui/progress';
import { CheckHeader, CheckPage, PinnedFooter } from './chrome.tsx';
import { Card, Outline, Primary, SectionLabel, tx } from './components.tsx';
import { levelRank, skills } from './models.ts';
import { placementStage, type CheckStore, type SkillOutcome } from './store.ts';
import { copy, levelBadge, levelName, scaleHeaders, skillDescriptor, skillNames } from './wording.ts';

// The points at which each SIELE skill reaches the next level of the scale.
const scaleBounds: Readonly<Record<CheckSkill, readonly number[]>> = {
  reading: [0, 33, 66, 118, 178, 217, 251], listening: [0, 33, 66, 112, 164, 211, 251],
  writing: [0, 34, 69, 104, 167, 215, 251], speaking: [0, 40, 76, 125, 176, 215, 251],
};

/** Where a result sits across the six equal bands of the scale, from 0 to 1. */
export function scaleFraction(skill: CheckSkill, points: number): number {
  const clamped = Math.min(250, Math.max(0, points));
  const bounds = scaleBounds[skill];
  let band = 0;
  while (band < 5 && clamped >= (bounds[band + 1] ?? 251)) band++;
  const low = bounds[band] ?? 0;
  const span = (bounds[band + 1] ?? 251) - low;
  const within = span <= 0 ? 0 : (clamped - low) / span;
  return Math.min(1, Math.max(0, (band + 0.12 + Math.min(1, Math.max(0, within)) * 0.76) / 6));
}
function bandIndex(level: CheckLevel): number {
  return Math.min(5, Math.max(0, levelRank(level)));
}

function MutedBar() {
  return <div className="check-scale" aria-hidden="true">{Array.from({ length: 6 }, (_unused, index) => <span key={index} data-band="todo" />)}</div>;
}
function ScaleBar({ band, fraction }: { readonly band: number; readonly fraction: number }) {
  return (
    <div className="check-scale check-scale--dot" aria-hidden="true">
      {Array.from({ length: 6 }, (_unused, index) => (
        <span key={index} data-band={index < band ? 'passed' : index === band ? 'current' : 'todo'} />
      ))}
      <i style={{ insetInlineStart: `calc(${String(fraction * 100)}% - 8px)` }} />
    </div>
  );
}

function keepNote(result: SkillCheckResult, outcome: SkillOutcome | undefined, retakeSession: boolean) {
  if (outcome !== undefined && outcome.previous !== null && outcome.attempt.level !== outcome.previous.level &&
      levelRank(outcome.attempt.level) < levelRank(outcome.previous.level)) {
    return copy.keptAfterLower(levelName(outcome.attempt.level), outcome.attempt.points, levelName(outcome.kept.level));
  }
  return retakeSession && outcome === undefined ? copy.notRetakenKept(levelName(result.level)) : null;
}

function SkillRow({ skill, result, outcome, retakeSession }: {
  readonly skill: CheckSkill; readonly result: SkillCheckResult | undefined; readonly outcome: SkillOutcome | undefined;
  readonly retakeSession: boolean;
}) {
  const name = skillNames[skill];
  if (result === undefined) {
    return (
      <div className="check-result-row" data-skill={skill}>
        <MutedBar />
        <p className={tx('primarySmall')}>{name}</p>
        <p className={tx('bodySmall', 'check-label-text')}>{copy.notFinishedYet}</p>
      </div>
    );
  }
  const below = result.level === 'belowA1';
  const improved = outcome !== undefined && outcome.previous !== null && levelRank(outcome.kept.level) > levelRank(outcome.previous.level);
  const note = keepNote(result, outcome, retakeSession);
  return (
    <div className="check-result-row" data-skill={skill} role="group"
      aria-label={`${name}: ${levelName(result.level)}, ${copy.pointsOfMax(result.points)}`}>
      <ScaleBar band={bandIndex(result.level)} fraction={scaleFraction(skill, result.points)} />
      <div className="check-result-row__head">
        <span className={tx('row', 'check-badge check-badge--large')} data-tone={below ? 'quiet' : 'next'}>{levelBadge(result.level)}</span>
        <div className="check-result-row__name">
          <p className={tx('primarySmall')}>{name}</p>
          <p className={tx('bodySmall', 'check-label-text')}>{copy.pointsOfMax(result.points)}</p>
        </div>
        {improved && outcome.previous !== null ? (
          <span className={tx('labelStrong', 'check-up-from')}>{copy.upFrom(levelName(outcome.previous.level))}</span>
        ) : null}
      </div>
      <p className={tx('body')}>{skillDescriptor(skill, result.level)}</p>
      {note === null ? null : <p className={tx('bodySmall', 'check-label-text')}>{note}</p>}
    </div>
  );
}

export function ResultScreen({ store, outcomes, presumed, storageError, onBack, onRetake, onStartLearning }: {
  readonly store: CheckStore; readonly outcomes: ReadonlyMap<CheckSkill, SkillOutcome>; readonly presumed: boolean;
  readonly storageError: boolean; readonly onBack: () => void; readonly onRetake: () => void; readonly onStartLearning: () => void;
}) {
  const results = store.results();
  const doneCount = results.size;
  const allDone = doneCount === skills.length;
  const stage = placementStage(results);
  const retaken = [...outcomes.values()].filter((outcome) => outcome.previous !== null);
  const isRetake = retaken.length > 0;
  const improved = retaken.filter((outcome) => outcome.previous !== null &&
    levelRank(outcome.kept.level) > levelRank(outcome.previous.level)).length;

  let lowest: CheckLevel | undefined;
  let highest: CheckLevel | undefined;
  const atLowest: CheckSkill[] = [];
  let stageChanged = true;
  if (allDone) {
    const levels = skills.flatMap((skill) => results.get(skill)?.level ?? []);
    lowest = levels.reduce((low, level) => levelRank(level) < levelRank(low) ? level : low, levels[0] ?? 'c2');
    highest = levels.reduce((high, level) => levelRank(level) > levelRank(high) ? level : high, levels[0] ?? 'belowA1');
    for (const skill of skills) if (results.get(skill)?.level === lowest) atLowest.push(skill);
    if (isRetake) {
      const before = new Map<CheckSkill, SkillCheckResult>();
      for (const skill of skills) {
        const result = outcomes.get(skill)?.previous ?? results.get(skill);
        if (result !== undefined) before.set(skill, result);
      }
      stageChanged = stage !== placementStage(before);
    }
  }
  const intro = copy.resultIntro({
    doneCount, isRetake, retakenCount: retaken.length, improvedCount: improved, lowest, highest,
    readingRank: results.has('reading') ? levelRank(results.get('reading')?.level ?? 'belowA1') : undefined,
    speakingRank: results.has('speaking') ? levelRank(results.get('speaking')?.level ?? 'belowA1') : undefined,
  });

  return (
    <CheckPage>
      <CheckHeader title={copy.yourLevel} back={onBack} backLabel={copy.backToLevelCheck} />
      <div className="check-scroll check-results">
        {storageError ? <p role="alert" className={tx('bodyLarge')}>{copy.storageError}</p> : null}
        <p className={tx('bodyLarge')}>{intro}</p>
        {allDone && stage !== null && lowest !== undefined && highest !== undefined ? (
          <Card highlight>
            <div className="check-placement">
              <p className={tx('label', 'check-next-text')}>{isRetake ? copy.whereYouAre : copy.whereYouStart}</p>
              <h2 className={tx('pageTitle')}>{copy.stageTitle(stage)}</h2>
              <p className={tx('bodyLarge')}>{copy.stageLifeLine(stage)}</p>
              <p className={tx('label', 'check-label-text check-placement__why')}>{copy.whyLabel}</p>
              <p className={tx('body')}>{copy.resultWhy({ lowest, highest, skillsAtLowest: atLowest, isRetake, stageChanged })}</p>
              {presumed ? <p className={tx('body', 'check-label-text')}>{copy.knownWordsNote}</p> : null}
            </div>
          </Card>
        ) : (
          <Card><p className={tx('bodyLarge')}>{copy.partialSkillsNotice(doneCount)}</p></Card>
        )}
        <div className="check-results__skills">
          <SectionLabel>{copy.yourFourSkills}</SectionLabel>
          <p className={tx('bodySmall', 'check-label-text')}>{copy.fourSkillsSubtitle}</p>
        </div>
        <Card className="check-results__table">
          <div className="check-scale-head" aria-hidden="true">
            {scaleHeaders.map((header) => <span key={header} className={tx('bodySmall', 'check-label-text')}>{header}</span>)}
          </div>
          {skills.map((skill) => (
            <SkillRow key={skill} skill={skill} result={results.get(skill)} outcome={outcomes.get(skill)} retakeSession={isRetake} />
          ))}
        </Card>
      </div>
      <PinnedFooter>
        {allDone ? (
          <div className="check-result-actions">
            <Outline label={copy.takeASkillAgain} onPress={onRetake} expand={false} />
            <Primary label={isRetake ? copy.keepLearning : copy.startInStage((stage ?? 'a1').toUpperCase())} onPress={onStartLearning} />
          </div>
        ) : <Primary label={copy.backToSkills} onPress={onBack} />}
      </PinnedFooter>
    </CheckPage>
  );
}
