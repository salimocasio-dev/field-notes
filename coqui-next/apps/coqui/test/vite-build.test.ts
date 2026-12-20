// @vitest-environment node
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { Writable } from 'node:stream';

import { PCM_CAPTURE_WORKLET_ASSET, PCM_CAPTURE_WORKLET_GIT_BLOB } from '@coqui/platform';
import type { Plugin, UserConfig } from 'vite';
import { afterAll, afterEach, describe, expect, it } from 'vitest';

import config from '../vite.config.ts';
import {
  audioIndexPaths,
  contentFiles,
  contentPlugin,
  checkRecordingPaths,
  hasPipelineNotices,
  isCheckAudioPath,
  isCourseAudioPath,
  isContentPath,
  isWordPicturePath,
} from '../vite/content.ts';
import {
  allowCallServer,
  callServerOrigins,
  callServerPolicy,
  callTokenUrlSetting,
  DEV_CSP,
  devContentSecurityPolicy,
  devPolicy,
} from '../vite/csp.ts';
import { CALL_WORKLET_SOURCE, gitBlobHash, workletPlugin } from '../vite/worklet.ts';
import { repoRoot } from './helpers.ts';

const html = readFileSync(resolve(process.cwd(), 'index.html'), 'utf8');
const TOKEN_URL = 'https://calls.example.test/v1/call-token';
const POLICY = /http-equiv="Content-Security-Policy"\s+content="([^"]*)"/u;
const connectOf = (page: string): string => /connect-src ([^;"]*)/u.exec(POLICY.exec(page)?.[1] ?? '')?.[1] ?? '';

describe('the call server setting', () => {
  it('is no server when unset or empty', () => {
    expect(callTokenUrlSetting(undefined)).toBeNull();
    expect(callTokenUrlSetting('')).toBeNull();
  });

  it('takes an https token address, and nothing else', () => {
    expect(callTokenUrlSetting(TOKEN_URL)).toBe(TOKEN_URL);
    for (const bad of [
      'http://calls.example.test/v1/call-token',
      'https://calls.example.test/v1/other',
      'https://calls.example.test/v1/call-token?x=1',
      'https://user:pass@calls.example.test/v1/call-token',
      'calls.example.test/v1/call-token',
      'not a url',
    ]) {
      expect(() => callTokenUrlSetting(bad), bad).toThrow(/COQUI_CALL_TOKEN_URL is not usable/u);
    }
  });

  it('names the one https origin and its wss equivalent', () => {
    expect(callServerOrigins(TOKEN_URL)).toEqual(['https://calls.example.test', 'wss://calls.example.test']);
  });
});

describe('the page policy with a call server', () => {
  it('adds exactly the two origins to connect-src, and changes nothing else', () => {
    const built = allowCallServer(html, TOKEN_URL);
    expect(connectOf(built)).toBe(`'self' blob: data: https://calls.example.test wss://calls.example.test`);
    const origins = ' https://calls.example.test wss://calls.example.test';
    expect(built.replace(origins, '')).toBe(html);
  });

  it('is refused when the page has no policy or no connect-src to add to', () => {
    expect(() => allowCallServer('<html></html>', TOKEN_URL)).toThrow(/no connect-src/u);
    expect(() =>
      allowCallServer('<meta http-equiv="Content-Security-Policy" content="default-src \'none\'" />', TOKEN_URL),
    ).toThrow(/no connect-src/u);
  });

  it('is applied only to a build, by its own plugin', () => {
    const plugin = callServerPolicy(TOKEN_URL);
    expect(plugin.apply).toBe('build');
    expect((plugin.transformIndexHtml as (page: string) => string)(html)).toBe(allowCallServer(html, TOKEN_URL));
  });

  it('is the dev policy as it was when there is none, and with the origins when there is', () => {
    expect(devPolicy(null)).toBe(DEV_CSP);
    expect(devPolicy(TOKEN_URL)).toContain('https://calls.example.test wss://calls.example.test');
    const transform = devContentSecurityPolicy(TOKEN_URL).transformIndexHtml as (page: string) => string;
    expect(transform(html)).toContain(`content="${devPolicy(TOKEN_URL)}"`);
  });
});

describe('the call worklet', () => {
  const options = {
    repoRoot,
    asset: PCM_CAPTURE_WORKLET_ASSET,
    gitBlob: PCM_CAPTURE_WORKLET_GIT_BLOB,
    source: CALL_WORKLET_SOURCE,
    license: false,
    name: 'coqui-call-worklet',
  };
  type Generate = (this: { emitFile: (file: { fileName: string; source: Buffer }) => void }) => void;
  const emitted = (plugin: Plugin) => {
    const files: { fileName: string; source: Buffer }[] = [];
    (plugin.generateBundle as unknown as Generate).call({ emitFile: (file) => files.push(file) });
    return files;
  };

  it('is the committed file, at the blob the platform package expects', () => {
    const files = emitted(workletPlugin({ ...options, emit: true }));
    expect(files.map((file) => file.fileName)).toEqual([PCM_CAPTURE_WORKLET_ASSET]);
    expect(gitBlobHash(files[0]?.source ?? Buffer.alloc(0))).toBe('9b7d1118b200ba1d05fe57bec4a6a6dabc8362ff');
  });

  it('is emitted by a build only when asked to be', () => {
    expect(emitted(workletPlugin({ ...options, emit: false }))).toEqual([]);
  });

  it('is refused when its bytes are not the expected ones', () => {
    expect(() => emitted(workletPlugin({ ...options, emit: true, gitBlob: '0'.repeat(40) }))).toThrow(/git blob/u);
  });
});

describe('the build configuration', () => {
  const settings = ['COQUI_CALL_TOKEN_URL', 'COQUI_OPTIONAL_MEDIA', 'COQUI_STARTER_PACK_DIR'] as const;
  const saved = Object.fromEntries(settings.map((name) => [name, process.env[name]]));
  afterEach(() => {
    for (const name of settings) {
      const value = saved[name];
      if (value === undefined) Reflect.deleteProperty(process.env, name);
      else process.env[name] = value;
    }
  });

  const resolved = (env: Partial<Record<(typeof settings)[number], string>>): UserConfig => {
    for (const name of settings) Reflect.deleteProperty(process.env, name);
    Object.assign(process.env, env);
    const make = config as unknown as (env: object) => UserConfig;
    return make({ command: 'build', mode: 'production' });
  };
  const names = (built: UserConfig): string[] =>
    (built.plugins ?? []).flat().map((plugin) => (plugin as Plugin | null)?.name ?? '');

  it('has no call server, no policy change and no worklet without the setting', () => {
    const built = resolved({});
    expect(built.define?.['__COQUI_CALL_TOKEN_URL__']).toBe('null');
    expect(names(built)).not.toContain('coqui-call-csp');
    expect(names(built)).toContain('coqui-call-worklet');
  });

  it('passes the setting as a define, with the policy plugin, and never as a VITE_ variable', () => {
    const built = resolved({ COQUI_CALL_TOKEN_URL: TOKEN_URL });
    expect(built.define?.['__COQUI_CALL_TOKEN_URL__']).toBe(JSON.stringify(TOKEN_URL));
    expect(names(built)).toContain('coqui-call-csp');
    expect(Object.keys(process.env).filter((name) => name.startsWith('VITE_') && name.includes('CALL'))).toEqual([]);
  });

  it('stops for a setting that is wrong', () => {
    expect(() => resolved({ COQUI_CALL_TOKEN_URL: 'http://calls.example.test/v1/call-token' })).toThrow(
      /COQUI_CALL_TOKEN_URL/u,
    );
    expect(() => resolved({ COQUI_OPTIONAL_MEDIA: 'cdn' })).toThrow(/COQUI_OPTIONAL_MEDIA/u);
  });

  it('offers the optional packs from the app’s own origin only when told to', () => {
    expect(resolved({}).define?.['__COQUI_OPTIONAL_MEDIA__']).toBe('false');
    expect(resolved({ COQUI_OPTIONAL_MEDIA: 'self' }).define?.['__COQUI_OPTIONAL_MEDIA__']).toBe('true');
  });
});

describe('the level check recordings in a build', () => {
  const temp = mkdtempSync(join(tmpdir(), 'coqui-check-audio-'));
  afterAll(() => {
    rmSync(temp, { recursive: true, force: true });
  });

  it('are the repository’s own files when there is no starter pack', () => {
    const paths = checkRecordingPaths(repoRoot, null);
    expect(paths).toHaveLength(14);
    expect(paths.every((path) => /^content\/check\/es\/audio\/[\w-]+\.mp3$/u.test(path))).toBe(true);
    expect(paths).toContain('content/check/es/audio/lc_es_sound_test.mp3');
  });

  it('are the starter pack’s files, by repository path, and only what it holds', () => {
    expect(checkRecordingPaths(repoRoot, temp)).toEqual([]);
    mkdirSync(join(temp, 'content/check/es/audio'), { recursive: true });
    expect(checkRecordingPaths(repoRoot, temp)).toEqual([]);
    writeFileSync(join(temp, 'content/check/es/audio/a.mp3'), 'x');
    writeFileSync(join(temp, 'content/check/es/audio/b.mp3'), 'x');
    writeFileSync(join(temp, 'content/check/es/audio/notes.txt'), 'x');
    expect(checkRecordingPaths(repoRoot, temp)).toEqual([
      'content/check/es/audio/a.mp3',
      'content/check/es/audio/b.mp3',
    ]);
  });

  it('leave out an empty file', () => {
    writeFileSync(join(temp, 'content/check/es/audio/empty.mp3'), '');
    expect(checkRecordingPaths(repoRoot, temp)).not.toContain('content/check/es/audio/empty.mp3');
    expect(checkRecordingPaths(repoRoot, temp)).toContain('content/check/es/audio/a.mp3');
  });

  it('count the pipeline’s notices only from a starter pack that carries them', () => {
    expect(hasPipelineNotices(null)).toBe(false);
    expect(hasPipelineNotices(temp)).toBe(false);
    mkdirSync(join(temp, 'notices'), { recursive: true });
    writeFileSync(join(temp, 'notices/README.md'), 'x');
    expect(hasPipelineNotices(temp)).toBe(true);
  });

  it('are copied by a build with no starter pack, and not by one with a pack', () => {
    type Generate = (this: { emitFile: (file: { fileName: string }) => void }) => void;
    const emittedBy = (starterPack: string | null) => {
      const files: string[] = [];
      const plugin = contentPlugin({ repoRoot, starterPack });
      (plugin.generateBundle as unknown as Generate).call({ emitFile: (file) => files.push(file.fileName) });
      return files;
    };
    expect(emittedBy(null).filter(isCheckAudioPath).length).toBe(14);
    expect(emittedBy(temp).filter(isCheckAudioPath)).toEqual([]);
    // The text is copied either way.
    expect(emittedBy(temp)).toEqual(contentFiles(repoRoot));
  });

  it('are the only audio the app copies, and only its own folder’s', () => {
    expect(isCheckAudioPath('content/check/es/audio/a1-form1_clip.mp3')).toBe(true);
    for (const bad of [
      'content/check/es/audio/../x.mp3',
      'content/check/fr/audio/a.mp3',
      'content/check/es/audio/a.wav',
      'content/town/es/audio/a.mp3',
      'content/check/es/audio/dir/a.mp3',
    ]) {
      expect(isCheckAudioPath(bad), bad).toBe(false);
    }
  });

  it('are listed with the text of the exam and the level check, and nothing else of the folder', () => {
    for (const path of [
      'content/check/es/stage_exam_a1_form1.json',
      'content/check/es/stage_exam_a1_form1_scripts.json',
      'content/check/es/level_check_form1.json',
      'content/check/es/audio_manifest.json',
    ]) {
      expect(isContentPath(path), path).toBe(true);
    }
    for (const path of ['content/check/es/check_level_check.py', 'content/check/es/verify_with_contracts.dart']) {
      expect(isContentPath(path), path).toBe(false);
    }
  });
});

describe('the image policy', () => {
  const pagePolicy = POLICY.exec(html)?.[1] ?? '';
  const directive = (policy: string, name: string): string =>
    policy.split('; ').find((part) => part.startsWith(`${name} `)) ?? '';
  const IMG = "img-src 'self' data: blob: https://i.ytimg.com";

  it('lets the built page load video thumbnails from i.ytimg.com only', () => {
    expect(directive(pagePolicy, 'img-src')).toBe(IMG);
  });

  it('gives the dev policy the same image sources', () => {
    expect(directive(DEV_CSP, 'img-src')).toBe(IMG);
  });

  it('frames only the YouTube no-cookie player, in both', () => {
    expect(directive(pagePolicy, 'frame-src')).toBe('frame-src https://www.youtube-nocookie.com');
    expect(directive(DEV_CSP, 'frame-src')).toBe('frame-src https://www.youtube-nocookie.com');
  });

  it('has no wildcard host in either', () => {
    expect(pagePolicy).not.toContain('*');
    expect(DEV_CSP).not.toContain('*');
  });
});

describe('the course recordings in a build', () => {
  const temp = mkdtempSync(join(tmpdir(), 'coqui-course-audio-'));
  afterAll(() => {
    rmSync(temp, { recursive: true, force: true });
  });
  type Generate = (this: { emitFile: (file: { fileName: string }) => void }) => void;
  const emittedBy = (starterPack: string | null, root: string = repoRoot): string[] => {
    const files: string[] = [];
    const plugin = contentPlugin({ repoRoot: root, starterPack });
    (plugin.generateBundle as unknown as Generate).call({ emitFile: (file) => files.push(file.fileName) });
    return files;
  };
  /** Runs the dev middleware on a request; what it sent, or that it passed the request on. */
  const serve = async (starterPack: string | null, url: string, root: string = repoRoot) => {
    const plugin = contentPlugin({ repoRoot: root, starterPack });
    let middleware: ((request: unknown, response: unknown, next: () => void) => void) | undefined;
    (plugin.configureServer as unknown as (server: unknown) => void)({
      middlewares: { use: (fn: typeof middleware) => (middleware = fn) },
    });
    const chunks: Buffer[] = [];
    const response = Object.assign(
      new Writable({
        write(chunk: Buffer, _encoding, done) {
          chunks.push(chunk);
          done();
        },
      }),
      { statusCode: 0, setHeader: () => undefined },
    );
    return new Promise<{ passed: boolean; status: number; type: string; body: string }>((done) => {
      let type = '';
      response.setHeader = ((name: string, value: string) => {
        if (name === 'Content-Type') type = value;
      }) as never;
      const finish = (passed: boolean): void => {
        done({ passed, status: response.statusCode, type, body: Buffer.concat(chunks).toString() });
      };
      response.on('finish', () => {
        finish(false);
      });
      middleware?.({ url }, response, () => {
        finish(true);
      });
    });
  };

  it('are the top-level mp3s of historia/audio only', () => {
    expect(isCourseAudioPath('historia/audio/es_la_sala.mp3')).toBe(true);
    for (const bad of [
      'historia/audio/../x.mp3',
      'historia/audio/sub/x.mp3',
      'historia/audio/es/ready.json',
      'historia/audio/a.wav',
      'content/check/es/audio/a.mp3',
    ]) {
      expect(isCourseAudioPath(bad), bad).toBe(false);
    }
  });

  it('are emitted, the empty ones included, with no starter pack, and not with one', () => {
    const clips = emittedBy(null).filter(isCourseAudioPath);
    expect(clips.length).toBeGreaterThan(1000);
    expect(clips).toContain('historia/audio/es_la_sala.mp3');
    expect(emittedBy(temp).filter(isCourseAudioPath)).toEqual([]);
    expect(emittedBy(temp)).toEqual(contentFiles(repoRoot));
  });

  it('are emitted when empty, by their exact path, from a repository with no starter pack', () => {
    const fake = mkdtempSync(join(tmpdir(), 'coqui-empty-clip-'));
    try {
      mkdirSync(join(fake, 'historia/audio'), { recursive: true });
      writeFileSync(join(fake, 'historia/audio/empty_clip.mp3'), '');
      writeFileSync(join(fake, 'historia/audio/full_clip.mp3'), 'x');
      writeFileSync(join(fake, 'historia/audio/notes.txt'), 'x');
      const clips = emittedBy(null, fake).filter(isCourseAudioPath);
      expect(clips).toEqual(['historia/audio/empty_clip.mp3', 'historia/audio/full_clip.mp3']);
      expect(emittedBy(temp, fake).filter(isCourseAudioPath)).toEqual([]);
    } finally {
      rmSync(fake, { recursive: true, force: true });
    }
  });

  it('serve an audio index only the starter pack holds from the pack, and the repository first', async () => {
    const repo = mkdtempSync(join(tmpdir(), 'coqui-index-repo-'));
    const pack = mkdtempSync(join(tmpdir(), 'coqui-index-pack-'));
    try {
      for (const root of [repo, pack]) mkdirSync(join(root, 'historia/audio/es'), { recursive: true });
      writeFileSync(join(pack, 'historia/audio/es/ready.json'), 'pack ready');
      writeFileSync(join(pack, 'historia/audio/es/marcas.json'), 'pack marcas');
      writeFileSync(join(pack, 'historia/audio/ready.json'), 'pack root');
      writeFileSync(join(repo, 'historia/audio/ready.json'), 'repo root');
      expect((await serve(pack, '/historia/audio/es/ready.json', repo)).body).toBe('pack ready');
      expect((await serve(pack, '/historia/audio/es/marcas.json', repo)).body).toBe('pack marcas');
      // Present in both: the repository wins.
      expect((await serve(pack, '/historia/audio/ready.json', repo)).body).toBe('repo root');
      // In neither: 404.
      const none = await serve(pack, '/historia/audio/fr/ready.json', repo);
      expect([none.passed, none.status]).toEqual([false, 404]);
    } finally {
      rmSync(repo, { recursive: true, force: true });
      rmSync(pack, { recursive: true, force: true });
    }
  });

  it('are served from the repository with no starter pack', async () => {
    const sent = await serve(null, '/historia/audio/es_la_sala.mp3?v=1');
    expect(sent.passed).toBe(false);
    expect(sent.status).toBe(200);
    expect(sent.type).toBe('audio/mpeg');
  });

  it('are served from the pack when there is one, else 404, and never outside the folder', async () => {
    mkdirSync(join(temp, 'historia/audio'), { recursive: true });
    writeFileSync(join(temp, 'historia/audio/only_in_pack.mp3'), 'x');
    const packed = await serve(temp, '/historia/audio/only_in_pack.mp3');
    expect([packed.status, packed.body]).toEqual([200, 'x']);
    // Not in the pack: a 404, not the repository's file.
    const missing = await serve(temp, '/historia/audio/es_la_sala.mp3');
    expect([missing.passed, missing.status]).toEqual([false, 404]);
    // A dot part is never read at all: the request passes on.
    expect((await serve(null, '/historia/audio/../x.mp3')).passed).toBe(true);
    // A subfolder is not a course clip: 404, and no file is sent.
    const sub = await serve(null, '/historia/audio/sub/x.mp3');
    expect([sub.passed, sub.status]).toEqual([false, 404]);
  });

  it('list the audio indexes the build holds, the starter pack’s too', () => {
    expect(audioIndexPaths(repoRoot, null)).toEqual(['historia/audio/marcas.json', 'historia/audio/ready.json']);
    mkdirSync(join(temp, 'historia/audio/es'), { recursive: true });
    writeFileSync(join(temp, 'historia/audio/es/ready.json'), '{}');
    writeFileSync(join(temp, 'historia/audio/es/other.json'), '{}');
    expect(audioIndexPaths(repoRoot, temp)).toEqual([
      'historia/audio/es/ready.json',
      'historia/audio/marcas.json',
      'historia/audio/ready.json',
    ]);
  });
});

describe('the Family House quest pack', () => {
  const FOLDER = 'coqui-next/packages/core/content/quests/family_house';
  const pack = [
    `${FOLDER}/world.json`,
    ...Array.from({ length: 16 }, (_, index) => `${FOLDER}/q${String(index).padStart(2, '0')}.json`),
    `${FOLDER}/family_house.ink`,
  ];
  type Generate = (this: { emitFile: (file: { fileName: string; source: Buffer }) => void }) => void;

  it('is the 18 files the loader reads, and no other path', () => {
    expect(pack).toHaveLength(18);
    for (const path of pack) expect(isContentPath(path), path).toBe(true);
    for (const bad of [
      `${FOLDER}/q16.json`,
      `${FOLDER}/q1.json`,
      `${FOLDER}/notes.json`,
      `${FOLDER}/world.ink`,
      `${FOLDER}/family_house.json`,
      `${FOLDER}/sub/q00.json`,
      `${FOLDER}/sub/family_house.ink`,
      'coqui-next/packages/core/content/quests/other/q00.json',
      'coqui-next/packages/core/content/quests/q00.json',
    ]) {
      expect(isContentPath(bad), bad).toBe(false);
    }
  });

  it('is held by the build as exactly those files', () => {
    const held = contentFiles(repoRoot).filter((path) => path.startsWith('coqui-next/'));
    expect(held).toEqual([...pack].sort());
  });

  it('is emitted by a build, with the Ink', () => {
    const files: { fileName: string; source: Buffer }[] = [];
    const plugin = contentPlugin({ repoRoot, starterPack: null });
    (plugin.generateBundle as unknown as Generate).call({ emitFile: (file) => files.push(file) });
    const names = files.map((file) => file.fileName);
    for (const path of pack) expect(names, path).toContain(path);
    const ink = files.find((file) => file.fileName === `${FOLDER}/family_house.ink`);
    expect(ink?.source.toString()).toContain('VAR learner_is_girl');
  });

  it('is served by the dev server, the Ink as plain text', async () => {
    const plugin = contentPlugin({ repoRoot, starterPack: null });
    let middleware: ((request: unknown, response: unknown, next: () => void) => void) | undefined;
    (plugin.configureServer as unknown as (server: unknown) => void)({
      middlewares: { use: (fn: typeof middleware) => (middleware = fn) },
    });
    const ask = (path: string) =>
      new Promise<{ passed: boolean; status: number; type: string; body: string }>((done) => {
        const chunks: Buffer[] = [];
        let type = '';
        const response = Object.assign(
          new Writable({
            write(chunk: Buffer, _encoding, next) {
              chunks.push(chunk);
              next();
            },
          }),
          {
            statusCode: 0,
            setHeader: (name: string, value: string) => {
              if (name === 'Content-Type') type = value;
            },
          },
        );
        response.on('finish', () => {
          done({ passed: false, status: response.statusCode, type, body: Buffer.concat(chunks).toString() });
        });
        middleware?.({ url: `/${path}` }, response, () => {
          done({ passed: true, status: 0, type: '', body: '' });
        });
      });
    const ink = await ask(`${FOLDER}/family_house.ink`);
    expect([ink.passed, ink.status, ink.type]).toEqual([false, 200, 'text/plain; charset=utf-8']);
    expect(ink.body).toContain('VAR learner_is_girl');
    const world = await ask(`${FOLDER}/world.json`);
    expect([world.status, world.type]).toEqual([200, 'application/json; charset=utf-8']);
    const unlisted = await ask(`${FOLDER}/q16.json`);
    expect([unlisted.passed, unlisted.status]).toEqual([false, 404]);
  });
});

describe('the word pictures in a build', () => {
  const temp = mkdtempSync(join(tmpdir(), 'coqui-word-pictures-'));
  afterAll(() => {
    rmSync(temp, { recursive: true, force: true });
  });
  type Generate = (this: { emitFile: (file: { fileName: string }) => void }) => void;
  const emittedBy = (starterPack: string | null): string[] => {
    const files: string[] = [];
    const plugin = contentPlugin({ repoRoot, starterPack });
    (plugin.generateBundle as unknown as Generate).call({ emitFile: (file) => files.push(file.fileName) });
    return files;
  };
  const serve = async (starterPack: string | null, url: string) => {
    const plugin = contentPlugin({ repoRoot, starterPack });
    let middleware: ((request: unknown, response: unknown, next: () => void) => void) | undefined;
    (plugin.configureServer as unknown as (server: unknown) => void)({
      middlewares: { use: (fn: typeof middleware) => (middleware = fn) },
    });
    const chunks: Buffer[] = [];
    let type = '';
    const response = Object.assign(
      new Writable({
        write(chunk: Buffer, _encoding, done) {
          chunks.push(chunk);
          done();
        },
      }),
      {
        statusCode: 0,
        setHeader: (name: string, value: string) => {
          if (name === 'Content-Type') type = value;
        },
      },
    );
    return new Promise<{ passed: boolean; status: number; type: string; body: Buffer }>((done) => {
      const finish = (passed: boolean): void => {
        done({ passed, status: response.statusCode, type, body: Buffer.concat(chunks) });
      };
      response.on('finish', () => {
        finish(false);
      });
      middleware?.({ url }, response, () => {
        finish(true);
      });
    });
  };

  it('are the top-level pngs of historia/libros/word_assets only', () => {
    expect(isWordPicturePath('historia/libros/word_assets/casa.png')).toBe(true);
    expect(isWordPicturePath('historia/libros/word_assets/a1-word_2.png')).toBe(true);
    for (const bad of [
      'historia/libros/word_assets/../x.png',
      'historia/libros/word_assets/sub/casa.png',
      'historia/libros/word_assets/index.json',
      'historia/libros/word_assets/casa.jpg',
      'historia/datos/casa.png',
    ]) {
      expect(isWordPicturePath(bad), bad).toBe(false);
    }
  });

  it('are emitted only when there is no starter pack', () => {
    const pictures = emittedBy(null).filter(isWordPicturePath);
    expect(pictures.length).toBeGreaterThan(50);
    expect(pictures).toContain('historia/libros/word_assets/casa.png');
    expect(emittedBy(temp).filter(isWordPicturePath)).toEqual([]);
    expect(emittedBy(temp)).toEqual(contentFiles(repoRoot));
  });

  it('are served as image/png from the repository with no starter pack, and from the pack when set', async () => {
    const sent = await serve(null, '/historia/libros/word_assets/casa.png?v=1');
    expect(sent.passed).toBe(false);
    expect(sent.status).toBe(200);
    expect(sent.type).toBe('image/png');
    expect(sent.body.subarray(0, 4).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47]))).toBe(true);

    const missing = await serve(temp, '/historia/libros/word_assets/casa.png');
    expect([missing.passed, missing.status]).toEqual([false, 404]);

    mkdirSync(join(temp, 'historia/libros/word_assets'), { recursive: true });
    writeFileSync(join(temp, 'historia/libros/word_assets/pack_word.png'), 'pngbytes');
    const packed = await serve(temp, '/historia/libros/word_assets/pack_word.png');
    expect([packed.passed, packed.status, packed.type, packed.body.toString()]).toEqual([
      false,
      200,
      'image/png',
      'pngbytes',
    ]);
  });
});
