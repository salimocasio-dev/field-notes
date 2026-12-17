import { cpSync, existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import type { Plugin } from 'vite';

import { isFile, requestPath, sendFile, type Middleware } from './serve.ts';

// The text the @coqui/content loaders read, by repository path. No audio and no models: those come
// with the starter pack.
const CONTENT: readonly { readonly folder: string; readonly file: RegExp }[] = [
  { folder: 'content/town', file: /^content\/town\/(?:es|fr|ar)\/(?:[^/]+\/)*[^/]+\.json$/u },
  { folder: 'content/lines', file: /^content\/lines\/(?:[^/]+\/)*[^/]+\.json$/u },
  { folder: 'content/games', file: /^content\/games\/[^/]+\.json$/u },
  { folder: 'content/check', file: /^content\/check\/(?:[^/]+\/)*stage_exam_[^/]+\.json$/u },
  { folder: 'historia/datos', file: /^historia\/datos\/[^/]+\.json$/u },
  { folder: 'historia/libros', file: /^historia\/libros\/(?:word_assets\/index|[^/]+)\.json$/u },
  { folder: 'historia/cuentos', file: /^historia\/cuentos\/[^/]+\.json$/u },
  { folder: 'historia/audio', file: /^historia\/audio\/(?:[^/]+\/)?(?:ready|marcas)\.json$/u },
  { folder: 'coqui/app/assets/shell', file: /^coqui\/app\/assets\/shell\/names\.json$/u },
  {
    folder: 'coqui/app/assets/dictionary',
    file: /^coqui\/app\/assets\/dictionary\/(?:es-en\.tsv|NOTICE\.md)$/u,
  },
];

export function isContentPath(path: string): boolean {
  return CONTENT.some(({ file }) => file.test(path));
}

function underContent(path: string): boolean {
  return CONTENT.some(({ folder }) => path.startsWith(`${folder}/`));
}

/** Every content file of the repository, as repository paths with forward slashes. */
export function contentFiles(repoRoot: string): string[] {
  const found: string[] = [];
  const walk = (folder: string): void => {
    if (!existsSync(join(repoRoot, folder))) return;
    for (const entry of readdirSync(join(repoRoot, folder), { withFileTypes: true })) {
      if (entry.name.startsWith('.')) continue;
      const path = `${folder}/${entry.name}`;
      if (entry.isDirectory()) walk(path);
      else if (entry.isFile() && isContentPath(path)) found.push(path);
    }
  };
  for (const { folder } of CONTENT) walk(folder);
  return found.sort();
}

/** The folder of the asset pipeline's `stage` command; null when unset. */
export function starterPackFolder(value: string | undefined): string | null {
  if (value === undefined || value === '') return null;
  const folder = resolve(value);
  if (!existsSync(folder) || !statSync(folder).isDirectory()) {
    throw new Error(`COQUI_STARTER_PACK_DIR is set, but there is no folder at ${folder}.`);
  }
  return folder;
}

export function hasModels(starterPack: string | null): boolean {
  return starterPack !== null && existsSync(join(starterPack, 'models'));
}

export interface ContentOptions {
  readonly repoRoot: string;
  readonly starterPack: string | null;
}

export function contentPlugin({ repoRoot, starterPack }: ContentOptions): Plugin {
  let outDir = '';
  const middleware: Middleware = (request, response, next) => {
    const path = requestPath(request.url);
    if (path === null) {
      next();
      return;
    }
    if (isContentPath(path)) {
      sendFile(response, join(repoRoot, path));
      return;
    }
    const staged = starterPack === null ? null : join(starterPack, path);
    if (staged !== null && isFile(staged)) sendFile(response, staged);
    else if (underContent(path) || path.startsWith('models/')) sendFile(response, null);
    else next();
  };
  return {
    name: 'coqui-content',
    configResolved(config) {
      outDir = resolve(config.root, config.build.outDir);
    },
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    generateBundle() {
      for (const path of contentFiles(repoRoot)) {
        this.emitFile({ type: 'asset', fileName: path, source: readFileSync(join(repoRoot, path)) });
      }
    },
    writeBundle() {
      // Merged as `stage` lays it out; it never replaces a file the build wrote.
      if (starterPack !== null) cpSync(starterPack, outDir, { recursive: true, force: false });
    },
  };
}
