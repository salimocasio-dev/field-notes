import type { CoquiServices } from '@coqui/wiring';
import { isRecord } from '../json-record.ts';
import type { YouTubeEmbedHost } from './identity.ts';
import {
  IsolatedNativeYouTubePort,
  UnavailableNativeYouTubePort,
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
 * Runtime type guard verifying that an unknown service value implements
 * `IsolatedYouTubeWebViewBridge` (`@coqui/platform` `CoquiYouTubePlayer`).
 */
export function isIsolatedYouTubeWebViewBridge(
  value: unknown,
): value is IsolatedYouTubeWebViewBridge {
  if (!isRecord(value)) return false;
  return (
    typeof value['isAvailable'] === 'function' &&
    typeof value['mount'] === 'function' &&
    typeof value['updateBounds'] === 'function' &&
    typeof value['destroy'] === 'function' &&
    typeof value['addListener'] === 'function'
  );
}

/**
 * Resolves the native isolated YouTube bridge from an explicit override or
 * `services.isolatedYouTubeBridge` (matching the `@coqui/wiring` contract).
 */
export function resolveIsolatedYouTubeBridge(
  services: CoquiServices,
  explicitBridge?: IsolatedYouTubeWebViewBridge | null,
): IsolatedYouTubeWebViewBridge | undefined {
  if (explicitBridge !== undefined && explicitBridge !== null) {
    return explicitBridge;
  }
  const candidate: unknown = Reflect.get(services, 'isolatedYouTubeBridge');
  return isIsolatedYouTubeWebViewBridge(candidate) ? candidate : undefined;
}

/**
 * Creates a `VideoPlayerPort`:
 * - On native iOS/Android (`options.isNative === true`), uses the isolated
 *   bridge-free native child WebView when an available bridge is present, or
 *   returns `UnavailableNativeYouTubePort` (NEVER falling back to an in-WebView
 *   `<iframe>` on native).
 * - On Web, uses the sandboxed `WebYouTubePort` iframe.
 */
export function createYouTubePlayerPort(
  videoId: string,
  options: CreateYouTubePlayerPortOptions,
): VideoPlayerPort {
  if (options.isNative === true) {
    if (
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
    return new UnavailableNativeYouTubePort();
  }
  return new WebYouTubePort({
    videoId,
    captionLanguage: options.captionLanguage,
    autoPlay: options.autoPlay,
    host: options.host,
    origin: options.webOrigin,
  });
}
