import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import { buildFamilyHouseBedroomScene } from '../scenes/rooms/family-house.ts';
import type { StageSceneDescriptor } from '../types.ts';
import { createFeatheredRadialCanvas } from './artwork-materials.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addBox,
  addFloorWallAoStrip,
  addFramedPainting,
  addLightQuads,
  buildInteriorShell,
  houseWindow,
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
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const backWindow = houseWindow(descriptor.shell, 'north', buildFamilyHouseBedroomScene);
  const winX = backWindow.position.x;
  const { cutawayWalls } = buildInteriorShell(
    root,
    reg,
    mats,
    {
      shell: descriptor.shell,
      floorMat: mats.terracottaTile,
      wallMat: mats.bedroomPlaster,
      backWindow,
    },
    shadowsEnabled,
  );

  const northWall = cutawayWalls.find((w) => w.side === 'north')?.object ?? root;
  const westWall = cutawayWalls.find((w) => w.side === 'west')?.object ?? root;
  const winZ = backWindow.position.z + 0.09;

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
      { x: winX - 0.5, y: backWindow.position.y + 0.48, z: backWindow.position.z + 0.05 },
      { x: winX + 0.5, y: backWindow.position.y + 0.48, z: backWindow.position.z + 0.05 },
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

  // Carved mahogany colonial dresser flush against the west wall (clear of walkBounds.minX = -3.25)
  const dresserGroup = new THREE.Group();
  dresserGroup.name = 'bedroom_dresser_mesh';
  const dresserBatch = new GeometryBatcher();
  // Short carved feet
  for (const [fx, fz] of [
    [-3.72, 0.22],
    [-3.33, 0.22],
    [-3.72, 1.22],
    [-3.33, 1.22],
  ] as const) {
    dresserBatch.add(mats.mahoganyTrim, 0.07, 0.1, 0.07, fx, 0.05, fz);
  }
  // Wooden carcass body
  dresserBatch.add(mats.mahoganyTrim, 0.46, 0.7, 1.06, -3.53, 0.45, 0.72);
  // Stepped top cap
  dresserBatch.add(mats.mahogany, 0.49, 0.03, 1.1, -3.52, 0.815, 0.72);
  dresserBatch.add(mats.mahogany, 0.5, 0.03, 1.12, -3.52, 0.845, 0.72);
  // Three inset drawer fronts & brass drawer pulls facing east into the room
  for (const dy of [0.67, 0.45, 0.23] as const) {
    dresserBatch.add(mats.doorFieldWood, 0.025, 0.175, 0.94, -3.29, dy, 0.72);
    dresserBatch.add(mats.brass, 0.035, 0.035, 0.05, -3.275, dy, 0.48);
    dresserBatch.add(mats.brass, 0.035, 0.035, 0.05, -3.275, dy, 0.96);
  }
  dresserBatch.flush(dresserGroup, reg, shadowsEnabled);
  markHitDisabled(dresserGroup);
  westWall.add(dresserGroup);
  addFloorWallAoStrip(westWall, reg, mats, 1.16, 0.56, -3.51, 0.005, 0.72, Math.PI * 0.5, 'bedroom_dresser_ao');

  // Localized soft warm nightstand lamp glow (non-shadow-casting PointLight + additive radial wash)
  const lampGlowTone = srgbTone(255, 214, 148);
  const lampLight = new THREE.PointLight(lampGlowTone, 1.15, 3.4, 2);
  lampLight.name = 'bedroom_lamp_glow_light';
  lampLight.position.set(0.02, 0.98, -2.62);
  lampLight.castShadow = false;
  root.add(lampLight);

  const radialCanvas = createFeatheredRadialCanvas(lampGlowTone, 0.52, 64);
  let haloTex: THREE.Texture;
  if (radialCanvas) {
    const canvasTex = new THREE.CanvasTexture(radialCanvas);
    canvasTex.colorSpace = THREE.SRGBColorSpace;
    canvasTex.needsUpdate = true;
    haloTex = reg.trackTexture(canvasTex);
  } else {
    const fallbackData = new Uint8Array([255, 214, 148, 128]);
    const dataTex = new THREE.DataTexture(fallbackData, 1, 1, THREE.RGBAFormat);
    dataTex.colorSpace = THREE.SRGBColorSpace;
    dataTex.needsUpdate = true;
    haloTex = reg.trackTexture(dataTex);
  }
  const haloGeo = reg.trackGeometry(new THREE.PlaneGeometry(1.15, 1.15));
  const haloMat = reg.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: haloTex,
      color: lampGlowTone,
      transparent: true,
      opacity: 0.72,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
      side: THREE.DoubleSide,
    }),
  );
  const haloMesh = new THREE.Mesh(haloGeo, haloMat);
  haloMesh.name = 'bedroom_lamp_glow_halo';
  haloMesh.position.set(0.02, 0.98, -2.66);
  haloMesh.castShadow = false;
  haloMesh.receiveShadow = false;
  markHitDisabled(haloMesh);
  northWall.add(haloMesh);

  return {
    handledArchPropIds: BEDROOM_HANDLED_ARCH_IDS,
    cutawayWalls,
  };
}
