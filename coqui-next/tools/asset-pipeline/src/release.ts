import { existsSync, mkdirSync, mkdtempSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { build } from "vite";
import type { Plugin, Rolldown } from "vite";
import { stagedEntries } from "./archive.ts";
import { releaseAudio, uiFonts } from "./content.ts";
import type { Asset } from "./content.ts";
import { encode, encodeManifest, expect, fingerprint, json, list, object, parseFingerprint, read, repo, safePath, string, write } from "./io.ts";
import { identify, meshyNotice, noticeIndex, pinnedNotices, spdx } from "./licenses.ts";
import type { AssetDigest } from "./licenses.ts";
import { checkModel, modelLedgerPath, parseLedger } from "./models.ts";
import { nativeComponents, nativeNotices } from "./native-notices.ts";
import { checkSceneParity, verifyOfflineLoop } from "./offline.ts";
import { checkPackInventory, releasePackPath, trustedPacks } from "./packs.ts";
import { check } from "./pipeline.ts";
import { rooms, sceneRooms } from "./profile.ts";
import { bundledModules, houseRuntimeComponents, runtimeComponents, runtimeNotices, softwareIndex, workletAssets, workletNotice, workletPath } from "./software.ts";
import { verbatimNotices } from "./content.ts";

export const releaseReceipt = "release-receipt.json";
export const releaseSpdx = "licenses.spdx.json";
const town = "content/town/es/";
const dictionary = "coqui/app/assets/dictionary/";
const rawContent = /^(?:content\/(?:town|lines|games|check)\/.*\.json|historia\/(?:audio|cuentos|datos|libros)\/.*\.json|coqui\/app\/assets\/shell\/names\.json|coqui\/app\/assets\/dictionary\/(?:es-en\.tsv|NOTICE\.md))$/;
const rawHouseContent = /^coqui-next\/packages\/core\/content\/quests\/family_house\/(?:(?:world|q(?:0\d|1[0-5]))\.json|family_house\.ink)$/u;
const documentWorker = /^assets\/document-import\.worker-[\w-]+\.js$/;
const familyHouseInk = /^assets\/family-house-ink\.generated-[\w-]+\.js$/;

export function isReleaseChunk(path: string, houseMode: boolean): boolean {
  return /^assets\/[\w-]+\.js$/.test(path) || (houseMode && (documentWorker.test(path) || familyHouseInk.test(path)));
}
const houseWorkshop = { id: "house-workshop", name: "Private Coquí workshop assets", license: "NOASSERTION",
  scope: "Private assets for the Family House test build" };
const houseTextures = { id: "poly-haven-pbr", name: "Poly Haven PBR textures", license: "CC0-1.0",
  scope: "Family House materials, credited in textures/pbr/CREDITS.md", source: "https://polyhaven.com/license" };
const pbrPath = "textures/pbr/";
const pbrFiles = ["CREDITS.md", ...["cobblestone", "floor_terracotta", "patio_stone", "roof_terracotta", "stucco", "wood_dark"]
  .flatMap((material) => ["diff", "nor", "rough"].map((channel) => `${material}_${channel}.webp`))];

function sourceAssets(house?: readonly Asset[]) {
  const houseMode = house !== undefined;
  const publicAssets = houseMode ? pbrFiles.map((file) => {
    const path = pbrPath + file;
    return { path, component: houseTextures.id, bytes: read(repo, "coqui-next/apps/coqui/public/" + path) };
  }) : [];
  const notices = [...verbatimNotices(), meshyNotice(), ...pinnedNotices()];
  const { starter, extended } = parseLedger(read(repo, modelLedgerPath));
  const staged = [...releaseAudio().starter, ...notices, ...noticeIndex(notices), ...runtimeNotices(houseMode), ...nativeNotices(),
    // Capacitor sync writes these two zero-byte placeholders with the current plugin set.
    ...["cordova.js", "cordova_plugins.js"].map((path) => ({ path, bytes: Buffer.alloc(0), component: "coqui-app" })),
    { path: releasePackPath, component: "coqui-app", bytes: trustedPacks().bytes }];
  for (const asset of house ?? []) {
    const path = safePath(asset.path);
    expect(asset.component === houseWorkshop.id, `Invalid Family House component for ${path}`);
    expect(!isRepositoryContent(path, true) && path !== releaseSpdx && path !== releaseReceipt,
      `Family House asset collides with a release path: ${path}`);
    staged.push(asset);
  }
  return {
    starter, extended, staged, publicAssets,
    required: [
      ...staged,
      ...publicAssets,
      ...workletAssets(),
      ...["manifest", "audio_manifest", "dialogue_rules", "house_v4_turns", "items", "npcs", "town_layout", "numbers", "signs", "cast_voices"]
        .map((name) => repositoryContent(town + name + ".json")),
      ...Object.keys(sceneRooms).map((id) => repositoryContent(`${town}rooms/${id}.json`)),
      repositoryContent(dictionary + "es-en.tsv"),
      repositoryContent(dictionary + "NOTICE.md"),
    ],
  };
}

function isRepositoryContent(path: string, house: boolean): boolean {
  return rawContent.test(path) || (house && rawHouseContent.test(path));
}

function repositoryContent(path: string, house = false): Asset {
  expect(isRepositoryContent(path, house), `Uncredited repository content: ${path}`);
  return { path, component: path.startsWith(dictionary) ? "dictionary" : path.startsWith(town) ? "town" : "coqui-app",
    bytes: read(repo, path) };
}

function releaseDocument(assets: AssetDigest[], bundled: Map<string, string[]>, house: boolean) {
  const workletComponents = ["libsamplerate"];
  const relationships = new Map([...bundled, [workletPath, workletComponents], [workletNotice, workletComponents]]);
  if (assets.some(({ path }) => path === "notices/MIT-React.txt")) {
    relationships.set("notices/MIT-React.txt", ["react-dom", "scheduler"]);
  }
  return encodeManifest(spdx(assets, {
    name: "Coqui offline starter release", components: [...runtimeComponents, ...nativeComponents(),
      ...(house ? [houseWorkshop, houseTextures, ...houseRuntimeComponents()] : [])],
    bundled: relationships,
  }), ["files", "relationships"], 2);
}

export function checkReleaseEntries(root: string, assets: AssetDigest[]): void {
  const actual = new Set(stagedEntries(root).map(({ path }) => path));
  for (const entry of assets) {
    expect(actual.delete(entry.path), `Missing or duplicate release file: ${entry.path}`);
    const bytes = read(root, entry.path);
    expect(encode(fingerprint(bytes)).equals(encode(parseFingerprint(entry, entry.path, 0))), `Release checksum mismatch: ${entry.path}`);
  }
  actual.delete(releaseSpdx);
  expect(actual.size === 0, `Uncredited release files: ${[...actual].join(", ")}`);
}

export function verifyRelease(root: string, house?: readonly Asset[]) {
  const houseMode = house !== undefined;
  const receipt = object(json(read(root, releaseReceipt)), "release receipt");
  expect(receipt["schemaVersion"] === 1, "Unsupported release receipt");
  const entries = list(receipt["files"], "release files").map((value): AssetDigest => {
    const row = object(value, "asset");
    const path = safePath(string(row["path"], "release path"));
    expect(path !== releaseSpdx && path !== releaseReceipt, `Circular release reference: ${path}`);
    return { path, component: string(row["component"], path), ...parseFingerprint(row, path, 0) };
  });
  entries.push(identify({ path: releaseReceipt, component: "coqui-app", bytes: read(root, releaseReceipt) }));
  checkReleaseEntries(root, entries);
  const byPath = new Map(entries.map((entry) => [entry.path, entry]));
  const bundled = new Map(Object.entries(object(receipt["bundled"], "Vite chunks")).map(([path, modules]) => {
    expect(byPath.get(path)?.component === "coqui-app" && isReleaseChunk(path, houseMode), `Invalid Vite chunk: ${path}`);
    return [path, list(modules, path).map((value) => string(value, path))] as const;
  }));
  expect(bundled.size > 0 && byPath.has("index.html"), "Missing app build output");
  if (houseMode) expect([...bundled.keys()].filter((path) => documentWorker.test(path)).length === 1, "Missing or duplicate document import worker");
  const { starter, required } = sourceAssets(house);
  const mandatory = [...required, softwareIndex([...new Set([...bundled.values()].flat())].sort(), houseMode)].map(identify);
  const trusted = new Map<string, AssetDigest>();
  for (const asset of [...mandatory, ...starter.map(({ id, output }) => ({ path: `models/${id}.glb`, component: "models", ...output }))]) {
    expect(!trusted.has(asset.path), `Duplicate release input: ${asset.path}`);
    trusted.set(asset.path, asset);
  }
  for (const [path, entry] of trusted) expect(encode(byPath.get(path)).equals(encode(entry)),
    `Missing or mismatched starter input: ${path}`);
  for (const entry of entries) {
    const { path } = entry;
    if (trusted.has(path) || bundled.has(path) || path === releaseReceipt) continue;
    if (isRepositoryContent(path, houseMode)) {
      expect(encode(entry).equals(encode(identify(repositoryContent(path, houseMode)))), `Repository bytes changed: ${path}`);
    } else if (path.endsWith(".ttf")) expect(uiFonts().some((font) => font.component === entry.component &&
      fingerprint(font.bytes).sha256 === entry.sha256), `Uncredited Vite font: ${path}`);
    else expect(entry.component === "coqui-app" && (path === "index.html" || /^assets\/[\w-]+\.css$/.test(path)), `Unexpected release path: ${path}`);
  }
  expect(read(root, releaseSpdx).equals(releaseDocument(entries, bundled, houseMode)), "Release SPDX does not cover the assembled files");
  return { entries: entries.length + 1, models: houseMode ? entries.filter(({ path }) => path.endsWith(".glb")).length : starter.length, rooms: rooms.length,
    audio: entries.filter(({ path }) => path.endsWith(".mp3")).length };
}

export async function assemble(modelsRoot: string, destination: string, house?: readonly Asset[]) {
  const houseMode = house !== undefined;
  expect(!existsSync(destination), "Expected a fresh release destination");
  await check({ modelsDir: modelsRoot });
  await checkSceneParity();
  checkPackInventory();
  const { starter, staged, publicAssets } = sourceAssets(house);
  const parent = mkdtempSync(join(dirname(destination), ".coqui-release-"));
  const stage = join(parent, "inputs");
  const dist = join(parent, "dist");
  const previous = process.env["COQUI_STARTER_PACK_DIR"];
  const nodeEnv = process.env["NODE_ENV"];
  const approved = new Map<string, AssetDigest>();
  const bundled = new Map<string, string[]>();
  const workers = new Map<string, { bytes: Buffer; modules: string[] }>();
  const add = (asset: Asset) => {
    expect(!approved.has(asset.path), `Duplicate release input: ${asset.path}`);
    approved.set(asset.path, identify(asset));
  };
  try {
    mkdirSync(stage);
    for (const row of starter) {
      const filename = row.id + ".glb";
      const bytes = read(modelsRoot, filename);
      checkModel(row, bytes);
      staged.push({ path: "models/" + filename, bytes, component: "models" });
    }
    for (const asset of staged) { add(asset); write(stage, asset.path, asset.bytes); }
    const fonts = new Map(uiFonts().map((asset) => [fingerprint(asset.bytes).sha256, asset.component]));
    const worklet = new Map(workletAssets().map((asset) => [asset.path, asset]));
    function auditOutputs(_options: unknown, outputs: Rolldown.OutputBundle) {
      for (const item of Object.values(outputs)) {
        const path = safePath(item.fileName);
        const bytes = Buffer.from(item.type === "chunk" ? item.code : item.source);
        if (houseMode) expect(read(dist, path).equals(bytes), `Written Vite output differs from the audited bundle: ${path}`);
        if (item.type === "chunk") {
          bundled.set(path, bundledModules(Object.keys(item.modules), houseMode));
          add({ path, component: "coqui-app", bytes });
          continue;
        }
        if (houseMode && documentWorker.test(path)) {
          const worker = workers.get(path);
          expect(worker && worker.bytes.equals(bytes), `Missing audit or changed Vite worker: ${path}`);
          bundled.set(path, worker.modules);
          add({ path, component: "coqui-app", bytes });
          continue;
        }
        const canonical = worklet.get(path) ?? (isRepositoryContent(path, houseMode) ? repositoryContent(path, houseMode) : undefined);
        if (canonical) {
          expect(canonical.bytes.equals(bytes), `Vite changed canonical input: ${path}`);
          add(canonical);
          continue;
        }
        const component = fonts.get(fingerprint(bytes).sha256);
        if (component && path.endsWith(".ttf")) add({ path, bytes, component });
        else {
          expect(path === "index.html" || /^assets\/[\w-]+\.css$/.test(path), `Uncredited Vite output: ${path}`);
          add({ path, bytes, component: "coqui-app" });
        }
      }
    }
    const audit: Plugin = {
      name: "coqui-release-license-inventory",
      enforce: "post",
      // Vite finalizes import preloads during generateBundle. Audit the finalized chunks in house mode.
      ...(houseMode ? { writeBundle: { order: "post", handler: auditOutputs } } : { generateBundle: auditOutputs }),
    };
    process.env["COQUI_STARTER_PACK_DIR"] = stage;
    process.env["NODE_ENV"] = "production";
    const workerAudit: Plugin = {
      name: "coqui-release-worker-license-inventory",
      enforce: "post",
      generateBundle(_options, outputs) {
        for (const item of Object.values(outputs)) {
          if (item.type !== "chunk" || !documentWorker.test(item.fileName)) continue;
          expect(!workers.has(item.fileName), `Duplicate Vite worker output: ${item.fileName}`);
          workers.set(item.fileName, { bytes: Buffer.from(item.code), modules: bundledModules(Object.keys(item.modules), true) });
        }
      },
    };
    await build({ root: join(repo, "coqui-next/apps/coqui"), configLoader: "runner", plugins: [audit], mode: "production",
      ...(houseMode ? { worker: { plugins: () => [workerAudit] } } : {}),
      build: { outDir: dist, emptyOutDir: false, reportCompressedSize: false }, logLevel: "warn" });
    for (const asset of publicAssets) {
      expect(read(dist, asset.path).equals(asset.bytes), `Vite changed canonical public asset: ${asset.path}`);
      add(asset);
    }
    const notices = softwareIndex([...new Set([...bundled.values()].flat())].sort(), houseMode);
    add(notices);
    write(dist, notices.path, notices.bytes);
    const files = [...approved.values()].sort((a, b) => a.path < b.path ? -1 : Number(a.path > b.path));
    const receipt = encodeManifest({ schemaVersion: 1, bundled: Object.fromEntries(bundled), files }, ["files"]);
    write(dist, releaseReceipt, receipt);
    write(dist, releaseSpdx, releaseDocument([...files, identify({ path: releaseReceipt, component: "coqui-app", bytes: receipt })], bundled, houseMode));
    const result = verifyRelease(dist, house);
    const journeys = await verifyOfflineLoop(dist);
    expect(!existsSync(destination), "Release destination appeared during assembly");
    renameSync(dist, destination);
    return { ...result, journeys };
  } finally {
    if (previous === undefined) delete process.env["COQUI_STARTER_PACK_DIR"];
    else process.env["COQUI_STARTER_PACK_DIR"] = previous;
    if (nodeEnv === undefined) delete process.env["NODE_ENV"];
    else process.env["NODE_ENV"] = nodeEnv;
    rmSync(parent, { recursive: true, force: true });
  }
}
