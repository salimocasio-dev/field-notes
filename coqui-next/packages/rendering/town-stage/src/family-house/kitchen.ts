import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import { buildFamilyHouseKitchenScene } from '../scenes/rooms/family-house.ts';
import type { StageSceneDescriptor } from '../types.ts';
import type { BespokeRoomBuildResult } from './front.ts';
import { srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addFramedPainting,
  addLightQuads,
  buildInteriorShell,
  houseWindow,
  GeometryBatcher,
  markHitDisabled,
} from './shared.ts';

const KITCHEN_HANDLED_ARCH_IDS = new Set<string>([
  'kitchen_counter_area',
  'kitchen_counter_main_support',
  'kitchen_counter_left_support',
  'kitchen_porcelain_sink',
  'kitchen_upper_cabinet',
  'kitchen_entry_mat',
]);

export function buildFamilyHouseKitchen(
  root: THREE.Group,
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const backWindow = houseWindow(descriptor.shell, 'north', buildFamilyHouseKitchenScene);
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
  const counterY = 0.88;
  const backZ = -3.02;

  const porcelainMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(246, 244, 238),
      roughness: 0.2,
      metalness: 0.05,
    }),
  );
  const sinkWellMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(206, 212, 218),
      roughness: 0.25,
    }),
  );
  const underCabinetGlowMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(255, 224, 152),
      emissive: srgbTone(255, 200, 102),
      emissiveIntensity: 0.55,
      roughness: 0.35,
    }),
  );

  const batch = new GeometryBatcher();

  // Colonial blue-and-white azulejo backsplash wainscoting along north wall
  batch.add(mats.azulejoBacksplash, 7.6, 0.84, 0.035, 0, counterY + 0.42, -3.47);
  batch.add(mats.creamTrim, 7.64, 0.05, 0.05, 0, counterY + 0.86, -3.465);

  // Main right-side cabinetry & quartz countertop (x in [-0.45..3.3])
  const mainW = 3.75;
  const mainX = 1.425;
  batch.add(mats.mahogany, mainW, counterY - 0.06, 0.86, mainX, (counterY - 0.06) * 0.5, backZ);
  batch.add(mats.quartzCounter, mainW + 0.06, 0.06, 0.92, mainX, counterY - 0.03, backZ + 0.02);
  batch.add(mats.quartzCounter, mainW + 0.04, 0.08, 0.05, mainX, counterY + 0.04, -3.44);

  // Recessed cabinet door faces & brass knobs
  for (let i = 0; i < 5; i += 1) {
    const cx = -0.05 + i * 0.74;
    batch.add(mats.doorFieldWood, 0.62, 0.58, 0.03, cx, 0.4, backZ + 0.435);
    batch.add(mats.brass, 0.035, 0.09, 0.035, cx + 0.2, 0.54, backZ + 0.455);
  }

  // Porcelain sink basin & brass swan faucet beneath north window
  batch.add(porcelainMat, 0.86, 0.05, 0.56, winX, counterY + 0.005, backZ);
  batch.add(sinkWellMat, 0.72, 0.04, 0.42, winX, counterY + 0.015, backZ);
  batch.add(mats.brass, 0.045, 0.26, 0.045, winX, counterY + 0.14, backZ - 0.24);
  batch.add(mats.brass, 0.04, 0.04, 0.16, winX, counterY + 0.27, backZ - 0.16);
  batch.add(mats.brass, 0.04, 0.06, 0.04, winX, counterY + 0.24, backZ - 0.08);

  // Upper wall mahogany cabinets & under-cabinet lighting
  batch.add(mats.mahogany, 1.38, 0.86, 0.36, 0.24, 2.1, -3.3);
  batch.add(mats.creamTrim, 1.44, 0.06, 0.4, 0.24, 2.56, -3.29);
  batch.add(underCabinetGlowMat, 1.24, 0.025, 0.08, 0.24, 1.66, -3.24, { castShadow: false });
  for (const dx of [-0.08, 0.56]) {
    batch.add(mats.doorFieldWood, 0.56, 0.7, 0.03, dx, 2.1, -3.11);
    batch.add(mats.brass, 0.03, 0.08, 0.03, dx + (dx < 0 ? 0.18 : -0.18), 1.94, -3.09);
  }

  // Left-side butcher-block prep counter (x in [-2.92..-1.92])
  batch.add(mats.mahogany, 1.0, counterY - 0.06, 0.86, -2.42, (counterY - 0.06) * 0.5, backZ);
  batch.add(mats.butcherBlock, 1.06, 0.06, 0.92, -2.42, counterY - 0.03, backZ + 0.02);
  batch.add(mats.doorFieldWood, 0.84, 0.58, 0.03, -2.42, 0.4, backZ + 0.435);
  batch.add(mats.brass, 0.04, 0.08, 0.035, -2.14, 0.54, backZ + 0.455);

  batch.flush(root, reg, shadowsEnabled);

  // Diagonal golden sunbeam & warm floor patch from kitchen window
  addLightQuads(root, reg, mats.sunbeamMat, [
    [
      { x: winX - 0.52, y: backWindow.position.y + 0.52, z: backWindow.position.z + 0.02 },
      { x: winX + 0.52, y: backWindow.position.y + 0.52, z: backWindow.position.z + 0.02 },
      { x: winX + 0.65, y: 0.01, z: -1.1 },
      { x: winX - 0.45, y: 0.01, z: -1.1 },
    ],
  ]);
  const patchGeo = reg.trackGeometry(new THREE.PlaneGeometry(1.38, 1.68));
  patchGeo.rotateX(-Math.PI / 2);
  const patchMesh = new THREE.Mesh(patchGeo, mats.sunPatch);
  patchMesh.position.set(winX + 0.1, 0.012, -1.9);
  markHitDisabled(patchMesh);
  root.add(patchMesh);

  // Framed art on side walls (clearing doorway & fridge)
  addFramedPainting(eastWall, reg, mats, 'flamboyan', 3.96, 1.88, 0.25, -Math.PI * 0.5, 0.9, shadowsEnabled);
  addFramedPainting(westWall, reg, mats, 'morro', -3.96, 1.88, 0.55, Math.PI * 0.5, 0.9, shadowsEnabled);

  // Gentle translucent steam wisps rising above stove pot (-1.38, 1.05, -2.96)
  const steamGroup = new THREE.Group();
  steamGroup.name = 'kitchen_stove_steam';
  const steamMat = reg.trackMaterial(
    new THREE.MeshBasicMaterial({
      color: srgbTone(255, 252, 246),
      transparent: true,
      opacity: 0.22,
      depthWrite: false,
    }),
  );
  const wispGeo = reg.trackGeometry(new THREE.SphereGeometry(0.065, 8, 8));
  const wisps: { readonly mesh: THREE.Mesh; readonly phase: number }[] = [];
  for (let i = 0; i < 4; i += 1) {
    const wisp = new THREE.Mesh(wispGeo, steamMat);
    wisp.position.set(-1.38, 1.06 + i * 0.14, -2.96);
    markHitDisabled(wisp);
    steamGroup.add(wisp);
    wisps.push({ mesh: wisp, phase: i * 0.25 });
  }
  root.add(steamGroup);

  return {
    handledArchPropIds: KITCHEN_HANDLED_ARCH_IDS,
    cutawayWalls,
    update(_dt: number, elapsed: number, reducedMotion: boolean): void {
      if (reducedMotion) {
        wisps.forEach(({ mesh }, idx) => {
          mesh.position.set(-1.38, 1.12 + idx * 0.12, -2.96);
          mesh.scale.setScalar(0.8);
        });
        return;
      }
      for (const { mesh, phase } of wisps) {
        const cycle = (elapsed * 0.45 + phase) % 1;
        mesh.position.x = -1.38 + Math.sin((elapsed + phase * 4) * 2.1) * 0.04;
        mesh.position.y = 1.05 + cycle * 0.56;
        mesh.scale.setScalar(0.55 + cycle * 0.85);
      }
    },
  };
}
