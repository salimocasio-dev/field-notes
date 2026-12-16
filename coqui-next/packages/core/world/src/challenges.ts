import {
  makeTownActivePrompt, type TownActivePrompt, type TownEvent, type TownItem, type TownPromptOption,
} from '@coqui/contracts';
import type { WorldDialogue } from './encounters';
import {
  assertGradedLineMaxOneDueWord, assertRuleMaxOneDueWord, buildListeningOptions, clipIdForItem,
  displayLabelForItem, matchTopOneSpeech, MAX_QUIET_BUBBLE_CHOICES, MIN_QUIET_BUBBLE_CHOICES,
  playableClip, WRONG_ITEM_CONFIRM_OPTION_ID, WRONG_ITEM_RETRY_OPTION_ID, type GradedLineInput,
} from './interaction';
import type { LearningOutcomes } from './learning';
import type { TownNavigation } from './navigation';
import { itemUnlocked } from './unlocks';
import { noOp, type ActiveChallenge, type Command, type WorldState } from './world-state';

interface ChallengeInput extends GradedLineInput {
  readonly targetWordId: string;
  readonly speakerId?: string | null;
  readonly promptText?: string | null;
  readonly clipId?: string | null;
}

export interface ListeningChallengeInput extends ChallengeInput {
  readonly optionItemIds?: readonly string[];
  readonly choiceCount?: number;
  readonly correctionClipId?: string | null;
}

export interface SpeakingChallengeInput extends ChallengeInput {
  readonly sceneItemIds?: readonly string[];
  readonly acceptedPhrases?: Iterable<string>;
}

export interface QuietBubblePromptInput {
  readonly speakerId: string;
  readonly promptText: string;
  readonly options: readonly TownPromptOption[];
  readonly clipId?: string | null;
}

type SpeechOutcome = Extract<TownEvent, { type: 'townSpeechOutcomeEvent' }>;

function freezePrompt(prompt: TownActivePrompt): TownActivePrompt {
  return Object.freeze({ ...prompt, options: Object.freeze(prompt.options.map((option) => Object.freeze({ ...option }))) });
}

// town_challenge_handler.dart
export class TownChallenges {
  constructor(
    private readonly world: WorldState, private readonly navigation: TownNavigation,
    private readonly dialogue: WorldDialogue, private readonly learning: LearningOutcomes,
  ) {}

  setQuietMode(enabled: boolean): void {
    const world = this.world;
    world.armedBedTouchAreaId = null;
    if (world.quietMode === enabled) return;
    world.quietMode = enabled;
    const kind = world.activePrompt?.kind;
    if ((enabled && (kind === 'speaking' || kind === 'wrongItemConfirm')) || (!enabled && kind === 'quietChoice')) {
      world.clearPrompt();
    }
    world.refresh();
  }

  startListeningChallenge(input: ListeningChallengeInput & { readonly isIntroOnly?: boolean; readonly isSessionRecheck?: boolean }): TownActivePrompt {
    const world = this.world;
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    assertGradedLineMaxOneDueWord(world.pack, world.progress, world.clock.nowMs(), input);
    const a1Unlocked = world.learnerLevel === 'a1' && world.a1Stages.length > 0 ? world.unlockedA1Stages : null;
    const choices = buildListeningOptions(world.pack, world.rng, {
      targetWordId: input.targetWordId, currentRoomId: world.currentRoomId,
      explicitOptionItemIds: input.optionItemIds,
      desiredCount: input.choiceCount ?? world.interactions.values.defaultListeningChoiceCount,
      isItemAllowed: a1Unlocked === null ? undefined : (item) => itemUnlocked(item, 'a1', new Set(), a1Unlocked),
    });
    return this.activate('listening', input, choices, choices.flatMap(({ itemId }) => itemId === null ? [] : [itemId]));
  }

  startSpeakingChallenge(input: SpeakingChallengeInput): TownActivePrompt {
    const world = this.world;
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    const stableInput = {
      ...input, lineWordIds: [...input.lineWordIds ?? []], dueWordIds: [...input.dueWordIds ?? []],
    };
    assertGradedLineMaxOneDueWord(world.pack, world.progress, world.clock.nowMs(), stableInput);
    if (world.quietMode) return this.startListeningChallenge(stableInput);

    const scene = input.sceneItemIds ?? [...new Set([
      ...world.room?.touchAreas.flatMap(({ itemId }) => itemId ? [itemId] : []) ?? [],
      ...world.dailyState.shopStock[world.currentBuildingId] ?? [],
    ])].sort();
    return this.activate('speaking', stableInput, [], scene);
  }

  startQuietBubblePrompt(input: QuietBubblePromptInput): TownActivePrompt | null {
    const world = this.world;
    this.navigation.syncClock();
    if (input.options.length < MIN_QUIET_BUBBLE_CHOICES || input.options.length > MAX_QUIET_BUBBLE_CHOICES ||
        input.options.some((option) => !option.label.trim())) {
      throw new RangeError('Quiet-mode reply prompts require 2–3 non-empty options.');
    }
    if (!world.quietMode || world.learnerLevel === 'a1') return null;
    world.armedBedTouchAreaId = null;
    world.clearPrompt();
    const prompt = freezePrompt(makeTownActivePrompt({
      kind: 'quietChoice', speakerId: input.speakerId, text: input.promptText,
      clipId: playableClip(world.pack, input.clipId),
      options: input.options.map((option) => ({ ...option, clipId: playableClip(world.pack, option.clipId) })),
      allowQuietBubbles: true,
    }));
    world.activePrompt = prompt;
    world.refresh();
    return prompt;
  }

  private activate(
    kind: 'listening' | 'speaking',
    input: ChallengeInput & Pick<ListeningChallengeInput, 'correctionClipId'> &
      Pick<SpeakingChallengeInput, 'acceptedPhrases'> & { readonly isIntroOnly?: boolean; readonly isSessionRecheck?: boolean },
    options: readonly TownPromptOption[], sceneItemIds: readonly string[],
  ): TownActivePrompt {
    const world = this.world;
    const { targetWordId, speakerId = null } = input;
    const item = world.pack.items[targetWordId];
    const scope = { speaker: speakerId, item, promptKind: kind };
    const rule = input.rule ?? this.dialogue.select('prompt', scope) ??
      this.dialogue.select(kind === 'speaking' ? 'speak_prompt' : 'listen_prompt', scope);
    if (rule !== null && input.rule == null) assertRuleMaxOneDueWord(rule);
    const text = input.promptText ??
      (rule === null ? displayLabelForItem(world.pack, targetWordId) : this.dialogue.render(rule, speakerId, item));
    const itemClip = clipIdForItem(world.pack, targetWordId);
    const clipId = playableClip(world.pack, input.clipId) ?? playableClip(world.pack, rule?.clipId) ?? itemClip;
    const prompt = freezePrompt(makeTownActivePrompt({ kind, text, clipId, speakerId, dueWordId: targetWordId, options }));
    this.dialogue.apply(rule);
    world.armedBedTouchAreaId = null;
    world.armedQuietBubbleOptionId = null;
    world.activePrompt = prompt;
    world.activeChallenge = {
      targetWordId, sceneItemIds: [...sceneItemIds], acceptedPhrases: [...input.acceptedPhrases ?? []],
      speakingPromptText: text, speakingClipId: clipId, speakerId,
      correctionClipId: playableClip(world.pack, input.correctionClipId) ?? itemClip, ruleId: rule?.id ?? null,
      isIntroOnly: input.isIntroOnly ?? false, isSessionRecheck: input.isSessionRecheck ?? false, pendingWrongItemId: null, pendingWrongSpokenText: null,
    };
    world.refresh();
    return prompt;
  }

  walkAway(): TownEvent {
    const world = this.world;
    if (world.activePrompt !== null || world.activeChallenge !== null || world.armedQuietBubbleOptionId !== null) {
      world.clearPrompt();
      world.refresh();
    }
    return noOp('walked_away');
  }

  repeatPrompt(): TownEvent {
    const { activePrompt: prompt, activeChallenge } = this.world;
    return prompt === null ? noOp('no_active_prompt') : {
      type: 'townDialogueEvent', speakerId: prompt.speakerId ?? 'narrator', text: prompt.text,
      clipId: prompt.clipId, ruleId: activeChallenge?.ruleId ?? null, dueWordId: prompt.dueWordId,
    };
  }

  submitListeningPick(id: string): TownEvent {
    const world = this.world;
    const { activePrompt: prompt, activeChallenge: challenge } = world;
    if (prompt?.kind === 'wrongItemConfirm' && challenge !== null) {
      if (id === WRONG_ITEM_RETRY_OPTION_ID) {
        world.activePrompt = freezePrompt(makeTownActivePrompt({
          kind: 'speaking', speakerId: challenge.speakerId ?? prompt.speakerId,
          text: challenge.speakingPromptText, clipId: challenge.speakingClipId, dueWordId: challenge.targetWordId,
        }));
        challenge.pendingWrongItemId = null;
        challenge.pendingWrongSpokenText = null;
        world.refresh();
        return this.repeatPrompt();
      }
      if (id === WRONG_ITEM_CONFIRM_OPTION_ID || id === challenge.pendingWrongItemId) {
        const outcome = this.completeWrongItemMiss(challenge, prompt.speakerId);
        world.refresh();
        return outcome;
      }
      return noOp('invalid_option');
    }

    if (prompt?.kind !== 'listening' || challenge === null) return noOp('no_listening_prompt');
    const option = prompt.options.find((option) => option.itemId === id || option.id === id);
    if (option === undefined) return noOp('invalid_option');
    const pickedItemId = option.itemId ?? option.id;
    const { targetWordId } = challenge;
    const correct = pickedItemId === targetWordId;
    if (correct || !challenge.isSessionRecheck) this.learning.recordChallenge(challenge, 'ear', correct);
    if (correct) world.clearPrompt();
    world.refresh();
    return {
      type: 'townListeningOutcomeEvent', targetWordId, pickedItemId, correct,
      correctionClipId: correct ? null : challenge.correctionClipId ?? clipIdForItem(world.pack, targetWordId),
    };
  }

  submitSpeech(cmd: Command<'submitSpeech'>): TownEvent {
    const world = this.world;
    if (world.quietMode) return noOp('quiet_mode_no_speaking');
    const { activePrompt: prompt, activeChallenge: challenge, pack, progress } = world;
    if (challenge === null || (prompt?.kind !== 'speaking' && prompt?.kind !== 'wrongItemConfirm')) {
      return noOp('no_speaking_prompt');
    }
    const { targetWordId, sceneItemIds, acceptedPhrases } = challenge;
    const { minSpeechConfidence, wrongItemSignKey, retryOptionSignKey, unrecognizedSignKey } = world.interactions.values;
    const match = matchTopOneSpeech(pack, {
      result: cmd.result, targetWordId, sceneItemIds, acceptedPhrases, progress, minConfidence: minSpeechConfidence,
    });
    if (match.kind === 'accepted') {
      this.learning.recordChallenge(challenge, 'mouth', true);
      world.clearPrompt();
      world.refresh();
      return this.speechOutcome('speech_accepted', prompt.speakerId, pack.items[targetWordId], {
        targetWordId, kind: 'accepted', matchedItemId: targetWordId, spokenText: match.spokenText,
        responseText: pack.language.micWords.right, clipId: clipIdForItem(pack, targetWordId),
      });
    }
    const wrongId = match.matchedItemId;
    if (match.kind === 'wrongValidItem' && wrongId !== null) {
      const label = displayLabelForItem(pack, wrongId);
      const clipId = clipIdForItem(pack, wrongId);
      const outcome = this.speechOutcome('wrong_item', prompt.speakerId, pack.items[wrongId], {
        targetWordId, kind: 'wrongValidItem', matchedItemId: wrongId, spokenText: match.spokenText,
        responseText: pack.signs[wrongItemSignKey] ?? label, clipId,
      });
      challenge.pendingWrongItemId = wrongId;
      challenge.pendingWrongSpokenText = match.spokenText;
      world.activePrompt = freezePrompt(makeTownActivePrompt({
        kind: 'wrongItemConfirm', speakerId: prompt.speakerId, dueWordId: targetWordId,
        text: outcome.responseText ?? label, clipId: outcome.clipId,
        options: [
          { id: WRONG_ITEM_CONFIRM_OPTION_ID, label, clipId, itemId: wrongId },
          { id: WRONG_ITEM_RETRY_OPTION_ID, label: pack.signs[retryOptionSignKey] ?? pack.language.micWords.notYet,
            clipId: null, itemId: null },
        ],
      }));
      world.refresh();
      return outcome;
    }
    return this.speechOutcome('unrecognized', prompt.speakerId, pack.items[targetWordId], {
      targetWordId, kind: 'unrecognized', matchedItemId: null, spokenText: match.spokenText,
      responseText: pack.signs[unrecognizedSignKey] ?? pack.language.micWords.notYet, clipId: null,
    });
  }

  submitQuietBubble(id: string): TownEvent {
    const world = this.world;
    if (world.learnerLevel === 'a1') return noOp('bubbles_forbidden_at_a1');
    if (!world.quietMode) return noOp('quiet_mode_inactive');
    const prompt = world.activePrompt;
    if (prompt?.kind !== 'quietChoice' || !prompt.allowQuietBubbles) return noOp('no_quiet_prompt');
    const option = prompt.options.find((option) => option.id === id);
    if (option === undefined) return noOp('invalid_option');
    if (world.armedQuietBubbleOptionId === option.id) {
      world.clearPrompt();
      world.refresh();
    } else {
      world.armedQuietBubbleOptionId = option.id;
    }
    return { type: 'townQuietReplyEvent', optionId: option.id, text: option.label, clipId: option.clipId };
  }

  confirmWrongItemPurchase(id: string): void {
    const world = this.world;
    const { activePrompt: prompt, activeChallenge: challenge } = world;
    if (prompt?.kind === 'wrongItemConfirm' && challenge !== null && id === challenge.pendingWrongItemId) {
      world.events.emit(this.completeWrongItemMiss(challenge, prompt.speakerId));
    }
  }

  private completeWrongItemMiss(challenge: ActiveChallenge, speaker: string | null): SpeechOutcome {
    const { pack, interactions } = this.world;
    const { targetWordId, pendingWrongItemId: id, pendingWrongSpokenText: spokenText } = challenge;
    this.learning.recordChallenge(challenge, 'mouth', false);
    this.world.clearPrompt();
    return this.speechOutcome('speech_missed', speaker, id === null ? undefined : pack.items[id], {
      targetWordId, kind: 'missed', matchedItemId: id, spokenText,
      responseText: pack.signs[interactions.values.confirmWrongOptionSignKey] ??
        (id === null ? null : displayLabelForItem(pack, id)),
      clipId: id === null ? null : clipIdForItem(pack, id),
    });
  }

  private speechOutcome(
    event: string, speaker: string | null, item: TownItem | undefined, fallback: Omit<SpeechOutcome, 'type'>,
  ): SpeechOutcome {
    const rule = this.dialogue.select(event, {
      speaker, item, promptKind: fallback.kind === 'wrongValidItem' ? 'wrongItemConfirm' : null,
    });
    this.dialogue.apply(rule);
    return {
      type: 'townSpeechOutcomeEvent', ...fallback,
      responseText: rule === null ? fallback.responseText : this.dialogue.render(rule, speaker, item),
      clipId: playableClip(this.world.pack, rule?.clipId) ?? fallback.clipId,
    };
  }
}
