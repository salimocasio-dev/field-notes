import { constants, copyFileSync, lstatSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { archiveFormat, checkBudget, compress, verifyPack } from "./archive.ts";
import { releaseAudio } from "./content.ts";
import type { Asset } from "./content.ts";
import { encode, encodeManifest, expect, integer, json, object, parseFingerprint, read, repo, string, write } from "./io.ts";
import { identify, meshyNotice, spdx } from "./licenses.ts";
import { checkModel, modelLedgerPath, parseLedger } from "./models.ts";

export const packIds = ["town_extended", "town_audio"] as const;
export const townPackId = "town_workshop";
export const townPackPinPath = "coqui-next/assets/packs/town-workshop.json";
type LegacyPackId = typeof packIds[number];
export type PackId = LegacyPackId | typeof townPackId;
export const releasePackPath = "packs/optional-media.json";
const metadataPath = "coqui-next/assets/" + releasePackPath;

export function mediaId(value: string | undefined): PackId {
  if (value === townPackId) return townPackId;
  const id = packIds.find((id) => value === id);
  expect(id, "Expected --id town_extended, town_audio or town_workshop");
  return id;
}

function archiveName(id: PackId) {
  return id + ".tar.gz";
}

function packContents(id: LegacyPackId, media: Asset[]) {
  const notice: Asset = id === "town_extended" ? meshyNotice() : {
    path: "notices/town-audio.md", component: "day-one-audio",
    bytes: Buffer.from("# Coquí Town recordings\n\nRecorded Spanish Town audio from the canonical Coquí Town catalog.\n"),
  };
  notice.path = `packs/${id}/${notice.path}`;
  const assets = [...media, notice];
  const license = spdx(assets.map(identify), {
    name: `Coqui optional media ${id}`, components: [], bundled: new Map(),
  });
  return [...assets, { path: `packs/${id}/licenses.spdx.json`,
    component: notice.component, bytes: encodeManifest(license, ["files", "relationships"], 2) }];
}

function inventory(assets: Asset[]) {
  return assets.map(identify).sort((a, b) => a.path < b.path ? -1 : Number(a.path > b.path));
}

function extendedInventory() {
  const { extended } = parseLedger(read(repo, modelLedgerPath));
  return extended.map(({ id, output }) => ({ path: `models/${id}.glb`, component: "models", ...output }));
}

export async function generatePacks(models: string, destination: string) {
  const { extended } = parseLedger(read(repo, modelLedgerPath));
  const modelAssets = extended.map((row) => {
    const filename = row.id + ".glb";
    const bytes = read(models, filename);
    checkModel(row, bytes);
    return { path: "models/" + filename, component: "models", bytes };
  });
  const packages = { town_extended: modelAssets, town_audio: releaseAudio().optional };
  mkdirSync(destination);
  const packs = [];
  for (const id of packIds) {
    const assets = packContents(id, packages[id]);
    const { archive, compressedBytes, sha256 } = await compress(assets.map(({ path, bytes }) =>
      ({ path, size: bytes.length, data: bytes })), true);
    const filename = archiveName(id);
    writeFileSync(join(destination, filename), archive, { flag: "wx", mode: 0o600 });
    packs.push({ id, filename, compressedBytes, sha256, files: inventory(assets) });
  }
  write(repo, metadataPath, encodeManifest({ schemaVersion: 1, format: archiveFormat, packs }, []));
  return packs.map(({ id, compressedBytes, sha256, files }) => ({ id, compressedBytes, sha256, entries: files.length }));
}

export interface PackPin {
  compressedBytes: number;
  sha256: string;
}

export function parseTownPackPin(bytes: Buffer) {
  const row = object(json(bytes), "Town workshop pin");
  expect(row["schemaVersion"] === 1 && row["format"] === archiveFormat && row["id"] === townPackId &&
    row["filename"] === archiveName(townPackId), "Invalid Town workshop archive identity");
  const compressedBytes = integer(row["compressedBytes"], "Town workshop archive bytes", 1);
  checkBudget(compressedBytes);
  const sha256 = string(row["sha256"], "Town workshop archive SHA-256");
  expect(/^[a-f0-9]{64}$/.test(sha256), "Invalid Town workshop archive SHA-256");
  const catalog = object(row["catalog"], "Town workshop catalog");
  expect(catalog["path"] === "town-catalog.json", "Invalid Town workshop catalog path");
  return { id: townPackId, compressedBytes, sha256, catalog: parseFingerprint(catalog, "Town workshop catalog") };
}

export function trustedTownPack() {
  return parseTownPackPin(read(repo, townPackPinPath));
}

export function trustedPacks() {
  const bytes = read(repo, metadataPath);
  const pinned = object(json(bytes), "optional media pins");
  const rows = pinned["packs"];
  expect(pinned["schemaVersion"] === 1 && pinned["format"] === archiveFormat && Array.isArray(rows) &&
    rows.length === packIds.length, "Invalid optional media manifest");
  const entries = packIds.map((id, index) => {
    const row = object(rows[index], id);
    expect(row["id"] === id && row["filename"] === archiveName(id), `Invalid optional media id or filename: ${id}`);
    const sha256 = string(row["sha256"], id);
    const compressedBytes = integer(row["compressedBytes"], id, 1);
    expect(/^[a-f0-9]{64}$/.test(sha256), `Invalid pinned digest: ${id}`);
    return { id, compressedBytes, sha256, files: row["files"] };
  });
  return { bytes, entries };
}

export function checkPackInventory(): void {
  for (const { id, files } of trustedPacks().entries) {
    if (id === "town_audio") {
      expect(encode(files).equals(encode(inventory(packContents(id, releaseAudio().optional)))), "Stale optional Town audio inventory");
      continue;
    }
    const models = extendedInventory();
    expect(Array.isArray(files) && files.length === models.length + 2, "Incomplete extended model pack");
    expect(encode(files.filter((file: unknown) => String(object(file, id)["path"]).startsWith("models/"))).equals(encode(models)),
      "Stale extended Town model inventory");
    // The notices and SPDX can be reproduced from fingerprints without private media.
    const notice = meshyNotice();
    notice.path = `packs/${id}/${notice.path}`;
    const license = spdx([...models, identify(notice)], { name: `Coqui optional media ${id}`, components: [], bundled: new Map() });
    const licenseFile = identify({ path: `packs/${id}/licenses.spdx.json`, component: "models",
      bytes: encodeManifest(license, ["files", "relationships"], 2) });
    expect(encode(files.slice(models.length)).equals(encode([licenseFile, identify(notice)])), "Stale extended model notices");
  }
}

export async function installMediaPack(id: PackId, source: string, destination: string,
  pin: PackPin): Promise<void> {
  const filename = archiveName(mediaId(id));
  expect(lstatSync(destination).isDirectory(), "Expected a media pack installation directory");
  const input = lstatSync(source);
  expect(input.isFile() && input.size === pin.compressedBytes, "Optional media pack size mismatch");
  const scratch = mkdtempSync(join(destination, ".coqui-media-"));
  try {
    const staged = join(scratch, filename);
    copyFileSync(source, staged, constants.COPYFILE_EXCL);
    expect(lstatSync(staged).size === pin.compressedBytes, "Staged optional media pack size mismatch");
    await verifyPack(staged, pin.sha256);
    renameSync(staged, join(destination, filename));
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}
