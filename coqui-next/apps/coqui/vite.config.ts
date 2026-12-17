import { resolve } from 'node:path';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

import { LIBSAMPLERATE_ASSET, LIBSAMPLERATE_WORKLET_GIT_BLOB } from '@coqui/platform';

import { contentPlugin, hasModels, starterPackFolder } from './vite/content.ts';
import { devContentSecurityPolicy } from './vite/csp.ts';
import { workletPlugin } from './vite/worklet.ts';

// A folder on disk, not a module path: the build reads content and the worklet from the repository.
const repoRoot = resolve(import.meta.dirname, '../../..');

export default defineConfig(() => {
  const starterPack = starterPackFolder(process.env['COQUI_STARTER_PACK_DIR']);
  return {
    // Relative addresses: the same files load from a web folder and from a Capacitor host.
    base: './',
    plugins: [
      react(),
      devContentSecurityPolicy(),
      workletPlugin({
        repoRoot,
        asset: LIBSAMPLERATE_ASSET,
        gitBlob: LIBSAMPLERATE_WORKLET_GIT_BLOB,
      }),
      contentPlugin({ repoRoot, starterPack }),
    ],
    define: {
      __COQUI_MODELS__: JSON.stringify(hasModels(starterPack)),
      __COQUI_BUILD__: JSON.stringify(process.env['COQUI_BUILD'] ?? 'dev'),
    },
    build: {
      // Nothing is turned into a data: address, which the page's policy refuses for fonts.
      assetsInlineLimit: 0,
    },
  };
});
