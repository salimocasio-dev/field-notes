import { mkdirSync, writeFileSync } from "node:fs";
import { archiveFormat, checkBudget, compress, maxStarterBytes, stagedEntries } from "./archive.ts";
import { dayOneAudio, dictionary, houseRooms, sceneBudgets, uiFonts, verbatimNotices } from "./content.ts";
import type { Asset } from "./content.ts";
import { digest, encode, encodeManifest, expect, fingerprint, integer, json, manifestRoot, noticeRoot, object, read, repo, string, write } from "./io.ts";
import { identify, meshyNotice, noticeIndex, pinnedNotices, spdx } from "./licenses.ts";
import type { AssetDigest } from "./licenses.ts";
import { checkModel, modelLedgerPath, parseLedger } from "./models.ts";
import { mobile } from "./profile.ts";

const receiptPath = `${manifestRoot}starter-assets.json`;
const measurementPath = `${manifestRoot}starter-measurement.json`;
const manifestPath = `${manifestRoot}licenses.spdx.json`;
const spdxArchivePath = "manifests/licenses.spdx.json";

function collect() {
  const { starter: models, starterLedger } = parseLedger(read(repo, modelLedgerPath));
  const rooms = houseRooms(models);
  const audio = dayOneAudio();
  const verbatim = [...verbatimNotices(), meshyNotice()];
  const notices = [...verbatim, ...pinnedNotices()];
  const generatedNotices = [...verbatim, ...noticeIndex(notices)];
  const repositoryAssets = [
    dictionary(), ...uiFonts(), ...rooms.map(({ asset }) => asset), ...audio.assets,
    ...notices, ...generatedNotices.filter(({ path }) => path === "notices/README.md"),
  ];
  const inventory: AssetDigest[] = [
    ...repositoryAssets.map(identify),
    ...models.map(({ id, output }) => ({ path: `models/${id}.glb`, component: "models", ...output })),
  ].sort((a, b) => a.path < b.path ? -1 : Number(a.path > b.path));
  const license = encodeManifest(spdx(inventory), ["files", "relationships"], 2);
  const sourceDigest = digest(encode({
    modelLedger: digest(starterLedger),
    stagedFiles: [...inventory, { path: spdxArchivePath, ...fingerprint(license) }],
  }));
  const generatedFiles = new Map([
    ...generatedNotices.map(({ path, bytes }) => [noticeRoot + path.slice("notices/".length), bytes] as const),
    [manifestPath, license] as const,
  ]);
  return {
    models, repositoryAssets: [...repositoryAssets, { path: spdxArchivePath, bytes: license, component: "town" }],
    generatedFiles, inventory, audio, rooms, sourceDigest,
  };
}

function blobEntries(assets: Asset[]) {
  return assets.map(({ path, bytes }) => ({ path, size: bytes.length, data: bytes }));
}

function fullAssets(data: ReturnType<typeof collect>, readModel: (path: string) => Buffer): Asset[] {
  const privateAssets = data.models.map((row) => {
    const path = `models/${row.id}.glb`;
    const bytes = readModel(path);
    checkModel(row, bytes);
    return { path, bytes, component: "models" };
  });
  return [...data.repositoryAssets, ...privateAssets];
}

interface Measurement {
  compressedBytes: number;
  sha256: string;
}

function measurement(value: unknown): Measurement {
  const supplied = object(value, "starter measurement");
  const compressedBytes = integer(supplied["compressedBytes"], "compressed starter bytes", 1);
  checkBudget(compressedBytes);
  const sha256 = string(supplied["sha256"], "archive SHA-256");
  expect(/^[a-f0-9]{64}$/.test(sha256), "Invalid starter archive SHA-256");
  return { compressedBytes, sha256 };
}

function report(data: ReturnType<typeof collect>, archive: Measurement) {
  return {
    schemaVersion: 1,
    starter: {
      format: archiveFormat,
      maxCompressedBytes: maxStarterBytes,
      inputsSha256: data.sourceDigest,
      entries: data.inventory.length + 1,
      measured: measurement(archive),
    },
    mobile,
    modelCount: data.models.length,
    rooms: data.rooms.map(({ budget }) => budget),
    dayOneAudio: {
      recorded: data.audio.recorded,
      planned: data.audio.planned,
    },
  };
}

function readReceipt(data: ReturnType<typeof collect>) {
  const bytes = read(repo, measurementPath);
  const starter = object(json(bytes), "starter measurement");
  expect(starter["inputsSha256"] === data.sourceDigest, "Starter receipt is stale for current assets. Regenerate with the actual private models.");
  const measured = measurement(starter["measured"]);
  expect(bytes.equals(encode({ inputsSha256: data.sourceDigest, measured })), "Invalid starter measurement record");
  return measured;
}

function verifyMeasurement(matches: Measurement, actual: Measurement): void {
  expect(encode(matches).equals(encode(measurement(actual))), "Actual starter archive differs from the pinned measurement");
}

function verifyGenerated(data: ReturnType<typeof collect>) {
  const measured = readReceipt(data);
  const current = report(data, measured);
  const expected = new Map(data.generatedFiles);
  expected.set(receiptPath, encode(current));
  checkGenerated(expected, (path) => read(repo, path));
  return current;
}

export function checkGenerated(expected: ReadonlyMap<string, Buffer>, readOutput: (path: string) => Buffer): void {
  for (const [path, bytes] of expected) expect(readOutput(path).equals(bytes), `Generated asset is stale: ${path}`);
}

export async function generate(modelsDir: string, archivePath?: string) {
  const data = collect();
  const assets = fullAssets(data, (path) => read(modelsDir, path.slice("models/".length)));
  const archive = await compress(blobEntries(assets), archivePath !== undefined);
  const current = report(data, archive);
  if (archivePath) writeFileSync(archivePath, archive.archive, { flag: "wx" });
  for (const [path, bytes] of data.generatedFiles) write(repo, path, bytes);
  write(repo, measurementPath, encode({ inputsSha256: data.sourceDigest, measured: current.starter.measured }));
  write(repo, receiptPath, encode(current));
  return current;
}

export function stage(modelsDir: string, destination: string) {
  const data = collect();
  verifyGenerated(data);
  const assets = fullAssets(data, (path) => read(modelsDir, path.slice("models/".length)));
  // Fail if the destination already exists so an older stage cannot contribute stray files.
  mkdirSync(destination);
  for (const asset of assets) write(destination, asset.path, asset.bytes);
  return assets.length;
}

export async function check(options: { modelsDir?: string; stageDir?: string }) {
  const data = collect();
  const { starter, extended } = parseLedger(read(repo, modelLedgerPath));
  const budgets = sceneBudgets(starter, extended);
  const current = verifyGenerated(data);
  let verified: Measurement | undefined;
  if (options.modelsDir !== undefined) {
    const modelsDir = options.modelsDir;
    const assets = fullAssets(data, (path) => read(modelsDir, path.slice("models/".length)));
    verified = await compress(blobEntries(assets));
    verifyMeasurement(current.starter.measured, verified);
  }
  if (options.stageDir !== undefined) {
    const root = options.stageDir;
    const assets = fullAssets(data, (path) => read(root, path));
    for (const { path, bytes } of assets) {
      expect(read(root, path).equals(bytes), `Staged bytes differ from the starter inventory: ${path}`);
    }
    const staged = stagedEntries(root);
    verified = await compress(staged);
    if (staged.length === assets.length) verifyMeasurement(current.starter.measured, verified);
  }
  return { current, verified, budgets };
}
