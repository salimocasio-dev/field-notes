// The one rule for a worklet the app serves itself: its URL is under the app base and on the
// app's own origin, never a CDN.

/**
 * `asset` under the app base. Throws when the result would not be on the app's own origin (the
 * base's, and the page's where there is one).
 */
export function ownOriginAssetUrl(appBase: string, asset: string): string {
  const page = (globalThis as { location?: { href: string } }).location?.href;
  const base = new URL(appBase.endsWith('/') ? appBase : `${appBase}/`, page);
  const url = new URL(asset, base);
  // `origin` is "null" for capacitor://, so protocol and host are compared.
  const own = page === undefined ? base : new URL(page);
  if (url.protocol !== own.protocol || url.host !== own.host) {
    throw new Error(`the worklet must come from the app's own origin, not ${url.host}`);
  }
  return url.toString();
}
