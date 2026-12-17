import type { TownRoomLayout } from '@coqui/contracts';
import type { SceneInteractionAnchor, TownSceneDescriptor } from '../types.ts';
import {
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildFamilyHouseLivingScene,
} from './family-house-a.ts';
import {
  buildFamilyHouseBathroomScene,
  buildFamilyHouseBedroomScene,
  buildFamilyHousePatioScene,
} from './family-house-b.ts';
import { GRANDPARENT_HAIR_TOKEN_ID } from './family-house-shared.ts';

export const FAMILY_HOUSE_ROOM_IDS = [
  'family_house_front',
  'family_house_living',
  'family_house_kitchen',
  'family_house_bedroom',
  'family_house_bathroom',
  'family_house_patio',
] as const;

export type FamilyHouseRoomId = (typeof FAMILY_HOUSE_ROOM_IDS)[number];

export function buildFamilyHouseRoomScene(
  roomId: string,
  layout?: TownRoomLayout,
): TownSceneDescriptor | null {
  switch (roomId) {
    case 'family_house_front':
      return buildFamilyHouseFrontScene(layout);
    case 'family_house_living':
      return buildFamilyHouseLivingScene(layout);
    case 'family_house_kitchen':
      return buildFamilyHouseKitchenScene(layout);
    case 'family_house_bedroom':
      return buildFamilyHouseBedroomScene(layout);
    case 'family_house_bathroom':
      return buildFamilyHouseBathroomScene(layout);
    case 'family_house_patio':
      return buildFamilyHousePatioScene(layout);
    default:
      return null;
  }
}

export const FAMILY_HOUSE_INTERACTION_ANCHORS: Readonly<
  Record<FamilyHouseRoomId, Readonly<Record<string, SceneInteractionAnchor>>>
> = {
  family_house_front: buildFamilyHouseFrontScene().interactionAnchors ?? {},
  family_house_living: buildFamilyHouseLivingScene().interactionAnchors ?? {},
  family_house_kitchen: buildFamilyHouseKitchenScene().interactionAnchors ?? {},
  family_house_bedroom: buildFamilyHouseBedroomScene().interactionAnchors ?? {},
  family_house_bathroom: buildFamilyHouseBathroomScene().interactionAnchors ?? {},
  family_house_patio: buildFamilyHousePatioScene().interactionAnchors ?? {},
};

export function getSceneInteractionAnchor(
  scene: TownSceneDescriptor,
  anchorId: string,
): SceneInteractionAnchor | null {
  return scene.interactionAnchors?.[anchorId] ?? null;
}

export function getFamilyHouseInteractionAnchor(
  roomId: string,
  anchorId: string,
  layout?: TownRoomLayout,
): SceneInteractionAnchor | null {
  if (layout === undefined && Object.hasOwn(FAMILY_HOUSE_INTERACTION_ANCHORS, roomId)) {
    return (
      FAMILY_HOUSE_INTERACTION_ANCHORS[roomId as FamilyHouseRoomId][anchorId] ?? null
    );
  }
  const scene = buildFamilyHouseRoomScene(roomId, layout);
  return scene === null ? null : getSceneInteractionAnchor(scene, anchorId);
}

export {
  buildFamilyHouseBathroomScene,
  buildFamilyHouseBedroomScene,
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildFamilyHouseLivingScene,
  buildFamilyHousePatioScene,
  GRANDPARENT_HAIR_TOKEN_ID,
};
