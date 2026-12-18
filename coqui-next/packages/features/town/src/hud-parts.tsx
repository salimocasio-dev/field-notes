import { NEED_AREAS, type NeedArea } from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  NocheOutlineButton,
  NochePill,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import type { A1StageExamHandoff } from '@coqui/world';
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

export interface RoomPlateProps {
  readonly course: CourseLanguage;
  readonly roomName: string;
  /** What a press opens. Absent: the plate is only a name. */
  readonly onPress?: (() => void) | undefined;
  /**
   * `rooms` (the default): the press opens the list of rooms. `targets`: the place has one room,
   * so the press opens the list of what is in it.
   */
  readonly opens?: 'rooms' | 'targets' | undefined;
}

/**
 * Where you are: one quiet, borderless name chip at the top start of the room. It is the button
 * that opens the list of rooms, or, in a place with one room, the list of what is in the room.
 */
export function RoomPlate({ course, roomName, onPress, opens = 'rooms' }: RoomPlateProps) {
  const chip = (
    <span className="town-room-plate__chip">
      <span className="town-room-plate__dot" aria-hidden="true" />
      <CourseText course={course} type="buttonStrong" className="town-room-plate__name">
        {roomName}
      </CourseText>
      {onPress !== undefined ? <NocheIcon icon="chevronDown" size={16} /> : null}
    </span>
  );
  if (onPress === undefined) {
    return <span className="town-room-plate town-room-plate--static">{chip}</span>;
  }
  return (
    <button
      type="button"
      className="noche-pressable town-room-plate"
      aria-label={
        opens === 'rooms'
          ? TOWN_WORDING.housePlanToggleSemantic(roomName)
          : TOWN_WORDING.roomPlateTargetsSemantic(roomName)
      }
      onClick={onPress}
    >
      {chip}
    </button>
  );
}

export interface RoomCuesProps {
  readonly hasA1DueReview: boolean;
  readonly hasA1ExtraIntro: boolean;
  /** The stage exam on offer, or null. */
  readonly examHandoff: A1StageExamHandoff | null;
  readonly showGrowUp: boolean;
  readonly onStartA1DueReview: () => void;
  readonly onStartA1ExtraIntro: () => void;
  readonly onStartStageExam: (handoff: A1StageExamHandoff) => void;
  readonly onStartGrowUp: () => void;
}

/** True when `RoomCues` has anything to offer. */
export function hasRoomCues(props: Pick<RoomCuesProps, 'hasA1DueReview' | 'hasA1ExtraIntro' | 'examHandoff' | 'showGrowUp'>): boolean {
  return (
    props.hasA1DueReview || props.hasA1ExtraIntro || props.examHandoff !== null || props.showGrowUp
  );
}

/**
 * The things waiting for the learner beside the story: a review, more words, the stage exam,
 * growing up. In free roam they sit under the room plate; while a story quest is on they wait in
 * the task list behind the goal ring.
 */
export function RoomCues({
  hasA1DueReview,
  hasA1ExtraIntro,
  examHandoff,
  showGrowUp,
  onStartA1DueReview,
  onStartA1ExtraIntro,
  onStartStageExam,
  onStartGrowUp,
}: RoomCuesProps) {
  return (
    <>
      {hasA1DueReview ? (
        <NochePill
          label={TOWN_WORDING.a1DueReviewButton}
          ariaLabel={TOWN_WORDING.a1DueReviewSemantic()}
          onPress={onStartA1DueReview}
        />
      ) : null}
      {hasA1ExtraIntro ? (
        <NochePill
          label={TOWN_WORDING.a1ExtraIntroButton}
          ariaLabel={TOWN_WORDING.a1ExtraIntroSemantic()}
          onPress={onStartA1ExtraIntro}
        />
      ) : null}
      {examHandoff !== null ? (
        <NocheOutlineButton
          label={TOWN_WORDING.takeA1DeleExamButton}
          onPress={() => {
            onStartStageExam(examHandoff);
          }}
        />
      ) : null}
      {showGrowUp ? (
        <NocheOutlineButton
          label={TOWN_WORDING.a1GrowUpButton}
          ariaLabel={TOWN_WORDING.a1GrowUpSemantic()}
          onPress={onStartGrowUp}
        />
      ) : null}
    </>
  );
}
