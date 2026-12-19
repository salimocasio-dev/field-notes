import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import { buildFamilyHouseBathroomScene } from '../scenes/rooms/family-house.ts';
import type { StageSceneDescriptor } from '../types.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addBox,
  addLouverSlats,
  buildInteriorShell,
  houseWindow,
  GeometryBatcher,
  markHitDisabled,
} from './shared.ts';

const BATHROOM_HANDLED_ARCH_IDS = new Set<string>([
  'bath_room_space',
  'bath_vanity_cabinet',
  'bath_wet_platform_counter',
  'bath_shower_glass_front',
  'bath_wall_mirror',
  'bath_sconce_light_l',
  'bath_sconce_light_r',
  'bath_vanity_sink',
  'bath_woven_mat',
  'bath_entry_mat',
]);

export function buildFamilyHouseBathroom(
  root: THREE.Group,
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const { cutawayWalls } = buildInteriorShell(
    root,
    reg,
    mats,
    {
      shell: descriptor.shell,
      floorMat: mats.bathMosaicFloor,
      wallMat: mats.bathWetWall,
    },
    shadowsEnabled,
  );

  const northWall = cutawayWalls.find((w) => w.side === 'north')?.object ?? root;
  const westWall = cutawayWalls.find((w) => w.side === 'west')?.object ?? root;
  const eastWall = cutawayWalls.find((w) => w.side === 'east')?.object ?? root;

  const porcelainMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(246, 244, 240), roughness: 0.2 }),
  );
  const mirrorMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(208, 228, 238),
      roughness: 0.14,
      metalness: 0.18,
    }),
  );
  const coralTowelMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(224, 134, 102), roughness: 0.86 }),
  );
  const tealTowelMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({ color: srgbTone(74, 162, 168), roughness: 0.86 }),
  );

  // Horizontal Caribbean teal wall accent stripe along north, west, and east walls
  addBox(northWall, reg, 7.12, 0.14, 0.04, mats.bathTealStripe, 0, 1.38, -3.17, false, true, shadowsEnabled);
  addBox(westWall, reg, 0.04, 0.14, 6.32, mats.bathTealStripe, -3.57, 1.38, 0, false, true, shadowsEnabled);
  addBox(eastWall, reg, 0.04, 0.14, 6.32, mats.bathTealStripe, 3.57, 1.38, 0, false, true, shadowsEnabled);

  // High frosted sunlit west window with open louvered shutters
  const westBatch = new GeometryBatcher();
  const window = houseWindow(descriptor.shell, 'west', buildFamilyHouseBathroomScene);
  // The frame sits above and forward of the frosted pane.
  const wx = window.position.x;
  const wy = window.position.y + 0.07;
  const wz = window.position.z + 0.2;
  const offset = window.width * 0.5 + 0.03;
  westBatch.add(mats.mahogany, 0.08, window.height + 0.14, window.width - 0.2, wx, wy, wz);
  westBatch.add(mats.windowGlow, 0.06, window.height - 0.06, window.width - 0.42, wx + 0.02, wy, wz, { castShadow: false });
  westBatch.add(mats.mahoganyShuttered, 0.06, window.height + 0.04, 0.28, wx + 0.03, wy, wz - offset);
  westBatch.add(mats.mahoganyShuttered, 0.06, window.height + 0.04, 0.28, wx + 0.03, wy, wz + offset);
  for (const z of [wz - offset, wz + offset]) {
    addLouverSlats(
      (w, h, d, _x, y) => {
        westBatch.add(mats.mahogany, d, h, w, wx + 0.04, y, z);
      },
      0,
      wy,
      0.26,
      window.height - 0.04,
    );
  }
  westBatch.flush(westWall, reg, shadowsEnabled);

  // Walk-in wet shower enclosure (x in [-3.24..-1.46], z in [-2.96..-1.14])
  const staticBatch = new GeometryBatcher();
  staticBatch.add(mats.bathMosaicFloor, 1.78, 0.14, 1.82, -2.35, 0.07, -2.05);
  staticBatch.add(mats.bathTealStripe, 1.82, 0.16, 0.1, -2.35, 0.08, -1.14);
  staticBatch.add(mats.bathTealStripe, 0.1, 0.16, 1.86, -1.44, 0.08, -2.05);

  // Brass rain showerhead, supply pipe, and mixer valve on north shower wall
  staticBatch.add(mats.brass, 0.05, 0.45, 0.05, -2.35, 2.12, -3.14);
  staticBatch.add(mats.brass, 0.05, 0.05, 0.42, -2.35, 2.34, -2.93);
  staticBatch.add(mats.brass, 0.24, 0.04, 0.24, -2.35, 2.29, -2.72);
  staticBatch.add(mats.brass, 0.14, 0.14, 0.06, -2.35, 1.18, -3.14);

  // Full-width orientation-aware shower glass brass channel framing (walk-in gap on right side of front)
  staticBatch.add(mats.brass, 1.12, 0.05, 0.05, -2.68, 2.13, -1.16);
  staticBatch.add(mats.brass, 0.05, 1.98, 0.05, -2.14, 1.14, -1.16);
  staticBatch.add(mats.brass, 0.05, 0.05, 1.84, -1.44, 2.13, -2.05);
  staticBatch.add(mats.brass, 0.05, 1.98, 0.05, -1.44, 1.14, -1.16);

  // Carved mahogany bathroom vanity (V_X = 1.0, V_Z = -2.68, V_Y = 0.84)
  const vx = 1.0;
  const vz = -2.68;
  const vy = 0.84;
  staticBatch.add(mats.mahogany, 1.62, vy - 0.06, 0.76, vx, (vy - 0.06) * 0.5, vz);
  staticBatch.add(mats.quartzCounter, 1.68, 0.06, 0.82, vx, vy - 0.03, vz + 0.02);
  staticBatch.add(mats.quartzCounter, 1.66, 0.08, 0.05, vx, vy + 0.04, -3.09);
  for (const dx of [vx - 0.42, vx + 0.42]) {
    staticBatch.add(mats.doorFieldWood, 0.68, 0.56, 0.03, dx, 0.42, vz + 0.39);
    staticBatch.add(mats.brass, 0.035, 0.09, 0.035, dx, 0.55, vz + 0.41);
  }
  staticBatch.add(porcelainMat, 0.62, 0.04, 0.44, vx + 0.28, vy + 0.005, vz);
  staticBatch.add(mats.brass, 0.04, 0.2, 0.04, vx + 0.28, vy + 0.1, vz - 0.2);
  staticBatch.add(mats.brass, 0.035, 0.035, 0.12, vx + 0.28, vy + 0.2, vz - 0.14);

  staticBatch.flush(root, reg, shadowsEnabled);

  // Transparent glass shower partitions (front + full-width Z return panel)
  const frontGlass = addBox(
    root,
    reg,
    1.08,
    1.96,
    0.03,
    mats.showerGlass,
    -2.68,
    1.13,
    -1.16,
    false,
    false,
    false,
  );
  frontGlass.name = 'bath_shower_glass_front_panel';
  const sideGlass = addBox(
    root,
    reg,
    0.03,
    1.96,
    1.8,
    mats.showerGlass,
    -1.44,
    1.13,
    -2.05,
    false,
    false,
    false,
  );
  sideGlass.name = 'bath_shower_glass_side_panel';

  // Framed vanity mirror & warm brass wall sconces mounted to north cutaway wall
  const mirrorGroup = new THREE.Group();
  mirrorGroup.name = 'bath_wall_mirror_group';
  const mirrorBatch = new GeometryBatcher();
  mirrorBatch.add(mats.mahogany, 1.38, 1.06, 0.06, vx, 1.84, -3.16);
  mirrorBatch.add(mirrorMat, 1.22, 0.9, 0.02, vx, 1.84, -3.125, { castShadow: false });
  for (const sx of [vx - 0.88, vx + 0.88]) {
    mirrorBatch.add(mats.brass, 0.08, 0.16, 0.06, sx, 1.9, -3.15);
    mirrorBatch.add(mats.warmAmberGlass, 0.12, 0.22, 0.12, sx, 2.04, -3.09, { castShadow: false });
  }
  mirrorBatch.flush(mirrorGroup, reg, shadowsEnabled);
  northWall.add(mirrorGroup);

  // Brass towel rack & folded coral/teal towels mounted to east cutaway wall
  const towelGroup = new THREE.Group();
  towelGroup.name = 'bath_towel_rack';
  const towelBatch = new GeometryBatcher();
  towelBatch.add(mats.brass, 0.1, 0.04, 0.92, 3.53, 1.54, -1.4);
  towelBatch.add(coralTowelMat, 0.06, 0.62, 0.34, 3.48, 1.24, -1.62);
  towelBatch.add(tealTowelMat, 0.06, 0.56, 0.32, 3.48, 1.27, -1.2);
  towelBatch.flush(towelGroup, reg, shadowsEnabled);
  eastWall.add(towelGroup);

  // Soft woven bath mat outside shower & diagonal west-window sun patch
  addBox(root, reg, 1.15, 0.016, 0.72, mats.bedroomRug, -2.05, 0.008, -0.42, false, true, shadowsEnabled);
  const patchGeo = reg.trackGeometry(new THREE.PlaneGeometry(1.5, 1.3));
  patchGeo.rotateX(-Math.PI / 2);
  const patchMesh = new THREE.Mesh(patchGeo, mats.sunPatch);
  patchMesh.position.set(wx + 1.26, 0.012, wz);
  markHitDisabled(patchMesh);
  root.add(patchMesh);

  return {
    handledArchPropIds: BATHROOM_HANDLED_ARCH_IDS,
    cutawayWalls,
  };
}
