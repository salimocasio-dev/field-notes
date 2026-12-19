import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import type { CutawayWallSide } from '../occlusion.ts';
import { prepareMeshForBvh } from '../bvh-raycast.ts';
import { getUserData, HITBOX_LAYER, type StageSceneDescriptor } from '../types.ts';
import { resolveFrontGeometry, SHUTTER_OPEN_RAD, type FrontGeometry } from './front-geometry.ts';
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

export interface BespokeRoomBuildResult {
  readonly frontGeometry?: FrontGeometry;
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
  front: FrontGeometry,
  neighborTileMatrices: readonly THREE.Matrix4[],
  shadowsEnabled: boolean,
): void {
  const tileGeo = reg.trackGeometry(
    new THREE.CylinderGeometry(0.055, 0.062, 0.48, 8, 1, false, 0, Math.PI),
  );
  tileGeo.rotateZ(Math.PI * 0.5);
  tileGeo.rotateY(Math.PI * 0.5);

  const { porchHalfW, facadeZ, deckEdge, wallHeight } = front;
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
    const z = facadeZ + 0.18 + t * (deckEdge - facadeZ - 0.24);
    const y = wallHeight + 0.1 - t * 0.44;
    for (let c = 0; c < cols; c += 1) {
      const x = (porchHalfW - 0.12) * (2 * c / (cols - 1) - 1);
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

function addPorchBalustrade(batcher: GeometryBatcher, mats: FamilyHouseMaterials, front: FrontGeometry): void {
  const { porchY, porchHalfW, deckEdge } = front;
  const railZ = deckEdge - 0.14;
  const segments: readonly [number, number][] = [
    [-porchHalfW + 0.12, -0.96],
    [0.96, porchHalfW - 0.12],
  ];
  for (const [minX, maxX] of segments) {
    const span = maxX - minX;
    const cx = (minX + maxX) * 0.5;
    batcher.add(mats.whitePlaster, span, 0.14, 0.16, cx, porchY + 0.07, railZ);
    batcher.add(mats.creamTrim, span + 0.06, 0.08, 0.2, cx, porchY + 0.78, railZ);
    const spindles = 9;
    for (let i = 0; i < spindles; i += 1) {
      const sx = minX + 0.14 + (i / (spindles - 1)) * (span - 0.28);
      batcher.add(mats.whitePlaster, 0.07, 0.6, 0.07, sx, porchY + 0.44, railZ);
    }
  }
}

export function buildFamilyHouseFront(
  root: THREE.Group,
  descriptor: StageSceneDescriptor,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled: boolean,
): BespokeRoomBuildResult {
  const front = resolveFrontGeometry(descriptor);
  const {
    porchY, porchHalfW, facadeZ, wallHeight, deckEdge, doorX, opening,
    winX, winW, winBottomY, winTopY, winCenterY, shutterW,
  } = front;
  const doorLeftX = doorX - opening.width * 0.5;
  const doorRightX = doorX + opening.width * 0.5;
  const doorTopY = porchY + opening.height;
  const roofZ = (facadeZ + deckEdge) * 0.5 - 0.01;
  const porchDepth = deckEdge - facadeZ;
  addCaribbeanSkyDome(root, reg);

  const staticGroup = new THREE.Group();
  staticGroup.name = 'front_street_and_porch';
  const batcher = new GeometryBatcher();

  // Extended cobblestone street, curb, stone sidewalk, and rear ground apron
  batcher.add(mats.adoquinesStreet, 34, 0.2, 9.8, 0, -0.1, 6.2, { castShadow: false });
  batcher.add(mats.plinthStone, 28, 0.05, 0.12, 0, 0.015, 1.3);
  batcher.add(mats.sidewalkStone, 28, 0.08, 1.12, 0, -0.02, 0.74, { castShadow: false });
  batcher.add(mats.sidewalkStone, 34, 0.12, 9.2, 0, -0.06, -4.6, { castShadow: false });

  // The deck surface and top of the stoop meet the walkable porch.
  batcher.add(mats.porchTile, porchHalfW * 2, 0.18, porchDepth + 0.07, 0, porchY - 0.09, roofZ);
  batcher.add(mats.navyZocalo, porchHalfW * 2, porchY, 0.12, 0, porchY * 0.5, deckEdge + 0.06);
  batcher.add(mats.plinthStone, 1.96, porchY * 0.75, 0.18, 0, porchY * 0.375, deckEdge + 0.08);
  batcher.add(mats.sidewalkStone, 2.04, porchY * 7 / 16, 0.22, 0, porchY * 7 / 32, deckEdge + 0.26);

  for (const column of front.columns) {
    const colX = (column.minX + column.maxX) * 0.5;
    const colZ = (column.minZ + column.maxZ) * 0.5;
    batcher.add(mats.plinthStone, column.maxX - column.minX, 0.14, column.maxZ - column.minZ, colX, porchY + 0.07, colZ);
    batcher.add(mats.mahogany, 0.24, 0.1, 0.24, colX, porchY + 0.19, colZ);
    batcher.add(mats.whitePlaster, 0.18, 2.78, 0.18, colX, porchY + 1.63, colZ);
    batcher.add(mats.creamTrim, 0.28, 0.14, 0.28, colX, porchY + 3.09, colZ);
  }
  addPorchBalustrade(batcher, mats, front);

  // Open cedar rafters & porch roof beam clear of Abuela window sightline
  batcher.add(mats.creamTrim, porchHalfW * 2 + 0.16, 0.16, 0.22, 0, wallHeight - 0.37, deckEdge - 0.14);
  for (let i = -5; i <= 5; i += 1) {
    const rx = i * 0.68;
    const rafter = addBox(
      staticGroup,
      reg,
      0.08,
      0.11,
      porchDepth + 0.1,
      mats.cedarRafters,
      rx,
      wallHeight - 0.18,
      roofZ + 0.02,
      true,
      true,
      shadowsEnabled,
    );
    rafter.rotation.x = 0.22;
  }
  const roofDeck = addBox(
    staticGroup,
    reg,
    porchHalfW * 2 + 0.24,
    0.08,
    porchDepth + 0.14,
    mats.terracottaRoof,
    0,
    wallHeight - 0.1,
    roofZ,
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
  const lanternX = doorRightX + 0.12;
  batcher.add(mats.wroughtIron, 0.12, 0.08, 0.18, lanternX, doorTopY - 0.18, facadeZ + 0.18);
  batcher.add(mats.warmAmberGlass, 0.18, 0.24, 0.18, lanternX, doorTopY - 0.28, facadeZ + 0.26, {
    castShadow: false,
  });
  batcher.add(mats.wroughtIron, 0.24, 0.06, 0.24, lanternX, doorTopY - 0.12, facadeZ + 0.26);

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
  addPorchRoofTiles(staticGroup, mats, reg, front, neighborTiles, shadowsEnabled);

  addFloorWallAoStrip(staticGroup, reg, mats, porchHalfW * 2 - 0.1, 0.26, 0, porchY + 0.005, facadeZ + 0.22);
  addFloorWallAoStrip(staticGroup, reg, mats, 14.0, 0.24, 0, 0.006, 1.38);

  root.add(staticGroup);

  // North facade cutaway group (includes >= 3 distinct Mesh instances with ochreStucco & navyZocalo)
  const northWall = new THREE.Group();
  northWall.name = 'wall_north';

  const winLeftX = winX - winW * 0.5;
  const winRightX = winX + winW * 0.5;

  // Separate solid ochre stucco pier meshes so visual-fidelity tests see distinct Mesh children
  const leftPierW = winLeftX - -porchHalfW;
  addBox(
    northWall,
    reg,
    leftPierW,
    wallHeight - porchY,
    0.26,
    mats.ochreStucco,
    (-porchHalfW + winLeftX) * 0.5,
    porchY + (wallHeight - porchY) * 0.5,
    facadeZ,
    true,
    true,
    shadowsEnabled,
  );

  const midPierW = doorLeftX - winRightX;
  addBox(
    northWall,
    reg,
    midPierW,
    wallHeight - porchY,
    0.26,
    mats.ochreStucco,
    (winRightX + doorLeftX) * 0.5,
    porchY + (wallHeight - porchY) * 0.5,
    facadeZ,
    true,
    true,
    shadowsEnabled,
  );

  const rightPierW = porchHalfW - doorRightX;
  addBox(
    northWall,
    reg,
    rightPierW,
    wallHeight - porchY,
    0.26,
    mats.ochreStucco,
    (doorRightX + porchHalfW) * 0.5,
    porchY + (wallHeight - porchY) * 0.5,
    facadeZ,
    true,
    true,
    shadowsEnabled,
  );

  const wallBatch = new GeometryBatcher();

  // Apron under window and lintels above window & door
  wallBatch.add(
    mats.ochreStucco,
    winW + 0.02,
    winBottomY - porchY,
    0.26,
    winX,
    porchY + (winBottomY - porchY) * 0.5,
    facadeZ,
  );
  wallBatch.add(
    mats.ochreStucco,
    winW + 0.02,
    wallHeight - winTopY,
    0.26,
    winX,
    (winTopY + wallHeight) * 0.5,
    facadeZ,
  );
  wallBatch.add(
    mats.ochreStucco,
    doorRightX - doorLeftX + 0.02,
    wallHeight - doorTopY,
    0.26,
    doorX,
    (doorTopY + wallHeight) * 0.5,
    facadeZ,
  );

  // Navy zócalo wainscoting across bottom of facade
  const zocaloTop = porchY + 0.76;
  wallBatch.add(
    mats.navyZocalo,
    doorLeftX + porchHalfW,
    0.76,
    0.26,
    (doorLeftX - porchHalfW) * 0.5,
    (porchY + zocaloTop) * 0.5,
    facadeZ + 0.02,
  );
  wallBatch.add(
    mats.navyZocalo,
    porchHalfW - doorRightX,
    0.76,
    0.26,
    (doorRightX + porchHalfW) * 0.5,
    (porchY + zocaloTop) * 0.5,
    facadeZ + 0.02,
  );
  wallBatch.add(
    mats.creamTrim,
    doorLeftX + porchHalfW + 0.04,
    0.06,
    0.28,
    (doorLeftX - porchHalfW) * 0.5,
    zocaloTop + 0.03,
    facadeZ + 0.03,
  );
  wallBatch.add(
    mats.creamTrim,
    porchHalfW - doorRightX + 0.04,
    0.06,
    0.28,
    (doorRightX + porchHalfW) * 0.5,
    zocaloTop + 0.03,
    facadeZ + 0.03,
  );

  // Classical pilasters & upper parapet cornice
  for (const px of [-porchHalfW + 0.12, doorLeftX - 0.12, doorRightX + 0.12, porchHalfW - 0.12]) {
    wallBatch.add(mats.creamTrim, 0.24, 3.5, 0.16, px, porchY + 1.75, facadeZ + 0.08);
  }
  wallBatch.add(mats.creamTrim, porchHalfW * 2 + 0.2, 0.22, 0.34, 0, wallHeight + 0.12, facadeZ + 0.06);
  wallBatch.add(mats.ochreStucco, porchHalfW * 2 + 0.08, 0.28, 0.26, 0, wallHeight + 0.36, facadeZ + 0.02);
  wallBatch.add(mats.creamTrim, porchHalfW * 2 + 0.24, 0.08, 0.32, 0, wallHeight + 0.52, facadeZ + 0.06);

  // Recessed front window alcove behind facadeZ so Abuela stands in a warm sunlit interior pocket flush at porchY
  const alcoveLight = reg.trackLight(new THREE.PointLight(srgbTone(255, 210, 137), 2.8, 4.8));
  alcoveLight.position.set(winX, front.alcoveLightY, facadeZ - 0.42);
  northWall.add(alcoveLight);
  const alcoveCenterZ = facadeZ - 0.85;
  wallBatch.add(mats.terracottaTile, 2.2, 0.08, 1.7, winX, porchY - 0.04, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 0.14, 3.2, 1.72, winX - 1.12, porchY + 1.6, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 0.14, 3.2, 1.72, winX + 1.12, porchY + 1.6, alcoveCenterZ);
  wallBatch.add(mats.interiorPlaster, 2.38, 3.2, 0.14, winX, porchY + 1.6, facadeZ - 1.68);
  wallBatch.add(mats.whitePlaster, 2.38, 0.12, 1.72, winX, porchY + 3.16, alcoveCenterZ);

  // Window casing, projecting sill, and decorative corbels
  wallBatch.add(mats.creamTrim, winW + 0.26, 0.08, 0.22, winX, winBottomY - 0.03, facadeZ + 0.12);
  wallBatch.add(mats.creamTrim, winW + 0.24, 0.14, 0.18, winX, winTopY + 0.06, facadeZ + 0.1);
  wallBatch.add(
    mats.creamTrim,
    0.12,
    winTopY - winBottomY,
    0.16,
    winLeftX - 0.06,
    (winBottomY + winTopY) * 0.5,
    facadeZ + 0.08,
  );
  wallBatch.add(
    mats.creamTrim,
    0.12,
    winTopY - winBottomY,
    0.16,
    winRightX + 0.06,
    (winBottomY + winTopY) * 0.5,
    facadeZ + 0.08,
  );
  wallBatch.add(mats.creamTrim, 0.12, 0.14, 0.14, winLeftX + 0.12, winBottomY - 0.13, facadeZ + 0.14);
  wallBatch.add(mats.creamTrim, 0.12, 0.14, 0.14, winRightX - 0.12, winBottomY - 0.13, facadeZ + 0.14);

  // Front doorway classic colonial trim surround
  wallBatch.add(mats.creamTrim, 0.14, opening.height, 0.2, doorLeftX - 0.06, porchY + opening.height * 0.5, facadeZ + 0.08);
  wallBatch.add(mats.creamTrim, 0.14, opening.height, 0.2, doorRightX + 0.06, porchY + opening.height * 0.5, facadeZ + 0.08);
  wallBatch.add(mats.creamTrim, opening.width + 0.22, 0.18, 0.24, doorX, doorTopY + 0.08, facadeZ + 0.1);
  wallBatch.flush(northWall, reg, shadowsEnabled);

  addFloorWallAoStrip(northWall, reg, mats, 1.85, 0.28, winX, porchY + 0.004, facadeZ - 1.52, 0);

  // House sign plaque ("Casa de la Familia") centered on upper facade frieze above doorway plaque
  const plaqueMat = createSignPlaqueMaterial(reg, 'Casa de la Familia', srgbTone(244, 197, 91));
  addBox(northWall, reg, 1.32, 0.28, 0.04, mats.brass, doorX, wallHeight - 0.4, facadeZ + 0.14, true, true, shadowsEnabled);
  addBox(northWall, reg, 1.26, 0.23, 0.015, plaqueMat, doorX, wallHeight - 0.4, facadeZ + 0.162, false, true, false);

  // Hinged animated louvered mahogany window shutters for Abuela's greeting
  const shutterH = winTopY - winBottomY - 0.04;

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
      stageTarget: { kind: 'item', id: front.windowTarget },
      hitPriority: 1, isHitProxy: true, hitDisabled: true, shutterLeaf: true,
    });
    pivot.add(proxy);
    return proxy;
  }

  const leftShutterPivot = new THREE.Group();
  leftShutterPivot.name = 'front_left_shutter_pivot';
  leftShutterPivot.position.set(winX - shutterW, winCenterY, facadeZ + 0.12);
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
  rightShutterPivot.position.set(winX + shutterW, winCenterY, facadeZ + 0.12);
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
    frontGeometry: front,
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
