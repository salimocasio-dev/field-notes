import {
  TOWN_STAGE_CONTRACT_VERSION,
  type TownPack,
  type TownPoint,
  type TownSave,
  type TownSnapshot,
  type TownStageActorView,
  type TownStageAnimation,
  type TownStageSnapshot,
} from '@coqui/contracts';
import { getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import { roomCast } from '@coqui/world';

export const PLAYER_ID = 'player';

// Everyone here stands still. The stage itself holds that pose under reduced motion, from the
// snapshot's `reducedMotion`.
const animation: TownStageAnimation = 'idle';

/** The yaw of a scene anchor as a stage heading. */
const headingOf = (yaw: number): number => yaw - Math.PI / 2;

/** The room to draw: the save's, else the first room of its building that has a scene. */
export function homeRoomId(pack: TownPack, state: TownSnapshot): string | null {
  if (state.currentRoomId !== null && getTownScene(state.currentRoomId) !== null) {
    return state.currentRoomId;
  }
  const rooms = Object.values(pack.rooms)
    .filter((room) => room.buildingId === state.currentBuildingId && getTownScene(room.id) !== null)
    .map((room) => room.id)
    .sort();
  return rooms[0] ?? null;
}

export interface HomeSnapshotInput {
  readonly pack: TownPack;
  readonly state: TownSnapshot;
  readonly worldFlags: TownSave['worldFlags'];
  /** Where the player walked to in this room; null is the room's start. */
  readonly playerAt: TownPoint | null;
  readonly reducedMotion: boolean;
}

/** The room of the save with the player and whoever is there. It reads; it changes nothing. */
export function homeSnapshot(input: HomeSnapshotInput): TownStageSnapshot {
  const { pack, state, worldFlags, playerAt, reducedMotion } = input;
  const roomId = homeRoomId(pack, state);
  const scene = roomId === null ? null : getTownScene(roomId);
  const lifeStage = worldFlags['lifeStage'];
  const actors: TownStageActorView[] = [];
  if (scene !== null) {
    const start = worldPointToLayout(scene.floorSpace, scene.spawn);
    const player = playerAt ?? start;
    actors.push({
      id: PLAYER_ID,
      kind: 'player',
      position: player,
      heading: headingOf(0),
      animation,
      appearance: state.appearance,
    });
    const cast = roomCast(
      pack,
      { ...state, currentRoomId: roomId },
      lifeStage === 'a1_kid' || lifeStage === 'a2_adult' ? lifeStage : null,
      worldFlags,
    );
    cast.forEach(({ npc }, i) => {
      const anchor = scene.npcs.find((candidate) => candidate.npcId === npc.id);
      actors.push({
        id: npc.id,
        kind: 'npc',
        // Without a place of its own here (a parent walking along) it stands beside the player.
        position:
          anchor === undefined
            ? worldPointToLayout(scene.floorSpace, {
                ...scene.spawn,
                x: scene.spawn.x + (i + 1) * 0.9,
              })
            : worldPointToLayout(scene.floorSpace, anchor.position),
        heading: headingOf(anchor?.rotationY ?? 0),
        animation,
        appearance: null,
      });
    });
  }
  return {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: roomId ?? state.currentRoomId ?? state.currentBuildingId,
    buildingId: state.currentBuildingId,
    roomId,
    timeBlock: state.timeBlock,
    actors,
    items: [],
    doorways: [],
    camera:
      actors.length === 0 ? { mode: 'overview' } : { mode: 'follow', actorId: PLAYER_ID },
    reducedMotion,
  };
}
