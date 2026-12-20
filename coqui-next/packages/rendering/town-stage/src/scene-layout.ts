import {
  SPOT_RESOURCE_CATALOG_VERSION,
  TOWN_SPOT_POSTURES,
  type SpotResource,
  type SpotResourceCatalog,
  type TownPoint,
  type TownSpotPosture,
} from '@coqui/contracts';
import { layoutPointToWorldUnclamped, worldPointToLayout } from './scenes/helpers.ts';
import {
  AMBIENT_VERBS,
  type AmbientVerb,
  type SceneSmartSpot,
  type SceneStandSpot,
  type TownSceneDescriptor,
} from './scenes/types.ts';

/**
 * The stage's places, by symbol, in layout units. The Town feature names places only by the ids
 * the stage publishes here (stand spots, anchors, npc figures, props, doorways) and gets back the
 * layout points it puts in a snapshot or a `walkTo`; it never maps layout to scene metres itself.
 * Every query takes the room's scene as the stage gives it (`getTownScene`), or null for none.
 */

/** A stand spot as the feature sees it: where it is, and where the learner reaches it from. */
export interface SceneStandSpotView {
  readonly id: string;
  readonly point: TownPoint;
  /** The stand spot the learner stands on to reach whoever is here; null when none of its own. */
  readonly reachSpotId: string | null;
  readonly reach: TownPoint | null;
}

/** How near a person is to a stand spot to be standing at it, in scene metres. */
const AT_STAND_REACH = 0.05;

function standSpotOf(room: TownSceneDescriptor, spotId: string): SceneStandSpot | null {
  const spots = room.standSpots;
  return spots !== undefined && Object.hasOwn(spots, spotId) ? (spots[spotId] ?? null) : null;
}

function viewOf(room: TownSceneDescriptor, spot: SceneStandSpot): SceneStandSpotView {
  const reach = spot.reachSpotId === undefined ? null : standSpotOf(room, spot.reachSpotId);
  return {
    id: spot.id,
    point: spot.layoutPoint,
    reachSpotId: reach?.id ?? null,
    reach: reach?.layoutPoint ?? null,
  };
}

/** The ids of the stand spots a room publishes, people's places first. */
export function sceneStandSpotIds(room: TownSceneDescriptor | null): readonly string[] {
  const spots = room?.standSpots;
  if (spots === undefined) return [];
  const reached = new Set(Object.values(spots).flatMap((spot) => spot.reachSpotId ?? []));
  return Object.keys(spots).filter((id) => !reached.has(id));
}

/** A published stand spot of the room; null when the room has none by that id. */
export function sceneStandSpot(room: TownSceneDescriptor | null, spotId: string): SceneStandSpotView | null {
  const spot = room === null ? null : standSpotOf(room, spotId);
  return room === null || spot === null ? null : viewOf(room, spot);
}

/** The person's stand spot that `point` is on, if any. */
export function sceneStandSpotAt(room: TownSceneDescriptor | null, point: TownPoint): SceneStandSpotView | null {
  if (room?.standSpots === undefined) return null;
  const at = layoutPointToWorldUnclamped(room.floorSpace, point);
  for (const id of sceneStandSpotIds(room)) {
    const spot = standSpotOf(room, id);
    if (spot !== null && Math.hypot(spot.position.x - at.x, spot.position.z - at.z) <= AT_STAND_REACH) {
      return viewOf(room, spot);
    }
  }
  return null;
}

/** Where the learner first stands in the room, `besideMetres` to its right. */
export function sceneSpawnPoint(room: TownSceneDescriptor | null, besideMetres = 0): TownPoint | null {
  if (room === null) return null;
  return worldPointToLayout(room.floorSpace, { x: room.spawn.x + besideMetres, z: room.spawn.z });
}

/** Part of an interaction anchor: what is touched, where it is reached from, what is faced. */
export type SceneAnchorPart = 'contact' | 'approach' | 'facing';

/** A part of one of the room's interaction anchors; null when the room has no such anchor. */
export function sceneAnchorPoint(
  room: TownSceneDescriptor | null,
  anchorId: string,
  part: SceneAnchorPart = 'contact',
): TownPoint | null {
  const anchors = room?.interactionAnchors;
  const anchor = anchors !== undefined && Object.hasOwn(anchors, anchorId) ? anchors[anchorId] : undefined;
  return room === null || anchor === undefined ? null : worldPointToLayout(room.floorSpace, anchor[part]);
}

/** Where the room's own figure of an npc stands, found by npc id or the figure's id. */
export function sceneNpcPoint(room: TownSceneDescriptor | null, npcId: string): TownPoint | null {
  const npc = room?.npcs.find((entry) => entry.npcId === npcId) ?? room?.npcs.find((e) => e.id === npcId);
  return room === null || npc === undefined ? null : worldPointToLayout(room.floorSpace, npc.position);
}

/** Where one of the room's props stands, `besideMetres` to its right. */
export function scenePropPoint(room: TownSceneDescriptor | null, propId: string, besideMetres = 0): TownPoint | null {
  const prop = room?.props.find((entry) => entry.id === propId);
  if (room === null || prop === undefined) return null;
  return worldPointToLayout(room.floorSpace, { x: prop.position.x + besideMetres, z: prop.position.z });
}

/** The floor distance between two layout points of the room, in scene metres. */
export function layoutFloorDistance(room: TownSceneDescriptor | null, a: TownPoint, b: TownPoint): number {
  if (room === null) return Math.hypot(a.x - b.x, a.y - b.y);
  const from = layoutPointToWorldUnclamped(room.floorSpace, a);
  const to = layoutPointToWorldUnclamped(room.floorSpace, b);
  return Math.hypot(from.x - to.x, from.z - to.z);
}

/**
 * The snapshot heading (radians) of someone at `from` looking at `to`: the stage's own `turnTo`
 * yaw (`atan2(dx, dz)` in scene metres) turned back into a heading, so a snapshot carrying it
 * leaves the actor facing the same way. Null when the two points are too close to tell.
 */
export function layoutHeadingToward(room: TownSceneDescriptor | null, from: TownPoint, to: TownPoint): number | null {
  if (room === null) return null;
  const a = layoutPointToWorldUnclamped(room.floorSpace, from);
  const b = layoutPointToWorldUnclamped(room.floorSpace, to);
  const dx = b.x - a.x;
  const dz = b.z - a.z;
  if (Math.hypot(dx, dz) <= 0.02) return null;
  return Math.atan2(dx, dz) - Math.PI / 2;
}

/**
 * Whether a layout point is on the floor people walk on. Someone off it (Abuela in the window
 * alcove, inside the house) has no way across it. True for a room the stage does not know.
 */
export function layoutOnWalkFloor(room: TownSceneDescriptor | null, point: TownPoint): boolean {
  if (room === null) return true;
  const at = layoutPointToWorldUnclamped(room.floorSpace, point);
  const { minX, maxX, minZ, maxZ } = room.walkBounds;
  return at.x >= minX && at.x <= maxX && at.z >= minZ && at.z <= maxZ;
}

/** A Smart Spot as the feature sees it: what it is and what it affords, with no scene metres. */
export interface SceneSmartSpotView {
  readonly id: string;
  readonly resourceId: string;
  readonly point: TownPoint;
  readonly posture: TownSpotPosture;
  readonly capacity: number;
  readonly verbs: readonly AmbientVerb[];
}

function smartSpotsOf(room: TownSceneDescriptor | null): readonly SceneSmartSpot[] {
  const spots = room?.smartSpots;
  return spots === undefined ? [] : Object.values(spots);
}

/** The ids of the Smart Spots a room publishes, sorted. */
export function sceneSmartSpotIds(room: TownSceneDescriptor | null): readonly string[] {
  return smartSpotsOf(room).map((spot) => spot.id).sort();
}

/** A published Smart Spot of the room; null when the room has none by that id. */
export function sceneSmartSpot(room: TownSceneDescriptor | null, spotId: string): SceneSmartSpotView | null {
  const spots = room?.smartSpots;
  const spot = spots !== undefined && Object.hasOwn(spots, spotId) ? spots[spotId] : undefined;
  if (spot === undefined) return null;
  const { id, resourceId, layoutPoint, posture, capacity, verbs } = spot;
  return { id, resourceId, point: layoutPoint, posture, capacity, verbs };
}

/**
 * The room's Smart Spot resources, coordinate-free: one resource per `resourceId` (sorted), its
 * `spotIds` sorted, its postures and verbs unique and in the contract's order.
 */
export function sceneSmartSpotCatalog(room: TownSceneDescriptor): SpotResourceCatalog {
  const byResource = new Map<string, SceneSmartSpot[]>();
  for (const spot of smartSpotsOf(room)) {
    byResource.set(spot.resourceId, [...(byResource.get(spot.resourceId) ?? []), spot]);
  }
  const resources: SpotResource[] = [...byResource.entries()]
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([resourceId, spots]) => ({
      resourceId,
      spotIds: spots.map((spot) => spot.id).sort(),
      capacity: spots[0]?.capacity ?? 1,
      postures: TOWN_SPOT_POSTURES.filter((posture) => spots.some((spot) => spot.posture === posture)),
      verbs: AMBIENT_VERBS.filter((verb) => spots.some((spot) => spot.verbs.includes(verb))),
    }));
  return { version: SPOT_RESOURCE_CATALOG_VERSION, roomId: room.id, resources };
}
