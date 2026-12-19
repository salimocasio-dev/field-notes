import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import type { CutawayWallSide } from '../occlusion.ts';
import type { StageSceneDescriptor } from '../types.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addCaribbeanSkyDome,
  addFloorWallAoStrip,
  addPlasterArches,
  GeometryBatcher,
  markHitDisabled,
  setShadowFlags,
} from './shared.ts';

const PATIO_HANDLED_ARCH_IDS = new Set<string>([
  'patio_festoon_light_1',
  'patio_festoon_light_2',
  'patio_festoon_light_3',
  'patio_entry_mat',
]);

function buildFestoonStringLights(
  parent: THREE.Group,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
): { readonly bulbMat: THREE.MeshStandardMaterial } {
  const cableMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(44, 34, 28), roughness: 0.85 }),
  );
  const bulbMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(255, 232, 168),
      emissive: srgbTone(255, 206, 108),
      emissiveIntensity: 1.45,
      roughness: 0.25,
    }),
  );

  const strands: ReadonlyArray<{
    readonly a: THREE.Vector3;
    readonly b: THREE.Vector3;
    readonly sag: number;
  }> = [
    { a: new THREE.Vector3(-4.0, 2.74, -2.55), b: new THREE.Vector3(4.0, 2.74, -1.7), sag: 0.34 },
    { a: new THREE.Vector3(-4.0, 2.74, -0.35), b: new THREE.Vector3(4.0, 2.74, 0.45), sag: 0.38 },
    { a: new THREE.Vector3(-4.0, 2.74, 1.85), b: new THREE.Vector3(4.0, 2.74, 2.35), sag: 0.32 },
  ];

  const bulbGeo = reg.trackGeometry(new THREE.SphereGeometry(0.055, 8, 8));
  const socketGeo = reg.trackGeometry(new THREE.CylinderGeometry(0.025, 0.03, 0.05, 8));
  const bulbMatrices: THREE.Matrix4[] = [];
  const socketMatrices: THREE.Matrix4[] = [];

  for (const strand of strands) {
    const mid = strand.a.clone().add(strand.b).multiplyScalar(0.5);
    mid.y -= strand.sag;
    const curve = new THREE.CatmullRomCurve3([strand.a, mid, strand.b]);
    const tubeGeo = reg.trackGeometry(new THREE.TubeGeometry(curve, 16, 0.012, 5, false));
    const tubeMesh = new THREE.Mesh(tubeGeo, cableMat);
    markHitDisabled(tubeMesh);
    parent.add(tubeMesh);

    const bulbs = 7;
    for (let i = 1; i <= bulbs; i += 1) {
      const p = curve.getPoint(i / (bulbs + 1));
      socketMatrices.push(new THREE.Matrix4().makeTranslation(p.x, p.y - 0.035, p.z));
      bulbMatrices.push(new THREE.Matrix4().makeTranslation(p.x, p.y - 0.085, p.z));
    }
  }

  const socketInst = new THREE.InstancedMesh(socketGeo, mats.brass, socketMatrices.length);
  const bulbInst = new THREE.InstancedMesh(bulbGeo, bulbMat, bulbMatrices.length);
  socketMatrices.forEach((m, i) => socketInst.setMatrixAt(i, m));
  bulbMatrices.forEach((m, i) => bulbInst.setMatrixAt(i, m));
  socketInst.instanceMatrix.needsUpdate = true;
  bulbInst.instanceMatrix.needsUpdate = true;
  markHitDisabled(socketInst);
  markHitDisabled(bulbInst);
  reg.trackObjectTree(socketInst);
  reg.trackObjectTree(bulbInst);
  parent.add(socketInst);
  parent.add(bulbInst);

  return { bulbMat };
}

export function buildFamilyHousePatio(
  root: THREE.Group,
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  addCaribbeanSkyDome(root, reg);

  // Pavers end 20 cm inside each side boundary. The arches and coping
  // extend 40 cm above the courtyard's perimeter wall.
  const hw = descriptor.shell.halfW - 0.2;
  const hd = descriptor.shell.halfD;
  const width = hw * 2;
  const depth = hd * 2;
  const wallH = descriptor.shell.wallHeight + 0.4;
  const wallT = 0.24;

  // Matte warm horizon apron & coral paver courtyard floor
  const apronMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(212, 184, 146),
      roughness: 0.96,
      metalness: 0,
    }),
  );
  const floorGroup = new THREE.Group();
  floorGroup.name = 'patio_courtyard_floor';
  const floorBatch = new GeometryBatcher();
  floorBatch.add(apronMat, 48, 0.12, 48, 0, -0.34, 0, { castShadow: false, receiveShadow: false });
  floorBatch.add(mats.plinthStone, width + 0.56, 0.24, depth + 0.56, 0, -0.25, 0);
  floorBatch.add(mats.patioCoralPavers, width, 0.06, depth, 0, -0.03, 0, { castShadow: false });
  floorBatch.flush(floorGroup, reg, shadowsEnabled);
  root.add(floorGroup);

  const cutawayWalls: { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[] = [];

  // North courtyard wall with decorative recessed plaster arches & barrel-tile coping
  const alcoveBackMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(64, 46, 36),
      roughness: 0.94,
      metalness: 0,
    }),
  );
  const northGroup = new THREE.Group();
  northGroup.name = 'wall_north';
  const nBatch = new GeometryBatcher();
  nBatch.add(mats.patioStucco, width + wallT * 2, wallH, wallT, 0, wallH * 0.5, -hd - wallT * 0.5);
  nBatch.add(mats.terracottaRoof, width + wallT * 2 + 0.08, 0.1, wallT + 0.1, 0, wallH + 0.05, -hd - wallT * 0.5);
  nBatch.add(mats.plinthStone, width, 0.22, 0.06, 0, 0.11, -hd + 0.03);
  for (const ax of [-1.65, 1.65]) {
    nBatch.add(alcoveBackMat, 1.32, 1.24, 0.04, ax, 0.86, -hd + 0.025, { castShadow: false });
    nBatch.add(mats.creamTrim, 0.14, 1.28, 0.09, ax - 0.72, 0.86, -hd + 0.04);
    nBatch.add(mats.creamTrim, 0.14, 1.28, 0.09, ax + 0.72, 0.86, -hd + 0.04);
    nBatch.add(mats.creamTrim, 1.58, 0.08, 0.14, ax, 0.24, -hd + 0.05);
  }
  nBatch.flush(northGroup, reg, shadowsEnabled);
  for (const ax of [-1.65, 1.65]) {
    const archLunetteGeo = reg.trackGeometry(new THREE.CircleGeometry(0.68, 20, 0, Math.PI));
    const lunette = new THREE.Mesh(archLunetteGeo, alcoveBackMat);
    lunette.scale.set(1, 1.12, 1);
    lunette.position.set(ax, 1.48, -hd + 0.04);
    markHitDisabled(lunette);
    northGroup.add(lunette);
  }
  addPlasterArches(
    northGroup,
    reg,
    mats.creamTrim,
    [
      { x: -1.65, y: 1.48, z: -hd + 0.05, radius: 0.72, rise: 1.15 },
      { x: 1.65, y: 1.48, z: -hd + 0.05, radius: 0.72, rise: 1.15 },
    ],
    shadowsEnabled,
  );
  addFloorWallAoStrip(northGroup, reg, mats, width, 0.44, 0, 0.005, -hd + 0.22);
  root.add(northGroup);
  cutawayWalls.push({ side: 'north', object: northGroup });

  // West courtyard wall
  const westGroup = new THREE.Group();
  westGroup.name = 'wall_west';
  const wBatch = new GeometryBatcher();
  wBatch.add(mats.patioStucco, wallT, wallH, depth, -hw - wallT * 0.5, wallH * 0.5, 0);
  wBatch.add(mats.terracottaRoof, wallT + 0.1, 0.1, depth + 0.08, -hw - wallT * 0.5, wallH + 0.05, 0);
  wBatch.add(mats.plinthStone, 0.06, 0.22, depth, -hw + 0.03, 0.11, 0);
  wBatch.flush(westGroup, reg, shadowsEnabled);
  addFloorWallAoStrip(westGroup, reg, mats, depth, 0.44, -hw + 0.22, 0.005, 0, Math.PI * 0.5);
  root.add(westGroup);
  cutawayWalls.push({ side: 'west', object: westGroup });

  // East courtyard wall
  const eastGroup = new THREE.Group();
  eastGroup.name = 'wall_east';
  const eBatch = new GeometryBatcher();
  eBatch.add(mats.patioStucco, wallT, wallH, depth, hw + wallT * 0.5, wallH * 0.5, 0);
  eBatch.add(mats.terracottaRoof, wallT + 0.1, 0.1, depth + 0.08, hw + wallT * 0.5, wallH + 0.05, 0);
  eBatch.add(mats.plinthStone, 0.06, 0.22, depth, hw - 0.03, 0.11, 0);
  eBatch.flush(eastGroup, reg, shadowsEnabled);
  addFloorWallAoStrip(eastGroup, reg, mats, depth, 0.44, hw - 0.22, 0.005, 0, -Math.PI * 0.5);
  root.add(eastGroup);
  cutawayWalls.push({ side: 'east', object: eastGroup });

  // Instanced terracotta coping ridge tiles atop courtyard walls
  const capGeo = reg.trackGeometry(
    new THREE.CylinderGeometry(0.065, 0.072, 0.36, 7, 1, false, 0, Math.PI),
  );
  capGeo.rotateZ(Math.PI * 0.5);
  const northCaps = 22;
  const sideCaps = 18;
  const capMesh = new THREE.InstancedMesh(capGeo, mats.terracottaRoof, northCaps + sideCaps * 2);
  capMesh.name = 'patio_wall_coping_tiles';
  setShadowFlags(capMesh, shadowsEnabled, shadowsEnabled);
  markHitDisabled(capMesh);
  const dummy = new THREE.Object3D();
  let cIdx = 0;
  for (let i = 0; i < northCaps; i += 1) {
    dummy.position.set(-hw + 0.18 + (i / (northCaps - 1)) * (width - 0.36), wallH + 0.11, -hd - wallT * 0.5);
    dummy.rotation.set(0, Math.PI * 0.5, 0);
    dummy.updateMatrix();
    capMesh.setMatrixAt(cIdx++, dummy.matrix);
  }
  for (const sx of [-hw - wallT * 0.5, hw + wallT * 0.5]) {
    for (let i = 0; i < sideCaps; i += 1) {
      dummy.position.set(sx, wallH + 0.11, -hd + 0.2 + (i / (sideCaps - 1)) * (depth - 0.4));
      dummy.rotation.set(0, 0, 0);
      dummy.updateMatrix();
      capMesh.setMatrixAt(cIdx++, dummy.matrix);
    }
  }
  capMesh.instanceMatrix.needsUpdate = true;
  reg.trackObjectTree(capMesh);
  root.add(capMesh);

  // Overhead festoon string lights (note: outdoor patio intentionally omits south cutaway wall!)
  const lightsGroup = new THREE.Group();
  lightsGroup.name = 'patio_festoon_lights';
  const { bulbMat } = buildFestoonStringLights(lightsGroup, mats, reg);
  root.add(lightsGroup);

  return {
    handledArchPropIds: PATIO_HANDLED_ARCH_IDS,
    cutawayWalls,
    update(_dt: number, elapsed: number, reducedMotion: boolean): void {
      bulbMat.emissiveIntensity = reducedMotion ? 1.45 : 1.35 + Math.sin(elapsed * 2.2) * 0.18;
    },
  };
}
