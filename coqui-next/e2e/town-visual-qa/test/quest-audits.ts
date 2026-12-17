import * as THREE from 'three';
import { MOBILE_STAGE_LIMITS, type ThreeTownStage } from '@coqui/town-stage';
import type { TownSceneDescriptor, Vec3 } from '@coqui/town-scenes';
import type { NavMesh } from 'navcat';
import { createFindNearestPolyResult, DEFAULT_QUERY_FILTER, findNearestPoly } from 'navcat';
import { center, checkSpatial, requireValue } from './fixture.ts';
import type { RenderObserver } from './observe.ts';
import { RESOURCE_SWAP_COUNT } from './cases.ts';

export function projected(point: THREE.Vector3, camera: THREE.Camera) {
  const { x, y, z } = point.clone().project(camera);
  return { x: (x + 1) * innerWidth / 2, y: (1 - y) * innerHeight / 2,
    visible: Math.abs(z) < 1 && Math.abs(x) < 1 && Math.abs(y) < 1 };
}

export function data(object: THREE.Object3D): Record<string, unknown> {
  return object.userData as Record<string, unknown>;
}

function describe(object: THREE.Object3D) {
  return (data(object)['stageTarget'] as { id?: string } | undefined)?.id ?? (object.name || object.type);
}

function isMesh(object: THREE.Object3D): object is THREE.Mesh {
  return object instanceof THREE.Mesh;
}

function visibleMeshes(root: THREE.Object3D, camera: THREE.Camera) {
  const meshes: THREE.Mesh[] = [];
  root.traverseVisible((object) => {
    if (!isMesh(object) || !object.layers.test(camera.layers) || data(object)['isHitProxy'] === true) return;
    const materials = Array.isArray(object.material) ? object.material : [object.material];
    if (materials.some(({ visible, opacity }) => visible && opacity > 0)) meshes.push(object);
  });
  return meshes;
}

function visualRay(camera: THREE.Camera, x: number, y: number) {
  const ray = new THREE.Raycaster(undefined, undefined, 0.05, 200);
  ray.layers.mask = camera.layers.mask;
  ray.firstHitOnly = true;
  ray.setFromCamera(new THREE.Vector2(x * 2 / innerWidth - 1, 1 - y * 2 / innerHeight), camera);
  return ray;
}

function firstVisible(ray: THREE.Raycaster, meshes: THREE.Mesh[]) {
  return ray.intersectObjects<THREE.Mesh>(meshes, false).find(({ object, face }) => {
    const material = Array.isArray(object.material) ? object.material[face?.materialIndex ?? 0] : object.material;
    return material?.visible && material.opacity > 0;
  });
}

export function auditRaycastHitbox(stage: ThreeTownStage, render: RenderObserver, entityId: string) {
  const camera = requireValue(render.camera, 'rendered camera');
  const scene = requireValue(render.scene, 'rendered scene');
  const meshes = visibleMeshes(scene, camera);
  const targets = new Set(meshes.filter((mesh) => {
    const target = data(mesh)['stageTarget'] as { kind?: string; id?: string } | undefined;
    return target?.kind === 'item' && target.id === entityId;
  }));
  const bvhMeshes = [...targets].filter(({ geometry }) => geometry.boundsTree != null).length;
  const bounds = new THREE.Box2();
  let inFrame = true;
  for (const mesh of targets) {
    const vertices = mesh.geometry.getAttribute('position');
    for (let index = 0; index < vertices.count; index += 1) {
      const world = new THREE.Vector3().fromBufferAttribute(vertices, index).applyMatrix4(mesh.matrixWorld);
      const point = projected(world, camera);
      inFrame &&= point.visible;
      bounds.expandByPoint(new THREE.Vector2(point.x, point.y));
    }
  }
  const size = bounds.getSize(new THREE.Vector2());
  const rect = bounds.isEmpty() ? null : { x: bounds.min.x, y: bounds.min.y, width: size.x, height: size.y };
  const probes = rect && inFrame && size.x >= 3 && size.y >= 3 ? [0.3, 0.5, 0.7].flatMap((row) =>
    [0.3, 0.5, 0.7].map((column) => {
      const x = rect.x + rect.width * column;
      const y = rect.y + rect.height * row;
      const hit = firstVisible(visualRay(camera, x, y), meshes);
      const pick = stage.pickTargetAtScreenPos(x, y);
      return {
        x, y, firstVisible: hit ? describe(hit.object) : null,
        hitsTarget: hit !== undefined && targets.has(hit.object),
        firstHitBvh: hit?.object.geometry.boundsTree != null,
        pick, productionPick: pick?.kind === 'item' && pick.id === entityId,
      };
    })) : [];
  return {
    entityId, bounds: rect, inFrame: rect !== null && inFrame, bvhMeshes, probes,
    ok: bvhMeshes > 0 && bvhMeshes === targets.size && probes.length === 9 &&
      probes.every(({ hitsTarget, firstHitBvh, productionPick }) => hitsTarget && firstHitBvh && productionPick),
  };
}

export function beaconDiamond(render: RenderObserver) {
  const camera = requireValue(render.camera, 'rendered camera');
  const scene = requireValue(render.scene, 'rendered scene');
  return visibleMeshes(scene, camera).find((mesh) => mesh.geometry.type === 'OctahedronGeometry' &&
    data(mesh)['hitDisabled'] === true && data(mesh.parent ?? mesh)['hitDisabled'] === true &&
    mesh.parent?.children.filter((child) => isMesh(child) && child.geometry.type === 'RingGeometry').length === 2);
}

export function auditBeaconAlignment(render: RenderObserver, spec: TownSceneDescriptor, entityId: string) {
  const prop = requireValue(spec.props.find(({ id }) => id === entityId), entityId);
  const expectedAnchor = prop.beaconPos ?? { ...center(prop.hitBox), y: prop.hitBox.maxY + 0.35 };
  const camera = requireValue(render.camera, 'rendered camera');
  const scene = requireValue(render.scene, 'rendered scene');
  const anchor = new THREE.Vector3(expectedAnchor.x, expectedAnchor.y, expectedAnchor.z);
  const expected = projected(anchor, camera);
  const bob = 0.1;
  const upper = projected(anchor.clone().add(new THREE.Vector3(0, bob, 0)), camera);
  const lower = projected(anchor.clone().add(new THREE.Vector3(0, -bob, 0)), camera);
  const tolerancePx = 1 + Math.max(Math.hypot(upper.x - expected.x, upper.y - expected.y),
    Math.hypot(lower.x - expected.x, lower.y - expected.y));
  const mesh = beaconDiamond(render);
  const actual = mesh?.getWorldPosition(new THREE.Vector3()) ?? null;
  const screen = actual ? projected(actual, camera) : null;
  const driftPx = screen ? Math.hypot(screen.x - expected.x, screen.y - expected.y) : null;
  const first = screen?.visible ? firstVisible(visualRay(camera, screen.x, screen.y), visibleMeshes(scene, camera)) : null;
  const unobstructed = !!mesh && first?.object === mesh;
  return { expectedAnchor, expected, actual, screen, driftPx, tolerancePx, unobstructed,
    ok: expected.visible && screen?.visible === true && unobstructed && driftPx !== null && driftPx <= tolerancePx &&
      actual !== null && Math.hypot(actual.x - anchor.x, actual.z - anchor.z) <= 0.01 &&
      Math.abs(actual.y - anchor.y) <= bob + 0.01 };
}

export function navPoint(mesh: NavMesh, { x, y, z }: Vec3) {
  const result = findNearestPoly(createFindNearestPolyResult(), mesh, [x, y, z], [1e-6, 0.051, 1e-6], DEFAULT_QUERY_FILTER);
  return result.success && Math.hypot(result.position[0] - x, result.position[2] - z) < 1e-6 &&
    Math.abs(result.position[1] - y) <= 0.051;
}

export function auditSpatialLayout(scene: TownSceneDescriptor, mesh: NavMesh, pose: Vec3) {
  const issues = checkSpatial(scene);
  const spawn = navPoint(mesh, scene.spawn);
  const player = navPoint(mesh, pose);
  // Navmesh bounds and obstacles include the stage's production walk padding.
  // Check both sides of the room's local exit transition: approach and landing.
  const doorways = scene.doorways.map(({ id, walkTo, arrival }) => ({
    id, walkTo, arrival, approachClear: navPoint(mesh, walkTo), landingClear: navPoint(mesh, arrival),
  }));
  return { issues, spawn, player, doorways, polygons: polygonCount(mesh),
    ok: !issues.length && spawn && player && doorways.length > 0 &&
      doorways.every(({ approachClear, landingClear }) => approachClear && landingClear) };
}

export function polygonCount(mesh: NavMesh) {
  return Object.values(mesh.tiles).reduce((sum, { polys }) => sum + polys.length, 0);
}

export function readFrame(renderer: THREE.WebGLRenderer) {
  const gl = renderer.getContext();
  const { drawingBufferWidth: width, drawingBufferHeight: height } = gl;
  const pixels = new Uint8Array(width * height * 4);
  gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
  let lit = 0;
  let low = 255;
  let high = 0;
  for (let index = 0; index < pixels.length; index += 16) {
    const light = Math.max(pixels[index] ?? 0, pixels[index + 1] ?? 0, pixels[index + 2] ?? 0);
    if (light > 12) lit += 1;
    low = Math.min(low, light);
    high = Math.max(high, light);
  }
  return {
    webgl2: gl instanceof WebGL2RenderingContext, width, height, drawCalls: renderer.info.render.calls,
    triangles: renderer.info.render.triangles, litCoverage: lit / Math.ceil(pixels.length / 16), range: high - low,
  };
}

export type FrameEvidence = ReturnType<typeof readFrame>;
export type SwapSample = { roomId: string; serial: number; geometries: number; textures: number };

export function auditRenderHealth(frame: FrameEvidence | null, samples: readonly SwapSample[]) {
  const cap = MOBILE_STAGE_LIMITS.maxDrawCalls;
  const issues: string[] = [];
  if (!frame?.webgl2 || frame.width !== 390 || frame.height !== 844 || frame.triangles <= 0) issues.push('E_WEBGL_FRAME');
  if (frame && (frame.drawCalls <= 0 || frame.drawCalls > cap)) issues.push('E_DRAW_CAP');
  if (!frame || frame.litCoverage < 0.05 || frame.range < 12) issues.push('E_BLANK_FRAME');
  const [first, second] = samples;
  if (!first || !second || first.roomId === second.roomId || samples.length !== RESOURCE_SWAP_COUNT + 2 ||
      samples.some((sample, i) => sample.serial !== first.serial + i ||
        sample.roomId !== (i % 2 === 0 ? first.roomId : second.roomId))) issues.push('E_SWAP_COVERAGE');
  for (const sample of samples.slice(2)) {
    const original = sample.roomId === first?.roomId ? first : second;
    if (!original || sample.geometries <= 0 || sample.textures <= 0 ||
        sample.geometries !== original.geometries || sample.textures !== original.textures) {
      issues.push('E_RESOURCE_STABILITY');
      break;
    }
  }
  return { frame, cap, swaps: Math.max(0, samples.length - 2), samples, issues, ok: issues.length === 0 };
}
