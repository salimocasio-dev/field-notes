import { createProfileModule } from '@coqui/feature-profile';

import { isAppRoute, type AppModule } from '../types.ts';

/** Me: the tab `me`, the languages and the plans. */
export const meModule: AppModule = {
  id: 'me',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'tabRoute':
        return route.tab === 'me';
      case 'languagesRoute':
      case 'plansRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
      case 'levelCheckRoute':
      case 'bookRoute':
      case 'callRoute':
      case 'voiceTestRoute':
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
    const { services, extras } = run;
    const { Screen } = await createProfileModule({
      progressStores: extras.progressStores,
      availableCourses: extras.availableCourses,
      townPack: extras.townPack,
      progressBackup: extras.progressBackup,
      backupFileSaver: extras.backupFileSaver,
      backupFilePicker: extras.backupFilePicker,
      storageSpace: extras.storageSpace,
      dictionaryExport: extras.dictionaryExport,
      // Never the backup's saver: a dictionary keeps its own name and type, or is not saved.
      ...(extras.dictionaryFileSaver === null ? {} : { dictionaryFileSaver: extras.dictionaryFileSaver }),
      offlinePacks: extras.media,
      licenseNotices: extras.licenseNotices,
      // Level check recordings missing: the profile hides the row, as the check part would have nothing to run.
      levelCheckAvailable: extras.check.levelCheck !== null,
    }).load();
    return {
      Screen: ({ route }) => (isAppRoute(route) ? <Screen route={route} services={services} /> : null),
    };
  },
};
