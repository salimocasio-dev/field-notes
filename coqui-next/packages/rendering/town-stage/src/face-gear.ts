import * as THREE from 'three';
import { getUserData, isMesh } from './types.ts';
import { gearKindOf, type StageGearKind } from './character-models.ts';
import type { ColoredGeometryPart } from './sculpt-primitives.ts';

/**
 * Face fitting ported from the character workshop (`src/fit.js` measure and
 * `src/face-gear.js` placement), so the stage and the workshop agree on where
 * glasses and a mustache sit. All coordinates are bind-pose world metres.
 *
 * [eye height, smile centre, pupil offset, temple half span, mouth depth, bridge clearance]
 * Heights are in crown heights above the Head bone; the rest are fractions of
 * skull width or depth, measured on each shipped body's neutral face.
 */
export type FaceLandmarks = readonly [number, number, number, number, number, number];

export const FACE_LANDMARKS: Readonly<Record<string, FaceLandmarks>> = {
  body_apron: [0.468, 0.19, 0.19, 0.577, 0.436, 0.008],
  body_cardigan: [0.446, 0.154, 0.194, 0.565, 0.42, 0],
  body_casual_skirt: [0.471, 0.226, 0.188, 0.565, 0.43, 0.003],
  body_casual_tee: [0.414, 0.127, 0.181, 0.566, 0.413, -0.002],
  body_child: [0.371, 0.131, 0.207, 0.535, 0.469, 0.028],
  body_coat_medical: [0.454, 0.164, 0.209, 0.576, 0.442, 0.014],
  body_formal_dress: [0.445, 0.151, 0.185, 0.558, 0.42, 0.029],
  body_formal_suit: [0.451, 0.166, 0.193, 0.557, 0.447, 0.017],
  body_hoodie: [0.472, 0.183, 0.196, 0.564, 0.44, -0.001],
  body_kid_dress: [0.377, 0.107, 0.228, 0.533, 0.468, 0.023],
  body_kid_hoodie: [0.37, 0.113, 0.22, 0.532, 0.449, -0.005],
  body_kid_overalls: [0.373, 0.114, 0.214, 0.535, 0.495, 0.015],
  body_toddler: [0.322, 0.09, 0.219, 0.523, 0.479, 0.019],
  body_work_shirt: [0.448, 0.168, 0.19, 0.564, 0.412, 0.022],
};

const DRESSED_FACE_BODIES: Readonly<Record<string, string>> = {
  house_abuela: 'body_cardigan',
  house_abuelo: 'body_cardigan',
  house_mami: 'body_casual_skirt',
  house_papi: 'body_work_shirt',
  house_sofia: 'body_child',
};

/** Landmark table key for a body model id. Unknown bodies never throw. */
export function faceBodyKey(bodyId: string | null | undefined): string {
  const id = (bodyId ?? '').replace(/_walking$/, '');
  const dressed = DRESSED_FACE_BODIES[id];
  if (dressed) return dressed;
  if (Object.hasOwn(FACE_LANDMARKS, id)) return id;
  return /child|kid|toddler/.test(id) ? 'body_child' : 'body_work_shirt';
}

export function faceLandmarks(bodyId: string | null | undefined): FaceLandmarks {
  return FACE_LANDMARKS[faceBodyKey(bodyId)] ?? FACE_LANDMARKS['body_work_shirt'] as FaceLandmarks;
}

export interface HeadMetrics {
  readonly origin: THREE.Vector3;
  readonly height: number;
  readonly width: number;
  readonly depth: number;
  readonly x: number;
  readonly z: number;
}

/** Workshop `measure`: skull size from the vertices above the Head bone. */
export function headMetricsFromPoints(
  origin: THREE.Vector3,
  points: readonly THREE.Vector3[],
): HeadMetrics | null {
  const above = points.filter((p) => p.y >= origin.y);
  if (above.length === 0) return null;
  const top = new THREE.Box3().setFromPoints(above);
  const height = top.max.y - origin.y;
  if (!(height > 0)) return null;
  const cap = new THREE.Box3().setFromPoints(above.filter((p) => p.y > origin.y + height * 0.54));
  const middle = new THREE.Box3().setFromPoints(above.filter((p) => p.y > origin.y + height * 0.2));
  if (cap.isEmpty() || middle.isEmpty()) return null;
  return {
    origin: origin.clone(),
    height,
    width: Math.max(cap.max.x - cap.min.x, (middle.max.x - middle.min.x) * 0.84),
    depth: middle.max.z - middle.min.z,
    x: (cap.min.x + cap.max.x) * 0.5,
    z: (middle.min.z + middle.max.z) * 0.5,
  };
}

const _p = new THREE.Vector3();

/** Names the glTF author gave to baked-in hair and gear. */
export function isAuthoredPartName(name: string): boolean {
  const lower = name.toLowerCase();
  return lower.startsWith('hair_') || lower.startsWith('acc_');
}

/** True for meshes that are not the bare body (our gear, hit boxes, authored hair/gear). */
export function isNonBodyObject(obj: THREE.Object3D): boolean {
  return isAuthoredPartName(obj.name) || obj.name.startsWith('gear:') ||
    getUserData(obj)['hitDisabled'] === true || getUserData(obj)['isHitProxy'] === true;
}

/** Visit visible body meshes, skipping gear, hit-disabled and authored hair/gear subtrees. */
export function forEachBodyMesh(model: THREE.Object3D, visit: (mesh: THREE.Mesh) => void): void {
  const walk = (obj: THREE.Object3D): void => {
    if (obj !== model && isNonBodyObject(obj)) return;
    if (isMesh(obj) && obj.visible) visit(obj);
    for (const child of obj.children) walk(child);
  };
  walk(model);
}

/**
 * Bind-pose world points of every body vertex at or above `minY`. `onVertex`
 * sees every body vertex (a shared scratch vector), not only the kept ones.
 */
export function collectPointsAbove(
  model: THREE.Object3D,
  minY: number,
  onVertex?: (point: THREE.Vector3) => void,
): THREE.Vector3[] {
  const out: THREE.Vector3[] = [];
  model.updateMatrixWorld(true);
  forEachBodyMesh(model, (mesh) => {
    const count = mesh.geometry.getAttribute('position').count;
    for (let i = 0; i < count; i++) {
      mesh.getVertexPosition(i, _p).applyMatrix4(mesh.matrixWorld);
      onVertex?.(_p);
      if (_p.y >= minY) out.push(_p.clone());
    }
  });
  return out;
}

/** Workshop `measure(body)` for a model with a Head bone. */
export function measureHead(model: THREE.Object3D, head: THREE.Bone): HeadMetrics | null {
  model.updateMatrixWorld(true);
  const origin = head.getWorldPosition(new THREE.Vector3());
  return headMetricsFromPoints(origin, collectPointsAbove(model, origin.y));
}

const COVERED_HAIR: ReadonlySet<string> = new Set([
  'hair_long_straight', 'hair_bob', 'hair_wavy_mid', 'hair_curly_afro', 'hair_braids',
]);

const smooth = (lo: number, hi: number, x: number): number => {
  const u = Math.min(1, Math.max(0, (x - lo) / (hi - lo)));
  return u * u * (3 - 2 * u);
};

/** Frames and arms placed with the workshop eyewear rule on procedural geometry. */
export function buildEyewearParts(
  gearId: string,
  m: HeadMetrics,
  landmarks: FaceLandmarks,
  hairId: string | null | undefined,
  frame: THREE.Color,
  oval: (x: number, y: number, z: number, rx: number, ry: number, rz: number) => THREE.BufferGeometry,
): ColoredGeometryPart[] {
  const [eye, , pupil, outer, , clearance] = landmarks;
  const { height: h, width: w, depth: d, origin, x, z } = m;
  const half = hairId && COVERED_HAIR.has(hairId) ? 0.496 : outer;
  const unit = gearId === 'acc_glasses_round' ? 0.233 : 0.24;
  const lens = THREE.MathUtils.clamp(pupil / unit, 0.818, 1.005) * unit;
  const mid = origin.y + eye * h;
  // Front surface of the face, as a fraction of skull width from the centre.
  const curveZ = (u: number): number => z + d * (0.477 + clearance - 0.59 * u * u);
  const parts: ColoredGeometryPart[] = [
    { geometry: oval(x, mid, curveZ(0), w * 0.065, w * 0.014, w * 0.014), color: frame },
  ];
  const top = origin.y + (eye * 0.57 + 0.201) * h;
  for (const side of [-1, 1]) {
    const u = side * lens;
    const slope = -d * 1.18 * u / w;
    const rim = new THREE.TorusGeometry(w * 0.14, w * 0.015, 6, 24)
      .scale(1, 0.84, 1).rotateY(-Math.atan(slope)).translate(x + u * w, mid, curveZ(u));
    const outerU = side * (lens + 0.135);
    const rail = new THREE.CatmullRomCurve3([
      new THREE.Vector3(x + outerU * w, mid, curveZ(outerU)),
      new THREE.Vector3(x + side * w * (half - 0.04), mid - 0.005 * h, z + 0.28 * d),
      new THREE.Vector3(x + side * w * half, top, z + 0.055 * d),
      new THREE.Vector3(x + side * w * (half - 0.01), top - 0.027 * h, z - 0.043 * d),
      new THREE.Vector3(x + side * w * (half - 0.071), top - 0.11 * h, z - 0.108 * d),
    ]);
    parts.push({ geometry: rim, color: frame },
      { geometry: new THREE.TubeGeometry(rail, 16, w * 0.012, 5), color: frame });
  }
  return parts;
}

function mustacheLobe(side: number): THREE.BufferGeometry {
  return new THREE.SphereGeometry(1, 8, 4).scale(0.25, 0.13, 0.15)
    .rotateZ(-side * 0.32).translate(side * 0.25, -0.05, 0);
}

/** Two mirrored lobes and a small centre, placed with the workshop facial-hair rule. */
export function buildMustacheParts(
  m: HeadMetrics,
  landmarks: FaceLandmarks,
  color: THREE.Color,
): ColoredGeometryPart[] {
  const [, mouth, , , lip] = landmarks;
  const { height: h, width: w, depth: d, origin, x, z } = m;
  const unit = [
    mustacheLobe(-1), mustacheLobe(1),
    new THREE.SphereGeometry(1, 6, 3).scale(0.14, 0.1, 0.13).translate(0, 0.1, 0.02),
  ];
  return unit.map((geometry) => {
    const p = geometry.getAttribute('position');
    for (let i = 0; i < p.count; i++) {
      const u = p.getX(i);
      const dy = mouth + 0.085 + p.getY(i) * 0.235;
      const dz = Math.min(lip, 0.462) + 0.029 + p.getZ(i) * 0.35 - 0.241 * u * u +
        0.022 * (1 - smooth(0, 0.24, Math.abs(u)));
      p.setXYZ(i, x + u * w * 0.426, origin.y + h * dy, z + dz * d);
    }
    geometry.computeVertexNormals();
    return { geometry, color };
  });
}

export interface AuthoredParts {
  /** The body GLB already contains hair meshes. */
  readonly hasHair: boolean;
  readonly gearIds: readonly string[];
  readonly gearKinds: ReadonlySet<StageGearKind>;
}

/**
 * Slot an authored `acc_*` mesh occupies, so a requested item of the same kind
 * is not added on top. Bags and briefcases occupy no slot.
 */
export function authoredGearKind(name: string): StageGearKind | null {
  const lower = name.toLowerCase();
  if (lower.startsWith('acc_tote_bag') || lower.startsWith('acc_briefcase')) return null;
  if (lower.startsWith('acc_sunglasses') || lower.startsWith('acc_glasses')) return 'eyewear';
  if (lower.startsWith('acc_beard') || lower.startsWith('acc_mustache')) return 'facial';
  if (lower.startsWith('acc_backpack')) return 'back';
  if (lower.startsWith('acc_cap') || lower.startsWith('acc_beanie') ||
      lower.startsWith('acc_helmet') || lower.includes('hat')) return 'headwear';
  return gearKindOf(lower);
}

/** Find hair and gear baked into a dressed body (names `hair_*` and `acc_*`). */
export function findAuthoredParts(model: THREE.Object3D): AuthoredParts {
  let hasHair = false;
  const gearIds: string[] = [];
  const gearKinds = new Set<StageGearKind>();
  model.traverse((obj) => {
    const lower = obj.name.toLowerCase();
    if (lower.startsWith('hair_')) hasHair = true;
    if (!lower.startsWith('acc_')) return;
    gearIds.push(lower);
    const kind = authoredGearKind(lower);
    if (kind) gearKinds.add(kind);
  });
  return { hasHair, gearIds, gearKinds };
}
