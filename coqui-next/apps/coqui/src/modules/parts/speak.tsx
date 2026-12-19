import { HOME_ROUTE } from '../../nav/routes.ts';
import { MissingPart } from '../../shell/states.tsx';
import { isAppRoute, type AppModule } from '../types.ts';

/** Hablar: the tab `speak`, a call and the voice test. */
export const speakModule: AppModule = {
  id: 'speak',
  layout: { bleed: true },
  owns(route) {
    switch (route.type) {
      case 'tabRoute':
        return route.tab === 'speak';
      case 'callRoute':
      case 'voiceTestRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
      case 'levelCheckRoute':
      case 'bookRoute':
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
  async load({ run, navigator }) {
    const { createSpeakingModule } = await import('@coqui/feature-speaking');
    const { callSession, storageSpace, voiceTest } = run.extras;
    const { Screen: Speaking } = await createSpeakingModule({
      callSession,
      speakStorage: storageSpace('speak'),
      voiceTestStorage: storageSpace('hablaprueba'),
      ...(voiceTest === null ? {} : { voiceTest }),
      shortCallsEnabled: true,
    }).load();
    const { language } = run.services;
    return {
      Screen: ({ route }) => {
        if (!isAppRoute(route)) return null;
        // The voice test's file could not be read: its address shows the missing part, not a crash.
        if (route.type === 'voiceTestRoute' && voiceTest === null) {
          const names: Readonly<Record<string, string | undefined>> = language.tabNames;
          const named = names['speak'];
          return (
            <MissingPart
              title={named ?? language.englishName}
              lang={language.code}
              dir={language.direction}
              script={language.script}
              onHome={() => {
                navigator.go(HOME_ROUTE);
              }}
            />
          );
        }
        return <Speaking route={route} />;
      },
    };
  },
};
