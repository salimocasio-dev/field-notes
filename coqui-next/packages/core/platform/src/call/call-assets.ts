// The call's own worklet, self-hosted like libsamplerate.worklet.js: the path and the hash live
// here, the app host serves the bytes from its own origin.
import { ownOriginAssetUrl } from '../audio/own-origin-asset';

export const PCM_CAPTURE_WORKLET_ASSET = 'assets/call/pcm-capture.worklet.js';
/** The git blob hash of `assets/call/pcm-capture.worklet.js` in this package. */
export const PCM_CAPTURE_WORKLET_GIT_BLOB = '9b7d1118b200ba1d05fe57bec4a6a6dabc8362ff';

/** The capture worklet's URL under the app base; throws when it would not be on the app's origin. */
export function pcmCaptureWorkletPath(appBase: string): string {
  return ownOriginAssetUrl(appBase, PCM_CAPTURE_WORKLET_ASSET);
}
