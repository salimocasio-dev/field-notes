import type { CheckRoute } from '@coqui/feature-check';

import type { AppModule } from '../types.ts';

/** The level check and the stage exams: no tab. */
export const checkModule: AppModule = {
  id: 'check',
  chrome: 'full',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'levelCheckRoute':
      case 'stageExamRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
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
        return false;
    }
  },
  async load({ run, host }) {
    const { createCheckModule } = await import('@coqui/feature-check');
    const { check, storageSpace, townPack } = run.extras;
    const { Screen } = await createCheckModule({
      levelCheck: check.levelCheck,
      // The exam as its loader read it: a sitting needs every clip it names recorded.
      stageExam: check.stageExam,
      ...(check.levelSoundTestClipId === null ? {} : { levelSoundTestClipId: check.levelSoundTestClipId }),
      ...(check.stageSoundTestClipId === null ? {} : { stageSoundTestClipId: check.stageSoundTestClipId }),
      pictureUrl: (path) => new URL(`historia/libros/${path}`, host.base).href,
      storage: storageSpace('feature_check'),
      townPack,
    }).load();
    // The check part knows the A1 exam alone; any other stage shows its "not ready" page.
    return { Screen: ({ route }) => <Screen route={route as CheckRoute} /> };
  },
};
