import type {
  TownPoint,
  TownStageActorView,
  TownStageDoorwayView,
  TownStageItemView,
  TownStageSnapshot,
} from '@coqui/contracts';
import { layoutPointToWorld, worldPointToLayout } from './scenes/helpers.ts';
import type { StageSceneDescriptor, StageVec3 } from './types.ts';

/**
 * Places a snapshot names by symbol, resolved on the scene the stage draws. A `spotId` is a stand
 * spot the scene publishes (or one of its layout spots), an `anchorId` an npc figure of the scene
 * (for an actor) or an interaction anchor's contact point (for an item). A symbol the scene does
 * not know leaves the view's `position` as it is: that is the fallback the contract asks for.
 */

/** The layout point of a published spot of the scene: stand spots, then Smart Spots, then layout spots. */
export function sceneSpotLayoutPoint(
  descriptor: StageSceneDescriptor | null,
  spotId: string | undefined,
): TownPoint | null {
  if (descriptor === null || spotId === undefined) return null;
  const { standSpots, smartSpots, spots } = descriptor;
  if (standSpots !== undefined && Object.hasOwn(standSpots, spotId)) {
    return standSpots[spotId]?.layoutPoint ?? null;
  }
  if (smartSpots !== undefined && Object.hasOwn(smartSpots, spotId)) {
    return smartSpots[spotId]?.layoutPoint ?? null;
  }
  return Object.hasOwn(spots, spotId) ? (spots[spotId]?.layoutPoint ?? null) : null;
}

function actorAnchorPoint(descriptor: StageSceneDescriptor, anchorId: string): TownPoint | null {
  const npc = descriptor.npcs.find((entry) => entry.id === anchorId) ??
    descriptor.npcs.find((entry) => entry.npcId === anchorId);
  return npc === undefined ? null : worldPointToLayout(descriptor.floorSpace, npc.position);
}

function itemAnchorPoint(descriptor: StageSceneDescriptor, anchorId: string): TownPoint | null {
  const anchors = descriptor.interactionAnchors;
  const anchor = anchors !== undefined && Object.hasOwn(anchors, anchorId) ? anchors[anchorId] : undefined;
  return anchor === undefined ? null : worldPointToLayout(descriptor.floorSpace, anchor.contact);
}

function same(a: TownPoint | null, b: TownPoint | null): boolean {
  return a === b || (a !== null && b !== null && a.x === b.x && a.y === b.y);
}

function resolveActor(actor: TownStageActorView, descriptor: StageSceneDescriptor): TownStageActorView {
  const at = sceneSpotLayoutPoint(descriptor, actor.spotId) ??
    (actor.anchorId === undefined ? null : actorAnchorPoint(descriptor, actor.anchorId));
  return at === null || same(at, actor.position) ? actor : { ...actor, position: at };
}

function resolveItem(item: TownStageItemView, descriptor: StageSceneDescriptor): TownStageItemView {
  const at = sceneSpotLayoutPoint(descriptor, item.spotId) ??
    (item.anchorId === undefined ? null : itemAnchorPoint(descriptor, item.anchorId));
  return at === null || same(at, item.position) ? item : { ...item, position: at };
}

/** The snapshot with every actor and item that names a known symbol placed at it. */
export function resolveSnapshotSymbols(
  snapshot: TownStageSnapshot,
  descriptor: StageSceneDescriptor | null,
): TownStageSnapshot {
  if (descriptor === null || descriptor.id !== snapshot.sceneId) return snapshot;
  const actors = snapshot.actors.map((actor) => resolveActor(actor, descriptor));
  const items = snapshot.items.map((item) => resolveItem(item, descriptor));
  const changed = actors.some((actor, i) => actor !== snapshot.actors[i]) ||
    items.some((item, i) => item !== snapshot.items[i]);
  return changed ? { ...snapshot, actors, items } : snapshot;
}

/** Where a `walkTo` goes: its published spot when the scene knows it, else its `to`. */
export function resolveWalkDestination(
  descriptor: StageSceneDescriptor | null,
  to: TownPoint,
  spotId: string | undefined,
): TownPoint {
  return sceneSpotLayoutPoint(descriptor, spotId) ?? to;
}

/**
 * The doorways as the snapshot wants them drawn: its `doorways`, with each `apertures` entry for
 * a doorway of the scene laid over (an aperture wins), and a locked aperture drawn shut.
 */
export function apertureDoorwayViews(
  snapshot: TownStageSnapshot,
  doorwayIds: ReadonlySet<string>,
): readonly TownStageDoorwayView[] {
  const apertures = snapshot.apertures;
  if (apertures === undefined || apertures.length === 0) return snapshot.doorways;
  const byId = new Map(snapshot.doorways.map((view) => [view.id, view]));
  for (const aperture of apertures) {
    if (!doorwayIds.has(aperture.id)) continue;
    byId.set(aperture.id, {
      id: aperture.id,
      open: aperture.open && aperture.locked !== true,
      highlighted: aperture.highlighted,
    });
  }
  return [...byId.values()];
}

function sceneSpotWorldPosition(
  descriptor: StageSceneDescriptor,
  spotId: string | undefined,
  getFloorY: (x: number, z: number) => number,
): StageVec3 | null {
  if (spotId === undefined) return null;
  const { standSpots, smartSpots, spots } = descriptor;
  const spot = (standSpots !== undefined && Object.hasOwn(standSpots, spotId) ? standSpots[spotId] : undefined) ??
    (smartSpots !== undefined && Object.hasOwn(smartSpots, spotId) ? smartSpots[spotId] : undefined) ??
    (Object.hasOwn(spots, spotId) ? spots[spotId] : undefined);
  if (spot === undefined) return null;
  const { x, y, z } = spot.position;
  return { x, y: Number.isFinite(y) ? y : getFloorY(x, z), z };
}

function itemAnchorWorldPosition(
  descriptor: StageSceneDescriptor,
  anchorId: string | undefined,
): StageVec3 | null {
  if (anchorId === undefined) return null;
  const anchors = descriptor.interactionAnchors;
  const anchor = anchors !== undefined && Object.hasOwn(anchors, anchorId) ? anchors[anchorId] : undefined;
  if (anchor === undefined) return null;
  return { x: anchor.contact.x, y: anchor.contact.y, z: anchor.contact.z };
}

/**
 * Resolves an item's explicit symbolic placement (`spotId`, then `anchorId`) directly in 3D so
 * elevated contact surfaces (tables, chairs) keep their authored Y height.
 */
export function resolveItemExplicitWorldPosition(
  item: TownStageItemView,
  descriptor: StageSceneDescriptor,
  getFloorY: (x: number, z: number) => number,
): StageVec3 | null {
  return sceneSpotWorldPosition(descriptor, item.spotId, getFloorY) ??
    itemAnchorWorldPosition(descriptor, item.anchorId);
}

/**
 * Full 3D placement for a dynamic item: explicit symbol (`spotId` -> `anchorId`) wins first, then
 * an explicit 2D `position`, and only when none of those is provided does it fall back to the
 * interaction anchor named by `item.id`.
 */
export function resolveItemWorldPosition(
  item: TownStageItemView,
  descriptor: StageSceneDescriptor,
  getFloorY: (x: number, z: number) => number,
): StageVec3 | null {
  const explicit = resolveItemExplicitWorldPosition(item, descriptor, getFloorY);
  if (explicit !== null) return explicit;
  if (item.position !== null) {
    const worldXZ = layoutPointToWorld(descriptor.floorSpace, item.position, 0);
    return { x: worldXZ.x, y: getFloorY(worldXZ.x, worldXZ.z), z: worldXZ.z };
  }
  return itemAnchorWorldPosition(descriptor, item.id);
}

/**
 * Whether the snapshot opens the scene's shuttered window: true or false when it sends an
 * aperture for one, null when it leaves the shutters to the stage (they open for whoever stands
 * in the window).
 */
export function shutterApertureOpen(
  snapshot: TownStageSnapshot,
  descriptor: StageSceneDescriptor | null,
): boolean | null {
  const ids = descriptor?.shutterApertureIds;
  if (ids === undefined || snapshot.apertures === undefined) return null;
  const aperture = snapshot.apertures.find((entry) => ids.includes(entry.id));
  return aperture === undefined ? null : aperture.open && aperture.locked !== true;
}

/** Whether the snapshot highlights the scene's shuttered window via `apertures`. */
export function shutterApertureHighlighted(
  snapshot: TownStageSnapshot,
  descriptor: StageSceneDescriptor | null,
): boolean {
  const ids = descriptor?.shutterApertureIds;
  if (ids === undefined || snapshot.apertures === undefined) return false;
  return snapshot.apertures.some((entry) => ids.includes(entry.id) && entry.highlighted);
}
