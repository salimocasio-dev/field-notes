import {
  MOBILE_TOWN_STAGE_QUALITY,
  TOWN_STAGE_CONTRACT_VERSION,
  type TownPack,
  type TownPoint,
  type TownSave,
  type TownSnapshot,
  type TownStageActorView,
  type TownStageAnimation,
  type TownStageDoorwayView,
  type TownStageFactory,
  type TownStageItemView,
  type TownStageSnapshot,
} from '@coqui/contracts';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import {
  buildActiveTownScenes,
  getTownScene,
  isRetiredTownRoom,
  worldPointToLayout,
} from '@coqui/town-scenes';
import { createTownStageFactory, type StageSceneDescriptor } from '@coqui/town-stage';
import { roomCast, type FamilyHouseView } from '@coqui/world';
import { toStageAppearance } from './creator-catalog.ts';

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
  readonly highlightedItemIds?: ReadonlySet<string>;
  readonly hiddenItemIds?: ReadonlySet<string>;
  readonly activeSpeakerId?: string | null;
}

export function buildTownStageSnapshot(input: BuildTownStageSnapshotInput): TownStageSnapshot {
  const {
    pack,
    state,
    worldFlags,
    playerAt,
    reducedMotion,
    familyHouse = null,
    highlightedItemIds,
    hiddenItemIds,
    activeSpeakerId = null,
  } = input;

  const roomId = resolveActiveRoomId(pack, state);
  const scene = roomId === null ? null : getTownScene(roomId);
  const rawLifeStage = worldFlags['lifeStage'];
  const lifeStage =
    rawLifeStage === 'a1_kid' || rawLifeStage === 'a2_adult' ? rawLifeStage : null;

  const actors: TownStageActorView[] = [];
  const items: TownStageItemView[] = [];
  const doorways: TownStageDoorwayView[] = [];

  if (scene !== null) {
    const spawn = worldPointToLayout(scene.floorSpace, scene.spawn);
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
    cast.forEach(({ npc }, index) => {
      if (seenActors.has(npc.id)) return;
      seenActors.add(npc.id);
      const anchor = scene.npcs.find((candidate) => candidate.npcId === npc.id);
      const position =
        anchor === undefined
          ? worldPointToLayout(scene.floorSpace, {
              ...scene.spawn,
              x: scene.spawn.x + (index + 1) * 0.9,
            })
          : worldPointToLayout(scene.floorSpace, anchor.position);
      const animation: TownStageAnimation =
        !reducedMotion && activeSpeakerId === npc.id ? 'talk' : 'idle';
      actors.push({
        id: npc.id,
        kind: 'npc',
        position,
        heading: headingOf(anchor?.rotationY ?? 0),
        animation,
        appearance: null,
      });
    });

    const seenItems = new Set<string>();
    for (const prop of scene.props) {
      if (!prop.interactive) continue;
      const itemId = prop.touchAreaId ?? prop.id;
      if (seenItems.has(itemId)) continue;
      seenItems.add(itemId);
      const isHidden =
        hiddenItemIds?.has(itemId) === true ||
        (prop.itemId !== null && hiddenItemIds?.has(prop.itemId) === true);
      const isHighlighted =
        highlightedItemIds?.has(itemId) === true ||
        (prop.itemId !== null && highlightedItemIds?.has(prop.itemId) === true);
      items.push({
        id: itemId,
        position: null,
        state: isHidden ? 'hidden' : isHighlighted ? 'highlighted' : 'normal',
      });
    }

    const seenDoorways = new Set<string>();
    for (const doorway of scene.doorways) {
      if (seenDoorways.has(doorway.id)) continue;
      seenDoorways.add(doorway.id);
      const isOpen =
        doorway.id === 'door_to_living' && worldFlags['porchDoor'] === 'open';
      doorways.push({
        id: doorway.id,
        open: isOpen,
        highlighted: doorway.id === familyHouse?.doorTarget,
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
