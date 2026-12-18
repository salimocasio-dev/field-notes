import { createTownModule } from '@coqui/feature-town';
import { stageExamRoute, type TownStageAssetResolver } from '@coqui/contracts';
import { resolveCharacterBodyModelId, resolveCharacterHairModelId } from '@coqui/town-stage';

import { isAppRoute, type AppModule } from '../types.ts';

/**
 * The Town's resolver with a saved look's body and hair IDs turned into the models the pack ships,
 * the same mapping the stage uses. Every other ID, and an ID already mapped, is unchanged.
 */
export function characterModelAssets(assets: TownStageAssetResolver): TownStageAssetResolver {
  return (assetId) => assets(shippedModelId(assetId));
}

function shippedModelId(assetId: string): string {
  if (assetId.startsWith('body_')) return resolveCharacterBodyModelId(assetId) ?? assetId;
  if (assetId.startsWith('hair_')) return resolveCharacterHairModelId(assetId) ?? assetId;
  return assetId;
}

/** The Town: the home, the map and every place. Its tab bar shows. */
export const townModule: AppModule = {
  id: 'town',
  chrome: 'tabBar',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'placeRoute':
        return true;
      case 'tabRoute':
        return route.tab === 'town' || route.tab === 'map';
      case 'storyRoute':
      case 'reviewRoute':
      case 'levelCheckRoute':
      case 'bookRoute':
      case 'callRoute':
      case 'voiceTestRoute':
      case 'languagesRoute':
      case 'plansRoute':
      case 'importRoute':
      case 'addWordRoute':
      case 'videosRoute':
      case 'videoRoute':
      case 'playlistRoute':
      case 'stageExamRoute':
        return false;
    }
  },
  load({ run, navigator }) {
    return createTownModule({
      pack: run.extras.townPack,
      assets: characterModelAssets(run.extras.stageAssets),
      // The same test the stage gets: the build's own models or the installed pack's. Without models the creator draws the plain figure and asks for no file.
      previewModels: __COQUI_MODELS__ || run.extras.installedModels,
      onStartStageExam: () => {
        navigator.go(stageExamRoute('a1'));
      },
    })
      .load()
      .then(({ Screen }) => ({
        Screen: ({ route }) => (isAppRoute(route) ? <Screen route={route} /> : null),
      }));
  },
};
