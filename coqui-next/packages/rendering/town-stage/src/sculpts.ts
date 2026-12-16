import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import type { DisposableRegistry } from './materials.ts';
import { resolveMaterialColor } from './palette.ts';
import type { StageScenePropPlacement, ThreeTownStagePaletteOverrides } from './types.ts';

export interface ColoredGeometryPart {
  readonly geometry: THREE.BufferGeometry;
  readonly color: THREE.Color;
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

function createStripedBallTexture(
  stripeA: THREE.Color,
  stripeB: THREE.Color,
  registry: DisposableRegistry,
): THREE.CanvasTexture | null {
  if (
    typeof document === 'undefined' ||
    (typeof navigator !== 'undefined' && navigator.userAgent.includes('jsdom'))
  ) {
    return null;
  }
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;

  ctx.fillStyle = stripeA.getStyle();
  ctx.fillRect(0, 0, 64, 64);
  ctx.fillStyle = stripeB.getStyle();
  ctx.fillRect(0, 22, 64, 20);
  ctx.fillRect(24, 0, 16, 64);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return registry.trackTexture(tex);
}

function buildBallSculpt(
  w: number,
  h: number,
  d: number,
  cx: number,
  minY: number,
  cz: number,
  isOccludable: boolean,
  registry: DisposableRegistry,
  overrides?: ThreeTownStagePaletteOverrides,
): THREE.Group {
  const group = new THREE.Group();
  const radius = Math.max(0.12, Math.min(w, h, d) * 0.5);
  const geo = registry.trackGeometry(new THREE.SphereGeometry(radius, 16, 12));
  const colorA = resolveMaterialColor('terracotta_tile', overrides);
  const colorB = resolveMaterialColor('cream_trim', overrides);
  const tex = createStripedBallTexture(colorA, colorB, registry);

  const mat = registry.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: tex ? colorB : colorA,
      ...(tex ? { map: tex } : {}),
      roughness: 0.45,
      metalness: 0.05,
    }),
  );
  if (isOccludable) {
    mat.needsUpdate = true;
  }
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.set(cx, minY + radius, cz);
  group.add(mesh);
  return group;
}

export function buildProceduralPropVisual(
  spec: StageScenePropPlacement,
  isOccludable: boolean,
  registry: DisposableRegistry,
  overrides?: ThreeTownStagePaletteOverrides,
): THREE.Group {
  const key = `${spec.id} ${spec.itemId ?? ''} ${spec.touchAreaId ?? ''}`.toLowerCase();
  const boxW = Math.max(0.16, spec.bounds3d.maxX - spec.bounds3d.minX);
  const boxH = Math.max(0.03, spec.bounds3d.maxY - spec.bounds3d.minY);
  const boxD = Math.max(0.16, spec.bounds3d.maxZ - spec.bounds3d.minZ);
  const cx = (spec.bounds3d.minX + spec.bounds3d.maxX) * 0.5;
  const minY = spec.bounds3d.minY;
  const cz = (spec.bounds3d.minZ + spec.bounds3d.maxZ) * 0.5;

  if (key.includes('ball') || key.includes('bola')) {
    return buildBallSculpt(boxW, boxH, boxD, cx, minY, cz, isOccludable, registry, overrides);
  }

  const group = new THREE.Group();
  const woodColor = resolveMaterialColor('mahogany', overrides);
  const trimColor = resolveMaterialColor('cream_trim', overrides);
  const stoneColor = resolveMaterialColor('quartz_counter', overrides);
  const metalColor = resolveMaterialColor('brass', overrides);
  const foliageColor = resolveMaterialColor('park_meadow_grass', overrides);
  const potColor = resolveMaterialColor('terracotta_tile', overrides);
  const glowColor = resolveMaterialColor('window_glow', overrides);
  const rugColor = resolveMaterialColor('caribbean_rug', overrides);

  const makeVertexMat = (roughness = 0.72, metalness = 0.04): THREE.MeshStandardMaterial =>
    registry.trackMaterial(
      new THREE.MeshStandardMaterial({
        vertexColors: true,
        roughness,
        metalness,
      }),
    );

  // Rugs & mats
  if (key.includes('rug') || key.includes('mat') || key.includes('alfombra')) {
    const h = Math.min(0.035, Math.max(0.015, boxH));
    const outer = new THREE.BoxGeometry(boxW, h, boxD);
    outer.translate(cx, minY + h * 0.5, cz);
    const inner = new THREE.BoxGeometry(boxW * 0.78, h + 0.004, boxD * 0.78);
    inner.translate(cx, minY + h * 0.5, cz);
    const merged = registry.trackGeometry(
      mergeColoredParts([
        { geometry: outer, color: trimColor },
        { geometry: inner, color: rugColor },
      ]),
    );
    group.add(new THREE.Mesh(merged, makeVertexMat(0.95, 0)));
    return group;
  }

  // Shower / glass partitions
  if (key.includes('shower') || key.includes('glass') || key.includes('ducha')) {
    const frameParts: ColoredGeometryPart[] = [];
    const postW = 0.05;
    const leftPost = new THREE.BoxGeometry(postW, boxH, postW);
    leftPost.translate(cx - boxW * 0.5 + postW * 0.5, minY + boxH * 0.5, cz);
    const rightPost = new THREE.BoxGeometry(postW, boxH, postW);
    rightPost.translate(cx + boxW * 0.5 - postW * 0.5, minY + boxH * 0.5, cz);
    const rail = new THREE.BoxGeometry(boxW, 0.05, 0.05);
    rail.translate(cx, minY + boxH - 0.025, cz);
    frameParts.push(
      { geometry: leftPost, color: metalColor },
      { geometry: rightPost, color: metalColor },
      { geometry: rail, color: metalColor },
    );
    const frameMesh = new THREE.Mesh(
      registry.trackGeometry(mergeColoredParts(frameParts)),
      makeVertexMat(0.35, 0.7),
    );
    group.add(frameMesh);

    const glassGeo = registry.trackGeometry(
      new THREE.BoxGeometry(Math.max(0.1, boxW - 0.08), boxH - 0.06, 0.03),
    );
    const glassMat = registry.trackMaterial(
      new THREE.MeshStandardMaterial({
        color: resolveMaterialColor('shower_glass', overrides),
        transparent: true,
        opacity: 0.42,
        roughness: 0.14,
        metalness: 0.08,
      }),
    );
    const glassMesh = new THREE.Mesh(glassGeo, glassMat);
    glassMesh.position.set(cx, minY + boxH * 0.5, cz);
    group.add(glassMesh);
    return group;
  }

  // Planters / plants / trees / bushes
  if (
    key.includes('planter') ||
    key.includes('plant') ||
    key.includes('mata') ||
    key.includes('bush') ||
    key.includes('tree')
  ) {
    const potH = Math.min(boxH * 0.45, 0.45);
    const potR = Math.min(boxW, boxD) * 0.34;
    const pot = new THREE.CylinderGeometry(potR, potR * 0.78, potH, 10);
    pot.translate(cx, minY + potH * 0.5, cz);
    const crownR = Math.min(boxW, boxD) * 0.45;
    const crown = new THREE.IcosahedronGeometry(crownR, 1);
    crown.scale(1, Math.max(0.7, (boxH - potH * 0.6) / Math.max(0.2, crownR * 2)), 1);
    crown.translate(cx, minY + potH + (boxH - potH) * 0.48, cz);
    const merged = registry.trackGeometry(
      mergeColoredParts([
        { geometry: pot, color: potColor },
        { geometry: crown, color: foliageColor },
      ]),
    );
    group.add(new THREE.Mesh(merged, makeVertexMat(0.84, 0.02)));
    return group;
  }

  // Lamps / lights
  if (key.includes('lamp') || key.includes('light')) {
    const baseH = boxH * 0.55;
    const baseR = Math.min(boxW, boxD) * 0.22;
    const base = new THREE.CylinderGeometry(baseR * 0.5, baseR, baseH, 10);
    base.translate(cx, minY + baseH * 0.5, cz);
    const shadeH = boxH * 0.45;
    const shadeR = Math.min(boxW, boxD) * 0.46;
    const shade = new THREE.ConeGeometry(shadeR, shadeH, 12, 1, false);
    shade.translate(cx, minY + baseH + shadeH * 0.45, cz);
    const merged = registry.trackGeometry(
      mergeColoredParts([
        { geometry: base, color: metalColor },
        { geometry: shade, color: glowColor },
      ]),
    );
    group.add(new THREE.Mesh(merged, makeVertexMat(0.42, 0.2)));
    return group;
  }

  // Easels / mirrors / frames / paintings
  if (
    spec.displayKind === 'easel' ||
    key.includes('easel') ||
    key.includes('mirror') ||
    key.includes('frame') ||
    key.includes('painting') ||
    key.includes('picture')
  ) {
    const frameThick = Math.min(0.08, boxD);
    const frame = new THREE.BoxGeometry(boxW, boxH, frameThick);
    frame.translate(cx, minY + boxH * 0.5, cz);
    const panelColor = key.includes('mirror')
      ? resolveMaterialColor('shower_glass', overrides)
      : trimColor;
    const panel = new THREE.BoxGeometry(
      Math.max(0.1, boxW - 0.12),
      Math.max(0.1, boxH - 0.12),
      frameThick + 0.015,
    );
    panel.translate(cx, minY + boxH * 0.5, cz);
    const merged = registry.trackGeometry(
      mergeColoredParts([
        { geometry: frame, color: woodColor },
        { geometry: panel, color: panelColor },
      ]),
    );
    group.add(new THREE.Mesh(merged, makeVertexMat(0.45, 0.15)));
    return group;
  }

  // Counters / vanities / tables / cabinets / shelves / desks / islands
  if (
    key.includes('counter') ||
    key.includes('vanity') ||
    key.includes('table') ||
    key.includes('cabinet') ||
    key.includes('shelf') ||
    key.includes('desk') ||
    key.includes('island')
  ) {
    const topH = Math.min(0.08, boxH * 0.22);
    const bodyH = Math.max(0.1, boxH - topH);
    const body = new THREE.BoxGeometry(boxW * 0.94, bodyH, boxD * 0.94);
    body.translate(cx, minY + bodyH * 0.5, cz);
    const top = new THREE.BoxGeometry(boxW, topH, boxD);
    top.translate(cx, minY + bodyH + topH * 0.5, cz);
    const topColor = key.includes('counter') || key.includes('vanity') ? stoneColor : trimColor;
    const merged = registry.trackGeometry(
      mergeColoredParts([
        { geometry: body, color: woodColor },
        { geometry: top, color: topColor },
      ]),
    );
    group.add(new THREE.Mesh(merged, makeVertexMat(0.58, 0.04)));
    return group;
  }

  // Default multi-part stepped architectural silhouette (1 draw call)
  const plinthH = Math.min(0.08, boxH * 0.18);
  const upperH = Math.max(0.1, boxH - plinthH);
  const base = new THREE.BoxGeometry(boxW, plinthH, boxD);
  base.translate(cx, minY + plinthH * 0.5, cz);
  const body = new THREE.BoxGeometry(boxW * 0.94, upperH, boxD * 0.94);
  body.translate(cx, minY + plinthH + upperH * 0.5, cz);
  const merged = registry.trackGeometry(
    mergeColoredParts([
      { geometry: base, color: trimColor },
      { geometry: body, color: woodColor },
    ]),
  );
  group.add(new THREE.Mesh(merged, makeVertexMat(0.68, 0.03)));
  return group;
}
