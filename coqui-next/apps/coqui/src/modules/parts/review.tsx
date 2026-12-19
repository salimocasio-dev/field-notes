import { CoquiProvider } from '@coqui/wiring';

import { isAppRoute, type AppModule } from '../types.ts';

/** Repaso: no tab. */
export const reviewModule: AppModule = {
  id: 'review',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'reviewRoute':
        return true;
      case 'storyRoute':
      case 'levelCheckRoute':
      case 'bookRoute':
      case 'callRoute':
      case 'voiceTestRoute':
      case 'tabRoute':
      case 'languagesRoute':
      case 'plansRoute':
      case 'importRoute':
      case 'addWordRoute':
      case 'placeRoute':
      case 'videosRoute':
      case 'videoRoute':
      case 'playlistRoute':
      case 'stageExamRoute':
        return false;
    }
  },
  async load({ run }) {
    const { Screen } = await import('@coqui/feature-review');
    // Repaso keeps its settings in the app's key-value store; the Flutter app gave it the space
    // `review`, and a learner's saved ones are there.
    const services = { ...run.services, keyValueStore: run.extras.storageSpace('review') };
    return {
      Screen: ({ route }) =>
        isAppRoute(route) ? (
          <CoquiProvider services={services}>
            <Screen route={route} />
          </CoquiProvider>
        ) : null,
    };
  },
};
