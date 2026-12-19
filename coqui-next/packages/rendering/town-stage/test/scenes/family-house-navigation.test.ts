import { describe, expect, it } from 'vitest';
import {
  AVATAR_RADIUS,
  findPath,
  getTownScene,
  pointBlocked,
  type TownSceneDescriptor,
  type Vec3,
  vec3,
} from '../../src/index.ts';

function requireRoom(roomId: string): TownSceneDescriptor {
  const scene = getTownScene(roomId);
  if (scene === null) throw new Error(`Missing Family House scene ${roomId}`);
  return scene;
}

function expectReachable(scene: TownSceneDescriptor, label: string, target: Vec3): void {
  const coords = [target.x, target.y, target.z];
  const context = `${scene.id}:${label} (${coords.join(', ')})`;
  const { spawn, walkBounds, obstacles } = scene;
  expect.soft(coords.every(Number.isFinite), context).toBe(true);
  expect.soft(pointBlocked(target.x, target.z, walkBounds, obstacles, 0.26), context).toBe(false);
  const path = findPath(spawn, target, walkBounds, obstacles);
  expect.soft(path.reachable, context).toBe(true);
  expect.soft(path.points.at(-1), context).toEqual(target);
}

describe('Family House navigation', () => {
  it.each([
    'family_house_front',
    'family_house_living',
    'family_house_kitchen',
    'family_house_bedroom',
    'family_house_bathroom',
    'family_house_patio',
  ])('reaches every authored navigation endpoint in %s', (roomId) => {
    const scene = requireRoom(roomId);
    expectReachable(scene, 'spawn', scene.spawn);
    for (const door of scene.doorways) {
      expectReachable(scene, `${door.id}.walkTo`, door.walkTo);
      expectReachable(scene, `${door.id}.arrival`, door.arrival);
    }
    for (const prop of scene.props) {
      if (prop.interactive) {
        expect.soft(prop.walkTo, `${roomId}:${prop.id}.walkTo`).not.toBeNull();
      }
      if (prop.walkTo !== null) expectReachable(scene, `${prop.id}.walkTo`, prop.walkTo);
    }
    for (const npc of scene.npcs) {
      expectReachable(scene, `${npc.id}.walkTo`, npc.walkTo);
    }
  });

  it('blocks the full column bases, rails and street fixtures while keeping the steps open', () => {
    const front = requireRoom('family_house_front');
    // Probe the raw footprints, including the lamp and outer posts beyond walkBounds.
    const bounds = { minX: -5, maxX: 5, minZ: -2, maxZ: 3 };
    const blocked = (x: number, z: number) => pointBlocked(x, z, bounds, front.obstacles, 0);
    for (const x of [-3.44, -0.92, 0.92, 3.44]) {
      for (const edge of [x - 0.139, x + 0.139]) {
        expect(blocked(edge, -0.099)).toBe(true);
        expect(blocked(edge, 0.179)).toBe(true);
      }
    }
    for (const side of [-1, 1]) {
      for (const x of [0.96, 1.06, 2.22, 3.3, 3.48]) {
        expect(blocked(side * x, 0.04)).toBe(true);
      }
    }
    expect(blocked(1.1, 0.29)).toBe(true);
    expect(blocked(1.38, 0.63)).toBe(true);
    expect(blocked(-4.18, 0.92)).toBe(true);
    expectReachable(front, 'steps', vec3(0, 0.16, 0.04));
  });

  it('leaves room beside the open door to give Mamá juice at the bistro table', () => {
    const front = requireRoom('family_house_front');
    // q4GiveMamaJuice checks a spot 65 cm to the left of Mamá's table position.
    const approach = vec3(0.85 - 0.65, 0.16, -0.8);
    expectReachable(front, 'q4GiveMamaJuice', approach);
    const door = front.doorways.find(({ id }) => id === 'door_to_living');
    if (!door) throw new Error('Missing front door');
    for (const start of [door.arrival, approach]) {
      for (const prop of front.props) {
        if (!prop.walkTo) continue;
        expect(findPath(start, prop.walkTo, front.walkBounds, front.obstacles).reachable, prop.id).toBe(true);
      }
    }
  });

  it('opens both sides of the front cobbles while preserving planter clearance', () => {
    const front = requireRoom('family_house_front');
    expect(AVATAR_RADIUS).toBe(0.26);
    expect(front.walkBounds).toEqual({ minX: -3.25, maxX: 3.25, minZ: -1.52, maxZ: 3.15 });
    for (const x of [-2.95, 2.95]) {
      expectReachable(front, 'street cobbles', vec3(x, 0, 2.6));
      expect(pointBlocked(x, 0.72, front.walkBounds, front.obstacles, 0.26)).toBe(true);
    }
  });

  it('keeps the big patio ball center blocked and its interaction point reachable', () => {
    const patio = requireRoom('family_house_patio');
    const ball = patio.props.find(({ id }) => id === 'patio_ball_big');
    if (ball === undefined || ball.walkTo === null) throw new Error('Missing patio ball interaction point');
    expect(pointBlocked(ball.position.x, ball.position.z, patio.walkBounds, patio.obstacles, 0.26)).toBe(true);
    expectReachable(patio, 'patio_ball_big.walkTo', ball.walkTo);
  });
});
