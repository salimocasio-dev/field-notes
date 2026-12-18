import { resolve } from 'node:path';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

import {
  LIBSAMPLERATE_ASSET,
  LIBSAMPLERATE_WORKLET_GIT_BLOB,
  PCM_CAPTURE_WORKLET_ASSET,
  PCM_CAPTURE_WORKLET_GIT_BLOB,
} from '@coqui/platform';

import {
  contentPlugin,
  audioIndexPaths,
  checkRecordingPaths,
  hasModels,
  hasPipelineNotices,
  starterPackFolder,
} from './vite/content.ts';
import { featureEntrySideEffects } from './vite/features.ts';
import { callServerPolicy, callTokenUrlSetting, devContentSecurityPolicy } from './vite/csp.ts';
import { CALL_WORKLET_SOURCE, workletPlugin } from './vite/worklet.ts';

// A folder on disk, not a module path: the build reads content and the worklet from the repository.
const repoRoot = resolve(import.meta.dirname, '../../..');

/** `COQUI_OPTIONAL_MEDIA=self` offers the optional packs from the app's own origin; unset offers none. */
function optionalMediaSetting(value: string | undefined): boolean {
  if (value === undefined || value === '') return false;
  if (value === 'self') return true;
  throw new Error('COQUI_OPTIONAL_MEDIA must be "self" or unset.');
}

export default defineConfig(() => {
  const starterPack = starterPackFolder(process.env['COQUI_STARTER_PACK_DIR']);
  // The call server's address is a build setting, never a `VITE_*` variable the page could read
  // from the environment: it is checked here and passed as a define.
  const callTokenUrl = callTokenUrlSetting(process.env['COQUI_CALL_TOKEN_URL']);
  return {
    // Relative addresses: the same files load from a web folder and from a Capacitor host.
    base: './',
    plugins: [
      react(),
      // A feature's entry may import its stylesheet (Me does); see the plugin.
      featureEntrySideEffects(),
      devContentSecurityPolicy(callTokenUrl),
      ...(callTokenUrl === null ? [] : [callServerPolicy(callTokenUrl)]),
      workletPlugin({
        repoRoot,
        asset: LIBSAMPLERATE_ASSET,
        gitBlob: LIBSAMPLERATE_WORKLET_GIT_BLOB,
      }),
      // A dev server always serves the call's worklet; a build emits it only with a call server.
      workletPlugin({
        repoRoot,
        asset: PCM_CAPTURE_WORKLET_ASSET,
        gitBlob: PCM_CAPTURE_WORKLET_GIT_BLOB,
        source: CALL_WORKLET_SOURCE,
        license: false,
        emit: callTokenUrl !== null,
        name: 'coqui-call-worklet',
      }),
      contentPlugin({ repoRoot, starterPack }),
    ],
    define: {
      __COQUI_MODELS__: JSON.stringify(hasModels(starterPack)),
      __COQUI_BUILD__: JSON.stringify(process.env['COQUI_BUILD'] ?? 'dev'),
      __COQUI_STARTER__: JSON.stringify(starterPack !== null),
      __COQUI_CHECK_AUDIO__: JSON.stringify(checkRecordingPaths(repoRoot, starterPack)),
      __COQUI_AUDIO_INDEXES__: JSON.stringify(audioIndexPaths(repoRoot, starterPack)),
      __COQUI_NOTICES__: JSON.stringify(hasPipelineNotices(starterPack)),
      __COQUI_CALL_TOKEN_URL__: JSON.stringify(callTokenUrl),
      __COQUI_OPTIONAL_MEDIA__: JSON.stringify(
        optionalMediaSetting(process.env['COQUI_OPTIONAL_MEDIA']),
      ),
    },
    build: {
      // Nothing is turned into a data: address, which the page's policy refuses for fonts.
      assetsInlineLimit: 0,
    },
  };
});
