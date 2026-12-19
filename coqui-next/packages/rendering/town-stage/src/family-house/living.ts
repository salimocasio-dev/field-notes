import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import { buildFamilyHouseLivingScene } from '../scenes/rooms/family-house.ts';
import type { StageSceneDescriptor } from '../types.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addBox,
  addFramedPainting,
  addLightQuads,
  buildInteriorShell,
  houseWindow,
  GeometryBatcher,
  markHitDisabled,
} from './shared.ts';

const LIVING_HANDLED_ARCH_IDS = new Set<string>([
  'living_side_table_support',
  'living_console_table_support',
  'living_key_hook_shelf',
  'living_caribbean_rug',
  'living_entry_mat',
]);

export function buildFamilyHouseLiving(
  root: THREE.Group,
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const backWindow = houseWindow(descriptor.shell, 'north', buildFamilyHouseLivingScene);
  const winX = backWindow.position.x;
  const { cutawayWalls } = buildInteriorShell(
    root,
    reg,
    mats,
    {
      shell: descriptor.shell,
      floorMat: mats.terracottaTile,
      wallMat: mats.interiorPlaster,
      backWindow,
    },
    shadowsEnabled,
  );

  const westWall = cutawayWalls.find((w) => w.side === 'west')?.object ?? root;
  const eastWall = cutawayWalls.find((w) => w.side === 'east')?.object ?? root;

  // Sunlit window linen curtains, brass rod, warm sunbeams & floor patch
  const winZ = backWindow.position.z + 0.09;
  const batch = new GeometryBatcher();
  batch.add(mats.brass, 2.28, 0.04, 0.04, winX, 2.58, winZ + 0.06);
  batch.add(mats.linenCurtain, 0.34, 1.98, 0.08, winX - 0.88, 1.62, winZ + 0.08);
  batch.add(mats.linenCurtain, 0.34, 1.98, 0.08, winX + 0.88, 1.62, winZ + 0.08);

  // Carved mahogany side table beside sofa (-3.05, 0, -2.35)
  batch.add(mats.mahogany, 0.68, 0.05, 0.68, -3.05, 0.56, -2.35);
  batch.add(mats.mahoganyTrim, 0.58, 0.14, 0.58, -3.05, 0.47, -2.35);
  batch.add(mats.brass, 0.05, 0.04, 0.04, -3.05, 0.47, -2.04);
  for (const [lx, lz] of [
    [-3.32, -2.62],
    [-2.78, -2.62],
    [-3.32, -2.08],
    [-2.78, -2.08],
  ] as const) {
    batch.add(mats.mahoganyTrim, 0.065, 0.44, 0.065, lx, 0.22, lz);
  }

  // Entry mahogany console table on west wall (-3.76, 0, 0.98)
  batch.add(mats.mahogany, 0.52, 0.05, 0.86, -3.76, 0.74, 0.98);
  batch.add(mats.mahoganyTrim, 0.44, 0.13, 0.78, -3.76, 0.65, 0.98);
  for (const [lx, lz] of [
    [-3.97, 0.6],
    [-3.55, 0.6],
    [-3.97, 1.36],
    [-3.55, 1.36],
  ] as const) {
    batch.add(mats.mahoganyTrim, 0.06, 0.62, 0.06, lx, 0.31, lz);
  }

  batch.flush(root, reg, shadowsEnabled);

  // Caribbean diamond area rug
  const rugMesh = addBox(
    root,
    reg,
    3.6,
    0.018,
    2.4,
    mats.caribbeanRug,
    -0.3,
    0.009,
    -0.35,
    false,
    true,
    shadowsEnabled,
  );
  rugMesh.name = 'living_caribbean_rug_mesh';

  // Diagonal golden sunbeam shaft & warm floor patch from north window
  addLightQuads(root, reg, mats.sunbeamMat, [
    [
      { x: winX - 0.54, y: backWindow.position.y + 0.52, z: backWindow.position.z + 0.07 },
      { x: winX + 0.54, y: backWindow.position.y + 0.52, z: backWindow.position.z + 0.07 },
      { x: winX + 0.72, y: 0.01, z: -1.1 },
      { x: winX - 0.42, y: 0.01, z: -1.1 },
    ],
  ]);
  const sunPatchGeo = reg.trackGeometry(new THREE.PlaneGeometry(1.45, 1.85));
  sunPatchGeo.rotateX(-Math.PI / 2);
  const sunPatchMesh = new THREE.Mesh(sunPatchGeo, mats.sunPatch);
  sunPatchMesh.position.set(winX + 0.12, 0.012, -2.05);
  markHitDisabled(sunPatchMesh);
  root.add(sunPatchMesh);

  // Wall-mounted Old San Juan framed paintings & key hook shelf (attached to cutaway walls)
  addFramedPainting(westWall, reg, mats, 'flamboyan', -4.16, 1.92, -1.95, Math.PI * 0.5, 1, shadowsEnabled);
  addFramedPainting(eastWall, reg, mats, 'morro', 4.16, 1.92, 0.1, -Math.PI * 0.5, 1, shadowsEnabled);

  const keyShelf = new THREE.Group();
  keyShelf.name = 'living_key_hook_shelf_mesh';
  const shelfBatch = new GeometryBatcher();
  shelfBatch.add(mats.mahogany, 0.14, 0.05, 0.44, -4.06, 1.26, 1.16);
  shelfBatch.add(mats.mahoganyTrim, 0.04, 0.16, 0.46, -4.17, 1.32, 1.16);
  for (const hz of [1.02, 1.16, 1.3]) {
    shelfBatch.add(mats.brass, 0.05, 0.05, 0.025, -4.02, 1.22, hz);
  }
  const brassPlaqueMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(228, 186, 86), roughness: 0.3, metalness: 0.8 }),
  );
  shelfBatch.add(brassPlaqueMat, 0.01, 0.06, 0.14, -4.14, 1.34, 1.16);
  shelfBatch.flush(keyShelf, reg, shadowsEnabled);
  westWall.add(keyShelf);

  return {
    handledArchPropIds: LIVING_HANDLED_ARCH_IDS,
    cutawayWalls,
  };
}
