import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import type { DisposableRegistry } from './materials.ts';
import type {
  StageScenePropPlacement,
  StageSceneShell,
  ThreeTownStagePaletteOverrides,
} from './types.ts';

export interface ColoredGeometryPart {
  readonly geometry: THREE.BufferGeometry;
  readonly color: THREE.Color;
}

export interface PropSculptContext {
  readonly spec: StageScenePropPlacement;
  readonly key: string;
  readonly idKey: string;
  readonly tokens: ReadonlySet<string>;
  readonly idTokens: ReadonlySet<string>;
  readonly boxW: number;
  readonly boxH: number;
  readonly boxD: number;
  readonly cx: number;
  readonly minY: number;
  readonly cz: number;
  readonly group: THREE.Group;
  readonly registry: DisposableRegistry;
  readonly overrides?: ThreeTownStagePaletteOverrides | undefined;
  readonly shell?: StageSceneShell | undefined;
}

/**
 * Merges multiple Three.js geometries into a single non-indexed BufferGeometry
 * with per-vertex linear RGB colors, disposing every temporary input geometry.
 */
export function mergeColoredParts(parts: readonly ColoredGeometryPart[]): THREE.BufferGeometry {
  const prepared: THREE.BufferGeometry[] = [];
  for (const part of parts) {
    const base = part.geometry.index ? part.geometry.toNonIndexed() : part.geometry.clone();
    part.geometry.dispose();
    if (!base.hasAttribute('normal')) {
      base.computeVertexNormals();
    }
    if (base.hasAttribute('uv')) {
      base.deleteAttribute('uv');
    }
    const pos = base.getAttribute('position');
    const colors = new Float32Array(pos.count * 3);
    for (let i = 0; i < pos.count; i += 1) {
      colors[i * 3] = part.color.r;
      colors[i * 3 + 1] = part.color.g;
      colors[i * 3 + 2] = part.color.b;
    }
    base.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    prepared.push(base);
  }

  const merged = mergeGeometries(prepared, false);
  for (const g of prepared) {
    g.dispose();
  }
  return merged;
}

/**
 * Merges multiple geometries sharing one material into a single BufferGeometry,
 * disposing every temporary input geometry.
 */
export function mergeUniformParts(geometries: readonly THREE.BufferGeometry[]): THREE.BufferGeometry {
  if (geometries.length === 1 && geometries[0]) {
    return geometries[0];
  }
  const prepared: THREE.BufferGeometry[] = [];
  for (const geo of geometries) {
    const base = geo.index ? geo.toNonIndexed() : geo.clone();
    geo.dispose();
    if (!base.hasAttribute('normal')) {
      base.computeVertexNormals();
    }
    prepared.push(base);
  }
  const merged = mergeGeometries(prepared, false);
  for (const g of prepared) {
    g.dispose();
  }
  return merged;
}

export function makeBox(
  w: number,
  h: number,
  d: number,
  x: number,
  y: number,
  z: number,
): THREE.BoxGeometry {
  const geo = new THREE.BoxGeometry(Math.max(0.01, w), Math.max(0.01, h), Math.max(0.01, d));
  geo.translate(x, y, z);
  return geo;
}

export function makeCyl(
  rt: number,
  rb: number,
  h: number,
  x: number,
  y: number,
  z: number,
  segs = 10,
): THREE.CylinderGeometry {
  const geo = new THREE.CylinderGeometry(
    Math.max(0.005, rt),
    Math.max(0.005, rb),
    Math.max(0.01, h),
    segs,
  );
  geo.translate(x, y, z);
  return geo;
}

export function makeCone(
  r: number,
  h: number,
  x: number,
  y: number,
  z: number,
  segs = 10,
): THREE.ConeGeometry {
  const geo = new THREE.ConeGeometry(Math.max(0.005, r), Math.max(0.01, h), segs);
  geo.translate(x, y, z);
  return geo;
}

export function makeIco(
  r: number,
  x: number,
  y: number,
  z: number,
  detail = 1,
): THREE.IcosahedronGeometry {
  const geo = new THREE.IcosahedronGeometry(Math.max(0.01, r), detail);
  geo.translate(x, y, z);
  return geo;
}

export function finalizeMergedParts(
  group: THREE.Group,
  parts: readonly ColoredGeometryPart[],
  registry: DisposableRegistry,
  roughness = 0.72,
  metalness = 0.04,
): THREE.Group {
  const merged = registry.trackGeometry(mergeColoredParts(parts));
  const mat = registry.trackMaterial(
    new THREE.MeshStandardMaterial({
      vertexColors: true,
      roughness,
      metalness,
    }),
  );
  group.add(new THREE.Mesh(merged, mat));
  return group;
}
