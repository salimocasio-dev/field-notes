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
  NochePill,
  NocheSheet,
  NocheTextButton,
  type CaptionWord,
  type CourseLanguage,
  typeClass,
} from '@coqui/ui';
import type { FamilyHouseView } from '@coqui/world';
import { useEffect, useMemo, useState } from 'react';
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
  readonly sentence: string;
  readonly done?: boolean;
  readonly onPress: () => void;
}

export function GoalRingButton({
  progressFraction,
  sentence,
  done = false,
  onPress,
}: GoalRingButtonProps) {
  const clamped = Math.max(0, Math.min(1, progressFraction));
  const radius = 16;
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
      aria-label={label}
      onClick={onPress}
    >
      <svg viewBox="0 0 40 40" className="town-goal-ring__svg" aria-hidden="true">
        <circle cx={20} cy={20} r={radius} className="town-goal-ring__track" />
        <circle
          cx={20}
          cy={20}
          r={radius}
          className="town-goal-ring__progress"
          strokeDasharray={circumference}
          strokeDashoffset={strokeDashoffset}
          transform="rotate(-90 20 20)"
        />
      </svg>
      <span className="town-goal-ring__center" aria-hidden="true">
        {done ? <NocheIcon icon="check" size={14} /> : null}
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

function tipTextForStep(step: string, companionName: string): string | null {
  if (step === 'q0SayMami') return `${companionName} wants to talk. Tap her.`;
  if (step === 'q1TapDoor' || step === 'q1TapWindow') return TOWN_WORDING.instructions[0] ?? null;
  if (step === 'q1MeetAbuela' || step === 'q2HowAreYou') {
    return `${TOWN_WORDING.instructions[1] ?? ''} ${TOWN_WORDING.instructions[2] ?? ''}`.trim();
  }
  if (step === 'q6DrinkWater' || step === 'q6DrinkJuice') {
    return TOWN_WORDING.instructions[5] ?? null;
  }
  if (step === 'q11NeedMessy') return TOWN_WORDING.instructions[4] ?? null;
  if (step === 'q15SleepBed') return TOWN_WORDING.instructions[7] ?? null;
  return null;
}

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
        <NocheTextButton label={TOWN_WORDING.skipTips} onPress={onSkipAllTips} />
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

  const questItems = useMemo(() => {
    if (familyHouse === null) return [];
    const activeQuestNumber = familyHouse.quest;
    return FAMILY_HOUSE_QUEST_DEFS.map((def) => {
      const sentence = resolveBeatLine(pack, def.labelKey, learnerSex);
      if (sentence === null) return null;
      const done = familyHouse.completedQuests.includes(def.id);
      const active = def.questNumber === activeQuestNumber && !done;
      return {
        ...def,
        sentence,
        done,
        active,
      };
    }).filter((entry): entry is NonNullable<typeof entry> => entry !== null);
  }, [familyHouse, learnerSex, pack]);

  const title = showInstructions ? TOWN_WORDING.howItWorks : TOWN_WORDING.questCardActiveLabel;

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
        <div className="town-quest-sheet__toolbar">
          <NocheOutlineButton
            label={showInstructions ? TOWN_WORDING.backToTasks : TOWN_WORDING.howItWorks}
            onPress={() => {
              setShowInstructions((prev) => !prev);
            }}
          />
          <NochePill
            label={tipsState.disabled ? TOWN_WORDING.showAgain : TOWN_WORDING.tipsWhilePlaying}
            selected={!tipsState.disabled}
            onPress={() => {
              onToggleTips(tipsState.disabled);
            }}
          />
        </div>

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
      </div>
    </NocheSheet>
  );
}
