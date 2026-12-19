import * as THREE from 'three';
import { describe, expect, it, onTestFinished } from 'vitest';
import {
  buildFamilyHouseFrontScene,
  buildSceneFromDescriptor,
  DisposableRegistry,
  HITBOX_LAYER,
  type StageSceneDescriptor,
} from '../src/index.ts';
import { porchObstacles } from '../src/family-house/front-geometry.ts';
import { inWindowAlcove } from '../src/stage-items.ts';

function buildFront(descriptor: StageSceneDescriptor) {
  const registry = new DisposableRegistry();
  onTestFinished(() => { registry.disposeAll(); });
  return buildSceneFromDescriptor(descriptor, () => null, registry, undefined, { texturesBaseUrl: null });
}

describe('front architecture follows the supplied scene', () => {
  const front = buildFamilyHouseFrontScene();

  it('raises the porch and alcove floor with the elevation zone alone', () => {
    const built = buildFront({
      ...front,
      elevationZones: front.elevationZones.map((zone) => ({ ...zone, y: 0.29 })),
    });
    const wall = built.group.getObjectByName('wall_north');
    if (!wall) throw new Error('Missing facade');
    const pier = wall.children.find((child) => child instanceof THREE.Mesh);
    if (!pier) throw new Error('Missing pier');
    expect(new THREE.Box3().setFromObject(pier).min.y).toBeCloseTo(0.29);
    expect(built.frontGeometry?.alcove.y).toBeCloseTo(0.29);
  });

  it('moves the piers, portal hinge and clearance with the deck and doorway', () => {
    const descriptor = {
      ...front,
      shell: { ...front.shell, halfW: 4, wallHeight: 3.99 },
      elevationZones: front.elevationZones.map((zone) => ({ ...zone, y: 0.32 })),
      doorways: front.doorways.map((door) => door.id !== 'door_to_living' ? door : {
        ...door,
        position: { x: 0.42, y: 0.32, z: -2.45 },
        hitBox: { minX: -0.35, maxX: 1.19, minY: 0.32, maxY: 2.82, minZ: -2.59, maxZ: -1.87 },
      }).reverse(),
    };
    const built = buildFront(descriptor);
    const wall = built.group.getObjectByName('wall_north');
    const piers = wall?.children.filter((child) =>
      child instanceof THREE.Mesh && child.geometry instanceof THREE.BoxGeometry &&
      child.geometry.parameters.depth === 0.26,
    ).map((child) => new THREE.Box3().setFromObject(child));
    expect(piers).toHaveLength(3);
    for (const pier of piers ?? []) {
      expect(pier.min.y).toBeCloseTo(0.32);
      expect(pier.max.y).toBeCloseTo(4);
      expect(pier.getCenter(new THREE.Vector3()).z).toBeCloseTo(-2.45);
    }
    expect(piers?.[0]?.min.x).toBeCloseTo(-4);
    expect(piers?.[1]?.max.x).toBeCloseTo(-0.38);
    expect(piers?.[2]?.min.x).toBeCloseTo(1.22);
    expect(piers?.[2]?.max.x).toBeCloseTo(4);

    const door = built.doorwaysById.get('door_to_living');
    if (!door) throw new Error('Missing front door');
    expect(door.panelPivot.getWorldPosition(new THREE.Vector3()).x).toBeCloseTo(-0.22);
    expect(new THREE.Box3().setFromObject(door.panelPivot).max.y).toBeCloseTo(2.66);
    const hit = new THREE.Box3().setFromObject(door.hitProxy);
    expect(hit.min.x).toBeCloseTo(-0.35);
    expect(hit.max.y).toBeCloseTo(2.82);
    const leaf = porchObstacles(descriptor).find(({ id }) => id === 'door_leaf');
    expect(leaf?.minX).toBeCloseTo(-0.27);
    expect(leaf?.maxZ).toBeCloseTo(-1.12);
  });

  it('uses the shell pane for the sill, moving shutters, tap targets and alcove', () => {
    const descriptor = {
      ...front,
      shell: {
        ...front.shell,
        windows: front.shell.windows?.map((pane) => ({
          ...pane, position: { ...pane.position, x: -1.55, y: 2.1 },
          width: 1.48, height: 1.52, touchAreaId: 'moved_window',
        })) ?? [],
      },
    };
    const built = buildFront(descriptor);
    const left = built.group.getObjectByName('front_left_shutter_pivot');
    const right = built.group.getObjectByName('front_right_shutter_pivot');
    expect(left?.position.x).toBeCloseTo(-2.33);
    expect(right?.position.x).toBeCloseTo(-0.77);
    expect(right?.position.y).toBeCloseTo(2.17);
    expect(inWindowAlcove(built, { x: -0.8, y: 0.16, z: -2.3 })).toBe(true);
    expect(inWindowAlcove(built, { x: -2.5, y: 0.16, z: -2.3 })).toBe(false);
    built.setShuttersOpen?.(true);
    built.update?.(0, 0, true);
    built.group.updateMatrixWorld(true);
    expect(built.shutterProxies).toHaveLength(2);
    for (const proxy of built.shutterProxies ?? []) {
      const box = new THREE.Box3().setFromObject(proxy);
      expect(box.min.y).toBeCloseTo(1.4);
      expect(box.max.y).toBeCloseTo(2.94);
      expect(proxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
      expect(proxy.userData['stageTarget']).toEqual({ kind: 'item', id: 'moved_window' });
      expect(proxy.userData['hitDisabled']).toBe(false);
    }
  });
});
