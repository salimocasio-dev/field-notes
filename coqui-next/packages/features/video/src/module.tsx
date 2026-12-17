import type { AppRoute, WebPageFetcher } from '@coqui/contracts';
import {
  useAppInfo,
  useAppNavigator,
  useBookFileStore,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useEntitlements,
  useExternalUrlOpener,
  useHaptics,
  useKeyValueStore,
  useLanguage,
  usePhoneVoice,
  useProgressStore,
  useRng,
  useSpeechListener,
  useTownEngine,
  useTownStageFactory,
  useWordDictionary,
  type CoquiServices,
} from '@coqui/wiring';
import type { ComponentType } from 'react';
import type { IsolatedYouTubeWebViewBridge } from './player/native-webview-port.ts';
import type { VideoPlayerFactory } from './player/types.ts';
import { resolveIsolatedYouTubeBridge } from './player/youtube-port.ts';
import { playlistFor } from './playlists/playlist-registry.ts';
import {
  PERSONAL_USE_TRANSCRIPTS,
  type AutoTranscriptProvider,
} from './transcripts/auto-transcript.ts';
import { loadBundledTranscript } from './transcripts/bundled-transcripts.ts';
import { TranscriptStore } from './transcripts/transcript-store.ts';
import {
  CAPTION_PROXY_URL,
  CaptionProxyConfig,
  YouTubeCaptionTranscriptProvider,
  type CaptionClientLike,
} from './transcripts/youtube-caption-transcript.ts';
import { PlaylistScreen } from './ui/PlaylistScreen.tsx';
import { VideoScreen } from './ui/VideoScreen.tsx';
import { VideosScreen } from './ui/VideosScreen.tsx';
import { resolveVideoStorage } from './video-storage.ts';
import { isYouTubePlaylistId } from './youtube-links.ts';

export interface VideoModuleScreenProps {
  readonly route: AppRoute;
  readonly services?: CoquiServices | undefined;
  readonly captionProxyUrl?: string | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
  readonly playerFactory?: VideoPlayerFactory | undefined;
  readonly nativeBridge?: IsolatedYouTubeWebViewBridge | undefined;
}

export interface VideoModuleDescriptor {
  readonly id: 'video';
  readonly chrome: 'full';
  owns(route: AppRoute): boolean;
  load(): Promise<{ readonly Screen: ComponentType<VideoModuleScreenProps> }>;
}

function useWiredCoquiServices(): CoquiServices {
  const courseCatalog = useCourseCatalog();
  const language = useLanguage();
  const appNavigator = useAppNavigator();
  const entitlements = useEntitlements();
  const wordDictionary = useWordDictionary();
  const progressStore = useProgressStore();
  const townEngine = useTownEngine();
  const keyValueStore = useKeyValueStore();
  const clock = useClock();
  const rng = useRng();
  const haptics = useHaptics();
  const appInfo = useAppInfo();
  const clipPlayer = useClipPlayer();
  const speechListener = useSpeechListener();
  const phoneVoice = usePhoneVoice();
  const externalUrlOpener = useExternalUrlOpener();
  const bookFileStore = useBookFileStore();
  const townStageFactory = useTownStageFactory();

  return {
    courseCatalog,
    language,
    appNavigator,
    entitlements,
    wordDictionary,
    progressStore,
    townEngine,
    keyValueStore,
    clock,
    rng,
    haptics,
    appInfo,
    clipPlayer,
    speechListener,
    phoneVoice,
    externalUrlOpener,
    bookFileStore,
    townStageFactory,
  };
}

function resolveOptionalWebPageFetcher(services: CoquiServices): WebPageFetcher | null {
  const candidate: unknown =
    Reflect.get(services, 'webPageFetcher') ?? Reflect.get(services, 'webPages');
  if (
    typeof candidate === 'object' &&
    candidate !== null &&
    typeof Reflect.get(candidate, 'fetch') === 'function'
  ) {
    return candidate as WebPageFetcher;
  }
  return null;
}

function resolveOptionalCaptionClient(services: CoquiServices): CaptionClientLike | null {
  const candidate: unknown = Reflect.get(services, 'captionClient');
  if (
    typeof candidate === 'object' &&
    candidate !== null &&
    typeof Reflect.get(candidate, 'fetchCaptions') === 'function'
  ) {
    return candidate as CaptionClientLike;
  }
  return null;
}

function buildCaptionProvider(
  services: CoquiServices,
  captionProxyUrl: string,
  personalUseTranscripts: boolean,
): AutoTranscriptProvider | null {
  if (!personalUseTranscripts) return null;
  const store = new TranscriptStore(resolveVideoStorage(services));
  const captionClient = resolveOptionalCaptionClient(services);
  if (captionClient !== null && captionClient.enabled) {
    return new YouTubeCaptionTranscriptProvider({
      captionClient,
      store,
      personalUseTranscripts,
    });
  }
  const fetcher = resolveOptionalWebPageFetcher(services);
  if (fetcher === null) return null;
  const config = new CaptionProxyConfig(captionProxyUrl);
  if (!config.isConfigured) return null;
  return new YouTubeCaptionTranscriptProvider({
    fetcher,
    store,
    config,
    personalUseTranscripts,
  });
}

function VideoModuleView({
  route,
  services,
  captionProxyUrl = CAPTION_PROXY_URL,
  personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
  playerFactory,
  nativeBridge,
}: VideoModuleScreenProps & { readonly services: CoquiServices }) {
  if (route.type === 'videosRoute') {
    return (
      <VideosScreen
        key="videos"
        services={services}
        loadTranscript={loadBundledTranscript}
        personalUseTranscripts={personalUseTranscripts}
      />
    );
  }
  if (route.type === 'playlistRoute') {
    if (playlistFor(route.playlistId) !== null || isYouTubePlaylistId(route.playlistId)) {
      return (
        <PlaylistScreen
          key={`playlist:${route.playlistId}`}
          services={services}
          playlistId={route.playlistId}
          personalUseTranscripts={personalUseTranscripts}
          openExternalUrl={services.externalUrlOpener}
        />
      );
    }
    return (
      <VideosScreen
        key="videos"
        services={services}
        loadTranscript={loadBundledTranscript}
        personalUseTranscripts={personalUseTranscripts}
      />
    );
  }
  if (route.type === 'videoRoute') {
    const provider = buildCaptionProvider(services, captionProxyUrl, personalUseTranscripts);
    const resolvedNativeBridge = resolveIsolatedYouTubeBridge(services, nativeBridge);
    return (
      <VideoScreen
        key={`video:${route.videoId}`}
        services={services}
        videoId={route.videoId}
        playlistId={route.playlistId}
        personalUseTranscripts={personalUseTranscripts}
        autoTranscriptProvider={provider}
        player={playerFactory}
        nativeBridge={resolvedNativeBridge}
        openExternalUrl={services.externalUrlOpener}
      />
    );
  }
  return null;
}

function WiredVideoModuleScreen(props: VideoModuleScreenProps) {
  const wired = useWiredCoquiServices();
  return <VideoModuleView {...props} services={wired} />;
}

/** Screen rendered by `@coqui/app`'s `ModuleHost` (or directly in tests with `services`). */
export function VideoModuleScreen(props: VideoModuleScreenProps) {
  if (props.services !== undefined) {
    return <VideoModuleView {...props} services={props.services} />;
  }
  return <WiredVideoModuleScreen {...props} />;
}

export interface CreateVideoModuleOptions {
  readonly captionProxyUrl?: string | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
  readonly playerFactory?: VideoPlayerFactory | undefined;
  readonly nativeBridge?: IsolatedYouTubeWebViewBridge | undefined;
}

export function ownsVideoRoute(route: AppRoute): boolean {
  return (
    route.type === 'videosRoute' ||
    route.type === 'videoRoute' ||
    route.type === 'playlistRoute'
  );
}

/** Creates the `@coqui/app`-compatible `AppModule` descriptor for `@coqui/feature-video`. */
export function createVideoModule(options?: CreateVideoModuleOptions): VideoModuleDescriptor {
  return {
    id: 'video',
    chrome: 'full',
    owns: ownsVideoRoute,
    load() {
      const Screen: ComponentType<VideoModuleScreenProps> = (screenProps) => (
        <VideoModuleScreen
          {...screenProps}
          captionProxyUrl={screenProps.captionProxyUrl ?? options?.captionProxyUrl}
          personalUseTranscripts={
            screenProps.personalUseTranscripts ?? options?.personalUseTranscripts
          }
          playerFactory={screenProps.playerFactory ?? options?.playerFactory}
          nativeBridge={screenProps.nativeBridge ?? options?.nativeBridge}
        />
      );
      return Promise.resolve({ Screen });
    },
  };
}
