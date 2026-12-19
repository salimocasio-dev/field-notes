import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';

export function makeTPoseSkeletonGltf(): {
  readonly gltf: GLTF;
  readonly restLeftHandX: number;
  readonly restRightHandX: number;
} {
  const root = new THREE.Group();

  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.82, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.18, 0);
  hips.add(spine);

  const spine01 = new THREE.Bone();
  spine01.name = 'Spine01';
  spine01.position.set(0, 0.22, 0);
  spine.add(spine01);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.2, 0);
  spine01.add(head);

  // Extended outward horizontally along +X (Left) and -X (Right) near shoulder height (T-pose)
  const leftArm = new THREE.Bone();
  leftArm.name = 'LeftArm';
  leftArm.position.set(0.2, 0.14, 0);
  spine01.add(leftArm);

  const leftForeArm = new THREE.Bone();
  leftForeArm.name = 'LeftForeArm';
  leftForeArm.position.set(0.24, 0, 0);
  leftArm.add(leftForeArm);

  const leftHand = new THREE.Bone();
  leftHand.name = 'LeftHand';
  leftHand.position.set(0.22, 0, 0);
  leftForeArm.add(leftHand);

  const rightArm = new THREE.Bone();
  rightArm.name = 'RightArm';
  rightArm.position.set(-0.2, 0.14, 0);
  spine01.add(rightArm);

  const rightForeArm = new THREE.Bone();
  rightForeArm.name = 'RightForeArm';
  rightForeArm.position.set(-0.24, 0, 0);
  rightArm.add(rightForeArm);

  const rightHand = new THREE.Bone();
  rightHand.name = 'RightHand';
  rightHand.position.set(-0.22, 0, 0);
  rightForeArm.add(rightHand);

  const leftFoot = new THREE.Bone();
  leftFoot.name = 'LeftFoot';
  leftFoot.position.set(0.11, -0.82, 0);
  hips.add(leftFoot);

  const rightFoot = new THREE.Bone();
  rightFoot.name = 'RightFoot';
  rightFoot.position.set(-0.11, -0.82, 0);
  hips.add(rightFoot);

  const bodyGeo = new THREE.BoxGeometry(0.32, 1.56, 0.2);
  bodyGeo.translate(0, 0.78, 0);
  const bodyMesh = new THREE.Mesh(bodyGeo, new THREE.MeshStandardMaterial());
  root.add(hips, bodyMesh);

  root.updateMatrixWorld(true);
  const restL = new THREE.Vector3();
  const restR = new THREE.Vector3();
  leftHand.getWorldPosition(restL);
  rightHand.getWorldPosition(restR);

  // Walk clip intentionally animates Spine + RightArm only (omitting LeftArm/ForeArms)
  // to verify buildIdleClip actively holds relaxed poses on all arm/forearm bones.
  const walkSpineTrack = new THREE.QuaternionKeyframeTrack(
    'Spine.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0, 0.08, 0, 0.996, 0, 0, 0, 1],
  );
  const walkRightArmTrack = new THREE.QuaternionKeyframeTrack(
    'RightArm.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0.25, 0, 0, 0.968, 0, 0, 0, 1],
  );
  const walkClip = new THREE.AnimationClip('walk', 1.0, [walkSpineTrack, walkRightArmTrack]);

  return {
    gltf: {
      scene: root,
      scenes: [root],
      animations: [walkClip],
      cameras: [],
      asset: { version: '2.0' },
      userData: {},
    } as unknown as GLTF,
    restLeftHandX: restL.x,
    restRightHandX: restR.x,
  };
}
