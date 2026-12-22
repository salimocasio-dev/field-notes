import type { TownStageSnapshot, TownStageViewport } from '@coqui/contracts';
import type { ThreeTownStage, TownSceneDescriptor, WorldBox3 } from '@coqui/town-stage';
import * as THREE from 'three';
import { FRONT } from './cases.ts';
import { key, requireValue, type NamedTarget } from './fixture.ts';
import { checkpoints, DOOR, GLASS, type Checkpoint } from './house-cases.ts';
import type { RenderObserver } from './observe.ts';
import { data, firstVisible, projected, visibleMeshes, visualRay } from './quest-audits.ts';

function check(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function hud(viewport: TownStageViewport, name: Checkpoint) {
  const selectors = ['.town-hud-top', '.town-room-plate', '.town-dock', '.town-caption-card', '.noche-tab-bar'];
  if (name === 'meaning') {
    selectors.push('[data-noche-popover]', '.noche-caption__word[aria-expanded="true"]');
    if (innerWidth <= 393) {
      const words = Array.from(document.querySelectorAll('.town-caption-card .noche-caption__word'));
      const lines = new Set(words.map((word) => Math.round(word.getBoundingClientRect().top)));
      check(lines.size >= 2, 'Expected a wrapped mobile caption with an open meaning');
    }
  }
  const rects = [...selectors, '.town-tip-banner', '.town-held-pill', '.noche-popover__tail'].flatMap((selector) => {
    const boxes = Array.from(document.querySelectorAll(selector))
      .filter((node) => node.checkVisibility({ opacityProperty: true, visibilityProperty: true }))
      .map((node) => node.getBoundingClientRect()).filter((box) => box.width > 0 && box.height > 0);
    if (selectors.includes(selector)) check(boxes.length === 1, `Missing or duplicate HUD ${selector}`);
    return boxes.map(({ left, top, right, bottom }) => ({ selector, left, top, right, bottom }));
  });
  const canvas = requireValue(document.querySelector('.town-room-screen canvas'), 'room canvas');
  const box = canvas.getBoundingClientRect();
  check(box.left === 0 && box.top === 0 && box.width === innerWidth && box.height === innerHeight &&
    viewport.width === innerWidth && viewport.height === innerHeight, 'Stage does not fill the screen');
  const safe = requireValue(viewport.safeInsets, 'measured HUD safeInsets');
  for (const rect of rects) {
    if (rect.selector === '.town-hud-top') check(safe.top >= Math.round(rect.bottom), 'Top inset misses header');
    if (rect.selector === '.noche-tab-bar' ||
      (['.town-dock', '.town-tip-banner'].includes(rect.selector) && rect.right - rect.left >= innerWidth * 0.6)) {
      check(safe.bottom >= Math.round(innerHeight - rect.top), `Bottom inset misses ${rect.selector}`);
    }
  }
  function clear(label: string, { x, y, visible }: { x: number; y: number; visible: boolean }) {
    const point = `${label} at ${String(x)},${String(y)}`;
    check(visible && x >= safe.left && x < innerWidth - safe.right && y >= safe.top &&
      y < innerHeight - safe.bottom, `${point} outside safe viewport ${JSON.stringify(safe)}`);
    for (const rect of rects) {
      check(x < rect.left || x >= rect.right || y < rect.top || y >= rect.bottom,
        `${point} covered by ${rect.selector}`);
    }
    check(document.elementFromPoint(x, y) === canvas, `${point} blocked before reaching canvas`);
  }
  return { clear, rects, safe };
}

export function named(scene: THREE.Object3D, name: string) {
  const matches: THREE.Object3D[] = [];
  scene.traverseVisible((node) => { if (node.name === name) matches.push(node); });
  return matches;
}

function apertures(scene: THREE.Object3D, camera: THREE.Camera, snapshot: TownStageSnapshot,
  spec: TownSceneDescriptor, name: Checkpoint) {
  const states = requireValue(snapshot.apertures, 'production apertures');
  const expected = [...spec.doorways.map((door) => door.id), ...spec.shutterApertureIds ?? []];
  check(states.length === expected.length && expected.every((id) => states.some((entry) => entry.id === id)),
    `Missing or duplicate aperture IDs: ${JSON.stringify(states)}`);
  for (const { id } of spec.doorways) {
    const doors = named(scene, `doorway_${id}`);
    check(doors.length <= 1, `Duplicate door rig: ${id}`);
    // The doorway group contains a stationary proxy and a visual group. Only the latter
    // carries a hinge. Count hinges too, so duplicating just the leaf fails this check.
    const leaves = doors.flatMap((door) => door.children.filter((child) => child.visible && child instanceof THREE.Group))
      .flatMap((visual) => visual.children.filter((child) => child.visible && child instanceof THREE.Group));
    check(leaves.length <= 1, `Duplicate door leaf: ${id}`);
    if (id !== DOOR || spec.id !== FRONT) continue;
    const open = name === 'door';
    const leaf = requireValue(leaves[0], 'front door leaf');
    check(states.find((item) => item.id === id)?.open === open &&
      (open ? Math.abs(leaf.rotation.y) > 1 : Math.abs(leaf.rotation.y) < 0.1), 'Front door pose mismatch');
    if (open) {
      const light = requireValue(leaf.parent?.children.find((node) => node.visible && node instanceof THREE.Mesh &&
        node.material instanceof THREE.MeshBasicMaterial && node.material.color.r > node.material.color.b),
      'sunlit entryway behind the open door');
      // A second, static door could cover the opening without adding another named hinge.
      const point = projected(light.getWorldPosition(new THREE.Vector3()), camera);
      const hit = firstVisible(visualRay(camera, point.x, point.y), visibleMeshes(scene, camera));
      check(hit?.object === light, 'Open doorway still blocked in the rendered scene');
    }
  }
  for (const id of spec.shutterApertureIds ?? []) {
    const open = name === 'window' || name === 'door';
    check(states.find((entry) => entry.id === id)?.open === open, `Wrong shutter state: ${id}`);
    for (const side of ['left', 'right']) {
      const pivots = named(scene, `front_${side}_shutter_pivot`);
      check(pivots.length === 1, `Missing or duplicate ${side} shutter rig: ${id}`);
      const angle = (side === 'left' ? -1 : 1) * requireValue(pivots[0], side).rotation.y;
      check(open ? angle > 1.5 : Math.abs(angle) < 0.1, `Wrong ${side} shutter pose: ${id}`);
    }
  }
  return states;
}

function box3(b: WorldBox3) {
  return new THREE.Box3(new THREE.Vector3(b.minX, b.minY, b.minZ), new THREE.Vector3(b.maxX, b.maxY, b.maxZ));
}

export function bounds(meshes: THREE.Mesh[]) {
  const box = new THREE.Box3();
  for (const mesh of meshes) {
    // Use posed vertices, excluding the floor shadow and the much taller interaction proxy.
    if (mesh.geometry.type !== 'CircleGeometry') box.expandByObject(mesh, true);
  }
  return box;
}

function spatial(scene: THREE.Object3D, camera: THREE.Camera, spec: TownSceneDescriptor,
  snapshot: TownStageSnapshot, name: Checkpoint, clear: ReturnType<typeof hud>['clear']) {
  const solids = spec.obstacles.filter(({ id }) => /^(porch_column_|wall_)/.test(id)).map((obstacle) => ({
    id: obstacle.id, box: box3({ ...obstacle, minY: 0, maxY: spec.shell.wallHeight }),
  }));
  // The façade has real openings. Its enclosing wall box would also fill the window.
  for (const prop of spec.props.filter(({ id }) => id.startsWith('front_facade_'))) {
    solids.push({ id: prop.id, box: box3(prop.bounds3d) });
  }
  const spatialIssues: string[] = [];
  function clearance(id: string, box: THREE.Box3) {
    check(!box.isEmpty(), `Empty actor or prop: ${id}`);
    for (const solid of solids) {
      const overlap = box.clone().intersect(solid.box).getSize(new THREE.Vector3());
      // Ignore coplanar contact within a millimetre, including floating point noise.
      if (Math.min(overlap.x, overlap.y, overlap.z) > 0.001) {
        spatialIssues.push(`${id} clips ${solid.id}: ${JSON.stringify(overlap)}`);
      }
    }
    if (spec.shell.kind !== 'outdoor') {
      const { halfW, halfD } = spec.shell;
      check(box.min.x >= -halfW && box.max.x <= halfW && box.min.z >= -halfD && box.max.z <= halfD,
        `${id} clips room walls: ${JSON.stringify(box)}`);
    }
  }
  const actors = snapshot.actors.map(({ id, spotId }) => {
    const roots: THREE.Object3D[] = [];
    scene.traverseVisible((node) => {
      const target = data(node)['stageTarget'] as NamedTarget | undefined;
      if (data(node)['isHitProxy'] === true && data(node)['isGuide'] !== true && target?.kind === 'actor' && target.id === id && node.parent) {
        roots.push(node.parent);
      }
    });
    check(roots.length === 1, `Missing or duplicate actor: ${id}`);
    const root = requireValue(roots[0], id);
    const meshes = visibleMeshes(root, camera);
    const box = bounds(meshes);
    clearance(id, box);
    if (name === 'window' && id === 'abuela') {
      const facadeZ = requireValue(spec.doorways.find((door) => door.id === DOOR), DOOR).position.z;
      check(spotId === 'abuela_window_a1' && root.position.z < facadeZ, 'Abuela is outside the alcove');
      const lights = named(scene, 'wall_north').flatMap((wall) => wall.children);
      check(lights.some((light) => light.visible && light instanceof THREE.PointLight && light.intensity > 0 &&
        light.color.r > light.color.b && light.position.z < facadeZ), 'Missing warm window light');
      // Sample just inside the crown so a ray tangent to the hair cannot miss at a triangle edge.
      const head = box.getCenter(new THREE.Vector3());
      head.y = box.max.y - 0.06;
      const point = projected(head, camera);
      clear('Abuela head', point);
      const hit = firstVisible(visualRay(camera, point.x, point.y), visibleMeshes(scene, camera));
      if (!hit || !meshes.includes(hit.object)) {
        const obstruction = hit?.object.name || hit?.object.parent?.name || 'none';
        spatialIssues.push(`Abuela crown obscured at ${JSON.stringify(point)}. First hit: ${obstruction}`);
      }
    }
    return { id, box };
  });
  check(actors.some(({ id }) => id === 'player') && actors.some(({ id }) => id === 'mama'), 'Missing family cast');
  const props: string[] = [];
  for (const prop of spec.props) {
    if (!prop.modelId && prop.touchAreaId !== GLASS) continue;
    for (const group of named(scene, `prop_${prop.id}`)) {
      const meshes = visibleMeshes(group, camera);
      const box = bounds(meshes);
      if (box.isEmpty()) continue;
      clearance(prop.id, box);
      props.push(prop.id);
    }
  }
  check(props.length, 'No visible props checked');
  return { actors, props, spatialIssues };
}

export function auditHouse(name: Checkpoint, stage: ThreeTownStage, render: RenderObserver,
  spec: TownSceneDescriptor, snapshot: TownStageSnapshot, viewport: TownStageViewport, held: boolean) {
  const scene = requireValue(render.scene, 'WebGL scene');
  const camera = requireValue(render.camera, 'rendered camera');
  const screen = hud(viewport, name);
  const target: NamedTarget = held ? { kind: 'item', id: 'ta_fh_front_table' } : checkpoints[name].target;
  const guided = target.kind === 'doorway' ? snapshot.apertures?.some((a) => a.id === target.id && a.highlighted)
    : snapshot.items.some((i) => i.id === (target.kind === 'actor' ? `guide:actor:${target.id}` : target.id)
      && i.state === 'highlighted');
  check(guided, `No active guide for ${key(target)}`);
  const point = requireValue(stage.projectTargetToScreen(target), key(target));
  screen.clear(key(target), point);
  const pick = stage.pickTargetAtScreenPos(point.x, point.y);
  check(pick && pick.kind === target.kind && pick.id === target.id,
    `Expected ${key(target)}, picked ${JSON.stringify(pick)} at ${JSON.stringify(point)}`);
  if (name === 'glass') {
    check((stage.getHeldPropOwner(GLASS)?.id === 'player') === held &&
      stage.getRigDiagnostics()?.player?.hasHeldProp === held, 'Glass ownership and hand rig disagree');
  }
  return { target, point, pick, safeInsets: screen.safe, hud: screen.rects,
    apertures: apertures(scene, camera, snapshot, spec, name),
    ...spatial(scene, camera, spec, snapshot, name, screen.clear) };
}
