import { describe, expect, it } from 'vitest';
import {
  AVATAR_RADIUS,
  buildFamilyHouseRoomScene,
  FAMILY_HOUSE_INTERACTION_ANCHORS,
  FAMILY_HOUSE_ROOM_IDS,
  findPath,
  getFamilyHouseInteractionAnchor,
  getSceneInteractionAnchor,
  GRANDPARENT_HAIR_TOKEN_ID,
  MOBILE_SCENE_GUARDRAILS,
  pointBlocked,
  SCENE_MODEL_INVENTORY,
  type SceneInteractionAnchor,
  type ScenePropPlacement,
  type TownSceneDescriptor,
  type Vec3,
  type WorldBox3,
  validateSceneAssetBudget,
  validateSceneSpatialLayout,
  validateTownScene,
} from '../../src/index.ts';

function boxSize(box: WorldBox3): readonly [number, number, number] {
  return [box.maxX - box.minX, box.maxY - box.minY, box.maxZ - box.minZ];
}

function requireScene(roomId: (typeof FAMILY_HOUSE_ROOM_IDS)[number]): TownSceneDescriptor {
  const scene = buildFamilyHouseRoomScene(roomId);
  if (scene === null) {
    throw new Error(`Missing Family House scene "${roomId}".`);
  }
  return scene;
}

function requireProp(scene: TownSceneDescriptor, propId: string): ScenePropPlacement {
  const prop = scene.props.find((p) => p.id === propId);
  if (prop === undefined) {
    throw new Error(`Missing prop "${propId}" in "${scene.id}".`);
  }
  return prop;
}

function requireAnchor(scene: TownSceneDescriptor, anchorId: string): SceneInteractionAnchor {
  const anchor = getSceneInteractionAnchor(scene, anchorId);
  if (anchor === null) {
    throw new Error(`Missing anchor "${anchorId}" in "${scene.id}".`);
  }
  return anchor;
}

function dist2d(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

function dist3d(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

function intersectRayBox(
  origin: Vec3,
  dir: Vec3,
  box: WorldBox3,
): number | null {
  let tMin = 0;
  let tMax = Number.POSITIVE_INFINITY;
  const axes: Array<[number, number, number, number]> = [
    [origin.x, dir.x, box.minX, box.maxX],
    [origin.y, dir.y, box.minY, box.maxY],
    [origin.z, dir.z, box.minZ, box.maxZ],
  ];
  for (const [o, d, bMin, bMax] of axes) {
    if (Math.abs(d) < 1e-8) {
      if (o < bMin || o > bMax) return null;
      continue;
    }
    let t1 = (bMin - o) / d;
    let t2 = (bMax - o) / d;
    if (t1 > t2) [t1, t2] = [t2, t1];
    tMin = Math.max(tMin, t1);
    tMax = Math.min(tMax, t2);
    if (tMin > tMax) return null;
  }
  return tMin;
}

function rayDirection(from: Vec3, to: Vec3): Vec3 {
  const dx = to.x - from.x;
  const dy = to.y - from.y;
  const dz = to.z - from.z;
  const len = Math.hypot(dx, dy, dz);
  return { x: dx / len, y: dy / len, z: dz / len };
}

function firstBlockingPropFromCamera(
  scene: TownSceneDescriptor,
  targetPropId: string,
): { blockerId: string; hitDist: number; targetDist: number } | null {
  const target = scene.props.find((p) => p.id === targetPropId);
  if (target === undefined) {
    throw new Error(`Missing prop "${targetPropId}" in "${scene.id}".`);
  }
  const b = target.bounds3d;
  const center: Vec3 = {
    x: (b.minX + b.maxX) * 0.5,
    y: (b.minY + b.maxY) * 0.5,
    z: (b.minZ + b.maxZ) * 0.5,
  };
  const cam = scene.camera.position;
  const dir = rayDirection(cam, center);
  const targetDist = intersectRayBox(cam, dir, b);
  if (targetDist === null) {
    return { blockerId: '<missed-target>', hitDist: -1, targetDist: -1 };
  }
  for (const prop of scene.props) {
    if (prop.id === targetPropId) continue;
    const hit = intersectRayBox(cam, dir, prop.bounds3d);
    if (hit !== null && hit + 1e-4 < targetDist) {
      return { blockerId: prop.id, hitDist: hit, targetDist };
    }
  }
  return null;
}

const GRID_FRACTIONS = [0.15, 0.5, 0.85] as const;

function sampleBox27(box: WorldBox3): readonly Vec3[] {
  const pts: Vec3[] = [];
  const dx = Math.max(0.02, box.maxX - box.minX);
  const dy = Math.max(0.02, box.maxY - box.minY);
  const dz = Math.max(0.02, box.maxZ - box.minZ);
  for (const fx of GRID_FRACTIONS) {
    for (const fy of GRID_FRACTIONS) {
      for (const fz of GRID_FRACTIONS) {
        pts.push({
          x: box.minX + dx * fx,
          y: box.minY + dy * fy,
          z: box.minZ + dz * fz,
        });
      }
    }
  }
  return pts;
}

const CONTACT_SUBTARGET_IDS = new Set([
  'patio_ball_small',
  'bathroom_sink',
  'living_empty_glass',
  'porch_chair_empty_glass_on_chair',
]);

function resolveAnchorTargetBox(
  scene: TownSceneDescriptor,
  anchor: SceneInteractionAnchor,
): WorldBox3 {
  if (anchor.kind === 'door') {
    const door = scene.doorways.find((d) => d.id === anchor.linkedPlacementId);
    if (door === undefined) throw new Error(`Missing door "${anchor.linkedPlacementId ?? 'null'}".`);
    return door.hitBox;
  }
  if (anchor.kind === 'npc') {
    const npc = scene.npcs.find((n) => n.id === anchor.linkedPlacementId);
    if (npc === undefined) throw new Error(`Missing npc "${anchor.linkedPlacementId ?? 'null'}".`);
    const h = npc.npcId === 'hermana' ? 1.3 : 1.68;
    // Abuela stands behind the 1.2m front window sill; her visible upper body/face sits above y=1.2.
    const minY = scene.id === 'family_house_front' && npc.id === 'abuela' ? Math.max(npc.position.y, 1.2) : npc.position.y;
    return {
      minX: npc.position.x - 0.24,
      maxX: npc.position.x + 0.24,
      minY,
      maxY: npc.position.y + h,
      minZ: npc.position.z - 0.24,
      maxZ: npc.position.z + 0.24,
    };
  }
  if (CONTACT_SUBTARGET_IDS.has(anchor.id)) {
    return {
      minX: anchor.contact.x - 0.12,
      maxX: anchor.contact.x + 0.12,
      minY: anchor.contact.y,
      maxY: anchor.contact.y + 0.22,
      minZ: anchor.contact.z - 0.12,
      maxZ: anchor.contact.z + 0.12,
    };
  }
  if (anchor.linkedPlacementId === null) {
    throw new Error(`Missing linked placement id for "${anchor.id}".`);
  }
  const prop = requireProp(scene, anchor.linkedPlacementId);
  return prop.hitBox;
}

function buildPlayerAndHeldBoxes(anchor: SceneInteractionAnchor): readonly WorldBox3[] {
  const p = anchor.approach;
  const childBox: WorldBox3 = {
    minX: p.x - 0.22,
    maxX: p.x + 0.22,
    minY: p.y,
    maxY: p.y + 1.3,
    minZ: p.z - 0.22,
    maxZ: p.z + 0.22,
  };
  const fdx = anchor.facing.x - p.x;
  const fdz = anchor.facing.z - p.z;
  const fLen = Math.hypot(fdx, fdz);
  const fx = fLen > 1e-4 ? fdx / fLen : 0;
  const fz = fLen > 1e-4 ? fdz / fLen : -1;
  const rx = -fz;
  const rz = fx;
  const hx = p.x + fx * 0.26 + rx * 0.16;
  const hz = p.z + fz * 0.26 + rz * 0.16;
  const heldSideBox: WorldBox3 = {
    minX: hx - 0.11,
    maxX: hx + 0.11,
    minY: p.y + 0.66,
    maxY: p.y + 0.92,
    minZ: hz - 0.11,
    maxZ: hz + 0.11,
  };
  const fxCenter = p.x + fx * 0.28;
  const fzCenter = p.z + fz * 0.28;
  const heldFrontBox: WorldBox3 = {
    minX: fxCenter - 0.1,
    maxX: fxCenter + 0.1,
    minY: p.y + 0.66,
    maxY: p.y + 0.9,
    minZ: fzCenter - 0.1,
    maxZ: fzCenter + 0.1,
  };
  return [childBox, heldSideBox, heldFrontBox];
}

function measureAnchorCameraVisibility(
  scene: TownSceneDescriptor,
  anchor: SceneInteractionAnchor,
): { readonly withoutPlayer: number; readonly withPlayer: number; readonly total: number } {
  const cam = scene.camera.position;
  const targetBox = resolveAnchorTargetBox(scene, anchor);
  const pts = sampleBox27(targetBox);

  const staticBlockers: WorldBox3[] = [];
  for (const prop of scene.props) {
    if (prop.id === anchor.linkedPlacementId) continue;
    // Empty window and portrait touch colliders do not obscure their paired NPC.
    if (
      (scene.id === 'family_house_front' && anchor.id === 'abuela' && prop.id === 'front_window') ||
      (scene.id === 'family_house_living' &&
        ((anchor.id === 'mama' && prop.id === 'living_portrait_mom') ||
          (anchor.id === 'papa' && prop.id === 'living_portrait_dad')))
    ) {
      continue;
    }
    staticBlockers.push(prop.bounds3d);
  }
  for (const npc of scene.npcs) {
    if (anchor.kind === 'npc' && anchor.linkedPlacementId === npc.id) continue;
    // living_portrait_mom / living_portrait_dad are touch-area colliders overlaid on mama / papa.
    if (
      (anchor.id === 'living_portrait_mom' && npc.id === 'mama') ||
      (anchor.id === 'living_portrait_dad' && npc.id === 'papa')
    ) {
      continue;
    }
    const h = npc.npcId === 'hermana' ? 1.3 : 1.7;
    staticBlockers.push({
      minX: npc.position.x - 0.25,
      maxX: npc.position.x + 0.25,
      minY: npc.position.y,
      maxY: npc.position.y + h,
      minZ: npc.position.z - 0.25,
      maxZ: npc.position.z + 0.25,
    });
  }
  const actorBlockers = buildPlayerAndHeldBoxes(anchor);

  let withoutPlayer = 0;
  let withPlayer = 0;
  for (const pt of pts) {
    const dir = rayDirection(cam, pt);
    const dist = Math.hypot(pt.x - cam.x, pt.y - cam.y, pt.z - cam.z);
    const blockedStatic = staticBlockers.some((b) => {
      const hit = intersectRayBox(cam, dir, b);
      return hit !== null && hit + 0.03 < dist;
    });
    if (!blockedStatic) {
      withoutPlayer += 1;
      const blockedByActor = actorBlockers.some((b) => {
        const hit = intersectRayBox(cam, dir, b);
        return hit !== null && hit + 0.03 < dist;
      });
      if (!blockedByActor) {
        withPlayer += 1;
      }
    }
  }
  return { withoutPlayer, withPlayer, total: pts.length };
}

// Town Stage's actor hit proxy is wider than the child mesh. It rotates with
// the actor and takes priority even up to 0.85 m behind an item (raycast.ts).
function countUncoveredTaps(scene: TownSceneDescriptor, anchor: SceneInteractionAnchor): number {
  const p = anchor.approach;
  const yaw = Math.atan2(anchor.facing.x - p.x, anchor.facing.z - p.z);
  const sin = Math.sin(yaw);
  const cos = Math.cos(yaw);
  const local = (v: Vec3): Vec3 => ({
    x: (v.x - p.x) * cos - (v.z - p.z) * sin,
    y: v.y - p.y,
    z: (v.z - p.z) * cos + (v.x - p.x) * sin,
  });
  const player = { minX: -0.31, maxX: 0.31, minY: 0, maxY: 1.56, minZ: -0.31, maxZ: 0.31 };
  const camera = scene.camera.position;
  const origin = local(camera);
  const target = resolveAnchorTargetBox(scene, anchor);
  return sampleBox27(target).filter((point) => {
    const itemHit = intersectRayBox(camera, rayDirection(camera, point), target);
    const actorHit = intersectRayBox(origin, rayDirection(origin, local(point)), player);
    return itemHit !== null && (actorHit === null || actorHit > itemHit + 0.85);
  }).length;
}

const EXPECTED_ANCHOR_IDS: Record<(typeof FAMILY_HOUSE_ROOM_IDS)[number], readonly string[]> = {
  family_house_front: [
    'ta_fh_front_house',
    'door_to_living',
    'porch_shutters',
    'porch_table_water',
    'porch_table_juice',
    'porch_chair_empty_glass',
    'porch_chair_empty_glass_on_chair',
    'porch_side_table',
    'porch_chair_kid',
    'porch_chair_mama',
    'porch_chair_1',
    'porch_chair_2',
    'porch_umbrella',
    'plant_big_planter',
    'plant_small_pot_1',
    'plant_small_pot_2',
    'plant_window_box',
    'abuela',
    'mama',
  ],
  family_house_living: [
    'door_to_front',
    'door_to_kitchen',
    'door_to_bedroom',
    'door_to_bathroom',
    'door_to_patio',
    'living_table',
    'living_chair',
    'living_chair_seat',
    'living_sofa',
    'living_papa_sofa_seat',
    'living_empty_glass',
    'living_television',
    'living_lamp_prop',
    'living_portrait_mom',
    'living_portrait_dad',
    'living_portrait_brother',
    'living_portrait_sister',
    'living_portrait_baby',
    'living_portrait_family',
    'mama',
    'living_phone',
    'living_laptop',
    'living_book',
    'living_paper',
    'living_dinner_plate',
    'papa',
  ],
  family_house_kitchen: [
    'kitchen_counter_area',
    'kitchen_fridge_prop',
    'kitchen_pot_prop',
    'kitchen_banana',
    'kitchen_guineo',
    'kitchen_apple',
    'kitchen_orange',
    'kitchen_coffee',
    'kitchen_egg',
    'kitchen_fruit_tray',
    'kitchen_cheese',
    'kitchen_salt',
    'kitchen_sugar',
    'kitchen_rice',
    'kitchen_milk',
    'kitchen_beans',
    'kitchen_chicken',
    'kitchen_dining_table',
    'kitchen_plate',
    'kitchen_spoon',
    'kitchen_fork',
    'kitchen_knife',
    'kitchen_cup',
    'kitchen_butter',
    'kitchen_bread',
    'kitchen_food',
    'kitchen_abuela_seat',
    'door_to_living',
    'abuela',
    'papa',
  ],
  family_house_bedroom: [
    'bedroom_room_space',
    'bedroom_bed_prop',
    'bedroom_bed',
    'bedroom_pillow',
    'bedroom_lamp',
    'bedroom_alarm_clock',
    'bedroom_clothes_prop',
    'bedroom_electricity',
    'bedroom_afternoon_window',
    'bedroom_night_painting',
    'door_to_living',
  ],
  family_house_bathroom: [
    'bath_room_space',
    'bath_bucket',
    'bath_mirror_prop',
    'bath_soap',
    'bathroom_sink',
    'bath_tooth',
    'bath_comb',
    'bath_towel_tissue',
    'bath_brush_mop',
    'door_to_living',
  ],
  family_house_patio: [
    'patio_tree_prop',
    'patio_flower_prop',
    'patio_flowers',
    'patio_ball_big',
    'patio_ball_small',
    'patio_niche_sun',
    'patio_friend_marker',
    'patio_girl_marker',
    'patio_boy_marker',
    'door_to_living',
    'hermana',
  ],
};

describe('Family House measured interaction anchors and placements (#1736)', () => {
  it('populates typed interactionAnchors on live scenes and matching exports for all six rooms', () => {
    for (const roomId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = buildFamilyHouseRoomScene(roomId);
      if (scene === null) {
        throw new Error(`Missing Family House scene "${roomId}".`);
      }
      expect(scene.interactionAnchors).toBeDefined();
      expect(FAMILY_HOUSE_INTERACTION_ANCHORS[roomId]).toEqual(scene.interactionAnchors);
      expect(Object.keys(scene.interactionAnchors ?? {}).sort()).toEqual(
        [...EXPECTED_ANCHOR_IDS[roomId]].sort(),
      );

      for (const anchorId of EXPECTED_ANCHOR_IDS[roomId]) {
        const fromScene = getSceneInteractionAnchor(scene, anchorId);
        const fromExport = getFamilyHouseInteractionAnchor(roomId, anchorId);
        if (fromScene === null || fromExport === null) {
          throw new Error(`Missing interaction anchor "${roomId}.${anchorId}"`);
        }
        expect(fromExport).toEqual(fromScene);

        expect(fromScene.id).toBe(anchorId);
        expect(fromScene.roomId).toBe(roomId);
        if (fromScene.kind === 'door') {
          expect(scene.doorways.some((d) => d.id === fromScene.linkedPlacementId)).toBe(true);
        } else if (fromScene.kind === 'npc') {
          expect(scene.npcs.some((n) => n.id === fromScene.linkedPlacementId)).toBe(true);
        } else {
          expect(scene.props.some((p) => p.id === fromScene.linkedPlacementId)).toBe(true);
        }
      }
    }
    expect(getFamilyHouseInteractionAnchor('unknown_room', 'door_to_living')).toBeNull();
  });

  it('makes every anchor approach unobstructed and A*-reachable from room spawn', () => {
    for (const roomId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = buildFamilyHouseRoomScene(roomId);
      if (scene === null) throw new Error(`Missing scene "${roomId}"`);
      const anchors = Object.values(scene.interactionAnchors ?? {});
      expect(anchors.length).toBeGreaterThan(0);

      for (const anchor of anchors) {
        expect(
          pointBlocked(anchor.approach.x, anchor.approach.z, scene.walkBounds, scene.obstacles),
          `${roomId}.${anchor.id} approach blocked`,
        ).toBe(false);
        const path = findPath(
          { x: scene.spawn.x, z: scene.spawn.z },
          { x: anchor.approach.x, z: anchor.approach.z },
          scene.walkBounds,
          scene.obstacles,
        );
        expect(path.reachable, `${roomId}.${anchor.id} unreachable from spawn`).toBe(true);
        if (!anchor.id.endsWith('_room_space')) {
          expect(dist3d(anchor.approach, anchor.contact), `${roomId}.${anchor.id} approach!=contact`).toBeGreaterThan(0.1);
        }
      }
    }
  });

  it('keeps repeated quest targets distinct and adds usable small ball and bathroom sink positions', () => {
    const assertDistinctContacts = (
      anchors: Readonly<Record<string, SceneInteractionAnchor>>,
      ids: readonly string[],
      minGap: number,
    ) => {
      for (let i = 0; i < ids.length; i += 1) {
        const idA = ids[i];
        if (idA === undefined) continue;
        for (let j = i + 1; j < ids.length; j += 1) {
          const idB = ids[j];
          if (idB === undefined) continue;
          const a = anchors[idA];
          const b = anchors[idB];
          expect(a, idA).toBeDefined();
          expect(b, idB).toBeDefined();
          if (!a || !b) continue;
          expect(dist3d(a.contact, b.contact), `${idA} vs ${idB}`).toBeGreaterThanOrEqual(minGap);
        }
      }
    };

    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_front,
      [
        'porch_table_water',
        'porch_table_juice',
        'porch_chair_empty_glass',
        'porch_chair_empty_glass_on_chair',
        'porch_side_table',
      ],
      0.16,
    );
    expect(FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_front['porch_chair_empty_glass_on_chair']?.contact.y).toBeCloseTo(
      0.52,
      3,
    );
    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_front,
      ['plant_big_planter', 'plant_small_pot_1', 'plant_small_pot_2', 'plant_window_box'],
      0.5,
    );
    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_front,
      ['porch_chair_kid', 'porch_chair_mama'],
      1.0,
    );
    expect(FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_front['porch_chair_mama']?.seatRoles).toContain('mamaSeatId');

    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_living,
      ['living_chair', 'living_sofa', 'living_empty_glass', 'living_laptop', 'living_paper'],
      0.39,
    );
    expect(FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_living['living_chair_seat']?.seatRoles).toEqual([
      'playerSeatId',
      'mamaSeatId',
    ]);
    expect(FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_living['living_papa_sofa_seat']?.seatRoles).toContain(
      'papaLivingSeatId',
    );

    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_kitchen,
      ['kitchen_spoon', 'kitchen_fork', 'kitchen_knife'],
      0.16,
    );
    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_kitchen,
      ['kitchen_rice', 'kitchen_milk', 'kitchen_beans', 'kitchen_chicken'],
      0.24,
    );
    expect(FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_kitchen['kitchen_abuela_seat']?.seatRoles).toContain(
      'abuelaKitchenSeated',
    );

    const bath = requireScene('family_house_bathroom');
    const sinkAnchor = requireAnchor(bath, 'bathroom_sink');
    expect(bath.spots['sink']?.position).toEqual(sinkAnchor.approach);
    expect(sinkAnchor.contact.y).toBeCloseTo(0.86, 3);
    assertDistinctContacts(
      FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_bathroom,
      ['bath_soap', 'bathroom_sink', 'bath_tooth', 'bath_comb', 'bath_towel_tissue'],
      0.2,
    );

    const patio = requireScene('family_house_patio');
    const bigBall = requireAnchor(patio, 'patio_ball_big');
    const smallBall = requireAnchor(patio, 'patio_ball_small');
    expect(patio.spots['patio_ball_small']?.position).toEqual(smallBall.approach);
    expect(dist2d(bigBall.contact, smallBall.contact)).toBeGreaterThanOrEqual(0.55);
    expect(smallBall.contact.y).toBeCloseTo(0.18, 3);
    const footprint = patio.obstacles.find((obstacle) => obstacle.id === smallBall.id);
    if (!footprint) throw new Error('Missing small ball footprint');
    expect((footprint.minX + footprint.maxX) / 2).toBeCloseTo(smallBall.contact.x);
    expect((footprint.minZ + footprint.maxZ) / 2).toBeCloseTo(smallBall.contact.z);

    const bedAnchor = FAMILY_HOUSE_INTERACTION_ANCHORS.family_house_bedroom['bedroom_bed'];
    expect(bedAnchor?.seatRoles).toContain('sleepBed');
    expect(bedAnchor?.contact.y).toBeCloseTo(0.79, 3);
  });

  it('fixes silver grandparent hair, grounding, animal scale order, and authored camera visibility', () => {
    const front = requireScene('family_house_front');
    const living = requireScene('family_house_living');
    const kitchen = requireScene('family_house_kitchen');
    const bedroom = requireScene('family_house_bedroom');
    const patio = requireScene('family_house_patio');

    expect(GRANDPARENT_HAIR_TOKEN_ID).toBe('hair_silver');
    expect(front.npcs.find((n) => n.id === 'abuela')?.hairTokenId).toBe('hair_silver');
    expect(kitchen.npcs.find((n) => n.id === 'abuela')?.hairTokenId).toBe('hair_silver');

    const frontTable = requireProp(front, 'front_bistro_table');
    const chair2 = requireProp(front, 'front_chair_2');
    expect(chair2.bounds3d.minX).toBeGreaterThan(frontTable.bounds3d.maxX);
    const frontCoqui = requireProp(front, 'decor_front_coqui');
    expect(frontCoqui.bounds3d.minY).toBeCloseTo(0.16, 3);
    expect(boxSize(frontCoqui.bounds3d)[1]).toBeLessThanOrEqual(0.1);

    const livingCat = requireProp(living, 'decor_living_cat');
    expect(livingCat.bounds3d.minY).toBe(0);
    expect(firstBlockingPropFromCamera(living, 'living_paper')).toBeNull();
    expect(firstBlockingPropFromCamera(living, 'living_laptop')).toBeNull();

    const tray = requireProp(kitchen, 'kitchen_fruit_tray');
    const cheese = requireProp(kitchen, 'kitchen_cheese');
    expect(cheese.bounds3d.minY).toBeCloseTo(tray.bounds3d.maxY, 3);
    const spoon = requireProp(kitchen, 'kitchen_spoon');
    const fork = requireProp(kitchen, 'kitchen_fork');
    const knife = requireProp(kitchen, 'kitchen_knife');
    expect(spoon.bounds3d.maxX).toBeLessThan(fork.bounds3d.minX);
    expect(fork.bounds3d.maxX).toBeLessThan(knife.bounds3d.minX);
    expect(firstBlockingPropFromCamera(kitchen, 'kitchen_beans')).toBeNull();
    expect(firstBlockingPropFromCamera(kitchen, 'kitchen_rice')).toBeNull();

    const bed = requireProp(bedroom, 'bedroom_bed_prop');
    expect(bed.bounds3d.maxY).toBeCloseTo(0.94, 3);

    const patioCoqui = requireProp(patio, 'decor_patio_coqui');
    const patioCat = requireProp(patio, 'decor_patio_cat');
    const patioDog = requireProp(patio, 'decor_patio_dog');
    expect(patioCoqui.bounds3d.minY).toBe(0);
    const coquiSize = boxSize(patioCoqui.bounds3d);
    const catSize = boxSize(patioCat.bounds3d);
    const dogSize = boxSize(patioDog.bounds3d);
    expect(coquiSize[1]).toBeLessThan(catSize[1]);
    expect(catSize[1]).toBeLessThan(dogSize[1]);
    expect(Math.max(...coquiSize)).toBeLessThan(Math.max(...catSize));
    expect(firstBlockingPropFromCamera(patio, 'patio_flower_prop')).toBeNull();
    expect(firstBlockingPropFromCamera(patio, 'patio_ball_big')).toBeNull();
  });

  it('keeps the avatar beyond the swinging door and Abuela inside the window', () => {
    const front = requireScene('family_house_front');
    const door = front.doorways.find((d) => d.id === 'door_to_living');
    if (!door) throw new Error('Missing front door');
    // Town Stage offsets the hinge by 4 cm. The outer leaf corner is
    // 1 m along the panel and 4 cm off its center line at every angle.
    const swingLimit = door.position.z + 0.04 + Math.hypot(1, 0.04);
    for (const point of [door.walkTo, door.arrival, requireAnchor(front, door.id).approach]) {
      expect(point.y).toBe(0.16);
      expect(point.z - AVATAR_RADIUS).toBeGreaterThan(swingLimit);
      expect(Math.abs(point.x) + AVATAR_RADIUS).toBeLessThan(0.78);
      expect(point.z + AVATAR_RADIUS).toBeLessThan(requireProp(front, 'front_porch_steps').bounds3d.minZ);
    }
    expect(pointBlocked(-0.5, -1, front.walkBounds, front.obstacles)).toBe(true);
    expect(front.npcs.find((npc) => npc.id === 'abuela')).toMatchObject({
      position: { x: -2.11, y: 0.16, z: -2.3 },
      walkTo: { x: -2.11, y: 0.16, z: -1.12 },
    });
  });

  it('separates the three drink targets on the table and leaves a clear porch aisle', () => {
    const front = requireScene('family_house_front');
    const table = requireProp(front, 'front_bistro_table');
    const glass = requireProp(front, 'front_drinking_glass');
    const juice = requireProp(front, 'front_juice');
    const water = requireProp(front, 'front_water');
    const [width, height, depth] = boxSize(glass.hitBox);
    expect(width).toBeCloseTo(0.16);
    expect(height).toBeCloseTo(0.22);
    expect(depth).toBeCloseTo(0.16);
    expect(juice.hitBox.maxX + 0.08).toBeLessThan(glass.hitBox.minX);
    expect(water.hitBox.maxZ + 0.08).toBeLessThan(glass.hitBox.minZ);
    expect(juice.hitBox.maxX + 0.08).toBeLessThan(water.hitBox.minX);
    for (const { hitBox } of [juice, glass, water]) {
      expect(hitBox.minY).toBeCloseTo(table.bounds3d.maxY);
      for (const x of [hitBox.minX, hitBox.maxX]) {
        for (const z of [hitBox.minZ, hitBox.maxZ]) {
          expect(Math.hypot(x - table.position.x, z - table.position.z)).toBeLessThan(0.49);
        }
      }
    }
    const chairs = [requireProp(front, 'front_chair_1'), requireProp(front, 'front_chair_2')];
    for (const prop of [table, juice, glass, water, ...chairs]) {
      const point = prop.walkTo;
      if (!point) throw new Error(`No approach for ${prop.id}`);
      expect(point.y).toBe(0.16);
      expect(point.z - AVATAR_RADIUS).toBeGreaterThan(table.bounds3d.maxZ);
      expect(point.z + AVATAR_RADIUS).toBeLessThan(-0.1);
    }
  });

  it('matches the porch and street plant targets to their distinct model heights', () => {
    const front = requireScene('family_house_front');
    for (const [id, height] of [
      ['decor_porch_plant', 1.28],
      ['decor_street_planter_l', 0.44],
      ['decor_street_planter_r', 0.44],
    ] as const) {
      const plant = requireProp(front, id);
      expect(plant.targetHeight).toBe(height);
      expect(boxSize(plant.hitBox)[1]).toBeCloseTo(height);
      expect(plant.beaconPos?.y).toBeCloseTo(plant.hitBox.maxY + 0.36);
    }
  });

  it('leaves the porch door and window clear of the house vocabulary target', () => {
    const front = requireScene('family_house_front');
    const house = requireProp(front, 'front_house_facade');
    const door = front.doorways.find((d) => d.id === 'door_to_living');
    if (!door) throw new Error('Missing front door');
    expect(house.hitBox.minY).toBeGreaterThan(door.hitBox.maxY);
    expect(house.hitBox.minY).toBeGreaterThan(requireProp(front, 'front_window').hitBox.maxY);
  });

  it('keeps item taps clear of the player hit proxy at the interaction point', () => {
    for (const roomId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = requireScene(roomId);
      for (const anchor of Object.values(scene.interactionAnchors ?? {})) {
        if (anchor.touchAreaId === null || anchor.kind === 'door' || anchor.kind === 'npc') continue;
        const prop = requireProp(scene, anchor.linkedPlacementId ?? '');
        if (!prop.interactive) continue;
        // Reserve at least a quarter of the sample grid for picking.
        expect(countUncoveredTaps(scene, anchor), `${roomId}.${anchor.id}`).toBeGreaterThanOrEqual(7);
      }
    }
  });

  it('keeps all Family House anchors visible on a 27-point grid with and without 1.3m player + held prop', () => {
    const lowNoPlayer: string[] = [];
    const lowWithPlayer: string[] = [];

    for (const roomId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = requireScene(roomId);
      const anchors = Object.values(scene.interactionAnchors ?? {});
      for (const anchor of anchors) {
        const res = measureAnchorCameraVisibility(scene, anchor);
        if (res.withoutPlayer / res.total < 0.5) {
          lowNoPlayer.push(`${roomId}.${anchor.id}: ${String(res.withoutPlayer)}/${String(res.total)}`);
        }
        if (res.withPlayer / res.total < 0.5) {
          lowWithPlayer.push(
            `${roomId}.${anchor.id}: ${String(res.withPlayer)}/${String(res.total)} (noPlayer ${String(res.withoutPlayer)}/${String(res.total)})`,
          );
        }
      }
    }

    expect(
      { lowNoPlayer, lowWithPlayer },
      `Low visibility anchors:\nNO_PLAYER:\n${lowNoPlayer.join('\n')}\nWITH_PLAYER:\n${lowWithPlayer.join('\n')}`,
    ).toEqual({ lowNoPlayer: [], lowWithPlayer: [] });

    const kitchen = requireScene('family_house_kitchen');
    const saltVis = measureAnchorCameraVisibility(kitchen, requireAnchor(kitchen, 'kitchen_salt'));
    expect(saltVis.withoutPlayer).toBeGreaterThanOrEqual(18);
    expect(saltVis.withPlayer).toBeGreaterThanOrEqual(18);
  });

  it('preserves SCENE_MODEL_INVENTORY counts, starter-only models, spatial validity, and mobile budgets', () => {
    for (const roomId of FAMILY_HOUSE_ROOM_IDS) {
      const scene = requireScene(roomId);
      expect(validateTownScene(scene).ok, `${roomId} descriptor invalid`).toBe(true);
      expect(validateSceneSpatialLayout(scene).ok, `${roomId} spatial invalid`).toBe(true);

      const budget = validateSceneAssetBudget(scene);
      expect(budget.ok, `${roomId} budget invalid: ${budget.issues.map((i) => i.message).join('; ')}`).toBe(true);
      expect(budget.report.totalVisibleTriangles).toBeLessThanOrEqual(MOBILE_SCENE_GUARDRAILS.maxVisibleTriangles);
      expect(budget.report.estimatedDrawCalls).toBeLessThanOrEqual(MOBILE_SCENE_GUARDRAILS.maxDrawCalls);
      for (const usage of budget.report.models) {
        expect(usage.pack, `${roomId} model ${usage.modelId}`).toBe('starter');
      }

      const actualModels: Record<string, number> = {};
      for (const prop of scene.props) {
        if (prop.modelId !== null) {
          actualModels[prop.modelId] = (actualModels[prop.modelId] ?? 0) + 1;
        }
      }
      for (const npc of scene.npcs) {
        actualModels[npc.bodyModelId] = (actualModels[npc.bodyModelId] ?? 0) + 1;
        if (npc.hairModelId !== null) {
          actualModels[npc.hairModelId] = (actualModels[npc.hairModelId] ?? 0) + 1;
        }
      }
      expect(actualModels).toEqual(SCENE_MODEL_INVENTORY[roomId]);
    }
  });

  it('binds front-porch table & planters as interactive 3D targets with unblocked tabletop props (#1834)', () => {
    const front = requireScene('family_house_front');
    const porchBindings: ReadonlyArray<{
      readonly propId: string;
      readonly anchorId: string;
      readonly touchAreaId: string;
      readonly itemId: string;
    }> = [
      {
        propId: 'front_bistro_table',
        anchorId: 'porch_side_table',
        touchAreaId: 'ta_fh_front_table',
        itemId: 'item_table',
      },
      {
        propId: 'decor_porch_plant',
        anchorId: 'plant_big_planter',
        touchAreaId: 'ta_fh_front_plant_big',
        itemId: 'item_flower',
      },
      {
        propId: 'decor_street_planter_l',
        anchorId: 'plant_small_pot_1',
        touchAreaId: 'ta_fh_front_plant_small_1',
        itemId: 'item_flower',
      },
      {
        propId: 'decor_street_planter_r',
        anchorId: 'plant_small_pot_2',
        touchAreaId: 'ta_fh_front_plant_small_2',
        itemId: 'item_flower',
      },
    ];

    const seenTouchAreas = new Set<string>();
    for (const binding of porchBindings) {
      const prop = requireProp(front, binding.propId);
      const anchor = requireAnchor(front, binding.anchorId);

      expect(prop.interactive, binding.propId).toBe(true);
      expect(prop.touchAreaId, binding.propId).toBe(binding.touchAreaId);
      expect(prop.itemId, binding.propId).toBe(binding.itemId);
      expect(seenTouchAreas.has(binding.touchAreaId), binding.touchAreaId).toBe(false);
      seenTouchAreas.add(binding.touchAreaId);

      if (prop.walkTo === null) {
        throw new Error(`Expected non-null walkTo for "${binding.propId}".`);
      }
      expect(pointBlocked(prop.walkTo.x, prop.walkTo.z, front.walkBounds, front.obstacles)).toBe(false);
      expect(
        findPath(
          { x: front.spawn.x, z: front.spawn.z },
          { x: prop.walkTo.x, z: prop.walkTo.z },
          front.walkBounds,
          front.obstacles,
        ).reachable,
      ).toBe(true);

      expect(anchor.kind).toBe('prop');
      expect(anchor.linkedPlacementId).toBe(binding.propId);
      expect(anchor.touchAreaId).toBe(binding.touchAreaId);
      expect(anchor.itemId).toBe(binding.itemId);
      expect(anchor.approach).toEqual(prop.walkTo);
      expect(anchor.facing).toEqual(prop.faceTarget);
    }

    for (const propId of ['front_juice', 'front_water', 'front_drinking_glass', 'front_bistro_table']) {
      expect(firstBlockingPropFromCamera(front, propId), propId).toBeNull();
    }
  });

  it('keeps all Q0-Q15 Family House quest targets grounded with reachable interaction anchors (#1834)', () => {
    const front = requireScene('family_house_front');
    const living = requireScene('family_house_living');
    const kitchen = requireScene('family_house_kitchen');
    const patio = requireScene('family_house_patio');
    const bathroom = requireScene('family_house_bathroom');
    const bedroom = requireScene('family_house_bedroom');

    const frontTableTopY = requireProp(front, 'front_bistro_table').bounds3d.maxY;
    const kitchenCounterTopY = requireProp(kitchen, 'kitchen_counter_main_support').bounds3d.maxY;
    const bathVanityTopY = requireProp(bathroom, 'bath_vanity_cabinet').bounds3d.maxY;

    const questTargets: ReadonlyArray<{
      readonly scene: TownSceneDescriptor;
      readonly anchorId: string;
      readonly expectedKind: 'door' | 'prop' | 'seat';
      readonly expectedMinY: number;
    }> = [
      { scene: front, anchorId: 'door_to_living', expectedKind: 'door', expectedMinY: 0.16 },
      { scene: front, anchorId: 'porch_shutters', expectedKind: 'prop', expectedMinY: 1.2 },
      { scene: front, anchorId: 'porch_side_table', expectedKind: 'prop', expectedMinY: 0.16 },
      { scene: front, anchorId: 'plant_big_planter', expectedKind: 'prop', expectedMinY: 0.16 },
      { scene: front, anchorId: 'plant_small_pot_1', expectedKind: 'prop', expectedMinY: 0 },
      { scene: front, anchorId: 'plant_small_pot_2', expectedKind: 'prop', expectedMinY: 0 },
      { scene: front, anchorId: 'porch_table_water', expectedKind: 'prop', expectedMinY: frontTableTopY },
      { scene: front, anchorId: 'porch_table_juice', expectedKind: 'prop', expectedMinY: frontTableTopY },
      { scene: front, anchorId: 'porch_chair_empty_glass', expectedKind: 'prop', expectedMinY: frontTableTopY },
      { scene: living, anchorId: 'living_sofa', expectedKind: 'seat', expectedMinY: 0 },
      { scene: living, anchorId: 'living_empty_glass', expectedKind: 'prop', expectedMinY: 0 },
      { scene: living, anchorId: 'living_table', expectedKind: 'prop', expectedMinY: 0 },
      { scene: living, anchorId: 'living_chair', expectedKind: 'prop', expectedMinY: 0 },
      { scene: kitchen, anchorId: 'kitchen_guineo', expectedKind: 'prop', expectedMinY: kitchenCounterTopY },
      { scene: kitchen, anchorId: 'kitchen_dining_table', expectedKind: 'prop', expectedMinY: 0 },
      { scene: patio, anchorId: 'patio_flowers', expectedKind: 'prop', expectedMinY: 0 },
      { scene: patio, anchorId: 'patio_ball_big', expectedKind: 'prop', expectedMinY: 0 },
      { scene: patio, anchorId: 'patio_ball_small', expectedKind: 'prop', expectedMinY: 0 },
      { scene: bathroom, anchorId: 'bathroom_sink', expectedKind: 'prop', expectedMinY: bathVanityTopY },
      { scene: bedroom, anchorId: 'bedroom_bed', expectedKind: 'seat', expectedMinY: 0 },
    ];

    for (const target of questTargets) {
      const anchor = requireAnchor(target.scene, target.anchorId);
      expect(anchor.kind, `${target.scene.id}.${target.anchorId}`).toBe(target.expectedKind);
      expect(anchor.linkedPlacementId, `${target.scene.id}.${target.anchorId}`).not.toBeNull();

      if (anchor.kind === 'door') {
        const door = target.scene.doorways.find((d) => d.id === anchor.linkedPlacementId);
        if (!door) throw new Error(`Missing door "${anchor.linkedPlacementId ?? 'null'}"`);
        expect(door.hitBox.minY).toBeGreaterThanOrEqual(0);
        expect(door.hitBox.minY).toBeCloseTo(target.expectedMinY, 3);
      } else {
        const prop = requireProp(target.scene, anchor.linkedPlacementId ?? '');
        expect(prop.bounds3d.minY, `${target.scene.id}.${target.anchorId} minY`).toBeGreaterThanOrEqual(0);
        expect(prop.bounds3d.minY, `${target.scene.id}.${target.anchorId} elevation`).toBeCloseTo(
          target.expectedMinY,
          3,
        );
      }

      expect(
        pointBlocked(anchor.approach.x, anchor.approach.z, target.scene.walkBounds, target.scene.obstacles),
        `${target.scene.id}.${target.anchorId} approach blocked`,
      ).toBe(false);
      expect(
        findPath(
          { x: target.scene.spawn.x, z: target.scene.spawn.z },
          { x: anchor.approach.x, z: anchor.approach.z },
          target.scene.walkBounds,
          target.scene.obstacles,
        ).reachable,
        `${target.scene.id}.${target.anchorId} unreachable`,
      ).toBe(true);
    }
  });
});
