// In-browser probes for the Family House proof (D7-D9). They read the real stage and the real
// WebGL scene. Findings are recorded; only harness integrity problems throw.
import * as THREE from 'three';
import type { TownStageSnapshot, TownStageTarget } from '@coqui/contracts';
import type { ThreeTownStage, TownSceneDescriptor } from '@coqui/town-stage';
import { checkSpatial, requireValue, type NamedTarget } from './fixture.ts';
import { bounds, named } from './house-audits.ts';
import type { RenderObserver } from './observe.ts';
import { PROOF_BUDGET } from './proof-cases.ts';
import { data, firstVisible, projected, visibleMeshes, visualRay } from './quest-audits.ts';

export interface ProbeContext {
  readonly stage: ThreeTownStage;
  readonly render: RenderObserver;
  readonly spec: TownSceneDescriptor;
  readonly snapshot: TownStageSnapshot;
  readonly expectedPlacements: Readonly<Record<string, number>> | null;
}

export interface Finding { readonly code: string; readonly message: string }

function sceneAndCamera(ctx: ProbeContext) {
  return {
    scene: requireValue(ctx.render.scene, 'WebGL scene'),
    camera: requireValue(ctx.render.camera, 'rendered camera'),
  };
}

function chain(object: THREE.Object3D | null): string {
  const names: string[] = [];
  for (let node = object; node && names.length < 4; node = node.parent) if (node.name) names.push(node.name);
  return names.join(' < ') || 'unnamed';
}

function actorRoots(scene: THREE.Object3D) {
  const roots = new Map<string, THREE.Object3D>();
  scene.traverseVisible((node) => {
    const target = data(node)['stageTarget'] as NamedTarget | undefined;
    if (data(node)['isHitProxy'] === true && data(node)['isGuide'] !== true && target?.kind === 'actor' && node.parent) {
      roots.set(target.id, node.parent);
    }
  });
  return roots;
}

/** D8: triangles, draws, texture edge, loads and pixel ratio, measured on the frame on screen. */
export function budgets(ctx: ProbeContext) {
  const { scene } = sceneAndCamera(ctx);
  const stats = ctx.stage.getStats();
  let maxTextureEdge = 0;
  const seen = new Set<THREE.Texture>();
  scene.traverseVisible((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    for (const material of (Array.isArray(node.material) ? node.material : [node.material]) as THREE.Material[]) {
      for (const value of Object.values(material)) {
        if (!(value instanceof THREE.Texture) || seen.has(value)) continue;
        seen.add(value);
        const image = value.image as { width?: number; height?: number } | null;
        maxTextureEdge = Math.max(maxTextureEdge, image?.width ?? 0, image?.height ?? 0);
      }
    }
  });
  const measured = {
    triangles: stats.triangles, draws: stats.draws, maxTextureEdge, peakGlbs: stats.peakConcurrentGlbs,
    pixelRatio: stats.pixelRatio, devicePixelRatio: window.devicePixelRatio, geometries: stats.geometries,
    textures: stats.textures, fps: stats.fps,
  };
  const violations: string[] = [];
  if (measured.triangles > PROOF_BUDGET.maxVisibleTriangles) violations.push(`triangles ${String(measured.triangles)} > ${String(PROOF_BUDGET.maxVisibleTriangles)}`);
  if (measured.draws > PROOF_BUDGET.maxDrawCalls) violations.push(`draw calls ${String(measured.draws)} > ${String(PROOF_BUDGET.maxDrawCalls)}`);
  if (maxTextureEdge > PROOF_BUDGET.maxTextureEdge) violations.push(`texture edge ${String(maxTextureEdge)} > ${String(PROOF_BUDGET.maxTextureEdge)}`);
  if (measured.peakGlbs > PROOF_BUDGET.maxConcurrentGlbs) violations.push(`peak GLB loads ${String(measured.peakGlbs)} > ${String(PROOF_BUDGET.maxConcurrentGlbs)}`);
  if (measured.pixelRatio > PROOF_BUDGET.maxPixelRatio) violations.push(`pixel ratio ${String(measured.pixelRatio)} > ${String(PROOF_BUDGET.maxPixelRatio)} (device ${String(window.devicePixelRatio)})`);
  return { measured, violations };
}

/** D9: duplicated placements, duplicate models against the profile, and duplicate hair on actors. */
export function duplicates(ctx: ProbeContext): {
  findings: Finding[]; hair: Record<string, string[]>; rendered: Record<string, number>;
  actors: Record<string, { meshes: number; triangles: number }>;
} {
  const { scene } = sceneAndCamera(ctx);
  const findings: Finding[] = [];
  const groups = new Map<string, number>();
  scene.traverseVisible((node) => {
    if (node.name.startsWith('prop_')) groups.set(node.name, (groups.get(node.name) ?? 0) + 1);
  });
  for (const [name, count] of groups) {
    if (count > 1) findings.push({ code: 'E_DUPLICATE_PLACEMENT', message: `${name} rendered ${String(count)} times` });
  }
  const rendered: Record<string, number> = {};
  for (const prop of ctx.spec.props) {
    if (!prop.modelId || !groups.has(`prop_${prop.id}`)) continue;
    rendered[prop.modelId] = (rendered[prop.modelId] ?? 0) + 1;
  }
  if (ctx.expectedPlacements) {
    for (const [model, count] of Object.entries(rendered)) {
      const expected = ctx.expectedPlacements[model];
      if (expected !== undefined && count > expected) {
        findings.push({ code: 'E_DUPLICATE_MODEL', message: `${model} rendered ${String(count)} times, profile places ${String(expected)}` });
      }
    }
  }
  const hair: Record<string, string[]> = {};
  const actors: Record<string, { meshes: number; triangles: number }> = {};
  for (const [id, root] of actorRoots(scene)) {
    const names: string[] = [];
    let meshes = 0;
    let triangles = 0;
    root.traverseVisible((node) => {
      if (node instanceof THREE.Mesh && data(node)['isHitProxy'] !== true) {
        meshes += 1;
        const geometry = node.geometry as THREE.BufferGeometry;
        triangles += (geometry.index ? geometry.index.count : geometry.getAttribute('position').count) / 3;
      }
      if (node.name.startsWith('hair_') && node instanceof THREE.Group) names.push(node.name);
      else if (node instanceof THREE.Mesh && /hair/i.test(node.name) && !node.name.startsWith('hair_')) names.push(`mesh:${node.name}`);
    });
    hair[id] = names;
    actors[id] = { meshes, triangles };
    if (names.length > 1) {
      findings.push({ code: 'E_DUPLICATE_HAIR', message: `${id} shows ${String(names.length)} hair pieces: ${names.join(', ')}` });
    }
  }
  return { findings, hair, rendered, actors };
}

/** D9: walls and columns between the camera and the player / the active guide target. */
export function occlusion(ctx: ProbeContext): { findings: Finding[]; checked: string[] } {
  const { scene, camera } = sceneAndCamera(ctx);
  const meshes = visibleMeshes(scene, camera);
  const findings: Finding[] = [];
  const checked: string[] = [];
  const roots = actorRoots(scene);
  function cast(label: string, x: number, y: number, owner: (object: THREE.Object3D) => boolean) {
    checked.push(label);
    const hit = firstVisible(visualRay(camera, x, y), meshes);
    if (!hit || owner(hit.object)) return;
    const path = chain(hit.object);
    if (/wall|column|facade|roof|ceiling|door|shutter/i.test(path)) {
      findings.push({ code: 'E_CAMERA_OCCLUDED', message: `${label} at ${String(Math.round(x))},${String(Math.round(y))} is behind ${path}` });
    }
  }
  const player = roots.get('player');
  if (player) {
    const box = bounds(visibleMeshes(player, camera));
    if (!box.isEmpty()) {
      const point = projected(box.getCenter(new THREE.Vector3()), camera);
      if (point.visible) cast('player', point.x, point.y, (object) => { let n: THREE.Object3D | null = object; while (n) { if (n === player) return true; n = n.parent; } return false; });
      else findings.push({ code: 'E_PLAYER_OFFSCREEN', message: 'player centre is outside the camera frame' });
    }
  }
  const guided = activeTarget(ctx.snapshot);
  if (guided) {
    const point = ctx.stage.projectTargetToScreen(guided);
    if (point?.visible) {
      const pick = ctx.stage.pickTargetAtScreenPos(point.x, point.y);
      if (pick && pick.kind === guided.kind && pick.id === guided.id) checked.push(`target ${guided.id} reachable`);
      else findings.push({ code: 'E_TARGET_NOT_PICKED', message: `${guided.kind}:${guided.id} centre picks ${JSON.stringify(pick)}` });
      cast(`target ${guided.id}`, point.x, point.y, (object) => {
        const t = data(object)['stageTarget'] as NamedTarget | undefined;
        const parentTarget = object.parent ? data(object.parent)['stageTarget'] as NamedTarget | undefined : undefined;
        return t?.id === guided.id || parentTarget?.id === guided.id || chain(object).includes(guided.id);
      });
    } else if (point) {
      findings.push({ code: 'E_TARGET_OFFSCREEN', message: `${guided.kind}:${guided.id} is outside the camera frame` });
    }
  }
  return { findings, checked };
}

/** The target the production guide is pointing at (door aperture, highlighted item or guide actor). */
export function activeTarget(snapshot: TownStageSnapshot): NamedTarget | null {
  const door = snapshot.apertures?.find((aperture) => aperture.highlighted);
  if (door) return { kind: 'doorway', id: door.id };
  const item = snapshot.items.find((entry) => entry.state === 'highlighted');
  if (!item) return null;
  const actor = /^guide:actor:(.+)$/.exec(item.id)?.[1];
  return actor ? { kind: 'actor', id: actor } : { kind: 'item', id: item.id };
}

/** D9: production layout audit, the validator's spatial checks and actor/prop bounds against walls. */
export function layout(ctx: ProbeContext): { errors: string[]; findings: Finding[] } {
  const { scene, camera } = sceneAndCamera(ctx);
  const errors: string[] = [];
  const audit = ctx.stage.auditActiveSceneLayout();
  if (!audit.ok) errors.push(...audit.issues.map((issue) => `stage layout audit: ${issue}`));
  for (const issue of checkSpatial(ctx.spec)) errors.push(`${issue.code} ${issue.targetId ?? '*'}: ${issue.message}`);
  const findings: Finding[] = [];
  const solids = ctx.spec.obstacles.filter(({ id }) => /^(porch_column_|wall_)/.test(id)).map((obstacle) => ({
    id: obstacle.id, box: new THREE.Box3(new THREE.Vector3(obstacle.minX, 0, obstacle.minZ),
      new THREE.Vector3(obstacle.maxX, ctx.spec.shell.wallHeight, obstacle.maxZ)),
  }));
  function clearance(id: string, box: THREE.Box3) {
    if (box.isEmpty()) return;
    for (const solid of solids) {
      const overlap = box.clone().intersect(solid.box).getSize(new THREE.Vector3());
      if (Math.min(overlap.x, overlap.y, overlap.z) > 0.001) {
        findings.push({ code: 'E_CLIPS_WALL', message: `${id} clips ${solid.id} by ${[overlap.x, overlap.y, overlap.z].map((v) => v.toFixed(3)).join('x')}` });
      }
    }
    if (ctx.spec.shell.kind !== 'outdoor') {
      const { halfW, halfD } = ctx.spec.shell;
      if (box.min.x < -halfW || box.max.x > halfW || box.min.z < -halfD || box.max.z > halfD) {
        findings.push({ code: 'E_OUTSIDE_SHELL', message: `${id} leaves the room shell` });
      }
    }
  }
  for (const [id, root] of actorRoots(scene)) clearance(id, bounds(visibleMeshes(root, camera)));
  for (const prop of ctx.spec.props) {
    if (!prop.modelId) continue;
    for (const group of named(scene, `prop_${prop.id}`)) clearance(prop.id, bounds(visibleMeshes(group, camera)));
  }
  return { errors, findings };
}

/** D9: canvas luminance, read in the same task as a render so the drawing buffer is still valid. */
export function readLighting(renderer: THREE.WebGLRenderer) {
  const gl = renderer.getContext();
  const { drawingBufferWidth: width, drawingBufferHeight: height } = gl;
  const pixels = new Uint8Array(width * height * 4);
  gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
  const histogram = new Uint32Array(256);
  let total = 0;
  let count = 0;
  for (let i = 0; i < pixels.length; i += 16) {
    const luma = Math.round(0.2126 * (pixels[i] ?? 0) + 0.7152 * (pixels[i + 1] ?? 0) + 0.0722 * (pixels[i + 2] ?? 0));
    histogram[luma] = (histogram[luma] ?? 0) + 1;
    total += luma;
    count += 1;
  }
  const percentile = (fraction: number) => {
    let sum = 0;
    for (let value = 0; value < 256; value += 1) {
      sum += histogram[value] ?? 0;
      if (sum >= count * fraction) return value;
    }
    return 255;
  };
  const black = (histogram.slice(0, 12).reduce((a, b) => a + b, 0)) / count;
  const white = (histogram.slice(249).reduce((a, b) => a + b, 0)) / count;
  const result = { mean: total / count, p5: percentile(0.05), p50: percentile(0.5), p95: percentile(0.95), black, white, width, height };
  const findings: Finding[] = [];
  if (result.mean < 20 || black > 0.6) findings.push({ code: 'E_LIGHTING_DARK', message: `mean luma ${result.mean.toFixed(1)}, ${(black * 100).toFixed(0)}% crushed` });
  if (result.mean > 235 || white > 0.4) findings.push({ code: 'E_LIGHTING_BLOWN', message: `mean luma ${result.mean.toFixed(1)}, ${(white * 100).toFixed(0)}% blown` });
  return { ...result, findings };
}

/** D7: tap-area measurement. Phase B (story S5) fills this in; Phase A only reports that it did not run. */
export function tapAreas(_stage: ThreeTownStage, _targets: readonly TownStageTarget[]) {
  // TODO(phase B, S5): sample the picked-bounds grid through stage.pickTargetAtScreenPos and
  // document.elementFromPoint; report centre hit, usable area, edge hits and misdirected targets.
  return { status: 'not run: phase B', targets: 0 };
}
