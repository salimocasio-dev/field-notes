import {
  a1Done, buildingById, CEFR_LEVELS, isMet, isNpcVisibleFor,
  hasRoomPlacement, roomForBlock, supportsLevelProgress, supportsTownProgress,
  townItemProgressKey,
  type CefrLevel, type ProgressStore, type TownBuilding, type TownItem, type TownLifeStage,
  type TownNpc, type TownPack, type TownRoomLayout, type TownSave, type TownSnapshot,
} from '@coqui/contracts';
import { compareCodeUnits } from './data';

export const DEFAULT_A1_STAGE_UNLOCK_THRESHOLD = 0.75;
export const DEFAULT_A1_GRADUATION_THRESHOLD = 0.8;
const SITUATIONS = Array.from({ length: 10 }, (_, index) => `s${String(index + 1)}`);
const COMPANION_ROLES = new Set(['companion', 'mother', 'parent', 'guardian']);
export const QUIET_PERSONAL_ROOM_IDS: ReadonlySet<string> = new Set([
  'family_house_bedroom', 'family_house_bathroom', 'home_living', 'home_kitchen',
]);

export interface TownA1Stage {
  readonly id: string;
  readonly orderIndex: number;
  readonly items: readonly TownItem[];
  readonly coreItems: readonly TownItem[];
  readonly buildingIds: ReadonlySet<string>;
  readonly roomIds: ReadonlySet<string>;
}

const stagesByPack = new WeakMap<TownPack, readonly TownA1Stage[]>();
export const byId = (left: { readonly id: string }, right: { readonly id: string }): number =>
  compareCodeUnits(left.id, right.id);
export const boundedThreshold = (value: number): number => value <= 0 ? 1e-9 : Math.min(1, value);
export const normalizeSituationId = (id: string): string => id.trim().toLowerCase();

// town_a1.dart: compareA1StageKeys, itemA1StageKeys, extractA1Stages
export function compareA1StageKeys(left: string, right: string): number {
  const leftTail = /\d+$/.exec(left);
  const rightTail = /\d+$/.exec(right);
  if (leftTail !== null && rightTail !== null &&
      left.slice(0, leftTail.index) === right.slice(0, rightTail.index)) {
    const delta = Number(leftTail[0]) - Number(rightTail[0]);
    if (delta !== 0) return delta;
  }
  return compareCodeUnits(left, right);
}

export function itemA1StageKeys(item: TownItem): readonly string[] {
  if (item.level !== 'a1') return [];
  const keys = new Set<string>();
  const situation = item.situationId?.trim();
  if (situation && !SITUATIONS.includes(normalizeSituationId(situation))) keys.add(situation);
  for (const tag of item.tags) {
    if (tag.startsWith('stage:')) {
      const stage = tag.slice('stage:'.length).trim();
      if (stage) keys.add(stage);
    }
  }
  return [...keys].sort(compareA1StageKeys);
}

export function extractA1Stages(pack: TownPack): readonly TownA1Stage[] {
  const cached = stagesByPack.get(pack);
  if (cached !== undefined) return cached;
  const groups = new Map<string, TownItem[]>();
  for (const item of Object.values(pack.items).sort(byId)) {
    for (const id of itemA1StageKeys(item)) {
      const group = groups.get(id) ?? [];
      group.push(item);
      groups.set(id, group);
    }
  }
  const rooms = Object.values(pack.rooms).sort(byId);
  const stages = [...groups].sort(([left], [right]) => compareA1StageKeys(left, right))
    .map(([id, items], orderIndex) => {
      const ids = new Set(items.map((item) => item.id));
      const stageRooms = rooms.filter((room) => room.touchAreas.some(
        (area) => area.itemId !== null && ids.has(area.itemId),
      ));
      return Object.freeze({
        id, orderIndex, items: Object.freeze(items),
        coreItems: Object.freeze(items.filter((item) => item.isCore)),
        buildingIds: new Set(stageRooms.map((room) => room.buildingId)),
        roomIds: new Set(stageRooms.map((room) => room.id)),
      });
    });
  stagesByPack.set(pack, Object.freeze(stages));
  return stages;
}

export function isA1ItemMet(progress: ProgressStore, item: TownItem): boolean {
  const key = townItemProgressKey(item);
  const record = progress.word(key);
  if (supportsTownProgress(progress)) return progress.isMet(key) || record?.ear.presunta != null;
  return record !== null && (
    record.ear.bien > 0 || record.ear.etapa >= 2 || record.ear.presunta != null ||
    record.mouth.bien > 0 || (record.read?.bien ?? 0) > 0
  );
}

export function computeUnlockedA1Stages(
  pack: TownPack, progress: ProgressStore, threshold = DEFAULT_A1_STAGE_UNLOCK_THRESHOLD,
): ReadonlySet<string> {
  const unlocked = new Set<string>();
  for (const stage of extractA1Stages(pack)) {
    const basis = stage.coreItems.length ? stage.coreItems : stage.items;
    unlocked.add(stage.id);
    if (basis.filter((item) => isA1ItemMet(progress, item)).length / basis.length <
        boundedThreshold(threshold)) break;
  }
  return unlocked;
}

function passesGraduation(
  items: readonly TownItem[], progress: ProgressStore, threshold: number,
): boolean {
  const core = items.filter((item) => item.isCore);
  const basis = core.length ? core : items;
  return basis.length > 0 &&
    basis.filter((item) => isA1ItemMet(progress, item)).length / basis.length >= threshold;
}

export function isA1GraduationReadyForPack(
  pack: TownPack, progress: ProgressStore, threshold = DEFAULT_A1_GRADUATION_THRESHOLD,
): boolean {
  return passesGraduation(Object.values(pack.items).filter((item) => item.level === 'a1'),
    progress, boundedThreshold(threshold));
}

// town_a1_layer.dart: isA1GraduationReady (excludes quest lookup entries).
export function isA1GraduationReady(
  pack: TownPack, progress: ProgressStore, threshold = DEFAULT_A1_GRADUATION_THRESHOLD,
): boolean {
  return passesGraduation(Object.values(pack.items).filter(
    (item) => item.level === 'a1' && !item.tags.has('quest_lookup'),
  ), progress, threshold);
}

export function isLegacyKidSave(save: TownSave): boolean {
  return save.worldFlags['lifeStage'] == null && save.worldFlags['characterCreated'] === true &&
    ['body_child', 'body_kid_overalls', 'body_kid_dress', 'body_kid_hoodie', 'body_toddler'].includes(save.appearance.bodyId);
}

// town_a1_layer.dart: shouldTriggerGrowUp
export function shouldTriggerGrowUp(
  snapshot: Pick<TownSnapshot, 'learnerLevel'>, progress: ProgressStore,
  save: TownSave | null, alreadyHandledInSession: boolean,
): boolean {
  if (alreadyHandledInSession || save === null || save.worldFlags['movedOut'] === true) return false;
  const lifeStage = save.worldFlags['lifeStage'];
  return (lifeStage === 'a1_kid' || isLegacyKidSave(save)) &&
    (snapshot.learnerLevel !== 'a1' || a1Done(progress));
}

export function findCompanionNpc(pack: TownPack, room?: TownRoomLayout): TownNpc | null {
  const npcs = Object.values(pack.npcs).sort(byId).filter((npc) => npc.spriteId !== 'ani_coqui');
  return npcs.find((npc) => npc.tags.has('a1_companion') || npc.tags.has('companion')) ??
    npcs.find((npc) => COMPANION_ROLES.has(npc.role)) ??
    npcs.find((npc) => Object.hasOwn(room?.spots ?? {}, `${npc.id}_spot`) ||
      Object.values(pack.rooms).some((candidate) => Object.hasOwn(candidate.spots, `${npc.id}_spot`))) ??
    null;
}

export function packSupportsA1KidMode(pack: TownPack): boolean {
  return findCompanionNpc(pack) !== null ||
    buildingById(pack.layout, 'family_house')?.lockedUntilLevel === 'a1' ||
    extractA1Stages(pack).length > 0;
}

export interface TownRoomCastMember {
  readonly kind: 'human' | 'animal';
  readonly npc: TownNpc;
}

export function roomCast(
  pack: TownPack,
  location: Pick<TownSnapshot, 'currentBuildingId' | 'currentRoomId' | 'timeBlock' | 'townDay' | 'learnerLevel'>,
  lifeStage: TownLifeStage | null,
  worldFlags: Readonly<Record<string, unknown>>,
  dailyVisitors: readonly string[] = [],
): readonly TownRoomCastMember[] {
  const { currentBuildingId, currentRoomId, timeBlock, townDay, learnerLevel } = location;
  if (currentRoomId !== null && QUIET_PERSONAL_ROOM_IDS.has(currentRoomId)) return [];
  const viewer = { learnerLevel, lifeStage: lifeStage ?? (learnerLevel === 'a1' ? 'a1_kid' : 'a2_adult'), worldFlags } as const;
  const npcs = Object.values(pack.npcs).sort(byId);
  const roomPlacedPack = npcs.some(hasRoomPlacement);
  const visible = npcs.filter((npc) => isNpcVisibleFor(npc, viewer));
  const scheduled = visible.filter((npc) => hasRoomPlacement(npc)
    ? currentRoomId !== null && roomForBlock(npc, timeBlock) === currentRoomId
    : !roomPlacedPack && (npc.homeBuildingId === currentBuildingId || dailyVisitors.includes(npc.id)));
  const room = currentRoomId === null ? undefined : pack.rooms[currentRoomId];
  const companion = lifeStage === 'a1_kid' ? findCompanionNpc(pack, room) : null;
  const canTrail = companion !== null && visible.includes(companion) &&
    (!hasRoomPlacement(companion) || roomForBlock(companion, timeBlock) !== null);
  let cast = scheduled.slice(0, 2);
  if (townDay === 1 && currentRoomId === 'family_house_front') {
    const mama = visible.find((npc) => npc.id === 'mama');
    cast = mama !== undefined && (scheduled.includes(mama) || (canTrail && companion === mama)) ? [mama] : [];
  } else if (cast.length < 2 && canTrail && !cast.includes(companion)) {
    cast.push(companion);
  }
  return Object.freeze(cast.sort(byId).map((npc) => Object.freeze({
    kind: npc.spriteId === 'ani_coqui' ? 'animal' : 'human', npc,
  })));
}

// town_unlocks.dart
export function resolveLearnerLevel(progress: ProgressStore, minimumLevel: CefrLevel = 'a1'): CefrLevel {
  const levelStore = supportsLevelProgress(progress) ? progress : null;
  const raw = levelStore?.cefrLevel ?? progress.levelResult?.['cefr'];
  const level = typeof raw === 'string' ? raw.trim().toLowerCase() : 'a1';
  const rank = level === 'c1' || level === 'c2' ? 3 : CEFR_LEVELS.findIndex((id) => id === level);
  const done = progress.levelResult?.['a1Done'];
  return CEFR_LEVELS[Math.max(
    rank, levelStore?.a1Done ?? (done === true || (typeof done === 'number' && done > 0)) ? 1 : 0,
    CEFR_LEVELS.indexOf(minimumLevel),
  )] ?? 'a1';
}

export function isWordKnown(progress: ProgressStore, wordKey: string, pack?: TownPack): boolean {
  const item = pack?.items[wordKey];
  const key = item === undefined ? wordKey : townItemProgressKey(item);
  const record = progress.word(key);
  const hasTownProgress = supportsTownProgress(progress);
  if (hasTownProgress) {
    if (progress.isFullyLearned(key)) return true;
    if (progress.needsSessionRecheck(key)) return false;
    if (!progress.isMet(key)) return record?.ear.presunta != null;
    if (record === null) return true;
  }
  return record !== null && (record.ear.bien > 0 || record.ear.presunta != null ||
    record.ear.etapa >= (hasTownProgress ? 1 : 2) || record.mouth.bien > 0 ||
    (record.read?.bien ?? 0) > 0 || (record.read?.etapa ?? 0) > 0);
}

export function isItemEligibleForSpeaking(
  progress: ProgressStore, item: TownItem, minPasses = 2,
): boolean {
  const key = townItemProgressKey(item);
  if (!isMet(progress, key)) return false;
  const record = progress.word(key);
  const open = progress.openForSpeaking(key);
  if (item.speakingTier === 'active') return open || (record?.mouth.n ?? 0) > 0;
  return open && record !== null && (record.mouth.bien > 0 ||
    (record.ear.bien >= 1 && record.ear.bien + (record.read?.bien ?? 0) >= minPasses));
}

export function computeUnlockedSituations(
  pack: TownPack, progress: ProgressStore, level: CefrLevel, threshold = 0.5,
): ReadonlySet<string> {
  const unlocked = new Set<string>();
  if (level === 'a1') return unlocked;
  const groups = new Map<string, TownItem[]>();
  for (const item of Object.values(pack.items)) {
    const id = normalizeSituationId(item.situationId ?? '');
    if (!id) continue;
    const items = groups.get(id) ?? [];
    items.push(item);
    groups.set(id, items);
  }
  const ordered = [...SITUATIONS.filter((id) => groups.has(id)),
    ...[...groups.keys()].filter((id) => !SITUATIONS.includes(id)).sort()];
  for (const id of ordered) {
    const all = groups.get(id) ?? [];
    const core = all.filter((item) => item.isCore);
    const basis = core.length ? core : all;
    unlocked.add(id);
    const known = basis.filter((item) => isWordKnown(progress, item.id, pack)).length;
    if (known === 0 || known / basis.length < boundedThreshold(threshold)) break;
  }
  return unlocked;
}

export function itemUnlocked(
  item: TownItem, level: CefrLevel, situations: ReadonlySet<string>, stages: ReadonlySet<string>,
): boolean {
  if (CEFR_LEVELS.indexOf(level) < CEFR_LEVELS.indexOf(item.level)) return false;
  const keys = itemA1StageKeys(item);
  if (level === 'a1' && keys.length > 0 && stages.size > 0) return keys.some((key) => stages.has(key));
  const situation = item.situationId?.trim();
  if (!situation) return true;
  const normalized = normalizeSituationId(situation);
  if (item.level === 'a1' && !SITUATIONS.includes(normalized)) {
    return level !== 'a1' || stages.size === 0 || stages.has(situation);
  }
  return situations.has(normalized);
}

export function buildingUnlocked(
  building: TownBuilding, homeId: string, pack: TownPack, progress: ProgressStore,
  level: CefrLevel, situations: ReadonlySet<string>, stages: ReadonlySet<string>,
  kidMode: boolean, requiredSituation?: string,
): boolean {
  if (building.id === homeId) return true;
  if (kidMode && level === 'a1' && building.id === 'home' &&
      buildingById(pack.layout, 'family_house') !== null) return false;
  if (CEFR_LEVELS.indexOf(level) < CEFR_LEVELS.indexOf(building.lockedUntilLevel)) return false;
  if (building.unlockWords.some((key) => !isWordKnown(progress, key, pack))) return false;
  if (level === 'a1') {
    const earliest = extractA1Stages(pack).find((stage) => stage.buildingIds.has(building.id));
    if (earliest !== undefined && earliest.orderIndex > 0 && !stages.has(earliest.id)) return false;
  }
  return !requiredSituation?.trim() || situations.has(normalizeSituationId(requiredSituation));
}
