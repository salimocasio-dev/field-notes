import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import type { StageSceneDescriptor } from '../types.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addBox,
  addFramedPainting,
  addLightQuads,
  buildInteriorShell,
  GeometryBatcher,
  markHitDisabled,
} from './shared.ts';

const BEDROOM_HANDLED_ARCH_IDS = new Set<string>([
  'bedroom_room_space',
  'bedroom_afternoon_window',
  'bedroom_night_painting',
  'bedroom_nightstand_table',
  'bedroom_wall_shelf_support',
  'bedroom_woven_rug',
  'bedroom_entry_mat',
  'bedroom_shelf_plant',
]);

export function buildFamilyHouseBedroom(
  root: THREE.Group,
  _descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const { cutawayWalls } = buildInteriorShell(
    root,
    reg,
    mats,
    {
      width: 7.6,
      depth: 6.6,
      wallHeight: 3.0,
      floorMat: mats.terracottaTile,
      wallMat: mats.bedroomPlaster,
      hasBackWindow: { x: 1.65 },
    },
    shadowsEnabled,
  );

  const northWall = cutawayWalls.find((w) => w.side === 'north')?.object ?? root;
  const winX = 1.65;
  const winZ = -3.18;

  const bookCoralMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(212, 128, 86), roughness: 0.72 }),
  );
  const bookTealMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(58, 132, 138), roughness: 0.72 }),
  );
  const bookOchreMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(224, 178, 76), roughness: 0.72 }),
  );

  const batch = new GeometryBatcher();

  // Sheer curtains & brass rod framing north bedroom window
  batch.add(mats.brass, 2.2, 0.04, 0.04, winX, 2.55, winZ + 0.05);
  batch.add(mats.sheerCurtain, 0.36, 1.96, 0.07, winX - 0.86, 1.58, winZ + 0.06);
  batch.add(mats.sheerCurtain, 0.36, 1.96, 0.07, winX + 0.86, 1.58, winZ + 0.06);

  // Mahogany nightstand (0.18, 0, -2.62) aligned with bedroom_lamp & bedroom_alarm_clock
  batch.add(mats.mahogany, 0.72, 0.05, 0.64, 0.18, 0.575, -2.62);
  batch.add(mats.mahoganyTrim, 0.64, 0.24, 0.56, 0.18, 0.43, -2.62);
  batch.add(mats.doorFieldWood, 0.54, 0.18, 0.03, 0.18, 0.43, -2.33);
  batch.add(mats.brass, 0.045, 0.045, 0.04, 0.18, 0.43, -2.3);
  for (const [lx, lz] of [
    [-0.12, -2.88],
    [0.48, -2.88],
    [-0.12, -2.36],
    [0.48, -2.36],
  ] as const) {
    batch.add(mats.mahoganyTrim, 0.06, 0.31, 0.06, lx, 0.155, lz);
  }

  batch.flush(root, reg, shadowsEnabled);

  // North-wall mounted coqui_night painting, wooden shelf, books, and miniature potted plant
  addFramedPainting(northWall, reg, mats, 'coqui_night', -1.55, 1.95, -3.26, 0, 1, shadowsEnabled);

  const shelfGroup = new THREE.Group();
  shelfGroup.name = 'bedroom_wall_shelf_group';
  const shelfBatch = new GeometryBatcher();
  shelfBatch.add(mats.mahogany, 0.92, 0.045, 0.24, 0.18, 1.66, -3.15);
  shelfBatch.add(mats.mahoganyTrim, 0.045, 0.14, 0.18, -0.18, 1.57, -3.18);
  shelfBatch.add(mats.mahoganyTrim, 0.045, 0.14, 0.18, 0.54, 1.57, -3.18);
  shelfBatch.add(bookCoralMat, 0.22, 0.055, 0.16, -0.08, 1.71, -3.15);
  shelfBatch.add(bookTealMat, 0.2, 0.05, 0.15, -0.07, 1.762, -3.15);
  shelfBatch.add(bookOchreMat, 0.18, 0.045, 0.14, -0.06, 1.81, -3.15);
  shelfBatch.add(mats.terracottaPot, 0.15, 0.14, 0.15, 0.44, 1.755, -3.14);
  shelfBatch.add(mats.soilDark, 0.12, 0.025, 0.12, 0.44, 1.82, -3.14);
  shelfBatch.add(mats.foliageGreen, 0.16, 0.14, 0.16, 0.44, 1.9, -3.14);
  shelfBatch.add(mats.foliageGreen, 0.11, 0.1, 0.11, 0.39, 1.94, -3.1);
  shelfBatch.flush(shelfGroup, reg, shadowsEnabled);
  northWall.add(shelfGroup);

  // Woven bedroom rug
  const rugMesh = addBox(
    root,
    reg,
    3.1,
    0.018,
    2.2,
    mats.bedroomRug,
    0.25,
    0.009,
    0.35,
    false,
    true,
    shadowsEnabled,
  );
  rugMesh.name = 'bedroom_woven_rug_mesh';

  // Warm diagonal afternoon sunbeam & floor patch from north window
  addLightQuads(root, reg, mats.sunbeamMat, [
    [
      { x: winX - 0.5, y: 2.3, z: -3.22 },
      { x: winX + 0.5, y: 2.3, z: -3.22 },
      { x: winX + 0.68, y: 0.01, z: -0.95 },
      { x: winX - 0.42, y: 0.01, z: -0.95 },
    ],
  ]);
  const patchGeo = reg.trackGeometry(new THREE.PlaneGeometry(1.36, 1.65));
  patchGeo.rotateX(-Math.PI / 2);
  const patchMesh = new THREE.Mesh(patchGeo, mats.sunPatch);
  patchMesh.position.set(winX + 0.08, 0.012, -1.75);
  markHitDisabled(patchMesh);
  root.add(patchMesh);

  return {
    handledArchPropIds: BEDROOM_HANDLED_ARCH_IDS,
    cutawayWalls,
  };
}
