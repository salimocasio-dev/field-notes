import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
import type { DisposableRegistry } from './materials.ts';
import { resolveGarmentColor, resolveHairColor, resolveSkinToneColor } from './palette.ts';
import { mergeColoredParts, type ColoredGeometryPart } from './sculpt-primitives.ts';
import { getUserData, isMesh } from './types.ts';

function oval(x: number, y: number, z: number, rx: number, ry: number, rz: number) {
  return new THREE.SphereGeometry(1, 16, 10).scale(rx, ry, rz).translate(x, y, z);
}

// Retain a recognizable, tappable silhouette even during an offline visit.
export function buildVisitorPlaceholder(frog: boolean): THREE.Group {
  const group = new THREE.Group();
  const dark = resolveHairColor('hair_black');
  const green = resolveGarmentColor('shirt_emerald');
  const parts: ColoredGeometryPart[] = frog ? [
    { geometry: oval(0, 0.1, 0, 0.17, 0.1, 0.23), color: green },
    { geometry: oval(0, 0.15, 0.12, 0.18, 0.1, 0.14), color: green },
  ] : [
    { geometry: oval(0, 1.48, 0, 0.16, 0.18, 0.15), color: resolveSkinToneColor('skin_tan') },
    { geometry: oval(0, 1.58, -0.035, 0.17, 0.11, 0.16), color: dark },
    { geometry: oval(0, 1.04, 0, 0.24, 0.39, 0.16), color: resolveGarmentColor('shirt_indigo') },
  ];
  for (const side of [-1, 1]) {
    if (frog) {
      parts.push({ geometry: oval(side * 0.1, 0.23, 0.16, 0.055, 0.06, 0.055), color: green },
        { geometry: oval(side * 0.1, 0.24, 0.205, 0.03, 0.035, 0.02), color: dark });
    } else {
      parts.push({ geometry: oval(side * 0.09, 0.42, 0, 0.09, 0.42, 0.1), color: dark });
    }
  }
  group.add(new THREE.Mesh(mergeColoredParts(parts), new THREE.MeshStandardMaterial({ vertexColors: true })));
  return group;
}

export function fitFrog(model: THREE.Object3D): void {
  const box = new THREE.Box3().setFromObject(model, true);
  if (box.isEmpty()) return;
  const scale = 0.29 / Math.max(0.001, box.max.y - box.min.y);
  const center = box.getCenter(new THREE.Vector3());
  model.scale.multiplyScalar(scale);
  model.position.sub(center.setY(box.min.y)).multiplyScalar(scale);
}

// Eye line below the crown (metres), measured on each walking atlas.
// The large-headed child has a much lower eye line than the other three kids.
const EYE_DROP: Readonly<Record<string, number>> = {
  body_child_walking: 0.26, body_kid_hoodie_walking: 0.17,
  body_kid_overalls_walking: 0.20, body_kid_dress_walking: 0.17,
  body_cardigan_walking: 0.18, body_work_shirt_walking: 0.17,
  body_apron_walking: 0.16, body_casual_skirt_walking: 0.15,
};

export function attachGear(
  model: THREE.Object3D, head: THREE.Bone | null, chest: THREE.Bone | null, shoulder: THREE.Bone | null,
  ids: readonly string[], tint: THREE.Color | null, registry: DisposableRegistry, bodyId: string | null,
): void {
  const fabric = tint ?? resolveGarmentColor('accent_navy');
  const trim = fabric.clone().multiplyScalar(0.56);
  const frame = resolveHairColor('hair_black');
  // Fit in bind-pose metres. Bone.attach then absorbs the GLBs' centimetre
  // scale and their different local axes without changing world placement.
  const mount = (id: string, bone: THREE.Bone, parts: ColoredGeometryPart[]) => {
    const mesh = new THREE.Mesh(registry.trackGeometry(mergeColoredParts(parts)),
      registry.trackMaterial(new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.78 })));
    mesh.name = 'gear:' + id;
    getUserData(mesh)['hitDisabled'] = true;
    bone.attach(mesh);
  };
  const skull = new THREE.Box3();
  const torso = new THREE.Box3();
  const point = new THREE.Vector3();
  const headY = head?.getWorldPosition(point).y ?? Infinity;
  const shoulderY = shoulder?.getWorldPosition(point).y ?? headY - 0.09;
  model.traverse((mesh) => {
    if (!isMesh(mesh) || !mesh.visible) return;
    const count = mesh.geometry.getAttribute('position').count;
    for (let i = 0; i < count; i++) {
      mesh.getVertexPosition(i, point).applyMatrix4(mesh.matrixWorld);
      if (point.y >= headY) skull.expandByPoint(point);
      if (Math.abs(point.x) < 0.12 && point.y <= shoulderY && point.y > shoulderY * 0.72) {
        torso.expandByPoint(point);
      }
    }
  });
  if (head && !skull.isEmpty()) {
    const { x, z } = skull.getCenter(point);
    const w = skull.max.x - skull.min.x;
    const d = skull.max.z - skull.min.z;
    const eye = skull.max.y - (EYE_DROP[bodyId ?? ''] ?? w * 0.5);
    if (ids.includes('acc_glasses') || ids.includes('acc_glasses_round') || ids.includes('acc_glasses_rect')) {
      const front = skull.max.z + w * 0.028;
      const parts: ColoredGeometryPart[] = [
        { geometry: oval(x, eye, front, w * 0.065, w * 0.014, w * 0.014), color: frame },
      ];
      for (const side of [-1, 1]) {
        const rim = new THREE.TorusGeometry(w * 0.14, w * 0.015, 6, 24)
          .scale(1, 0.84, 1).translate(x + side * w * 0.19, eye, front);
        const arm = new THREE.CatmullRomCurve3([
          new THREE.Vector3(x + side * w * 0.33, eye, front),
          new THREE.Vector3(x + side * w * 0.43, eye, front - d * 0.1),
          new THREE.Vector3(x + side * w * 0.46, eye - w * 0.035, z),
        ]);
        parts.push({ geometry: rim, color: frame },
          { geometry: new THREE.TubeGeometry(arm, 8, w * 0.012, 5), color: frame });
      }
      mount('acc_glasses', head, parts);
    }
    if (ids.includes('acc_cap')) {
      const y = eye + w * 0.24;
      const rise = skull.max.y - y + w * 0.16;
      mount('acc_cap', head, [
        { geometry: new THREE.SphereGeometry(1, 24, 10, 0, 2 * Math.PI, 0, Math.PI / 2)
          .scale(w * 0.56, rise, d * 0.59).translate(x, y, z), color: fabric },
        { geometry: oval(x, y, z + d * 0.47, w * 0.46, w * 0.034, d * 0.35), color: trim },
        { geometry: oval(x, y + rise, z, w * 0.045, w * 0.028, w * 0.045), color: trim },
      ]);
    }
  }
  if (chest && ids.includes('acc_backpack') && Number.isFinite(shoulderY)) {
    const h = shoulderY * 0.4;
    const back = torso.isEmpty() ? -0.12 : torso.min.z;
    const front = (torso.isEmpty() ? 0.12 : torso.max.z) - 0.018;
    const y = shoulderY - h * 0.4;
    const parts: ColoredGeometryPart[] = [
      { geometry: new RoundedBoxGeometry(h * 0.83, h, h * 0.39, 2, h * 0.14)
        .translate(0, y, back - h * 0.15), color: fabric },
      { geometry: new RoundedBoxGeometry(h * 0.65, h * 0.43, h * 0.17, 2, h * 0.08)
        .translate(0, y - h * 0.17, back - h * 0.37), color: trim },
    ];
    for (const side of [-1, 1]) {
      const x = side * h * 0.27;
      const strap = new THREE.CatmullRomCurve3([
        new THREE.Vector3(x, y, back - h * 0.1),
        new THREE.Vector3(x, shoulderY + h * 0.13, 0),
        new THREE.Vector3(x, y + h * 0.28, front - h * 0.06),
        new THREE.Vector3(x, y - h * 0.15, front),
        new THREE.Vector3(x * 1.34, y - h * 0.32, back),
      ]);
      parts.push({ geometry: new THREE.TubeGeometry(strap, 18, h * 0.045, 6), color: trim });
    }
    mount('acc_backpack', chest, parts);
  }
}
