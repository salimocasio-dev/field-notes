// The ElevenLabs audio worklet, self-hosted: the app serves it from its own origin, never a CDN.
// The path and the hash live here; the app host serves the bytes. The call client that loads it is
// a later story.

export const ELEVENLABS_CLIENT_VERSION = '1.25.0';
export const LIBSAMPLERATE_ASSET = 'assets/elevenlabs/libsamplerate.worklet.js';
/**
 * The self-hosted file must be byte-identical to
 * coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js
 * (@alexanderolsen/libsamplerate-js 2.1.2, shipped with @elevenlabs/client 1.25.0), served by the
 * app from its own origin.
 */
export const LIBSAMPLERATE_WORKLET_GIT_BLOB = 'e2f29d5d3781e3c28b59f4791a73bff81ca1fd4f';

/**
 * The worklet's URL under the app base. Throws when the result would not be on the app's own
 * origin (the base's, and the page's where there is one).
 */
export function libsampleratePath(appBase: string): string {
  const page = (globalThis as { location?: { href: string } }).location?.href;
  const base = new URL(appBase.endsWith('/') ? appBase : `${appBase}/`, page);
  const url = new URL(LIBSAMPLERATE_ASSET, base);
  // `origin` is "null" for capacitor://, so protocol and host are compared.
  const own = page === undefined ? base : new URL(page);
  if (url.protocol !== own.protocol || url.host !== own.host) {
    throw new Error(`the worklet must come from the app's own origin, not ${url.host}`);
  }
  return url.toString();
}
