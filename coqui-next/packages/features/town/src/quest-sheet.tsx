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
  resolveQuestCues,
} from './labels.ts';
import type { FirstQuestTipsState } from './save-store.ts';
import {
  buildCaptionWords,
  buildPackCaptionWords,
  normalizedDisplayWord,
  resolveWordClipId,
} from './word-lookup.ts';
import { useWordMeaningWatch } from './word-meaning-watch.ts';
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
    : TOWN_WORDING.goalRingSemantic(sentence, stepNumber, stepCount);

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

/** What decides whether the mic tip may show: it points at the mic, so the mic must be there. */
export interface MicTipState {
  /** The house offers a speaking turn now. False when the device cannot listen. */
  readonly canSpeak: boolean;
  /** Quiet mode: the mic is not drawn. */
  readonly quietMode: boolean;
  /** A line is being played. */
  readonly playing: boolean;
  /** The mic was pressed and has not gone back to rest (listening, checking, showing the result). */
  readonly capturing: boolean;
}

/** The mic is on screen, enabled, and waiting for a press. */
export function micWaitsForPress(mic: MicTipState): boolean {
  return mic.canSpeak && !mic.quietMode && !mic.playing && !mic.capturing;
}

export interface FirstQuestTipBannerProps {
  readonly step: string;
  readonly tipsState: FirstQuestTipsState;
  readonly companionName: string;
  /** The person the step starts with has been tapped and is talking, or has talked. */
  readonly personAnswered: boolean;
  readonly mic: MicTipState;
  /** `tipKey` is what the closed tip is remembered by. */
  readonly onDismissTip: (tipKey: string) => void;
  readonly onSkipAllTips: () => void;
}

/** The most words a first-quest tip may have. */
export const FIRST_QUEST_TIP_MAX_WORDS = 12;

/** The steps whose speaking turn carries the mic tip. */
const MIC_TIP_STEPS: ReadonlySet<string> = new Set(['q0SayMami', 'q2HowAreYou']);

/** What a closed mic tip is remembered by: on its own, so closing "Tap her" does not close it. */
export function micTipKey(step: string): string {
  return `${step}:mic`;
}

/** The steps that show the tip pointing at the goal ring ("Tap it for tasks"). */
const RING_TIP_STEPS: ReadonlySet<string> = new Set(['q3PickWater1']);

/**
 * What the ring tip of `step` is remembered by once closed, or null when the step has no ring tip.
 * Opening the task list closes it: the learner has just done what it says.
 */
export function ringTipKey(step: string): string | null {
  return RING_TIP_STEPS.has(step) ? step : null;
}

/**
 * The tip texts a step can show, in no particular order. Each is a single short line; see
 * `FIRST_QUEST_TIP_MAX_WORDS`. Which one shows, if any, is `firstQuestTip`.
 */
export function tipTextForStep(step: string, companionName: string): string | null {
  if (step === 'q0SayMami') return TOWN_WORDING.tipTalkTo(companionName);
  if (step === 'q1TapDoor') return TOWN_WORDING.instructions[0] ?? null;
  if (step === 'q1MeetAbuela') return TOWN_WORDING.instructions[2] ?? null;
  if (step === 'q2HowAreYou') return TOWN_WORDING.micTip;
  if (RING_TIP_STEPS.has(step)) return TOWN_WORDING.ringTip;
  if (step === 'q6DrinkWater' || step === 'q6DrinkJuice') {
    return TOWN_WORDING.instructions[5] ?? null;
  }
  if (step === 'q11NeedMessy') return TOWN_WORDING.instructions[4] ?? null;
  if (step === 'q15SleepBed') return TOWN_WORDING.instructions[7] ?? null;
  return null;
}

/**
 * The one tip to show right now, and the key it is remembered by once closed; null for none.
 *
 * The mic tip ("Tap the mic to speak") shows only while the mic is on screen and waiting for a
 * press: never when the device cannot listen, in quiet mode, while a line plays, or from the press
 * until the mic is at rest again. "Tap her" shows only until the person has been tapped.
 */
export function firstQuestTip(input: {
  readonly step: string;
  readonly companionName: string;
  readonly personAnswered: boolean;
  readonly mic: MicTipState;
}): { readonly key: string; readonly text: string } | null {
  const { step, companionName, personAnswered, mic } = input;
  if (MIC_TIP_STEPS.has(step)) {
    if (micWaitsForPress(mic)) return { key: micTipKey(step), text: TOWN_WORDING.micTip };
    if (step !== 'q0SayMami' || personAnswered) return null;
    return { key: step, text: TOWN_WORDING.tipTalkTo(companionName) };
  }
  const text = tipTextForStep(step, companionName);
  return text === null ? null : { key: step, text };
}

/**
 * One short tip at a time, floating over the scene. The banner itself lets every tap through to
 * the room behind it; only its two buttons take taps.
 */
export function FirstQuestTipBanner({
  step,
  tipsState,
  companionName,
  personAnswered,
  mic,
  onDismissTip,
  onSkipAllTips,
}: FirstQuestTipBannerProps) {
  if (tipsState.disabled) return null;
  const tip = firstQuestTip({ step, companionName, personAnswered, mic });
  if (tip === null || tipsState.seenSteps.includes(tip.key)) return null;

  return (
    <div
      className="town-tip-banner"
      role="status"
      data-testid="town-first-quest-tip"
      data-tip={tip.key}
    >
      <p className={`${typeClass('bodySmall')} town-tip-banner__text`}>{tip.text}</p>
      <div className="town-tip-banner__actions">
        <button
          type="button"
          className={`noche-pressable ${typeClass('buttonStrong')} town-tip-banner__skip`}
          aria-label={TOWN_WORDING.skipTips}
          onClick={onSkipAllTips}
        >
          {TOWN_WORDING.skipTipsShort}
        </button>
        <NocheIconButton
          icon="close"
          label={TOWN_WORDING.closeTip}
          onPress={() => {
            onDismissTip(tip.key);
          }}
        />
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
  // The task lines are tappable too: a tapped word's meaning shows the bare word, as in the room.
  const [sheetBox, setSheetBox] = useState<HTMLElement | null>(null);
  useWordMeaningWatch(sheetBox);

  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  // Only what the learner has reached: the finished quests and the one in play. Later quests stay
  // out of sight until the story gets to them, and so do their cues.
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
          cues: resolveQuestCues(pack, def),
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
      <div className="town-quest-sheet" ref={setSheetBox}>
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
                {quest.cues.length > 0 ? (
                  // What the task is about, in the pack's words. Plain labels: the words to tap
                  // for a meaning are the ones in the sentence above.
                  <ul
                    className="town-quest-card__cues"
                    aria-label={TOWN_WORDING.questCardCuesSemantic}
                    data-done={quest.done ? 'true' : 'false'}
                  >
                    {quest.cues.map((cue) => (
                      <li
                        key={cue.itemId}
                        className="town-quest-cue"
                        data-testid="town-quest-cue"
                        data-item={cue.itemId}
                      >
                        <CourseText course={course} type="labelStrong">
                          {cue.word}
                        </CourseText>
                      </li>
                    ))}
                  </ul>
                ) : null}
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
