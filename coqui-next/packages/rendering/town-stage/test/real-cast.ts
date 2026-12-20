import * as THREE from 'three';
import {
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildFamilyHouseLivingScene,
  buildSceneFromDescriptor,
  DisposableRegistry,
  GlbAssetLoader,
  type StageSceneDescriptor,
  updateCharacterAnimation,
} from '../src/index.ts';
import type { TownStageSnapshot } from '@coqui/contracts';
import { isMesh } from '../src/types.ts';
import { faceLandmarks, measureHead, type HeadMetrics } from '../src/face-gear.ts';
import { resolveActorModelSpec } from '../src/character-look.ts';
import { reconcileActorsState, type ActorState } from '../src/stage-helpers.ts';
import { DEFAULT_APPEARANCE, makeTestSnapshot } from './helpers.ts';

type View = TownStageSnapshot['actors'][number];

export interface CastProbe {
  readonly label: string;
  readonly pose: 'rest' | 'walk';
  readonly gear: Readonly<Record<string, number>>;
  readonly failures: readonly string[];
}

export interface CastReport {
  readonly probes: readonly CastProbe[];
  readonly sheets: Readonly<Record<string, string>>;
}

const BODIES = ['body_child', 'body_kid_dress', 'body_work_shirt', 'body_casual_skirt'];
const HAIRS = ['hair_side_part', 'hair_ponytail', 'hair_wavy_mid', 'hair_curly_afro'];
// Hairs that only the capped combinations exercise: tails, buns and long styles.
const TAIL_HAIRS = ['hair_braids', 'hair_bun', 'hair_bob', 'hair_long_straight'];
const CAPPED_GEARS: readonly (readonly string[])[] = [['acc_cap'], ['acc_glasses', 'acc_cap', 'acc_backpack']];
const GEARS: readonly (readonly string[])[] = [
  ['acc_glasses'], ['acc_cap'], ['acc_backpack'], ['acc_glasses', 'acc_cap', 'acc_backpack'],
];
const CAST_ROOMS: Readonly<Record<string, () => StageSceneDescriptor>> = {
  abuela: buildFamilyHouseFrontScene,
  'abuela-apron': buildFamilyHouseKitchenScene,
  abuelo: buildFamilyHouseLivingScene,
  mama: buildFamilyHouseLivingScene,
  papa: buildFamilyHouseLivingScene,
  hermana: buildFamilyHouseLivingScene,
};

const toActor = new THREE.Matrix4();
const restFrames = new WeakMap<object, { eyes: THREE.Vector3[]; chin: THREE.Vector3; brow: THREE.Vector3 }>();
const point = new THREE.Vector3();

interface Subject {
  readonly label: string;
  readonly view: View;
  readonly descriptor: StageSceneDescriptor;
  readonly gear: readonly string[];
}

function subjects(): Subject[] {
  const out: Subject[] = [];
  for (const [key, make] of Object.entries(CAST_ROOMS)) {
    const id = key === 'abuela-apron' ? 'abuela' : key;
    out.push({
      label: 'cast:' + key,
      view: { id, kind: 'npc', position: { x: 100, y: 240 }, heading: 0, animation: 'idle', appearance: null },
      descriptor: make(),
      gear: [],
    });
  }
  for (const bodyId of BODIES) {
    for (const hairId of HAIRS) {
      for (const gear of GEARS) {
        out.push({
          label: `player:${bodyId}:${hairId}:${gear.map((g) => g.slice(4)).join('+')}`,
          view: {
            id: 'player', kind: 'player', position: { x: 100, y: 240 }, heading: 0, animation: 'idle',
            appearance: { ...DEFAULT_APPEARANCE, bodyId, hairId, gearIds: [...gear] },
          },
          descriptor: buildFamilyHouseLivingScene(),
          gear,
        });
      }
    }
  }
  for (const bodyId of BODIES) {
    for (const hairId of TAIL_HAIRS) {
      for (const gear of CAPPED_GEARS) {
        out.push({
          label: `player:${bodyId}:${hairId}:${gear.map((g) => g.slice(4)).join('+')}`,
          view: {
            id: 'player', kind: 'player', position: { x: 100, y: 240 }, heading: 0, animation: 'idle',
            appearance: { ...DEFAULT_APPEARANCE, bodyId, hairId, gearIds: [...gear] },
          },
          descriptor: buildFamilyHouseLivingScene(),
          gear,
        });
      }
    }
  }
  return out;
}

/** Vertices of a mesh in the actor's own frame (x right, y up, z forward). */
function actorVertices(rig: { root: THREE.Object3D }, mesh: THREE.Mesh): THREE.Vector3[] {
  rig.root.updateMatrixWorld(true);
  toActor.copy(rig.root.matrixWorld).invert();
  const out: THREE.Vector3[] = [];
  const position = mesh.geometry.getAttribute('position');
  for (let i = 0; i < position.count; i += 1) {
    mesh.getVertexPosition(i, point).applyMatrix4(mesh.matrixWorld).applyMatrix4(toActor);
    out.push(point.clone());
  }
  return out;
}

function bodyMeshes(root: THREE.Object3D): THREE.Mesh[] {
  const out: THREE.Mesh[] = [];
  root.traverse((obj) => {
    if (!isMesh(obj) || !obj.visible) return;
    for (let p: THREE.Object3D | null = obj; p; p = p.parent) {
      if (p.name.startsWith('gear:') || p.name.startsWith('hair_') || p.userData['isHitProxy'] === true ||
          p.userData['hitDisabled'] === true) return;
    }
    out.push(obj);
  });
  return out;
}

/** Face surface z (actor frame) at the given x and y, by casting a ray back from the front. */
function surfaceZ(rig: { root: THREE.Object3D }, meshes: THREE.Mesh[], x: number, y: number): number | null {
  rig.root.updateMatrixWorld(true);
  const origin = new THREE.Vector3(x, y, 2).applyMatrix4(rig.root.matrixWorld);
  const dir = new THREE.Vector3(0, 0, -1).transformDirection(rig.root.matrixWorld);
  const hit = new THREE.Raycaster(origin, dir).intersectObjects(meshes, false)[0];
  return hit ? hit.point.clone().applyMatrix4(toActor.copy(rig.root.matrixWorld).invert()).z : null;
}

const bounds = (vertices: THREE.Vector3[]) => new THREE.Box3().setFromPoints(vertices);

function probe(subject: Subject, actor: ActorState, pose: 'rest' | 'walk'): CastProbe {
  const rig = actor.rig;
  const failures: string[] = [];
  const gear: Record<string, number> = {};
  const fail = (message: string) => failures.push(message);
  const find = (name: string): THREE.Mesh | undefined => {
    let found: THREE.Mesh | undefined;
    rig.root.traverse((obj) => { if (obj.name === name && obj instanceof THREE.Mesh) found = obj; });
    return found;
  };
  rig.root.updateMatrixWorld(true);
  const meshes = bodyMeshes(rig.root);
  const head = rig.headBone;
  const metrics: HeadMetrics | null = head ? measureHead(rig.root, head) : null;
  if (!head || !metrics) return { label: subject.label, pose, gear, failures: ['no head metrics'] };
  // Metrics are in world space; bring the centre and size into the actor frame.
  toActor.copy(rig.root.matrixWorld).invert();
  const origin = metrics.origin.clone().applyMatrix4(toActor);
  const cx = new THREE.Vector3(metrics.x, 0, metrics.z).applyMatrix4(toActor).x;

  // The big-headed kid bodies carry the workshop's larger bridge clearance.
  const kid = /child|kid|toddler/.test(subject.label) || subject.label === 'cast:hermana';
  const glasses = find('gear:acc_glasses');
  const mustache = find('gear:acc_mustache');
  const cap = find('gear:acc_cap');
  const pack = find('gear:acc_backpack');
  // Every requested piece and the expected hair must exist before any fit is judged.
  const spec = resolveActorModelSpec(subject.view, subject.descriptor);
  const meshName = (id: string): string => (id.startsWith('acc_glasses') ? 'gear:acc_glasses' : 'gear:' + id);
  for (const id of spec.gearIds) {
    if (!find(meshName(id))) fail(`requested ${id} is missing (no ${meshName(id)} mesh)`);
  }
  if (spec.hairModelId) {
    const hairRoot = rig.root.getObjectByName('hair_' + spec.hairModelId);
    let hairVertexCount = 0;
    hairRoot?.traverse((child) => {
      if (isMesh(child)) hairVertexCount += child.geometry.getAttribute('position').count;
    });
    gear['hairVertices'] = hairVertexCount;
    if (hairVertexCount === 0) fail(`hair ${spec.hairModelId} is missing or has no vertices`);
  }
  const glassesBox = glasses ? bounds(actorVertices(rig, glasses)) : null;
  const mustacheBox = mustache ? bounds(actorVertices(rig, mustache)) : null;

  if (glasses && glassesBox) {
    const vertices = actorVertices(rig, glasses);
    const bridgeY = (glassesBox.min.y + glassesBox.max.y) / 2;
    const bridge = vertices.filter((v) => Math.abs(v.x - cx) < metrics.width * 0.06 &&
      Math.abs(v.y - bridgeY) < metrics.height * 0.1);
    const front = Math.max(...bridge.map((v) => v.z));
    const face = surfaceZ(rig, meshes, cx, bridgeY);
    gear['glassesBridgeGap'] = face === null ? NaN : front - face;
    gear['glassesY'] = (bridgeY - origin.y) / metrics.height;
    if (face === null) fail('no face surface at the glasses bridge');
    else if (front - face < -0.002 || front - face > (kid ? 0.04 : 0.025)) {
      fail(`glasses bridge ${(front - face).toFixed(4)} m from the face`);
    }
  }
  if (mustache && mustacheBox) {
    const lipY = (mustacheBox.min.y + mustacheBox.max.y) / 2;
    const face = surfaceZ(rig, meshes, cx, lipY);
    gear['mustacheGap'] = face === null ? NaN : mustacheBox.max.z - face;
    if (face === null) fail('no face surface at the mustache');
    else if (mustacheBox.max.z - face < -0.002 || mustacheBox.max.z - face > 0.025) {
      fail(`mustache ${(mustacheBox.max.z - face).toFixed(4)} m from the lip`);
    }
    if (glassesBox && mustacheBox.max.y >= glassesBox.min.y) fail('mustache reaches the glasses');
  }
  if (cap) {
    const capBox = bounds(actorVertices(rig, cap));
    const eye = origin.y + metrics.height * 0.45;
    gear['capBottomAboveEye'] = capBox.min.y - eye;
    if (capBox.min.y <= eye) fail('cap bottom edge is not above the eye line');
    const skull = bounds(meshes.flatMap((m) => actorVertices(rig, m)).filter((v) => v.y >= origin.y));
    if (!(capBox.max.y > skull.max.y && capBox.min.x < skull.min.x + 0.02 && capBox.max.x > skull.max.x - 0.02)) {
      fail('crown is not inside the cap');
    }
    gear['capCrownClearance'] = capBox.max.y - skull.max.y;
  }
  if (cap) {
    // With a cap the face stays clear: no hair in the face box, none over the eyes.
    const hairVertices: THREE.Vector3[] = [];
    rig.root.traverse((obj) => {
      if (!obj.name.startsWith('hair_')) return;
      obj.traverse((child) => { if (isMesh(child)) hairVertices.push(...actorVertices(rig, child)); });
    });
    const [eye, , pupil] = faceLandmarks(spec.bodyModelId);
    const centerZ = new THREE.Vector3(0, 0, metrics.z).applyMatrix4(toActor).z;
    // Face landmarks are measured once at rest and carried in the Head bone's frame,
    // so a head that pitches mid-stride moves its eyes and brow with it.
    const headToActor = toActor.clone().multiply(head.matrixWorld);
    let local = restFrames.get(rig);
    if (!local) {
      const toHead = headToActor.clone().invert();
      const at = (x: number, y: number) => new THREE.Vector3(x, y, centerZ).applyMatrix4(toHead);
      local = {
        eyes: [-1, 1].map((side) => at(cx + side * metrics.width * pupil, origin.y + metrics.height * eye)),
        chin: at(cx, origin.y + metrics.height * 0.05),
        brow: at(cx, origin.y + metrics.height * (eye + 0.06)),
      };
      restFrames.set(rig, local);
    }
    const chinY = local.chin.clone().applyMatrix4(headToActor).y;
    const browY = local.brow.clone().applyMatrix4(headToActor).y;
    let inFace = 0;
    for (const v of hairVertices) {
      if (Math.abs(v.x - cx) >= 0.3 * metrics.width || v.y < chinY || v.y > browY || v.z <= centerZ) continue;
      const face = surfaceZ(rig, meshes, v.x, v.y);
      if (face !== null && v.z > face - 0.01) inFace += 1;
    }
    gear['hairInFaceBox'] = inFace;
    if (inFace > 0) fail(`${inFace.toString()} hair vertices in the face box under the cap`);
    let coveredEyes = 0;
    // An eye is about 2 cm wide and 2 cm tall: cover means within 2 cm sideways, 1 cm up or down.
    for (const eyePoint of local.eyes) {
      const { x: ex, y: ey } = eyePoint.clone().applyMatrix4(headToActor);
      const ez = surfaceZ(rig, meshes, ex, ey);
      if (ez === null) continue;
      coveredEyes += hairVertices.filter((v) => Math.abs(v.x - ex) < 0.02 && Math.abs(v.y - ey) < 0.01 && v.z > ez).length;
    }
    gear['hairOverEyes'] = coveredEyes;
    if (coveredEyes > 0) fail(`${coveredEyes.toString()} hair vertices cover the eyes`);
  }
  if (pack) {
    // The chest band the fitter measures: below the shoulder joint, above 72% of its height.
    const shoulderY = (rig.rightArmBone?.getWorldPosition(new THREE.Vector3()).applyMatrix4(toActor).y) ?? origin.y - 0.09;
    const torso = bounds(meshes.flatMap((m) => actorVertices(rig, m)).filter((v) =>
      Math.abs(v.x) < 0.12 && v.y <= shoulderY && v.y > shoulderY * 0.72));
    const verts = actorVertices(rig, pack);
    const packBox = bounds(verts);
    gear['packBehindTorso'] = torso.min.z - packBox.min.z;
    if (!(packBox.min.z < torso.min.z)) fail('backpack is not behind the torso');
    // Straps are 1.7 cm tubes lying on a curved chest, so a point counts as
    // inside the torso box only when it is deeper than 4 cm below every face.
    const m = 0.04;
    const inside = verts.filter((v) => v.x > torso.min.x + m && v.x < torso.max.x - m &&
      v.y > torso.min.y + m && v.y < torso.max.y - m &&
      v.z > torso.min.z + m && v.z < torso.max.z - m).length;
    gear['strapPointsInsideTorso'] = inside;
    // Mid-stride the swinging arms enter the |x| < 12 cm chest band of a child, so
    // the box is only a fair torso at rest; the walk pose keeps the behind-torso probe.
    if (pose === 'rest' && inside > 0) fail(`${inside.toString()} backpack points inside the torso`);
  }
  return { label: subject.label, pose, gear, failures };
}

export async function inspectCast(wantSheets: boolean): Promise<CastReport> {
  const all = subjects();
  const ids = new Set<string>(['body_apron_walking']);
  for (const bodyId of BODIES) ids.add(bodyId + '_walking');
  for (const id of ['body_cardigan_walking', 'body_work_shirt_walking', 'body_casual_skirt_walking',
    'body_child_walking']) ids.add(id);
  for (const id of [...HAIRS, 'hair_bun', 'hair_wavy_mid', 'hair_braids', 'hair_bob']) ids.add(id);
  const loader = new GlbAssetLoader({ assets: (id) => '/models/' + id + '.glb' });
  await loader.preload([...ids]);

  const tileW = 150;
  const tileH = 210;
  const renderer = new THREE.WebGLRenderer({ preserveDrawingBuffer: true });
  renderer.setSize(tileW, tileH);
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(0x90a4b4);
  scene.add(new THREE.HemisphereLight(0xffffff, 0x556070, 2.2));
  const sun = new THREE.DirectionalLight(0xffffff, 1.6);
  sun.position.set(1.5, 2.5, 3);
  scene.add(sun);
  const camera = new THREE.OrthographicCamera(-0.5, 0.5, 0.7, -0.7, 0.1, 10);

  const sheets: Record<string, HTMLCanvasElement> = {};
  const cols = 4;
  const sheetFor = (name: string, rows: number): HTMLCanvasElement => {
    let sheet = sheets[name];
    if (!sheet) {
      sheet = document.createElement('canvas');
      sheet.width = tileW * cols * 3;
      sheet.height = tileH * rows;
      sheets[name] = sheet;
    }
    return sheet;
  };

  const probes: CastProbe[] = [];
  let index = 0;
  for (const subject of all) {
    const registry = new DisposableRegistry();
    const built = buildSceneFromDescriptor(subject.descriptor, (id) => loader.get(id), registry);
    const actors = new Map<string, ActorState>();
    const snapshot = makeTestSnapshot({ actors: [subject.view] });
    reconcileActorsState(scene, built, subject.descriptor, snapshot, actors, loader, 0, true, () => undefined);
    const actor = actors.get(subject.view.id);
    if (!actor) throw new Error('No actor for ' + subject.label);
    // Face the camera and stand at the origin whatever the room says.
    actor.rig.root.position.set(0, 0, 0);
    actor.rig.root.rotation.y = 0;
    const group = subject.label.startsWith('cast') ? 'cast' : 'player';
    const sheetRows = group === 'cast' ? Math.ceil(all.filter((s) => s.label.startsWith('cast')).length / 3)
      : Math.ceil(all.filter((s) => s.label.startsWith('player')).length / 3);
    const tilesIndex = group === 'cast' ? index : index - all.filter((s) => s.label.startsWith('cast')).length;
    for (const pose of ['rest', 'walk'] as const) {
      if (pose === 'walk') {
        for (let i = 0; i < 40; i += 1) {
          updateCharacterAnimation(actor.rig, 0.016, 0.016 * (i + 1), 'walk', 0, false);
        }
        actor.rig.root.updateMatrixWorld(true);
      }
      probes.push(probe(subject, actor, pose));
      if (!wantSheets) continue;
      const sheet = sheetFor(group, sheetRows);
      const context = sheet.getContext('2d');
      const headWorld = actor.rig.headBone?.getWorldPosition(new THREE.Vector3()) ?? new THREE.Vector3(0, 1.3, 0);
      scene.add(actor.rig.root);
      const col = tilesIndex % 3;
      const row = Math.floor(tilesIndex / 3);
      for (const [k, yaw] of [[0, 0], [1, -0.7]] as const) {
        actor.rig.root.rotation.y = yaw;
        camera.position.set(0, headWorld.y - 0.1, 3);
        camera.lookAt(0, headWorld.y - 0.1, 0);
        camera.top = 0.55;
        camera.bottom = -0.55 - 0.15;
        camera.left = -0.4;
        camera.right = 0.4;
        camera.updateProjectionMatrix();
        renderer.render(scene, camera);
        const x = (col * cols + (pose === 'rest' ? 0 : 2) + k) * tileW;
        context?.drawImage(renderer.domElement, x, row * tileH);
      }
      actor.rig.root.rotation.y = 0;
      scene.remove(actor.rig.root);
    }
    index += 1;
    for (const a of actors.values()) a.registry.disposeAll();
    registry.disposeAll();
  }
  loader.dispose();
  renderer.dispose();
  return {
    probes,
    sheets: Object.fromEntries(Object.entries(sheets).map(([name, sheet]) => [name, sheet.toDataURL('image/png')])),
  };
}
