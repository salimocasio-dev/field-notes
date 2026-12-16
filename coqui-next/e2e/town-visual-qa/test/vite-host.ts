import { randomUUID } from 'node:crypto';
import { readFile, readdir, rm, stat } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { build, createServer, type Plugin } from 'vite';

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
    server: {
      host, port: 0, strictPort: true, hmr: false,
      watch: { ignored: ['**/test-results/**', '**/dist/**'] },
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
    return { url: `http://${host}:${String(address.port)}`, modelCount: models.size, close };
  } catch (error) {
    await close();
    throw error;
  }
}

export async function buildRelease(outDir: string) {
  // Vite's server defaults NODE_ENV to development when both APIs run in
  // the same process. Compile with the same environment as a release CLI build.
  const previous = process.env['NODE_ENV'];
  process.env['NODE_ENV'] = 'production';
  try {
    await build({ configFile: false, root, mode: 'production', build: { outDir, emptyOutDir: true } });
  } finally {
    if (previous === undefined) delete process.env['NODE_ENV'];
    else process.env['NODE_ENV'] = previous;
  }
  let files = 0;
  const productionMarkers = new Set<string>();
  async function scan(dir: string): Promise<void> {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
      const path = resolve(dir, entry.name);
      if (entry.isDirectory()) await scan(path);
      if (entry.isFile() && /\.(?:html|[cm]?js|map)$/.test(entry.name)) {
        files += 1;
        const source = await readFile(path, 'utf8');
        for (const marker of [['__COQUI', 'QA__'].join('_'), 'coqui-qa-command', 'Expected one kitchen mug hit proxy']) {
          if (source.includes(marker)) throw new Error(`Development marker ${marker} leaked into ${path}`);
        }
        for (const marker of ['webglUnavailable', 'pickTargetAtScreenPos', 'family_house_front']) {
          if (source.includes(marker)) productionMarkers.add(marker);
        }
      }
    }
  }
  await scan(outDir);
  if (files < 2 || productionMarkers.size !== 3) throw new Error('Production artifacts lack the real stage entry');
  return { files, productionMarkers: [...productionMarkers], outDir };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  console.log(await buildRelease(resolve(root, 'dist')));
}
