import type { CharacterAppearance } from '@coqui/contracts';
import {
  resolveGarmentColor,
  resolveHairColor,
  resolveSkinToneColor,
  type DisposableRegistry,
  type RiggedCharacter,
} from '@coqui/town-stage';
import * as THREE from 'three';

/**
 * Lightweight 3D parts for the plain figure: hair, outfit and gear. The plain figure from the
 * stage is a box person with one hair cap; these parts sit on its head, torso and legs so each
 * pick in the creator reads on screen when the real models are not loaded. Every geometry and
 * material is tracked in the figure's registry and goes with it.
 *
 * Coordinates: the head pivot has the head box at y 0 to 0.26 (front is +z). The torso group has
 * the chest at y 0 to 0.42 and the legs below it at y -0.56 to -0.02, at x +-0.085.
 */

type Vec3 = readonly [number, number, number];

class PartBuilder {
  constructor(private readonly registry: DisposableRegistry) {}

  private material(color: THREE.Color): THREE.MeshStandardMaterial {
    return this.registry.trackMaterial(new THREE.MeshStandardMaterial({ color, roughness: 0.82 }));
  }

  add(parent: THREE.Object3D, geometry: THREE.BufferGeometry, color: THREE.Color, at: Vec3): THREE.Mesh {
    const mesh = new THREE.Mesh(this.registry.trackGeometry(geometry), this.material(color));
    mesh.position.set(...at);
    parent.add(mesh);
    return mesh;
  }

  box(parent: THREE.Object3D, size: Vec3, color: THREE.Color, at: Vec3): THREE.Mesh {
    return this.add(parent, new THREE.BoxGeometry(...size), color, at);
  }

  sphere(parent: THREE.Object3D, radius: number, color: THREE.Color, at: Vec3): THREE.Mesh {
    return this.add(parent, new THREE.SphereGeometry(radius, 12, 8), color, at);
  }
}

function group(parent: THREE.Object3D, name: string): THREE.Group {
  const made = new THREE.Group();
  made.name = name;
  parent.add(made);
  return made;
}

function buildHair(
  b: PartBuilder,
  head: THREE.Object3D,
  hairId: string,
  hair: THREE.Color,
  skin: THREE.Color,
): void {
  const g = group(head, `hair:${hairId}`);
  switch (hairId) {
    case 'hair_short_messy':
      b.box(g, [0.06, 0.07, 0.06], hair, [-0.07, 0.31, 0.03]).rotation.z = 0.35;
      b.box(g, [0.06, 0.08, 0.06], hair, [0.02, 0.33, -0.02]).rotation.z = -0.2;
      b.box(g, [0.06, 0.06, 0.06], hair, [0.09, 0.31, 0.04]).rotation.z = -0.5;
      break;
    case 'hair_side_part':
      b.box(g, [0.15, 0.07, 0.035], hair, [-0.05, 0.215, 0.125]).rotation.z = 0.2;
      b.box(g, [0.03, 0.13, 0.2], hair, [-0.145, 0.17, -0.01]);
      break;
    case 'hair_fade':
      // Skin over the lower cap leaves only a thin, tight top.
      b.box(g, [0.292, 0.07, 0.272], skin, [0, 0.2, -0.01]);
      break;
    case 'hair_curly_afro': {
      const spots: readonly Vec3[] = [
        [0, 0.34, 0],
        [-0.11, 0.3, 0],
        [0.11, 0.3, 0],
        [0, 0.3, -0.1],
        [0, 0.3, 0.09],
        [-0.15, 0.2, 0],
        [0.15, 0.2, 0],
        [-0.1, 0.2, -0.13],
        [0.1, 0.2, -0.13],
        [0, 0.2, -0.15],
      ];
      for (const at of spots) b.sphere(g, 0.085, hair, at);
      break;
    }
    case 'hair_bob':
      b.box(g, [0.34, 0.21, 0.27], hair, [0, 0.14, -0.05]);
      b.box(g, [0.28, 0.05, 0.03], hair, [0, 0.245, 0.125]);
      break;
    case 'hair_wavy_mid':
      b.box(g, [0.3, 0.3, 0.07], hair, [0, 0.1, -0.14]);
      for (const x of [-0.15, 0.15]) {
        b.sphere(g, 0.06, hair, [x, 0.14, -0.02]);
        b.sphere(g, 0.055, hair, [x * 1.05, 0.03, -0.04]);
      }
      break;
    case 'hair_long_straight':
      b.box(g, [0.32, 0.5, 0.06], hair, [0, -0.02, -0.13]);
      for (const x of [-0.155, 0.155]) b.box(g, [0.03, 0.4, 0.12], hair, [x, 0.0, -0.04]);
      break;
    case 'hair_bun':
      b.sphere(g, 0.085, hair, [0, 0.35, -0.02]);
      break;
    case 'hair_braids':
      for (const x of [-0.14, 0.14]) {
        b.add(g, new THREE.CylinderGeometry(0.027, 0.027, 0.34, 8), hair, [x, 0.0, -0.03]);
        b.sphere(g, 0.035, hair, [x, -0.18, -0.03]);
      }
      break;
    default:
      break;
  }
}

function buildOutfit(
  b: PartBuilder,
  torso: THREE.Object3D,
  head: THREE.Object3D,
  bodyId: string,
  shirt: THREE.Color,
  pants: THREE.Color,
  skin: THREE.Color,
): void {
  const g = group(torso, `outfit:${bodyId}`);
  const trim = shirt.clone().multiplyScalar(0.62);
  switch (bodyId) {
    case 'body_child':
      b.box(g, [0.325, 0.05, 0.185], pants, [0, 0.24, 0]);
      break;
    case 'body_toddler':
      b.box(g, [0.2, 0.14, 0.02], resolveGarmentColor('shirt_cream'), [0, 0.2, 0.1]);
      b.box(g, [0.15, 0.07, 0.15], resolveGarmentColor('shirt_cream'), [0, -0.04, 0]);
      break;
    case 'body_kid_overalls':
    case 'body_casual_tee':
      if (bodyId === 'body_kid_overalls') {
        b.box(g, [0.2, 0.2, 0.02], pants, [0, 0.17, 0.1]);
        for (const x of [-0.08, 0.08]) b.box(g, [0.04, 0.03, 0.2], pants, [x, 0.4, 0]);
        for (const x of [-0.085, 0.085]) b.box(g, [0.126, 0.4, 0.146], pants, [x, -0.2, 0]);
      } else {
        // Shorts: short covers over the legs, skin below.
        for (const x of [-0.085, 0.085]) {
          b.box(g, [0.13, 0.22, 0.145], pants, [x, -0.13, 0]);
          b.box(g, [0.112, 0.3, 0.122], skin, [x, -0.4, 0]);
        }
      }
      break;
    case 'body_kid_dress':
      b.add(g, new THREE.CylinderGeometry(0.18, 0.3, 0.36, 16), shirt, [0, -0.08, 0]);
      b.box(g, [0.325, 0.04, 0.185], trim, [0, 0.2, 0]);
      break;
    case 'body_casual_skirt':
      b.add(g, new THREE.CylinderGeometry(0.17, 0.25, 0.24, 16), pants, [0, -0.1, 0]);
      break;
    case 'body_kid_hoodie':
    case 'body_hoodie':
      b.box(g, [0.2, 0.1, 0.02], trim, [0, 0.08, 0.1]);
      b.box(head, [0.32, 0.16, 0.1], shirt, [0, 0.04, -0.13]).name = 'hood';
      b.box(g, [0.34, 0.07, 0.2], shirt, [0, 0.4, 0]);
      break;
    case 'body_work_shirt':
      b.box(g, [0.03, 0.4, 0.02], resolveGarmentColor('shirt_cream'), [0, 0.21, 0.1]);
      for (const x of [-0.05, 0.05]) b.box(g, [0.08, 0.04, 0.03], resolveGarmentColor('shirt_cream'), [x, 0.4, 0.09]);
      break;
    case 'body_cardigan':
      for (const x of [-0.1, 0.1]) b.box(g, [0.12, 0.42, 0.02], trim, [x, 0.21, 0.1]);
      b.box(g, [0.325, 0.04, 0.185], trim, [0, 0.0, 0]);
      break;
    default:
      break;
  }
}

function buildGear(
  b: PartBuilder,
  torso: THREE.Object3D,
  head: THREE.Object3D,
  gearId: string,
  accent: THREE.Color,
): void {
  switch (gearId) {
    case 'acc_glasses_round': {
      const g = group(head, `gear:${gearId}`);
      const frame = resolveHairColor('hair_black');
      for (const x of [-0.065, 0.065]) {
        b.add(g, new THREE.TorusGeometry(0.045, 0.009, 8, 20), frame, [x, 0.14, 0.126]);
      }
      b.box(g, [0.04, 0.01, 0.01], frame, [0, 0.145, 0.126]);
      break;
    }
    case 'acc_cap': {
      const g = group(head, `gear:${gearId}`);
      b.add(g, new THREE.SphereGeometry(0.16, 16, 8, 0, Math.PI * 2, 0, Math.PI / 2), accent, [0, 0.22, -0.01]);
      b.box(g, [0.24, 0.014, 0.13], accent, [0, 0.235, 0.17]);
      break;
    }
    case 'acc_backpack': {
      const g = group(torso, `gear:${gearId}`);
      b.box(g, [0.24, 0.3, 0.1], accent, [0, 0.2, -0.14]);
      for (const x of [-0.08, 0.08]) b.box(g, [0.03, 0.3, 0.02], accent.clone().multiplyScalar(0.7), [x, 0.2, 0.1]);
      break;
    }
    default:
      break;
  }
}

/**
 * Adds the picked hair, outfit and gear to the plain figure `rig`. Does nothing for a figure
 * built from real models.
 */
export function attachAvatarPreviewParts(
  rig: RiggedCharacter,
  appearance: CharacterAppearance,
  registry: DisposableRegistry,
): void {
  const limbs = rig.fallbackLimbs;
  if (limbs === null) return;
  const b = new PartBuilder(registry);
  const hair = resolveHairColor(appearance.hairColorId);
  const skin = resolveSkinToneColor(appearance.skinToneId);
  const shirt = resolveGarmentColor(appearance.primaryColorId);
  const pants = resolveGarmentColor(appearance.accentColorId);
  buildHair(b, limbs.headPivot, appearance.hairId, hair, skin);
  buildOutfit(b, limbs.torso, limbs.headPivot, appearance.bodyId, shirt, pants, skin);
  for (const gearId of appearance.gearIds) buildGear(b, limbs.torso, limbs.headPivot, gearId, pants);
}
