import {
  MOBILE_TOWN_STAGE_QUALITY,
  TOWN_STAGE_CONTRACT_VERSION,
  type TownPack,
  type TownPoint,
  type TownSave,
  type TownSnapshot,
  type TownStageActorView,
  type TownStageAnimation,
  type TownStageApertureView,
  type TownStageDoorwayView,
  type TownStageFactory,
  type TownStageItemView,
  type TownStageSnapshot,
} from '@coqui/contracts';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import {
  buildActiveTownScenes,
  createTownStageFactory,
  FRONT_WINDOW_APERTURE_ID,
  getTownScene,
  isRetiredTownRoom,
  sceneAnchorPoint,
  sceneNpcPoint,
  scenePropPoint,
  sceneSpawnPoint,
  type StageSceneDescriptor,
} from '@coqui/town-stage';
import { roomCast, type FamilyHouseView } from '@coqui/world';
import { toStageAppearance } from './creator-catalog.ts';
import {
  extraFamilyHouseRoomTargets,
  familyHouseHighlightDoorIds,
  familyHouseHighlightNpcIds,
  familyHouseStandPoint,
  familyHouseStandSpotId,
  guideActorItemId,
  porchEmptyGlassAnchorId,
  readHouseScriptState,
  scriptedFamilyHouseNpcs,
} from './family-house-targets.ts';

export const PLAYER_ACTOR_ID = 'player';

const headingOf = (yaw: number): number => yaw - Math.PI / 2;

export function resolveActiveRoomId(pack: TownPack, state: TownSnapshot): string | null {
  if (
    state.currentRoomId !== null &&
    !isRetiredTownRoom(state.currentRoomId) &&
    getTownScene(state.currentRoomId) !== null
  ) {
    return state.currentRoomId;
  }
  const rooms = Object.values(pack.rooms)
    .filter((room) => room.buildingId === state.currentBuildingId && getTownScene(room.id) !== null)
    .map((room) => room.id)
    .sort();
  if (rooms[0] !== undefined) return rooms[0];
  const building = pack.layout.buildings.find((b) => b.id === state.currentBuildingId);
  return state.currentRoomId ?? building?.entryRoomId ?? null;
}

export interface BuildTownStageSnapshotInput {
  readonly pack: TownPack;
  readonly state: TownSnapshot;
  readonly worldFlags: TownSave['worldFlags'];
  readonly playerAt: TownPoint | null;
  readonly reducedMotion: boolean;
  readonly familyHouse?: FamilyHouseView | null;
  /** The people and doors the unified quests accept now; absent, the old step table says. */
  readonly houseTargets?: {
    readonly npcIds: ReadonlySet<string>;
    readonly doorIds: ReadonlySet<string>;
  } | null;
  readonly highlightedItemIds?: ReadonlySet<string>;
  readonly hiddenItemIds?: ReadonlySet<string>;
  readonly activeActionItemIds?: ReadonlySet<string>;
  readonly activeSpeakerId?: string | null;
  /**
   * Whether the porch window's shutters are open (`porchShuttersOpen`); null or absent leaves them
   * to the stage, which opens them for whoever stands in the window.
   */
  readonly shuttersOpen?: boolean | null;
}

export function buildTownStageSnapshot(input: BuildTownStageSnapshotInput): TownStageSnapshot {
  const {
    pack,
    state,
    worldFlags,
    playerAt,
    reducedMotion,
    familyHouse = null,
    houseTargets = null,
    highlightedItemIds,
    hiddenItemIds,
    activeActionItemIds,
    activeSpeakerId = null,
    shuttersOpen = null,
  } = input;

  const roomId = resolveActiveRoomId(pack, state);
  const scene = roomId === null ? null : getTownScene(roomId);
  const rawLifeStage = worldFlags['lifeStage'];
  const lifeStage =
    rawLifeStage === 'a1_kid' || rawLifeStage === 'a2_adult' ? rawLifeStage : null;

  const actors: TownStageActorView[] = [];
  const items: TownStageItemView[] = [];
  const doorways: TownStageDoorwayView[] = [];
  const apertures: TownStageApertureView[] = [];

  if (scene !== null) {
    const spawn = sceneSpawnPoint(scene) ?? { x: 0, y: 0 };
    const animation: TownStageAnimation = 'idle';
    actors.push({
      id: PLAYER_ACTOR_ID,
      kind: 'player',
      position: playerAt ?? spawn,
      heading: headingOf(0),
      animation,
      appearance: toStageAppearance(state.appearance),
    });

    const cast = roomCast(
      pack,
      { ...state, currentRoomId: roomId },
      lifeStage,
      worldFlags,
    );
    const seenActors = new Set<string>([PLAYER_ACTOR_ID]);
    const roomSpots = roomId === null ? undefined : pack.rooms[roomId]?.spots;
    const pushNpcActor = (npcId: string, fallbackIndex: number, spotKey?: string): void => {
      const npc = pack.npcs[npcId];
      if (seenActors.has(npcId) || npc === undefined) return;
      seenActors.add(npcId);
      const roomSpot = spotKey !== undefined ? roomSpots?.[spotKey] : undefined;
      const standSpotId = spotKey !== undefined ? familyHouseStandSpotId(roomId, spotKey) : null;
      const standPoint = spotKey !== undefined ? familyHouseStandPoint(roomId, spotKey) : null;
      const anchor = scene.npcs.find((candidate) => candidate.npcId === npcId);
      // The stage dresses a person from the scene's own entry for them when it has one, found by
      // the person's id or the entry's own. Only someone the scene has no entry for (the pet and
      // the spouses on the patio) is dressed from the pack: sent for the others too, it would
      // repaint the look the scene gave them (Abuela's apron in the kitchen).
      const authoredLook =
        anchor !== undefined || scene.npcs.some((candidate) => candidate.id === npcId);
      // A person on a stand spot the stage publishes is placed there by symbol; one at the scene's
      // own figure of them by that figure's anchor. The position is the same place, as fallback.
      const symbol: Pick<TownStageActorView, 'spotId' | 'anchorId'> =
        standPoint !== null && standSpotId !== null
          ? { spotId: standSpotId }
          : roomSpot === undefined && anchor !== undefined
            ? { anchorId: anchor.id }
            : {};
      const position =
        standPoint !== null
          ? standPoint
          : roomSpot !== undefined
          ? { x: roomSpot.x, y: roomSpot.y }
          : anchor === undefined
            ? (sceneSpawnPoint(scene, (fallbackIndex + 1) * 0.9) ?? spawn)
            : (sceneNpcPoint(scene, npcId) ?? spawn);
      const animation: TownStageAnimation =
        !reducedMotion && activeSpeakerId === npcId ? 'talk' : 'idle';
      actors.push({
        id: npcId,
        kind: 'npc',
        position,
        heading: headingOf(anchor?.rotationY ?? 0),
        animation,
        appearance: authoredLook ? null : toStageAppearance(npc.appearance),
        ...symbol,
      });
    };

    for (const scripted of scriptedFamilyHouseNpcs(roomId, familyHouse, worldFlags)) {
      pushNpcActor(scripted.npcId, seenActors.size, scripted.spotKey);
    }
    cast.forEach(({ npc }, index) => {
      pushNpcActor(npc.id, index);
    });

    const houseScript = readHouseScriptState(worldFlags);
    const seenItems = new Map<string, number>();
    const stateOf = (isHidden: boolean, isHighlighted: boolean): TownStageItemView['state'] =>
      isHidden ? 'hidden' : isHighlighted ? 'highlighted' : 'normal';
    const isItemHidden = (ids: readonly (string | null | undefined)[]): boolean => {
      const presentIds = ids.filter((id): id is string => id != null && id !== '');
      if (presentIds.some((id) => activeActionItemIds?.has(id) === true)) return false;
      return presentIds.some((id) => hiddenItemIds?.has(id) === true);
    };
    const STATE_RANK: Readonly<Record<TownStageItemView['state'], number>> = {
      normal: 0,
      highlighted: 1,
      hidden: 2,
    };
    for (const prop of scene.props) {
      if (!prop.interactive) continue;
      const itemId = prop.touchAreaId ?? prop.id;
      if (seenItems.has(itemId)) continue;
      seenItems.set(itemId, items.length);
      const isHidden = isItemHidden([itemId, prop.itemId]);
      const isHighlighted =
        highlightedItemIds?.has(itemId) === true ||
        (prop.itemId !== null && highlightedItemIds?.has(prop.itemId) === true);
      let position: TownPoint | null = null;
      let anchorId: string | undefined;
      if (
        roomId === 'family_house_front' &&
        itemId === 'ta_fh_front_drinking_glass' &&
        porchEmptyGlassAnchorId(houseScript, familyHouse?.heldPropId ?? null) ===
          'porch_chair_empty_glass_on_chair'
      ) {
        position = sceneAnchorPoint(scene, 'porch_chair_empty_glass_on_chair');
        if (position !== null) anchorId = 'porch_chair_empty_glass_on_chair';
      }
      items.push({
        id: itemId,
        position,
        state: stateOf(isHidden, isHighlighted),
        ...(anchorId !== undefined ? { anchorId } : {}),
      });
    }
    for (const extra of extraFamilyHouseRoomTargets(roomId, familyHouse, worldFlags)) {
      const anchorProp =
        extra.sceneAnchorPropId !== undefined
          ? scene.props.find((candidate) => candidate.id === extra.sceneAnchorPropId)
          : undefined;
      if (extra.bindsToAnchorProp === true && anchorProp !== undefined) {
        // The target IS the real prop: report the prop's own stage id, never a positioned box.
        const stageId = anchorProp.touchAreaId ?? anchorProp.id;
        const candidateIds = [
          extra.id,
          extra.itemId,
          anchorProp.id,
          anchorProp.touchAreaId,
          anchorProp.itemId,
        ];
        const hit = (set: ReadonlySet<string> | undefined): boolean =>
          set !== undefined && candidateIds.some((id) => id != null && set.has(id));
        const isHidden = isItemHidden(candidateIds);
        const isHighlighted = hit(highlightedItemIds);
        const state = stateOf(isHidden, isHighlighted);
        const existingIndex = seenItems.get(stageId);
        if (existingIndex === undefined) {
          seenItems.set(stageId, items.length);
          items.push({ id: stageId, position: null, state });
        } else {
          const existing = items[existingIndex];
          if (existing !== undefined) {
            if (existing.state === 'hidden' && !isHidden && hit(activeActionItemIds)) {
              items[existingIndex] = { ...existing, state: isHighlighted ? 'highlighted' : 'normal' };
            } else if (STATE_RANK[state] > STATE_RANK[existing.state]) {
              items[existingIndex] = { ...existing, state };
            }
          }
        }
        continue;
      }
      const isHidden = isItemHidden([extra.id, extra.itemId]);
      const isHighlighted =
        highlightedItemIds?.has(extra.id) === true ||
        (extra.itemId !== null && highlightedItemIds?.has(extra.itemId) === true);
      const state = stateOf(isHidden, isHighlighted);
      const existingIndex = seenItems.get(extra.id);
      if (existingIndex !== undefined) {
        const existing = items[existingIndex];
        if (existing !== undefined) {
          const keepActionVisible =
            activeActionItemIds?.has(extra.id) === true ||
            (extra.itemId !== null && activeActionItemIds?.has(extra.itemId) === true);
          if (existing.state === 'hidden' && !isHidden && keepActionVisible) {
            items[existingIndex] = { ...existing, state: isHighlighted ? 'highlighted' : 'normal' };
          } else if (STATE_RANK[state] > STATE_RANK[existing.state]) {
            items[existingIndex] = { ...existing, state };
          }
        }
        continue;
      }
      seenItems.set(extra.id, items.length);
      const extraAnchorId = extra.interactionAnchorId ?? extra.id;
      const anchorAt = sceneAnchorPoint(scene, extraAnchorId);
      const spot = extra.spotKey !== undefined ? roomSpots?.[extra.spotKey] : undefined;
      const basePos =
        anchorAt !== null
          ? anchorAt
          : spot !== undefined
            ? { x: spot.x, y: spot.y }
            : anchorProp !== undefined
              ? (scenePropPoint(scene, anchorProp.id, extra.offsetX ?? 0) ?? spawn)
              : (sceneSpawnPoint(scene, extra.offsetX ?? 0.5) ?? spawn);
      items.push({
        id: extra.id,
        position: basePos,
        state,
        ...(anchorAt !== null ? { anchorId: extraAnchorId } : {}),
      });
    }
    if (activeActionItemIds !== undefined) {
      for (const id of activeActionItemIds) {
        if (seenItems.has(id)) continue;
        seenItems.set(id, items.length);
        items.push({ id, position: null, state: 'normal' });
      }
    }

    const housePhase = houseScript['headlessPhase'];
    const housePhaseNow = typeof housePhase === 'string' ? housePhase : 'task';

    // A person who is the right input is marked by a guide item: no position (the stage hangs the
    // guide over the live actor and makes no box for it), always after the room's own things, so
    // the one guide the stage draws is over the person. Only someone who is on stage is marked.
    if (familyHouse !== null) {
      const highlightedNpcIds =
        houseTargets !== null
          ? houseTargets.npcIds
          : familyHouseHighlightNpcIds(
              roomId,
              familyHouse.step,
              housePhaseNow,
              familyHouse.heldItemId,
              houseScript,
            );
      for (const npcId of highlightedNpcIds) {
        const guideId = guideActorItemId(npcId);
        if (npcId === PLAYER_ACTOR_ID || !seenActors.has(npcId) || seenItems.has(guideId)) continue;
        seenItems.set(guideId, items.length);
        items.push({ id: guideId, position: null, state: 'highlighted' });
      }
    }

    // A door glows when it leads toward the step's room, and when the door itself is what the
    // step asks for (knock, open, close).
    const askedDoorIds =
      familyHouse === null
        ? null
        : houseTargets !== null
          ? houseTargets.doorIds
          : familyHouseHighlightDoorIds(
              roomId,
              familyHouse.step,
              housePhaseNow,
              familyHouse.heldItemId,
              houseScript,
            );
    const seenDoorways = new Set<string>();
    for (const doorway of scene.doorways) {
      if (seenDoorways.has(doorway.id)) continue;
      seenDoorways.add(doorway.id);
      const isOpen =
        doorway.id === 'door_to_living' &&
        (worldFlags['porchDoor'] === 'open' || houseScript['porchDoor'] === 'open');
      doorways.push({
        id: doorway.id,
        open: isOpen,
        highlighted:
          doorway.id === familyHouse?.doorTarget || askedDoorIds?.has(doorway.id) === true,
      });
    }
    // The same doors as apertures, and the porch window's shutters with them once the story says
    // whether they are open: the stage opens and shuts them, and switches what a tap there hits.
    for (const { id, open, highlighted } of doorways) apertures.push({ id, open, highlighted });
    if (shuttersOpen !== null && scene.shutterApertureIds?.includes(FRONT_WINDOW_APERTURE_ID) === true) {
      const pane = scene.props.find((prop) => prop.id === FRONT_WINDOW_APERTURE_ID);
      const paneId = pane?.touchAreaId ?? FRONT_WINDOW_APERTURE_ID;
      apertures.push({
        id: FRONT_WINDOW_APERTURE_ID,
        open: shuttersOpen,
        highlighted: items.some((item) => item.id === paneId && item.state === 'highlighted'),
      });
    }
  }

  return {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: roomId ?? state.currentRoomId ?? state.currentBuildingId,
    buildingId: state.currentBuildingId,
    roomId,
    timeBlock: state.timeBlock,
    actors,
    items,
    doorways,
    ...(scene !== null ? { apertures } : {}),
    camera:
      actors.length === 0 ? { mode: 'overview' } : { mode: 'follow', actorId: PLAYER_ACTOR_ID },
    reducedMotion,
  };
}

export interface DefaultStageFactoryOptions {
  readonly pack: TownPack;
  readonly allowFallbackScene?: boolean;
}

export function createDefaultTownStageFactory(
  options: DefaultStageFactoryOptions,
): TownStageFactory<HTMLElement> {
  const activePack = prepareActiveTownPack(options.pack);
  const scenes = buildActiveTownScenes(Object.values(activePack.rooms));
  const sceneResolver = (sceneId: string): StageSceneDescriptor | null => {
    const scene = scenes[sceneId] ?? getTownScene(sceneId);
    return scene ?? null;
  };
  const inner = createTownStageFactory({
    sceneResolver,
    allowFallbackScene: options.allowFallbackScene ?? true,
  });
  return {
    create(mount, stageOptions) {
      return inner.create(mount, {
        ...stageOptions,
        quality: {
          maxPixelRatio: Math.min(
            stageOptions.quality.maxPixelRatio,
            MOBILE_TOWN_STAGE_QUALITY.maxPixelRatio,
          ),
          shadows: MOBILE_TOWN_STAGE_QUALITY.shadows,
          floatEnvironmentMaps: MOBILE_TOWN_STAGE_QUALITY.floatEnvironmentMaps,
        },
      });
    },
  };
}
