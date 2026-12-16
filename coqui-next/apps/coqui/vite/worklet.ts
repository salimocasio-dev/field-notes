import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import type { Plugin } from 'vite';

import { requestPath, sendFile, type Middleware } from './serve.ts';

/** The one committed copy of ElevenLabs' resampler, shipped byte for byte and never committed twice. */
export const WORKLET_SOURCE =
  'coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js';

export function gitBlobHash(bytes: Uint8Array): string {
  return createHash('sha1')
    .update(`blob ${String(bytes.byteLength)}\0`)
    .update(bytes)
    .digest('hex');
}

export interface WorkletOptions {
  readonly repoRoot: string;
  /** Where the app serves it: `LIBSAMPLERATE_ASSET` from @coqui/platform. */
  readonly asset: string;
  readonly gitBlob: string;
}

export function readWorklet(options: WorkletOptions): Buffer {
  const bytes = readFileSync(join(options.repoRoot, WORKLET_SOURCE));
  const found = gitBlobHash(bytes);
  if (found !== options.gitBlob) {
    throw new Error(
      `${WORKLET_SOURCE} is git blob ${found}, not the ${options.gitBlob} that @coqui/platform expects.`,
    );
  }
  return bytes;
}

export function workletPlugin(options: WorkletOptions): Plugin {
  const source = join(options.repoRoot, WORKLET_SOURCE);
  const licenseSource = join(dirname(source), 'LICENSE');
  const licenseAsset = `${dirname(options.asset)}/LICENSE`;
  const middleware: Middleware = (request, response, next) => {
    const path = requestPath(request.url);
    if (path === options.asset) {
      readWorklet(options);
      sendFile(response, source);
    } else if (path === licenseAsset) {
      sendFile(response, licenseSource);
    } else {
      next();
    }
  };
  return {
    name: 'coqui-worklet',
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    generateBundle() {
      this.emitFile({ type: 'asset', fileName: options.asset, source: readWorklet(options) });
      this.emitFile({ type: 'asset', fileName: licenseAsset, source: readFileSync(licenseSource) });
    },
  };
}
