import type { TownRoomLayout } from '@coqui/contracts';
import type { TownSceneDescriptor } from '../types.ts';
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

export const FAMILY_HOUSE_ROOM_IDS = [
  'family_house_front',
  'family_house_living',
  'family_house_kitchen',
  'family_house_bedroom',
  'family_house_bathroom',
  'family_house_patio',
] as const;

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

export {
  buildFamilyHouseBathroomScene,
  buildFamilyHouseBedroomScene,
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildFamilyHouseLivingScene,
  buildFamilyHousePatioScene,
};
