import type {
  CharacterAppearance, LearningOutcome, LearningOutcomeTownEngine, NeedArea, Skill, Subscribable, TownActivePrompt,
  TownActionEvent, TownActionRequest, TownCommand, TownEngine, TownEvent, TownItem, TownNpc, TownPlan, TownSave, TownSnapshot,
} from '@coqui/contracts';
import {
  TownChallenges, type ListeningChallengeInput, type QuietBubblePromptInput, type SpeakingChallengeInput,
} from './challenges';
import { ownValue } from './data';
import type { TownDailyState, TownNeedReport } from './daily';
import { TownEncounters, WorldDialogue } from './encounters';
import { WRONG_ITEM_CONFIRM_OPTION_ID, WRONG_ITEM_RETRY_OPTION_ID } from './interaction';
import { FamilyHouseSession, type FamilyHouseView } from './family-house-session';
import type { FamilyHouseInput } from './family-house';
import { a1StageExamHandoff, mayMoveOut, moveOut, type A1StageExamHandoff, type TownMoveOut } from './graduation';
import { TownKernel } from './kernel';
import { LearningOutcomes } from './learning';
import { TownNavigation, type CompleteStopInput, type SchedulePlanInput } from './navigation';
import { captureMulberry32, restoreMulberry32 } from './random-streams';
import { exportTownSave, loadTownSave } from './save';
import { isA1GraduationReady, normalizeSituationId, type TownA1Stage, type TownRoomCastMember } from './unlocks';
import {
  captureWorldState, TOWN_WORLD_CHECKPOINT_VERSION, type TownWorldCheckpoint, type TownWorldCheckpointOptions,
} from './world-checkpoint';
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

const RESTORE = Symbol('Town world checkpoint');
type EngineInit = TownWorldEngineOptions & { readonly [RESTORE]?: TownWorldCheckpoint };
type WorldCommand = TownCommand | ({ readonly type: 'completeStop' } & CompleteStopInput);

const isNonnegativeInteger = (value: number): boolean => Number.isSafeInteger(value) && value >= 0;

// town_world_engine.dart: synchronous commands and state, with broadcast subscriptions.
export class TownWorldEngine implements TownEngine, LearningOutcomeTownEngine {
  readonly #world: WorldState;
  readonly #kernel: TownKernel;
  readonly #learning: LearningOutcomes;
  readonly #navigation: TownNavigation;
  readonly #challenges: TownChallenges;
  readonly #encounters: TownEncounters;
  readonly #house: FamilyHouseSession | null;
  readonly #unsubscribeProgress: () => void;

  constructor(options: TownWorldEngineOptions);
  constructor(options: EngineInit) {
    const checkpoint = options[RESTORE];
    const world = new WorldState(options, checkpoint?.world);
    this.#kernel = new TownKernel(() => { world.refresh(true, false); }, checkpoint?.kernel);
    this.#world = world;
    const dialogue = new WorldDialogue(world);
    this.#learning = new LearningOutcomes(world);
    this.#navigation = new TownNavigation(world, this.#learning);
    this.#challenges = new TownChallenges(world, this.#navigation, dialogue, this.#learning);
    this.#encounters = new TownEncounters(world, this.#navigation, this.#challenges, dialogue);
    this.#house = options.familyHouse === undefined ? null
      : new FamilyHouseSession(world, options.familyHouse, this.#navigation, this.#learning);
    this.#kernel.write(() => {
      if (checkpoint !== undefined) {
        this.#learning.restoreActiveChallengeConsumed(checkpoint.activeChallengeConsumed);
        if (checkpoint.familyHouse !== null) this.#house?.restoreCheckpoint(checkpoint.familyHouse);
      } else if (options.initialSave !== undefined) {
        loadTownSave(world, this.#navigation, options.initialSave, false);
        this.#house?.reload();
      }
    });
    this.#unsubscribeProgress = world.progress.changes.subscribe(() => { this.#kernel.onProgressChanged(); });
  }

  static fromCheckpoint(checkpoint: TownWorldCheckpoint, options: TownWorldCheckpointOptions): TownWorldEngine {
    const { version }: { readonly version: number } = checkpoint;
    if (version !== TOWN_WORLD_CHECKPOINT_VERSION) throw new TypeError('Unsupported Town checkpoint version.');
    if (options.clock.nowMs() !== checkpoint.nowMs) throw new RangeError('Town checkpoint clock mismatch.');
    if (options.progress.export() !== checkpoint.progressExport) throw new TypeError('Town checkpoint progress mismatch.');
    if ((options.familyHouse === undefined) !== (checkpoint.familyHouse === null)) {
      throw new TypeError('Town checkpoint Family House configuration mismatch.');
    }
    const init: EngineInit = {
      ...options, rng: restoreMulberry32(checkpoint.rng.seed, checkpoint.rng.draws), [RESTORE]: checkpoint,
    };
    return new TownWorldEngine(init);
  }

  captureCheckpoint(): TownWorldCheckpoint {
    return this.#kernel.write(() => {
      const world = this.#world;
      const rng = captureMulberry32(world.rng);
      const nowMs = world.clock.nowMs();
      if (!Number.isFinite(nowMs)) throw new RangeError('Town checkpoint clock must be finite.');
      return {
        version: TOWN_WORLD_CHECKPOINT_VERSION,
        nowMs,
        progressExport: world.progress.export(),
        rng,
        kernel: this.#kernel.checkpoint(),
        world: captureWorldState(world),
        activeChallengeConsumed: this.#learning.isActiveChallengeConsumed(),
        familyHouse: this.#house?.checkpoint() ?? null,
      };
    });
  }

  openAction(request: TownActionRequest) { return this.#kernel.openAction(request); }
  admitAction(event: TownActionEvent) { return this.#kernel.admitAction(event); }
  actionStatus(actionId: string) { return this.#kernel.actionStatus(actionId); }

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
  get canMoveOut(): boolean {
    return this.#kernel.write(() => mayMoveOut(this.#world, exportTownSave(this.#world)));
  }

  completeMoveOut(appearance?: CharacterAppearance): TownMoveOut | null {
    return this.#kernel.write(() => {
      const world = this.#world;
      if (!moveOut(world, exportTownSave(world), appearance) || world.currentRoomId === null) return null;
      this.#house?.reload();
      world.refresh();
      return { kind: 'movedOut', buildingId: world.currentBuildingId, roomId: world.currentRoomId, save: exportTownSave(world) };
    });
  }

  get familyHouse(): FamilyHouseView | null {
    return this.#kernel.write(() => this.#house?.view() ?? null);
  }

  dispatchFamilyHouse(cue: object, input: FamilyHouseInput): boolean {
    return this.#kernel.write(() => this.#house?.apply(cue, input) ?? false);
  }

  setFamilyHouseSpeechAvailable(available: boolean): void {
    this.#kernel.write(() => { this.#house?.setSpeechAvailable(available); });
  }

  commitFamilyHouseSleep(cue: object): TownEvent | null {
    return this.#kernel.write(() => this.#house?.sleep(cue) ?? null);
  }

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
  syncClock(): DayAdvanced | null { return this.#kernel.write(() => this.#navigation.syncClock()); }
  setQuietMode(enabled: boolean): void { this.#kernel.write(() => { this.#setQuietMode(enabled); }); }

  #setQuietMode(enabled: boolean): void {
    if (enabled === this.#world.quietMode) return;
    const current = this.#house?.view();
    if (enabled && current?.canSpeak === true) this.#house?.apply(current.cue, { kind: 'speechUnavailable' });
    this.#challenges.setQuietMode(enabled);
    this.#house?.onQuietModeChanged();
  }

  startListeningChallenge(input: ListeningChallengeInput): TownActivePrompt {
    return this.#kernel.write(() => this.#challenges.startListeningChallenge(input));
  }

  startSpeakingChallenge(input: SpeakingChallengeInput): TownActivePrompt {
    return this.#kernel.write(() => this.#challenges.startSpeakingChallenge(input));
  }

  startQuietBubblePrompt(input: QuietBubblePromptInput): TownActivePrompt | null {
    return this.#kernel.write(() => this.#challenges.startQuietBubblePrompt(input));
  }

  startA1SessionRecheckPrompt(speakerId?: string): TownActivePrompt | null {
    return this.#kernel.write(() => this.#encounters.startA1SessionRecheckPrompt(speakerId));
  }

  submitA1SessionRecheck(prompt: TownActivePrompt, itemId: string): TownEvent {
    return this.#kernel.write(() => {
      if (this.#world.activePrompt !== prompt || this.#world.activeChallenge?.isSessionRecheck !== true) {
        return noOp('stale_session_recheck');
      }
      return this.#dispatch({ type: 'submitListeningPick', itemId });
    });
  }

  startA1DuePrompt(speakerId?: string, includeSessionRecheck = true): TownActivePrompt | null {
    return this.#kernel.write(() => this.#encounters.startA1DuePrompt(speakerId, includeSessionRecheck));
  }

  nextA1ExtraIntroBatch(maxBatchSize?: number): readonly TownItem[] {
    return this.#kernel.write(() => this.#encounters.nextA1ExtraIntroBatch(maxBatchSize));
  }

  startA1ExtraIntroPrompt(speakerId?: string, maxBatchSize?: number): TownActivePrompt | null {
    return this.#kernel.write(() => this.#encounters.startA1ExtraIntroPrompt(speakerId, maxBatchSize));
  }

  confirmWrongSpokenItem(): TownEvent { return this.#kernel.write(() => this.respondToWrongItem(WRONG_ITEM_CONFIRM_OPTION_ID)); }
  retrySpeakingPrompt(): TownEvent { return this.#kernel.write(() => this.respondToWrongItem(WRONG_ITEM_RETRY_OPTION_ID)); }

  private respondToWrongItem(itemId: string): TownEvent {
    if (this.state.activePrompt?.kind === 'wrongItemConfirm') return this.#dispatch({ type: 'submitListeningPick', itemId });
    const event = noOp('no_wrong_item_confirm');
    this.#world.events.emit(event);
    return event;
  }

  schedulePlan(input: SchedulePlanInput): TownPlan {
    return this.#kernel.write(() => {
      this.#world.armedBedTouchAreaId = null;
      return this.#navigation.schedulePlan(input);
    });
  }

  resolvePlans(): readonly PlanResolved[] { return this.#kernel.write(() => this.#navigation.resolvePlans()); }
  completeStop(input: CompleteStopInput = {}): DayAdvanced {
    return this.#kernel.write(() => {
      const event = this.#completeStop(input);
      return event.type === 'townDayAdvancedEvent' ? event : this.#navigation.dayEvent(false);
    });
  }

  #completeStop(input: CompleteStopInput, dispatched = false): TownEvent {
    const { stopId, rewardMoney = 0, clearedNeedArea = null, countsAsNeed = true } = input;
    const world = this.#world;
    if (stopId !== undefined) {
      if (!stopId.trim()) return noOp('blank_stop_id');
      if (this.#kernel.hasCompletedStop(stopId)) return noOp('duplicate_stop_id');
    }
    if (!isNonnegativeInteger(rewardMoney) || !isNonnegativeInteger(world.money) ||
        !isNonnegativeInteger(world.money + rewardMoney)) return noOp('invalid_stop_reward');
    if (!isNonnegativeInteger(world.stopsCompletedInTownDay) ||
        world.stopsCompletedInTownDay === Number.MAX_SAFE_INTEGER) return noOp('invalid_stop_count');
    const passOut = this.#syncForCommand(true, dispatched);
    if (passOut !== null) return passOut;
    const event = this.#navigation.completeStop({ rewardMoney, clearedNeedArea, countsAsNeed });
    if (stopId !== undefined) this.#kernel.markCompletedStop(stopId);
    return event;
  }

  recordLearningOutcome(outcome: LearningOutcome): boolean {
    return this.#kernel.write(() => {
      this.#navigation.syncClock({ deferSameTimestampRefresh: true });
      const accepted = this.#learning.recordExternal(outcome);
      if (accepted) {
        this.#world.armedBedTouchAreaId = null;
        this.#world.refresh();
      }
      return accepted;
    });
  }

  recordWordMet(wordId: string): void {
    this.#kernel.write(() => {
      this.#navigation.syncClock({ deferSameTimestampRefresh: true });
      this.#learning.recordWordMet(wordId);
      this.#world.refresh(true, false);
    });
  }

  payExpense(input: PayExpenseInput): TownEvent {
    return this.#kernel.write(() => this.#payExpense(input));
  }

  #payExpense(input: PayExpenseInput, dispatched = false): TownEvent {
    const { expenseId, amount, clearedNeedArea = null, advanceTownClock = true } = input;
    if (!expenseId.trim()) return noOp('blank_expense_id');
    const world = this.#world;
    const passOut = this.#syncForCommand(true, dispatched);
    if (passOut !== null) return passOut;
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

  dispatch(command: WorldCommand): TownEvent {
    return this.#kernel.write(() => this.#dispatch(command));
  }

  #dispatch(command: WorldCommand): TownEvent {
    const event = this.#runCommand(command);
    this.#world.events.emit(event);
    return event;
  }

  #runCommand(command: WorldCommand): TownEvent {
    if (command.type === 'completeStop') return this.#completeStop(command, true);
    if (command.type === 'payExpense') return this.#payExpense(command, true);
    if (command.type === 'buyItem') return this.buyItem(command);
    const passOut = this.#syncForCommand(command.type !== 'tapObject');
    if (passOut !== null && command.type === 'setQuietMode') this.#setQuietMode(command.enabled);
    return passOut ?? this.handleCommand(command);
  }

  #syncForCommand(clearBed: boolean, initializeHouse = false): DayAdvanced | null {
    if (clearBed) this.#world.armedBedTouchAreaId = null;
    const passOut = this.#navigation.syncClock({ deferSameTimestampRefresh: true });
    // Economy commands bypass handleCommand, which normally initializes the lazy House session.
    if (initializeHouse && passOut === null) this.#house?.isActive();
    return passOut;
  }

  private handleCommand(cmd: Exclude<TownCommand, { type: 'completeStop' | 'payExpense' | 'buyItem' }>): TownEvent {
    if (this.#house?.isActive() === true &&
        ['tapObject', 'tapPerson', 'travelTo', 'sleepAtHome', 'submitSpeech', 'submitQuietBubble'].includes(cmd.type)) {
      return noOp('family_house_action_requires_cue');
    }
    switch (cmd.type) {
      case 'travelTo': return this.#navigation.travel(cmd);
      case 'sleepAtHome': return this.#navigation.sleep();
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
        this.#setQuietMode(cmd.enabled);
        return noOp(cmd.enabled ? 'quiet_mode_on' : 'quiet_mode_off');
      case 'schedulePlan': return this.#navigation.handleSchedulePlan(cmd);
    }
  }

  private buyItem({ itemId, count }: Command<'buyItem'>): TownEvent {
    const world = this.#world;
    const item = ownValue(world.pack.items, itemId);
    const validCount = Number.isSafeInteger(count) && count > 0;
    const homeItem = item !== undefined && world.economy.isHomeItem(item);
    const validHomeCount = !homeItem || count === 1;
    let totalCost = 0;
    let purchased = 0;
    // Reject unsafe arithmetic before syncing. Ordinary rejections still run the command clock.
    if (item !== undefined && validCount && validHomeCount) {
      const { itemPrices, defaultItemPrice } = world.economy.values;
      const unitPrice = ownValue(itemPrices, itemId) ?? defaultItemPrice;
      if (!isNonnegativeInteger(unitPrice)) return noOp('invalid_price');
      totalCost = unitPrice * count;
      if (!isNonnegativeInteger(totalCost)) return noOp('invalid_total_cost');
      if (!isNonnegativeInteger(world.money)) return noOp('invalid_balance');
      if (!homeItem) {
        const stock = ownValue(world.purchasedConsumables, itemId) ?? 0;
        purchased = stock + count;
        if (!isNonnegativeInteger(stock) || !isNonnegativeInteger(purchased)) return noOp('invalid_inventory');
      }
    }

    const passOut = this.#syncForCommand(true, true);
    if (passOut !== null) return passOut;
    if (!validCount) return noOp('invalid_count');
    if (item === undefined) return noOp('unknown_item');
    if (!world.isItemUnlocked(itemId)) return noOp('item_locked');
    if (!validHomeCount) return noOp('invalid_count');
    if (homeItem && world.ownedHomeItems.includes(itemId)) return noOp('already_owned');
    if (world.dailyState.shopStock[world.currentBuildingId]?.includes(itemId) !== true) return noOp('out_of_stock');
    const remaining = world.money - totalCost;
    if (remaining < 0) return noOp('insufficient_funds');
    world.money = remaining;
    if (homeItem) {
      world.ownedHomeItems.push(itemId);
      world.homeItemStates[itemId] ??= false;
    } else {
      world.purchasedConsumables = { ...world.purchasedConsumables, [itemId]: purchased };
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

  exportSave(): TownSave { return this.#kernel.write(() => exportTownSave(this.#world)); }

  loadSave(save: TownSave): void {
    this.#kernel.write(() => {
      loadTownSave(this.#world, this.#navigation, save, true);
      this.#kernel.resetCompletedStops();
      this.#house?.reload();
    });
  }

  dispose(): void {
    this.#kernel.write(() => {
      this.#unsubscribeProgress();
      this.#world.changes.close();
      this.#world.events.close();
    });
  }
}
