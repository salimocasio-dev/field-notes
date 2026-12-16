import type {
  CharacterAppearance, LearningOutcome, LearningOutcomeTownEngine, NeedArea, Skill, Subscribable, TownActivePrompt,
  TownCommand, TownEngine, TownEvent, TownItem, TownNpc, TownPlan, TownSave, TownSnapshot,
} from '@coqui/contracts';
import {
  TownChallenges, type ListeningChallengeInput, type QuietBubblePromptInput, type SpeakingChallengeInput,
} from './challenges';
import type { TownDailyState, TownNeedReport } from './daily';
import { TownEncounters, WorldDialogue } from './encounters';
import { WRONG_ITEM_CONFIRM_OPTION_ID, WRONG_ITEM_RETRY_OPTION_ID } from './interaction';
import { FamilyHouseSession, type FamilyHouseView } from './family-house-session';
import type { FamilyHouseInput } from './family-house';
import { a1StageExamHandoff, mayMoveOut, moveOut, type A1StageExamHandoff, type TownMoveOut } from './graduation';
import { LearningOutcomes } from './learning';
import { TownNavigation, type CompleteStopInput, type SchedulePlanInput } from './navigation';
import { exportTownSave, loadTownSave } from './save';
import { isA1GraduationReady, normalizeSituationId, type TownA1Stage, type TownRoomCastMember } from './unlocks';
import {
  copyAppearance, inventoryChanged, noOp, WorldState,
  type Command, type DayAdvanced, type PlanResolved, type TownWorldEngineOptions,
} from './world-state';

export interface PayExpenseInput {
  readonly expenseId: string;
  readonly amount: number;
  readonly clearedNeedArea?: NeedArea | null;
  readonly advanceTownClock?: boolean;
}

// town_world_engine.dart: synchronous commands and state, with broadcast subscriptions.
export class TownWorldEngine implements TownEngine, LearningOutcomeTownEngine {
  readonly #world: WorldState;
  readonly #learning: LearningOutcomes;
  readonly #navigation: TownNavigation;
  readonly #challenges: TownChallenges;
  readonly #encounters: TownEncounters;
  readonly #house: FamilyHouseSession | null;
  readonly #unsubscribeProgress: () => void;

  constructor(options: TownWorldEngineOptions) {
    const world = new WorldState(options);
    this.#world = world;
    const dialogue = new WorldDialogue(world);
    this.#learning = new LearningOutcomes(world);
    this.#navigation = new TownNavigation(world, this.#learning);
    this.#challenges = new TownChallenges(world, this.#navigation, dialogue, this.#learning);
    this.#encounters = new TownEncounters(world, this.#navigation, this.#challenges, dialogue);
    this.#house = options.familyHouse === undefined ? null
      : new FamilyHouseSession(world, options.familyHouse, this.#navigation, this.#learning);
    if (options.initialSave !== undefined) {
      loadTownSave(world, this.#navigation, options.initialSave, false);
      this.#house?.reload();
    }
    this.#unsubscribeProgress = world.progress.changes.subscribe(() => { world.refresh(true, false); });
  }

  get state(): TownSnapshot { return this.#world.snapshot; }
  get changes(): Subscribable<TownSnapshot> { return this.#world.changes; }
  get events(): Subscribable<TownEvent> { return this.#world.events; }
  get homeBuildingId(): string { return this.#world.homeBuildingId; }
  get activeHomeBuildingId(): string { return this.#world.activeHomeBuildingId; }
  get roomCast(): readonly TownRoomCastMember[] { return this.#world.currentRoomCast; }
  get lastResolvedPlans(): readonly PlanResolved[] { return Object.freeze([...this.#world.lastResolvedPlans]); }
  get armedQuietBubbleOptionId(): string | null { return this.#world.armedQuietBubbleOptionId; }
  get slumpLevel(): number { return this.#world.slumpLevel; }
  get normalDailyNeedTarget(): number { return this.#world.normalDailyNeedTarget; }
  get lastRealDayUtc(): string { return this.#world.lastRealDayUtc; }
  get stopsCompletedInTownDay(): number { return this.#world.stopsCompletedInTownDay; }
  get needsClearedToday(): number { return this.#world.needsClearedToday; }
  get newWordsMetToday(): number { return this.#world.newWordsMetToday; }
  get bingeImmunityActive(): boolean { return this.#world.bingeImmunityActive; }
  get dailyNeedsMet(): boolean { return this.#world.dailyNeedsMet; }
  get dailyState(): TownDailyState { return this.#world.dailyState; }
  get lifeStage(): WorldState['lifeStage'] { return this.#world.lifeStage; }
  get movedOut(): boolean { return this.#world.movedOut; }
  get isA1KidMode(): boolean { return this.#world.isA1KidMode; }
  get a1Stages(): readonly TownA1Stage[] { return this.#world.a1Stages; }
  get unlockedA1Stages(): ReadonlySet<string> { return this.#world.unlockedA1Stages; }
  get a1Stage(): string | null { return this.#world.a1Stage; }
  get isA1GraduationReady(): boolean { return isA1GraduationReady(this.#world.pack, this.#world.progress); }
  get a1ExamHandoff(): A1StageExamHandoff | null { return a1StageExamHandoff(this.#world); }
  get canMoveOut(): boolean { return mayMoveOut(this.#world, this.exportSave()); }

  completeMoveOut(appearance?: CharacterAppearance): TownMoveOut | null {
    const world = this.#world;
    if (!moveOut(world, this.exportSave(), appearance) || world.currentRoomId === null) return null;
    this.#house?.reload();
    world.refresh();
    return { kind: 'movedOut', buildingId: world.currentBuildingId, roomId: world.currentRoomId, save: this.exportSave() };
  }

  get familyHouse(): FamilyHouseView | null { return this.#house?.view() ?? null; }

  dispatchFamilyHouse(cue: object, input: FamilyHouseInput): boolean {
    return this.#house?.apply(cue, input) ?? false;
  }

  setFamilyHouseSpeechAvailable(available: boolean): void { this.#house?.setSpeechAvailable(available); }

  commitFamilyHouseSleep(cue: object): TownEvent | null { return this.#house?.sleep(cue) ?? null; }

  get companionNpc(): TownNpc | null { return this.#world.companionNpc; }
  get pendingA1ExtraIntroIds(): readonly string[] { return Object.freeze([...this.#world.a1ExtraIntroQueue]); }
  get unlockedSituations(): ReadonlySet<string> { return this.#world.unlockedSituations; }
  get activeHomeCapabilities(): ReadonlySet<string> { return this.#world.activeHomeCapabilities; }

  isQuietBubbleArmed(id: string): boolean { return this.armedQuietBubbleOptionId === id; }
  isA1StageUnlocked(id: string): boolean { return this.unlockedA1Stages.has(id.trim()); }
  hasHomeCapability(capability: string): boolean { return this.activeHomeCapabilities.has(capability); }
  isBuildingUnlocked(id: string): boolean { return this.#world.unlockedBuildingIds.has(id); }
  isItemUnlocked(id: string): boolean { return this.#world.isItemUnlocked(id); }
  isSituationUnlocked(id: string): boolean { return this.unlockedSituations.has(normalizeSituationId(id)); }
  isItemEligibleForSpeaking(id: string): boolean { return this.#world.isItemEligibleForSpeaking(id); }
  eligibleSkillsFor(id: string): ReadonlySet<Skill> { return this.#world.eligibleSkillsFor(id); }
  priceOf(id: string): number { return this.#world.economy.priceFor(id); }
  inspectNeeds(): TownNeedReport { return this.#world.inspectNeeds(); }
  syncClock(): DayAdvanced | null { return this.#navigation.syncClock(); }
  setQuietMode(enabled: boolean): void {
    if (enabled === this.#world.quietMode) return;
    const current = this.familyHouse;
    if (enabled && current?.canSpeak === true) this.dispatchFamilyHouse(current.cue, { kind: 'speechUnavailable' });
    this.#challenges.setQuietMode(enabled);
    this.#house?.onQuietModeChanged();
  }

  startListeningChallenge(input: ListeningChallengeInput): TownActivePrompt {
    return this.#challenges.startListeningChallenge(input);
  }

  startSpeakingChallenge(input: SpeakingChallengeInput): TownActivePrompt {
    return this.#challenges.startSpeakingChallenge(input);
  }

  startQuietBubblePrompt(input: QuietBubblePromptInput): TownActivePrompt | null {
    return this.#challenges.startQuietBubblePrompt(input);
  }

  startA1SessionRecheckPrompt(speakerId?: string): TownActivePrompt | null {
    return this.#encounters.startA1SessionRecheckPrompt(speakerId);
  }

  submitA1SessionRecheck(prompt: TownActivePrompt, itemId: string): TownEvent {
    if (this.#world.activePrompt !== prompt || this.#world.activeChallenge?.isSessionRecheck !== true) {
      return noOp('stale_session_recheck');
    }
    return this.dispatch({ type: 'submitListeningPick', itemId });
  }

  startA1DuePrompt(speakerId?: string, includeSessionRecheck = true): TownActivePrompt | null {
    return this.#encounters.startA1DuePrompt(speakerId, includeSessionRecheck);
  }

  nextA1ExtraIntroBatch(maxBatchSize?: number): readonly TownItem[] {
    return this.#encounters.nextA1ExtraIntroBatch(maxBatchSize);
  }

  startA1ExtraIntroPrompt(speakerId?: string, maxBatchSize?: number): TownActivePrompt | null {
    return this.#encounters.startA1ExtraIntroPrompt(speakerId, maxBatchSize);
  }

  confirmWrongSpokenItem(): TownEvent { return this.respondToWrongItem(WRONG_ITEM_CONFIRM_OPTION_ID); }
  retrySpeakingPrompt(): TownEvent { return this.respondToWrongItem(WRONG_ITEM_RETRY_OPTION_ID); }

  private respondToWrongItem(itemId: string): TownEvent {
    if (this.state.activePrompt?.kind === 'wrongItemConfirm') return this.dispatch({ type: 'submitListeningPick', itemId });
    const event = noOp('no_wrong_item_confirm');
    this.#world.events.emit(event);
    return event;
  }

  schedulePlan(input: SchedulePlanInput): TownPlan {
    this.#world.armedBedTouchAreaId = null;
    return this.#navigation.schedulePlan(input);
  }

  resolvePlans(): readonly PlanResolved[] { return this.#navigation.resolvePlans(); }
  completeStop(input: CompleteStopInput = {}): DayAdvanced {
    this.#world.armedBedTouchAreaId = null;
    return this.#navigation.completeStop(input);
  }

  recordLearningOutcome(outcome: LearningOutcome): boolean {
    this.#navigation.syncClock({ deferSameTimestampRefresh: true });
    const accepted = this.#learning.recordExternal(outcome);
    if (accepted) {
      this.#world.armedBedTouchAreaId = null;
      this.#world.refresh();
    }
    return accepted;
  }

  recordWordMet(wordId: string): void {
    this.#navigation.syncClock({ deferSameTimestampRefresh: true });
    this.#learning.recordWordMet(wordId);
    this.#world.refresh(true, false);
  }

  payExpense(input: PayExpenseInput): TownEvent {
    const world = this.#world;
    world.armedBedTouchAreaId = null;
    const passOut = this.#navigation.syncClock({ deferSameTimestampRefresh: true });
    if (passOut !== null) return passOut;
    const { expenseId, amount, clearedNeedArea = null, advanceTownClock = true } = input;
    if (!Number.isSafeInteger(amount) || amount <= 0) return noOp('invalid_amount');
    if (world.paidExpenses.includes(expenseId)) return noOp('already_paid');
    if (world.money < amount) return noOp('insufficient_funds');
    world.money -= amount;
    world.paidExpenses.push(expenseId);
    if (clearedNeedArea !== null) world.creditNeedClearedIfActive(clearedNeedArea);
    if (advanceTownClock) this.#navigation.advanceStopClock();
    world.recordStreakDayIfMet();
    world.refresh();
    return inventoryChanged(expenseId, world.money);
  }

  dispatch(command: TownCommand): TownEvent {
    const world = this.#world;
    if (command.type !== 'tapObject') world.armedBedTouchAreaId = null;
    const passOut = this.#navigation.syncClock({ deferSameTimestampRefresh: true });
    if (passOut !== null && command.type === 'setQuietMode') this.setQuietMode(command.enabled);
    const event = passOut ?? this.handleCommand(command);
    world.events.emit(event);
    return event;
  }

  private handleCommand(cmd: TownCommand): TownEvent {
    if (this.#house?.active === true &&
        ['tapObject', 'tapPerson', 'travelTo', 'sleepAtHome', 'submitSpeech', 'submitQuietBubble'].includes(cmd.type)) {
      return noOp('family_house_action_requires_cue');
    }
    switch (cmd.type) {
      case 'travelTo': return this.#navigation.travel(cmd);
      case 'sleepAtHome': return this.#navigation.sleep();
      case 'buyItem': return this.buyItem(cmd);
      case 'placeHomeItem': return this.placeItem(cmd);
      case 'updateAppearance': return this.updateAppearance(cmd);
      case 'walkAway': return this.#challenges.walkAway();
      case 'repeatPrompt': return this.#challenges.repeatPrompt();
      case 'tapObject': return this.#encounters.tapObject(cmd);
      case 'tapPerson': return this.#encounters.tapPerson(cmd.npcId);
      case 'submitListeningPick': return this.#challenges.submitListeningPick(cmd.itemId);
      case 'submitSpeech': return this.#challenges.submitSpeech(cmd);
      case 'submitQuietBubble': return this.#challenges.submitQuietBubble(cmd.optionId);
      case 'setQuietMode':
        this.setQuietMode(cmd.enabled);
        return noOp(cmd.enabled ? 'quiet_mode_on' : 'quiet_mode_off');
      case 'completeStop': return this.completeStop(cmd);
      case 'payExpense': return cmd.expenseId.trim() ? this.payExpense(cmd) : noOp('blank_expense_id');
      case 'schedulePlan': return this.#navigation.handleSchedulePlan(cmd);
    }
  }

  private buyItem({ itemId, count }: Command<'buyItem'>): TownEvent {
    const world = this.#world;
    if (!Number.isSafeInteger(count) || count <= 0) return noOp('invalid_count');
    const item = world.pack.items[itemId];
    if (item === undefined || !Object.hasOwn(world.pack.items, itemId)) return noOp('unknown_item');
    if (!world.isItemUnlocked(itemId)) return noOp('item_locked');
    const homeItem = world.economy.isHomeItem(item);
    if (homeItem && count !== 1) return noOp('invalid_count');
    if (homeItem && world.ownedHomeItems.includes(itemId)) return noOp('already_owned');
    if (world.dailyState.shopStock[world.currentBuildingId]?.includes(itemId) !== true) return noOp('out_of_stock');
    const totalCost = this.priceOf(itemId) * count;
    if (world.money < totalCost) return noOp('insufficient_funds');
    world.money -= totalCost;
    if (homeItem) {
      world.ownedHomeItems.push(itemId);
      world.homeItemStates[itemId] ??= false;
    } else {
      world.purchasedConsumables[itemId] = (world.purchasedConsumables[itemId] ?? 0) + count;
    }
    this.#challenges.confirmWrongItemPurchase(itemId);
    world.refresh();
    return inventoryChanged(itemId, world.money);
  }

  private placeItem({ itemId, spotId }: Command<'placeHomeItem'>): TownEvent {
    const world = this.#world;
    if (world.currentBuildingId !== world.activeHomeBuildingId) return noOp('not_at_home');
    if (!world.ownedHomeItems.includes(itemId)) return noOp('item_not_owned');
    const spots = world.room?.spots;
    if (spotId !== null && spots !== undefined && Object.keys(spots).length > 0 && !Object.hasOwn(spots, spotId)) {
      return noOp('unknown_spot');
    }
    world.homeItemStates[itemId] = true;
    world.placedHomeItemSpots[itemId] = spotId ?? '';
    world.refresh();
    return inventoryChanged(itemId, world.money, true, spotId);
  }

  private updateAppearance({ appearance }: Command<'updateAppearance'>): TownEvent {
    const world = this.#world;
    if (appearance.gearIds.some((id) => Object.hasOwn(world.pack.items, id) && !world.isItemUnlocked(id))) {
      return noOp('gear_locked');
    }
    world.appearance = copyAppearance(appearance);
    world.refresh();
    return { type: 'townAppearanceUpdatedEvent', appearance: world.appearance };
  }

  exportSave(): TownSave { return exportTownSave(this.#world); }
  loadSave(save: TownSave): void {
    loadTownSave(this.#world, this.#navigation, save, true);
    this.#house?.reload();
  }

  dispose(): void {
    this.#unsubscribeProgress();
    this.#world.changes.close();
    this.#world.events.close();
  }
}
