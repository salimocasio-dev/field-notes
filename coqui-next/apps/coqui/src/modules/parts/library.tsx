import type { VideoShelfSource } from '@coqui/contracts';
import type { LibraryExtraServices } from '@coqui/feature-library';

import { isAppRoute, type AppModule } from '../types.ts';

type LibraryVideoShelf = NonNullable<LibraryExtraServices['videoShelf']>;

/**
 * Biblioteca's own shelf type has no `undefined` in its optional fields, where the shared one has:
 * the same cards, with the fields that are not there left out.
 */
function forLibrary(source: VideoShelfSource): LibraryVideoShelf {
  return {
    get shelf() {
      const { cards, hasSaved } = source.shelf;
      return {
        hasSaved,
        cards: cards.map(
          (card) =>
            Object.fromEntries(
              Object.entries(card).filter(([, value]) => value !== undefined),
            ) as unknown as LibraryVideoShelf['shelf']['cards'][number],
        ),
      };
    },
    changes: source.changes,
  };
}

/** Biblioteca: the tab `library`, a book and the import. */
export const libraryModule: AppModule = {
  id: 'library',
  // Biblioteca leaves no room for the tab bar and no side margins of its own.
  layout: { aboveBar: true, sideMargins: true },
  owns(route) {
    switch (route.type) {
      case 'tabRoute':
        return route.tab === 'library';
      case 'bookRoute':
      case 'importRoute':
        return true;
      case 'storyRoute':
      case 'reviewRoute':
      case 'levelCheckRoute':
      case 'callRoute':
      case 'voiceTestRoute':
      case 'languagesRoute':
      case 'plansRoute':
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
    const { LibraryScreen } = await import('@coqui/feature-library');
    const { services, extras: app } = run;
    // What Biblioteca can do beyond the course: only what the app really has. It has no page
    // scanner, no share inbox and no document worker of its own.
    const extras: LibraryExtraServices = {
      storageSpace: app.storageSpace,
      webPageFetcher: services.webPageFetcher ?? null,
      videoShelf: services.videoShelf === undefined ? null : forLibrary(services.videoShelf),
      filePicker: services.filePicker ?? null,
    };
    return {
      Screen: ({ route }) => (isAppRoute(route) ? <LibraryScreen route={route} extras={extras} /> : null),
    };
  },
};
