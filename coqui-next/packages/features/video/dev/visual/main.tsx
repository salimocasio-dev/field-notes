import { NocheRoot } from '@coqui/ui';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import {
  TranscriptStore,
  VideoShelf,
  createPrefixedKeyValueStore,
  PlaylistScreen,
  VideoScreen,
  VideosScreen,
  loadBundledTranscript,
} from '../../src/index.ts';
import {
  DEV_MEANINGS,
  DevPlayerPort,
  createDevCourseCatalog,
  createDevServices,
} from './fakes.ts';

/**
 * Mounts one real screen in a full-width slot, like the app's `bleed` layout: the slot is the
 * whole window and scrolls on its own, so the package measures a wide container.
 */
const params = new URLSearchParams(window.location.search);
const screen = params.get('screen') ?? 'shelf';
const PLAYLIST_ID = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';
const VIDEO_ID = '4UZ0FYAxn0s';

const { services } = createDevServices({
  courseCatalog: createDevCourseCatalog({ repasoPalabras: DEV_MEANINGS }),
});

const LONG_SAVED_VIDEO_ID = 'FO2VKAnR9yw';
const videoStorage = createPrefixedKeyValueStore(services.keyValueStore);
if (screen === 'shelf-saved') {
  // The saved video with the longest catalogue title, to prove it ellipsizes before Remove.
  await new VideoShelf(videoStorage).save('video', LONG_SAVED_VIDEO_ID, 1);
}
if (screen === 'player-remove') {
  // The learner's own subtitles, so the Remove subtitles action exists.
  const text = await loadBundledTranscript('assets/transcripts/4UZ0FYAxn0s.vtt');
  if (text !== null) await new TranscriptStore(videoStorage).save(VIDEO_ID, text);
}

function Screen() {
  if (screen === 'playlist') {
    return (
      <PlaylistScreen services={services} playlistId={PLAYLIST_ID} personalUseTranscripts />
    );
  }
  if (screen === 'player' || screen === 'player-remove') {
    return (
      <VideoScreen
        services={services}
        videoId={VIDEO_ID}
        player={() => new DevPlayerPort()}
        personalUseTranscripts
        loadAsset={loadBundledTranscript}
      />
    );
  }
  return (
    // No transcript loader: the Flutter reference shelf shows no "known" badge either.
    <VideosScreen services={services} personalUseTranscripts />
  );
}

const root = document.getElementById('root');
if (root === null) throw new Error('Missing #root');
createRoot(root).render(
  <StrictMode>
    <NocheRoot>
      <div
        data-testid="harness-slot"
        style={{ position: 'fixed', inset: 0, overflow: 'hidden auto' }}
      >
        <Screen />
      </div>
    </NocheRoot>
  </StrictMode>,
);
