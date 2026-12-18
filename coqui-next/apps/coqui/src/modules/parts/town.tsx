import { createTownModule } from '@coqui/feature-town';
import { stageExamRoute } from '@coqui/contracts';

import { isAppRoute, type AppModule } from '../types.ts';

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
      assets: run.extras.stageAssets,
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
