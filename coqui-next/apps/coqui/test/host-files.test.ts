// @vitest-environment node
import { readFileSync } from 'node:fs';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { LIBSAMPLERATE_ASSET, LIBSAMPLERATE_WORKLET_GIT_BLOB } from '@coqui/platform';
import { nocheColors } from '@coqui/ui';
import { afterAll, describe, expect, it } from 'vitest';

import config from '../capacitor.config.ts';
import { contentFiles, hasModels, isContentPath, starterPackFolder } from '../vite/content.ts';
import { DEV_CSP, devContentSecurityPolicy } from '../vite/csp.ts';
import { requestPath } from '../vite/serve.ts';
import { gitBlobHash, readWorklet, WORKLET_SOURCE, workletPlugin } from '../vite/worklet.ts';
import { repoRoot } from './helpers.ts';

const html = readFileSync(resolve(process.cwd(), 'index.html'), 'utf8');

const CSP =
  "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; " +
  "img-src 'self' data: blob: https://i.ytimg.com; font-src 'self'; media-src 'self' blob:; " +
  "connect-src 'self' blob: data:; worker-src 'self' blob:; frame-src https://www.youtube-nocookie.com; " +
  "object-src 'none'; base-uri 'none'; form-action 'none'";

describe('index.html', () => {
  it('is never translated by the browser', () => {
    expect(html).toContain('<html lang="en" translate="no">');
    expect(html).toContain('<meta name="google" content="notranslate" />');
    expect(html).toContain('viewport-fit=cover');
  });

  it('carries the strict policy before anything that loads', () => {
    const policy = /http-equiv="Content-Security-Policy"\s+content="([^"]*)"/u.exec(html);
    expect(policy?.[1]).toBe(CSP);
    expect(html.indexOf('Content-Security-Policy')).toBeLessThan(html.indexOf('<script'));
  });

  it('has no inline script or style', () => {
    expect(html).not.toMatch(/<style|\sstyle=|\son[a-z]+=/iu);
    for (const [, attributes, body] of html.matchAll(/<script([^>]*)>([\s\S]*?)<\/script>/giu)) {
      expect(attributes).toContain('src=');
      expect(body).toBe('');
    }
  });

  it('is relaxed only by the dev server', () => {
    const plugin = devContentSecurityPolicy();
    const apply = plugin.apply as (
      config: unknown,
      env: { command: string; isPreview?: boolean },
    ) => boolean;
    expect(apply({}, { command: 'serve' })).toBe(true);
    expect(apply({}, { command: 'serve', isPreview: true })).toBe(false);
    expect(apply({}, { command: 'build' })).toBe(false);
    const transform = plugin.transformIndexHtml as (page: string) => string;
    expect(transform(html)).toContain(`content="${DEV_CSP}"`);
  });
});

describe('capacitor.config.ts', () => {
  it('names no server to load the app from', () => {
    expect(config).not.toHaveProperty('server');
    expect(JSON.stringify(config)).not.toMatch(/allowNavigation|cleartext|"url"/u);
    expect(config.appId).toBe('dev.salimocasio.coqui');
    expect(config.includePlugins).toEqual(['@coqui/platform']);
    expect(config.webDir).toBe('dist');
  });

  it('puts the Noche ground behind the page, on both hosts', () => {
    expect(config.backgroundColor).toBe(nocheColors.ground);
    const android = readFileSync(
      resolve(process.cwd(), 'android/app/src/main/res/values/colors.xml'),
      'utf8',
    );
    expect(android).toContain(`<color name="noche_ground">${nocheColors.ground}</color>`);
  });
});

describe('iOS host', () => {
  const file = (name: string) => readFileSync(resolve(process.cwd(), 'ios/App/App', name), 'utf8');

  it('holds the app upright, whatever Info.plist allows', () => {
    expect(file('CoquiViewController.swift')).toMatch(
      /override var supportedInterfaceOrientations: UIInterfaceOrientationMask \{ \.portrait \}/u,
    );
    // Landscape stays allowed there for the video player of M28.
    expect(file('Info.plist')).toContain('UIInterfaceOrientationLandscapeLeft');
    expect(file('SceneDelegate.swift')).toContain('rootViewController = CoquiViewController()');
  });
});

describe('worklet', () => {
  const options = { repoRoot, asset: LIBSAMPLERATE_ASSET, gitBlob: LIBSAMPLERATE_WORKLET_GIT_BLOB };

  it('is emitted byte for byte, with its licence', () => {
    const emitted: { fileName: string; source: Buffer }[] = [];
    const generate = workletPlugin(options).generateBundle as unknown as (this: {
      emitFile: (file: { fileName: string; source: Buffer }) => void;
    }) => void;
    generate.call({ emitFile: (file) => emitted.push(file) });
    const [worklet, licence] = emitted;
    expect(worklet?.fileName).toBe(LIBSAMPLERATE_ASSET);
    expect(worklet?.source.equals(readFileSync(join(repoRoot, WORKLET_SOURCE)))).toBe(true);
    expect(gitBlobHash(worklet?.source ?? Buffer.alloc(0))).toBe(LIBSAMPLERATE_WORKLET_GIT_BLOB);
    expect(licence?.fileName).toMatch(/LICENSE$/u);
  });

  it('refuses a copy that is not the expected one', () => {
    expect(() => readWorklet({ ...options, gitBlob: '0'.repeat(40) })).toThrow(/git blob/u);
  });
});

describe('content', () => {
  const temp = mkdtempSync(join(tmpdir(), 'coqui-app-test-'));
  afterAll(() => {
    rmSync(temp, { recursive: true, force: true });
  });

  it('copies the text the loaders read, and no audio, models or other files', () => {
    const files = contentFiles(repoRoot);
    for (const expected of [
      'content/town/es/manifest.json',
      'historia/datos/curso.json',
      'coqui/app/assets/shell/names.json',
      'coqui/app/assets/dictionary/es-en.tsv',
    ]) {
      expect(files).toContain(expected);
    }
    expect(files.filter((path) => !/\.(?:json|tsv|md|ink)$/u.test(path))).toEqual([]);
  });

  it.each([
    '/content/town/es/%2e%2e/%2e%2e/%2e%2e/package.json',
    '/content/../package.json',
    '/content/town/es/..%2f..%2fsecret.json',
    '/content/town/es/.env.json',
    '/content\\town',
    '//',
    '/%E0%A4%A',
  ])('serves nothing for %s', (url) => {
    const path = requestPath(url);
    expect(path === null || !isContentPath(path)).toBe(true);
  });

  it('allows only the content folders', () => {
    for (const path of [
      'package.json',
      'coqui/app/pubspec.yaml',
      'historia/audio/es/hola.mp3',
      'content/town/es/model.glb',
    ]) {
      expect(isContentPath(path)).toBe(false);
    }
  });

  it('fails clearly for a starter pack folder that is not there', () => {
    expect(starterPackFolder(undefined)).toBeNull();
    expect(starterPackFolder('')).toBeNull();
    expect(() => starterPackFolder(join(temp, 'missing'))).toThrow('COQUI_STARTER_PACK_DIR');
    expect(starterPackFolder(temp)).toBe(temp);
    expect(hasModels(temp)).toBe(false);
    expect(hasModels(null)).toBe(false);
  });
});
