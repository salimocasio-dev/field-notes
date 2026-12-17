import { isAppRoute, type AppModule } from '../types.ts';

/** Palabras: the tab `words` and adding a word. */
export const wordsModule: AppModule = {
  id: 'words',
  owns(route) {
    switch (route.type) {
      case 'tabRoute':
        return route.tab === 'words';
      case 'addWordRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
      case 'levelCheckRoute':
      case 'bookRoute':
      case 'callRoute':
      case 'voiceTestRoute':
      case 'languagesRoute':
      case 'plansRoute':
      case 'importRoute':
      case 'placeRoute':
      case 'videosRoute':
      case 'videoRoute':
      case 'playlistRoute':
      case 'stageExamRoute':
        return false;
    }
  },
  async load({ host }) {
    const { WordsScreen } = await import('@coqui/feature-words');
    // app.dart: a word picture is `libros/<path>` in the course's own folder.
    const imageUrl = (path: string): string => new URL(`historia/libros/${path}`, host.base).href;
    return {
      Screen: ({ route }) =>
        isAppRoute(route) ? <WordsScreen route={route} imageUrl={imageUrl} /> : null,
    };
  },
};
