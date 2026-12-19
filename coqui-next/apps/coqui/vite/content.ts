import { cpSync, existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import type { Plugin } from 'vite';

import { isFile, requestPath, sendFile, type Middleware } from './serve.ts';

// The text the @coqui/content loaders read, by repository path. No audio and no models: those come
// with the starter pack.
const CONTENT: readonly { readonly folder: string; readonly file: RegExp }[] = [
  { folder: 'content/town', file: /^content\/town\/(?:es|fr|ar)\/(?:[^/]+\/)*[^/]+\.json$/u },
  { folder: 'content/lines', file: /^content\/lines\/(?:[^/]+\/)*[^/]+\.json$/u },
  // The Family House quest pack `loadFamilyHouseQuests` reads: no other file of the folder.
  {
    folder: 'coqui-next/packages/core/content/quests/family_house',
    file: /^coqui-next\/packages\/core\/content\/quests\/family_house\/(?:(?:world|q(?:0\d|1[0-5]))\.json|family_house\.ink)$/u,
  },
  { folder: 'content/games', file: /^content\/games\/[^/]+\.json$/u },
  {
    folder: 'content/check',
    file: /^content\/check\/(?:[^/]+\/)*(?:stage_exam_[^/]+|level_check_[^/]+|audio_manifest)\.json$/u,
  },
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

/** The level check's recordings. No other audio is the app's own. */
const CHECK_AUDIO = /^content\/check\/es\/audio\/[\w-]+\.mp3$/u;
const CHECK_AUDIO_FOLDER = 'content/check/es/audio';

/** The course's clip recordings: the top-level files of `historia/audio/`, no subfolders. */
const COURSE_AUDIO = /^historia\/audio\/[\w-]+\.mp3$/u;
const COURSE_AUDIO_FOLDER = 'historia/audio';

export function isCourseAudioPath(path: string): boolean {
  return COURSE_AUDIO.test(path);
}

/** Word pictures in `historia/libros/word_assets/*.png`, no subfolders. */
const WORD_PICTURES = /^historia\/libros\/word_assets\/[\w-]+\.png$/u;
const WORD_PICTURES_FOLDER = 'historia/libros/word_assets';

export function isWordPicturePath(path: string): boolean {
  return WORD_PICTURES.test(path);
}

/** The audio indexes the course reads: the root ones and the optional per-dialect ones. */
const AUDIO_INDEX = /^historia\/audio\/(?:[^/]+\/)?(?:ready|marcas)\.json$/u;

function indexesIn(root: string): string[] {
  const found: string[] = [];
  const folder = join(root, COURSE_AUDIO_FOLDER);
  if (!existsSync(folder)) return found;
  for (const entry of readdirSync(folder, { withFileTypes: true })) {
    const path = `${COURSE_AUDIO_FOLDER}/${entry.name}`;
    if (entry.isFile()) found.push(path);
    else if (entry.isDirectory() && !entry.name.startsWith('.')) {
      for (const inner of readdirSync(join(folder, entry.name), { withFileTypes: true })) {
        if (inner.isFile()) found.push(`${path}/${inner.name}`);
      }
    }
  }
  return found.filter((path) => AUDIO_INDEX.test(path));
}

/**
 * Every `historia/audio/(<dialect>/)?(ready|marcas).json` the build holds, as repository paths,
 * sorted: the repository's own and, when there is one, the starter pack's. The app asks for no
 * other audio index.
 */
export function audioIndexPaths(repoRoot: string, starterPack: string | null): readonly string[] {
  const all = new Set([...indexesIn(repoRoot), ...(starterPack === null ? [] : indexesIn(starterPack))]);
  return [...all].sort();
}

export function isCheckAudioPath(path: string): boolean {
  return CHECK_AUDIO.test(path);
}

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

function filesWithExt(folder: string, ext: string): string[] {
  return existsSync(folder) ? readdirSync(folder).filter((name) => name.endsWith(ext)).sort() : [];
}

/**
 * The level check's recordings this build really holds, as repository paths
 * (`content/check/es/audio/….mp3`), the empty files left out. Without a starter pack the build
 * copies the repository's own; with one the pipeline's output rules decide, so the build emits none
 * and has only the ones the pack holds. The app counts a clip as recorded only if its path is here.
 */
export function checkRecordingPaths(repoRoot: string, starterPack: string | null): readonly string[] {
  const folder = join(starterPack === null ? repoRoot : starterPack, CHECK_AUDIO_FOLDER);
  return filesWithExt(folder, '.mp3')
    .filter((name) => statSync(join(folder, name)).size > 0)
    .map((name) => `${CHECK_AUDIO_FOLDER}/${name}`)
    .filter(isCheckAudioPath);
}

/** Whether the starter pack carries the pipeline's notices, which the Me tab reads at run time. */
export function hasPipelineNotices(starterPack: string | null): boolean {
  return starterPack !== null && isFile(join(starterPack, 'notices/README.md'));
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
    if (
      starterPack === null &&
      (isCheckAudioPath(path) || isCourseAudioPath(path) || isWordPicturePath(path))
    ) {
      sendFile(response, join(repoRoot, path));
      return;
    }
    // A text file the repository has is served from it; else the starter pack's, if it holds one.
    if (isContentPath(path) && isFile(join(repoRoot, path))) {
      sendFile(response, join(repoRoot, path));
      return;
    }
    const staged = starterPack === null ? null : join(starterPack, path);
    if (staged !== null && isFile(staged)) sendFile(response, staged);
    else if (isContentPath(path) || underContent(path) || path.startsWith('models/')) sendFile(response, null);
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
      // The pipeline refuses output it does not know, so with a starter pack the recordings are
      // left to the pack.
      if (starterPack === null) {
        for (const name of filesWithExt(join(repoRoot, CHECK_AUDIO_FOLDER), '.mp3')) {
          const path = `${CHECK_AUDIO_FOLDER}/${name}`;
          this.emitFile({ type: 'asset', fileName: path, source: readFileSync(join(repoRoot, path)) });
        }
        // The course's clips follow the same rule, the empty ones included.
        for (const name of filesWithExt(join(repoRoot, COURSE_AUDIO_FOLDER), '.mp3')) {
          const path = `${COURSE_AUDIO_FOLDER}/${name}`;
          if (!isCourseAudioPath(path)) continue;
          this.emitFile({ type: 'asset', fileName: path, source: readFileSync(join(repoRoot, path)) });
        }
        // Word pictures follow the same rule.
        for (const name of filesWithExt(join(repoRoot, WORD_PICTURES_FOLDER), '.png')) {
          const path = `${WORD_PICTURES_FOLDER}/${name}`;
          if (!isWordPicturePath(path)) continue;
          this.emitFile({ type: 'asset', fileName: path, source: readFileSync(join(repoRoot, path)) });
        }
      }
    },
    writeBundle() {
      // Merged as `stage` lays it out; it never replaces a file the build wrote.
      if (starterPack !== null) cpSync(starterPack, outDir, { recursive: true, force: false });
    },
  };
}
