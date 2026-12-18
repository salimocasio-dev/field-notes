import { readFile, readdir, stat, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { chromium, type Browser } from 'playwright';
import { createServer, type Plugin } from 'vite';
import type { CompiledQuest } from '@coqui/world';
import type { HouseCandidate } from './family-house-content.ts';
import type { HouseCheckpoint } from './family-house-runtime.ts';
import type { HouseSpatial } from './family-house-spatial.ts';
import type { HouseBrowser } from './house-browser/page.ts';
import { planHouseVisual, type HouseVisualCase } from './family-house-visual-plan.ts';
import { fail, GateFailure, type Finding, type Verification } from './report.ts';

type Evidence = Awaited<ReturnType<HouseBrowser['show']>>;

export function inspectHouseFrame(entry: HouseVisualCase, evidence: Evidence, file: string): Finding[] {
  const findings: Finding[] = [];
  const issue = (rule: string, message: string, path: readonly string[]) =>
    findings.push({ file, rule, message, path: [entry.id, ...path] });
  const frame = evidence.frame;
  if (evidence.sceneId !== entry.snapshot.sceneId || !frame.webgl2 || typeof frame.gpu !== 'string' ||
      !/SwiftShader/iu.test(frame.gpu) || frame.width !== 390 || frame.height !== 844 ||
      frame.triangles <= 0 || frame.drawCalls <= 0 || frame.litCoverage < 0.05 || frame.range < 12) {
    issue('quest.visual.frame', `Missing or blank SwiftShader WebGL2 frame for ${entry.snapshot.sceneId}.`, ['frame']);
  }
  const targets = new Map(evidence.hits.map(({ target, ...hit }) => [`${target.kind}/${target.id}`, hit]));
  for (const { target, entityId } of entry.bindings) {
    const hit = targets.get(`${target.kind}/${target.id}`);
    const pick = hit?.pick;
    if (!pick || hit.attempts <= 0 || pick.id !== target.id || pick.kind !== target.kind ||
        !Number.isFinite(pick.x) || !Number.isFinite(pick.y) ||
        pick.x < 0 || pick.y < 0 || pick.x >= frame.width || pick.y >= frame.height) {
      issue('quest.visual.hitbox', `${entry.snapshot.sceneId}/${entityId} did not pick ${target.kind}/${target.id}. Observed: ${hit?.observed.join(', ') ?? 'no evidence'}.`,
        ['hits', entityId]);
    }
  }
  return findings;
}

async function modelFiles(candidate: HouseCandidate) {
  const configured = process.env['COQUI_QA_MODELS'];
  const dir = resolve(configured ?? join(candidate.repo, 'coqui-next/assets/models'));
  const files = await readdir(dir).catch((error: unknown) => {
    if (configured === undefined && error instanceof Error && 'code' in error && error.code === 'ENOENT') return [];
    throw error;
  });
  const models = new Map<string, string>();
  for (const file of files) {
    const id = /^([a-z0-9_]+)\.glb$/u.exec(file)?.[1];
    const path = join(dir, file);
    if (id && (await stat(path)).isFile()) models.set(id, path);
  }
  return models;
}

async function launchBrowser(): Promise<Browser> {
  const args = ['--mute-audio', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--enable-webgl'];
  const executablePath = process.env['COQUI_QA_CHROME'];
  if (executablePath) return chromium.launch({ args, executablePath });
  try {
    return await chromium.launch({ args });
  } catch (error) {
    if (!String(error).includes("Executable doesn't exist")) throw error;
    return chromium.launch({ args, channel: 'chrome' });
  }
}

export async function runHouseVisual(candidate: HouseCandidate, spatial: HouseSpatial, runtime: CompiledQuest,
  checkpoints: readonly HouseCheckpoint[], root: string, directory: string, artifacts: Verification['artifacts'],
  metrics: Record<string, unknown>) {
  const reportFile = join(directory, 'family-house-visual.json');
  const plan = planHouseVisual(candidate, spatial, runtime, checkpoints);
  const models = await modelFiles(candidate);
  const host = '127.0.0.1';
  const plugin: Plugin = {
    name: 'family-house-qa-models',
    configureServer(server) {
      server.middlewares.use((request, response, next) => {
        const id = /^\/qa-model\/([a-z0-9_]+)\.glb$/u.exec(request.url ?? '')?.[1];
        if (!id) { next(); return; }
        const path = models.get(id);
        if (!path) { response.statusCode = 404; response.end(); return; }
        void readFile(path).then((file) => {
          response.setHeader('Content-Type', 'model/gltf-binary');
          response.end(file);
        }).catch(() => { response.statusCode = 500; response.end(); });
      });
    },
  };
  const server = await createServer({
    root, cacheDir: join(directory, 'vite-cache'), configFile: false, envDir: false, logLevel: 'error',
    plugins: [plugin], server: { host, port: 0, strictPort: true, watch: null, hmr: false },
  });
  const browserErrors: string[] = [];
  const findings: Finding[] = [];
  const results: { id: string; sceneId: string; checkpoints: readonly number[]; bindings: readonly unknown[]; evidence: Evidence }[] = [];
  const sheets = new Map<string, string>();
  let browser: Browser | undefined;
  try {
    await server.listen();
    const address = server.httpServer?.address();
    // Each frame restores its own state. Keep adjacent audits in the same
    // room so the stage can reuse geometry while still rendering every checkpoint.
    const cases = [...plan.cases].sort((a, b) => a.snapshot.sceneId.localeCompare(b.snapshot.sceneId));
    const first = cases[0];
    if (!address || typeof address === 'string' || !first) return fail(reportFile, 'quest.visual.boot', 'Missing verifier server or browser case.');
    const url = `http://${host}:${String(address.port)}`;
    browser = await launchBrowser();
    const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, reducedMotion: 'reduce' });
    page.on('pageerror', ({ message }) => browserErrors.push(message));
    page.on('console', (message) => {
      if (message.type() === 'error' || /WebGL.*(?:INVALID_|OUT_OF_MEMORY|failed)/iu.test(message.text())) browserErrors.push(message.text());
    });
    page.on('requestfailed', (request) => browserErrors.push(`${request.url()}: ${request.failure()?.errorText ?? 'request failed'}`));
    page.on('response', (response) => {
      if (response.status() >= 400) browserErrors.push(`HTTP ${String(response.status())} ${response.url()}`);
    });
    await page.route('**/*', (route) => {
      const request = route.request().url();
      if (request.startsWith(`${url}/`) || /^(?:blob|data):/u.test(request)) return route.continue();
      browserErrors.push(`Unexpected remote resource ${request}`);
      return route.abort();
    });
    const response = await page.goto(`${url}/dev/quest/house-browser/index.html`, {
      waitUntil: 'commit', timeout: 120_000,
    });
    if (!response?.ok()) return fail(reportFile, 'quest.visual.boot', 'The Family House verifier page failed to load.');
    await page.waitForFunction(() => Object.hasOwn(window, 'houseQuestQa'), undefined, { timeout: 120_000 });
    await page.evaluate(({ snapshot, scenes, ids }) => window.houseQuestQa.initialize(snapshot, scenes, ids), {
      snapshot: first.snapshot, scenes: [...spatial.scenes.values()], ids: [...models.keys()],
    });
    for (const entry of cases) {
      const evidence = await page.evaluate(({ snapshot, shuttersOpen, targets }) =>
        window.houseQuestQa.show(snapshot, shuttersOpen, targets), {
        snapshot: entry.snapshot, shuttersOpen: entry.shuttersOpen,
        targets: [...new Map(entry.bindings.map(({ target }) => [`${target.kind}/${target.id}`, target])).values()],
      });
      const issues = inspectHouseFrame(entry, evidence, reportFile);
      findings.push(...issues);
      results.push({ id: entry.id, sceneId: entry.snapshot.sceneId, checkpoints: entry.checkpoints, bindings: entry.bindings, evidence });
      if (!sheets.has(entry.snapshot.sceneId)) {
        const file = join(directory, `${entry.snapshot.sceneId}.png`);
        await page.screenshot({ path: file });
        sheets.set(entry.snapshot.sceneId, file);
      }
    }
    await page.evaluate(() => { window.houseQuestQa.close(); });
  } catch (error) {
    if (error instanceof GateFailure) findings.push(...error.findings);
    else findings.push({ file: reportFile, rule: 'quest.visual.browser', path: [], message: error instanceof Error ? error.message : String(error) });
  } finally {
    try { await browser?.close(); } finally { await server.close(); }
  }
  const scenes = [...new Set(results.map(({ sceneId }) => sceneId))].sort();
  const observedCheckpoints = new Set(results.flatMap((result) => result.checkpoints));
  if (JSON.stringify(scenes) !== JSON.stringify(plan.expectedScenes) || observedCheckpoints.size !== plan.checkpointCount) {
    findings.push({ file: reportFile, rule: 'quest.visual.coverage', path: [],
      message: `Expected ${String(plan.checkpointCount)} checkpoints and scenes ${plan.expectedScenes.join(', ')}. Got ${String(observedCheckpoints.size)} checkpoints and ${scenes.join(', ')}.` });
  }
  for (const message of browserErrors) findings.push({ file: reportFile, rule: 'quest.visual.browser', path: [], message });
  await writeFile(reportFile, JSON.stringify({ scenes, expectedTargets: plan.targets, results, findings }, null, 2) + '\n');
  artifacts['visualReport'] = reportFile;
  artifacts['sceneFrames'] = [...sheets.values()];
  Object.assign(metrics, {
    scenes, frames: results.length, checkpoints: observedCheckpoints.size, targets: plan.targets.length,
    screenPicks: results.reduce((sum, result) => sum + result.evidence.hits.filter(({ pick }) => pick !== null).length, 0),
    blockedHitboxes: findings.filter(({ rule }) => rule === 'quest.visual.hitbox').length, glbModels: models.size,
  });
  if (findings.length) throw new GateFailure(findings);
}
