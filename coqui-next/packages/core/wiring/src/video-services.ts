export type CaptionFetchResult =
  | { readonly kind: "ok"; readonly vtt: string }
  | { readonly kind: "disabled" }
  | { readonly kind: "invalid-request" }
  | { readonly kind: "forbidden" }
  | { readonly kind: "no-captions" }
  | { readonly kind: "upstream-error"; readonly status: number }
  | { readonly kind: "bad-response"; readonly status: number }
  | { readonly kind: "network-error" };

/** Matches the caption client consumed by the video feature. */
export interface CaptionClient {
  readonly enabled: boolean;
  fetchCaptions(videoId: string, lang?: string): Promise<CaptionFetchResult>;
}

interface NativePlayerBounds {
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly devicePixelRatio: number;
}

interface NativeYouTubeMountOptions {
  readonly playerId: string;
  readonly videoId: string;
  readonly embedUrl: string;
  readonly host: "https://www.youtube-nocookie.com" | "https://www.youtube.com";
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
  readonly bounds: NativePlayerBounds;
}

interface NativeStateChangeEvent {
  readonly playerId: string;
  readonly stateCode: number;
  readonly rate?: number | undefined;
}

interface NativeMetadataEvent {
  readonly playerId: string;
  readonly title?: string | undefined;
  readonly author?: string | undefined;
  readonly durationMs?: number | undefined;
}

interface NativeErrorEvent {
  readonly playerId: string;
  readonly code?: number | undefined;
  readonly message?: string | undefined;
}

interface NativeWebResourceErrorEvent {
  readonly playerId: string;
  readonly isForMainFrame?: boolean | undefined;
  readonly description?: string | undefined;
}

interface NativePluginListenerHandle {
  remove(): Promise<void> | void;
}

/** Matches the isolated native player bridge consumed by the video feature. */
export interface IsolatedYouTubeWebViewBridge {
  isAvailable(): boolean;
  mount(options: NativeYouTubeMountOptions): Promise<void>;
  updateBounds(options: { readonly playerId: string; readonly bounds: NativePlayerBounds }): Promise<void>;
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
  addListener(
    eventName: "stateChange",
    listener: (event: NativeStateChangeEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: "metadata",
    listener: (event: NativeMetadataEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: "error",
    listener: (event: NativeErrorEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: "webResourceError",
    listener: (event: NativeWebResourceErrorEvent) => void,
  ): NativePluginListenerHandle;
}
