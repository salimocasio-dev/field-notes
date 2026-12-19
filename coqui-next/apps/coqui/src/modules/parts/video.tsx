import { isAppRoute, type AppModule } from '../types.ts';

/** Videos: no tab. */
export const videoModule: AppModule = {
  id: 'video',
  chrome: 'full',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'videosRoute':
      case 'videoRoute':
      case 'playlistRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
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
      case 'stageExamRoute':
        return false;
    }
  },
  async load({ run, host }) {
    const { createVideoModule } = await import('@coqui/feature-video');
    const nativeBridge = host.createYouTubeBridge?.();
    const { Screen } = await createVideoModule({
      // No caption proxy: this app has none.
      captionProxyUrl: '',
      ...(nativeBridge === undefined ? {} : { nativeBridge }),
    }).load();
    return {
      Screen: ({ route }) =>
        isAppRoute(route) ? <Screen route={route} services={run.services} /> : null,
    };
  },
};
