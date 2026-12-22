// In-browser probes for the Family House proof (D7-D9). They read the real stage and the real
// WebGL scene. Findings are recorded; only harness integrity problems throw.
import * as THREE from 'three';
import type { TownPoint, TownStageSnapshot, TownStageTarget } from '@coqui/contracts';
import { resolveTargetApproach, type ThreeTownStage, type TownSceneDescriptor } from '@coqui/town-stage';
import { checkSpatial, requireValue, type NamedTarget } from './fixture.ts';
import { bounds, named } from './house-audits.ts';
import type { RenderObserver } from './observe.ts';
import { PROOF_BUDGET } from './proof-cases.ts';
import { PBR_ROUTE, pbrFiles, type PbrReading } from './proof-textures.ts';
import { data, firstVisible, projected, visibleMeshes, visualRay } from './quest-audits.ts';

export interface ProbeContext {
  readonly stage: ThreeTownStage;
  readonly render: RenderObserver;
  readonly spec: TownSceneDescriptor;
  readonly snapshot: TownStageSnapshot;
  readonly expectedPlacements: Readonly<Record<string, number>> | null;
  /** The peak of concurrent GLB loads counted by the harness's own loader. */
  readonly loaderPeak?: number;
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

export function actorRoots(scene: THREE.Object3D) {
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
export interface PeakWindow { readonly samples: number; readonly seconds: number; readonly minDraws: number; readonly maxDraws: number; readonly minTriangles: number; readonly maxTriangles: number }

/**
 * `peak` is the window of frames stepped with the camera still: the room's idle animation adds a few draws on
 * some frames, so the gated draws and triangles are the largest frame of that window (never below the frame on screen).
 */
export function budgets(ctx: ProbeContext, peak?: PeakWindow) {
  const { scene } = sceneAndCamera(ctx);
  const stats = ctx.stage.getStats();
  let maxTextureEdge = 0;
  const seen = new Set<THREE.Texture>();
  scene.traverseVisible((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    for (const material of (Array.isArray(node.material) ? node.material : [node.material]) as THREE.Material[]) {
      for (const value of Object.values(material)) {
        if (!(value instanceof THREE.Texture)) continue;
        const texture = value as unknown as THREE.Texture;
        if (seen.has(texture)) continue;
        seen.add(texture);
        const image = texture.image as { width?: number; height?: number } | null;
        maxTextureEdge = Math.max(maxTextureEdge, image?.width ?? 0, image?.height ?? 0);
      }
    }
  });
  const measured = {
    triangles: Math.max(stats.triangles, peak?.maxTriangles ?? 0), draws: Math.max(stats.draws, peak?.maxDraws ?? 0), frameTriangles: stats.triangles, frameDraws: stats.draws, window: peak ?? null, maxTextureEdge, peakGlbs: Math.max(stats.peakConcurrentGlbs, ctx.loaderPeak ?? 0), stagePeakGlbs: stats.peakConcurrentGlbs, loaderPeakGlbs: ctx.loaderPeak ?? 0,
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

export interface TapRequest {
  readonly kind: 'item' | 'doorway' | 'actor';
  readonly id: string;
  /** Targets (`kind:id`) whose pick counts as this target. Default: the target itself. A portrait's parent is the person, so the item or the actor both answer. */
  readonly accept?: readonly string[];
}

type Named = { readonly kind: 'item' | 'doorway' | 'actor'; readonly id: string };

export interface Located {
  readonly request: TapRequest;
  readonly target: Named | null;
  readonly box: THREE.Box3 | null;
  /** The stage's own approach for the target (`resolveTargetApproach`), never an invented point. */
  readonly approach: { readonly point: TownPoint; readonly spotId: string | null } | null;
  readonly error: string | null;
}

/** The pickable geometry of a target: its hit proxies in the scene, else the authored hit box. */
function targetBox(ctx: ProbeContext, target: Named): THREE.Box3 | null {
  const { scene, camera } = sceneAndCamera(ctx);
  const box = new THREE.Box3();
  scene.traverseVisible((node) => {
    const stage = data(node)['stageTarget'] as NamedTarget | undefined;
    if (data(node)['isHitProxy'] === true && data(node)['isGuide'] !== true && stage?.kind === target.kind && stage.id === target.id) {
      box.union(new THREE.Box3().setFromObject(node));
    }
  });
  if (!box.isEmpty()) return box;
  const { spec } = ctx;
  const authored = target.kind === 'doorway' ? spec.doorways.find(({ id }) => id === target.id)?.hitBox
    : target.kind === 'item' ? spec.props.find((entry) => (entry.touchAreaId ?? entry.id) === target.id)?.hitBox : undefined;
  if (authored) return new THREE.Box3(new THREE.Vector3(authored.minX, authored.minY, authored.minZ), new THREE.Vector3(authored.maxX, authored.maxY, authored.maxZ));
  const root = target.kind === 'actor' ? actorRoots(scene).get(target.id) : undefined;
  const meshes = root ? visibleMeshes(root, camera) : [];
  return meshes.length ? bounds(meshes) : null;
}

/** Finds a named target of the room and the place the stage says to stand to use it. */
export function locateTarget(ctx: ProbeContext, request: TapRequest): Located {
  const { spec, snapshot } = ctx;
  const none = (error: string): Located => ({ request, target: null, box: null, approach: null, error });
  let target: Named;
  if (request.kind === 'doorway') {
    if (!spec.doorways.some(({ id }) => id === request.id)) return none(`doorway ${request.id} is not in ${spec.id}`);
    target = { kind: 'doorway', id: request.id };
  } else if (request.kind === 'item') {
    const prop = spec.props.find((entry) => entry.touchAreaId === request.id || entry.id === request.id);
    if (!prop) return none(`no prop with touch area or id ${request.id} in ${spec.id}`);
    if (!prop.interactive) return none(`prop ${prop.id} (${request.id}) is not interactive`);
    target = { kind: 'item', id: prop.touchAreaId ?? prop.id };
  } else {
    if (!snapshot.actors.some(({ id }) => id === request.id)) return none(`actor ${request.id} is not in the snapshot of ${spec.id}`);
    target = { kind: 'actor', id: request.id };
  }
  const approach = resolveTargetApproach(spec, snapshot, target);
  return { request, target, box: targetBox(ctx, target),
    approach: approach ? { point: approach.point, spotId: approach.spotId ?? null } : null, error: null };
}

export interface TapMeasure {
  readonly target: string;
  readonly expected: string;
  readonly onScreen: boolean;
  /** The projected bounds run past the screen edge (a partly cropped door). */
  readonly cropped: boolean;
  readonly bbox: { x0: number; y0: number; x1: number; y1: number } | null;
  readonly centre: { x: number; y: number; pick: string | null; reachesCanvas: boolean; hit: boolean; answeredBy: string | null } | null;
  /** Usable pixels by the target that answered them. */
  readonly answers: Record<string, number>;
  readonly usableArea: number;
  readonly usableBox: { x0: number; y0: number; x1: number; y1: number } | null;
  readonly edges: { left: boolean; right: boolean; top: boolean; bottom: boolean } | null;
  readonly stealers: Record<string, number>;
  /** Pixels inside the grid that pick the bare floor (a walk), which is not a misdirected tap. */
  readonly floor: number;
  /** Pixels that pick the target but sit under HUD, so a finger would hit the HUD. */
  readonly covered: number;
  readonly step: number;
  readonly samples: number;
}

const GRID_MARGIN = 12;
const FINE_LIMIT = 120;
const label = (value: TownStageTarget | null) => (value ? (value.kind === 'point' ? 'point' : `${value.kind}:${value.id}`) : 'none');

/**
 * D7: the usable tap area of one target. A grid over the projected bounds plus a margin, through the
 * stage's own picker and `elementFromPoint`, so HUD over the canvas does not count as usable.
 */
export function measureTap(ctx: ProbeContext, located: Located): TapMeasure {
  const { camera } = sceneAndCamera(ctx);
  const { stage } = ctx;
  const target = located.target;
  const accepted = new Set(located.request.accept ?? (target ? [label(target)] : []));
  const expected = [...accepted].join(' | ');
  const empty: TapMeasure = { target: target ? label(target) : `${located.request.kind}:${located.request.id}`, expected,
    onScreen: false, cropped: false, bbox: null, centre: null, answers: {}, usableArea: 0, usableBox: null, edges: null, stealers: {}, floor: 0, covered: 0, step: 1, samples: 0 };
  if (!target || !located.box || located.box.isEmpty()) return empty;
  const world = located.box;
  let x0 = Infinity; let y0 = Infinity; let x1 = -Infinity; let y1 = -Infinity;
  for (let i = 0; i < 8; i += 1) {
    const corner = new THREE.Vector3(i & 1 ? world.max.x : world.min.x, i & 2 ? world.max.y : world.min.y, i & 4 ? world.max.z : world.min.z);
    if (Math.abs(corner.clone().project(camera).z) >= 1) continue;
    const point = projected(corner, camera);
    x0 = Math.min(x0, point.x); x1 = Math.max(x1, point.x); y0 = Math.min(y0, point.y); y1 = Math.max(y1, point.y);
  }
  if (!Number.isFinite(x0)) return empty;
  const bbox = { x0, y0, x1, y1 };
  // The part of the bounds on screen: a partly cropped door is measured where it can be tapped.
  const visible = { x0: Math.max(0, x0), y0: Math.max(0, y0), x1: Math.min(innerWidth - 1, x1), y1: Math.min(innerHeight - 1, y1) };
  if (visible.x1 <= visible.x0 || visible.y1 <= visible.y0) return { ...empty, bbox };
  const canvas = document.querySelector('.town-room-screen canvas');
  const matches = (pick: TownStageTarget | null) => pick !== null && accepted.has(label(pick));
  const reaches = (x: number, y: number) => document.elementFromPoint(x, y) === canvas;
  const edge = (x: number, y: number) => matches(stage.pickTargetAtScreenPos(x, y)) && reaches(x, y);
  const step = visible.x1 - visible.x0 > FINE_LIMIT || visible.y1 - visible.y0 > FINE_LIMIT ? 2 : 1;
  const centreProjection = stage.projectTargetToScreen(target);
  const cx = centreProjection?.visible ? centreProjection.x : (visible.x0 + visible.x1) / 2;
  const cy = centreProjection?.visible ? centreProjection.y : (visible.y0 + visible.y1) / 2;
  const centrePick = stage.pickTargetAtScreenPos(cx, cy);
  const stealers: Record<string, number> = {};
  let area = 0; let covered = 0; let samples = 0; let floor = 0;
  const answers: Record<string, number> = {};
  let u0 = Infinity; let v0 = Infinity; let u1 = -Infinity; let v1 = -Infinity;
  const gx0 = Math.max(0, Math.floor(visible.x0 - GRID_MARGIN));
  const gx1 = Math.min(innerWidth - 1, Math.ceil(visible.x1 + GRID_MARGIN));
  const gy0 = Math.max(0, Math.floor(visible.y0 - GRID_MARGIN));
  const gy1 = Math.min(innerHeight - 1, Math.ceil(visible.y1 + GRID_MARGIN));
  for (let y = gy0; y <= gy1; y += step) {
    for (let x = gx0; x <= gx1; x += step) {
      samples += 1;
      const pick = stage.pickTargetAtScreenPos(x, y);
      if (pick === null) continue;
      if (matches(pick)) {
        if (reaches(x, y)) {
          area += step * step;
          answers[label(pick)] = (answers[label(pick)] ?? 0) + step * step;
          u0 = Math.min(u0, x); v0 = Math.min(v0, y); u1 = Math.max(u1, x); v1 = Math.max(v1, y);
        } else covered += step * step;
      } else if (pick.kind === 'point') floor += step * step;
      else stealers[label(pick)] = (stealers[label(pick)] ?? 0) + step * step;
    }
  }
  const midX = (visible.x0 + visible.x1) / 2;
  const midY = (visible.y0 + visible.y1) / 2;
  return {
    target: label(target), expected, onScreen: true, bbox,
    cropped: x0 < 0 || y0 < 0 || x1 > innerWidth - 1 || y1 > innerHeight - 1,
    centre: { x: cx, y: cy, pick: centrePick ? label(centrePick) : null, reachesCanvas: reaches(cx, cy),
      hit: matches(centrePick) && reaches(cx, cy), answeredBy: matches(centrePick) ? label(centrePick) : null },
    answers,
    usableArea: area, usableBox: area ? { x0: u0, y0: v0, x1: u1, y1: v1 } : null,
    edges: { left: edge(visible.x0 + 2, midY), right: edge(visible.x1 - 2, midY), top: edge(midX, visible.y0 + 2), bottom: edge(midX, visible.y1 - 2) },
    stealers, floor, covered, step, samples,
  };
}

export interface Visibility {
  readonly actor: string;
  /** Share of the body's sampled points whose first visible surface is the body itself. */
  readonly fraction: number;
  readonly samples: number;
  /** What hides the rest, by sampled points. */
  readonly hiders: Record<string, number>;
}

/**
 * D9 for people: a grid of rays over each actor's own visible meshes. A point counts as hidden when a
 * different surface is hit first (a wall, a prop, another person).
 */
export function visibility(ctx: ProbeContext, actors: readonly string[]): Visibility[] {
  const { scene, camera } = sceneAndCamera(ctx);
  const meshes = visibleMeshes(scene, camera);
  const roots = actorRoots(scene);
  const label = (object: THREE.Object3D) => {
    const target = data(object)['stageTarget'] as NamedTarget | undefined;
    for (let node: THREE.Object3D | null = object; node; node = node.parent) {
      const found = data(node)['stageTarget'] as NamedTarget | undefined;
      if (found && data(node)['isHitProxy'] !== true) return `${found.kind}:${found.id}`;
      if (node.name.startsWith('prop_') || node.name.startsWith('doorway_') || /wall|facade|column|roof/i.test(node.name)) return node.name;
    }
    return target ? `${target.kind}:${target.id}` : chain(object);
  };
  return actors.flatMap((actor) => {
    const root = roots.get(actor);
    if (!root) return [];
    const own = visibleMeshes(root, camera);
    const box = bounds(own);
    if (box.isEmpty()) return [];
    let x0 = Infinity; let y0 = Infinity; let x1 = -Infinity; let y1 = -Infinity;
    for (let i = 0; i < 8; i += 1) {
      const point = projected(new THREE.Vector3(i & 1 ? box.max.x : box.min.x, i & 2 ? box.max.y : box.min.y, i & 4 ? box.max.z : box.min.z), camera);
      x0 = Math.min(x0, point.x); x1 = Math.max(x1, point.x); y0 = Math.min(y0, point.y); y1 = Math.max(y1, point.y);
    }
    const hiders: Record<string, number> = {};
    let body = 0; let seen = 0;
    const cols = 14; const rows = 20;
    for (let r = 0; r < rows; r += 1) {
      for (let c = 0; c < cols; c += 1) {
        const x = x0 + (x1 - x0) * (c + 0.5) / cols;
        const y = y0 + (y1 - y0) * (r + 0.5) / rows;
        if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) continue;
        const ray = visualRay(camera, x, y);
        if (!firstVisible(ray, own)) continue;
        body += 1;
        const first = firstVisible(visualRay(camera, x, y), meshes);
        let mine = false;
        for (let node: THREE.Object3D | null = first?.object ?? null; node; node = node.parent) if (node === root) mine = true;
        if (mine) seen += 1;
        else if (first) { const name = label(first.object); hiders[name] = (hiders[name] ?? 0) + 1; }
      }
    }
    return [{ actor, fraction: body ? Math.round(seen / body * 1000) / 1000 : 0, samples: body, hiders }];
  });
}

/** The screen box (CSS px) of an actor's visible meshes, or null when it has none on screen. */
export function actorBox(ctx: ProbeContext, actor: string): { x0: number; y0: number; x1: number; y1: number } | null {
  const { scene, camera } = sceneAndCamera(ctx);
  const root = actorRoots(scene).get(actor);
  if (!root) return null;
  const box = bounds(visibleMeshes(root, camera));
  if (box.isEmpty()) return null;
  let x0 = Infinity; let y0 = Infinity; let x1 = -Infinity; let y1 = -Infinity;
  for (let i = 0; i < 8; i += 1) {
    const point = projected(new THREE.Vector3(i & 1 ? box.max.x : box.min.x, i & 2 ? box.max.y : box.min.y, i & 4 ? box.max.z : box.min.z), camera);
    x0 = Math.min(x0, point.x); x1 = Math.max(x1, point.x); y0 = Math.min(y0, point.y); y1 = Math.max(y1, point.y);
  }
  return { x0, y0, x1, y1 };
}

export interface Grounding {
  readonly actor: string;
  /** World height of the actor root, which is where the stage stands the actor on the floor. */
  readonly rootY: number;
  /** World height of the contact shadow disc. */
  readonly shadowY: number | null;
  /** Lowest vertex of the posed skinned meshes, in metres. */
  readonly lowest: number;
  /** Lowest posed vertex above the root, in metres (positive = the body is off the floor). */
  readonly gap: number;
  /** Floor under the actor by a ray from just above the root (null when nothing is hit). */
  readonly floorY: number | null;
  /** Horizontal distance from the shadow disc centre to the body's lowest points. */
  readonly shadowOffset: number;
  /** The hips' world height above the root (a hip track that lifts the body shows here). */
  readonly hipsAbove: number | null;
}

/** The parts of a skinned mesh the grounding probe reads. */
interface PosedMesh { readonly geometry: THREE.BufferGeometry; readonly skeleton: { update(): void }; readonly matrixWorld: THREE.Matrix4; getVertexPosition(index: number, target: THREE.Vector3): THREE.Vector3 }

function skinned(root: THREE.Object3D): PosedMesh[] {
  const found: PosedMesh[] = [];
  root.traverse((node) => { if (node.type === 'SkinnedMesh' && node.visible) found.push(node as unknown as PosedMesh); });
  return found;
}

/** Posed vertex positions (world) of a skinned mesh, every `stride` vertices. */
function posedPoints(mesh: PosedMesh, stride = 1): THREE.Vector3[] {
  mesh.skeleton.update();
  const count = mesh.geometry.getAttribute('position').count;
  const out: THREE.Vector3[] = [];
  for (let i = 0; i < count; i += stride) {
    const point = new THREE.Vector3();
    mesh.getVertexPosition(i, point);
    out.push(point.applyMatrix4(mesh.matrixWorld));
  }
  return out;
}

function boneNamed(root: THREE.Object3D, pattern: RegExp): THREE.Object3D | null {
  let found: THREE.Object3D | null = null;
  root.traverse((node) => { if (found === null && node instanceof THREE.Bone && pattern.test(node.name)) found = node; });
  return found;
}

/** The procedural fallback body is plain meshes (no skeleton): their vertices in world space, without the shadow disc and hit proxies. */
function plainPoints(root: THREE.Object3D, disc: THREE.Object3D | null): THREE.Vector3[] {
  const out: THREE.Vector3[] = [];
  root.traverse((node) => {
    if (!(node instanceof THREE.Mesh) || node === disc || data(node)['isHitProxy'] === true || !node.visible) return;
    const mesh = node as unknown as THREE.Mesh;
    const position = mesh.geometry.getAttribute('position');
    for (let i = 0; i < position.count; i += 1) out.push(new THREE.Vector3().fromBufferAttribute(position, i).applyMatrix4(mesh.matrixWorld));
  });
  return out;
}

/** The procedural body's torso group (its hips): the root's own group that holds the body mesh, and its head pivot. */
function proceduralTorso(root: THREE.Object3D): THREE.Object3D | null {
  return root.children.find((child) => child.type === 'Group' && child.children.some((inner) => inner instanceof THREE.Mesh)) ?? null;
}
function proceduralHead(root: THREE.Object3D): THREE.Object3D | null {
  return proceduralTorso(root)?.children.find((child) => child.type === 'Group') ?? null;
}

/** E_ACTOR_FLOATING: where the posed body's lowest point is against the floor the stage stands the actor on. */
export function grounding(ctx: ProbeContext, actors: readonly string[]): Grounding[] {
  const { scene } = sceneAndCamera(ctx);
  const roots = actorRoots(scene);
  return actors.flatMap((actor) => {
    const root = roots.get(actor);
    if (!root) return [];
    root.updateMatrixWorld(true);
    const rootY = root.getWorldPosition(new THREE.Vector3()).y;
    let disc: THREE.Object3D | null = null;
    for (const child of root.children) if (child instanceof THREE.Mesh && (child.geometry as THREE.BufferGeometry).type === 'CircleGeometry') disc = child;
    const meshes = skinned(root);
    let points = meshes.flatMap((mesh) => posedPoints(mesh));
    if (!points.length) points = plainPoints(root, disc);
    if (!points.length) return [];
    let lowest = Infinity;
    for (const point of points) lowest = Math.min(lowest, point.y);
    const low = points.filter((point) => point.y < lowest + 0.03);
    const centre = low.reduce((sum, point) => sum.add(point), new THREE.Vector3()).multiplyScalar(1 / low.length);
    const discAt = disc ? disc.getWorldPosition(new THREE.Vector3()) : null;
    const origin = root.getWorldPosition(new THREE.Vector3());
    const ray = new THREE.Raycaster(new THREE.Vector3(origin.x, rootY + 0.3, origin.z), new THREE.Vector3(0, -1, 0), 0, 2);
    const floorTargets: THREE.Object3D[] = [];
    scene.traverseVisible((node) => {
      if (!(node instanceof THREE.Mesh) || data(node)['isHitProxy'] === true) return;
      for (let up: THREE.Object3D | null = node; up; up = up.parent) if (up === root) return;
      if (/^char|actor|npc/i.test(node.name)) return;
      floorTargets.push(node);
    });
    const hit = ray.intersectObjects(floorTargets, false)[0];
    const hips = boneNamed(root, /hips|pelvis/i) ?? proceduralTorso(root);
    const round = (value: number) => Math.round(value * 1000) / 1000;
    return [{
      actor, rootY: round(rootY), shadowY: discAt ? round(discAt.y) : null, lowest: round(lowest), gap: round(lowest - rootY),
      floorY: hit ? round(hit.point.y) : null,
      shadowOffset: discAt ? round(Math.hypot(centre.x - discAt.x, centre.z - discAt.z)) : 0,
      hipsAbove: hips ? round(hips.getWorldPosition(new THREE.Vector3()).y - rootY) : null,
    }];
  });
}

export interface PoseCheck {
  readonly actor: string;
  readonly furniture: string;
  readonly head: { x: number; y: number; z: number } | null;
  readonly hips: { x: number; y: number; z: number } | null;
  readonly footprint: { minX: number; maxX: number; minZ: number; maxZ: number; topY: number };
  /** The visible model's own world box (the authored footprint above is the prop's declared bounds); null when the node is not found. */
  readonly modelBox: { minX: number; maxX: number; minZ: number; maxZ: number; topY: number } | null;
  /** Metres outside the footprint (0 = inside), horizontally. */
  readonly headOutside: number | null;
  readonly hipsOutside: number | null;
  /** Degrees: the body's hips-to-head direction on the floor plane, and the furniture's long axis. */
  readonly bodyDegrees: number | null;
  readonly axisDegrees: number;
  readonly bodyUpright: number | null;
  /** Degrees between the lying body and the furniture's long axis, folded to 0-90 (0 = along it). */
  readonly axisMisalignment: number | null;
  /** Metres the hips sit above the furniture's top (positive = above it). */
  readonly hipsAboveTop: number | null;
}

/** E_SUSTAINED_POSE_OFF: the head and hips of a seated or lying actor against the furniture's footprint. */
export function poseCheck(ctx: ProbeContext, actor: string, propId: string): PoseCheck | null {
  const { scene } = sceneAndCamera(ctx);
  const root = actorRoots(scene).get(actor);
  const prop = ctx.spec.props.find((entry) => entry.id === propId || entry.touchAreaId === propId);
  if (!root || !prop) return null;
  root.updateMatrixWorld(true);
  const head = boneNamed(root, /head$|^head/i) ?? boneNamed(root, /head/i) ?? proceduralHead(root);
  const hips = boneNamed(root, /hips|pelvis/i) ?? proceduralTorso(root);
  const declared = prop.bounds3d;
  const holder: { node: THREE.Object3D | null } = { node: null };
  scene.traverse((node) => { if (holder.node === null && (node.name === `prop_${prop.id}` || node.name === prop.id)) holder.node = node; });
  const modelBounds = holder.node ? new THREE.Box3().setFromObject(holder.node) : null;
  const modelBox = modelBounds && !modelBounds.isEmpty() ? { minX: modelBounds.min.x, maxX: modelBounds.max.x, minZ: modelBounds.min.z, maxZ: modelBounds.max.z, topY: modelBounds.max.y } : null;
  // The furniture is what is drawn: its own box when found, else the declared bounds.
  const box = modelBox ? { minX: modelBox.minX, maxX: modelBox.maxX, minZ: modelBox.minZ, maxZ: modelBox.maxZ, maxY: modelBox.topY } : declared;
  const at = (node: THREE.Object3D | null) => node ? node.getWorldPosition(new THREE.Vector3()) : null;
  const outside = (point: THREE.Vector3 | null) => point ? Math.max(0, box.minX - point.x, point.x - box.maxX, box.minZ - point.z, point.z - box.maxZ) : null;
  const h = at(head); const p = at(hips);
  const round = (value: number | null) => value === null ? null : Math.round(value * 1000) / 1000;
  const vec = (point: THREE.Vector3 | null) => point ? { x: round(point.x) ?? 0, y: round(point.y) ?? 0, z: round(point.z) ?? 0 } : null;
  const dir = h && p ? new THREE.Vector3().subVectors(h, p) : null;
  return {
    actor, furniture: propId, head: vec(h), hips: vec(p),
    footprint: { minX: declared.minX, maxX: declared.maxX, minZ: declared.minZ, maxZ: declared.maxZ, topY: declared.maxY },
    modelBox: modelBox ? { minX: round(modelBox.minX) ?? 0, maxX: round(modelBox.maxX) ?? 0, minZ: round(modelBox.minZ) ?? 0, maxZ: round(modelBox.maxZ) ?? 0, topY: round(modelBox.topY) ?? 0 } : null,
    headOutside: round(outside(h)), hipsOutside: round(outside(p)),
    bodyDegrees: dir ? Math.round(Math.atan2(dir.z, dir.x) * 180 / Math.PI) : null,
    axisDegrees: box.maxX - box.minX >= box.maxZ - box.minZ ? 0 : 90,
    bodyUpright: dir ? Math.round(Math.atan2(Math.hypot(dir.x, dir.z), dir.y) * 180 / Math.PI) : null,
    axisMisalignment: dir ? (() => {
      const axis = box.maxX - box.minX >= box.maxZ - box.minZ ? 0 : 90;
      const diff = Math.abs(((Math.atan2(dir.z, dir.x) * 180 / Math.PI) - axis) % 180);
      return Math.round(diff > 90 ? 180 - diff : diff);
    })() : null,
    hipsAboveTop: p ? round(p.y - box.maxY) : null,
  };
}

/**
 * The shipped architectural maps (E): what the stage asked the loopback host for (recorded by the host as it happened), a
 * fetch and decode of every needed file, and the visible meshes of this settled view whose materials really hold one of them.
 */
export async function pbrReading(ctx: ProbeContext, requested: readonly { file: string; status: number }[]): Promise<PbrReading> {
  const { scene } = sceneAndCamera(ctx);
  const decoded = await Promise.all(pbrFiles().map(async (file) => {
    try {
      const response = await fetch(`${PBR_ROUTE}/${file}?probe=decode`, { cache: 'no-store' });
      if (!response.ok) return { file, ok: false, width: 0, height: 0 };
      const bitmap = await createImageBitmap(await response.blob());
      const result = { file, ok: true, width: bitmap.width, height: bitmap.height };
      bitmap.close();
      return result;
    } catch {
      return { file, ok: false, width: 0, height: 0 };
    }
  }));
  let visibleMeshes = 0;
  let maxEdge = 0;
  scene.traverseVisible((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    let uses = false;
    for (const material of (Array.isArray(node.material) ? node.material : [node.material]) as THREE.Material[]) {
      for (const value of Object.values(material)) {
        if (!(value instanceof THREE.Texture)) continue;
        const image = (value as THREE.Texture).image as { src?: string; currentSrc?: string; complete?: boolean; naturalWidth?: number; width?: number; height?: number } | null;
        const source = image?.currentSrc || image?.src || '';
        if (!source.includes(`${PBR_ROUTE}/`) || image?.complete !== true || (image.naturalWidth ?? 0) <= 0) continue;
        uses = true;
        maxEdge = Math.max(maxEdge, image.width ?? 0, image.height ?? 0);
      }
    }
    if (uses) visibleMeshes += 1;
  });
  return { requested, decoded, visibleMeshes, maxEdge };
}
