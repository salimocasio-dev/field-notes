import * as THREE from 'three';
import type { ActorState } from './stage-helpers.ts';
import type { CharacterPoseDiagnostics, StageRigDiagnostics } from './types.ts';

export function measureStageRigDiagnostics(
  sceneId: string,
  actors: ReadonlyMap<string, ActorState>,
): StageRigDiagnostics {
  const headPos = new THREE.Vector3();
  const handPos = new THREE.Vector3();
  const socketPos = new THREE.Vector3();
  const leftFootPos = new THREE.Vector3();
  const rightFootPos = new THREE.Vector3();
  const localLeftFoot = new THREE.Vector3();
  const localRightFoot = new THREE.Vector3();
  const hipsPos = new THREE.Vector3();
  const round3 = (v: number): number => Math.round(v * 1000) / 1000;

  const measure = (actor: ActorState): CharacterPoseDiagnostics => {
    const { rig } = actor;
    rig.root.updateMatrixWorld(true);
    if (rig.headBone) {
      rig.headBone.getWorldPosition(headPos);
    } else {
      rig.root.getWorldPosition(headPos);
    }
    if (rig.rightHandBone) {
      rig.rightHandBone.getWorldPosition(handPos);
    } else {
      rig.handSocket.getWorldPosition(handPos);
    }
    rig.handSocket.getWorldPosition(socketPos);
    if (rig.leftFootBone) {
      rig.leftFootBone.getWorldPosition(leftFootPos);
    } else {
      rig.root.getWorldPosition(leftFootPos);
    }
    if (rig.rightFootBone) {
      rig.rightFootBone.getWorldPosition(rightFootPos);
    } else {
      rig.root.getWorldPosition(rightFootPos);
    }

    localLeftFoot.copy(leftFootPos);
    localRightFoot.copy(rightFootPos);
    rig.root.worldToLocal(localLeftFoot);
    rig.root.worldToLocal(localRightFoot);

    if (rig.hipsBone) {
      rig.hipsBone.getWorldPosition(hipsPos);
    } else {
      rig.root.getWorldPosition(hipsPos);
    }

    return {
      id: actor.id,
      headY: round3(headPos.y),
      handY: round3(handPos.y),
      handSocketY: round3(socketPos.y),
      handToHeadDy: round3(handPos.y - headPos.y),
      handToHeadDist: round3(handPos.distanceTo(headPos)),
      hasHeldProp: rig.heldPropGroup !== null,
      leftFootY: round3(leftFootPos.y),
      rightFootY: round3(rightFootPos.y),
      footDeltaY: round3(Math.abs(leftFootPos.y - rightFootPos.y)),
      footDeltaZ: round3(Math.abs(localLeftFoot.z - localRightFoot.z)),
      hipsY: round3(hipsPos.y),
      shoulderY: round3(hipsPos.y + 0.35),
      animState: actor.activeWalkRequestId ? 'walk' : actor.poseKind,
    };
  };

  const all = Array.from(actors.values());
  const player = all.find((a) => a.kind === 'player') ?? null;
  const npcs = all.filter((a) => a.kind === 'npc');
  return {
    sceneId,
    player: player ? measure(player) : null,
    npcs: npcs.map(measure),
  };
}
