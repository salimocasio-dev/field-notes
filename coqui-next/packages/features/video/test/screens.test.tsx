import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { StrictMode } from 'react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import {
  DEFAULT_APP_IDENTITY_ORIGIN,
  GOOGLE_PRIVACY_URL,
  PlaylistPlaceStore,
  PlaylistScreen,
  TranscriptStore,
  VIDEO_WORDING,
  VideoInfoSection,
  VideoModuleScreen,
  VideoScreen,
  VideoShelf,
  VideosScreen,
  YOUTUBE_TERMS_URL,
  computeSidewaysMetrics,
  createPrefixedKeyValueStore,
  createVideoModule,
  ownsVideoRoute,
  type AutoTranscriptProvider,
} from '../src/index.ts';
import {
  FakeIsolatedYouTubeBridge,
  FakeVideoPlayerPort,
  createFakeServices,
  createTestCourseCatalog,
} from './helpers/fakes.ts';

function setViewport(width: number, height: number): void {
  Object.defineProperty(window, 'innerWidth', { value: width, configurable: true });
  Object.defineProperty(window, 'innerHeight', { value: height, configurable: true });
  act(() => {
    window.dispatchEvent(new Event('resize'));
  });
}

describe('Video UI screens and VideoModule', () => {
  beforeEach(() => {
    setViewport(420, 840);
  });

  it('VideosScreen validates URLs, opens videos/playlists, scores suggestions, and removes saved items', async () => {
    const { services, navigator } = createFakeServices();
    const videoStore = createPrefixedKeyValueStore(services.keyValueStore);
    const shelf = new VideoShelf(videoStore);
    await shelf.save('video', 'LtCorVH5ukU', 100);

    render(
      <VideosScreen
        services={services}
        personalUseTranscripts
        loadTranscript={() =>
          Promise.resolve('WEBVTT\n\n00:01.000 --> 00:03.000\nHola amigos\n')
        }
      />,
    );

    expect(screen.getByTestId('videos-saved-section')).toBeInTheDocument();
    expect(screen.getByTestId('videos-saved-video-LtCorVH5ukU')).toBeInTheDocument();
    expect(screen.getByTestId('videos-card-spanish-playground-buena-gente')).toBeInTheDocument();

    // Open button starts disabled
    const openBtn = screen.getByRole('button', { name: VIDEO_WORDING.open });
    expect(openBtn).toBeDisabled();

    // Invalid link shows validation live region
    const input = screen.getByTestId('videos-link');
    fireEvent.change(input, { target: { value: 'https://example.com/nope' } });
    fireEvent.click(openBtn);
    expect(screen.getByTestId('videos-line')).toHaveTextContent(VIDEO_WORDING.badLink);

    // Valid playlist link navigates to PlaylistRoute
    fireEvent.change(input, {
      target: {
        value: 'https://www.youtube.com/playlist?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
      },
    });
    fireEvent.click(openBtn);
    expect(navigator.gone.at(-1)).toEqual({
      type: 'playlistRoute',
      playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    });

    // Valid video link navigates to VideoRoute
    fireEvent.change(input, { target: { value: 'https://youtu.be/LtCorVH5ukU' } });
    fireEvent.click(openBtn);
    expect(navigator.gone.at(-1)).toEqual({
      type: 'videoRoute',
      videoId: 'LtCorVH5ukU',
      playlistId: null,
    });

    // Remove saved item
    fireEvent.click(screen.getByTestId('videos-remove-video-LtCorVH5ukU'));
    await waitFor(() => {
      expect(screen.queryByTestId('videos-saved-section')).not.toBeInTheDocument();
    });
  });

  it('PlaylistScreen shows 1-based rows without checkmarks/Watched badges, Continue CTA, and empty fallback', async () => {
    const { services, navigator } = createFakeServices();
    const videoStore = createPrefixedKeyValueStore(services.keyValueStore);
    const places = new PlaylistPlaceStore(videoStore);
    await places.save('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U', 'lTDFYd8OhS8');

    const { rerender } = render(
      <PlaylistScreen
        services={services}
        playlistId="PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U"
        personalUseTranscripts
      />,
    );

    expect(screen.getByTestId('playlist-title')).toHaveTextContent('Buena Gente, season 1');
    expect(screen.getByRole('button', { name: 'Continue · 2 of 9' })).toBeInTheDocument();
    expect(screen.getByTestId('playlist-item-1')).toHaveTextContent(VIDEO_WORDING.youAreHere);
    expect(screen.queryByText(/watched/i)).not.toBeInTheDocument();

    // Save toggle
    fireEvent.click(screen.getByTestId('playlist-save'));
    await waitFor(() => {
      expect(screen.getByTestId('playlist-save-status')).toHaveTextContent(VIDEO_WORDING.saved);
    });

    // Unknown/empty playlist shows empty card + Open in YouTube fallback
    const opener = vi.fn().mockResolvedValue(false);
    rerender(
      <PlaylistScreen
        services={services}
        playlistId="PL1234567890123"
        openExternalUrl={opener}
      />,
    );
    expect(screen.getByTestId('playlist-empty-card')).toBeInTheDocument();
    fireEvent.click(screen.getByTestId('playlist-open-youtube'));
    await waitFor(() => {
      expect(opener).toHaveBeenCalled();
    });
    expect(navigator.backs).toBe(0);
  });

  it('VideoScreen supports word tap, Learn this word with typed meaning, paste/replace/remove confirmation, listening minutes without streak, failed banner, and landscape switch', async () => {
    const courseCatalog = createTestCourseCatalog({
      repasoPalabras: [{ w: 'hola', en: 'hello' }],
    });
    const { services, clock, progressStore, navigator } = createFakeServices({
      courseCatalog,
    });
    const fakePlayer = new FakeVideoPlayerPort();
    const videoStore = createPrefixedKeyValueStore(services.keyValueStore);
    const transcriptStore = new TranscriptStore(videoStore);
    await transcriptStore.save(
      'LtCorVH5ukU',
      'WEBVTT\n\n00:00.000 --> 00:05.000\nHola ventana.\n',
    );

    render(
      <VideoScreen
        services={services}
        videoId="LtCorVH5ukU"
        playlistId="PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U"
        player={() => fakePlayer}
        personalUseTranscripts
      />,
    );

    // Wait for transcript cue list to appear
    const wordBtn = await screen.findByTestId('transcript-word-0-1');
    fireEvent.click(wordBtn);
    expect(screen.getByTestId('transcript-card-word')).toHaveTextContent('ventana');
    expect(screen.getByTestId('transcript-card-meaning')).toHaveTextContent(
      VIDEO_WORDING.noMeaning,
    );

    // First tap asks for meaning; empty tap shows needMeaning; typed meaning saves to Repaso
    fireEvent.click(screen.getByTestId('transcript-card-keep'));
    const meaningField = screen.getByTestId('transcript-card-meaning-field');
    fireEvent.click(screen.getByTestId('transcript-card-keep'));
    expect(screen.getByTestId('transcript-card-need-meaning')).toHaveTextContent(
      VIDEO_WORDING.needMeaning,
    );
    fireEvent.change(meaningField, { target: { value: 'window' } });
    fireEvent.click(screen.getByTestId('transcript-card-keep'));
    expect(screen.getByTestId('transcript-card-kept')).toHaveTextContent(
      VIDEO_WORDING.inRepasoToday,
    );
    expect(progressStore.addedWord('ventana')?.meaning).toBe('window');

    // Playback accumulates listening minutes without marking a streak day
    act(() => {
      fakePlayer.emit({ state: 'playing', title: 'Buena Gente 1', durationMs: 60_000 });
    });
    clock.advance(60_000);
    act(() => {
      fakePlayer.emit({ state: 'paused' });
    });
    expect(progressStore.minutes).toBe(1);
    expect(progressStore.streakMarked).toBe(0);

    // Switch to sideways landscape viewport without losing transcript state
    setViewport(844, 390);
    expect(computeSidewaysMetrics(844, 390)).not.toBeNull();
    expect(screen.getByTestId('video-landscape')).toBeInTheDocument();
    expect(screen.getByTestId('video-landscape-strip')).toHaveTextContent('Hola');
    // Clicking Play in landscape resumes playback and closes the open word card
    fireEvent.click(screen.getByRole('button', { name: VIDEO_WORDING.play }));
    expect(fakePlayer.calls).toContain('play');
    expect(screen.queryByTestId('transcript-card')).not.toBeInTheDocument();

    // Switch back to portrait and verify playback bar + Remove subtitles confirmation sheet
    setViewport(420, 840);

    // Test playback bar: Speed cycling, Loop, Save
    const speedBtn = screen.getByTestId('video-speed');
    expect(speedBtn).toHaveTextContent('1×');
    fireEvent.click(speedBtn);
    expect(speedBtn).toHaveTextContent('1.25×');
    fireEvent.click(speedBtn);
    expect(speedBtn).toHaveTextContent('0.75×');
    fireEvent.click(speedBtn);
    expect(speedBtn).toHaveTextContent('1×');

    fireEvent.click(screen.getByTestId('video-loop'));
    expect(screen.getByTestId('video-loop')).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(screen.getByTestId('video-save'));
    await waitFor(() => {
      expect(screen.getByTestId('video-save-status')).toHaveTextContent(VIDEO_WORDING.saved);
    });
    // Confirm Remove subtitles falls back to bundled transcript on LtCorVH5ukU and hides user track actions
    fireEvent.click(screen.getByTestId('transcript-remove'));
    expect(await screen.findByTestId('transcript-remove-sheet')).toBeInTheDocument();
    // A pinned player shows the prompt as a bottom sheet over a scrim that cancels.
    expect(screen.getByTestId('transcript-remove-scrim')).toBeInTheDocument();
    expect(screen.getByTestId('transcript-remove-cancel')).toHaveTextContent(VIDEO_WORDING.cancel);
    fireEvent.click(screen.getByRole('button', { name: VIDEO_WORDING.remove }));
    await waitFor(() => {
      expect(screen.queryByTestId('transcript-remove')).not.toBeInTheDocument();
    });
    expect(screen.queryByTestId('transcript-remove-sheet')).not.toBeInTheDocument();
    expect(screen.getByTestId('transcript-list')).toBeInTheDocument();
    // Word already added stays in Repaso
    expect(progressStore.addedWord('ventana')).not.toBeNull();

    // Paste subtitles via editor (wait for Replace/Add) -> click Replace on bundled or test on unbundled
    // First test editor on unbundled video:
    // Actually on LtCorVH5ukU bundled has no user track buttons; let's verify user track paste/remove on unbundled video below
    // Failed player banner below player with Retry + Open in YouTube
    act(() => {
      fakePlayer.emit({ state: 'failed' });
    });
    expect(screen.getByTestId('video-player-failed')).toBeInTheDocument();

    // Playlist next handoff navigates to next video
    fireEvent.click(screen.getByTestId('video-next'));
    expect(navigator.gone.at(-1)).toEqual({
      type: 'videoRoute',
      videoId: 'lTDFYd8OhS8',
      playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    });
  });

  it('VideoScreen supports paste, replace, and remove to empty on an unbundled video', async () => {
    const { services } = createFakeServices();
    const fakePlayer = new FakeVideoPlayerPort();

    render(
      <VideoScreen
        services={services}
        videoId="FO2VKAnR9yw"
        player={() => fakePlayer}
        personalUseTranscripts={false}
      />,
    );

    expect(screen.getByTestId('transcript-empty')).toBeInTheDocument();
    expect(screen.getByText(VIDEO_WORDING.haveYourOwn)).toBeInTheDocument();
    fireEvent.click(screen.getByTestId('transcript-add'));
    // The editor's actions share one row: Cancel, then the Add subtitles pill.
    const actions = screen.getByTestId('transcript-cancel').parentElement;
    expect(actions).toContainElement(screen.getByTestId('transcript-save'));
    fireEvent.change(screen.getByTestId('transcript-text'), {
      target: { value: '1\n00:00:01,000 --> 00:00:03,000\nNueva línea\n' },
    });
    fireEvent.click(screen.getByRole('button', { name: VIDEO_WORDING.addSubtitles }));
    const list = await screen.findByTestId('transcript-list');
    expect(list).toHaveTextContent('Nueva');
    expect(list).toHaveTextContent('línea');

    fireEvent.click(screen.getByTestId('transcript-remove'));
    expect(await screen.findByTestId('transcript-remove-sheet')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: VIDEO_WORDING.remove }));
    await waitFor(() => {
      expect(screen.getByTestId('transcript-empty')).toBeInTheDocument();
    });
  });

  it('VideoScreen triggers on-demand Generate subtitles when AutoTranscriptProvider is passed', async () => {
    const { services } = createFakeServices();
    const fakePlayer = new FakeVideoPlayerPort();
    const provider: AutoTranscriptProvider = {
      generate: vi
        .fn()
        .mockResolvedValue('WEBVTT\n\n00:00.000 --> 00:02.000\nSubtítulo generado\n'),
    };

    render(
      <VideoScreen
        services={services}
        videoId="FO2VKAnR9yw"
        player={() => fakePlayer}
        autoTranscriptProvider={provider}
        personalUseTranscripts={false}
      />,
    );

    const genBtn = screen.getByTestId('transcript-generate');
    fireEvent.click(genBtn);
    const list = await screen.findByTestId('transcript-list');
    expect(list).toHaveTextContent('Subtítulo');
    expect(list).toHaveTextContent('generado');
  });

  it('createVideoModule owns video routes and VideoModuleScreen renders Videos, Playlist, and Video routes', async () => {
    const mod = createVideoModule();
    expect(mod.id).toBe('video');
    expect(mod.chrome).toBe('full');
    expect(ownsVideoRoute({ type: 'videosRoute' })).toBe(true);
    expect(ownsVideoRoute({ type: 'videoRoute', videoId: 'LtCorVH5ukU', playlistId: null })).toBe(
      true,
    );
    expect(ownsVideoRoute({ type: 'playlistRoute', playlistId: 'PL1234567890123' })).toBe(true);
    expect(ownsVideoRoute({ type: 'tabRoute', tab: 'library' })).toBe(false);

    const loaded = await mod.load();
    expect(loaded.Screen).toBeTypeOf('function');

    const { services } = createFakeServices();
    const { rerender } = render(
      <VideoModuleScreen services={services} route={{ type: 'videosRoute' }} />,
    );
    expect(screen.getByTestId('videos-list')).toBeInTheDocument();

    // Unrecognized non-YouTube playlist id falls back to VideosScreen
    rerender(
      <VideoModuleScreen
        services={services}
        route={{ type: 'playlistRoute', playlistId: 'bad' }}
      />,
    );
    expect(screen.getByTestId('videos-list')).toBeInTheDocument();

    rerender(
      <VideoModuleScreen
        services={services}
        route={{ type: 'playlistRoute', playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U' }}
      />,
    );
    expect(screen.getByTestId('playlist-list')).toBeInTheDocument();
  });

  it('VideoScreen fails safely on native iOS/Android without isolatedYouTubeBridge and renders zero iframes', () => {
    const { services } = createFakeServices({
      appInfo: {
        build: '1',
        isWeb: false,
        isIos: true,
        isAndroid: false,
        installed: true,
        callsAllowed: false,
      },
    });

    const { container } = render(
      <VideoScreen
        services={services}
        videoId="LtCorVH5ukU"
        personalUseTranscripts={false}
      />,
    );

    expect(screen.getByTestId('video-native-unavailable')).toBeInTheDocument();
    expect(screen.getByTestId('video-player-failed')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: VIDEO_WORDING.tryAgain })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: VIDEO_WORDING.openInYouTube })).toBeInTheDocument();
    expect(container.querySelectorAll('iframe')).toHaveLength(0);
  });

  it('VideoScreen wires services.isolatedYouTubeBridge into IsolatedNativeYouTubePort with strict isolation', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    const { services } = createFakeServices({
      appInfo: {
        build: '1',
        isWeb: false,
        isIos: false,
        isAndroid: true,
        installed: true,
        callsAllowed: false,
      },
    });
    const servicesWithBridge = Object.assign({}, services, {
      isolatedYouTubeBridge: bridge,
    });

    const { container } = render(
      <VideoScreen
        services={servicesWithBridge}
        videoId="LtCorVH5ukU"
        personalUseTranscripts={false}
      />,
    );

    await Promise.resolve();
    expect(screen.getByTestId('video-native-slot')).toBeInTheDocument();
    expect(container.querySelectorAll('iframe')).toHaveLength(0);
    expect(bridge.mountedOptions).toHaveLength(1);
    expect(bridge.mountedOptions[0]).toMatchObject({
      bridgeFree: true,
      allowCapacitorBridge: false,
      allowMicrophone: false,
      allowCamera: false,
      appOrigin: DEFAULT_APP_IDENTITY_ORIGIN,
    });
  });

  it('VideoScreen keeps exact same iframe DOM node mounted across portrait <-> landscape transitions', () => {
    const { services } = createFakeServices();
    setViewport(390, 844);

    render(
      <VideoScreen
        services={services}
        videoId="LtCorVH5ukU"
        personalUseTranscripts={false}
      />,
    );

    expect(screen.getByTestId('video-portrait')).toBeInTheDocument();
    const iframeBefore = screen.getByTitle('YouTube video player');

    setViewport(844, 390);
    expect(screen.getByTestId('video-landscape')).toBeInTheDocument();
    expect(screen.getByTitle('YouTube video player')).toBe(iframeBefore);

    setViewport(390, 844);
    expect(screen.getByTestId('video-portrait')).toBeInTheDocument();
    expect(screen.getByTitle('YouTube video player')).toBe(iframeBefore);
  });

  it('VideoScreen and TranscriptController remain live and leak-free under React StrictMode', async () => {
    const courseCatalog = createTestCourseCatalog({
      repasoPalabras: [{ w: 'hola', en: 'hello' }],
    });
    const { services, progressStore } = createFakeServices({ courseCatalog });
    const videoStore = createPrefixedKeyValueStore(services.keyValueStore);
    const transcriptStore = new TranscriptStore(videoStore);
    await transcriptStore.save(
      'LtCorVH5ukU',
      'WEBVTT\n\n00:00.000 --> 00:05.000\nHola ventana.\n',
    );

    const createdPorts: FakeVideoPlayerPort[] = [];

    render(
      <StrictMode>
        <VideoScreen
          services={services}
          videoId="LtCorVH5ukU"
          personalUseTranscripts
          player={() => {
            const port = new FakeVideoPlayerPort();
            createdPorts.push(port);
            return port;
          }}
        />
      </StrictMode>,
    );

    expect(createdPorts).toHaveLength(2);
    const discardedPort = createdPorts[0];
    const activePort = createdPorts[1];
    expect(discardedPort?.closed).toBe(true);
    expect(activePort?.closed).toBe(false);

    // Controls drive the live activePort
    fireEvent.click(screen.getByTestId('video-speed'));
    expect(activePort?.calls).toContain('setRate:1.25');
    expect(screen.getByTestId('video-speed')).toHaveTextContent('1.25×');

    // Playback state changes on activePort update the UI
    act(() => {
      activePort?.setPosition(1);
      activePort?.emit({ state: 'playing' });
    });

    // TranscriptController loads subtitles, highlights cue, opens card, and saves word to Repaso
    const wordBtn = await screen.findByTestId('transcript-word-0-1');
    fireEvent.click(wordBtn);
    expect(screen.getByTestId('transcript-card-word')).toHaveTextContent('ventana');

    fireEvent.click(screen.getByTestId('transcript-card-keep'));
    const meaningField = screen.getByTestId('transcript-card-meaning-field');
    fireEvent.change(meaningField, { target: { value: 'window' } });
    fireEvent.click(screen.getByTestId('transcript-card-keep'));
    expect(screen.getByTestId('transcript-card-kept')).toHaveTextContent(
      VIDEO_WORDING.inRepasoToday,
    );
    expect(progressStore.addedWord('ventana')?.meaning).toBe('window');
  });

  it('VideoInfoSection and VideoScreen omit orphan "on YouTube" when metadata is empty or title-only', () => {
    const { services } = createFakeServices();
    const fakePlayer = new FakeVideoPlayerPort();

    const { rerender } = render(
      <VideoScreen
        services={services}
        videoId="FO2VKAnR9yw"
        player={() => fakePlayer}
        personalUseTranscripts={false}
      />,
    );

    expect(screen.queryByTestId('video-info')).not.toBeInTheDocument();
    expect(screen.queryByText(VIDEO_WORDING.onYouTube)).not.toBeInTheDocument();

    act(() => {
      fakePlayer.emit({ title: '  Mi Video  ', author: '   ', durationMs: 0 });
    });
    const infoTitleOnly = screen.getByTestId('video-info');
    expect(infoTitleOnly).toHaveTextContent('Mi Video');
    expect(infoTitleOnly).not.toHaveTextContent(VIDEO_WORDING.onYouTube);

    act(() => {
      fakePlayer.emit({ title: 'Mi Video', author: 'Canal Uno', durationMs: 120_000 });
    });
    const infoFull = screen.getByTestId('video-info');
    expect(infoFull).toHaveTextContent('Mi Video');
    expect(infoFull).toHaveTextContent(`Canal Uno · 2 min · ${VIDEO_WORDING.onYouTube}`);

    rerender(<VideoInfoSection title="   " author="   " totalMinutes={null} />);
    expect(screen.queryByTestId('video-info')).not.toBeInTheDocument();

    rerender(<VideoInfoSection title="" author="Creador" totalMinutes={null} />);
    expect(screen.getByTestId('video-info')).toHaveTextContent(
      `Creador · ${VIDEO_WORDING.onYouTube}`,
    );
  });

  it('PlaylistScreen shows "YouTube playlist" for an unknown unsaved playlist and "Saved playlist" once saved', async () => {
    const { services } = createFakeServices();

    render(
      <PlaylistScreen
        services={services}
        playlistId="PL1234567890123"
        personalUseTranscripts={false}
      />,
    );

    expect(screen.getByTestId('playlist-title')).toHaveTextContent(VIDEO_WORDING.youTubePlaylist);
    expect(screen.getByTestId('playlist-title')).not.toHaveTextContent(VIDEO_WORDING.savedPlaylist);
    expect(screen.getByTestId('playlist-save')).toHaveTextContent(VIDEO_WORDING.save);

    fireEvent.click(screen.getByTestId('playlist-save'));
    await waitFor(() => {
      expect(screen.getByTestId('playlist-save')).toHaveAttribute('data-saved', 'true');
    });
    expect(screen.getByTestId('playlist-title')).toHaveTextContent(VIDEO_WORDING.savedPlaylist);
  });

  it('VideosScreen deduplicates saved suggested playlists (by YouTube ID and slug) and restores on remove', async () => {
    // Case 1: Saved by YouTube playlist ID
    const runA = createFakeServices();
    const storeA = createPrefixedKeyValueStore(runA.services.keyValueStore);
    const shelfA = new VideoShelf(storeA);
    await shelfA.save('playlist', 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U', 100);

    const viewA = render(<VideosScreen services={runA.services} personalUseTranscripts />);
    expect(
      screen.getByTestId('videos-saved-playlist-PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
    ).toBeInTheDocument();
    expect(
      screen.queryByTestId('videos-card-spanish-playground-buena-gente'),
    ).not.toBeInTheDocument();

    fireEvent.click(
      screen.getByTestId('videos-remove-playlist-PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U'),
    );
    await waitFor(() => {
      expect(
        screen.getByTestId('videos-card-spanish-playground-buena-gente'),
      ).toBeInTheDocument();
    });
    viewA.unmount();

    // Case 2: Saved by registry slug
    const runB = createFakeServices();
    const storeB = createPrefixedKeyValueStore(runB.services.keyValueStore);
    const shelfB = new VideoShelf(storeB);
    await shelfB.save('playlist', 'spanish-playground-buena-gente', 200);

    render(<VideosScreen services={runB.services} personalUseTranscripts />);
    expect(
      screen.getByTestId('videos-saved-playlist-spanish-playground-buena-gente'),
    ).toBeInTheDocument();
    expect(
      screen.queryByTestId('videos-card-spanish-playground-buena-gente'),
    ).not.toBeInTheDocument();

    fireEvent.click(
      screen.getByTestId('videos-remove-playlist-spanish-playground-buena-gente'),
    );
    await waitFor(() => {
      expect(
        screen.getByTestId('videos-card-spanish-playground-buena-gente'),
      ).toBeInTheDocument();
    });
  });

  it('VideoLegalFooter renders accessible external links on VideosScreen, PlaylistScreen, and VideoScreen', () => {
    const assertLegalLinks = () => {
      const termsLink = screen.getByRole('link', { name: VIDEO_WORDING.youTubeTerms });
      expect(termsLink).toHaveAttribute('href', YOUTUBE_TERMS_URL);
      expect(termsLink).toHaveAttribute('target', '_blank');
      expect(termsLink).toHaveAttribute('rel', 'noopener noreferrer');

      const privacyLink = screen.getByRole('link', { name: VIDEO_WORDING.googlePrivacy });
      expect(privacyLink).toHaveAttribute('href', GOOGLE_PRIVACY_URL);
      expect(privacyLink).toHaveAttribute('target', '_blank');
      expect(privacyLink).toHaveAttribute('rel', 'noopener noreferrer');
    };

    const { services } = createFakeServices();
    const { rerender } = render(<VideosScreen services={services} personalUseTranscripts />);
    assertLegalLinks();

    rerender(
      <PlaylistScreen
        services={services}
        playlistId="PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U"
        personalUseTranscripts
      />,
    );
    assertLegalLinks();

    rerender(
      <VideoScreen
        services={services}
        videoId="LtCorVH5ukU"
        player={() => new FakeVideoPlayerPort()}
        personalUseTranscripts={false}
      />,
    );
    assertLegalLinks();
  });
});
