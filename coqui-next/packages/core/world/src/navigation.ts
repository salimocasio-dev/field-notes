import {
  buildingById, TOWN_TIME_BLOCKS,
  type NeedArea, type TownEvent, type TownLayout, type TownPlan, type TownPlanKind, type TownTimeBlock,
} from '@coqui/contracts';
import { evaluateRealDayRollover, TownCalendar } from './daily';
import { FAMILY_HOUSE_FLAG, readFamilyHouseFlag } from './family-house-save';
import type { LearningOutcomes } from './learning';
import { byId } from './unlocks';
import { noOp, type Command, type DayAdvanced, type PlanResolved, type WorldState } from './world-state';

export interface SchedulePlanInput {
  readonly wordId: string;
  readonly buildingId: string;
  readonly kind?: TownPlanKind | null;
  readonly townDay?: number | null;
  readonly timeBlock?: TownTimeBlock | null;
  readonly id?: string | null;
}

export interface CompleteStopInput {
  readonly clearedNeedArea?: NeedArea | null;
  readonly rewardMoney?: number;
  readonly countsAsNeed?: boolean;
}

export function compareTownSchedule(
  dayA: number, blockA: TownTimeBlock, dayB: number, blockB: TownTimeBlock,
): number {
  return dayA - dayB || TOWN_TIME_BLOCKS.indexOf(blockA) - TOWN_TIME_BLOCKS.indexOf(blockB);
}

export function resolveScheduledSlot(
  day: number, block: TownTimeBlock, input: Pick<SchedulePlanInput, 'kind' | 'townDay' | 'timeBlock'>,
): Pick<TownPlan, 'townDay' | 'timeBlock'> {
  let defaultDay = day;
  let defaultBlock = block;
  switch (input.kind) {
    case 'laterToday': {
      const next = TOWN_TIME_BLOCKS[TOWN_TIME_BLOCKS.indexOf(block) + 1];
      defaultDay = next === undefined ? day + 1 : day;
      defaultBlock = next ?? 'morning';
      break;
    }
    case 'tomorrow':
      defaultDay = day + 1;
      defaultBlock = 'morning';
      break;
    case 'recurring':
      defaultDay = day + 1;
      break;
  }
  const townDay = input.townDay ?? defaultDay;
  if (!Number.isSafeInteger(townDay) || townDay < 1) throw new RangeError('Scheduled townDay must be >= 1.');
  return { townDay, timeBlock: input.timeBlock ?? defaultBlock };
}

// town_navigation_handler.dart: _shortestStreetPath
export function shortestStreetPath(layout: TownLayout, from: string, to: string): readonly string[] {
  if (from === to) return [];
  const adjacency = new Map<string, { node: string; street: string }[]>();
  for (const { id, fromNodeId, toNodeId } of [...layout.streets].sort(byId)) {
    const outgoing = adjacency.get(fromNodeId) ?? [];
    outgoing.push({ node: toNodeId, street: id });
    adjacency.set(fromNodeId, outgoing);
    const incoming = adjacency.get(toNodeId) ?? [];
    incoming.push({ node: fromNodeId, street: id });
    adjacency.set(toNodeId, incoming);
  }
  const pending = [from];
  const visited = new Set([from]);
  const parents = new Map<string, { node: string; street: string }>();
  for (const node of pending) {
    for (const edge of adjacency.get(node) ?? []) {
      if (visited.has(edge.node)) continue;
      visited.add(edge.node);
      parents.set(edge.node, { node, street: edge.street });
      if (edge.node === to) {
        const reversed: string[] = [];
        for (let parent = parents.get(to); parent !== undefined; parent = parents.get(parent.node)) {
          reversed.push(parent.street);
        }
        return Object.freeze(reversed.reverse());
      }
      pending.push(edge.node);
    }
  }
  return [];
}

export class TownNavigation {
  constructor(private readonly world: WorldState, private readonly learning: LearningOutcomes) {}

  syncClock({
    emit = true, forceEmit = false, deferSameTimestampRefresh = false, resolvedPlansOut,
  }: {
    readonly emit?: boolean;
    readonly forceEmit?: boolean;
    readonly deferSameTimestampRefresh?: boolean;
    readonly resolvedPlansOut?: PlanResolved[];
  } = {}): DayAdvanced | null {
    const world = this.world;
    const today = world.calendar.dayKey(world.clock.nowMs());
    const pastDay = world.lastRealDayUtc;
    const elapsed = TownCalendar.daysBetween(pastDay, today);
    let passOut: DayAdvanced | null = null;
    if (elapsed !== 0) {
      world.savedWordCompletedToday = false;
      world.externalLearningOutcomeIdsToday.clear();
    }
    if (elapsed < 0) {
      world.lastRealDayUtc = today;
      if (world.streakRecordedDayUtc === pastDay) world.streakRecordedDayUtc = today;
    }
    if (elapsed > 0) {
      const unlocked = world.unlockedBuildingIds;
      const rollover = evaluateRealDayRollover({
        currentSlumpLevel: world.slumpLevel, daysElapsed: elapsed,
        hasActiveNeeds: (offset) => {
          const day = TownCalendar.addDays(pastDay, offset);
          return world.inspectNeeds(world.calendar.dayEndMs(day), unlocked).hasAnyNeed;
        },
        needsClearedToday: world.needsClearedToday,
        normalDailyNeedTarget: world.normalDailyNeedTarget,
        newWordsMetToday: world.newWordsMetToday,
        newWordsMetYesterday: world.newWordsMetYesterday, bingeSurplus: world.bingeSurplus,
      });
      world.slumpLevel = rollover.slumpLevel;
      world.newWordsMetYesterday = rollover.newWordsMetYesterday;
      world.bingeSurplus = rollover.bingeSurplus;
      world.lastRealDayUtc = today;
      world.needsClearedToday = 0;
      world.newWordsMetToday = 0;
      world.streakRecordedDayUtc = null;
      world.gradedPlanWordsToday.clear();
      if (rollover.passedOut) {
        // A scripted turn can only resolve in its room. The kid is already
        // home, so keep the room while still advancing the day and needs.
        const house = readFamilyHouseFlag(world.externalWorldFlags[FAMILY_HOUSE_FLAG]);
        const step = readFamilyHouseFlag(house['scriptState'])['step'];
        const inHouseQuest = world.isA1KidMode && world.activeHomeBuildingId === 'family_house' &&
          world.currentBuildingId === 'family_house' && typeof step === 'string' && step !== 'q15Done';
        world.currentBuildingId = world.activeHomeBuildingId;
        if (!inHouseQuest) world.currentRoomId = world.entryRoom(world.currentBuildingId);
        this.advanceTownDay();
        const resolved = this.resolvePlansInternal();
        resolvedPlansOut?.push(...resolved);
        passOut = this.dayEvent(true);
      }
    }
    world.syncA1StageProgress();
    if (elapsed !== 0 || forceEmit || world.clock.nowMs() !== world.lastSnapshotAtMs || !deferSameTimestampRefresh) {
      world.refresh(emit, forceEmit || passOut !== null);
    }
    return passOut;
  }

  completeStop(input: CompleteStopInput = {}): DayAdvanced {
    const passOut = this.syncClock({ deferSameTimestampRefresh: true });
    if (passOut !== null) return passOut;
    const world = this.world;
    const reward = input.rewardMoney ?? 0;
    if (Number.isSafeInteger(reward) && reward > 0) world.money += reward;
    if (input.countsAsNeed ?? true) world.creditNeedClearedIfActive(input.clearedNeedArea ?? null);
    this.advanceStopClock();
    world.recordStreakDayIfMet();
    world.refresh();
    return this.dayEvent(false);
  }

  handleSchedulePlan(cmd: Command<'schedulePlan'>): TownEvent {
    if (!cmd.wordId.trim()) return noOp('blank_word_id');
    if (!cmd.buildingId.trim()) return noOp('blank_building_id');
    if (buildingById(this.world.pack.layout, cmd.buildingId) === null) return noOp('unknown_building');
    if (cmd.townDay !== null && (!Number.isSafeInteger(cmd.townDay) || cmd.townDay < 1)) {
      return noOp('invalid_town_day');
    }
    if (cmd.id !== null) {
      if (!cmd.id.trim()) return noOp('blank_plan_id');
      if (this.hasPlan(cmd.id)) return noOp('duplicate_plan_id');
    }
    return { type: 'townPlanScheduledEvent', plan: this.schedulePlan(cmd) };
  }

  schedulePlan(input: SchedulePlanInput): TownPlan {
    this.syncClock({ deferSameTimestampRefresh: true });
    const { pack, timeBlock, townDay } = this.world;
    if (pack.layout.buildings.length > 0 && buildingById(pack.layout, input.buildingId) === null) {
      throw new RangeError(`Unknown buildingId "${input.buildingId}".`);
    }
    const slot = resolveScheduledSlot(townDay, timeBlock, input);
    const plan = Object.freeze({
      id: input.id ?? this.allocateId(), wordId: input.wordId, buildingId: input.buildingId, ...slot,
    });
    this.world.activePlans.push(plan);
    if (input.kind === 'recurring') this.world.recurringPlanIds.add(plan.id);
    this.world.refresh();
    return plan;
  }

  travel(cmd: Command<'travelTo'>): TownEvent {
    const world = this.world;
    const { layout } = world.pack;
    const target = buildingById(layout, cmd.buildingId);
    if (target === null) return noOp('unknown_building');
    if (!world.unlockedBuildingIds.has(target.id) ||
        (target.id === 'home' && world.isA1KidMode && world.activeHomeBuildingId !== 'home')) return noOp('building_locked');
    const roomId = cmd.roomId ?? target.entryRoomId;
    if (Object.keys(world.pack.rooms).length > 0 && world.pack.rooms[roomId]?.buildingId !== target.id) {
      return noOp('unknown_room');
    }
    const fromBuildingId = world.currentBuildingId;
    const from = buildingById(layout, fromBuildingId)?.nodeId;
    const routeStreetIds = from === undefined ? [] : shortestStreetPath(layout, from, target.nodeId);
    if (target.id !== fromBuildingId) world.a1ExtraIntroQueue = [];
    world.armedBedTouchAreaId = null;
    world.currentBuildingId = target.id;
    world.currentRoomId = roomId;
    world.clearPrompt();
    this.resolvePlansInternal();
    world.refresh();
    return { type: 'townTravelledEvent', fromBuildingId, toBuildingId: target.id, roomId, routeStreetIds };
  }

  sleep(): TownEvent {
    const world = this.world;
    world.armedBedTouchAreaId = null;
    if (world.currentBuildingId !== world.activeHomeBuildingId) return noOp('not_at_home');
    this.advanceTownDay(true);
    this.resolvePlansInternal();
    world.refresh();
    return this.dayEvent(false);
  }

  advanceStopClock(): void {
    const world = this.world;
    world.stopsCompletedInTownDay += 1;
    world.timeBlock = TOWN_TIME_BLOCKS[TOWN_TIME_BLOCKS.indexOf(world.timeBlock) + 1] ?? 'night';
    this.resolvePlansInternal();
  }

  resolvePlans(): readonly PlanResolved[] {
    const duringSync: PlanResolved[] = [];
    const passOut = this.syncClock({ resolvedPlansOut: duringSync });
    const resolved = this.resolvePlansInternal(passOut === null);
    if (resolved.length > 0) {
      this.world.refresh();
      if (passOut !== null) this.world.lastResolvedPlans = [...duringSync, ...resolved];
    }
    return Object.freeze([...duringSync, ...resolved]);
  }

  private dayEvent(passedOut: boolean): DayAdvanced {
    return { type: 'townDayAdvancedEvent', townDay: this.world.townDay, timeBlock: this.world.timeBlock, passedOut };
  }

  private advanceTownDay(tickCooldowns = false): void {
    const world = this.world;
    world.townDay += 1;
    world.timeBlock = 'morning';
    world.stopsCompletedInTownDay = 0;
    world.armedBedTouchAreaId = null;
    world.clearPrompt();
    if (tickCooldowns) world.dialogue.tickCooldowns();
    world.refreshDailyWorld();
  }

  private hasPlan(id: string): boolean { return this.world.activePlans.some((plan) => plan.id === id); }

  private allocateId(): string {
    let id: string;
    do { id = `plan_${String(++this.world.nextPlanSeq)}`; } while (this.hasPlan(id));
    return id;
  }

  private resolvePlansInternal(clearIfEmpty = true): PlanResolved[] {
    const world = this.world;
    const remaining: TownPlan[] = [];
    const rescheduled: TownPlan[] = [];
    const resolved: PlanResolved[] = [];
    for (const plan of world.activePlans) {
      const difference = compareTownSchedule(world.townDay, world.timeBlock, plan.townDay, plan.timeBlock);
      const remembered = difference === 0 && plan.buildingId === world.currentBuildingId;
      if (!remembered && difference <= 0) {
        remaining.push(plan);
        continue;
      }
      const gradedOnRealClock = this.learning.recordPlan(plan.wordId, remembered);
      if (world.recurringPlanIds.delete(plan.id)) {
        let day = world.townDay + 1;
        if (plan.townDay < world.townDay && TOWN_TIME_BLOCKS.indexOf(world.timeBlock) < TOWN_TIME_BLOCKS.indexOf(plan.timeBlock)) {
          day = world.townDay;
        }
        const next = Object.freeze({ ...plan, id: this.allocateId(), townDay: day });
        rescheduled.push(next);
        world.recurringPlanIds.add(next.id);
      }
      resolved.push({ type: 'townPlanResolvedEvent', plan, remembered, gradedOnRealClock });
    }
    world.activePlans = [...remaining, ...rescheduled];
    if (resolved.length > 0) world.recordStreakDayIfMet();
    if (resolved.length > 0 || clearIfEmpty) world.lastResolvedPlans = resolved;
    for (const event of resolved) world.events.emit(event);
    return resolved;
  }
}
