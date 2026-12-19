import * as THREE from 'three';
import type { FrontGeometry } from './front-geometry.ts';
import type { CutawayWallSide } from '../occlusion.ts';
import type { DisposableRegistry } from '../materials.ts';
import { mergeUniformParts } from '../sculpts.ts';
import {
  getUserData,
  isInstancedMesh,
  isMesh,
  type StageSceneDoorway,
  type StageSceneShell,
  type StageSceneWindowSpec,
  type StageVec3,
} from '../types.ts';
import {
  createCaribbeanSkyDomeMaterial,
  createFeatheredRadialCanvas,
  createFramedArtMaterial,
  createSignPlaqueMaterial,
  createThresholdMatMaterial,
  type FamilyHouseMaterials,
  type FramedArtTheme,
  srgbTone,
} from './materials.ts';

export function setShadowFlags(
  obj: THREE.Object3D,
  castShadow: boolean,
  receiveShadow: boolean,
): void {
  obj.traverse((child) => {
    if (isMesh(child) || isInstancedMesh(child)) {
      child.castShadow = castShadow;
      child.receiveShadow = receiveShadow;
    }
  });
}

export function markHitDisabled(obj: THREE.Object3D): void {
  obj.traverse((child) => {
    getUserData(child)['hitDisabled'] = true;
  });
}

interface BatchBucket {
  readonly mat: THREE.Material;
  readonly castShadow: boolean;
  readonly receiveShadow: boolean;
  readonly geos: THREE.BufferGeometry[];
}

export class GeometryBatcher {
  private readonly buckets = new Map<string, BatchBucket>();
  private readonly matIds = new WeakMap<THREE.Material, number>();
  private nextMatId = 1;

  add(
    mat: THREE.Material,
    w: number,
    h: number,
    d: number,
    x: number,
    y: number,
    z: number,
    opts?: {
      readonly castShadow?: boolean;
      readonly receiveShadow?: boolean;
      readonly parentMatrix?: THREE.Matrix4;
    },
  ): void {
    const geo = new THREE.BoxGeometry(w, h, d);
    const local = new THREE.Matrix4().compose(
      new THREE.Vector3(x, y, z),
      new THREE.Quaternion(),
      new THREE.Vector3(1, 1, 1),
    );
    if (opts?.parentMatrix) {
      geo.applyMatrix4(opts.parentMatrix.clone().multiply(local));
    } else {
      geo.applyMatrix4(local);
    }
    this.addGeometry(mat, geo, opts);
  }

  addGeometry(
    mat: THREE.Material,
    geo: THREE.BufferGeometry,
    opts?: {
      readonly castShadow?: boolean;
      readonly receiveShadow?: boolean;
    },
  ): void {
    let matId = this.matIds.get(mat);
    if (matId === undefined) {
      matId = this.nextMatId++;
      this.matIds.set(mat, matId);
    }
    const castShadow = opts?.castShadow ?? true;
    const receiveShadow = opts?.receiveShadow ?? true;
    const key = `${String(matId)}:${castShadow ? '1' : '0'}:${receiveShadow ? '1' : '0'}`;
    let bucket = this.buckets.get(key);
    if (!bucket) {
      bucket = { mat, castShadow, receiveShadow, geos: [] };
      this.buckets.set(key, bucket);
    }
    bucket.geos.push(geo);
  }

  flush(parent: THREE.Object3D, reg: DisposableRegistry, shadowsEnabled = false): void {
    for (const bucket of this.buckets.values()) {
      if (bucket.geos.length === 0) continue;
      const merged = reg.trackGeometry(mergeUniformParts(bucket.geos));
      for (const g of bucket.geos) {
        g.dispose();
      }
      const mesh = new THREE.Mesh(merged, bucket.mat);
      mesh.castShadow = shadowsEnabled && bucket.castShadow;
      mesh.receiveShadow = shadowsEnabled && bucket.receiveShadow;
      getUserData(mesh)['hitDisabled'] = true;
      parent.add(mesh);
    }
    this.buckets.clear();
  }
}

export function addBox(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
  w: number,
  h: number,
  d: number,
  mat: THREE.Material,
  x: number,
  y: number,
  z: number,
  castShadow = true,
  receiveShadow = true,
  shadowsEnabled = false,
): THREE.Mesh {
  const geo = reg.trackGeometry(new THREE.BoxGeometry(w, h, d));
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.set(x, y, z);
  mesh.castShadow = shadowsEnabled && castShadow;
  mesh.receiveShadow = shadowsEnabled && receiveShadow;
  getUserData(mesh)['hitDisabled'] = true;
  parent.add(mesh);
  return mesh;
}

export function addFramedPainting(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
  mats: FamilyHouseMaterials,
  theme: FramedArtTheme,
  x: number,
  y: number,
  z: number,
  rotY = 0,
  scale = 1,
  shadowsEnabled = false,
): void {
  const g = new THREE.Group();
  g.position.set(x, y, z);
  g.rotation.y = rotY;
  g.scale.setScalar(scale);
  addBox(g, reg, 1.06, 0.78, 0.06, mats.mahogany, 0, 0, 0, true, true, shadowsEnabled);
  const artMat = createFramedArtMaterial(reg, theme);
  addBox(g, reg, 0.92, 0.64, 0.02, artMat, 0, 0, 0.032, false, true, shadowsEnabled);
  markHitDisabled(g);
  parent.add(g);
}

export function pushContactShadowGeo(
  target: THREE.BufferGeometry[],
  x: number,
  floorY: number,
  z: number,
  radiusX: number,
  radiusZ: number,
  yOffset = 0.006,
): void {
  const geo = new THREE.PlaneGeometry(radiusX * 2, radiusZ * 2);
  geo.rotateX(-Math.PI / 2);
  geo.translate(x, floorY + yOffset, z);
  target.push(geo);
}

export function addFloorWallAoStrip(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
  mats: FamilyHouseMaterials,
  width: number,
  depth: number,
  x: number,
  y: number,
  z: number,
  rotY = 0,
  name?: string,
): void {
  const geo = reg.trackGeometry(new THREE.PlaneGeometry(width, depth));
  geo.rotateX(-Math.PI / 2);
  const mesh = new THREE.Mesh(geo, mats.floorWallAo);
  if (name) mesh.name = name;
  mesh.position.set(x, y, z);
  mesh.rotation.y = rotY;
  mesh.castShadow = false;
  mesh.receiveShadow = false;
  getUserData(mesh)['hitDisabled'] = true;
  parent.add(mesh);
}

export function addCaribbeanSkyDome(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
): void {
  const skyGeo = reg.trackGeometry(new THREE.SphereGeometry(42, 32, 20));
  const skyMat = createCaribbeanSkyDomeMaterial(reg);
  const skyDome = new THREE.Mesh(skyGeo, skyMat);
  skyDome.name = 'caribbean_sky_dome';
  skyDome.position.set(0, 2.5, -3);
  skyDome.castShadow = false;
  skyDome.receiveShadow = false;
  getUserData(skyDome)['hitDisabled'] = true;
  parent.add(skyDome);

  let apronTex: THREE.Texture;
  const feathered = createFeatheredRadialCanvas(srgbTone(176, 144, 108), 0.68, 128);
  if (feathered) {
    const canvasTex = new THREE.CanvasTexture(feathered);
    canvasTex.colorSpace = THREE.SRGBColorSpace;
    canvasTex.needsUpdate = true;
    apronTex = reg.trackTexture(canvasTex);
  } else {
    const size = 32;
    const data = new Uint8Array(size * size * 4);
    const tone = srgbTone(176, 144, 108);
    const r = Math.round(tone.r * 255);
    const g = Math.round(tone.g * 255);
    const b = Math.round(tone.b * 255);
    const half = (size - 1) * 0.5;
    for (let y = 0; y < size; y += 1) {
      for (let x = 0; x < size; x += 1) {
        const dist = Math.hypot((x - half) / half, (y - half) / half);
        const alpha = dist < 1 ? Math.round(Math.pow(1 - dist, 1.8) * 0.68 * 255) : 0;
        const idx = (y * size + x) * 4;
        data[idx] = r;
        data[idx + 1] = g;
        data[idx + 2] = b;
        data[idx + 3] = alpha;
      }
    }
    const dataTex = new THREE.DataTexture(data, size, size, THREE.RGBAFormat);
    dataTex.colorSpace = THREE.SRGBColorSpace;
    dataTex.magFilter = THREE.LinearFilter;
    dataTex.minFilter = THREE.LinearFilter;
    dataTex.needsUpdate = true;
    apronTex = reg.trackTexture(dataTex);
  }

  const groundGeo = reg.trackGeometry(new THREE.CircleGeometry(28, 32));
  groundGeo.rotateX(-Math.PI / 2);
  const groundMat = reg.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: apronTex,
      transparent: true,
      depthWrite: false,
    }),
  );
  const ground = new THREE.Mesh(groundGeo, groundMat);
  ground.position.set(0, -0.37, 0);
  ground.castShadow = false;
  ground.receiveShadow = false;
  getUserData(ground)['hitDisabled'] = true;
  parent.add(ground);
}

export function addLightQuads(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
  mat: THREE.Material,
  quads: ReadonlyArray<readonly [StageVec3, StageVec3, StageVec3, StageVec3]>,
): void {
  const positions: number[] = [];
  const uvs: number[] = [];
  const corners = [
    [0, 0, 1],
    [1, 1, 1],
    [2, 1, 0],
    [0, 0, 1],
    [2, 1, 0],
    [3, 0, 0],
  ] as const;
  for (const quad of quads) {
    for (const [i, u, v] of corners) {
      const p = quad[i];
      positions.push(p.x, p.y, p.z);
      uvs.push(u, v);
    }
  }
  const geo = reg.trackGeometry(new THREE.BufferGeometry());
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geo.computeBoundingSphere();
  const mesh = new THREE.Mesh(geo, mat);
  mesh.castShadow = false;
  mesh.receiveShadow = false;
  getUserData(mesh)['hitDisabled'] = true;
  parent.add(mesh);
}

export function addLouverSlats(
  emit: (w: number, h: number, d: number, x: number, y: number) => void,
  cx: number,
  cy: number,
  width: number,
  height: number,
): void {
  const count = Math.max(3, Math.floor(height / 0.11));
  const pitch = height / count;
  for (let i = 0; i < count; i += 1) {
    emit(width - 0.1, pitch * 0.42, 0.085, cx, cy - height * 0.5 + pitch * (i + 0.5));
  }
}

export interface ArchSpec {
  readonly x: number;
  readonly y: number;
  readonly z: number;
  readonly radius: number;
  readonly rise: number;
}

export function addPlasterArches(
  parent: THREE.Object3D,
  reg: DisposableRegistry,
  mat: THREE.Material,
  arches: readonly ArchSpec[],
  shadowsEnabled = false,
): void {
  if (arches.length === 0) return;
  const geo = reg.trackGeometry(new THREE.TorusGeometry(1, 0.11, 6, 20, Math.PI));
  const mesh = new THREE.InstancedMesh(geo, mat, arches.length);
  mesh.castShadow = shadowsEnabled;
  mesh.receiveShadow = shadowsEnabled;
  getUserData(mesh)['hitDisabled'] = true;
  arches.forEach((a, i) => {
    mesh.setMatrixAt(
      i,
      new THREE.Matrix4().compose(
        new THREE.Vector3(a.x, a.y, a.z),
        new THREE.Quaternion(),
        new THREE.Vector3(a.radius, a.radius * a.rise, a.radius),
      ),
    );
  });
  mesh.instanceMatrix.needsUpdate = true;
  mesh.computeBoundingSphere();
  reg.trackObjectTree(mesh);
  parent.add(mesh);
}

export function addColonialNeighborFacade(
  mats: FamilyHouseMaterials,
  opts: {
    readonly x: number;
    readonly z: number;
    readonly width: number;
    readonly height: number;
    readonly depth: number;
    readonly wallMat: THREE.Material;
    readonly doorOnRight: boolean;
    readonly balcony: boolean;
  },
  batcher: GeometryBatcher,
  barrelMatrices: THREE.Matrix4[],
): void {
  const parentMat = new THREE.Matrix4().makeTranslation(opts.x, 0, opts.z);
  const { width, height, depth } = opts;
  const frontZ = depth * 0.5;

  const emitBox = (
    w: number,
    h: number,
    d: number,
    mat: THREE.Material,
    x: number,
    y: number,
    z: number,
  ): void => {
    batcher.add(mat, w, h, d, x, y, z, {
      parentMatrix: parentMat,
      castShadow: true,
      receiveShadow: true,
    });
  };

  emitBox(width, height, depth, opts.wallMat, 0, height * 0.5, 0);
  emitBox(width + 0.06, 0.18, depth + 0.06, mats.plinthStone, 0, 0.09, 0);
  emitBox(width + 0.03, 0.88, depth + 0.03, mats.creamTrim, 0, 0.48, 0);
  emitBox(width + 0.14, 0.16, depth + 0.14, mats.whitePlaster, 0, height + 0.06, 0);
  emitBox(width + 0.2, 0.1, depth + 0.2, mats.terracottaRoof, 0, height + 0.18, 0);

  const tileLen = depth + 0.24;
  for (let tx = -width * 0.5; tx <= width * 0.5 + 0.01; tx += 0.34) {
    const local = new THREE.Matrix4().compose(
      new THREE.Vector3(tx, height + 0.24, 0),
      new THREE.Quaternion(),
      new THREE.Vector3(1, 1, tileLen),
    );
    barrelMatrices.push(parentMat.clone().multiply(local));
  }

  for (const side of [-1, 1]) {
    const px = side * (width * 0.5 - 0.07);
    emitBox(0.16, height - 0.02, 0.08, mats.whitePlaster, px, height * 0.5, frontZ + 0.02);
    emitBox(0.22, 0.2, 0.11, mats.whitePlaster, px, 1.0, frontZ + 0.02);
    emitBox(0.22, 0.12, 0.11, mats.whitePlaster, px, height - 0.14, frontZ + 0.02);
  }
  emitBox(width + 0.04, 0.08, 0.07, mats.whitePlaster, 0, height - 0.05, frontZ + 0.02);
  emitBox(width - 0.3, 0.1, 0.08, mats.whitePlaster, 0, 2.3, frontZ + 0.02);

  const openingH = opts.balcony ? 1.45 : 1.1;
  const openingY = opts.balcony ? 2.7 + openingH * 0.5 : 3.3;
  const openingW = opts.balcony ? 0.84 : 0.66;
  emitBox(openingW + 0.14, openingH + 0.06, 0.08, mats.mahogany, 0, openingY, frontZ + 0.02);
  emitBox(openingW - 0.08, openingH - 0.12, 0.05, mats.mahoganyShuttered, 0, openingY, frontZ + 0.05);
  addLouverSlats(
    (w, h, d, x, y) => {
      emitBox(w, h, d, mats.mahogany, x, y, frontZ + 0.04);
    },
    0,
    openingY,
    openingW - 0.08,
    openingH - 0.12,
  );
  emitBox(0.05, openingH - 0.08, 0.1, mats.mahogany, 0, openingY, frontZ + 0.045);
  for (const side of [-1, 1]) {
    emitBox(0.11, openingH + 0.08, 0.17, mats.whitePlaster, side * (openingW * 0.5 + 0.12), openingY, frontZ + 0.06);
  }
  emitBox(openingW + 0.4, 0.1, 0.2, mats.whitePlaster, 0, openingY + openingH * 0.5 + 0.07, frontZ + 0.07);

  if (opts.balcony) {
    emitBox(1.56, 0.11, 0.48, mats.creamTrim, 0, 2.645, frontZ + 0.22);
    emitBox(1.48, 0.05, 0.42, mats.plinthStone, 0, 2.568, frontZ + 0.19);
    for (const cx of [-0.58, 0, 0.58]) {
      emitBox(0.11, 0.13, 0.38, mats.cedarRafters, cx, 2.478, frontZ + 0.17);
      emitBox(0.11, 0.13, 0.2, mats.cedarRafters, cx, 2.348, frontZ + 0.08);
    }
    const railZ = frontZ + 0.43;
    emitBox(1.52, 0.05, 0.05, mats.wroughtIron, 0, 3.54, railZ);
    emitBox(1.52, 0.035, 0.035, mats.wroughtIron, 0, 2.8, railZ);
    for (const side of [-1, 1]) {
      emitBox(0.035, 0.05, 0.43, mats.wroughtIron, side * 0.74, 3.54, frontZ + 0.215);
      emitBox(0.04, 0.86, 0.04, mats.wroughtIron, side * 0.74, 3.12, railZ);
    }
    for (let i = 1; i < 11; i += 1) {
      emitBox(0.024, 0.82, 0.024, mats.wroughtIron, -0.74 + i * (1.48 / 11), 3.12, railZ);
    }
  } else {
    emitBox(openingW + 0.34, 0.08, 0.2, mats.creamTrim, 0, openingY - openingH * 0.5 - 0.05, frontZ + 0.07);
  }

  const doorX = opts.doorOnRight ? 0.44 : -0.44;
  const winX = -doorX;
  emitBox(0.72, 1.86, 0.08, mats.mahogany, doorX, 0.95, frontZ + 0.02);
  emitBox(0.5, 0.76, 0.04, mats.cedarRafters, doorX, 1.38, frontZ + 0.05);
  emitBox(0.5, 0.62, 0.04, mats.cedarRafters, doorX, 0.54, frontZ + 0.05);
  emitBox(0.84, 0.08, 0.22, mats.creamTrim, doorX, 0.04, frontZ + 0.08);
  emitBox(0.05, 0.05, 0.05, mats.brass, doorX + (opts.doorOnRight ? -0.22 : 0.22), 0.94, frontZ + 0.09);

  emitBox(0.66, 1.04, 0.08, mats.mahogany, winX, 1.36, frontZ + 0.02);
  emitBox(0.5, 0.88, 0.05, mats.mahoganyShuttered, winX, 1.36, frontZ + 0.05);
  addLouverSlats(
    (w, h, d, x, y) => {
      emitBox(w, h, d, mats.mahogany, x, y, frontZ + 0.04);
    },
    winX,
    1.36,
    0.5,
    0.88,
  );
  emitBox(0.88, 0.09, 0.15, mats.whitePlaster, doorX, 1.93, frontZ + 0.05);
  emitBox(0.82, 0.09, 0.15, mats.whitePlaster, winX, 1.93, frontZ + 0.05);
  emitBox(0.82, 0.08, 0.18, mats.creamTrim, winX, 0.8, frontZ + 0.06);
}

// Some older descriptors omit the windows entirely. Keep their authored
// treatments without baking a second copy of the room layout into the stage.
export function houseWindow(
  shell: StageSceneShell,
  wall: StageSceneWindowSpec['wall'],
  authored: () => { readonly shell: StageSceneShell },
): StageSceneWindowSpec {
  const match = (w: StageSceneWindowSpec) => w.wall === wall;
  const window = shell.windows?.find(match) ?? authored().shell.windows?.find(match);
  if (!window) throw new Error(`Missing authored ${wall} window`);
  return window;
}

export function buildInteriorShell(
  group: THREE.Group,
  reg: DisposableRegistry,
  mats: FamilyHouseMaterials,
  opts: {
    readonly shell: StageSceneShell;
    readonly floorMat: THREE.Material;
    readonly wallMat: THREE.Material;
    readonly backWindow?: StageSceneWindowSpec;
  },
  shadowsEnabled = false,
): { readonly cutawayWalls: { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[] } {
  const { shell, floorMat, wallMat } = opts;
  const { halfW: hw, halfD: hd, wallHeight } = shell;
  const width = hw * 2;
  const depth = hd * 2;
  const wallT = 0.24;
  const VIGA_Y = Math.min(2.92, wallHeight - 0.13);

  const floorBatch = new GeometryBatcher();
  floorBatch.add(mats.plinthStone, width + 0.56, 0.24, depth + 0.56, 0, -0.25, 0);
  floorBatch.add(mats.mahoganyTrim, width + 0.36, 0.16, depth + 0.36, 0, -0.09, 0);
  floorBatch.add(floorMat, width, 0.06, depth, 0, -0.03, 0, { castShadow: false });
  const floorGroup = new THREE.Group();
  floorGroup.name = 'interior_floor_plinth';
  floorBatch.flush(floorGroup, reg, shadowsEnabled);
  group.add(floorGroup);

  const cutawayWalls: { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[] = [];

  // North wall
  const northGroup = new THREE.Group();
  northGroup.name = 'wall_north';
  const northBatch = new GeometryBatcher();
  northBatch.add(wallMat, width + wallT * 2, wallHeight, wallT, 0, wallHeight * 0.5, -hd - wallT * 0.5);
  northBatch.add(mats.mahogany, width + wallT * 2 + 0.08, 0.1, wallT + 0.08, 0, wallHeight + 0.05, -hd - wallT * 0.5);
  northBatch.add(mats.creamTrim, width, 0.08, 0.07, 0, wallHeight - 0.04, -hd + 0.035);
  northBatch.add(mats.mahogany, width, 0.16, 0.05, 0, 0.08, -hd + 0.025);
  northBatch.add(mats.creamTrim, width, 0.06, 0.06, 0, 0.96, -hd + 0.03);
  northBatch.add(mats.cedarRafters, width, 0.14, 0.18, 0, VIGA_Y, -hd + 0.09);

  if (opts.backWindow) {
    const { position: { x, y, z }, width: w, height: h } = opts.backWindow;
    northBatch.add(mats.mahogany, w, h, 0.08, x, y, z);
    northBatch.add(mats.windowGlow, w - 0.26, h - 0.26, 0.06, x, y, z + 0.02, {
      castShadow: false,
      receiveShadow: false,
    });
    northBatch.add(mats.creamTrim, 0.06, h - 0.24, 0.08, x, y, z + 0.04);
    northBatch.add(mats.creamTrim, w - 0.24, 0.06, 0.08, x, y, z + 0.04);
    const offset = w * 0.5 + 0.12;
    northBatch.add(mats.mahoganyShuttered, 0.34, h - 0.14, 0.06, x - offset, y, z + 0.04);
    northBatch.add(mats.mahoganyShuttered, 0.34, h - 0.14, 0.06, x + offset, y, z + 0.04);
    for (const sx of [x - offset, x + offset]) {
      addLouverSlats(
        (sw, sh, sd, slatX, slatY) => {
          northBatch.add(mats.mahogany, sw, sh, sd, slatX, slatY, z + 0.04);
        },
        sx,
        y,
        0.34,
        h - 0.14,
      );
    }
  }
  northBatch.flush(northGroup, reg, shadowsEnabled);
  addFloorWallAoStrip(northGroup, reg, mats, width, 0.44, 0, 0.004, -hd + 0.22, 0, 'wall_ao_north');
  group.add(northGroup);
  cutawayWalls.push({ side: 'north', object: northGroup });

  if (shell.hasWestWall !== false) {
    const westGroup = new THREE.Group();
    westGroup.name = 'wall_west';
    const westBatch = new GeometryBatcher();
    westBatch.add(wallMat, wallT, wallHeight, depth, -hw - wallT * 0.5, wallHeight * 0.5, 0);
    westBatch.add(mats.mahogany, wallT + 0.08, 0.1, depth + 0.08, -hw - wallT * 0.5, wallHeight + 0.05, 0);
    westBatch.add(mats.creamTrim, 0.07, 0.08, depth, -hw + 0.035, wallHeight - 0.04, 0);
    westBatch.add(mats.mahogany, 0.05, 0.16, depth, -hw + 0.025, 0.08, 0);
    westBatch.add(mats.cedarRafters, 0.18, 0.14, depth - 0.18, -hw + 0.09, VIGA_Y, 0.09);
    westBatch.add(mats.mahogany, wallT + 0.04, wallHeight, 0.04, -hw - wallT * 0.5, wallHeight * 0.5, hd + 0.015);
    westBatch.flush(westGroup, reg, shadowsEnabled);
    addFloorWallAoStrip(westGroup, reg, mats, depth, 0.44, -hw + 0.22, 0.004, 0, Math.PI * 0.5, 'wall_ao_west');
    group.add(westGroup);
    cutawayWalls.push({ side: 'west', object: westGroup });
  }

  if (shell.hasEastWall !== false) {
    const eastGroup = new THREE.Group();
    eastGroup.name = 'wall_east';
    const eastBatch = new GeometryBatcher();
    eastBatch.add(wallMat, wallT, wallHeight, depth, hw + wallT * 0.5, wallHeight * 0.5, 0);
    eastBatch.add(mats.mahogany, wallT + 0.08, 0.1, depth + 0.08, hw + wallT * 0.5, wallHeight + 0.05, 0);
    eastBatch.add(mats.creamTrim, 0.07, 0.08, depth, hw - 0.035, wallHeight - 0.04, 0);
    eastBatch.add(mats.mahogany, 0.05, 0.16, depth, hw - 0.025, 0.08, 0);
    eastBatch.add(mats.cedarRafters, 0.18, 0.14, depth - 0.18, hw - 0.09, VIGA_Y, 0.09);
    eastBatch.add(mats.mahogany, wallT + 0.04, wallHeight, 0.04, hw + wallT * 0.5, wallHeight * 0.5, hd + 0.015);
    eastBatch.flush(eastGroup, reg, shadowsEnabled);
    addFloorWallAoStrip(eastGroup, reg, mats, depth, 0.44, hw - 0.22, 0.004, 0, -Math.PI * 0.5, 'wall_ao_east');
    group.add(eastGroup);
    cutawayWalls.push({ side: 'east', object: eastGroup });
  }

  // Empty south cutaway anchor group so OcclusionManager hides south doorway wall visuals from SE/SW.
  const southGroup = new THREE.Group();
  southGroup.name = 'wall_south';
  group.add(southGroup);
  cutawayWalls.push({ side: 'south', object: southGroup });

  return { cutawayWalls };
}

const PORTAL_LABELS_ES: Readonly<Record<string, string>> = {
  sign_family_living: 'La sala',
  sign_family_kitchen: 'La cocina',
  sign_family_patio: 'El patio',
  sign_family_bedroom: 'El cuarto',
  sign_family_bathroom: 'El baño',
  sign_family_front: 'El frente',
};

export function resolvePortalLabelEs(doorway: StageSceneDoorway): string {
  if (doorway.labelKey && PORTAL_LABELS_ES[doorway.labelKey]) {
    return PORTAL_LABELS_ES[doorway.labelKey] ?? 'Entrar';
  }
  if (doorway.id === 'door_to_patio') return 'El patio';
  if (doorway.id === 'door_to_kitchen') return 'La cocina';
  if (doorway.id === 'door_to_bedroom') return 'El cuarto';
  if (doorway.id === 'door_to_bathroom') return 'El baño';
  if (doorway.id === 'door_to_front') return 'El frente';
  if (doorway.id === 'door_to_living') return 'La sala';
  return 'Entrar';
}

export function buildColonialPortalVisual(
  doorway: StageSceneDoorway,
  isLowProfileThreshold: boolean,
  mats: FamilyHouseMaterials,
  reg: DisposableRegistry,
  shadowsEnabled = false,
  doormatLabelOverride?: string,
  opening?: FrontGeometry['opening'],
): {
  readonly visualGroup: THREE.Group;
  readonly panelPivot: THREE.Group;
  readonly highlightMaterial: THREE.MeshStandardMaterial;
  readonly floorDoormatGroup: THREE.Group | null;
} {
  const visualGroup = new THREE.Group();
  visualGroup.position.set(doorway.position.x, doorway.position.y, doorway.position.z);
  visualGroup.rotation.y = doorway.rotationY;

  const panelPivot = new THREE.Group();
  const labelEs = resolvePortalLabelEs(doorway);
  const doormatLabelEs = doormatLabelOverride ?? labelEs;
  const highlightMat = reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: srgbTone(216, 173, 77),
      emissive: srgbTone(245, 194, 72),
      emissiveIntensity: 0,
      roughness: 0.34,
      metalness: 0.62,
    }),
  );

  const floorDoormatGroup = new THREE.Group();
  floorDoormatGroup.name = `doorway_doormat_${doorway.id}`;
  floorDoormatGroup.position.set(doorway.position.x, doorway.position.y, doorway.position.z);
  floorDoormatGroup.rotation.y = doorway.rotationY;

  if (isLowProfileThreshold) {
    // Keep flush south threshold mat on floor without protruding wooden step box
    const flushTrim = new THREE.Mesh(
      reg.trackGeometry(new THREE.BoxGeometry(1.26, 0.006, 0.028)),
      highlightMat,
    );
    flushTrim.position.set(0, 0.004, 0.03);
    getUserData(flushTrim)['hitDisabled'] = true;
    panelPivot.add(flushTrim);
    visualGroup.add(panelPivot);

    const matTex = createThresholdMatMaterial(reg, doormatLabelEs);
    addBox(floorDoormatGroup, reg, 1.24, 0.018, 0.56, matTex, 0, 0.01, -0.26, false, true, shadowsEnabled);
  } else {
    const batch = new GeometryBatcher();
    // Other rooms use a standard leaf. The front leaf must fit its authored opening.
    const w = opening?.leafWidth ?? 1;
    const h = opening?.leafHeight ?? 2.12;
    const halfW = w * 0.5;
    const halfH = h * 0.5;
    // Recess the light beyond the hinged leaf, with dark returns at the sides.
    const sunlight = reg.trackMaterial(new THREE.MeshBasicMaterial({ color: srgbTone(255, 217, 150) }));
    addBox(visualGroup, reg, w + 0.1, h + 0.08, 0.02, sunlight, 0, halfH + 0.04, -0.14, false, false, shadowsEnabled);
    for (const x of [-halfW - 0.05, halfW + 0.05]) {
      batch.add(mats.mahogany, 0.08, h + 0.08, 0.14, x, halfH + 0.04, -0.09);
    }
    batch.add(mats.mahogany, 0.14, h + 0.14, 0.16, -halfW - 0.08, halfH + 0.07, 0.03);
    batch.add(mats.mahogany, 0.14, h + 0.14, 0.16, halfW + 0.08, halfH + 0.07, 0.03);
    batch.add(mats.mahogany, w + 0.36, 0.16, 0.18, 0, h + 0.16, 0.03);
    batch.flush(visualGroup, reg, shadowsEnabled);

    // Hinged mahogany door leaf
    panelPivot.position.set(-halfW, 0, 0.04);
    const leafBatch = new GeometryBatcher();
    leafBatch.add(mats.doorFieldWood, w, h, 0.05, halfW, halfH, 0);
    leafBatch.add(mats.doorFrameWood, 0.12, h, 0.08, 0.06, halfH, 0);
    leafBatch.add(mats.doorFrameWood, 0.12, h, 0.08, w - 0.06, halfH, 0);
    leafBatch.add(mats.doorFrameWood, w - 0.24, 0.16, 0.08, halfW, 0.14, 0);
    leafBatch.add(mats.doorFrameWood, w - 0.24, 0.14, 0.08, halfW, halfH - 0.02, 0);
    leafBatch.add(mats.doorFrameWood, w - 0.24, 0.14, 0.08, halfW, h - 0.1, 0);
    leafBatch.flush(panelPivot, reg, shadowsEnabled);

    const knob = new THREE.Mesh(
      reg.trackGeometry(new THREE.SphereGeometry(0.04, 10, 10)),
      highlightMat,
    );
    knob.position.set(w - 0.14, 1.02, 0.06);
    getUserData(knob)['hitDisabled'] = true;
    panelPivot.add(knob);
    visualGroup.add(panelPivot);

    const signMat = createSignPlaqueMaterial(reg, labelEs);
    addBox(visualGroup, reg, 1.14, 0.28, 0.07, signMat, 0, h + 0.42, 0.08, true, true, shadowsEnabled);

    const matTex = createThresholdMatMaterial(reg, doormatLabelEs);
    const matLocalZ = doorway.direction === 'south' ? -0.26 : 0.34;
    addBox(floorDoormatGroup, reg, 1.04, 0.018, 0.52, matTex, 0, 0.01, matLocalZ, false, true, shadowsEnabled);
  }

  return { visualGroup, panelPivot, highlightMaterial: highlightMat, floorDoormatGroup };
}
