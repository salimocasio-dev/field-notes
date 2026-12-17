import type { Host } from './host.ts';

/**
 * A phone only. A player left over from an app that was closed under it is torn down once, when the
 * app starts, before any video screen asks for one.
 */
export async function releaseNativePlayers(host: Pick<Host, 'createYouTubeBridge'>): Promise<void> {
  const bridge = host.createYouTubeBridge?.();
  if (bridge === undefined) return;
  try {
    await bridge.destroyAll();
  } catch (error) {
    console.warn('the old video players could not be released', error);
  }
}
