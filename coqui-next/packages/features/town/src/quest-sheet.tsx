import type {
  CharacterSex,
  PhoneVoice,
  TownPack,
  TownPlan,
  WordDictionary,
} from '@coqui/contracts';
import {
  CourseText,
  NocheCaption,
  NocheIcon,
  NocheIconButton,
  NocheOutlineButton,
  NocheSheet,
  NocheSwitchRow,
  type CaptionWord,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import type { FamilyHouseView } from '@coqui/world';
import { useEffect, useMemo, useState, type ReactNode } from 'react';
import {
  FAMILY_HOUSE_QUEST_DEFS,
  resolveBeatLine,
  resolveBuildingLabel,
  resolveItemLabel,
} from './labels.ts';
import type { FirstQuestTipsState } from './save-store.ts';
import {
  buildCaptionWords,
  buildPackCaptionWords,
  normalizedDisplayWord,
  resolveWordClipId,
} from './word-lookup.ts';
import { TOWN_WORDING } from './wording.ts';

export interface GoalRingButtonProps {
  readonly progressFraction: number;
  /** The goal in the course language: read out, never drawn (the caption shows the line). */
  readonly sentence: string;
  /** 1-based step in the quest and how many it has, drawn small inside the ring. */
  readonly stepNumber: number;
  readonly stepCount: number;
  readonly done?: boolean;
  /** Something else waits in the task list (a review, the exam): a small dot on the ring. */
  readonly waiting?: boolean;
  readonly onPress: () => void;
}

/**
 * The one goal control of a scripted room: a round progress ring with the step count inside.
 * One tap opens the task list.
 */
export function GoalRingButton({
  progressFraction,
  sentence,
  stepNumber,
  stepCount,
  done = false,
  waiting = false,
  onPress,
}: GoalRingButtonProps) {
  const clamped = Math.max(0, Math.min(1, progressFraction));
  const radius = 19;
  const circumference = 2 * Math.PI * radius;
  const strokeDashoffset = circumference * (1 - clamped);
  const label = done
    ? TOWN_WORDING.goalRingDoneSemantic(sentence)
    : TOWN_WORDING.goalRingSemantic(sentence);

  return (
    <button
      type="button"
      className="noche-pressable town-goal-ring"
      data-done={done ? 'true' : 'false'}
      data-waiting={waiting ? 'true' : 'false'}
      aria-label={label}
      onClick={onPress}
    >
      <svg viewBox="0 0 44 44" className="town-goal-ring__svg" aria-hidden="true">
        <circle cx={22} cy={22} r={radius} className="town-goal-ring__track" />
        <circle
          cx={22}
          cy={22}
          r={radius}
          className="town-goal-ring__progress"
          strokeDasharray={circumference}
          strokeDashoffset={strokeDashoffset}
          transform="rotate(-90 22 22)"
        />
      </svg>
      <span className={`${typeClass('labelStrong')} town-goal-ring__center`} aria-hidden="true">
        {done ? (
          <NocheIcon icon="check" size={16} />
        ) : (
          TOWN_WORDING.questStepBadge(stepNumber, stepCount)
        )}
      </span>
    </button>
  );
}

export interface FirstQuestTipBannerProps {
  readonly step: string;
  readonly tipsState: FirstQuestTipsState;
  readonly companionName: string;
  readonly onDismissTip: () => void;
  readonly onSkipAllTips: () => void;
}

/** The most words a first-quest tip may have. */
export const FIRST_QUEST_TIP_MAX_WORDS = 12;

/** The one tip a step shows, or null. Each is a single short line; see `FIRST_QUEST_TIP_MAX_WORDS`. */
export function tipTextForStep(step: string, companionName: string): string | null {
  if (step === 'q0SayMami') return TOWN_WORDING.tipTalkTo(companionName);
  if (step === 'q1TapDoor') return TOWN_WORDING.instructions[0] ?? null;
  if (step === 'q1MeetAbuela') return TOWN_WORDING.instructions[2] ?? null;
  if (step === 'q2HowAreYou') return TOWN_WORDING.instructions[1] ?? null;
  if (step === 'q3PickWater1') return TOWN_WORDING.instructions[6] ?? null;
  if (step === 'q6DrinkWater' || step === 'q6DrinkJuice') {
    return TOWN_WORDING.instructions[5] ?? null;
  }
  if (step === 'q11NeedMessy') return TOWN_WORDING.instructions[4] ?? null;
  if (step === 'q15SleepBed') return TOWN_WORDING.instructions[7] ?? null;
  return null;
}

/**
 * One short tip at a time, floating over the scene. The banner itself lets every tap through to
 * the room behind it; only its two buttons take taps.
 */
export function FirstQuestTipBanner({
  step,
  tipsState,
  companionName,
  onDismissTip,
  onSkipAllTips,
}: FirstQuestTipBannerProps) {
  if (tipsState.disabled || tipsState.seenSteps.includes(step)) return null;
  const tip = tipTextForStep(step, companionName);
  if (tip === null) return null;

  return (
    <div className="town-tip-banner" role="status" data-testid="town-first-quest-tip">
      <p className={`${typeClass('bodySmall')} town-tip-banner__text`}>{tip}</p>
      <div className="town-tip-banner__actions">
        <button
          type="button"
          className={`noche-pressable ${typeClass('buttonStrong')} town-tip-banner__skip`}
          aria-label={TOWN_WORDING.skipTips}
          onClick={onSkipAllTips}
        >
          {TOWN_WORDING.skipTipsShort}
        </button>
        <NocheIconButton icon="close" label={TOWN_WORDING.closeTip} onPress={onDismissTip} />
      </div>
    </div>
  );
}

function QuestLineCaption({
  sentence,
  pack,
  dictionary,
  phoneVoice,
  course,
  onPlayClip,
}: {
  readonly sentence: string;
  readonly pack: TownPack;
  readonly dictionary: WordDictionary | null;
  readonly phoneVoice: PhoneVoice;
  readonly course: CourseLanguage;
  readonly onPlayClip: (clipId: string) => void;
}) {
  const initialWords = useMemo(
    () => buildPackCaptionWords(sentence, { pack }),
    [sentence, pack],
  );
  const [words, setWords] = useState<readonly CaptionWord[]>(initialWords);

  useEffect(() => {
    setWords(initialWords);
    let cancelled = false;
    void buildCaptionWords(sentence, { pack, dictionary })
      .then((resolved) => {
        if (!cancelled) setWords(resolved);
      })
      .catch(() => {
        // Keep pack-resolved words if the offline dictionary rejects.
      });
    return () => {
      cancelled = true;
    };
  }, [sentence, pack, dictionary, initialWords]);

  const phoneVoiceReady = phoneVoice.canSpeak(pack.language.recognitionLocale);
  const canReplayWords = useMemo(() => {
    const tappable = words
      .map((word, index) => ({ word, index }))
      .filter(({ word }) => word.meaning !== undefined);
    if (tappable.length === 0) return false;
    if (phoneVoiceReady) return true;
    return tappable.every(
      ({ word, index }) => resolveWordClipId(pack, word.text, sentence, index) !== null,
    );
  }, [pack, phoneVoiceReady, sentence, words]);

  return (
    <NocheCaption
      course={course}
      words={words}
      size="body"
      replayLabel={TOWN_WORDING.wordBubbleReplaySemantic}
      onReplayWord={
        canReplayWords
          ? (index, word) => {
              const clipId = resolveWordClipId(pack, word.text, sentence, index);
              if (clipId !== null) {
                onPlayClip(clipId);
              } else if (phoneVoiceReady) {
                const clean = normalizedDisplayWord(word.text);
                if (clean !== '') {
                  void phoneVoice.speak(clean, pack.language.recognitionLocale).catch(() => {});
                }
              }
            }
          : undefined
      }
    />
  );
}

export interface TownQuestSheetProps {
  readonly open: boolean;
  readonly pack: TownPack;
  readonly dictionary: WordDictionary | null;
  readonly phoneVoice: PhoneVoice;
  readonly learnerSex: CharacterSex;
  readonly familyHouse: FamilyHouseView | null;
  readonly activePlans: readonly TownPlan[];
  readonly tipsState: FirstQuestTipsState;
  /** What waits beside the story (review, exam): shown above the tasks while a quest is on. */
  readonly cues?: ReactNode;
  readonly onClose: () => void;
  readonly onPlayClip: (clipId: string) => void;
  readonly onToggleTips: (enabled: boolean) => void;
}

export function TownQuestSheet({
  open,
  pack,
  dictionary,
  phoneVoice,
  learnerSex,
  familyHouse,
  activePlans,
  tipsState,
  cues,
  onClose,
  onPlayClip,
  onToggleTips,
}: TownQuestSheetProps) {
  const [showInstructions, setShowInstructions] = useState(false);

  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  // Only what the learner has reached: the finished quests and the one in play. Later quests stay
  // out of sight until the story gets to them.
  const questItems = useMemo(() => {
    if (familyHouse === null) return [];
    const activeQuestNumber = familyHouse.quest;
    const allDone = familyHouse.step === 'q15Done';
    return FAMILY_HOUSE_QUEST_DEFS.filter((def) => def.questNumber <= activeQuestNumber)
      .map((def) => {
        const sentence = resolveBeatLine(pack, def.labelKey, learnerSex);
        if (sentence === null) return null;
        const done =
          allDone ||
          def.questNumber < activeQuestNumber ||
          familyHouse.completedQuests.includes(def.id);
        const active = def.questNumber === activeQuestNumber && !done;
        return {
          ...def,
          sentence,
          done,
          active,
        };
      })
      .filter((entry): entry is NonNullable<typeof entry> => entry !== null)
      .sort((a, b) => Number(a.done) - Number(b.done) || b.questNumber - a.questNumber);
  }, [familyHouse, learnerSex, pack]);

  const title = showInstructions ? TOWN_WORDING.howItWorks : TOWN_WORDING.questSheetTitle;

  return (
    <NocheSheet
      open={open}
      title={title}
      closeLabel={TOWN_WORDING.closeLabel}
      onClose={() => {
        setShowInstructions(false);
        onClose();
      }}
    >
      <div className="town-quest-sheet">
        {showInstructions ? (
          <div className="town-quest-sheet__back">
            <NocheOutlineButton
              label={TOWN_WORDING.backToTasks}
              expand={false}
              onPress={() => {
                setShowInstructions(false);
              }}
            />
          </div>
        ) : null}

        {!showInstructions && cues != null ? (
          <div className="town-quest-sheet__cues">{cues}</div>
        ) : null}

        {showInstructions ? (
          <ol className="town-quest-instructions">
            {TOWN_WORDING.instructions.map((line) => (
              <li key={line} className={`${typeClass('body')} town-quest-instructions__item`}>
                {line}
              </li>
            ))}
          </ol>
        ) : questItems.length === 0 && activePlans.length === 0 ? (
          <p className={`${typeClass('body')} town-quest-sheet__empty`}>
            {TOWN_WORDING.questSheetEmpty}
          </p>
        ) : (
          <div className="town-quest-list">
            {questItems.map((quest) => (
              <article
                key={quest.id}
                className="town-quest-card"
                data-done={quest.done ? 'true' : 'false'}
                data-active={quest.active ? 'true' : 'false'}
                aria-label={
                  quest.done ? TOWN_WORDING.questCardDoneSemantic(quest.sentence) : undefined
                }
              >
                <div className="town-quest-card__meta">
                  {quest.done ? (
                    <span className="town-quest-badge town-quest-badge--done">
                      <NocheIcon icon="check" size={14} />
                      <span className={typeClass('labelStrong')}>
                        {TOWN_WORDING.questCardDoneLabel}
                      </span>
                    </span>
                  ) : quest.active ? (
                    <span className="town-quest-badge town-quest-badge--active">
                      <span className={typeClass('labelStrong')}>
                        {TOWN_WORDING.questCardActiveLabel}
                      </span>
                    </span>
                  ) : null}
                </div>
                <div className="town-quest-card__caption" data-done={quest.done ? 'true' : 'false'}>
                  <QuestLineCaption
                    sentence={quest.sentence}
                    pack={pack}
                    dictionary={dictionary}
                    phoneVoice={phoneVoice}
                    course={course}
                    onPlayClip={onPlayClip}
                  />
                </div>
              </article>
            ))}

            {activePlans.map((plan) => {
              const building = pack.layout.buildings.find((b) => b.id === plan.buildingId);
              const buildingName =
                building !== undefined
                  ? resolveBuildingLabel(building, pack)
                  : TOWN_WORDING.buildingFallbackLabel(plan.buildingId);
              const wordLabel = resolveItemLabel(pack, plan.wordId);
              return (
                <article key={plan.id} className="town-quest-card">
                  <div className="town-quest-card__meta">
                    <span className="town-quest-badge town-quest-badge--active">
                      <span className={typeClass('labelStrong')}>
                        {TOWN_WORDING.planEncounterLabel}
                      </span>
                    </span>
                    <span className={typeClass('bodySmall')}>
                      {`${TOWN_WORDING.dayLabel(plan.townDay)} · ${TOWN_WORDING.timeBlockLabel(plan.timeBlock)}`}
                    </span>
                  </div>
                  <div className="town-quest-card__plan">
                    <CourseText course={course} type="rowTitle">
                      {buildingName}
                    </CourseText>
                    <CourseText course={course} type="bodySmall">
                      {wordLabel}
                    </CourseText>
                  </div>
                </article>
              );
            })}
          </div>
        )}

        {showInstructions ? null : (
          <div className="town-quest-sheet__controls">
            <NocheSwitchRow
              label={TOWN_WORDING.tipsWhilePlaying}
              checked={!tipsState.disabled}
              onChange={onToggleTips}
            />
            <NocheOutlineButton
              label={TOWN_WORDING.howItWorks}
              onPress={() => {
                setShowInstructions(true);
              }}
            />
          </div>
        )}
      </div>
    </NocheSheet>
  );
}
