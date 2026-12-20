import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';

/** Synthetic skinned rigs shared by the stage tests; CI has no model files. */

export function makeNamedClip(name: string, boneName: string, angleZ: number, duration = 1.0): THREE.AnimationClip {
  const half = angleZ / 2;
  const sinH = Math.sin(half);
  const cosH = Math.cos(half);
  const track = new THREE.QuaternionKeyframeTrack(
    `${boneName}.quaternion`,
    [0, duration * 0.5, duration],
    [0, 0, sinH, cosH, 0, 0, sinH * 0.5, Math.sqrt(1 - sinH * sinH * 0.25), 0, 0, sinH, cosH],
  );
  return new THREE.AnimationClip(name, duration, [track]);
}

export function makeSkeletonBodyGltf(animations?: readonly THREE.AnimationClip[]): GLTF {
  const root = new THREE.Group();
  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.55, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.25, 0);
  hips.add(spine);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.3, 0);
  spine.add(head);

  const leftArm = new THREE.Bone();
  leftArm.name = 'LeftArm';
  leftArm.position.set(0.2, 0.2, 0);
  spine.add(leftArm);

  const leftForeArm = new THREE.Bone();
  leftForeArm.name = 'LeftForeArm';
  leftForeArm.position.set(0.18, -0.1, 0);
  leftArm.add(leftForeArm);

  const leftHand = new THREE.Bone();
  leftHand.name = 'LeftHand';
  leftHand.position.set(0.15, -0.1, 0);
  leftForeArm.add(leftHand);

  const rightArm = new THREE.Bone();
  rightArm.name = 'RightArm';
  rightArm.position.set(-0.2, 0.2, 0);
  spine.add(rightArm);

  const rightForeArm = new THREE.Bone();
  rightForeArm.name = 'RightForeArm';
  rightForeArm.position.set(-0.18, -0.1, 0);
  rightArm.add(rightForeArm);

  const rightHand = new THREE.Bone();
  rightHand.name = 'RightHand';
  rightHand.position.set(-0.15, -0.1, 0);
  rightForeArm.add(rightHand);

  const leftFoot = new THREE.Bone();
  leftFoot.name = 'LeftFoot';
  leftFoot.position.set(0.1, -0.55, 0);
  hips.add(leftFoot);

  const rightFoot = new THREE.Bone();
  rightFoot.name = 'RightFoot';
  rightFoot.position.set(-0.1, -0.55, 0);
  hips.add(rightFoot);

  const geo = new THREE.BoxGeometry(0.3, 1.1, 0.2);
  geo.translate(0, 0.55, 0);
  const mat = new THREE.MeshStandardMaterial();
  const mesh = new THREE.Mesh(geo, mat);
  root.add(hips, mesh);

  const walkTrack = new THREE.QuaternionKeyframeTrack(
    'RightArm.quaternion',
    [0, 0.5, 1.0],
    [0, 0, 0, 1, 0.2, 0, 0, 0.98, 0, 0, 0, 1],
  );
  const defaultWalkClip = new THREE.AnimationClip('walk', 1.0, [walkTrack]);

  return {
    scene: root,
    scenes: [root],
    animations: animations ? [...animations] : [defaultWalkClip],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

export function makeRigGltf(skullRadiusX: number, skullHeight: number): GLTF {
  const root = new THREE.Group();
  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.72, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.24, 0);
  hips.add(spine);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.28, 0);
  spine.add(head);

  const torsoGeo = new THREE.BoxGeometry(0.3, 1.24, 0.2);
  torsoGeo.translate(0, 0.62, 0);
  const torsoMesh = new THREE.Mesh(torsoGeo, new THREE.MeshStandardMaterial());

  // Skull mesh sitting strictly above Head bone (world y = 1.24)
  const skullGeo = new THREE.BoxGeometry(skullRadiusX * 2, skullHeight, skullRadiusX * 1.8);
  skullGeo.translate(0, 1.24 + skullHeight * 0.5, 0);
  const skullMesh = new THREE.Mesh(skullGeo, new THREE.MeshStandardMaterial());

  root.add(hips, torsoMesh, skullMesh);
  return {
    scene: root,
    scenes: [root],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

export function makeHairGltf(): GLTF {
  const root = new THREE.Group();
  const geo = new THREE.BoxGeometry(0.28, 0.22, 0.28);
  geo.translate(0, 0.11, 0);
  root.add(new THREE.Mesh(geo, new THREE.MeshStandardMaterial()));
  return {
    scene: root,
    scenes: [root],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

/** A walking body with a skull above the Head bone, so face gear can be fitted. */
export function makeFaceRigGltf(animations?: readonly THREE.AnimationClip[]): GLTF {
  const gltf = makeSkeletonBodyGltf(animations);
  const skull = new THREE.BoxGeometry(0.28, 0.26, 0.24);
  skull.translate(0, 1.1 + 0.13, 0);
  gltf.scene.add(new THREE.Mesh(skull, new THREE.MeshStandardMaterial()));
  return gltf;
}

/**
 * A workshop dressed actor: the GLB already holds a `hair_bun` mesh above the
 * skull and `acc_glasses_round` in front of the face, both under the Head bone.
 */
export function makeDressedRigGltf(): GLTF {
  const gltf = makeFaceRigGltf();
  const head = gltf.scene.getObjectByName('Head');
  if (!head) throw new Error('Missing Head bone');
  const hair = new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.5, 0.4), new THREE.MeshStandardMaterial());
  hair.name = 'hair_bun';
  hair.position.set(0, 0.45, 0);
  const glasses = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.05, 0.02), new THREE.MeshStandardMaterial());
  glasses.name = 'acc_glasses_round';
  glasses.position.set(0, 0.08, 0.13);
  head.add(hair, glasses);
  return gltf;
}

/** A face rig whose Head bone already carries authored meshes with these names. */
export function makeRigWithAuthoredParts(names: readonly string[]): GLTF {
  const gltf = makeFaceRigGltf();
  const head = gltf.scene.getObjectByName('Head');
  if (!head) throw new Error('Missing Head bone');
  for (const name of names) {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.05, 0.05), new THREE.MeshStandardMaterial());
    mesh.name = name;
    mesh.position.set(0, 0.1, 0.05);
    head.add(mesh);
  }
  return gltf;
}

/** A ponytail-shaped hair: skull wide, but twice as deep so the tail reaches far back. */
export function makePonytailHairGltf(): GLTF {
  const gltf = makeHairGltf();
  const mesh = gltf.scene.children[0];
  if (mesh instanceof THREE.Mesh) mesh.geometry = new THREE.BoxGeometry(0.28, 0.3, 0.6).translate(0, 0.15, -0.1);
  return gltf;
}

/** A subdivided dome of hair, so there are vertices low at the front, back and sides. */
export function makeDomeHairGltf(): GLTF {
  const gltf = makeHairGltf();
  const mesh = gltf.scene.children[0];
  if (mesh instanceof THREE.Mesh) mesh.geometry = new THREE.SphereGeometry(0.15, 24, 16).translate(0, 0.05, 0);
  return gltf;
}
