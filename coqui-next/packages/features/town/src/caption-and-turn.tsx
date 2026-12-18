import type {
  PhoneVoice,
  SpeechListener,
  TownActivePrompt,
  TownPack,
  WordDictionary,
} from '@coqui/contracts';
import {
  CourseText,
  NocheCaption,
  NocheIcon,
  NocheIconButton,
  NocheMic,
  NocheNextButton,
  NocheOutlineButton,
  NochePill,
  type CaptionWord,
  type CourseLanguage,
  type NocheMicState,
  typeClass,
} from '@coqui/ui';
import type { FamilyHouseView, HouseChoice } from '@coqui/world';
import { useEffect, useMemo, useRef, useState } from 'react';
import { resolveItemLabel, resolveNpcShortName } from './labels.ts';
import {
  buildCaptionWords,
  buildPackCaptionWords,
  normalizedDisplayWord,
  resolveWordClipId,
} from './word-lookup.ts';
import { useWordMeaningWatch } from './word-meaning-watch.ts';
import { TOWN_WORDING } from './wording.ts';

export interface CaptionAndTurnDockProps {
  readonly pack: TownPack;
  readonly dictionary: WordDictionary | null;
  readonly phoneVoice: PhoneVoice;
  readonly roomId: string | null;
  readonly quietMode: boolean;
  readonly activePrompt: TownActivePrompt | null;
  readonly activeCaptionText: string | null;
  readonly activeSpeakerId: string | null;
  readonly activeClipId: string | null;
  readonly lockedNotice: string | null;
  readonly familyHouse: FamilyHouseView | null;
  readonly speechListener: SpeechListener;
  readonly speechUnavailableMessage: string | null;
  readonly micFeedbackState: 'right' | 'notYet' | null;
  readonly onPlayClip: (clipId: string) => void;
  readonly onReplayLine: () => void;
  readonly onToggleQuietMode: () => void;
  readonly onWalkAway: () => void;
  readonly onSelectListeningOption: (itemId: string) => void;
  readonly onSelectQuietBubble: (optionId: string) => void;
  readonly onConfirmWrongItem: () => void;
  readonly onRetrySpeaking: () => void;
  readonly onSubmitSpeech: () => Promise<void>;
  readonly onFamilyHouseChoice: (option: HouseChoice) => void;
  readonly onUseHeldItem: () => void;
  readonly onSleepAtBedtime: () => void;
  readonly onReturnToMap: () => void;
  /** A word's meaning opened over the line, or closed again. */
  readonly onWordMeaningOpenChange?: ((open: boolean) => void) | undefined;
}

export function CaptionAndTurnDock({
  pack,
  dictionary,
  phoneVoice,
  roomId,
  quietMode,
  activePrompt,
  activeCaptionText,
  activeSpeakerId,
  activeClipId,
  lockedNotice,
  familyHouse,
  speechUnavailableMessage,
  micFeedbackState,
  onPlayClip,
  onReplayLine,
  onToggleQuietMode,
  onWalkAway,
  onSelectListeningOption,
  onSelectQuietBubble,
  onConfirmWrongItem,
  onRetrySpeaking,
  onSubmitSpeech,
  onFamilyHouseChoice,
  onUseHeldItem,
  onSleepAtBedtime,
  onReturnToMap,
  onWordMeaningOpenChange,
}: CaptionAndTurnDockProps) {
  const [micPhase, setMicPhase] = useState<'ready' | 'listening' | 'thinking'>('ready');
  const [captionWordsBox, setCaptionWordsBox] = useState<HTMLElement | null>(null);
  // A word's meaning opens over the line, where what is held is named: the two never share the
  // spot. What is held (and its Drink or Eat) is back as soon as the meaning closes.
  const [wordMeaningOpen, setWordMeaningOpen] = useState(false);
  useWordMeaningWatch(captionWordsBox, (open) => {
    setWordMeaningOpen(open);
    onWordMeaningOpenChange?.(open);
  });
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  const course: CourseLanguage = useMemo(
    () => ({
      lang: pack.language.code,
      dir: pack.language.direction,
      script: pack.language.script,
    }),
    [pack.language.code, pack.language.direction, pack.language.script],
  );

  const captionText = activeCaptionText ?? activePrompt?.text ?? null;
  const speakerId = activeSpeakerId ?? activePrompt?.speakerId ?? null;
  const speakerName = resolveNpcShortName(pack, speakerId);
  const canReplay = activeClipId !== null || activePrompt?.clipId != null;

  const initialWords = useMemo<readonly CaptionWord[]>(() => {
    if (captionText === null || captionText.trim() === '') return [];
    return buildPackCaptionWords(captionText, {
      pack,
      roomId,
      speakerId,
    });
  }, [captionText, pack, roomId, speakerId]);

  const [captionWords, setCaptionWords] = useState<readonly CaptionWord[]>(initialWords);

  useEffect(() => {
    setCaptionWords(initialWords);
    if (captionText === null || captionText.trim() === '') return;
    let cancelled = false;
    void buildCaptionWords(captionText, {
      pack,
      dictionary,
      roomId,
      speakerId,
    })
      .then((resolved) => {
        if (!cancelled) setCaptionWords(resolved);
      })
      .catch(() => {
        // Keep pack-resolved words if the offline dictionary rejects.
      });
    return () => {
      cancelled = true;
    };
  }, [captionText, pack, dictionary, roomId, speakerId, initialWords]);

  const phoneVoiceReady = phoneVoice.canSpeak(pack.language.recognitionLocale);
  const canReplayCaptionWords = useMemo(() => {
    const tappable = captionWords
      .map((word, index) => ({ word, index }))
      .filter(({ word }) => word.meaning !== undefined);
    if (tappable.length === 0) return false;
    if (phoneVoiceReady) return true;
    return tappable.every(
      ({ word, index }) =>
        resolveWordClipId(pack, word.text, captionText ?? undefined, index) !== null,
    );
  }, [captionText, captionWords, pack, phoneVoiceReady]);

  const isSpeakingTurn =
    (activePrompt?.kind === 'speaking' || familyHouse?.canSpeak === true) &&
    familyHouse?.needsSleep !== true;
  const showSpeakingMic = !quietMode && isSpeakingTurn;

  const effectiveMicState: NocheMicState =
    micPhase !== 'ready'
      ? micPhase
      : micFeedbackState ?? 'ready';

  const handleMicPress = (): void => {
    if (micPhase !== 'ready') return;
    setMicPhase('listening');
    void onSubmitSpeech()
      .catch(() => {
        // Non-fatal mic error handled in parent.
      })
      .finally(() => {
        if (mountedRef.current) setMicPhase('ready');
      });
  };

  const showListeningOptions =
    activePrompt?.kind === 'listening' && activePrompt.options.length > 0;
  const showQuietBubbles =
    activePrompt !== null &&
    activePrompt.allowQuietBubbles &&
    quietMode &&
    activePrompt.options.length > 0 &&
    activePrompt.kind !== 'listening' &&
    activePrompt.kind !== 'wrongItemConfirm';
  const showWrongItemConfirm = activePrompt?.kind === 'wrongItemConfirm';
  const showHouseChoices =
    familyHouse !== null && familyHouse.choices.length > 0 && !familyHouse.needsSleep;
  const showHeldBar =
    familyHouse !== null && familyHouse.heldItemId !== null && !familyHouse.needsSleep;
  const showSleepCard = familyHouse?.needsSleep === true;
  const showQuietExitDock = quietMode && !showQuietBubbles;

  const heldItemLabel =
    familyHouse?.heldItemId != null ? resolveItemLabel(pack, familyHouse.heldItemId) : null;
  const isHeldDrink = familyHouse?.heldLiquidId != null;
  const heldConsumeLabel = isHeldDrink
    ? TOWN_WORDING.drinkActionButton
    : TOWN_WORDING.eatActionSemantic;

  if (
    captionWords.length === 0 &&
    lockedNotice === null &&
    !showSpeakingMic &&
    !showQuietExitDock &&
    !showListeningOptions &&
    !showQuietBubbles &&
    !showWrongItemConfirm &&
    !showHouseChoices &&
    !showHeldBar &&
    !showSleepCard &&
    speechUnavailableMessage === null
  ) {
    return null;
  }

  return (
    <section className="town-dock" aria-label={TOWN_WORDING.dockRegionLabel}>
      {lockedNotice !== null ? (
        <p className={`${typeClass('bodySmall')} town-locked-notice`} role="status">
          {lockedNotice}
        </p>
      ) : null}

      {showHeldBar && heldItemLabel !== null && !wordMeaningOpen ? (
        <div className="town-held-pill" data-testid="town-held-pill">
          <CourseText course={course} type="buttonStrong">
            {heldItemLabel}
          </CourseText>
          {familyHouse.heldCanDrink ? (
            <NochePill
              label={heldConsumeLabel}
              ariaLabel={
                isHeldDrink
                  ? TOWN_WORDING.drinkActionSemantic
                  : TOWN_WORDING.eatActionSemantic
              }
              onPress={onUseHeldItem}
            />
          ) : null}
        </div>
      ) : null}

      {showSleepCard ? (
        <div className="town-sleep-card" data-testid="town-sleep-card">
          <h2 className={`${typeClass('cardTitle')} town-sleep-card__title`}>
            {TOWN_WORDING.bedtimeDoneTitle}
          </h2>
          <p className={`${typeClass('bodySmall')} town-sleep-card__subtitle`}>
            {TOWN_WORDING.bedtimeDoneSubtitle}
          </p>
          <div className="town-sleep-card__actions">
            <NocheNextButton label={TOWN_WORDING.sleepButton} onPress={onSleepAtBedtime} />
            <NocheOutlineButton label={TOWN_WORDING.returnToMapButton} onPress={onReturnToMap} />
          </div>
        </div>
      ) : null}

      {captionWords.length > 0 ? (
        <div
          className="town-caption-card"
          data-speaker={speakerName !== null ? 'true' : 'false'}
          data-testid="town-caption-card"
        >
          <div className="town-caption-card__line">
            {speakerName !== null ? (
              <CourseText course={course} type="labelStrong" className="town-caption-speaker">
                {speakerName}
              </CourseText>
            ) : null}

            <div className="town-caption-card__words" ref={setCaptionWordsBox}>
              <NocheCaption
                course={course}
                words={captionWords}
                size="prompt"
                replayLabel={TOWN_WORDING.wordBubbleReplaySemantic}
                onReplayWord={
                  canReplayCaptionWords
                    ? (index, word) => {
                        const clipId = resolveWordClipId(
                          pack,
                          word.text,
                          captionText ?? undefined,
                          index,
                        );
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
            </div>
          </div>

          <div className="town-caption-card__actions">
            {activePrompt !== null ? (
              <NocheIconButton
                icon="close"
                label={TOWN_WORDING.walkAwayButton}
                onPress={onWalkAway}
              />
            ) : null}
            {canReplay ? (
              <span className="town-caption-replay">
                <NocheIconButton
                  icon="sentenceAgain"
                  label={TOWN_WORDING.replayLineSemantic}
                  onPress={onReplayLine}
                />
              </span>
            ) : null}
          </div>
        </div>
      ) : null}

      {showListeningOptions ? (
        <div className="town-turn-options" role="group" aria-label={TOWN_WORDING.a1ListenQuestion}>
          <p className={`${typeClass('bodySmall')} town-turn-options__prompt`}>
            {TOWN_WORDING.a1ListenQuestion}
          </p>
          <div className="town-turn-options__row">
            {activePrompt.options.map((option) => (
              <NochePill
                key={option.id}
                label={option.label}
                course={course}
                onPress={() => {
                  if (option.itemId !== null) {
                    onSelectListeningOption(option.itemId);
                  }
                }}
              />
            ))}
          </div>
        </div>
      ) : null}

      {showQuietBubbles ? (
        <div className="town-turn-options" data-testid="town-quiet-bubbles">
          <div className="town-turn-options__row">
            {activePrompt.options.map((option) => (
              <NochePill
                key={option.id}
                label={option.label}
                course={course}
                onPress={() => {
                  onSelectQuietBubble(option.id);
                }}
              />
            ))}
            <NochePill
              label={TOWN_WORDING.quietModeLabel}
              leading={<NocheIcon icon="headphones" size={18} />}
              ariaLabel={TOWN_WORDING.quietModeOnSemantic}
              selected={true}
              onPress={onToggleQuietMode}
            />
          </div>
        </div>
      ) : null}

      {showWrongItemConfirm ? (
        <div className="town-turn-options" data-testid="town-wrong-item-confirm">
          <div className="town-turn-options__row">
            {activePrompt.options.map((option, index) => (
              <NocheOutlineButton
                key={option.id}
                label={option.label}
                course={course}
                onPress={index === 0 ? onConfirmWrongItem : onRetrySpeaking}
              />
            ))}
          </div>
        </div>
      ) : null}

      {showHouseChoices ? (
        <div className="town-turn-options" data-testid="town-house-choices">
          <div className="town-turn-options__row">
            {familyHouse.choices.map((option) => (
              <NochePill
                key={option}
                label={
                  option === 'yes'
                    ? TOWN_WORDING.choiceNodSemantic
                    : TOWN_WORDING.choiceDeclineSemantic
                }
                onPress={() => {
                  onFamilyHouseChoice(option);
                }}
              />
            ))}
          </div>
        </div>
      ) : null}

      {speechUnavailableMessage !== null ? (
        <p className={`${typeClass('bodySmall')} town-mic-unavailable`} role="status">
          {speechUnavailableMessage}
        </p>
      ) : null}

      {showSpeakingMic ? (
        <div className="town-mic-wrap" data-testid="town-mic-wrap">
          <div className="town-mic-row">
            <NocheMic
              state={effectiveMicState}
              words={pack.language.micWords}
              course={course}
              onPress={handleMicPress}
            />
            <NochePill
              label={TOWN_WORDING.quietModeLabel}
              leading={<NocheIcon icon="headphones" size={18} />}
              ariaLabel={TOWN_WORDING.quietModeOffSemantic}
              selected={false}
              onPress={onToggleQuietMode}
            />
          </div>
        </div>
      ) : null}

      {showQuietExitDock ? (
        <div className="town-mic-wrap" data-testid="town-quiet-dock">
          <NochePill
            label={TOWN_WORDING.quietModeLabel}
            leading={<NocheIcon icon="headphones" size={18} />}
            ariaLabel={TOWN_WORDING.quietModeOnSemantic}
            selected={true}
            onPress={onToggleQuietMode}
          />
        </div>
      ) : null}
    </section>
  );
}
