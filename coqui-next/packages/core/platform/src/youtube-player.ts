// The isolated YouTube player: a native child web view with no JavaScript channel to native
// code. The types mirror `IsolatedYouTubeWebViewBridge` in `@coqui/feature-video`, which this
// package must not import; the feature is given the object `createNativeYouTubePlayerBridge`
// returns. Everything is checked here and again in Kotlin and Swift.
import { Capacitor } from '@capacitor/core';
import { remover } from './native-listener';
import { nativeYouTubePlayerPlugin, type NativeYouTubePlayerPlugin } from './plugins';

/** The app's own https origin: the page YouTube sees, so it does not answer Error 153. */
export const COQUI_YOUTUBE_APP_ORIGIN = 'https://dev.salimocasio.coqui';

const NOCOOKIE_HOST = 'https://www.youtube-nocookie.com';
const STANDARD_HOST = 'https://www.youtube.com';

export type YouTubePlayerHost = typeof NOCOOKIE_HOST | typeof STANDARD_HOST;

/** CSS pixels of the web view's viewport. */
export interface YouTubePlayerBounds {
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly devicePixelRatio: number;
}

export interface YouTubePlayerMountOptions {
  readonly playerId: string;
  readonly videoId: string;
  readonly embedUrl: string;
  readonly host: YouTubePlayerHost;
  readonly appOrigin: string;
  readonly referer: string;
  readonly captionLanguage: string;
  readonly autoPlay: boolean;
  readonly showControls: true;
  readonly enableCaption: true;
  readonly bridgeFree: true;
  readonly allowCapacitorBridge: false;
  readonly allowMicrophone: false;
  readonly allowCamera: false;
  readonly bounds: YouTubePlayerBounds;
}

export interface YouTubePlayerStateChangeEvent {
  readonly playerId: string;
  readonly stateCode: number;
  readonly rate?: number | undefined;
}

export interface YouTubePlayerMetadataEvent {
  readonly playerId: string;
  readonly title?: string | undefined;
  readonly author?: string | undefined;
  readonly durationMs?: number | undefined;
}

export interface YouTubePlayerErrorEvent {
  readonly playerId: string;
  readonly code?: number | undefined;
  readonly message?: string | undefined;
}

export interface YouTubePlayerWebResourceErrorEvent {
  readonly playerId: string;
  readonly isForMainFrame?: boolean | undefined;
  readonly description?: string | undefined;
}

export interface YouTubePlayerListenerHandle {
  remove(): void;
}

export interface IsolatedYouTubePlayerBridge {
  isAvailable(): boolean;
  mount(options: YouTubePlayerMountOptions): Promise<void>;
  updateBounds(options: {
    readonly playerId: string;
    readonly bounds: YouTubePlayerBounds;
  }): Promise<void>;
  play(options: { readonly playerId: string }): Promise<void>;
  pause(options: { readonly playerId: string }): Promise<void>;
  seekTo(options: { readonly playerId: string; readonly seconds: number }): Promise<void>;
  setRate(options: { readonly playerId: string; readonly rate: number }): Promise<void>;
  loadVideo(options: {
    readonly playerId: string;
    readonly videoId: string;
    readonly embedUrl: string;
  }): Promise<void>;
  getCurrentTime(options: { readonly playerId: string }): Promise<number>;
  destroy(options: { readonly playerId: string }): Promise<void>;
  /** Destroys every player; the app host calls it once at start-up. */
  destroyAll(): Promise<void>;
  addListener(
    eventName: 'stateChange',
    listener: (event: YouTubePlayerStateChangeEvent) => void,
  ): YouTubePlayerListenerHandle;
  addListener(
    eventName: 'metadata',
    listener: (event: YouTubePlayerMetadataEvent) => void,
  ): YouTubePlayerListenerHandle;
  addListener(
    eventName: 'error',
    listener: (event: YouTubePlayerErrorEvent) => void,
  ): YouTubePlayerListenerHandle;
  addListener(
    eventName: 'webResourceError',
    listener: (event: YouTubePlayerWebResourceErrorEvent) => void,
  ): YouTubePlayerListenerHandle;
}

/** The part of `Capacitor` the bridge asks. */
export interface YouTubePlayerCapacitor {
  isNativePlatform(): boolean;
  isPluginAvailable(name: string): boolean;
}

const PLAYER_ID = /^[A-Za-z0-9_-]{1,64}$/;
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const CAPTION_LANGUAGE = /^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$/;
const IPV4_LITERAL = /^\d{1,3}(?:\.\d{1,3}){3}$/;
const BLOCKED_HOST_SUFFIXES = ['.localhost', '.local', '.internal', '.arpa'] as const;
const MIN_RATE = 0.25;
const MAX_RATE = 2;
const MAX_PIXEL_RATIO = 8;

export function isYouTubeVideoId(id: string): boolean {
  return VIDEO_ID.test(id);
}

function isLoopbackOrIpHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  if (host === '' || host === 'localhost') return true;
  if (BLOCKED_HOST_SUFFIXES.some((suffix) => host.endsWith(suffix))) return true;
  if (!host.includes('.')) return true;
  if (IPV4_LITERAL.test(host)) return true;
  // A final dot names the same host (`localhost.`).
  return host.endsWith('.') || host.includes(':') || host.startsWith('[') || host.endsWith(']');
}

/** A bare https domain origin, as `validateAppIdentityOrigin` in `@coqui/feature-video`. */
export function validateYouTubeAppOrigin(origin: string): string {
  const trimmed = origin.trim();
  if (trimmed === '' || trimmed.includes('?') || trimmed.includes('#')) {
    throw new TypeError('App origin must be a bare https origin.');
  }
  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    throw new TypeError('App origin is not a valid URL.');
  }
  if (url.protocol !== 'https:') throw new TypeError('App origin must use https.');
  if (url.username !== '' || url.password !== '') {
    throw new TypeError('App origin must not contain credentials.');
  }
  if (url.pathname !== '/' || url.search !== '' || url.hash !== '') {
    throw new TypeError('App origin must not contain a path, query, or fragment.');
  }
  if (isLoopbackOrIpHost(url.hostname)) {
    throw new TypeError('App origin must be a non-loopback domain host.');
  }
  return url.origin;
}

function checkEmbedHost(host: string): asserts host is YouTubePlayerHost {
  if (host !== NOCOOKIE_HOST && host !== STANDARD_HOST) {
    throw new TypeError(`Unsupported YouTube embed host "${host}".`);
  }
}

/** `https://<host>/embed/<videoId>` with a query, and nothing else. */
export function validateYouTubeEmbedUrl(
  embedUrl: string,
  options: { readonly videoId: string; readonly host: string },
): string {
  checkEmbedHost(options.host);
  if (!isYouTubeVideoId(options.videoId)) throw new TypeError('Invalid YouTube video id.');
  if (embedUrl.includes('#')) throw new TypeError('Embed URL must not have a fragment.');
  let url: URL;
  try {
    url = new URL(embedUrl);
  } catch {
    throw new TypeError('Embed URL is not a valid URL.');
  }
  if (url.protocol !== 'https:') throw new TypeError('Embed URL must use https.');
  if (url.origin !== options.host || url.port !== '') {
    throw new TypeError('Embed URL is not on the embed host.');
  }
  if (url.username !== '' || url.password !== '') {
    throw new TypeError('Embed URL must not contain credentials.');
  }
  if (url.pathname !== `/embed/${options.videoId}`) {
    throw new TypeError('Embed URL path is not the embed of this video.');
  }
  return url.toString();
}

// The iframe API and YouTube's own controls must stay on, so the query must say so exactly once.
// Native builds the URL it loads; this only refuses a caller whose URL disagrees with that.
function checkEmbedQuery(embedUrl: string, appOrigin: string | null): void {
  const { searchParams } = new URL(embedUrl);
  const once = (name: string, value: string): boolean => {
    const all = searchParams.getAll(name);
    return all.length === 1 && all[0] === value;
  };
  if (!once('enablejsapi', '1') || !once('controls', '1')) {
    throw new TypeError('Embed URL must enable the player API and its controls.');
  }
  if (appOrigin === null) return;
  for (const name of ['origin', 'widget_referrer']) {
    const all = searchParams.getAll(name);
    if (all.length > 1 || (all.length === 1 && all[0] !== appOrigin)) {
      throw new TypeError(`Embed URL ${name} must be the app origin.`);
    }
  }
}

function checkPlayerId(playerId: unknown): string {
  if (typeof playerId !== 'string' || !PLAYER_ID.test(playerId)) {
    throw new TypeError('Invalid player id.');
  }
  return playerId;
}

function checkBounds(bounds: YouTubePlayerBounds): YouTubePlayerBounds {
  const { x, y, width, height, devicePixelRatio } = bounds;
  if (
    !Number.isFinite(x) ||
    !Number.isFinite(y) ||
    !Number.isFinite(width) ||
    !Number.isFinite(height) ||
    width <= 0 ||
    height <= 0 ||
    !Number.isFinite(devicePixelRatio) ||
    devicePixelRatio <= 0 ||
    devicePixelRatio > MAX_PIXEL_RATIO
  ) {
    throw new TypeError('Invalid player bounds.');
  }
  return { x, y, width, height, devicePixelRatio };
}

function checkMount(options: YouTubePlayerMountOptions): YouTubePlayerMountOptions {
  // The types say these hold; JavaScript may have sent anything.
  const loose = options as unknown as Record<string, unknown>;
  const flags: readonly boolean[] = [
    loose['bridgeFree'] === true,
    loose['allowCapacitorBridge'] === false,
    loose['allowMicrophone'] === false,
    loose['allowCamera'] === false,
    loose['showControls'] === true,
    loose['enableCaption'] === true,
  ];
  if (flags.some((ok) => !ok)) throw new TypeError('The player must be isolated.');
  const playerId = checkPlayerId(options.playerId);
  if (typeof options.videoId !== 'string' || !isYouTubeVideoId(options.videoId)) {
    throw new TypeError('Invalid YouTube video id.');
  }
  const appOrigin = validateYouTubeAppOrigin(options.appOrigin);
  if (options.referer !== `${appOrigin}/`) {
    throw new TypeError('The referer must be the app origin.');
  }
  const embedUrl = validateYouTubeEmbedUrl(options.embedUrl, {
    videoId: options.videoId,
    host: options.host,
  });
  checkEmbedQuery(embedUrl, appOrigin);
  if (
    typeof options.captionLanguage !== 'string' ||
    (options.captionLanguage !== '' && !CAPTION_LANGUAGE.test(options.captionLanguage))
  ) {
    throw new TypeError('Invalid caption language.');
  }
  if (typeof options.autoPlay !== 'boolean') throw new TypeError('autoPlay must be a boolean.');
  return {
    playerId,
    videoId: options.videoId,
    embedUrl,
    host: options.host,
    appOrigin,
    referer: `${appOrigin}/`,
    captionLanguage: options.captionLanguage,
    autoPlay: options.autoPlay,
    showControls: true,
    enableCaption: true,
    bridgeFree: true,
    allowCapacitorBridge: false,
    allowMicrophone: false,
    allowCamera: false,
    bounds: checkBounds(options.bounds),
  };
}

function checkLoad(options: { videoId: string; embedUrl: string }): {
  videoId: string;
  embedUrl: string;
} {
  if (typeof options.videoId !== 'string' || !isYouTubeVideoId(options.videoId)) {
    throw new TypeError('Invalid YouTube video id.');
  }
  let origin: string;
  try {
    origin = new URL(options.embedUrl).origin;
  } catch {
    throw new TypeError('Embed URL is not a valid URL.');
  }
  const embedUrl = validateYouTubeEmbedUrl(options.embedUrl, {
    videoId: options.videoId,
    host: origin,
  });
  checkEmbedQuery(embedUrl, null);
  return { videoId: options.videoId, embedUrl };
}

// Every check throws inside this, so a bad argument is a rejected promise, never a throw.
function guarded<T>(action: () => Promise<T>): Promise<T> {
  try {
    return action();
  } catch (error) {
    return Promise.reject(error instanceof Error ? error : new Error(String(error)));
  }
}

/** The bridge to the `CoquiYouTubePlayer` plugin. `isAvailable()` is false on the web. */
export function createNativeYouTubePlayerBridge(
  plugin: NativeYouTubePlayerPlugin = nativeYouTubePlayerPlugin,
  capacitor: YouTubePlayerCapacitor = Capacitor,
): IsolatedYouTubePlayerBridge {
  const addListener = (
    eventName: 'stateChange' | 'metadata' | 'error' | 'webResourceError',
    listener: (event: never) => void,
  ): YouTubePlayerListenerHandle => {
    let registration: ReturnType<NativeYouTubePlayerPlugin['addListener']>;
    try {
      registration = plugin.addListener(eventName as 'error', listener as (event: unknown) => void);
    } catch (error) {
      registration = Promise.reject(error instanceof Error ? error : new Error(String(error)));
    }
    return { remove: remover(registration) };
  };
  return {
    isAvailable: () =>
      capacitor.isNativePlatform() && capacitor.isPluginAvailable('CoquiYouTubePlayer'),
    mount: (options) => guarded(() => plugin.mount(checkMount(options))),
    updateBounds: (options) =>
      guarded(() =>
        plugin.updateBounds({
          playerId: checkPlayerId(options.playerId),
          bounds: checkBounds(options.bounds),
        }),
      ),
    play: (options) => guarded(() => plugin.play({ playerId: checkPlayerId(options.playerId) })),
    pause: (options) => guarded(() => plugin.pause({ playerId: checkPlayerId(options.playerId) })),
    seekTo: (options) =>
      guarded(() => {
        const playerId = checkPlayerId(options.playerId);
        if (!Number.isFinite(options.seconds) || options.seconds < 0) {
          throw new TypeError('Invalid seek time.');
        }
        return plugin.seekTo({ playerId, seconds: options.seconds });
      }),
    setRate: (options) =>
      guarded(() => {
        const playerId = checkPlayerId(options.playerId);
        if (!Number.isFinite(options.rate) || options.rate < MIN_RATE || options.rate > MAX_RATE) {
          throw new TypeError('Invalid playback rate.');
        }
        return plugin.setRate({ playerId, rate: options.rate });
      }),
    loadVideo: (options) =>
      guarded(() =>
        plugin.loadVideo({ playerId: checkPlayerId(options.playerId), ...checkLoad(options) }),
      ),
    getCurrentTime: (options) =>
      guarded(async () => {
        const { seconds } = await plugin.getCurrentTime({
          playerId: checkPlayerId(options.playerId),
        });
        return Number.isFinite(seconds) && seconds >= 0 ? seconds : 0;
      }),
    destroy: (options) =>
      guarded(() => plugin.destroy({ playerId: checkPlayerId(options.playerId) })),
    destroyAll: () => guarded(() => plugin.destroyAll()),
    addListener,
  };
}
