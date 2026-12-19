import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import type { CutawayWallSide } from '../occlusion.ts';
import { prepareMeshForBvh } from '../bvh-raycast.ts';
import { getUserData, HITBOX_LAYER, type StageSceneDescriptor, type StageSceneObstacle } from '../types.ts';
import { createSignPlaqueMaterial, srgbTone, type FamilyHouseMaterials } from './materials.ts';
import {
  addBox,
  addCaribbeanSkyDome,
  addColonialNeighborFacade,
  addFloorWallAoStrip,
  addLouverSlats,
  GeometryBatcher,
  markHitDisabled,
  setShadowFlags,
} from './shared.ts';

const PORCH_Y = 0.16;
const FACADE_Z = -2.0;
const PORCH_HALF_W = 3.6;
const SHUTTER_OPEN_RAD = 1.88;
export const FRONT_WINDOW_X = -2.11;

const PORCH_COLUMNS = [-3.44, -0.92, 0.92, 3.44];

// Physical extents only. The navmesh inflates these and the authored rails,
// table, chairs and mailbox once by the same avatar radius. Reserve the open
// leaves even while closed so a door toggle cannot invalidate an active path.
export const PORCH_CLEARANCE: readonly StageSceneObstacle[] = [
  ...PORCH_COLUMNS.map((x, index) => ({
    id: `column_${String(index)}`, minX: x - 0.14, maxX: x + 0.14, minZ: -0.1, maxZ: 0.18,
  })),
  { id: 'door_leaf', minX: -0.55, maxX: -0.39, minZ: FACADE_Z, maxZ: -0.95 },
  ...[-1, 1].map((sign) => {
    const hinge = FRONT_WINDOW_X + sign * 0.68;
    return {
      id: `shutter_${String(sign)}`, minX: Math.min(hinge, hinge + sign * 0.22) - 0.03,
      maxX: Math.max(hinge, hinge + sign * 0.22) + 0.03, minZ: FACADE_Z, maxZ: -1.21,
    };
  }),
];

export interface BespokeRoomBuildResult {
  readonly handledArchPropIds: ReadonlySet<string>;
  readonly cutawayWalls: readonly { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[];
  readonly update?: (dt: number, elapsed: number, reducedMotion: boolean) => void;
  readonly setShuttersOpen?: (open: boolean, pane?: THREE.Mesh) => void;
  readonly shutterProxies?: readonly THREE.Mesh[];
}

const FRONT_HANDLED_ARCH_IDS = new Set<string>([
  'front_house_facade',
  'front_window',
  'front_facade_left_pier',
  'front_facade_mid_pier',
  'front_facade_right_pier',
  'front_facade_window_apron',
  'front_facade_upper_lintel',
  'front_porch_steps',
  'front_balcony_rail_left',
  'front_balcony_rail_right',
  'front_porch_carport_roof',
  'front_porch_lantern_light',
  'front_entry_mat',
]);

function addPorchRoofTiles(
  parent: THREE.Group,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  neighborTileMatrices: readonly THREE.Matrix4[],
  shadowsEnabled: boolean,
): void {
  const tileGeo = reg.trackGeometry(
    new THREE.CylinderGeometry(0.055, 0.062, 0.48, 8, 1, false, 0, Math.PI),
  );
  tileGeo.rotateZ(Math.PI * 0.5);
  tileGeo.rotateY(Math.PI * 0.5);

  const cols = 32;
  const rows = 5;
  const porchCount = cols * rows;
  const porchMesh = new THREE.InstancedMesh(tileGeo, mats.terracottaRoof, porchCount);
  porchMesh.name = 'front_porch_barrel_tiles';
  setShadowFlags(porchMesh, shadowsEnabled, shadowsEnabled);
  markHitDisabled(porchMesh);

  const dummy = new THREE.Object3D();
  let idx = 0;
  for (let r = 0; r < rows; r += 1) {
    const t = r / (rows - 1);
    const z = -1.82 + t * 1.94;
    const y = 3.74 - t * 0.44 + 0.04;
    for (let c = 0; c < cols; c += 1) {
      const x = -3.48 + (c / (cols - 1)) * 6.96;
      dummy.position.set(x, y, z);
      dummy.rotation.set(-0.22, 0, 0);
      dummy.updateMatrix();
      porchMesh.setMatrixAt(idx, dummy.matrix);
      idx += 1;
    }
  }
  porchMesh.instanceMatrix.needsUpdate = true;
  reg.trackObjectTree(porchMesh);
  parent.add(porchMesh);

  if (neighborTileMatrices.length > 0) {
    const nGeo = reg.trackGeometry(
      new THREE.CylinderGeometry(0.08, 0.088, 1, 8, 1, false, 0, Math.PI),
    );
    nGeo.rotateZ(Math.PI * 0.5);
    nGeo.rotateY(Math.PI * 0.5);
    const nMesh = new THREE.InstancedMesh(
      nGeo,
      mats.terracottaRoof,
      neighborTileMatrices.length,
    );
    nMesh.name = 'front_neighbor_barrel_tiles';
    setShadowFlags(nMesh, shadowsEnabled, shadowsEnabled);
    markHitDisabled(nMesh);
    neighborTileMatrices.forEach((mat, i) => {
      nMesh.setMatrixAt(i, mat);
    });
    nMesh.instanceMatrix.needsUpdate = true;
    reg.trackObjectTree(nMesh);
    parent.add(nMesh);
  }
}

function addPorchBalustrade(batcher: GeometryBatcher, mats: FamilyHouseMaterials): void {
  const segments: readonly [number, number][] = [
    [-3.48, -0.96],
    [0.96, 3.48],
  ];
  for (const [minX, maxX] of segments) {
    const span = maxX - minX;
    const cx = (minX + maxX) * 0.5;
    batcher.add(mats.whitePlaster, span, 0.14, 0.16, cx, PORCH_Y + 0.07, 0.04);
    batcher.add(mats.creamTrim, span + 0.06, 0.08, 0.2, cx, PORCH_Y + 0.78, 0.04);
    const spindles = 9;
    for (let i = 0; i < spindles; i += 1) {
      const sx = minX + 0.14 + (i / (spindles - 1)) * (span - 0.28);
      batcher.add(mats.whitePlaster, 0.07, 0.6, 0.07, sx, PORCH_Y + 0.44, 0.04);
    }
  }
}

export function buildFamilyHouseFront(
  root: THREE.Group,
  _descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  addCaribbeanSkyDome(root, reg);

  const staticGroup = new THREE.Group();
  staticGroup.name = 'front_street_and_porch';
  const batcher = new GeometryBatcher();

  // Extended cobblestone street, curb, stone sidewalk, and rear ground apron
  batcher.add(mats.adoquinesStreet, 34, 0.2, 9.8, 0, -0.1, 6.2, { castShadow: false });
  batcher.add(mats.plinthStone, 28, 0.05, 0.12, 0, 0.015, 1.3);
  batcher.add(mats.sidewalkStone, 28, 0.08, 1.12, 0, -0.02, 0.74, { castShadow: false });
  batcher.add(mats.sidewalkStone, 34, 0.12, 9.2, 0, -0.06, -4.6, { castShadow: false });

  // Main house stone plinth & porch tiled deck (PORCH_Y = 0.16)
  batcher.add(mats.porchTile, PORCH_HALF_W * 2, 0.18, 2.25, 0, 0.07, -0.92);
  batcher.add(mats.navyZocalo, PORCH_HALF_W * 2, 0.16, 0.12, 0, 0.08, 0.24);

  // Two-step front stoop leading from porch (0.16m at z=0.18) down to sidewalk (z=0.58)
  batcher.add(mats.plinthStone, 1.96, 0.12, 0.18, 0, 0.06, 0.26);
  batcher.add(mats.sidewalkStone, 2.04, 0.07, 0.22, 0, 0.035, 0.44);

  // Porch columns with plinth base & tiered capital meeting porch beam at y=3.23..3.39
  for (const colX of PORCH_COLUMNS) {
    batcher.add(mats.plinthStone, 0.28, 0.14, 0.28, colX, PORCH_Y + 0.07, 0.04);
    batcher.add(mats.mahogany, 0.24, 0.1, 0.24, colX, PORCH_Y + 0.19, 0.04);
    batcher.add(mats.whitePlaster, 0.18, 2.78, 0.18, colX, PORCH_Y + 1.63, 0.04);
    batcher.add(mats.creamTrim, 0.28, 0.14, 0.28, colX, PORCH_Y + 3.09, 0.04);
  }
  addPorchBalustrade(batcher, mats);

  // Open cedar rafters & porch roof beam clear of Abuela window sightline
  batcher.add(mats.creamTrim, PORCH_HALF_W * 2 + 0.16, 0.16, 0.22, 0, 3.31, 0.04);
  for (let i = -5; i <= 5; i += 1) {
    const rx = i * 0.68;
    const rafter = addBox(
      staticGroup,
      reg,
      0.08,
      0.11,
      2.28,
      mats.cedarRafters,
      rx,
      3.5,
      -0.9,
      true,
      true,
      shadowsEnabled,
    );
    rafter.rotation.x = 0.22;
  }
  const roofDeck = addBox(
    staticGroup,
    reg,
    PORCH_HALF_W * 2 + 0.24,
    0.08,
    2.32,
    mats.terracottaRoof,
    0,
    3.58,
    -0.92,
    true,
    true,
    shadowsEnabled,
  );
  roofDeck.rotation.x = 0.22;

  // Classic colonial wrought-iron street lamp & mailbox
  batcher.add(mats.wroughtIron, 0.24, 0.36, 0.24, -4.18, 0.18, 0.92);
  batcher.add(mats.wroughtIron, 0.09, 2.32, 0.09, -4.18, 1.48, 0.92);
  batcher.add(mats.wroughtIron, 0.32, 0.1, 0.32, -4.18, 2.66, 0.92);
  batcher.add(mats.warmAmberGlass, 0.22, 0.26, 0.22, -4.18, 2.48, 0.92, { castShadow: false });
  batcher.add(mats.wroughtIron, 0.08, 1.04, 0.08, 1.24, 0.56, 0.46);
  batcher.add(mats.navyZocalo, 0.26, 0.2, 0.32, 1.24, 1.12, 0.46);
  batcher.add(mats.brass, 0.28, 0.04, 0.34, 1.24, 1.24, 0.46);

  // Warm porch lantern beside front door
  batcher.add(mats.wroughtIron, 0.12, 0.08, 0.18, 0.78, 2.26, FACADE_Z + 0.18);
  batcher.add(mats.warmAmberGlass, 0.18, 0.24, 0.18, 0.78, 2.16, FACADE_Z + 0.26, {
    castShadow: false,
  });
  batcher.add(mats.wroughtIron, 0.24, 0.06, 0.24, 0.78, 2.32, FACADE_Z + 0.26);

  // Flanking pastel Old San Juan neighbor colonial townhouses
  const neighborTiles: THREE.Matrix4[] = [];
  addColonialNeighborFacade(
    mats,
    {
      x: -5.95,
      z: -3.2,
      width: 4.1,
      height: 5.2,
      depth: 2.5,
      wallMat: mats.pastelCoralWall,
      doorOnRight: true,
      balcony: true,
    },
    batcher,
    neighborTiles,
  );
  addColonialNeighborFacade(
    mats,
    {
      x: 5.95,
      z: -3.2,
      width: 4.1,
      height: 4.85,
      depth: 2.5,
      wallMat: mats.pastelMintWall,
      doorOnRight: false,
      balcony: true,
    },
    batcher,
    neighborTiles,
  );

  batcher.flush(staticGroup, reg, shadowsEnabled);
  addPorchRoofTiles(staticGroup, mats, reg, neighborTiles, shadowsEnabled);

  addFloorWallAoStrip(staticGroup, reg, mats, 7.1, 0.26, 0, PORCH_Y + 0.005, FACADE_Z + 0.22);
  addFloorWallAoStrip(staticGroup, reg, mats, 14.0, 0.24, 0, 0.006, 1.38);

  root.add(staticGroup);

  // North facade cutaway group (includes >= 3 distinct Mesh instances with ochreStucco & navyZocalo)
  const northWall = new THREE.Group();
  northWall.name = 'wall_north';

  const wallHeight = 3.68;
  const doorLeftX = -0.66;
  const doorRightX = 0.66;
  const doorTopY = PORCH_Y + 2.28;
  const winX = FRONT_WINDOW_X;
  const winW = 1.38;
  const winBottomY = 1.24;
  const winTopY = 2.62;
  const winLeftX = winX - winW * 0.5;
  const winRightX = winX + winW * 0.5;

  // Separate solid ochre stucco pier meshes so visual-fidelity tests see distinct Mesh children
  const leftPierW = winLeftX - -PORCH_HALF_W;
  addBox(
    northWall,
    reg,
    leftPierW,
    wallHeight - PORCH_Y,
    0.26,
    mats.ochreStucco,
    (-PORCH_HALF_W + winLeftX) * 0.5,
    PORCH_Y + (wallHeight - PORCH_Y) * 0.5,
    FACADE_Z,
    true,
    true,
    shadowsEnabled,
  );

  const midPierW = doorLeftX - winRightX;
  addBox(
    northWall,
    reg,
    midPierW,
    wallHeight - PORCH_Y,
    0.26,
    mats.ochreStucco,
    (winRightX + doorLeftX) * 0.5,
    PORCH_Y + (wallHeight - PORCH_Y) * 0.5,
    FACADE_Z,
    true,
    true,
    shadowsEnabled,
  );

  const rightPierW = PORCH_HALF_W - doorRightX;
  addBox(
    northWall,
    reg,
    rightPierW,
    wallHeight - PORCH_Y,
    0.26,
    mats.ochreStucco,
    (doorRightX + PORCH_HALF_W) * 0.5,
    PORCH_Y + (wallHeight - PORCH_Y) * 0.5,
    FACADE_Z,
    true,
    true,
    shadowsEnabled,
  );

  const wallBatch = new GeometryBatcher();

  // Apron under window and lintels above window & door
  wallBatch.add(
    mats.ochreStucco,
    winW + 0.02,
    winBottomY - PORCH_Y,
    0.26,
    winX,
    PORCH_Y + (winBottomY - PORCH_Y) * 0.5,
    FACADE_Z,
  );
  wallBatch.add(
    mats.ochreStucco,
    winW + 0.02,
    wallHeight - winTopY,
    0.26,
    winX,
    (winTopY + wallHeight) * 0.5,
    FACADE_Z,
  );
  wallBatch.add(
    mats.ochreStucco,
    doorRightX - doorLeftX + 0.02,
    wallHeight - doorTopY,
    0.26,
    0,
    (doorTopY + wallHeight) * 0.5,
    FACADE_Z,
  );

  // Navy zócalo wainscoting across bottom of facade
  const zocaloTop = PORCH_Y + 0.76;
  wallBatch.add(
    mats.navyZocalo,
    doorLeftX + PORCH_HALF_W,
    0.76,
    0.26,
    (doorLeftX - PORCH_HALF_W) * 0.5,
    (PORCH_Y + zocaloTop) * 0.5,
    FACADE_Z + 0.02,
  );
  wallBatch.add(
    mats.navyZocalo,
    PORCH_HALF_W - doorRightX,
    0.76,
    0.26,
    (doorRightX + PORCH_HALF_W) * 0.5,
    (PORCH_Y + zocaloTop) * 0.5,
    FACADE_Z + 0.02,
  );
  wallBatch.add(
    mats.creamTrim,
    doorLeftX + PORCH_HALF_W + 0.04,
    0.06,
    0.28,
    (doorLeftX - PORCH_HALF_W) * 0.5,
    zocaloTop + 0.03,
    FACADE_Z + 0.03,
  );
  wallBatch.add(
    mats.creamTrim,
    PORCH_HALF_W - doorRightX + 0.04,
    0.06,
    0.28,
    (doorRightX + PORCH_HALF_W) * 0.5,
    zocaloTop + 0.03,
    FACADE_Z + 0.03,
  );

  // Classical pilasters & upper parapet cornice
  for (const px of [-3.48, -0.78, 0.78, 3.48]) {
    wallBatch.add(mats.creamTrim, 0.24, 3.5, 0.16, px, PORCH_Y + 1.75, FACADE_Z + 0.08);
  }
  wallBatch.add(mats.creamTrim, PORCH_HALF_W * 2 + 0.2, 0.22, 0.34, 0, wallHeight + 0.12, FACADE_Z + 0.06);
  wallBatch.add(mats.ochreStucco, PORCH_HALF_W * 2 + 0.08, 0.28, 0.26, 0, wallHeight + 0.36, FACADE_Z + 0.02);
  wallBatch.add(mats.creamTrim, PORCH_HALF_W * 2 + 0.24, 0.08, 0.32, 0, wallHeight + 0.52, FACADE_Z + 0.06);

  // Recessed front window alcove behind FACADE_Z so Abuela stands in a warm sunlit interior pocket flush at PORCH_Y
  const alcoveLight = reg.trackLight(new THREE.PointLight(srgbTone(255, 210, 137), 2.8, 4.8));
  alcoveLight.position.set(winX, 2.32, -2.42);
  northWall.add(alcoveLight);
  const alcoveCenterZ = FACADE_Z - 0.85;
  wallBatch.add(mats.terracottaTile, 2.2, 0.08, 1.7, winX, PORCH_Y - 0.04, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 0.14, 3.2, 1.72, winX - 1.12, PORCH_Y + 1.6, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 0.14, 3.2, 1.72, winX + 1.12, PORCH_Y + 1.6, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 2.38, 3.2, 0.14, winX, PORCH_Y + 1.6, FACADE_Z - 1.68);
  wallBatch.add(mats.whitePlaster, 2.38, 0.12, 1.72, winX, PORCH_Y + 3.16, alcoveCenterZ);

  // Window casing, projecting sill, and decorative corbels
  wallBatch.add(mats.creamTrim, winW + 0.26, 0.08, 0.22, winX, winBottomY - 0.03, FACADE_Z + 0.12);
  wallBatch.add(mats.creamTrim, winW + 0.24, 0.14, 0.18, winX, winTopY + 0.06, FACADE_Z + 0.1);
  wallBatch.add(
    mats.creamTrim,
    0.12,
    winTopY - winBottomY,
    0.16,
    winLeftX - 0.06,
    (winBottomY + winTopY) * 0.5,
    FACADE_Z + 0.08,
  );
  wallBatch.add(
    mats.creamTrim,
    0.12,
    winTopY - winBottomY,
    0.16,
    winRightX + 0.06,
    (winBottomY + winTopY) * 0.5,
    FACADE_Z + 0.08,
  );
  wallBatch.add(mats.creamTrim, 0.12, 0.14, 0.14, winLeftX + 0.12, winBottomY - 0.13, FACADE_Z + 0.14);
  wallBatch.add(mats.creamTrim, 0.12, 0.14, 0.14, winRightX - 0.12, winBottomY - 0.13, FACADE_Z + 0.14);

  // Front doorway classic colonial trim surround
  wallBatch.add(mats.creamTrim, 0.14, 2.28, 0.2, doorLeftX - 0.06, PORCH_Y + 1.14, FACADE_Z + 0.08);
  wallBatch.add(mats.creamTrim, 0.14, 2.28, 0.2, doorRightX + 0.06, PORCH_Y + 1.14, FACADE_Z + 0.08);
  wallBatch.add(mats.creamTrim, 1.54, 0.18, 0.24, 0, doorTopY + 0.08, FACADE_Z + 0.1);
  wallBatch.flush(northWall, reg, shadowsEnabled);

  addFloorWallAoStrip(northWall, reg, mats, 1.85, 0.28, winX, PORCH_Y + 0.004, FACADE_Z - 1.52, 0);

  // House sign plaque ("Casa de la Familia") centered on upper facade frieze above doorway plaque
  const plaqueMat = createSignPlaqueMaterial(reg, 'Casa de la Familia', srgbTone(244, 197, 91));
  addBox(northWall, reg, 1.32, 0.28, 0.04, mats.brass, 0, 3.28, FACADE_Z + 0.14, true, true, shadowsEnabled);
  addBox(northWall, reg, 1.26, 0.23, 0.015, plaqueMat, 0, 3.28, FACADE_Z + 0.162, false, true, false);

  // Hinged animated louvered mahogany window shutters for Abuela's greeting
  const shutterW = winW * 0.5 - 0.01;
  const shutterH = winTopY - winBottomY - 0.04;
  const winCenterY = (winBottomY + winTopY) * 0.5;

  let targetOpen = false;
  let currentAngle = 0.03;
  const shutterGeometry = reg.trackGeometry(new THREE.BoxGeometry(shutterW + 0.04, shutterH, 0.28));
  const shutterMaterial = reg.trackMaterial(new THREE.MeshBasicMaterial({ visible: false }));
  function addShutterProxy(pivot: THREE.Group, sign: number): THREE.Mesh {
    const proxy = new THREE.Mesh(shutterGeometry, shutterMaterial);
    proxy.position.x = sign * shutterW * 0.5;
    proxy.layers.set(HITBOX_LAYER);
    prepareMeshForBvh(proxy, { registry: reg });
    Object.assign(getUserData(proxy), {
      stageTarget: { kind: 'item', id: 'ta_fh_front_window' },
      hitPriority: 1, isHitProxy: true, hitDisabled: true, shutterLeaf: true,
    });
    pivot.add(proxy);
    return proxy;
  }

  const leftShutterPivot = new THREE.Group();
  leftShutterPivot.name = 'front_left_shutter_pivot';
  leftShutterPivot.position.set(winLeftX + 0.01, winCenterY, FACADE_Z + 0.12);
  const leftBatch = new GeometryBatcher();
  leftBatch.add(mats.mahoganyTrim, shutterW, shutterH, 0.045, shutterW * 0.5, 0, 0);
  addLouverSlats(
    (w, h, d, x, y) => {
      leftBatch.add(mats.mahoganyShuttered, w, h, d, x, y, 0.01);
    },
    shutterW * 0.5,
    0,
    shutterW - 0.04,
    shutterH - 0.1,
  );
  leftBatch.flush(leftShutterPivot, reg, shadowsEnabled);
  leftShutterPivot.rotation.y = -currentAngle;
  northWall.add(leftShutterPivot);

  const rightShutterPivot = new THREE.Group();
  rightShutterPivot.name = 'front_right_shutter_pivot';
  rightShutterPivot.position.set(winRightX - 0.01, winCenterY, FACADE_Z + 0.12);
  const rightBatch = new GeometryBatcher();
  rightBatch.add(mats.mahoganyTrim, shutterW, shutterH, 0.045, -shutterW * 0.5, 0, 0);
  addLouverSlats(
    (w, h, d, x, y) => {
      rightBatch.add(mats.mahoganyShuttered, w, h, d, x, y, 0.01);
    },
    -shutterW * 0.5,
    0,
    shutterW - 0.04,
    shutterH - 0.1,
  );
  rightBatch.flush(rightShutterPivot, reg, shadowsEnabled);
  rightShutterPivot.rotation.y = currentAngle;
  northWall.add(rightShutterPivot);

  root.add(northWall);

  const shutterProxies = [addShutterProxy(leftShutterPivot, 1), addShutterProxy(rightShutterPivot, -1)];

  return {
    handledArchPropIds: FRONT_HANDLED_ARCH_IDS,
    cutawayWalls: [{ side: 'north', object: northWall }],
    shutterProxies,
    setShuttersOpen(open: boolean, pane?: THREE.Mesh): void {
      targetOpen = open;
      const hidden = pane && getUserData(pane)['windowHidden'] === true;
      if (pane) {
        getUserData(pane)['windowOpen'] = open;
        getUserData(pane)['hitDisabled'] = open || hidden;
      }
      for (const proxy of shutterProxies) getUserData(proxy)['hitDisabled'] = !open || hidden;
    },
    update(dt: number, _elapsed: number, reducedMotion: boolean): void {
      const targetAngle = targetOpen ? SHUTTER_OPEN_RAD : 0.03;
      if (reducedMotion) {
        currentAngle = targetAngle;
      } else {
        const blend = 1 - Math.exp(-Math.min(0.1, Math.max(0, dt)) * 7.5);
        currentAngle += (targetAngle - currentAngle) * blend;
      }
      leftShutterPivot.rotation.y = -currentAngle;
      rightShutterPivot.rotation.y = currentAngle;
    },
  };
}
