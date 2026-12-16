import { buildingById, type CharacterAppearance, type TownSave } from '@coqui/contracts';
import type { WorldState } from './world-state';
import { copyAppearance } from './world-state';
import { isA1GraduationReady, shouldTriggerGrowUp } from './unlocks';

export interface A1StageExamHandoff {
  readonly kind: 'stageExam';
  readonly stage: 'a1';
  readonly format: 'dele';
}

export interface TownMoveOut {
  readonly kind: 'movedOut';
  readonly buildingId: string;
  readonly roomId: string;
  readonly save: TownSave;
}

export function a1StageExamHandoff(world: WorldState): A1StageExamHandoff | null {
  return world.learnerLevel === 'a1' && !world.movedOut && isA1GraduationReady(world.pack, world.progress)
    ? { kind: 'stageExam', stage: 'a1', format: 'dele' } : null;
}

export function mayMoveOut(world: WorldState, save: TownSave): boolean {
  return shouldTriggerGrowUp({ learnerLevel: world.learnerLevel }, world.progress, save, world.growUpHandledInSession);
}

export function moveOut(world: WorldState, save: TownSave, appearance?: CharacterAppearance): boolean {
  const home = buildingById(world.pack.layout, world.homeBuildingId);
  if (home === null || home.id === 'family_house' || !mayMoveOut(world, save) ||
      world.pack.rooms[home.entryRoomId]?.buildingId !== home.id) return false;
  world.growUpHandledInSession = true;
  world.lifeStage = 'a2_adult';
  world.movedOutFlag = true;
  world.currentBuildingId = home.id;
  world.currentRoomId = home.entryRoomId;
  world.armedBedTouchAreaId = null;
  world.a1ExtraIntroQueue = [];
  if (appearance !== undefined) world.appearance = copyAppearance(appearance);
  world.clearPrompt();
  return true;
}
