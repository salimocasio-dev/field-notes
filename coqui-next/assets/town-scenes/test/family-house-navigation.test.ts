import { describe, expect, it } from 'vitest';
import {
  AVATAR_RADIUS,
  findPath,
  getTownScene,
  pointBlocked,
  type TownSceneDescriptor,
  type Vec3,
  vec3,
} from '../src/index.ts';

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
