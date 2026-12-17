import type { YouTubeEmbedHost } from './identity.ts';
import {
  IsolatedNativeYouTubePort,
  type IsolatedYouTubeWebViewBridge,
} from './native-webview-port.ts';
import type { VideoPlayerPort } from './types.ts';
import { WebYouTubePort } from './web-iframe-port.ts';

export interface CreateYouTubePlayerPortOptions {
  readonly captionLanguage: string;
  readonly autoPlay?: boolean | undefined;
  readonly isNative?: boolean | undefined;
  readonly nativeBridge?: IsolatedYouTubeWebViewBridge | null | undefined;
  readonly appOrigin?: string | undefined;
  readonly host?: YouTubeEmbedHost | undefined;
  readonly webOrigin?: string | undefined;
}

/**
 * Creates a `VideoPlayerPort`: uses the isolated bridge-free native child
 * WebView when running natively with an available bridge, otherwise uses the
 * sandboxed `WebYouTubePort` iframe.
 */
export function createYouTubePlayerPort(
  videoId: string,
  options: CreateYouTubePlayerPortOptions,
): VideoPlayerPort {
  if (
    options.isNative === true &&
    options.nativeBridge !== undefined &&
    options.nativeBridge !== null &&
    options.nativeBridge.isAvailable()
  ) {
    return new IsolatedNativeYouTubePort({
      videoId,
      captionLanguage: options.captionLanguage,
      bridge: options.nativeBridge,
      autoPlay: options.autoPlay,
      appOrigin: options.appOrigin,
      host: options.host,
    });
  }
  return new WebYouTubePort({
    videoId,
    captionLanguage: options.captionLanguage,
    autoPlay: options.autoPlay,
    host: options.host,
    origin: options.webOrigin,
  });
}
