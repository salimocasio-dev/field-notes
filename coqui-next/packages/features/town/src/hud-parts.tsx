import { NEED_AREAS, type NeedArea } from '@coqui/contracts';
import { CourseText, NocheIcon, type CourseLanguage, typeClass } from '@coqui/ui';
import type { CSSProperties } from 'react';
import { TOWN_WORDING } from './wording.ts';

export interface NeedsRingProps {
  /** The needs active now, from `activeNeedsForRoom`. */
  readonly activeNeeds: readonly NeedArea[];
}

/**
 * One small ring for the player's needs: it fills with the share of need areas that are met, and
 * the middle counts the ones still open. It is a picture, not a button.
 */
export function NeedsRing({ activeNeeds }: NeedsRingProps) {
  const total = NEED_AREAS.length;
  const open = Math.min(total, activeNeeds.length);
  const metPercent = Math.round(((total - open) / total) * 100);
  const style = { '--town-ring-fill': String(metPercent) } as CSSProperties;
  return (
    <span
      className="town-needs-ring"
      role="img"
      aria-label={TOWN_WORDING.needsRingSemantic(activeNeeds)}
      data-open={String(open)}
      style={style}
    >
      <span className="town-needs-ring__core" aria-hidden="true">
        {open === 0 ? (
          <NocheIcon icon="check" size={16} />
        ) : (
          <span className={typeClass('labelStrong')}>{String(open)}</span>
        )}
      </span>
    </span>
  );
}

export interface QuestPromptProps {
  readonly course: CourseLanguage;
  readonly sentence: string;
  readonly stepNumber: number;
  readonly stepCount: number;
  readonly progressFraction: number;
  readonly done: boolean;
  readonly onPress: () => void;
}

/** The current goal as a pill: step badge, the sentence in the course language, a thin progress bar. */
export function QuestPrompt({
  course,
  sentence,
  stepNumber,
  stepCount,
  progressFraction,
  done,
  onPress,
}: QuestPromptProps) {
  const clamped = Math.max(0, Math.min(1, progressFraction));
  const style = { '--town-quest-progress': String(Math.round(clamped * 100)) } as CSSProperties;
  return (
    <button
      type="button"
      className="noche-pressable town-quest-prompt"
      data-done={done ? 'true' : 'false'}
      aria-label={done ? TOWN_WORDING.goalRingDoneSemantic(sentence) : TOWN_WORDING.goalRingSemantic(sentence)}
      onClick={onPress}
    >
      <span className={`${typeClass('labelStrong')} town-quest-prompt__badge`} aria-hidden="true">
        {done ? <NocheIcon icon="check" size={14} /> : TOWN_WORDING.questStepBadge(stepNumber, stepCount)}
      </span>
      <CourseText course={course} type="buttonStrong" className="town-quest-prompt__text">
        {sentence}
      </CourseText>
      <span className="town-quest-prompt__track" aria-hidden="true" style={style}>
        <span className="town-quest-prompt__fill" />
      </span>
    </button>
  );
}
