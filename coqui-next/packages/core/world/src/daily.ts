import {
  isMet, NEED_AREAS, supportsTownProgress, townItemProgressKey,
  type NeedArea, type NeedSeverity, type ProgressStore, type Rng, type SlumpTier,
  type TownItem, type TownPack,
} from '@coqui/contracts';
import { boundedThreshold, isItemEligibleForSpeaking } from './unlocks';

const DAY_MS = 86_400_000;
export const MAX_SLUMP_LEVEL = 6;
export const DEFAULT_NORMAL_DAILY_NEED_TARGET = 4;

// town_calendar.dart: an explicit offset makes civil-day operations replayable.
export class TownCalendar {
  constructor(readonly utcOffsetMinutes = 0) {}

  dayKey(atMs: number): string {
    return new Date(atMs + this.utcOffsetMinutes * 60_000).toISOString().slice(0, 10);
  }

  dayEndMs(key: string): number {
    return TownCalendar.parseDayKey(key) + DAY_MS - this.utcOffsetMinutes * 60_000 - 1;
  }

  static parseDayKey(key: string): number {
    const ms = Date.parse(`${key}T00:00:00.000Z`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(key) || !Number.isFinite(ms) ||
        new Date(ms).toISOString().slice(0, 10) !== key) {
      throw new RangeError(`Invalid calendar day: "${key}"`);
    }
    return ms;
  }

  static daysBetween(from: string, to: string): number {
    return (this.parseDayKey(to) - this.parseDayKey(from)) / DAY_MS;
  }

  static addDays(key: string, days: number): string {
    return new Date(this.parseDayKey(key) + days * DAY_MS).toISOString().slice(0, 10);
  }
}

export function slumpTierForLevel(level: number): SlumpTier {
  if (level <= 0) return 'none';
  if (level <= 2) return 'mild';
  return level < MAX_SLUMP_LEVEL ? 'heavy' : 'passedOut';
}

export const bingeNewWordThreshold = (target: number): number => Math.max(8, target * 2);

interface RolloverInput {
  readonly currentSlumpLevel: number;
  readonly daysElapsed: number;
  readonly hasActiveNeeds: (dayOffset: number) => boolean;
  readonly needsClearedToday: number;
  readonly normalDailyNeedTarget: number;
  readonly newWordsMetToday: number;
  readonly newWordsMetYesterday: number;
  readonly bingeSurplus: number;
}

export interface SlumpRolloverResult {
  readonly slumpLevel: number;
  readonly passedOut: boolean;
  readonly newWordsMetYesterday: number;
  readonly bingeSurplus: number;
}

export function evaluateRealDayRollover(input: RolloverInput): SlumpRolloverResult {
  const { daysElapsed, normalDailyNeedTarget, newWordsMetToday, needsClearedToday } = input;
  const startingLevel = Math.min(MAX_SLUMP_LEVEL, Math.max(0, input.currentSlumpLevel));
  let level = startingLevel;
  let surplus = Math.max(0, input.bingeSurplus);
  if (daysElapsed <= 0) {
    return { slumpLevel: level, passedOut: false, newWordsMetYesterday: input.newWordsMetYesterday, bingeSurplus: surplus };
  }

  if (newWordsMetToday >= bingeNewWordThreshold(normalDailyNeedTarget)) {
    surplus += Math.max(0, newWordsMetToday - normalDailyNeedTarget);
  } else if (!input.hasActiveNeeds(0)) {
    surplus = 0;
  } else if (needsClearedToday >= normalDailyNeedTarget) {
    surplus = Math.max(0, surplus - needsClearedToday);
  } else {
    level = Math.min(MAX_SLUMP_LEVEL, level + 1);
    surplus = 0;
  }

  for (let offset = 1; offset < daysElapsed; offset += 1) {
    if (level >= MAX_SLUMP_LEVEL && surplus === 0) break;
    if (input.hasActiveNeeds(offset)) {
      level = Math.min(MAX_SLUMP_LEVEL, level + 1);
      surplus = 0;
    }
  }

  return {
    slumpLevel: level, passedOut: level === MAX_SLUMP_LEVEL && startingLevel < level,
    newWordsMetYesterday: daysElapsed === 1 ? newWordsMetToday : 0, bingeSurplus: surplus,
  };
}

export interface TownNeedReport {
  readonly areaNeeds: Readonly<Record<NeedArea, NeedSeverity>>;
  readonly buildingNeeds: Readonly<Record<string, ReadonlySet<NeedArea>>>;
  readonly metCoreCounts: Readonly<Record<NeedArea, number>>;
  readonly dueCoreCounts: Readonly<Record<NeedArea, number>>;
  readonly hasAnyNeed: boolean;
}

export function evaluateNeeds(
  pack: TownPack, progress: ProgressStore, atMs: number, unlockedBuildingIds: ReadonlySet<string>,
  receptiveFirstMinPasses = 2, suppressedAreas: ReadonlySet<NeedArea> = new Set(),
): TownNeedReport {
  const earDue = new Set(progress.due('ear', atMs));
  const mouthDue = new Set(progress.due('mouth', atMs));
  const readDue = new Set(supportsTownProgress(progress) ? progress.due('read', atMs) : []);
  const metCoreCounts = { hungry: 0, tired: 0, messyHome: 0, bills: 0, lonely: 0 };
  const dueCoreCounts = { ...metCoreCounts };
  for (const item of Object.values(pack.items)) {
    const { area, isCore } = item;
    if (!isCore || area === null || suppressedAreas.has(area)) continue;
    const key = townItemProgressKey(item);
    if (!isMet(progress, key)) continue;
    metCoreCounts[area] += 1;
    if (earDue.has(key) || readDue.has(key) ||
        (mouthDue.has(key) && isItemEligibleForSpeaking(progress, item, receptiveFirstMinPasses))) {
      dueCoreCounts[area] += 1;
    }
  }
  const areaNeeds: Record<NeedArea, NeedSeverity> = {
    hungry: 'none', tired: 'none', messyHome: 'none', bills: 'none', lonely: 'none',
  };
  for (const area of NEED_AREAS) {
    if (dueCoreCounts[area] === 0) continue;
    const fraction = dueCoreCounts[area] / metCoreCounts[area];
    areaNeeds[area] = fraction < 0.25 ? 'low' : fraction < 0.6 ? 'medium' : 'high';
  }
  const buildingNeeds: Record<string, ReadonlySet<NeedArea>> = {};
  for (const building of pack.layout.buildings) {
    const area = building.primaryArea;
    if (area !== null && unlockedBuildingIds.has(building.id) && areaNeeds[area] !== 'none') {
      buildingNeeds[building.id] = new Set([area]);
    }
  }
  return {
    areaNeeds: Object.freeze(areaNeeds), buildingNeeds: Object.freeze(buildingNeeds),
    metCoreCounts: Object.freeze(metCoreCounts), dueCoreCounts: Object.freeze(dueCoreCounts),
    hasAnyNeed: Object.values(areaNeeds).some((severity) => severity !== 'none'),
  };
}

export interface TownEconomyOptions {
  readonly itemPrices?: Readonly<Record<string, number>>;
  readonly defaultItemPrice?: number;
  readonly homeItemCapabilities?: Readonly<Record<string, ReadonlySet<string>>>;
  readonly shopCatalogByBuilding?: Readonly<Record<string, readonly string[]>>;
  readonly buildingSituationRequirements?: Readonly<Record<string, string>>;
  readonly maxDailyShopStock?: number;
  readonly weatherPool?: readonly string[];
  readonly defaultErrandReward?: number;
  readonly rentAmount?: number;
  readonly billAmount?: number;
  readonly rentPeriodTownDays?: number;
  readonly situationUnlockThreshold?: number;
  readonly a1StageUnlockThreshold?: number;
  readonly receptiveFirstMinPasses?: number;
}

export class TownEconomyConfig {
  readonly values: Required<TownEconomyOptions>;

  constructor(options: TownEconomyOptions = {}) {
    this.values = Object.freeze({
      itemPrices: {}, defaultItemPrice: 5, homeItemCapabilities: {}, shopCatalogByBuilding: {},
      buildingSituationRequirements: {}, maxDailyShopStock: 6,
      weatherPool: ['sunny', 'breezy', 'cloudy', 'rainy', 'stormy'],
      defaultErrandReward: 10, rentAmount: 25, billAmount: 10, rentPeriodTownDays: 7,
      receptiveFirstMinPasses: 2,
      ...options,
      situationUnlockThreshold: boundedThreshold(options.situationUnlockThreshold ?? 0.5),
      a1StageUnlockThreshold: boundedThreshold(options.a1StageUnlockThreshold ?? 0.75),
    });
  }

  priceFor(itemId: string): number {
    const { itemPrices, defaultItemPrice } = this.values;
    return Math.max(0, itemPrices[itemId] ?? defaultItemPrice);
  }

  capabilitiesForItem(item: TownItem): ReadonlySet<string> {
    const capabilities = new Set(this.values.homeItemCapabilities[item.id]);
    for (const tag of item.tags) {
      const prefix = 'enables:';
      if (tag.startsWith(prefix) && tag.length > prefix.length) capabilities.add(tag.slice(prefix.length));
    }
    return capabilities;
  }

  isHomeItem(item: TownItem): boolean {
    return Object.hasOwn(this.values.homeItemCapabilities, item.id) ||
      item.tags.has('home_item') || this.capabilitiesForItem(item).size > 0;
  }
}

export interface TownDailyState {
  readonly weather: string;
  readonly shopStock: Readonly<Record<string, readonly string[]>>;
  readonly npcPresence: Readonly<Record<string, readonly string[]>>;
}

export function rngIndex(rng: Rng, count: number): number {
  return Math.min(count - 1, Math.max(0, Math.floor(rng.next() * count)));
}

export function shuffle(values: string[], rng: Rng): void {
  for (let index = values.length - 1; index > 0; index -= 1) {
    const other = rngIndex(rng, index + 1);
    const value = values[index];
    const swap = values[other];
    if (value === undefined || swap === undefined) continue;
    values[index] = swap;
    values[other] = value;
  }
}

// town_economy.dart: refreshDailyState
export function refreshDailyState(
  pack: TownPack, rng: Rng, config: TownEconomyConfig, unlocked: ReadonlySet<string>,
): TownDailyState {
  const { weatherPool, maxDailyShopStock, shopCatalogByBuilding } = config.values;
  const weather = weatherPool.length === 0 ? 'sunny' : weatherPool[rngIndex(rng, weatherPool.length)] ?? 'sunny';
  const buildings = pack.layout.buildings.map(({ id }) => id).sort();
  const shopStock: Record<string, readonly string[]> = {};
  for (const id of buildings) {
    const configured = shopCatalogByBuilding[id];
    const ids = configured ?? Object.values(pack.rooms).filter((room) => room.buildingId === id)
      .flatMap((room) => room.touchAreas.flatMap(
        (area) => area.itemId !== null && Object.hasOwn(pack.items, area.itemId) ? [area.itemId] : [],
      ));
    const candidates = [...new Set(ids)].sort();
    if (candidates.length === 0) continue;
    shuffle(candidates, rng);
    shopStock[id] = Object.freeze(candidates.slice(0, Math.max(0, maxDailyShopStock)));
  }

  const candidates = unlocked.size === 0 ? buildings : [...unlocked].sort();
  const npcPresence: Record<string, string[]> = {};
  if (candidates.length > 0) {
    for (const id of Object.keys(pack.npcs).sort()) {
      const home = pack.npcs[id]?.homeBuildingId;
      const roll = rng.next();
      const building = home != null && candidates.includes(home)
        ? (roll < 0.7 ? home : candidates[rngIndex(rng, candidates.length)])
        : (roll < 0.8 ? candidates[rngIndex(rng, candidates.length)] : undefined);
      if (building !== undefined) (npcPresence[building] ??= []).push(id);
    }
  }
  for (const presence of Object.values(npcPresence)) Object.freeze(presence);
  return Object.freeze({ weather, shopStock: Object.freeze(shopStock), npcPresence: Object.freeze(npcPresence) });
}
