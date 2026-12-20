import { randomUUID } from 'node:crypto';
import { readFile, readdir, rm, stat } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { build, createServer, type Plugin } from 'vite';
import type * as QuestRunner from './quest-run.ts';

const root = resolve(import.meta.dirname, '..');
const repo = resolve(root, '../../..');
const host = '127.0.0.1';

async function findModels() {
  const configured = process.env['COQUI_QA_MODELS'];
  const directory = resolve(configured || resolve(repo, 'coqui-next/assets/models'));
  const files = await readdir(directory).catch((error: unknown) => {
    if (!configured && (error as NodeJS.ErrnoException).code === 'ENOENT') return [];
    throw error;
  });
  const models = new Map<string, string>();
  for (const filename of files) {
    if (!/^[a-z0-9_]+\.glb$/.test(filename)) continue;
    const file = resolve(directory, filename);
    if ((await stat(file)).isFile()) models.set(filename.slice(0, -4), file);
  }
  return models;
}

export async function startHost() {
  const models = await findModels();
  const data: Plugin = {
    name: 'qa-local-town-data',
    configureServer(server) {
      server.middlewares.use((request, response, next) => {
        const path = new URL(request.url ?? '/', 'http://127.0.0.1').pathname;
        if (path === '/qa-model-index') {
          response.setHeader('Content-Type', 'application/json');
          response.end(JSON.stringify([...models.keys()]));
          return;
        }
        const content = /^\/qa-content\/(content\/town\/(?:[a-zA-Z0-9_-]+\/)+[a-zA-Z0-9_.-]+\.json)$/.exec(path)?.[1];
        const asset = /^\/qa-model\/([a-z0-9_]+)\.glb$/.exec(path)?.[1];
        if (!content && !asset) {
          next();
          return;
        }
        const filename = content ? resolve(repo, content) : models.get(asset ?? '');
        if (!filename) {
          response.statusCode = 404;
          response.end('Unknown local asset');
          return;
        }
        void readFile(filename).then((bytes) => {
          response.setHeader('Content-Type', content ? 'application/json' : 'model/gltf-binary');
          response.end(bytes);
        }).catch((error: unknown) => {
          if (content && (error as NodeJS.ErrnoException).code === 'ENOENT') {
            // TownPackLoader probes optional files. Distinguish a missing file
            // from server errors without generating browser HTTP errors.
            response.setHeader('X-QA-Missing-Content', '1');
          } else {
            response.statusCode = 500;
          }
          response.end();
        });
      });
    },
  };
  const cacheDir = resolve(root, 'test-results/.vite', randomUUID());
  const server = await createServer({
    configFile: false, root, plugins: [data], cacheDir,
    // The workspace root links core packages only. Ask Vite to resolve the feature's
    // package directory through its public exports, just as it does for the app.
    resolve: { alias: { '@coqui/feature-town': resolve(root, '../../packages/features/town') } },
    // Browser routing disables the HTTP cache. Bundle the linked workspace modules once
    // instead of serving hundreds of source requests on every fresh Chromium page.
    optimizeDeps: { include: ['@coqui/contracts', '@coqui/content', '@coqui/town-stage', '@coqui/world',
      '@coqui/progress', '@coqui/ui', '@coqui/wiring', '@coqui/testing', '@coqui/feature-town'] },
    ssr: { noExternal: /^@coqui\// },
    server: {
      host, port: 0, strictPort: true, hmr: false,
      watch: { ignored: ['**/test-results/**', '**/playwright-report/**', '**/dist/**'] },
    },
  });
  const close = async () => {
    try {
      await server.close();
    } finally {
      await rm(cacheDir, { recursive: true, force: true });
    }
  };
  try {
    await server.listen();
    const address = server.httpServer?.address();
    if (!address || typeof address === 'string') throw new Error('No loopback Vite port');
    // The Node quest uses the same workspace TypeScript sources as the browser.
    // Vite resolves their extensionless imports and development-only exports.
    const loadQuestRun = async () => (await server.ssrLoadModule('/test/quest-run.ts')) as typeof QuestRunner;
    return { url: `http://${host}:${String(address.port)}`, modelCount: models.size, close, loadQuestRun };
  } catch (error) {
    await close();
    throw error;
  }
}

export async function buildRelease(outDir: string) {
  // Vite's server defaults NODE_ENV to development when both APIs run in
  // the same process. Compile with the same environment as a release CLI build.
  const previous = process.env['NODE_ENV'];
  const appRoot = resolve(repo, 'coqui-next/apps/coqui');
  const appOut = `${outDir}-app`;
  process.env['NODE_ENV'] = 'production';
  try {
    await build({ configFile: false, root, mode: 'production', build: { outDir, emptyOutDir: true } });
    await build({ configFile: resolve(appRoot, 'vite.config.ts'), configLoader: 'runner', root: appRoot,
      mode: 'production', build: { outDir: appOut, emptyOutDir: true } });
  } finally {
    if (previous === undefined) delete process.env['NODE_ENV'];
    else process.env['NODE_ENV'] = previous;
  }
  const devMarkers = [
    '__HOUSE_QA__', '__HOUSE_AUDIT__', '__COQUI_QA__', 'coqui-qa-command', 'Expected one kitchen mug hit proxy', '__GAME_QA__',
    'auditRaycastHitbox', 'auditSpatialLayout', 'auditBeaconAlignment', 'auditRenderHealth',
    'qa-kitchen-tour', 'qa-focus-objective', 'town-quest-overlay', 'quest-host', 'quest-fixture',
  ];
  async function verify(directory: string) {
    let files = 0;
    const productionMarkers = new Set<string>();
    async function scan(dir: string): Promise<void> {
      for (const entry of await readdir(dir, { withFileTypes: true })) {
        const path = resolve(dir, entry.name);
        if (entry.isDirectory()) await scan(path);
        if (devMarkers.some((marker) => entry.name.includes(marker))) throw new Error(`Development filename leaked into ${path}`);
        if (entry.isFile() && /\.(?:html|[cm]?js|css|map)$/.test(entry.name)) {
          files += 1;
          const source = await readFile(path, 'utf8');
          for (const marker of devMarkers) {
            if (source.includes(marker)) throw new Error(`Development marker ${marker} leaked into ${path}`);
          }
          for (const marker of ['webglUnavailable', 'pickTargetAtScreenPos', 'family_house_front']) {
            if (source.includes(marker)) productionMarkers.add(marker);
          }
        }
      }
    }
    await scan(directory);
    if (files < 2 || productionMarkers.size !== 3) throw new Error(`Production artifacts lack the real stage: ${directory}`);
    return { files, productionMarkers: [...productionMarkers], outDir: directory, qaReferences: 0 };
  }
  return { harness: await verify(outDir), app: await verify(appOut) };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  console.log(await buildRelease(resolve(root, 'dist', 'harness')));
}
