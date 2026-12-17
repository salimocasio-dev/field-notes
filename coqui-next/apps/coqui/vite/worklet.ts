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

/** The call's capture worklet, committed in the platform package. */
export const CALL_WORKLET_SOURCE = 'coqui-next/packages/core/platform/assets/call/pcm-capture.worklet.js';

export interface WorkletOptions {
  readonly repoRoot: string;
  /** Where the app serves it: `LIBSAMPLERATE_ASSET` from @coqui/platform. */
  readonly asset: string;
  readonly gitBlob: string;
  /** The worklet's file, by repository path. Default: the resampler's. */
  readonly source?: string;
  /** Whether the file has a `LICENSE` beside it to be served and shipped too. Default: yes. */
  readonly license?: boolean;
  /** Whether a build emits it. A dev server always serves it. Default: yes. */
  readonly emit?: boolean;
  /** The name of the plugin, one per worklet. */
  readonly name?: string;
}

export function readWorklet(options: WorkletOptions): Buffer {
  const path = options.source ?? WORKLET_SOURCE;
  const bytes = readFileSync(join(options.repoRoot, path));
  const found = gitBlobHash(bytes);
  if (found !== options.gitBlob) {
    throw new Error(
      `${path} is git blob ${found}, not the ${options.gitBlob} that @coqui/platform expects.`,
    );
  }
  return bytes;
}

export function workletPlugin(options: WorkletOptions): Plugin {
  const source = join(options.repoRoot, options.source ?? WORKLET_SOURCE);
  const withLicense = options.license ?? true;
  const licenseSource = join(dirname(source), 'LICENSE');
  const licenseAsset = `${dirname(options.asset)}/LICENSE`;
  const middleware: Middleware = (request, response, next) => {
    const path = requestPath(request.url);
    if (path === options.asset) {
      readWorklet(options);
      sendFile(response, source);
    } else if (withLicense && path === licenseAsset) {
      sendFile(response, licenseSource);
    } else {
      next();
    }
  };
  return {
    name: options.name ?? 'coqui-worklet',
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    generateBundle() {
      if (options.emit === false) return;
      this.emitFile({ type: 'asset', fileName: options.asset, source: readWorklet(options) });
      if (withLicense) {
        this.emitFile({ type: 'asset', fileName: licenseAsset, source: readFileSync(licenseSource) });
      }
    },
  };
}
