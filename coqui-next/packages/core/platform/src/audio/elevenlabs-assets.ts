// The ElevenLabs audio worklet, self-hosted: the app serves it from its own origin, never a CDN.
// The file is assets/elevenlabs/libsamplerate.worklet.js, byte for byte the one the Flutter app
// ships. The call client that loads it is a later story.

export const ELEVENLABS_CLIENT_VERSION = '1.25.0';
export const LIBSAMPLERATE_ASSET = 'assets/elevenlabs/libsamplerate.worklet.js';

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
